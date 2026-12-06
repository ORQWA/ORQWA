//! Worlds authored outside ORQWA (R282–R285, ADR 0042): world files in the library's
//! `worlds/` folder, each of their routes a ride of its own. A route is known to the rest of the
//! app by a path, `<world file>#<route id>`, so the library, the course page and the rides on it
//! need no second way to name what is ridden.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::SystemTime;

use orqwa_routes::{Route, Surface, WorldPoint};
use orqwa_storage::course::Manifest;
use orqwa_storage::world::{self, DrivesOn, InstanceGroup, WorldFile, pieces};
use tracing::warn;

use crate::CourseEntry;
use crate::failure::{Failure, Kind};

pub mod copies;
pub mod cutout;
pub mod licence;

/// The world file format, for the scene to read descriptions with.
pub use orqwa_storage::world::{ASSET_FADE, Description, Lod, Sky};

/// Between a world file's path and a route's id in the path naming a world's route.
const ROUTE_MARK: char = '#';
/// The road's width where the author gives none (docs/world-files.md).
const DEFAULT_WIDTH: f64 = 5.0;

/// A route of a world file, as the library names it.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct WorldRoute {
    /// The world file.
    pub file: PathBuf,
    /// The route's id in it.
    pub route: String,
}

impl WorldRoute {
    /// The world route `path` names, if it names one.
    #[must_use]
    pub fn parse(path: &Path) -> Option<Self> {
        let text = path.to_str()?;
        let (file, route) = text.rsplit_once(ROUTE_MARK)?;
        let file = PathBuf::from(file);
        (file
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case(world::EXTENSION))
            && !route.is_empty())
        .then(|| Self {
            file,
            route: route.to_owned(),
        })
    }

    /// The path naming this route.
    #[must_use]
    pub fn path(&self) -> PathBuf {
        let mut text = self.file.clone().into_os_string();
        text.push(format!("{ROUTE_MARK}{}", self.route));
        PathBuf::from(text)
    }
}

/// What the library tells of a world's route beyond a course's manifest.
#[derive(Debug, Clone, PartialEq)]
pub struct WorldInfo {
    /// The world's id, the same in all its versions.
    pub id: String,
    /// The world's name.
    pub world: String,
    /// The author's version of the world.
    pub version: Option<String>,
    /// Who made or sells it.
    pub publisher: Option<String>,
    /// Its licence.
    pub licence: String,
    /// The names of all its routes, deleted with it.
    pub routes: Vec<String>,
    /// Whether it is ridden only with a licence key (R324).
    pub needs_key: bool,
    /// The last group of the key this device keeps for it, if it needs one and one was
    /// entered: [`App::courses`](crate::App::courses) fills it in.
    pub key: Option<String>,
}

impl WorldInfo {
    /// Whether it needs a licence key this device does not have.
    #[must_use]
    pub fn locked(&self) -> bool {
        self.needs_key && self.key.is_none()
    }
}

/// A world's route opened for riding.
#[derive(Debug)]
pub struct Authored {
    /// The world file.
    pub file: WorldFile,
    /// The route's id.
    pub route: String,
    /// The road's width at each of the route's points, metres.
    pub widths: Vec<f64>,
    /// Parts of the world read for the scene, until it takes them.
    parts: Mutex<HashMap<String, Result<Part, String>>>,
    /// Parts asked for and not taken yet.
    asked: Mutex<HashSet<String>>,
    /// Whether this device may ride it: no key needed, or the key kept here opens it (R324).
    unlocked: AtomicBool,
}

/// A part of a world read for the scene.
#[derive(Debug)]
pub enum Part {
    /// A `.glb` or an image, as the file holds it.
    Bytes(Vec<u8>),
    /// The copies of assets an `instances` file places.
    Instances(Vec<InstanceGroup>),
}

impl Authored {
    /// Whether rides on it keep their positions (R283).
    #[must_use]
    pub fn located(&self) -> bool {
        self.file.description().origin.located
    }

    /// Whether this device may ride it (R324).
    #[must_use]
    pub fn unlocked(&self) -> bool {
        self.unlocked.load(Ordering::Relaxed)
    }

    /// Notes the key the rider just entered for it.
    pub(crate) fn unlock(&self) {
        self.unlocked.store(true, Ordering::Relaxed);
    }

    /// Notes that the rider removed its key from this device.
    pub(crate) fn lock(&self) {
        self.unlocked.store(false, Ordering::Relaxed);
    }

    /// Notes that the scene wants the part `name`; false if it was asked for already.
    pub(crate) fn ask(&self, name: &str) -> bool {
        lock(&self.asked).insert(name.to_owned())
    }

