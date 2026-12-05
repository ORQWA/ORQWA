//! Licence keys for paid worlds, checked offline (ADR 0043, amendment 2026-12-03).
//!
//! The maintainers make far more random keys for a world than they sell, keep them offline and
//! hand them to the shop a batch at a time; the shop gives one to each buyer. The world carries
//! only the keys' hashes, so ORQWA checks a key without a server, and a hash gives no key away.
//! A key opens its world on any number of devices: the only limit is in group rides, where two
//! riders cannot use the same key ([`KeyHash::in_ride`]).

use crate::LicenceError;

/// Symbols in a key: 25 of Crockford's base32, 125 random bits.
pub const SYMBOLS: usize = 25;
/// Symbols between dashes as a key is shown.
const GROUP: usize = 5;
/// Crockford's base32: no I, L, O or U, so a key read aloud or retyped stays unambiguous.
const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
/// Bytes of a key's hash.
pub const HASH_BYTES: usize = 32;
/// Most hashes in one world's list: 128 MiB, far beyond any sale.
pub const MAX_KEYS: usize = 1 << 22;
const LIST_MAGIC: &[u8; 4] = b"OQXK";
const LIST_VERSION: u32 = 1;
const LIST_HEADER: usize = 12;

/// A licence key as a buyer types it, in canonical form: 25 symbols, uppercase.
#[derive(Clone, PartialEq, Eq)]
pub struct LicenceKey(String);

impl std::fmt::Debug for LicenceKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        // Keys are secrets: a log names one by its last group only.
        write!(f, "LicenceKey(…{})", self.last_group())
    }
}

impl std::fmt::Display for LicenceKey {
    /// In groups of five, as the shop hands it out: `ABCDE-FGHJK-…`.
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        for (index, group) in self.0.as_bytes().chunks(GROUP).enumerate() {
            if index > 0 {
                f.write_str("-")?;
            }
            f.write_str(std::str::from_utf8(group).map_err(|_| std::fmt::Error)?)?;
        }
        Ok(())
    }
}

impl LicenceKey {
    /// A new random key.
    ///
    /// # Errors
    /// [`LicenceError::Random`] if the system has no secure random source.
    pub fn generate() -> Result<Self, LicenceError> {
        let bytes: [u8; 16] = crate::random()?;
        let bits = u128::from_be_bytes(bytes);
        let symbols = (0..SYMBOLS)
            .map(|i| char::from(ALPHABET[((bits >> (5 * i)) & 31) as usize]))
            .collect();
        Ok(Self(symbols))
    }

    /// The key `text` names, however it was typed: in any case, with dashes, spaces or line
    /// breaks, and with the letters Crockford's base32 reads as digits (O for 0, I and L for 1).
    /// `None` for anything else.
    #[must_use]
    pub fn parse(text: &str) -> Option<Self> {
        let mut symbols = String::with_capacity(SYMBOLS);
        for c in text.chars() {
            if c == '-' || c.is_whitespace() {
                continue;
            }
            let c = match c.to_ascii_uppercase() {
                'O' => '0',
                'I' | 'L' => '1',
                c => c,
            };
            if !c.is_ascii() || !ALPHABET.contains(&(c as u8)) || symbols.len() == SYMBOLS {
                return None;
            }
            symbols.push(c);
        }
        (symbols.len() == SYMBOLS).then_some(Self(symbols))
    }

    /// The last five symbols: enough for a rider to tell their keys apart, too few to use.
    #[must_use]
    pub fn last_group(&self) -> &str {
        &self.0[SYMBOLS - GROUP..]
    }

    /// The key's hash for the world `world_id`: a key belongs to one world.
    #[must_use]
    pub fn hash(&self, world_id: &str) -> KeyHash {
        KeyHash(digest(&[
            b"ORQWA licence key 1\0",
            world_id.to_ascii_lowercase().as_bytes(),
            b"\0",
            self.0.as_bytes(),
        ]))
    }
}

/// What a world's list holds of a key: SHA-512 of the key and the world's id, cut to 32 bytes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct KeyHash(pub [u8; HASH_BYTES]);

impl KeyHash {
    /// What a rider's ORQWA tells the group of their key for the ride `ride`: the same for two
    /// riders with the same key, so the organizer refuses the second, and nothing that could be
    /// used outside this ride or traced back to the key.
    #[must_use]
    pub fn in_ride(&self, ride: &[u8]) -> [u8; HASH_BYTES] {
        digest(&[b"ORQWA licence in a group ride 1\0", ride, &self.0])
    }

