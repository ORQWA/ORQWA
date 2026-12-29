//! Finding, connecting and closing the trainer and heart-rate sensor.

use std::time::{Duration, Instant};

use anyhow::{Context, Result, anyhow};
use clap::Args;
use orqwa_app::READING_AGE;
use orqwa_devices::ble::{Bluetooth, DeviceKind, DiscoveredDevice};
use orqwa_devices::direct_connect::{self, Address};
use orqwa_devices::fake::{self, FakeHeart, FakeRider};
use orqwa_devices::{DeviceEvent, DeviceHandle};
use orqwa_domain::shifting::BUTTONS;
use orqwa_domain::units::{Rpm, Watts};
use orqwa_session::Ride;
use tokio::sync::mpsc;

const CLOSE_TIMEOUT: Duration = Duration::from_secs(3);

#[derive(Args)]
pub(crate) struct DeviceArgs {
    /// Trainer name (case-insensitive substring); defaults to the strongest signal.
    #[arg(long, conflicts_with = "fake")]
    trainer: Option<String>,
    /// Connect a trainer with Wahoo's Direct Connect over the network instead of Bluetooth, by
    /// its IP address or name, optionally with a port. Also reports the heart rate of a strap
    /// paired with the trainer, unless --hr finds one.
    #[arg(long, value_name = "HOST[:PORT]", conflicts_with_all = ["fake", "trainer"])]
    trainer_address: Option<Address>,
    /// Use the fake trainer instead of Bluetooth.
    #[arg(long)]
    fake: bool,
    /// Also connect a heart-rate sensor, optionally selected by name.
    #[arg(long, num_args = 0..=1, default_missing_value = "")]
    hr: Option<String>,
    /// Also connect a shifter (a Shimano Di2 or a Zwift Click, v1 or v2) whose buttons shift, optionally by name.
    #[arg(long, num_args = 0..=1, default_missing_value = "")]
    controller: Option<String>,
    /// The button that shifts up: a Di2's D-Fly channel (1-4), or 1 for a Click's + (a Click v2's
    /// Y, Z, A and B are 3-6, its arrows 7-10).
    #[arg(long, default_value_t = 1, value_parser = clap::value_parser!(u8).range(1..=i64::from(BUTTONS)))]
    pub(crate) up_channel: u8,
    /// The button that shifts down: a Di2's D-Fly channel, or 2 for a Click's −.
    #[arg(long, default_value_t = 2, value_parser = clap::value_parser!(u8).range(1..=i64::from(BUTTONS)))]
    pub(crate) down_channel: u8,
    /// Power of the fake rider in watts.
    #[arg(long, default_value_t = 200.0)]
    fake_power: f64,
    /// Cadence of the fake rider in rpm.
    #[arg(long, default_value_t = 90.0)]
    fake_cadence: f64,
    /// Bluetooth scan duration in seconds.
    #[arg(long, default_value_t = 5)]
    scan_seconds: u64,
}

impl DeviceArgs {
    /// Whether a heart rate is asked for: from a strap, one paired with a trainer on the
    /// network, or the fake rider's simulated heart.
    pub(crate) fn heart_rate(&self) -> bool {
        self.fake || self.hr.is_some() || self.trainer_address.is_some()
    }
}

/// The connected trainer and optional heart-rate sensor and controller.
pub(crate) struct Devices {
    pub(crate) trainer: DeviceHandle,
    pub(crate) sensor: Option<DeviceHandle>,
    pub(crate) controller: Option<DeviceHandle>,
}

pub(crate) async fn connect(args: &DeviceArgs) -> Result<Devices> {
    let bluetooth_trainer = !args.fake && args.trainer_address.is_none();
    let bluetooth = if bluetooth_trainer || args.hr.is_some() || args.controller.is_some() {
        let bluetooth = Bluetooth::new().await?;
        println!("Scanning for {} s…", args.scan_seconds);
        let devices = bluetooth
            .scan(Duration::from_secs(args.scan_seconds))
            .await?;
        Some((bluetooth, devices))
    } else {
        None
    };

    // Straps only advertise while worn and not connected elsewhere; ride on without one.
    let strap = match (&bluetooth, &args.hr) {
        (Some((bluetooth, devices)), Some(name)) => {
            match pick(devices, DeviceKind::HeartRateSensor, name) {
                Ok(device) => Some((bluetooth, device)),
                Err(error) => {
                    eprintln!("Continuing without the strap: {error:#}");
                    None
                }
            }
        }
        _ => None,
    };
    let trainer = match &bluetooth {
        Some((bluetooth, devices)) if bluetooth_trainer => bluetooth.connect(
            pick(
                devices,
                DeviceKind::Trainer,
                args.trainer.as_deref().unwrap_or(""),
            )
            .map_err(|error| {
                anyhow!("{error:#}; --fake rides without one, e.g. to check a shifter")
            })?,
        ),
        _ => trainer_with_heart(args, strap.is_none()),
    };
    let sensor = strap.map(|(bluetooth, device)| bluetooth.connect(device));
    let controller = match (&bluetooth, &args.controller) {
        (Some((bluetooth, devices)), Some(name)) => {
            match pick(devices, DeviceKind::Controller, name) {
                Ok(device) => Some(bluetooth.connect(device)),
                Err(error) => {
                    eprintln!("Continuing without a controller: {error:#}");
                    None
                }
            }
        }
        _ => None,
    };
    Ok(Devices {
        trainer,
        sensor,
        controller,
    })
}

