//! Graphics calibration from rendered frames (R151, R334, #353). The front end draws the same
//! offline scene at each preset; this policy excludes warm-up and chooses for smooth 60 fps.
//! When no preset reaches that, it goes on with Low relieved step by step (a lower render
//! scale, then no sun shadows) and chooses the sharpest that keeps a ride above 30 fps.

use std::time::Duration;

use crate::GraphicsQuality;

/// Seconds to compile shaders and settle each preset before measuring it.
const WARMUP: f64 = 3.0;
/// Seconds of rendered frames to measure per preset.
const SAMPLE: f64 = 3.0;
/// A little scheduling tolerance around the 60 fps budget, including 59.94 Hz displays.
const BUDGET: f64 = 1.05 / 60.0;
/// The slowest a ride stays rideable: 30 fps, with the same tolerance.
const RIDEABLE: f64 = 1.05 / 30.0;

/// Graphics details (R90) that relieve Low when no preset reaches the budget, measured in
/// this order after the presets, each lighter than the one before (R334).
pub const RELIEF: &[&[(&str, &str)]] = &[
    &[("render_scale", "40")],
    &[("render_scale", "33")],
    &[("render_scale", "33"), ("shadows", "off")],
];

/// What the front end draws next: a preset, with details apart from Auto when relieving Low.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Step {
    /// The preset to draw.
    pub quality: GraphicsQuality,
    /// Details set apart from the preset, empty for a plain preset.
    pub options: &'static [(&'static str, &'static str)],
}

/// The result of one step's measured frames.
#[derive(Debug, Clone, Copy)]
pub struct Measurement {
    /// The preset that was drawn, with its details following Auto unless `options` say.
    pub quality: GraphicsQuality,
    /// The details set apart from the preset while measuring, empty for a plain preset.
    pub options: &'static [(&'static str, &'static str)],
    /// 95th percentile frame time, excluding shader warm-up.
    pub p95: Duration,
    /// Mean rendered frames per second.
    pub fps: f64,
}

/// One cancellable run. No settings are written until the front end applies a complete run.
#[derive(Debug, Default)]
pub struct Benchmark {
    warmup: f64,
    elapsed: f64,
    frames: Vec<f64>,
    measurements: Vec<Measurement>,
}

impl Benchmark {
    /// The step to draw next: the four presets, then, when none of them met the budget, Low
    /// with each relief in turn; `None` once the run is complete.
    #[must_use]
    pub fn step(&self) -> Option<Step> {
        let measured = self.measurements.len();
        if let Some(quality) = GraphicsQuality::ALL.get(measured) {
            return Some(Step {
                quality: *quality,
                options: &[],
            });
        }
        if self.measurements.iter().any(|m| Self::meets_target(*m)) {
            return None;
        }
        RELIEF
            .get(measured - GraphicsQuality::ALL.len())
            .map(|options| Step {
                quality: GraphicsQuality::Low,
                options,
            })
    }

    /// The preset to draw next; `None` once the run is complete.
    #[must_use]
    pub fn quality(&self) -> Option<GraphicsQuality> {
        self.step().map(|step| step.quality)
    }

    /// Records wall time between completed frames, in seconds. Invalid durations are ignored.
    /// Returns true when the front end must switch steps (or the run has finished).
    pub fn frame(&mut self, seconds: f64) -> bool {
        let Some(step) = self.step() else {
            return false;
        };
        if !seconds.is_finite() || seconds <= 0.0 || seconds > 60.0 {
            return false;
        }
        if self.warmup < WARMUP {
            self.warmup += seconds;
            return false;
        }
        self.elapsed += seconds;
        self.frames.push(seconds);
        if self.elapsed < SAMPLE {
            return false;
        }
        self.frames.sort_by(f64::total_cmp);
        let index = (self.frames.len() * 95 / 100).min(self.frames.len() - 1);
        #[allow(clippy::cast_precision_loss)] // a few thousand frames at most
        let fps = self.frames.len() as f64 / self.frames.iter().sum::<f64>();
        self.measurements.push(Measurement {
            quality: step.quality,
            options: step.options,
            p95: Duration::from_secs_f64(self.frames[index]),
            fps,
        });
        self.frames.clear();
        self.warmup = 0.0;
        self.elapsed = 0.0;
        true
    }

