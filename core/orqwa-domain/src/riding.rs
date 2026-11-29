//! What the wheels roll on, for resistance and the trainer (R308, ADR 0047).

/// What covers the road where the rider is.
///
/// The order is from the fastest to the slowest: asphalt, paved ways, gravel tracks and the
/// open ground. A free ride uses it to scale the rolling resistance, so a mapped gravel track
/// costs more effort than asphalt the way it does outside. A free ride stays on the road
/// network; [`Self::Grass`] is for the terrain a later area builder may expose.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum GroundSurface {
    /// Good asphalt, the road's surface.
    Asphalt,
    /// Paving stones, concrete or compacted paths.
    Paved,
    /// Loose gravel or a forest track.
    Gravel,
    /// Grass, soil or any other open ground.
    #[default]
    Grass,
}

impl GroundSurface {
    /// Rolling resistance relative to good asphalt: paving is a little slower, gravel clearly,
    /// grass most of all. Values are coarse on purpose; the point is that the surface is felt.
    #[must_use]
    pub fn crr_factor(self) -> f64 {
        match self {
            Self::Asphalt => 1.0,
            Self::Paved => 1.3,
            Self::Gravel => 2.5,
            Self::Grass => 5.0,
        }
    }

    /// Its name in a ride state, for the HUD and tests.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            Self::Asphalt => "asphalt",
            Self::Paved => "paved",
            Self::Gravel => "gravel",
            Self::Grass => "grass",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_surface_is_slower_than_the_road() {
        assert!(GroundSurface::Asphalt.crr_factor() < GroundSurface::Paved.crr_factor());
        assert!(GroundSurface::Paved.crr_factor() < GroundSurface::Gravel.crr_factor());
        assert!(GroundSurface::Gravel.crr_factor() < GroundSurface::Grass.crr_factor());
    }
}
