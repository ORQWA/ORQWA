//! Licence keys riders entered for paid worlds (R323, ADR 0043): checked offline against the
//! hashes the world carries, and kept on this device in `licence-keys.json` by world id, so a
//! new version of the world opens with the same key. A key opens its world on any number of
//! devices; group rides tell the organizer a per-ride tag of it (R324).

use std::path::Path;

use orqwa_storage::licence_keys::{self, FILE};
use orqwa_storage::world::{KeyHash, LicenceKey, Revocations, WorldFile};

use crate::failure::{Failure, Kind};

/// The key this device keeps for the world `world`, unless this release has withdrawn it: a
/// withdrawn key is no key, and the world asks for another (R326).
#[must_use]
pub fn stored(data: &Path, world: &str) -> Option<LicenceKey> {
    kept(data, world, super::trust().revocations())
}

fn kept(data: &Path, world: &str, withdrawn: &Revocations) -> Option<LicenceKey> {
    licence_keys::stored(data, world).filter(|key| !withdrawn.licence_key(world, &key.hash(world)))
}

/// Forgets the key this device keeps for the world `world`: it asks for one again.
///
/// # Errors
/// A [`Kind::SaveFile`] failure if the keys cannot be written.
pub fn forget(data: &Path, world: &str) -> Result<(), Failure> {
    licence_keys::remove(data, world).map_err(|error| Failure::new(Kind::SaveFile, error).arg(FILE))
}

/// Why `key` does not open `file`, if it does not.
fn refusal(file: &WorldFile, key: &LicenceKey) -> Option<Failure> {
    let id = &file.description().id;
    let hash = key.hash(id);
    let listed = match file.licence_keys() {
        Ok(list) => list.is_some_and(|list| list.contains(&hash)),
        Err(error) => return Some(Failure::new(Kind::ReadFile, error).arg(file.path().display())),
    };
    if !listed {
        return Some(Failure::new(
            Kind::LicenceKeyOther,
            "not in the world's list",
        ));
    }
    if super::trust().revocations().licence_key(id, &hash) {
        return Some(Failure::new(Kind::LicenceKeyWithdrawn, "withdrawn"));
    }
    None
}

/// The hash of the key that opens `file` on this device: `Ok(None)` for a world ridden without
/// one.
///
/// # Errors
/// A [`Kind::WorldLocked`] failure if the world needs a key and this device has none that
/// opens it.
pub fn opening(file: &WorldFile, data: &Path) -> Result<Option<KeyHash>, Failure> {
    let description = file.description();
    if !description.needs_licence_key() {
        return Ok(None);
    }
    let locked = |details: &str| Failure::new(Kind::WorldLocked, details).arg(&description.name);
    let key = stored(data, &description.id).ok_or_else(|| locked("no key entered"))?;
    match refusal(file, &key) {
        None => Ok(Some(key.hash(&description.id))),
        Some(why) => Err(locked(&why.details)),
    }
}

/// Checks the key the rider typed as `text` against `file` and keeps it on this device.
///
/// # Errors
/// A failure saying why it does not open the world: not a key, another world's, withdrawn.
pub fn unlock(file: &WorldFile, data: &Path, text: &str) -> Result<(), Failure> {
    let key = LicenceKey::parse(text)
        .ok_or_else(|| Failure::new(Kind::LicenceKeyInvalid, "not 25 base32 symbols"))?;
    if let Some(why) = refusal(file, &key) {
        return Err(why);
    }
    licence_keys::store(data, &file.description().id, &key)
        .map_err(|error| Failure::new(Kind::SaveFile, error).arg(FILE))
}

#[cfg(test)]
mod tests {
    use orqwa_storage::world::WithdrawnLicenceKey;

    use super::*;

    #[test]
    fn a_withdrawn_key_is_kept_as_none() {
        let data = crate::tests::temp_dir("withdrawn-key");
        let world = "0b6c38f4-3f0e-4c47-9a2c-2d36c6a0e2f1";
        let key = LicenceKey::generate().unwrap();
        licence_keys::store(&data, world, &key).unwrap();
        let none = Revocations::default();
        assert_eq!(kept(&data, world, &none), Some(key.clone()));
        let withdrawn = Revocations {
            licence_keys: vec![WithdrawnLicenceKey {
                world: world.to_owned(),
                hash: key.hash(world).hex(),
            }],
            ..Revocations::default()
        };
        assert_eq!(kept(&data, world, &withdrawn), None);
        forget(&data, world).unwrap();
        assert_eq!(kept(&data, world, &none), None);
        std::fs::remove_dir_all(data).unwrap();
    }
}