    /// Measurements so far: the presets from Low to Ultra, then Low's reliefs if any.
    #[must_use]
    pub fn measurements(&self) -> &[Measurement] {
        &self.measurements
    }

    /// The highest preset whose slow frames meet the budget; failing that, the least relief
    /// of Low that meets it; failing that, the sharpest of Low and its reliefs that stays
    /// rideable (30 fps); failing that, Low with every relief. An incomplete run has no
    /// recommendation, including when cancelled or no frames were rendered.
    #[must_use]
    pub fn recommendation(&self) -> Option<Measurement> {
        if self.step().is_some() {
            return None;
        }
        let presets = GraphicsQuality::ALL.len().min(self.measurements.len());
        self.measurements[..presets]
            .iter()
            .rev()
            .find(|sample| Self::meets_target(**sample))
            .or_else(|| {
                self.measurements[presets..]
                    .iter()
                    .find(|sample| Self::meets_target(**sample))
            })
            .or_else(|| {
                std::iter::once(&self.measurements[0])
                    .chain(&self.measurements[presets..])
                    .find(|sample| Self::rideable(**sample))
            })
            .or_else(|| self.measurements.last())
            .copied()
    }

    /// Whether this measurement met the smooth 60 fps target.
    #[must_use]
    pub fn meets_target(measurement: Measurement) -> bool {
        measurement.p95.as_secs_f64() <= BUDGET
    }

    /// Whether this measurement keeps a ride above 30 fps (R334).
    #[must_use]
    pub fn rideable(measurement: Measurement) -> bool {
        measurement.p95.as_secs_f64() <= RIDEABLE
    }

