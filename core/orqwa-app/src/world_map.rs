//! A world's own map (`docs/world-files.md`, `ORQWA_map`): the land, water, roads and places an
//! author ships with a world, for the minimap and the course's picture, drawn as a course's map
//! is (R70). Worlds are ridden offline (R282), so a world without one shows its route alone.

use orqwa_osm::{
    Area, Building, LandCover, LatLon, MapData, Place, PlaceKind, Railway, Road, RoadClass,
    RoadDetails, Waterway,
};
use orqwa_storage::world::{MAP_EXTENSION, Origin, Value, WorldFile};
use tracing::warn;

/// The sphere world coordinates are laid on (`docs/world-files.md`, Coordinates).
const EARTH_RADIUS_M: f64 = 6_371_000.0;
/// A stream's width where the map gives none, metres.
const STREAM_M: f64 = 4.0;

/// The map `file` carries, or an empty one: without the extension, when it is not on Earth, or
/// when its map cannot be read (an optional extension never keeps a world from being ridden).
#[must_use]
pub fn map(file: &WorldFile) -> MapData {
    let description = file.description();
    if !description.origin.located {
        return MapData::default();
    }
    let Some(name) = description
        .extensions
        .get(MAP_EXTENSION)
        .and_then(|data| data.get("file"))
        .and_then(Value::as_str)
    else {
        return MapData::default();
    };
    match file.extension_json(name) {
        Ok(value) => read(&value, description.origin),
        Err(error) => {
            warn!(%error, "the world's map cannot be read; its route is shown alone");
            MapData::default()
        }
    }
}

/// The map in `value` (the extension's file), its points in metres east and north of `origin`.
/// What it does not know or cannot read is left out.
#[must_use]
pub fn read(value: &Value, origin: Origin) -> MapData {
    let reader = Reader { origin };
    let items = |key: &str| {
        value
            .get(key)
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
    };
    MapData {
        areas: items("areas").filter_map(|a| reader.area(a)).collect(),
        buildings: items("buildings")
            .enumerate()
            .filter_map(|(id, b)| reader.building(id, b))
            .collect(),
        roads: items("roads").filter_map(|r| reader.road(r)).collect(),
        railways: items("railways")
            .filter_map(|r| reader.railway(r))
            .collect(),
        waterways: items("waterways")
            .filter_map(|w| reader.waterway(w))
            .collect(),
        places: items("places")
            .enumerate()
            .filter_map(|(rank, p)| reader.place(rank, p))
            .collect(),
        ..MapData::default()
    }
}

/// Reads the map's features, their points from the world's metres onto the Earth.
struct Reader {
    origin: Origin,
}

impl Reader {
    fn point(&self, point: &Value) -> Option<LatLon> {
        let east = point.get(0)?.as_f64()?;
        let north = point.get(1)?.as_f64()?;
        (east.is_finite() && north.is_finite()).then(|| {
            let lat = self.origin.lat + (north / EARTH_RADIUS_M).to_degrees();
            let across = EARTH_RADIUS_M * self.origin.lat.to_radians().cos();
            (lat, self.origin.lon + (east / across).to_degrees())
        })
    }

    fn line(&self, points: Option<&Value>) -> Vec<LatLon> {
        points
            .and_then(Value::as_array)
            .map(|points| points.iter().filter_map(|p| self.point(p)).collect())
            .unwrap_or_default()
    }

    /// Closed rings (`orqwa_osm` repeats a ring's first point at its end) of three corners or
    /// more.
    fn rings(&self, rings: Option<&Value>) -> Vec<Vec<LatLon>> {
        rings
            .and_then(Value::as_array)
            .map(|rings| {
                rings
                    .iter()
                    .map(|ring| closed(self.line(Some(ring))))
                    .filter(|ring| ring.len() >= 4)
                    .collect()
            })
            .unwrap_or_default()
    }

    fn area(&self, area: &Value) -> Option<Area> {
        let cover = cover(area.get("cover")?.as_str()?)?;
        let outer = self.rings(area.get("outer"));
        (!outer.is_empty()).then(|| Area {
            cover,
            outer,
            inner: self.rings(area.get("inner")),
        })
    }

    fn building(&self, id: usize, outline: &Value) -> Option<Building> {
        let outline = closed(self.line(Some(outline)));
        (outline.len() >= 4).then(|| Building {
            id: i64::try_from(id).unwrap_or(i64::MAX),
            outline,
            height: None,
            levels: None,
            color: None,
            min_height: None,
            in_parts: false,
            kind: None,
            shape: None,
        })
    }