    /// Lowercase hexadecimal, as `revocations.json` lists withdrawn keys.
    #[must_use]
    pub fn hex(&self) -> String {
        crate::hex(&self.0)
    }
}

fn digest(parts: &[&[u8]]) -> [u8; HASH_BYTES] {
    let mut context = aws_lc_rs::digest::Context::new(&aws_lc_rs::digest::SHA512);
    for part in parts {
        context.update(part);
    }
    let mut hash = [0; HASH_BYTES];
    hash.copy_from_slice(&context.finish().as_ref()[..HASH_BYTES]);
    hash
}

/// The hashes of every key made for a world, sorted: `ext/ORQWA_licence_keys/keys.bin`.
///
/// ```text
/// "OQXK"   4 bytes
/// version  u32 little-endian = 1
/// count    u32 little-endian
/// count × 32 bytes, strictly ascending
/// ```
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct KeyList(Vec<KeyHash>);

impl KeyList {
    /// Reads a list, refusing one that breaks the format.
    ///
    /// # Errors
    /// [`LicenceError::Invalid`] saying what is wrong.
    pub fn parse(bytes: &[u8]) -> Result<Self, LicenceError> {
        let bad = |what: &str| LicenceError::Invalid(format!("licence key list: {what}"));
        let header = bytes.get(..LIST_HEADER).ok_or_else(|| bad("too short"))?;
        if &header[..4] != LIST_MAGIC {
            return Err(bad("not a list of keys"));
        }
        let word = |at: usize| {
            u32::from_le_bytes([header[at], header[at + 1], header[at + 2], header[at + 3]])
        };
        if word(4) != LIST_VERSION {
            return Err(bad("unknown version"));
        }
        let count = usize::try_from(word(8)).map_err(|_| bad("too many keys"))?;
        if count > MAX_KEYS {
            return Err(bad("too many keys"));
        }
        let body = &bytes[LIST_HEADER..];
        if body.len() != count * HASH_BYTES {
            return Err(bad("its length does not match its count"));
        }
        let hashes: Vec<KeyHash> = body
            .as_chunks::<HASH_BYTES>()
            .0
            .iter()
            .map(|hash| KeyHash(*hash))
            .collect();
        if hashes.windows(2).any(|pair| pair[0] >= pair[1]) {
            return Err(bad("not strictly sorted"));
        }
        Ok(Self(hashes))
    }

