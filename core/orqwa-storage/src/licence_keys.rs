//! The licence keys a rider entered for paid worlds (R324, ADR 0043), kept in the data
//! directory, which syncs with the rider's other devices where they sync it:
//!
//! ```text
//! licence-keys.json   {"keys": {"<world id>": "ABCDE-FGHJK-MNPQR-STVWX-YZ012"}}
//! ```
//!
//! By world id, so every version of a world opens with the key entered once.

use std::collections::BTreeMap;
use std::io;
use std::path::Path;

use orqwa_licence::licence_key::LicenceKey;
use serde::{Deserialize, Serialize};

/// The file in the data directory.
pub const FILE: &str = "licence-keys.json";

#[derive(Debug, Default, Serialize, Deserialize)]
struct Stored {
    #[serde(default)]
    keys: BTreeMap<String, String>,
}

fn read(data: &Path) -> Stored {
    std::fs::read(data.join(FILE))
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

/// The key kept for the world `world`, if any. A file that does not read keeps none.
#[must_use]
pub fn stored(data: &Path, world: &str) -> Option<LicenceKey> {
    read(data)
        .keys
        .get(world)
        .and_then(|text| LicenceKey::parse(text))
}

/// Keeps `key` for the world `world`, in place of one kept before.
///
/// # Errors
/// On file system errors; the file stays as it was.
pub fn store(data: &Path, world: &str, key: &LicenceKey) -> io::Result<()> {
    let mut stored = read(data);
    stored.keys.insert(world.to_owned(), key.to_string());
    write(data, &stored)
}

/// Forgets the key kept for the world `world`, if any.
///
/// # Errors
/// On file system errors; the file stays as it was.
pub fn remove(data: &Path, world: &str) -> io::Result<()> {
    let mut stored = read(data);
    if stored.keys.remove(world).is_none() {
        return Ok(());
    }
    write(data, &stored)
}

fn write(data: &Path, stored: &Stored) -> io::Result<()> {
    let text = serde_json::to_vec_pretty(stored)?;
    std::fs::create_dir_all(data)?;
    let partial = data.join(format!("{FILE}.part"));
    std::fs::write(&partial, text)?;
    std::fs::rename(&partial, data.join(FILE))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_are_kept_by_world_and_replaced() {
        let data = std::env::temp_dir().join(format!("orqwa-licence-keys-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&data);
        assert_eq!(stored(&data, "a"), None);
        let first = LicenceKey::generate().unwrap();
        let second = LicenceKey::generate().unwrap();
        store(&data, "a", &first).unwrap();
        store(&data, "b", &second).unwrap();
        assert_eq!(stored(&data, "a"), Some(first));
        store(&data, "a", &second).unwrap();
        assert_eq!(stored(&data, "a"), Some(second.clone()));
        assert_eq!(stored(&data, "b"), Some(second.clone()));
        remove(&data, "a").unwrap();
        remove(&data, "never kept").unwrap();
        assert_eq!(stored(&data, "a"), None);
        assert_eq!(stored(&data, "b"), Some(second));
        std::fs::write(data.join(FILE), b"not json").unwrap();
        assert_eq!(stored(&data, "a"), None);
        std::fs::remove_dir_all(data).unwrap();
    }
}