    /// Reads the part `name`, for [`Authored::take`]: slow, run on a worker.
    pub(crate) fn read(&self, name: &str) {
        // The format names each kind of part by its extension (docs/world-files.md).
        let extension = Path::new(name).extension().and_then(|e| e.to_str());
        // The route and its page are free to see; the world itself opens with its key.
        let part = match extension {
            _ if !self.unlocked() => Err(world::WorldError::Invalid(
                "the world needs its licence key".to_owned(),
            )),
            Some("bin") => self.file.instances(name).map(Part::Instances),
            Some("glb") => self.file.glb(name).map(Part::Bytes),
            _ => self.file.image(name).map(Part::Bytes),
        };
        lock(&self.parts).insert(name.to_owned(), part.map_err(|e| e.to_string()));
    }

    /// The part `name` once it is read, handed over once: the scene asks again for one it let
    /// go of.
    #[must_use]
    pub fn take(&self, name: &str) -> Option<Result<Part, String>> {
        let part = lock(&self.parts).remove(name)?;
        lock(&self.asked).remove(name);
        Some(part)
    }
}

fn lock<T>(mutex: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    mutex
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// A world's route opened: the route as authored, whether traffic keeps left at each of its
/// points, the world itself and the route's name in the library.
pub type Opened = (Route, Vec<Option<bool>>, Authored, String);

/// What the library has read of each world file: its modification time, size and routes.
type Read = HashMap<PathBuf, (SystemTime, u64, Vec<CourseEntry>)>;

/// The roots and withdrawals world files are checked against: those built into this ORQWA
/// (ADR 0043).
#[must_use]
pub fn trust() -> world::Trust {
    world::Trust::builtin()
}

/// Opens the route `which` of a world file for riding, the other way if `reversed` (R316),
/// unlocked if it needs no licence key or `data` keeps one that opens it (R324).
///
/// # Errors
/// A readable message if the file or its route cannot be read.
pub fn open(which: &WorldRoute, reversed: bool, data: &Path) -> Result<Opened, String> {
    let file = WorldFile::open(&which.file, &trust()).map_err(|e| e.to_string())?;
    let unlocked = licence::opening(&file, data).is_ok();
    let (route, widths, name) = route_of(&file, &which.route, reversed)?;
    let left = file.description().drives_on == DrivesOn::Left;
    let driving_left = vec![Some(left); route.points().len()];
    Ok((
        route,
        driving_left,
        Authored {
            file,
            route: which.route.clone(),
            widths,
            parts: Mutex::new(HashMap::new()),
            asked: Mutex::new(HashSet::new()),
            unlocked: AtomicBool::new(unlocked),
        },
        name,
    ))
}

/// The route `id` of an open world file: as authored, or from its end back to its start if
/// `reversed`, the road's width at each of its points, and its name in the library.
fn route_of(
    file: &WorldFile,
    id: &str,
    reversed: bool,
) -> Result<(Route, Vec<f64>, String), String> {
    let entry = file
        .description()
        .route(id)
        .ok_or_else(|| format!("the world has no route {id}"))?;
    let mut points = file.route(id).map_err(|e| e.to_string())?;
    if reversed {
        points.points.reverse();
    }
    let origin = file.description().origin;
    let name = display_name(file.description(), &entry.name);
    let route = Route::from_world(
        Some(name.clone()),
        (origin.lat, origin.lon),
        &points.points.iter().map(world_point).collect::<Vec<_>>(),
    )
    .map_err(|e| e.to_string())?;
    let widths = widths(&route, &points.points);
    Ok((route, widths, name))
}

fn world_point(point: &world::RoutePoint) -> WorldPoint {
    WorldPoint {
        east: point.east,
        north: point.north,
        elevation: point.elevation,
        surface: match point.surface {
            world::Surface::Ground => Surface::Ground,
            world::Surface::Bridge => Surface::Bridge,
            world::Surface::Tunnel => Surface::Tunnel,
        },
    }
}

/// The road's width at each point of `route`: the authored width of the stretch it lies on.
fn widths(route: &Route, points: &[world::RoutePoint]) -> Vec<f64> {
    let mut along = Vec::with_capacity(points.len());
    let mut travelled = 0.0;
    for (index, point) in points.iter().enumerate() {
        if index > 0 {
            let before = &points[index - 1];
            travelled += (point.east - before.east).hypot(point.north - before.north);
        }
        along.push((travelled, point.width.unwrap_or(DEFAULT_WIDTH)));
    }
    route
        .points()
        .iter()
        .map(|p| {
            let at = along.partition_point(|(d, _)| *d <= p.distance.0 + 1e-6);
            along[at.saturating_sub(1)].1
        })
        .collect()
}

/// A route's name in the library: the world's and the route's, or the route's alone where it
/// is the world's only one and named like it.
fn display_name(world: &Description, route: &str) -> String {
    if world.routes.len() == 1 && route == world.name {
        route.to_owned()
    } else {
        format!("{} – {route}", world.name)
    }
}

/// The world files in `dir`, each route of each an entry, read once per file version.
#[derive(Debug, Default)]
pub struct Library {
    read: Mutex<Read>,
}

impl Library {
    /// The routes of the world files in `dir`. Unreadable files are skipped.
    #[must_use]
    pub fn entries(&self, dir: &Path) -> Vec<CourseEntry> {
        let Ok(listing) = std::fs::read_dir(dir) else {
            return Vec::new();
        };
        let mut read = lock(&self.read);
        let mut entries = Vec::new();
        let mut present = Vec::new();
        for path in listing.filter_map(Result::ok).map(|entry| entry.path()) {
            if path.extension().is_none_or(|e| e != world::EXTENSION) {
                continue;
            }
            let Ok(metadata) = std::fs::metadata(&path) else {
                continue;
            };
            let version = (
                metadata.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                metadata.len(),
            );
            present.push(path.clone());
            if let Some((modified, size, known)) = read.get(&path)
                && (*modified, *size) == version
            {
                entries.extend(known.iter().cloned());
                continue;
            }
            match routes_of(&path) {
                Ok(known) => {
                    entries.extend(known.iter().cloned());
                    read.insert(path, (version.0, version.1, known));
                }
                Err(error) => warn!(path = %path.display(), %error, "skipping world"),
            }
        }
        read.retain(|path, _| present.contains(path));
        entries
    }
}

/// Each route of the world file at `path`, as the library lists it.
pub(crate) fn routes_of(path: &Path) -> Result<Vec<CourseEntry>, String> {
    let file = WorldFile::open(path, &trust()).map_err(|e| e.to_string())?;
    let description = file.description();
    let info = WorldInfo {
        id: description.id.clone(),
        world: description.name.clone(),
        version: description.version.clone(),
        publisher: description.publisher.clone(),
        licence: description.licence.clone(),
        routes: description.routes.iter().map(|r| r.name.clone()).collect(),
        needs_key: description.needs_licence_key(),
        key: None,
    };
    description
        .routes
        .iter()
        .map(|entry| {
            let which = WorldRoute {
                file: path.to_owned(),
                route: entry.id.clone(),
            };
            let (route, _, name) = route_of(&file, &entry.id, false)?;
            Ok(CourseEntry {
                path: which.path(),
                manifest: manifest(description, entry, &route, name),
                world: Some(info.clone()),
            })
        })
        .collect()
}

/// What a course's manifest would say of a world's route.
fn manifest(
    world: &Description,
    entry: &world::RouteEntry,
    route: &Route,
    name: String,
) -> Manifest {
    Manifest {
        format: orqwa_storage::course::FORMAT_VERSION,
        generator: world
            .publisher
            .clone()
            .unwrap_or_else(|| "ORQWA World".to_owned()),
        name,
        length_m: route.length().0,
        elevation_gain_m: route.elevation_gain().0,
        max_grade_percent: route.max_grade().0,
        created_unix_s: world.created_unix_s,
        attribution: world.attribution.clone(),
        route_key: Some(route.key()),
        track: crate::thin(&crate::view::track(route, crate::PREVIEW_POINTS)),
        profile: crate::thin(&crate::view::elevation_profile(
            route,
            crate::PREVIEW_POINTS,
        )),
        video: None,
        // The author supplies them: importing a world never fetches map data.
        countries: Some(entry.countries.clone()),
        map_detail: Vec::new(),
    }
}

/// The picture of the world file at `path`, if it has one.
#[must_use]
pub fn preview(path: &Path) -> Option<Vec<u8>> {
    world_preview(&WorldFile::open(path, &trust()).ok()?)
}

/// The picture of the route `which`: its own (`ORQWA_route_previews`), else its world's. An
/// unreadable picture of its own falls back to the world's, as an optional extension does.
#[must_use]
pub fn route_preview(which: &WorldRoute) -> Option<Vec<u8>> {
    let file = WorldFile::open(&which.file, &trust()).ok()?;
    match file.route_preview(&which.route) {
        Ok(Some(png)) => return Some(png),
        Ok(None) => {}
        Err(error) => warn!(%error, "the route's own picture cannot be read; showing the world's"),
    }
    world_preview(&file)
}

fn world_preview(file: &WorldFile) -> Option<Vec<u8>> {
    let name = file.description().preview.clone()?;
    file.image(&name).ok()
}

/// Copies a world file into `dir` and checks the copy, so a file changed while it is copied
/// never enters the library: a new version of a world already there (by its id) replaces it,
/// under the same name. Returns where it is.
///
/// # Errors
/// A readable message if the file breaks the format or cannot be copied.
pub fn import(from: &Path, dir: &Path) -> Result<PathBuf, String> {
    let trust = &trust();
    let description = world::read_description(from, trust).map_err(|e| e.to_string())?;
    std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let to = library_path(&description, dir, trust).map_err(|e| e.to_string())?;
    let partial = to.with_extension("oqx.part");
    std::fs::copy(from, &partial).map_err(|e| e.to_string())?;
    let copied = world::validate(&partial, trust)
        .map_err(|e| e.to_string())
        .and_then(|copied| {
            if copied.id == description.id {
                Ok(())
            } else {
                Err("the file changed while it was imported".to_owned())
            }
        });
    if let Err(error) = copied {
        let _ = std::fs::remove_file(&partial);
        return Err(error);
    }
    std::fs::rename(&partial, &to).map_err(|e| {
        let _ = std::fs::remove_file(&partial);
        e.to_string()
    })?;
    Ok(to)
}

/// Where the world `description` goes in the library `dir`: over the world already there with
/// its id, a new version replacing it under the same name, else under a name of its own.
fn library_path(
    description: &world::Description,
    dir: &Path,
    trust: &world::Trust,
) -> std::io::Result<PathBuf> {
    let existing = std::fs::read_dir(dir)?
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|p| p.extension().is_some_and(|e| e == world::EXTENSION))
        .find(|p| world::read_description(p, trust).is_ok_and(|d| d.id == description.id));
    Ok(existing.unwrap_or_else(|| {
        let slug = orqwa_storage::slug(&description.name, "world");
        let mut path = dir.join(format!("{slug}.{}", world::EXTENSION));
        let mut n = 1;
        while path.exists() {
            n += 1;
            path = dir.join(format!("{slug}-{n}.{}", world::EXTENSION));
        }
        path
    }))
}

