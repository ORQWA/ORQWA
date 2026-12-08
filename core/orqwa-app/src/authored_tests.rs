//! Worlds authored outside ORQWA in the app (R282–R285): imported whole, each route a ride,
//! ridden as authored without building or fetching anything, never shared or renamed.

use std::path::{Path, PathBuf};
use std::time::Duration;

use orqwa_devices::fake::FakeRider;
use orqwa_domain::units::{Meters, Percent, Rpm, Watts};
use orqwa_physics::DescentMode;
use serde_json::json;

use orqwa_storage::world::LicenceKey;

use crate::failure::Kind;
use crate::library::{CourseKind, CourseQuery, Group, GroupKey, View};
use crate::tests::{run_until, temp_dir};
use crate::{App, AppError, AppEvent, GhostChoice, TrainerChoice, WHOLE_WORLD, authored};

/// A glTF binary of one triangle: the least a section can be.
fn glb() -> Vec<u8> {
    let bin: Vec<u8> = [0.0f32, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, -1.0]
        .iter()
        .flat_map(|v| v.to_le_bytes())
        .collect();
    let mut json = serde_json::to_vec(&json!({
        "asset": {"version": "2.0"},
        "buffers": [{"byteLength": bin.len()}],
        "bufferViews": [{"buffer": 0, "byteLength": bin.len()}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
        "nodes": [{"mesh": 0}],
        "scenes": [{"nodes": [0]}]
    }))
    .unwrap();
    while !json.len().is_multiple_of(4) {
        json.push(b' ');
    }
    let length = 28 + json.len() + bin.len();
    let mut out = b"glTF".to_vec();
    for word in [2, length, json.len()] {
        out.extend_from_slice(&u32::try_from(word).unwrap().to_le_bytes());
    }
    out.extend_from_slice(b"JSON");
    out.extend_from_slice(&json);
    out.extend_from_slice(&u32::try_from(bin.len()).unwrap().to_le_bytes());
    out.extend_from_slice(b"BIN\0");
    out.extend_from_slice(&bin);
    out
}

/// A world's cover and a route's own picture: PNGs as far as a world file's checks read them.
const COVER: &[u8] = b"\x89PNG\r\n\x1a\ncover";
const CLIMB_PICTURE: &[u8] = b"\x89PNG\r\n\x1a\nclimb";

/// A world of two routes north from 2 km east of its origin: a flat one and one climbing 4 %.
fn world(dir: &Path, name: &str, version: &str, located: bool) -> PathBuf {
    world_with(dir, name, version, located, None, false)
}

/// A world as [`world`] makes it, ridden only with one of `keys` (`ORQWA_licence_keys`).
pub(crate) fn paid_world(dir: &Path, name: &str, version: &str, keys: &[LicenceKey]) -> PathBuf {
    let sale = Sale { keys, route: None };
    sealed_world(dir, name, version, true, None, false, &sale)
}

/// The route `route` of the world [`paid_world`] makes, sold as a world of its own, as
/// orqwa-worlds packs one: another world id, that route alone, the same points.
pub(crate) fn paid_route_world(dir: &Path, route: &str, keys: &[LicenceKey]) -> PathBuf {
    let sale = Sale {
        keys,
        route: Some(route),
    };
    sealed_world(dir, route, "1.0", true, None, false, &sale)
}

/// What is sold of a world: with `keys`, the whole world or, with `route`, that route of it as a
/// world of its own.
struct Sale<'a> {
    keys: &'a [LicenceKey],
    route: Option<&'a str>,
}

/// A world as [`world`] makes it, with its own map (`ORQWA_map`) if `map` is given, and with
/// `pictures` a cover ([`COVER`]) and the climb's own picture ([`CLIMB_PICTURE`],
/// `ORQWA_route_previews`).
fn world_with(
    dir: &Path,
    name: &str,
    version: &str,
    located: bool,
    map: Option<&serde_json::Value>,
    pictures: bool,
) -> PathBuf {
    let free = Sale {
        keys: &[],
        route: None,
    };
    sealed_world(dir, name, version, located, map, pictures, &free)
}