    /// The details to save with a recommendation: those it relieved Low by, and, when it
    /// stays below the budget, a frame rate limit of 30 so frames come evenly instead of
    /// wavering between one and two refresh intervals (R334).
    #[must_use]
    pub fn settings(measurement: Measurement) -> Vec<(&'static str, &'static str)> {
        let mut settings = measurement.options.to_vec();
        if !Self::meets_target(measurement) {
            settings.push(("fps_limit", "30"));
        }
        settings
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn measure(run: &mut Benchmark, seconds: f64) {
        // Slow shader compilation is deliberately excluded from the recommendation.
        assert!(!run.frame(WARMUP));
        while !run.frame(seconds) {}
    }

    #[test]
    fn chooses_highest_preset_that_keeps_slow_frames_within_budget() {
        let mut run = Benchmark::default();
        for seconds in [0.008, 0.012, 0.016, 0.025] {
            measure(&mut run, seconds);
        }
        let chosen = run.recommendation().unwrap();
        assert_eq!(chosen.quality, GraphicsQuality::High);
        assert!(Benchmark::meets_target(chosen));
        assert_eq!(run.measurements().len(), 4);
    }

    #[test]
    fn ultra_is_available_on_fast_hardware_and_the_run_ends_with_the_presets() {
        let mut run = Benchmark::default();
        for _ in GraphicsQuality::ALL {
            measure(&mut run, 0.005);
        }
        let chosen = run.recommendation().unwrap();
        assert_eq!(chosen.quality, GraphicsQuality::Ultra);
        let none: &[(&str, &str)] = &[];
        assert_eq!(chosen.options, none);
        assert!(Benchmark::meets_target(chosen));
        assert!(!run.frame(0.005), "completed runs ignore later frames");
    }

    #[test]
    fn slow_hardware_goes_on_with_low_relieved_and_takes_the_sharpest_rideable_step() {
        let mut run = Benchmark::default();
        for _ in GraphicsQuality::ALL {
            measure(&mut run, 0.05);
        }
        assert!(
            run.recommendation().is_none(),
            "the presets alone are not a result"
        );
        let step = run.step().unwrap();
        assert_eq!(step.quality, GraphicsQuality::Low);
        assert_eq!(step.options, RELIEF[0]);
        // 25 fps at 40 %, 33 fps at 33 %, 50 fps without shadows: the sharpest above 30 fps.
        for seconds in [0.04, 0.03, 0.02] {
            measure(&mut run, seconds);
        }
        let chosen = run.recommendation().unwrap();
        assert_eq!(chosen.quality, GraphicsQuality::Low);
        assert_eq!(chosen.options, RELIEF[1]);
        assert!(!Benchmark::meets_target(chosen));
        assert!(Benchmark::rideable(chosen));
        assert_eq!(
            Benchmark::settings(chosen),
            vec![("render_scale", "33"), ("fps_limit", "30")],
            "below 60 fps the frames are paced at 30"
        );
        assert_eq!(run.measurements().len(), 7);
        assert!(!run.frame(0.03), "completed runs ignore later frames");
    }

    #[test]
    fn a_relief_that_reaches_the_budget_beats_a_rideable_plain_low() {
        let mut run = Benchmark::default();
        measure(&mut run, 0.025);
        for _ in 1..GraphicsQuality::ALL.len() {
            measure(&mut run, 0.05);
        }
        // 50 fps at 40 %, then 83 fps at 33 %: the run ends there, the last relief unmeasured.
        for seconds in [0.02, 0.012] {
            measure(&mut run, seconds);
        }
        assert!(
            run.step().is_none(),
            "a relief that meets the budget ends the run"
        );
        let chosen = run.recommendation().unwrap();
        assert_eq!(
            chosen.options, RELIEF[1],
            "the least relief that reaches 60 fps"
        );
        assert!(Benchmark::meets_target(chosen));
        assert_eq!(
            Benchmark::settings(chosen),
            RELIEF[1].to_vec(),
            "no limit at 60 fps"
        );
    }

    #[test]
    fn nothing_rideable_takes_low_with_every_relief() {
        let mut run = Benchmark::default();
        for _ in 0..GraphicsQuality::ALL.len() + RELIEF.len() {
            measure(&mut run, 0.1);
        }
        let chosen = run.recommendation().unwrap();
        assert_eq!(chosen.quality, GraphicsQuality::Low);
        assert_eq!(chosen.options, RELIEF[RELIEF.len() - 1]);
        assert!(!Benchmark::rideable(chosen));
    }

    #[test]
    fn a_rideable_plain_low_is_kept_over_a_sharper_picture_lost() {
        let mut run = Benchmark::default();
        measure(&mut run, 0.03);
        for _ in 1..GraphicsQuality::ALL.len() {
            measure(&mut run, 0.05);
        }
        for _ in RELIEF {
            measure(&mut run, 0.025);
        }
        let chosen = run.recommendation().unwrap();
        let none: &[(&str, &str)] = &[];
        assert_eq!(chosen.options, none, "Low at 33 fps stays as it is");
    }

    #[test]
    fn unfinished_and_invalid_samples_cannot_change_settings() {
        let mut run = Benchmark::default();
        for seconds in [0.0, -1.0, f64::NAN, f64::INFINITY, f64::MAX] {
            assert!(!run.frame(seconds));
        }
        assert!(run.measurements().is_empty());
        assert!(run.recommendation().is_none());
        measure(&mut run, 0.01);
        assert!(
            run.recommendation().is_none(),
            "cancellation is not a result"
        );
    }

    #[test]
    fn shader_compilation_overrun_never_shortens_measurement() {
        let mut run = Benchmark::default();
        assert!(!run.frame(20.0));
        for _ in 0..100 {
            assert!(!run.frame(0.01));
        }
        assert!(
            run.measurements().is_empty(),
            "one second is not a full sample"
        );
        while !run.frame(0.01) {}
        assert_eq!(run.measurements().len(), 1);
        assert_eq!(run.quality(), Some(GraphicsQuality::Medium));
    }

    #[test]
    fn repeated_stutters_fail_even_when_the_mean_is_fast() {
        let mut run = Benchmark::default();
        measure(&mut run, 0.01);
        for _ in 1..4 {
            assert!(!run.frame(WARMUP));
            let mut index = 0;
            loop {
                let done = run.frame(if index % 10 == 0 { 0.05 } else { 0.005 });
                index += 1;
                if done {
                    break;
                }
            }
        }
        assert_eq!(run.recommendation().unwrap().quality, GraphicsQuality::Low);
        assert!(run.measurements()[3].fps > 60.0);
    }
}