/// Joins the pieces of a world file delivered in pieces (R333) into `dir`, in order, and checks
/// the joined file as [`import`] checks a whole one before it enters the library. Pieces that
/// are missing, of other downloads or cut short are refused before anything is copied, and
/// nothing of a refused import stays behind. Returns where the world is.
///
/// # Errors
/// What the rider can do about it: pick the missing pieces, only one world's, or download a
/// piece again; else why the joined file cannot be imported.
pub fn import_pieces(pieces: &[PathBuf], dir: &Path) -> Result<PathBuf, Failure> {
    let (last, ordered) = pieces::in_order(pieces).map_err(|e| refused_pieces(&e))?;
    let file = last.file_name();
    let failed = |error: &dyn std::fmt::Display| Failure::new(Kind::ImportFile, error).arg(&file);
    std::fs::create_dir_all(dir).map_err(|e| failed(&e))?;
    // Named by the pieces until the joined file says which world it is; never listed, as the
    // library lists only `.oqx` files.
    let partial = dir.join(format!("{}.joining.{}.part", last.world, world::EXTENSION));
    let _ = std::fs::remove_file(&partial);
    let placed = pieces::join(&last, &ordered, &partial)
        .map_err(|e| refused_pieces(&e))
        .and_then(|()| {
            let trust = &trust();
            let description = world::validate(&partial, trust).map_err(|e| failed(&e))?;
            let to = library_path(&description, dir, trust).map_err(|e| failed(&e))?;
            std::fs::rename(&partial, &to).map_err(|e| failed(&e))?;
            Ok(to)
        });
    if placed.is_err() {
        let _ = std::fs::remove_file(&partial);
    }
    placed
}