    /// The list's bytes.
    #[must_use]
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(LIST_HEADER + self.0.len() * HASH_BYTES);
        out.extend_from_slice(LIST_MAGIC);
        out.extend_from_slice(&LIST_VERSION.to_le_bytes());
        // `add` keeps it within MAX_KEYS, which fits.
        out.extend_from_slice(
            &u32::try_from(self.0.len())
                .unwrap_or(u32::MAX)
                .to_le_bytes(),
        );
        for hash in &self.0 {
            out.extend_from_slice(&hash.0);
        }
        out
    }

    /// Whether `hash` is one of the world's keys.
    #[must_use]
    pub fn contains(&self, hash: &KeyHash) -> bool {
        self.0.binary_search(hash).is_ok()
    }

    /// How many keys the list holds.
    #[must_use]
    pub fn len(&self) -> usize {
        self.0.len()
    }

    /// Whether it holds none.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    /// Adds keys: the list only ever grows, so every key sold keeps opening every later
    /// version of the world.
    ///
    /// # Errors
    /// [`LicenceError::Invalid`] if the list would hold more than [`MAX_KEYS`], or a key is
    /// listed already (a new random key never is).
    pub fn add(&mut self, hashes: impl IntoIterator<Item = KeyHash>) -> Result<(), LicenceError> {
        let before = self.0.len();
        self.0.extend(hashes);
        let added = self.0.len() - before;
        self.0.sort_unstable();
        self.0.dedup();
        if self.0.len() != before + added {
            return Err(LicenceError::Invalid(
                "licence key list: a key is listed already".to_owned(),
            ));
        }
        if self.0.len() > MAX_KEYS {
            return Err(LicenceError::Invalid(format!(
                "licence key list: more than {MAX_KEYS} keys"
            )));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WORLD: &str = "0b5f0c55-2f43-4f0e-9a7e-5a0c8a1f2b3c";

    #[test]
    fn keys_are_typed_as_buyers_type_them() {
        let key = LicenceKey::generate().unwrap();
        let shown = key.to_string();
        assert_eq!(shown.len(), SYMBOLS + SYMBOLS / GROUP - 1);
        assert_eq!(LicenceKey::parse(&shown), Some(key.clone()));
        // Lowercase, spaces, line breaks and the letters base32 reads as digits.
        assert_eq!(
            LicenceKey::parse(" oil23 45678-9abcd\nefghj kmnpq\n").map(|k| k.0),
            Some("01123456789ABCDEFGHJKMNPQ".to_owned())
        );
        assert_eq!(
            LicenceKey::parse("abcde-fghjk-mnpqr-stvwx-yz012").map(|k| k.0),
            Some("ABCDEFGHJKMNPQRSTVWXYZ012".to_owned())
        );
        assert_eq!(
            LicenceKey::parse("OOOOO-IIIII-LLLLL-00000-11111").map(|k| k.0),
            Some("0000011111111110000011111".to_owned())
        );
        // Too short, too long, a U, punctuation.
        for wrong in [
            "ABCDE-FGHJK-MNPQR-STVWX-YZ01",
            "ABCDE-FGHJK-MNPQR-STVWX-YZ0123",
            "ABCDE-FGHJK-MNPQR-STVWX-YZ01U",
            "ABCDE.FGHJK.MNPQR.STVWX.YZ012",
            "",
        ] {
            assert_eq!(LicenceKey::parse(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn a_key_belongs_to_one_world_and_shows_little_of_itself() {
        let key = LicenceKey::parse("ABCDE-FGHJK-MNPQR-STVWX-YZ012").unwrap();
        assert_eq!(key.hash(WORLD), key.hash(&WORLD.to_ascii_uppercase()));
        assert_ne!(key.hash(WORLD), key.hash("another world"));
        assert_eq!(key.last_group(), "YZ012");
        assert!(!format!("{key:?}").contains("ABCDE"));
    }

    #[test]
    fn the_same_key_in_a_ride_looks_the_same_only_there() {
        let key = LicenceKey::generate().unwrap().hash(WORLD);
        let other = LicenceKey::generate().unwrap().hash(WORLD);
        assert_eq!(key.in_ride(b"ride one"), key.in_ride(b"ride one"));
        assert_ne!(key.in_ride(b"ride one"), key.in_ride(b"ride two"));
        assert_ne!(key.in_ride(b"ride one"), other.in_ride(b"ride one"));
        assert_ne!(key.in_ride(b"ride one"), key.0);
    }

    #[test]
    fn lists_only_grow_and_read_back_strictly() {
        let keys: Vec<LicenceKey> = (0..50).map(|_| LicenceKey::generate().unwrap()).collect();
        let mut list = KeyList::default();
        list.add(keys[..30].iter().map(|k| k.hash(WORLD))).unwrap();
        list.add(keys[30..].iter().map(|k| k.hash(WORLD))).unwrap();
        assert_eq!(list.len(), 50);
        let read = KeyList::parse(&list.to_bytes()).unwrap();
        assert_eq!(read, list);
        assert!(keys.iter().all(|k| read.contains(&k.hash(WORLD))));
        assert!(!read.contains(&LicenceKey::generate().unwrap().hash(WORLD)));
        assert!(!read.contains(&keys[0].hash("another world")));
        // A key added twice is a mistake: lists never take one back or count it twice.
        assert!(list.add([keys[0].hash(WORLD)]).is_err());

        let bytes = read.to_bytes();
        assert!(KeyList::parse(&bytes[..bytes.len() - 1]).is_err());
        let mut unsorted = bytes.clone();
        unsorted[LIST_HEADER..LIST_HEADER + HASH_BYTES].copy_from_slice(&[0xff; HASH_BYTES]);
        assert!(KeyList::parse(&unsorted).is_err());
        let mut versioned = bytes.clone();
        versioned[4] = 2;
        assert!(KeyList::parse(&versioned).is_err());
        let mut counted = bytes;
        counted[8] = 49;
        assert!(KeyList::parse(&counted).is_err());
        assert!(KeyList::parse(b"OQXK").is_err());
        assert_eq!(
            KeyList::parse(&KeyList::default().to_bytes())
                .unwrap()
                .len(),
            0
        );
    }
}
