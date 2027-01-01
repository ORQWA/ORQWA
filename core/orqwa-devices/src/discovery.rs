//! Looking for devices over Bluetooth and the local network at once (R344).

use std::future::Future;
use std::time::Duration;

use tokio::time::timeout;
use tracing::warn;

use crate::ble::{Bluetooth, ControllerModel, DeviceKind, DiscoveredDevice};
use crate::direct_connect;
use crate::handle::{DeviceError, DeviceHandle};
use crate::network::{self, NetworkTrainer};

/// How much longer than the scan Bluetooth may take before the network's trainers are shown
/// without it.
const BLUETOOTH_GRACE: Duration = Duration::from_secs(3);

/// A device found by a [`scan`].
#[derive(Debug, Clone)]
pub enum FoundDevice {
    /// Over Bluetooth, with the adapter it was found by.
    Bluetooth(Bluetooth, DiscoveredDevice),
    /// A trainer on the local network.
    Network(NetworkTrainer),
}

impl FoundDevice {
    /// Advertised name.
    #[must_use]
    pub fn name(&self) -> &str {
        match self {
            Self::Bluetooth(_, device) => &device.name,
            Self::Network(trainer) => &trainer.name,
        }
    }

    /// What it can do.
    #[must_use]
    pub fn kind(&self) -> DeviceKind {
        match self {
            Self::Bluetooth(_, device) => device.kind,
            Self::Network(_) => DeviceKind::Trainer,
        }
    }

    /// Which shifter it is, for a controller.
    #[must_use]
    pub fn model(&self) -> Option<ControllerModel> {
        match self {
            Self::Bluetooth(_, device) => device.model,
            Self::Network(_) => None,
        }
    }

    /// Signal strength in dBm at discovery, if known.
    #[must_use]
    pub fn rssi(&self) -> Option<i16> {
        match self {
            Self::Bluetooth(_, device) => device.rssi,
            Self::Network(_) => None,
        }
    }

    /// Whether it was found on the local network.
    #[must_use]
    pub fn is_network(&self) -> bool {
        matches!(self, Self::Network(_))
    }

    /// Its identifier, stable on this computer; one device has another over Bluetooth than on
    /// the network ([`network::is_network_id`]).
    #[must_use]
    pub fn id(&self) -> String {
        match self {
            Self::Bluetooth(_, device) => device.id(),
            Self::Network(trainer) => trainer.id().to_owned(),
        }
    }

    /// Connects the device and keeps it connected until the handle is dropped.
    ///
    /// Must be called within a Tokio runtime.
    #[must_use]
    pub fn connect(self) -> DeviceHandle {
        match self {
            Self::Bluetooth(bluetooth, device) => bluetooth.connect(device),
            Self::Network(trainer) => direct_connect::connect_found(trainer, true),
        }
    }
}

/// Scans for devices for `duration`: over Bluetooth, the nearest first, then, if `network`,
/// trainers on the local network. `bluetooth` is the adapter of an earlier scan, if any.
///
/// # Errors
/// Why Bluetooth could not be scanned, if nothing was found on the network either: a computer
/// without Bluetooth can still ride a trainer on the network.
pub async fn scan(
    bluetooth: Option<Bluetooth>,
    duration: Duration,
    network: bool,
) -> Result<Vec<FoundDevice>, DeviceError> {
    let near = async {
        let bluetooth = match bluetooth {
            Some(bluetooth) => bluetooth,
            None => Bluetooth::new().await?,
        };
        let devices = bluetooth.scan(duration).await?;
        Ok(devices
            .into_iter()
            .map(|device| FoundDevice::Bluetooth(bluetooth.clone(), device))
            .collect())
    };
    let trainers = async {
        if !network {
            return Vec::new();
        }
        network::discover(duration)
            .await
            .inspect_err(|error| warn!(%error, "cannot look for trainers on the network"))
            .unwrap_or_default()
    };
    let trainers = async {
        let trainers = trainers.await;
        trainers.into_iter().map(FoundDevice::Network).collect()
    };
    both(near, trainers, duration + BLUETOOTH_GRACE).await
}

/// Joins what was found near by and on the network. Bluetooth may never answer: macOS leaves it
/// waiting for a permission that nobody gives. After `patience` that no longer holds up what was
/// found on the network; without anything there, the rider may still be answering.
async fn both<T>(
    near: impl Future<Output = Result<Vec<T>, DeviceError>>,
    network: impl Future<Output = Vec<T>>,
    patience: Duration,
) -> Result<Vec<T>, DeviceError> {
    let mut near = std::pin::pin!(near);
    let (in_time, network) = tokio::join!(timeout(patience, near.as_mut()), network);
    match in_time {
        Ok(near) => joined(near, network),
        Err(_) if network.is_empty() => near.await,
        Err(_) => joined(Err(DeviceError::Timeout), network),
    }
}

fn joined<T>(near: Result<Vec<T>, DeviceError>, network: Vec<T>) -> Result<Vec<T>, DeviceError> {
    match near {
        Ok(mut found) => {
            found.extend(network);
            Ok(found)
        }
        Err(error) if network.is_empty() => Err(error),
        Err(error) => {
            warn!(%error, "found on the network only");
            Ok(network)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(start_paused = true)]
    async fn bluetooth_that_never_answers_does_not_hide_the_network() {
        let found = both(
            std::future::pending(),
            async { vec!["KICKR"] },
            Duration::from_secs(8),
        );
        assert_eq!(found.await.unwrap(), ["KICKR"]);
    }

    #[tokio::test(start_paused = true)]
    async fn a_rider_slow_to_allow_bluetooth_still_finds_their_devices() {
        let slow = async {
            tokio::time::sleep(Duration::from_secs(60)).await;
            Ok(vec!["strap"])
        };
        let found = both(slow, async { Vec::new() }, Duration::from_secs(8));
        assert_eq!(found.await.unwrap(), ["strap"]);
    }

    #[test]
    fn a_trainer_on_the_network_is_found_without_bluetooth() {
        let found = joined(Err(DeviceError::NoAdapter), vec!["KICKR"]);
        assert_eq!(found.unwrap(), ["KICKR"]);
    }

    #[test]
    fn nothing_found_without_bluetooth_says_why() {
        let found = joined::<&str>(Err(DeviceError::NoAdapter), Vec::new());
        assert!(matches!(found, Err(DeviceError::NoAdapter)));
    }

    #[test]
    fn devices_near_by_come_before_those_on_the_network() {
        let found = joined(Ok(vec!["near", "far"]), vec!["network"]);
        assert_eq!(found.unwrap(), ["near", "far", "network"]);
    }
}