/// The failure to show for pieces that cannot be joined, naming the world file they make.
fn refused_pieces(error: &pieces::PiecesError) -> Failure {
    use pieces::PiecesError as E;
    match error {
        E::Missing {
            file,
            count,
            missing,
        } => {
            let missing: Vec<String> = missing.iter().map(u32::to_string).collect();
            Failure::new(Kind::MissingPieces, error)
                .arg(count)
                .arg(file)
                .arg(missing.join(", "))
        }
        E::NotAPiece(_) | E::Mixed(..) | E::Twice { .. } => Failure::new(Kind::MixedPieces, error),
        E::Size { file, index, .. } | E::Changed { file, index } => {
            Failure::new(Kind::WrongPiece, error).arg(index).arg(file)
        }
        E::TooLarge(file) => Failure::new(Kind::ImportFile, error).arg(file),
        E::Io(_) => Failure::new(Kind::ImportFile, error),
    }
}

/// The rider's position across a world's road: its width at each point of the route, along
/// the line down its middle.
#[must_use]
pub fn road_widths(route: &Route, widths: &[f64]) -> orqwa_world::RoadWidths {
    let projection = orqwa_routes::LocalProjection::for_route(route);
    let along: Vec<([f64; 3], f64)> = route
        .points()
        .iter()
        .zip(widths)
        .map(|(p, &width)| {
            let (east, north) = projection.project(p.lat, p.lon);
            ([east, p.elevation.0, -north], width)
        })
        .collect();
    orqwa_world::RoadWidths::along(&along)
}
