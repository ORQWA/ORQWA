//! Adds licence keys to a world's folder before it is sealed (`ORQWA_licence_keys`,
//! `docs/world-files.md`). The list only grows: every key sold opens every later version of
//! the world.

use std::path::Path;

use orqwa_licence::licence_key::{KeyList, LicenceKey};
use serde_json::{Value, json};

use super::{DESCRIPTION, LICENCE_KEYS, WorldError, description_of, invalid, uuid};

/// Where the list lies in a world's folder and archive.
const LIST: &str = "ext/ORQWA_licence_keys/keys.bin";

/// Adds the hashes of `keys` to the licence key list of the world in `folder`, and makes the
/// world's `world.json` require the extension. Returns how many keys the list holds now.
///
/// # Errors
/// [`WorldError`] if `world.json` or the list cannot be read or written or breaks the format,
/// or a key is listed already.
pub fn add_licence_keys(folder: &Path, keys: &[LicenceKey]) -> Result<usize, WorldError> {
    let description_path = folder.join(DESCRIPTION);
    let bytes = std::fs::read(&description_path)?;
    let mut text: Value =
        serde_json::from_slice(&bytes).map_err(|e| invalid(format!("{DESCRIPTION}: {e}")))?;
    let id = text["id"]
        .as_str()
        .ok_or_else(|| invalid(format!("{DESCRIPTION}: no id")))?
        .to_owned();

    let list_path = folder.join(LIST);
    let list = grown(&list_path, &id, keys)?;

    for field in ["extensions_used", "extensions_required"] {
        let names = text[field].as_array_mut();
        match names {
            Some(names) if names.iter().any(|n| n == LICENCE_KEYS) => {}
            Some(names) => names.push(LICENCE_KEYS.into()),
            None => text[field] = json!([LICENCE_KEYS]),
        }
    }
    if !text["extensions"].is_object() {
        text["extensions"] = json!({});
    }
    text["extensions"][LICENCE_KEYS] = json!({ "file": LIST });
    let mut written =
        serde_json::to_vec_pretty(&text).map_err(|e| invalid(format!("{DESCRIPTION}: {e}")))?;
    written.push(b'\n');
    // Checked before anything is written: the folder stays as it was if the world is broken.
    description_of(&written)?;

    write(&list_path, &list)?;
    std::fs::write(&description_path, written)?;
    Ok(list.len())
}

/// Adds the hashes of `keys` to the licence key list at `list`, made if missing, for the world
/// `world_id`: a list kept outside the world's folder, which a build copies in and declares.
/// Returns how many keys it holds now.
///
/// # Errors
/// [`WorldError`] if `world_id` is not a UUID, the list cannot be read or written or breaks
/// its format, or a key is listed already.
pub fn add_to_licence_list(
    list: &Path,
    world_id: &str,
    keys: &[LicenceKey],
) -> Result<usize, WorldError> {
    if !uuid(world_id) {
        return Err(invalid(format!("{world_id:?} is not a world id")));
    }
    let grown = grown(list, world_id, keys)?;
    write(list, &grown)?;
    Ok(grown.len())
}

/// The list at `path`, or a new one, with `keys` added for the world `id`.
fn grown(path: &Path, id: &str, keys: &[LicenceKey]) -> Result<KeyList, WorldError> {
    let name = path.display();
    let mut list = match std::fs::read(path) {
        Ok(bytes) => KeyList::parse(&bytes).map_err(|e| invalid(format!("{name}: {e}")))?,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => KeyList::default(),
        Err(error) => return Err(error.into()),
    };
    list.add(keys.iter().map(|key| key.hash(id)))
        .map_err(|e| invalid(format!("{name}: {e}")))?;
    Ok(list)
}

/// Writes `list` to `path` through a partial file, so a failed write leaves the old list.
fn write(path: &Path, list: &KeyList) -> Result<(), WorldError> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        std::fs::create_dir_all(parent)?;
    }
    let partial = path.with_extension("bin.part");
    std::fs::write(&partial, list.to_bytes())?;
    std::fs::rename(&partial, path)?;
    Ok(())
}