    fn road(&self, road: &Value) -> Option<Road> {
        let class = road_class(road.get("class")?.as_str()?)?;
        let line = self.line(road.get("line"));
        (line.len() >= 2).then(|| Road {
            class,
            details: RoadDetails::default(),
            line,
            structure: None,
        })
    }

    fn railway(&self, railway: &Value) -> Option<Railway> {
        let line = self.line(railway.get("line"));
        (line.len() >= 2).then_some(Railway {
            line,
            structure: None,
            funicular: false,
        })
    }

    fn waterway(&self, waterway: &Value) -> Option<Waterway> {
        let line = self.line(waterway.get("line"));
        let width = waterway
            .get("width")
            .and_then(Value::as_f64)
            .unwrap_or(STREAM_M);
        (line.len() >= 2 && width.is_finite() && width > 0.0).then_some(Waterway { width, line })
    }

    fn place(&self, rank: usize, place: &Value) -> Option<Place> {
        let name = place.get("name")?.as_str()?;
        Some(Place {
            name: name.to_owned(),
            latin: name.to_owned(),
            kind: place_kind(place.get("kind")?.as_str()?)?,
            // Listed most important first.
            rank: u32::try_from(rank).unwrap_or(u32::MAX),
            position: self.point(place.get("at")?)?,
        })
    }
}

fn closed(mut ring: Vec<LatLon>) -> Vec<LatLon> {
    if let (Some(&first), Some(&last)) = (ring.first(), ring.last())
        && first != last
    {
        ring.push(first);
    }
    ring
}

fn cover(name: &str) -> Option<LandCover> {
    Some(match name {
        "forest" => LandCover::Forest,
        "meadow" => LandCover::Meadow,
        "farmland" => LandCover::Farmland,
        "orchard" => LandCover::Orchard,
        "residential" => LandCover::Residential,
        "industrial" => LandCover::Industrial,
        "commercial" => LandCover::Commercial,
        "public" => LandCover::Public,
        "water" => LandCover::Water,
        "rock" => LandCover::Rock,
        _ => return None,
    })
}

fn road_class(name: &str) -> Option<RoadClass> {
    Some(match name {
        "major" => RoadClass::Major,
        "street" => RoadClass::Street,
        "service" => RoadClass::Service,
        "track" => RoadClass::Track,
        "path" => RoadClass::Path,
        _ => return None,
    })
}

fn place_kind(name: &str) -> Option<PlaceKind> {
    Some(match name {
        "city" => PlaceKind::City,
        "town" => PlaceKind::Town,
        "village" => PlaceKind::Village,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const ORIGIN: Origin = Origin {
        lat: 46.69,
        lon: 7.87,
        located: true,
    };

    #[test]
    fn a_worlds_map_is_read_in_its_own_metres() {
        let map = read(
            &json!({
                "areas": [{"cover": "water", "outer": [[[0, 0], [1000, 0], [1000, 1000], [0, 1000]]]}],
                "roads": [{"class": "major", "line": [[0, 0], [0, 1000]]}],
                "places": [{"name": "Brienz", "kind": "village", "at": [0, 1000]}]
            }),
            ORIGIN,
        );
        assert_eq!(map.areas.len(), 1);
        assert_eq!(map.areas[0].cover, LandCover::Water);
        assert_eq!(map.areas[0].outer[0].first(), map.areas[0].outer[0].last());
        assert_eq!(map.roads[0].class, RoadClass::Major);
        // A kilometre north is a kilometre on the sphere world coordinates are laid on.
        let (lat, lon) = map.places[0].position;
        assert!((lat - ORIGIN.lat - (1000.0 / EARTH_RADIUS_M).to_degrees()).abs() < 1e-9);
        assert!((lon - ORIGIN.lon).abs() < 1e-12);
    }

    #[test]
    fn what_a_map_does_not_know_is_left_out_not_refused() {
        let map = read(
            &json!({
                "areas": [{"cover": "lava", "outer": [[[0, 0], [1, 0], [1, 1]]]}],
                "roads": [{"class": "major", "line": [[0, 0]]}, {"class": "street", "line": "x"}],
                "future": {"anything": true}
            }),
            ORIGIN,
        );
        assert_eq!(map, MapData::default());
    }
}