/// Connects the trainer on the network or the fake one. With `heart` it reports a heart rate
/// too: only when the rider's own strap, whose heart rate is the one to use, was not found.
fn trainer_with_heart(args: &DeviceArgs, heart: bool) -> DeviceHandle {
    if let Some(address) = &args.trainer_address {
        return direct_connect::connect(address.clone(), heart);
    }
    fake::spawn(
        FakeRider {
            power: Watts(args.fake_power),
            cadence: Rpm(args.fake_cadence),
            heart: heart.then(FakeHeart::default),
        },
        Duration::from_millis(250),
    )
}

/// When a device last told a heart rate, to notice that it no longer does: readings without one
/// leave the last in place, as those of the trainer's power do.
#[derive(Debug, Default)]
pub(crate) struct HeartRateSource(Option<Instant>);

impl HeartRateSource {
    /// Whether `event`, received at `now`, means the heart rate the device told is out of date:
    /// it dropped, or its readings have come without one for a while. Not at the first: some
    /// trainers tell it in every other.
    pub(crate) fn lost(&mut self, event: &DeviceEvent, now: Instant) -> bool {
        let lost = match event {
            DeviceEvent::Disconnected => self.0.is_some(),
            DeviceEvent::Telemetry(telemetry) if telemetry.heart_rate.is_some() => {
                self.0 = Some(now);
                false
            }
            DeviceEvent::Telemetry(_) => self.0.is_some_and(|told| now - told > READING_AGE),
            _ => false,
        };
        if lost {
            self.0 = None;
        }
        lost
    }

    /// Feeds the `ride` what the device reported, and forgets a heart rate that is out of date.
    pub(crate) fn feed(&mut self, ride: &mut Ride, event: &DeviceEvent, now: Instant) {
        if let DeviceEvent::Telemetry(telemetry) = event {
            ride.on_telemetry(telemetry);
        }
        if self.lost(event, now) {
            ride.on_heart_rate_lost();
        }
    }
}

impl Devices {
    /// Disconnects all devices; a second Ctrl+C skips waiting.
    pub(crate) async fn close(self) {
        println!("Disconnecting… (Ctrl+C again to quit immediately)");
        let close_all = async {
            self.trainer.close(CLOSE_TIMEOUT).await;
            if let Some(sensor) = self.sensor {
                sensor.close(CLOSE_TIMEOUT).await;
            }
            if let Some(controller) = self.controller {
                controller.close(CLOSE_TIMEOUT).await;
            }
        };
        tokio::select! {
            () = close_all => {}
            _ = tokio::signal::ctrl_c() => {}
        }
    }
}

pub(crate) fn kind_label(kind: DeviceKind) -> &'static str {
    match kind {
        DeviceKind::Trainer => "trainer",
        DeviceKind::HeartRateSensor => "heart rate",
        DeviceKind::PowerMeter => "power meter",
        DeviceKind::CadenceSensor => "cadence",
        DeviceKind::Controller => "controller",
    }
}

/// Selects the strongest device of `kind` whose name contains `name` (case-insensitive).
fn pick(devices: &[DiscoveredDevice], kind: DeviceKind, name: &str) -> Result<DiscoveredDevice> {
    let wanted = name.to_lowercase();
    devices
        .iter()
        .find(|d| d.kind == kind && d.name.to_lowercase().contains(&wanted))
        .cloned()
        .with_context(|| {
            let found: Vec<_> = devices.iter().map(|d| d.name.as_str()).collect();
            let kind = kind_label(kind);
            if name.is_empty() {
                format!("no {kind} found (found: {found:?})")
            } else {
                format!("no {kind} matching {name:?} found (found: {found:?})")
            }
        })
}