fn sealed_world(
    dir: &Path,
    name: &str,
    version: &str,
    located: bool,
    map: Option<&serde_json::Value>,
    pictures: bool,
    sale: &Sale<'_>,
) -> PathBuf {
    let folder = dir.join(format!("{name}-{version}"));
    let write = |file: &str, bytes: Vec<u8>| {
        let path = folder.join(file);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, bytes).unwrap();
    };
    let route = |grade: f64| {
        serde_json::to_vec(&json!({"points": (0..=40).map(|i| json!({
            "east": 2000.0, "north": f64::from(i) * 10.0,
            "elevation": 600.0 + f64::from(i) * 10.0 * grade,
            "surface": "ground", "width": 4.0
        })).collect::<Vec<_>>()}))
        .unwrap()
    };
    write("routes/flat.json", route(0.0));
    write("routes/climb.json", route(0.04));
    write("sections/0/lod0.glb", glb());
    if let Some(map) = map {
        write("ext/ORQWA_map/map.json", serde_json::to_vec(map).unwrap());
    }
    if pictures {
        write("preview.png", COVER.to_vec());
        write("ext/ORQWA_route_previews/climb.png", CLIMB_PICTURE.to_vec());
    }
    let countries = if located {
        json!([{"code": "CH", "names": {"en": "Switzerland", "de": "Schweiz"}}])
    } else {
        json!([])
    };
    let mut description = json!({
        "format": 1,
        "id": "0b6c38f4-3f0e-4c47-9a2c-2d36c6a0e2f1",
        "name": name,
        "version": version,
        "licence": "All rights reserved",
        "attribution": ["Geodata © swisstopo (modified)"],
        "created_unix_s": 1_795_000_000,
        "origin": {"lat": 47.09, "lon": 7.16, "located": located},
        "drives_on": "right",
        "environment": {
            "sun": {"elevation_deg": 30, "azimuth_deg": 220, "colour": [1, 0.95, 0.9], "energy": 1.5},
            "ambient": {"colour": [0.6, 0.7, 0.8], "energy": 0.8},
            "sky": {"kind": "atmosphere", "clouds": 0.3}
        },
        "sections": [{"center": [2000.0, 200.0, 600.0], "radius": 300.0,
                      "lods": [{"file": "sections/0/lod0.glb"}]}],
        "routes": [
            {"id": "flat", "name": "Along the lake", "file": "routes/flat.json",
             "countries": countries},
            {"id": "climb", "name": "Up the hill", "file": "routes/climb.json"}
        ]
    });
    if map.is_some() {
        description["extensions_used"] = json!(["ORQWA_map"]);
        description["extensions"] = json!({"ORQWA_map": {"file": "ext/ORQWA_map/map.json"}});
    }
    if pictures {
        description["preview"] = json!("preview.png");
        description["extensions_used"] = json!(["ORQWA_route_previews"]);
        description["extensions"] = json!({"ORQWA_route_previews": {
            "climb": "ext/ORQWA_route_previews/climb.png"
        }});
    }
    if let Some(route) = sale.route {
        // Each route sold on its own is a world of its own.
        let id = if route == "climb" { "2b" } else { "2c" };
        description["id"] = json!(format!("7d1e5b2a-9c34-4f6e-8a1b-3c5d7e9f0a{id}"));
        description["routes"]
            .as_array_mut()
            .unwrap()
            .retain(|entry| entry["id"] == route);
    }
    write("world.json", serde_json::to_vec(&description).unwrap());
    if !sale.keys.is_empty() {
        orqwa_storage::world::add_licence_keys(&folder, sale.keys).unwrap();
    }
    let file = dir.join(format!("{name}-{version}.oqx"));
    let key = orqwa_licence::dev::world_key();
    let sealer = orqwa_storage::world::Sealer {
        key: &key,
        certificate: orqwa_licence::dev::world_certificate(),
    };
    orqwa_storage::world::seal(
        &folder,
        &file,
        &sealer,
        &orqwa_storage::world::Trust::builtin(),
    )
    .unwrap();
    file
}

fn added(app: &mut App) -> Result<PathBuf, String> {
    let events = run_until(app, |e| {
        matches!(e, AppEvent::CourseAdded(_) | AppEvent::Error(_))
    });
    match events.last() {
        Some(AppEvent::CourseAdded(path)) => Ok(path.clone()),
        other => Err(format!("{other:?}")),
    }
}

#[test]
fn a_world_file_is_imported_whole_and_each_route_is_a_ride() {
    let dir = temp_dir("world-import");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Lake", "1.0", true));
    let first = added(&mut app).unwrap();
    assert!(authored::WorldRoute::parse(&first).is_some());

    let courses = app.courses();
    assert_eq!(courses.len(), 2);
    let climb = courses
        .iter()
        .find(|c| c.manifest.name == "Lake – Up the hill")
        .unwrap();
    assert!((climb.manifest.length_m - 400.0).abs() < 1e-6);
    assert!((climb.manifest.max_grade_percent - 4.0).abs() < 1e-6);
    let info = climb.world.as_ref().unwrap();
    assert_eq!(info.licence, "All rights reserved");
    assert_eq!(info.routes, ["Along the lake", "Up the hill"]);
    assert_eq!(climb.manifest.countries, Some(Vec::new()));
    let lake = courses.iter().find(|c| c.path == first).unwrap();
    let countries = lake.manifest.countries.as_ref().unwrap();
    assert_eq!(countries[0].code, "CH");
    assert_eq!(countries[0].names["de"], "Schweiz");

    // A country from one route finds the whole world's card in the offline library.
    let query = CourseQuery {
        kinds: vec![CourseKind::World],
        countries: vec!["CH".into()],
        search: "Schweiz".into(),
        locale: "de_CH".into(),
        view: View {
            group: GroupKey::Country,
            ..View::default()
        },
        ..CourseQuery::default()
    };
    let gallery = app.course_library(&query);
    assert_eq!(gallery.groups.len(), 1);
    assert_eq!(gallery.groups[0].group, Group::Country(Some("CH".into())));
    assert_eq!(gallery.groups[0].label, "Schweiz");
    assert_eq!(gallery.groups[0].cards.len(), 1);
    let card = &gallery.groups[0].cards[0];
    assert_eq!(card.summary.entry.manifest.name, "Lake");
    assert!((card.summary.entry.manifest.length_m - 800.0).abs() < 1e-6);
    assert_eq!(card.routes.len(), 2);
    assert!(card.routes.iter().any(|route| route.entry.path == first));

    // A new version of the same world replaces it; a broken file is refused whole.
    app.import_course(world(&dir, "Lake", "1.1", true));
    added(&mut app).unwrap();
    let courses = app.courses();
    assert_eq!(courses.len(), 2);
    assert_eq!(
        courses[0].world.as_ref().unwrap().version.as_deref(),
        Some("1.1")
    );
    let broken = dir.join("broken.oqx");
    std::fs::write(&broken, b"PK not a world").unwrap();
    app.import_course(broken);
    assert!(added(&mut app).is_err());
    assert_eq!(app.courses().len(), 2);
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

/// Opens a world's route and rides it with the fake trainer; returns the saved activity.
fn ride(app: &mut App, path: PathBuf) -> PathBuf {
    app.open_course(path);
    let events = run_until(app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    let Some(AppEvent::RouteLoaded(summary)) = events.last() else {
        unreachable!()
    };
    assert_eq!(
        summary.elevation_source,
        orqwa_routes::ElevationSource::World
    );
    assert!(!app.build_world(false, WHOLE_WORLD));
    let events = run_until(app, |e| matches!(e, AppEvent::WorldReady { .. }));
    assert!(matches!(
        events.last(),
        Some(AppEvent::WorldReady { chunks: 0, .. })
    ));
    app.connect_trainer(TrainerChoice::Fake(FakeRider {
        power: Watts(250.0),
        cadence: Rpm(90.0),
        heart: None,
    }))
    .unwrap();
    app.start_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)
        .unwrap();
    run_until(app, |e| matches!(e, AppEvent::Connected(_)));
    for _ in 0..120 {
        std::thread::sleep(Duration::from_millis(16));
        app.update(Duration::from_millis(16));
    }
    let state = app.ride_state().unwrap();
    assert!(state.distance.0 > 1.0, "{state:?}");
    let events = app.finish_ride();
    let Some(AppEvent::RideSaved(fit)) = events.first() else {
        panic!("not saved: {events:?}");
    };
    fit.clone()
}

#[test]
fn authored_hairpins_keep_the_rider_and_ghost_on_the_continuous_lane() {
    use orqwa_routes::{LocalProjection, Route, Surface, WorldPoint};
    for side in [-1.0, 1.0] {
        let points: Vec<WorldPoint> = (0..=180)
            .map(|step| {
                let angle = f64::from(step) * std::f64::consts::PI / 180.0;
                WorldPoint {
                    east: side * 8.0 * angle.cos(),
                    north: 8.0 * angle.sin(),
                    elevation: 500.0 + f64::from(step) * 0.02,
                    surface: Surface::Ground,
                }
            })
            .collect();
        let route = Route::from_world(None, (47.09, 7.16), &points).unwrap();
        let widths = authored::road_widths(&route, &vec![5.0; route.points().len()]);
        let projection = LocalProjection::for_route(&route);
        for step in 20..220 {
            let distance = Meters(f64::from(step) * 0.1);
            let at = route.position(distance);
            let centre = projection.project(at.lat, at.lon);
            for ghost in [false, true] {
                let actual = crate::traffic::position(&route, &[], &widths, distance, ghost);
                let offset = 1.25 * if ghost { 0.35 } else { 1.0 };
                let wanted = (
                    centre.0 + at.heading.cos() * offset,
                    centre.1 - at.heading.sin() * offset,
                );
                let error = (actual.0 - wanted.0).hypot(actual.1 - wanted.1);
                assert!(
                    error < 1e-6,
                    "lane pulled off its curve at {} m: {error}",
                    distance.0
                );
            }
        }
    }
}

#[test]
fn a_worlds_route_is_ridden_as_authored_without_building_or_fetching() {
    let dir = temp_dir("world-ride");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.set_keeps_worlds(true).unwrap();
    app.import_course(world(&dir, "Hill", "1.0", true));
    added(&mut app).unwrap();
    let climb = app
        .courses()
        .into_iter()
        .find(|c| c.manifest.name.ends_with("Up the hill"))
        .unwrap();
    let fit = ride(&mut app, climb.path.clone());

    // The authored grade, not a smoothed or corrected one, at the world's own place.
    let route = app.route().unwrap();
    assert!((route.grade_at(Meters(200.0)).0 - 4.0).abs() < 1e-6);
    let start = route.position(Meters(0.0));
    let (east, north) =
        orqwa_routes::LocalProjection::for_route(route).project(start.lat, start.lon);
    assert!((east - 2000.0).abs() < 1e-3 && north.abs() < 1e-3);
    // Kept to the right of the 4 m road's middle.
    let rider = app.rider_position(Meters(100.0), false).unwrap();
    let middle = route.position(Meters(100.0));
    let (mx, _) = orqwa_routes::LocalProjection::for_route(route).project(middle.lat, middle.lon);
    assert!((rider.0 - mx - 1.0).abs() < 0.05, "{rider:?} vs {mx}");

    // Nothing was built, kept or downloaded for it.
    let cache = dir.join("cache");
    for nothing in ["worlds", "terrain", "osm"] {
        assert!(!cache.join(nothing).exists(), "{nothing} in the cache");
    }
    // Records belong to its line.
    let history = app.history();
    assert_eq!(history[0].fit, fit);
    assert_eq!(history[0].record.route_key, climb.manifest.route_key);
    let (_, samples) = orqwa_storage::decode_fit(&std::fs::read(&fit).unwrap()).unwrap();
    assert!(samples.iter().any(|s| s.location.is_some()));
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn rides_on_a_world_not_on_earth_keep_no_positions() {
    let dir = temp_dir("world-unplaced");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Nowhere", "1.0", false));
    let path = added(&mut app).unwrap();
    let fit = ride(&mut app, path);
    let (_, samples) = orqwa_storage::decode_fit(&std::fs::read(&fit).unwrap()).unwrap();
    assert_ne!(samples.len(), 0);
    assert!(samples.iter().all(|s| s.location.is_none()));
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_worlds_routes_keep_their_names_and_go_with_it() {
    let dir = temp_dir("world-delete");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Gone", "1.0", true));
    let path = added(&mut app).unwrap();
    assert!(app.rename_course(&path, "Mine now").is_err());
    let which = authored::WorldRoute::parse(&path).unwrap();
    assert!(which.file.starts_with(app.worlds_dir()));
    app.delete_course(&path).unwrap();
    assert!(!which.file.exists());
    assert_eq!(app.courses().len(), 0);
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_world_route_path_names_its_file_and_route() {
    let which = authored::WorldRoute {
        file: PathBuf::from("/data/worlds/lake-biel.oqx"),
        route: "twann-chasseral".into(),
    };
    assert_eq!(authored::WorldRoute::parse(&which.path()), Some(which));
    for other in [
        "/data/courses/a#b.oqc",
        "/data/worlds/lake.oqx",
        "/data/worlds/lake.oqx#",
    ] {
        assert_eq!(
            authored::WorldRoute::parse(Path::new(other)),
            None,
            "{other}"
        );
    }
}

#[test]
fn a_worlds_route_is_ridden_the_other_way_from_its_end() {
    let dir = temp_dir("world-reversed");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Hill", "1.0", true));
    added(&mut app).unwrap();
    let climb = app
        .courses()
        .into_iter()
        .find(|c| c.manifest.name.ends_with("Up the hill"))
        .unwrap();
    app.open_course(climb.path.clone());
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    let forward_key = app.route().unwrap().key();
    let name = app.route().unwrap().name().map(ToOwned::to_owned);

    app.open_course_reversed(climb.path.clone(), true);
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    let route = app.route().unwrap();
    // Down the authored 4 % from the route's top, as authored otherwise (R283, R316).
    assert!((route.grade_at(Meters(200.0)).0 + 4.0).abs() < 1e-6);
    let start = route.position(Meters(0.0));
    let (east, north) =
        orqwa_routes::LocalProjection::for_route(route).project(start.lat, start.lon);
    // The route's end, 400 m north: where it now starts.
    assert!(
        (east - 2000.0).abs() < 1e-3 && (north - 400.0).abs() < 1e-3,
        "{east} {north}"
    );
    assert_eq!(route.name().map(ToOwned::to_owned), name);
    assert_ne!(route.key(), forward_key);
    assert!(app.loaded_reversed());
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_worlds_own_map_is_its_routes_minimap_offline() {
    // A lake west of the routes, a road beside them and woods to the east, in the world's metres.
    let map = json!({
        "areas": [
            {"cover": "water", "outer": [[[1000, -500], [1900, -500], [1900, 900], [1000, 900]]]},
            {"cover": "forest", "outer": [[[2100, -500], [3000, -500], [3000, 900], [2100, 900]]]}
        ],
        "roads": [{"class": "street", "line": [[1950, -500], [1950, 900]]}]
    });
    let dir = temp_dir("world-map");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world_with(&dir, "Lake", "1.0", true, Some(&map), false));
    added(&mut app).unwrap();
    let flat = app
        .courses()
        .into_iter()
        .find(|c| c.manifest.name.ends_with("Along the lake"))
        .unwrap();
    app.open_course(flat.path);
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    let (land, corridor) = app.minimap().unwrap();
    assert!(land.is_some_and(|land| !land.areas.vertices.is_empty() && !land.lines.is_empty()));
    assert_ne!(corridor.vertices.len(), 0);
    // Drawn from the file alone: nothing was downloaded for it.
    assert!(!dir.join("cache").join("osm").exists());
    app.shutdown();

    // Without the extension the route is shown alone, as before.
    let dir_plain = temp_dir("world-no-map");
    let mut app = App::new(dir_plain.join("data"), dir_plain.join("cache")).unwrap();
    app.import_course(world(&dir_plain, "Plain", "1.0", true));
    added(&mut app).unwrap();
    let flat = app.courses().into_iter().next().unwrap();
    app.open_course(flat.path);
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    let (land, corridor) = app.minimap().unwrap();
    assert!(land.is_none() && corridor.vertices.is_empty());
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
    std::fs::remove_dir_all(dir_plain).unwrap();
}

#[test]
fn a_route_shows_its_own_picture_and_its_world_the_cover() {
    let dir = temp_dir("world-pictures");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world_with(&dir, "Lake", "1.0", true, None, true));
    added(&mut app).unwrap();
    let route = |name: &str| {
        app.courses()
            .into_iter()
            .find(|c| c.manifest.name.ends_with(name))
            .unwrap()
            .path
    };
    let (climb, flat) = (route("Up the hill"), route("Along the lake"));
    // The climb has a picture of its own; the flat route, without one, shows the world's.
    assert_eq!(App::course_preview(&climb).as_deref(), Some(CLIMB_PICTURE));
    assert_eq!(App::course_preview(&flat).as_deref(), Some(COVER));
    // The world's card and page show its cover, whichever route names it.
    assert_eq!(App::world_preview(&climb).as_deref(), Some(COVER));
    assert_eq!(App::world_preview(&flat).as_deref(), Some(COVER));
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

/// The kind of failure `result` reports, if it reports one.
fn refused<T: std::fmt::Debug>(result: Result<T, AppError>) -> Kind {
    match result {
        Err(AppError::Reported(failure)) => failure.kind,
        other => panic!("not refused: {other:?}"),
    }
}

#[test]
fn a_paid_world_is_ridden_only_with_one_of_its_licence_keys() {
    let dir = temp_dir("world-paid");
    let keys: Vec<LicenceKey> = (0..3).map(|_| LicenceKey::generate().unwrap()).collect();
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(paid_world(&dir, "Pass", "1.0", &keys[..2]));
    added(&mut app).unwrap();
    let climb = |app: &App| {
        app.courses()
            .into_iter()
            .find(|c| c.manifest.name.ends_with("Up the hill"))
            .unwrap()
    };
    let info = climb(&app).world.unwrap();
    assert!(info.needs_key && info.locked());
    let path = climb(&app).path;

    // Its page shows the route; the world itself and a ride on it wait for the key.
    app.open_course(path.clone());
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    assert!(!app.build_world(false, WHOLE_WORLD));
    run_until(&mut app, |e| matches!(e, AppEvent::WorldReady { .. }));
    let world = app.authored().unwrap();
    assert!(!world.unlocked());
    world.read("sections/0/lod0.glb");
    assert!(world.take("sections/0/lod0.glb").unwrap().is_err());
    app.connect_trainer(TrainerChoice::Fake(FakeRider {
        power: Watts(250.0),
        cadence: Rpm(90.0),
        heart: None,
    }))
    .unwrap();
    assert_eq!(
        refused(app.start_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)),
        Kind::WorldLocked
    );

    // Typos, another world's key and a key made but not yet listed open nothing.
    assert_eq!(
        refused(app.unlock_world(&path, "hello")),
        Kind::LicenceKeyInvalid
    );
    assert_eq!(
        refused(app.unlock_world(&path, &keys[2].to_string())),
        Kind::LicenceKeyOther
    );
    assert!(climb(&app).world.unwrap().locked());

    // One of its keys, typed in lowercase with spaces, opens it at once and for good.
    let typed = keys[1].to_string().to_lowercase().replace('-', " ");
    app.unlock_world(&path, &typed).unwrap();
    assert!(app.authored().unwrap().unlocked());
    let info = climb(&app).world.unwrap();
    assert!(!info.locked());
    assert_eq!(info.key.as_deref(), Some(keys[1].last_group()));
    app.start_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)
        .unwrap();
    app.finish_ride();

    // A later version lists more keys and still opens with the one kept.
    app.import_course(paid_world(&dir, "Pass", "1.1", &keys));
    added(&mut app).unwrap();
    assert!(!climb(&app).world.unwrap().locked());
    let opened = authored::open(
        &authored::WorldRoute::parse(&path).unwrap(),
        false,
        &dir.join("data"),
    )
    .unwrap();
    assert!(opened.2.unlocked());
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_free_world_needs_no_key() {
    let dir = temp_dir("world-free");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Free", "1.0", true));
    let path = added(&mut app).unwrap();
    let info = app.courses()[0].world.clone().unwrap();
    assert!(!info.needs_key && !info.locked());
    let opened = authored::open(
        &authored::WorldRoute::parse(&path).unwrap(),
        false,
        &dir.join("data"),
    )
    .unwrap();
    assert!(opened.2.unlocked());
    // There is nothing to unlock.
    assert_eq!(
        refused(app.unlock_world(&path, &LicenceKey::generate().unwrap().to_string())),
        Kind::LicenceKeyOther
    );
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_rider_changes_or_removes_the_key_of_a_paid_world() {
    let dir = temp_dir("world-key-change");
    let keys: Vec<LicenceKey> = (0..2).map(|_| LicenceKey::generate().unwrap()).collect();
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(paid_world(&dir, "Pass", "1.0", &keys));
    let path = added(&mut app).unwrap();
    let info = |app: &App| app.courses()[0].world.clone().unwrap();
    app.unlock_world(&path, &keys[0].to_string()).unwrap();
    app.open_course(path.clone());
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    assert!(app.authored().unwrap().unlocked());

    // Another of its keys replaces the one kept; a wrong one leaves it.
    app.unlock_world(&path, &keys[1].to_string()).unwrap();
    assert_eq!(info(&app).key.as_deref(), Some(keys[1].last_group()));
    assert_eq!(
        refused(app.unlock_world(&path, "hello")),
        Kind::LicenceKeyInvalid
    );
    assert_eq!(info(&app).key.as_deref(), Some(keys[1].last_group()));
    assert!(app.authored().unwrap().unlocked());

    // Removed, the world asks for a key again, also the one loaded for its page.
    app.forget_world_key(&path).unwrap();
    assert!(info(&app).locked());
    assert!(!app.authored().unwrap().unlocked());
    app.connect_trainer(TrainerChoice::Fake(FakeRider {
        power: Watts(250.0),
        cadence: Rpm(90.0),
        heart: None,
    }))
    .unwrap();
    assert_eq!(
        refused(app.start_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)),
        Kind::WorldLocked
    );
    // Without a key kept, removing it again removes nothing.
    app.forget_world_key(&path).unwrap();
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

/// The world file `file` split as orqwa-worlds splits one for a shop (R333): `count` pieces of
/// even size, `<name>.<i>of<count>.oqxpart`, in `dir`.
fn pieces(file: &Path, dir: &Path, count: usize) -> Vec<PathBuf> {
    std::fs::create_dir_all(dir).unwrap();
    let bytes = std::fs::read(file).unwrap();
    let stem = file.file_stem().unwrap().to_str().unwrap();
    bytes
        .chunks(bytes.len().div_ceil(count))
        .enumerate()
        .map(|(i, piece)| {
            let path = dir.join(format!("{stem}.{}of{count}.oqxpart", i + 1));
            std::fs::write(&path, piece).unwrap();
            path
        })
        .collect()
}

/// Why the last import was refused.
fn refused_import(app: &mut App) -> crate::failure::Failure {
    let events = run_until(app, |e| {
        matches!(e, AppEvent::CourseAdded(_) | AppEvent::Error(_))
    });
    match events.last() {
        Some(AppEvent::Error(failure)) => failure.clone(),
        other => panic!("not refused: {other:?}"),
    }
}

/// What the library's `worlds/` folder holds, by name.
fn library_files(app: &App) -> Vec<String> {
    let mut names: Vec<String> = std::fs::read_dir(app.worlds_dir())
        .map(|entries| {
            entries
                .filter_map(Result::ok)
                .map(|entry| entry.file_name().to_string_lossy().into_owned())
                .collect()
        })
        .unwrap_or_default();
    names.sort();
    names
}

#[test]
fn a_world_delivered_in_pieces_is_imported_as_the_file_they_were_cut_from() {
    let dir = temp_dir("world-pieces");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    let file = world(&dir, "Lake", "1.0", true);
    let mut picked = pieces(&file, &dir.join("download"), 3);
    picked.swap(0, 2);
    app.import_world_pieces(picked);
    let first = added(&mut app).unwrap();
    assert!(authored::WorldRoute::parse(&first).is_some());
    assert_eq!(app.courses().len(), 2);
    // The sealed file, byte for byte, and nothing else beside it.
    assert_eq!(library_files(&app), ["lake.oqx"]);
    assert_eq!(
        std::fs::read(app.worlds_dir().join("lake.oqx")).unwrap(),
        std::fs::read(&file).unwrap()
    );

    // A new version in pieces replaces it as a whole file does.
    let newer = world(&dir, "Lake", "1.1", true);
    app.import_world_pieces(pieces(&newer, &dir.join("download-1.1"), 2));
    added(&mut app).unwrap();
    assert_eq!(library_files(&app), ["lake.oqx"]);
    assert_eq!(
        app.courses()[0].world.as_ref().unwrap().version.as_deref(),
        Some("1.1")
    );
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn pieces_missing_mixed_or_damaged_are_refused_and_leave_nothing_behind() {
    let dir = temp_dir("world-pieces-refused");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    let lake_file = world(&dir, "Lake", "1.0", true);
    let hill_file = world(&dir, "Hill", "1.0", true);
    let lake = pieces(&lake_file, &dir.join("lake"), 3);
    let hill = pieces(&hill_file, &dir.join("hill"), 3);

    // Some of the pieces only: the rider hears which are missing.
    app.import_world_pieces(vec![lake[1].clone()]);
    let failure = refused_import(&mut app);
    assert_eq!(failure.kind, Kind::MissingPieces);
    assert_eq!(failure.args, ["3", "Lake-1.0.oqx", "1, 3"]);

    // Pieces of two worlds, or a world file among pieces.
    app.import_world_pieces(vec![lake[0].clone(), lake[1].clone(), hill[2].clone()]);
    assert_eq!(refused_import(&mut app).kind, Kind::MixedPieces);
    app.import_world_pieces(vec![lake[0].clone(), hill_file]);
    assert_eq!(refused_import(&mut app).kind, Kind::MixedPieces);

    // A download cut short.
    let short = dir.join("short");
    let cut = pieces(&lake_file, &short, 3);
    let length = std::fs::metadata(&cut[1]).unwrap().len();
    std::fs::File::options()
        .write(true)
        .open(&cut[1])
        .unwrap()
        .set_len(length - 1)
        .unwrap();
    app.import_world_pieces(cut);
    let failure = refused_import(&mut app);
    assert_eq!(failure.kind, Kind::WrongPiece);
    assert_eq!(failure.args, ["2", "Lake-1.0.oqx"]);

    // Damaged within: the joined file is checked as any world file is.
    let damaged = pieces(&lake_file, &dir.join("damaged"), 3);
    let bytes: Vec<u8> = std::fs::read(&damaged[1])
        .unwrap()
        .iter()
        .map(|b| !b)
        .collect();
    std::fs::write(&damaged[1], bytes).unwrap();
    app.import_world_pieces(damaged);
    let failure = refused_import(&mut app);
    assert_eq!(failure.kind, Kind::ImportFile);
    assert_eq!(failure.args, ["Lake-1.0.oqx"]);

    assert_eq!(library_files(&app), Vec::<String>::new());
    assert_eq!(app.courses().len(), 0);
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_paid_world_in_pieces_asks_for_its_key_as_the_whole_file_does() {
    let dir = temp_dir("world-pieces-paid");
    let keys: Vec<LicenceKey> = (0..2).map(|_| LicenceKey::generate().unwrap()).collect();
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    let file = paid_world(&dir, "Pass", "1.0", &keys);
    app.import_world_pieces(pieces(&file, &dir.join("download"), 2));
    let path = added(&mut app).unwrap();
    let info = app.courses()[0].world.clone().unwrap();
    assert!(info.needs_key && info.locked());
    app.unlock_world(&path, &keys[0].to_string()).unwrap();
    assert!(!app.courses()[0].world.clone().unwrap().locked());
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_world_route_can_be_continued_another_day() {
    let dir = temp_dir("world-continuation");
    let mut app = App::new(dir.join("data"), dir.join("cache")).unwrap();
    app.import_course(world(&dir, "Hill", "1.0", true));
    added(&mut app).unwrap();
    let climb = app
        .courses()
        .into_iter()
        .find(|c| c.manifest.name.ends_with("Up the hill"))
        .unwrap();
    app.open_course(climb.path.clone());
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    app.build_world(false, WHOLE_WORLD);
    run_until(&mut app, |e| matches!(e, AppEvent::WorldReady { .. }));
    app.connect_trainer(TrainerChoice::Fake(FakeRider {
        power: Watts(250.0),
        cadence: Rpm(90.0),
        heart: None,
    }))
    .unwrap();
    app.start_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)
        .unwrap();
    run_until(&mut app, |e| matches!(e, AppEvent::Connected(_)));
    for _ in 0..120 {
        std::thread::sleep(Duration::from_millis(16));
        app.update(Duration::from_millis(16));
    }
    assert!(app.can_save_continuation());
    app.finish_ride_remembering(true);
    let point = app
        .continuation_point()
        .expect("point saved on a world route");
    let entry = app
        .courses()
        .into_iter()
        .find(|c| c.path == climb.path)
        .unwrap();
    assert!(app.course_continuation(&entry).is_some());

    app.open_course(climb.path.clone());
    run_until(&mut app, |e| matches!(e, AppEvent::RouteLoaded(_)));
    app.build_world(true, WHOLE_WORLD);
    run_until(&mut app, |e| matches!(e, AppEvent::WorldReady { .. }));
    app.continue_ride(Percent(100.0), DescentMode::Coast, &GhostChoice::None)
        .unwrap();
    let state = app.ride_state().unwrap();
    assert_eq!(state.distance, Meters(point.distance_m));
    assert_eq!(state.ridden, Meters(0.0));
    app.shutdown();
    std::fs::remove_dir_all(dir).unwrap();
}