/// Waits for the next event of an optional device; never completes without one.
pub(crate) async fn next_event(device: Option<&mut DeviceHandle>) -> Option<(String, DeviceEvent)> {
    match device {
        Some(device) => {
            let event = device.next_event().await?;
            Some((device.name().to_owned(), event))
        }
        None => std::future::pending().await,
    }
}

/// Reads stdin lines on a plain thread.
///
/// Tokio's stdin reads on a blocking-pool thread that runtime shutdown waits for, so the
/// process could not exit while a read is pending.
pub(crate) fn stdin_lines() -> mpsc::Receiver<String> {
    let (tx, rx) = mpsc::channel(16);
    std::thread::spawn(move || {
        for line in std::io::stdin().lines() {
            let Ok(line) = line else { break };
            if tx.blocking_send(line).is_err() {
                break;
            }
        }
    });
    rx
}

/// Formats an optional value right-aligned with its unit, `--` when unknown.
pub(crate) fn field(value: Option<f64>, unit: &str, precision: usize) -> String {
    let text = value.map_or_else(
        || format!("-- {unit}"),
        |v| format!("{v:.precision$} {unit}"),
    );
    format!("{text:>9}")
}

#[cfg(test)]
mod tests {
    use clap::Parser;
    use orqwa_domain::telemetry::Telemetry;
    use orqwa_domain::units::BeatsPerMinute;
    use orqwa_session::RideConfig;
    use orqwa_session::workout::Workout;

    use super::*;

    #[derive(Parser)]
    struct Args {
        #[command(flatten)]
        devices: DeviceArgs,
    }

    fn reading(bpm: Option<f64>) -> DeviceEvent {
        DeviceEvent::Telemetry(Telemetry {
            power: Some(Watts(200.0)),
            heart_rate: bpm.map(BeatsPerMinute),
            ..Telemetry::default()
        })
    }

    /// The heart rate a ride shows after `events`, each so many seconds after the first.
    fn heart_rate_after(events: &[(u64, DeviceEvent)]) -> Option<BeatsPerMinute> {
        let mut ride = Ride::workout(Workout::ConstantPower(Watts(200.0)), RideConfig::default());
        let mut source = HeartRateSource::default();
        let start = Instant::now();
        for (seconds, event) in events {
            source.feed(&mut ride, event, start + Duration::from_secs(*seconds));
        }
        ride.state().telemetry.heart_rate
    }

    #[test]
    fn a_trainer_that_drops_leaves_no_old_heart_rate() {
        let events = [(0, reading(Some(150.0))), (1, DeviceEvent::Disconnected)];
        assert_eq!(heart_rate_after(&events), None);
    }

    #[test]
    fn a_strap_taken_off_leaves_no_old_heart_rate() {
        let mut events = vec![(0, reading(Some(150.0)))];
        events.extend((1..=30).map(|second| (second, reading(None))));
        assert_eq!(heart_rate_after(&events), None);
    }

    #[test]
    fn a_heart_rate_told_in_every_other_reading_stays() {
        let events = [
            (0, reading(Some(150.0))),
            (1, reading(None)),
            (2, reading(Some(151.0))),
            (3, reading(None)),
        ];
        assert_eq!(heart_rate_after(&events), Some(BeatsPerMinute(151.0)));
    }

    #[test]
    fn a_trainer_without_a_strap_leaves_the_riders_own_alone() {
        let mut ride = Ride::workout(Workout::ConstantPower(Watts(200.0)), RideConfig::default());
        let (mut trainer, mut strap) = (HeartRateSource::default(), HeartRateSource::default());
        let start = Instant::now();
        strap.feed(&mut ride, &reading(Some(140.0)), start);
        let later = start + Duration::from_secs(30);
        trainer.feed(&mut ride, &reading(None), later);
        trainer.feed(&mut ride, &DeviceEvent::Disconnected, later);
        assert_eq!(
            ride.state().telemetry.heart_rate,
            Some(BeatsPerMinute(140.0))
        );
    }

    #[tokio::test]
    async fn the_trainers_heart_rate_counts_unless_the_riders_strap_was_found() {
        // --hr was asked for either way: what counts is whether the strap is there.
        let args = Args::parse_from(["test", "--fake", "--hr", "Polar"]).devices;
        for strap_found in [false, true] {
            let mut trainer = trainer_with_heart(&args, !strap_found);
            let told = loop {
                if let DeviceEvent::Telemetry(telemetry) = trainer.next_event().await.unwrap() {
                    break telemetry.heart_rate;
                }
            };
            assert_eq!(told.is_some(), !strap_found);
        }
    }
}
