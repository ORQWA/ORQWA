//! World files delivered in pieces (`docs/world-files.md`, R333): a shop that takes files only
//! up to a size delivers a larger world as plain byte pieces, `<name>.<i>of<n>.oqxpart`, which
//! ORQWA joins in order on import. Joined, they are the sealed file byte for byte, so the
//! signature holds as for the whole file, and the joined file is checked as any world file is.
//!
//! The pieces are checked by name and size before anything is copied: a rider who picked only
//! some of them, or pieces of two downloads, hears so at once rather than after gigabytes.

use std::collections::BTreeMap;
use std::fs::File;
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};

use thiserror::Error;

use super::{EXTENSION, MAX_BYTES};

/// File extension of a world file's pieces.
pub const PIECE_EXTENSION: &str = "oqxpart";

/// How much of a piece is held at once while joining.
const BUFFER: usize = 8 * 1024 * 1024;

/// One piece of a world file, as its name gives it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Piece {
    /// The world file's name without its extension, the same in all its pieces.
    pub world: String,
    /// Where this piece goes, from 1.
    pub index: u32,
    /// How many pieces the world comes in, at least 2.
    pub count: u32,
}

impl Piece {
    /// The piece the file `path` is by its name, `<world>.<index>of<count>.oqxpart`; `None` for
    /// any other name.
    #[must_use]
    pub fn parse(path: &Path) -> Option<Self> {
        let name = path.file_name()?.to_str()?;
        let (stem, extension) = name.rsplit_once('.')?;
        if !extension.eq_ignore_ascii_case(PIECE_EXTENSION) {
            return None;
        }
        let (world, place) = stem.rsplit_once('.')?;
        let (index, count) = place.split_once("of")?;
        let number = |text: &str| {
            text.bytes()
                .all(|b| b.is_ascii_digit())
                .then(|| text.parse::<u32>().ok())
                .flatten()
        };
        let (index, count) = (number(index)?, number(count)?);
        (!world.is_empty() && count >= 2 && (1..=count).contains(&index)).then(|| Self {
            world: world.to_owned(),
            index,
            count,
        })
    }

    /// The name of the world file the pieces join into, `<world>.oqx`.
    #[must_use]
    pub fn file_name(&self) -> String {
        format!("{}.{EXTENSION}", self.world)
    }
}

/// Why pieces cannot be joined into a world file.
#[derive(Debug, Error)]
pub enum PiecesError {
    /// A file picked with them is not named as a piece of a world file.
    #[error("{0} is not named as a piece of a world file")]
    NotAPiece(String),
    /// The pieces are of different world files, or of different splits of one.
    #[error("the pieces belong to different world files: {0} and {1}")]
    Mixed(String, String),
    /// A piece was picked more than once.
    #[error("piece {index} of {file} was picked more than once")]
    Twice {
        /// The world file's name.
        file: String,
        /// The piece picked again.
        index: u32,
    },
    /// Pieces are missing.
    #[error("{file} comes in {count} pieces; missing: {missing:?}")]
    Missing {
        /// The world file's name.
        file: String,
        /// How many pieces it comes in.
        count: u32,
        /// The pieces not picked, in order.
        missing: Vec<u32>,
    },
    /// A piece is not as large as a split makes it: cut short, or of another split.
    #[error("piece {index} of {file} has {size} bytes, which does not fit the others")]
    Size {
        /// The world file's name.
        file: String,
        /// The piece.
        index: u32,
        /// Its size in bytes.
        size: u64,
    },
    /// Joined, the pieces would be larger than any world file may be.
    #[error("{0} would be larger than a world file may be")]
    TooLarge(String),
    /// A piece changed while it was joined.
    #[error("piece {index} of {file} changed while it was imported")]
    Changed {
        /// The world file's name.
        file: String,
        /// The piece.
        index: u32,
    },
    /// File system error.
    #[error("{0}")]
    Io(#[from] io::Error),
}

/// The pieces of one world file, in order and checked: all named as pieces of the same file
/// and count, each once, none missing, and sized as a split makes them (every piece as large as
/// the first, the last no larger and not empty). Reads only their names and sizes. Returns the
/// last piece's name, which tells the world file's, and the pieces in order with their sizes.
///
/// # Errors
/// Which rule the pieces break, the first found in that order.
pub fn in_order(pieces: &[PathBuf]) -> Result<(Piece, Vec<(PathBuf, u64)>), PiecesError> {
    let mut named = Vec::with_capacity(pieces.len());
    for path in pieces {
        let piece = Piece::parse(path).ok_or_else(|| {
            PiecesError::NotAPiece(path.file_name().map_or_else(
                || path.display().to_string(),
                |name| name.to_string_lossy().into_owned(),
            ))
        })?;
        named.push((piece, path));
    }
    let Some((first, _)) = named.first() else {
        return Err(PiecesError::NotAPiece(String::new()));
    };
    let first = first.clone();
    let file = first.file_name();
    let mut by_index = BTreeMap::new();
    for (piece, path) in named {
        if piece.world != first.world || piece.count != first.count {
            return Err(PiecesError::Mixed(
                format!("{}.1of{}", first.world, first.count),
                format!("{}.{}of{}", piece.world, piece.index, piece.count),
            ));
        }
        if by_index.insert(piece.index, path).is_some() {
            return Err(PiecesError::Twice {
                file,
                index: piece.index,
            });
        }
    }
    let missing: Vec<u32> = (1..=first.count)
        .filter(|i| !by_index.contains_key(i))
        .collect();
    if !missing.is_empty() {
        return Err(PiecesError::Missing {
            file,
            count: first.count,
            missing,
        });
    }
    let mut ordered = Vec::with_capacity(by_index.len());
    for (index, path) in by_index {
        ordered.push((index, path.clone(), std::fs::metadata(path)?.len()));
    }
    let size = ordered[0].2;
    let mut total = 0u64;
    for &(index, _, length) in &ordered {
        let last = index == first.count;
        if length == 0 || (if last { length > size } else { length != size }) {
            return Err(PiecesError::Size {
                file,
                index,
                size: length,
            });
        }
        total = total.saturating_add(length);
    }
    if total > MAX_BYTES {
        return Err(PiecesError::TooLarge(file));
    }
    let last = Piece {
        index: first.count,
        ..first
    };
    Ok((
        last,
        ordered
            .into_iter()
            .map(|(_, path, length)| (path, length))
            .collect(),
    ))
}

/// Joins `pieces`, in order and with the sizes [`in_order`] found, into the new file `into`.
/// A piece whose size changed since is refused; `into` is left for the caller to remove.
///
/// # Errors
/// File system errors, and [`PiecesError::Changed`] for a piece that changed.
pub fn join(file: &Piece, pieces: &[(PathBuf, u64)], into: &Path) -> Result<(), PiecesError> {
    let out = File::options().write(true).create_new(true).open(into)?;
    let mut out = BufWriter::with_capacity(BUFFER, out);
    for (index, (path, length)) in (1..).zip(pieces) {
        let copied = io::copy(&mut File::open(path)?, &mut out)?;
        if copied != *length {
            return Err(PiecesError::Changed {
                file: file.file_name(),
                index,
            });
        }
    }
    out.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("orqwa-pieces-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// `bytes` split as orqwa-worlds splits a world: `count` pieces of even size.
    fn split(dir: &Path, world: &str, bytes: &[u8], count: usize) -> Vec<PathBuf> {
        let size = bytes.len().div_ceil(count);
        bytes
            .chunks(size)
            .enumerate()
            .map(|(i, chunk)| {
                let path = dir.join(format!("{world}.{}of{count}.oqxpart", i + 1));
                std::fs::write(&path, chunk).unwrap();
                path
            })
            .collect()
    }

    #[test]
    fn a_piece_is_named_by_its_world_its_place_and_their_count() {
        let piece = Piece::parse(Path::new("/downloads/five-passes.2of3.oqxpart")).unwrap();
        assert_eq!(
            piece,
            Piece {
                world: "five-passes".into(),
                index: 2,
                count: 3
            }
        );
        assert_eq!(piece.file_name(), "five-passes.oqx");
        assert_eq!(
            Piece::parse(Path::new("Lake v1.2.10of12.OQXPART")).map(|p| (p.world, p.index)),
            Some(("Lake v1.2".into(), 10))
        );
        for name in [
            "five-passes.oqx",
            "five-passes.oqx.1of3",
            "five-passes.1of1.oqxpart",
            "five-passes.0of3.oqxpart",
            "five-passes.4of3.oqxpart",
            "five-passes.+1of3.oqxpart",
            "five-passes.1of.oqxpart",
            ".1of3.oqxpart",
            "five-passes.oqxpart",
        ] {
            assert_eq!(Piece::parse(Path::new(name)), None, "{name}");
        }
    }

    #[test]
    fn pieces_picked_in_any_order_join_into_the_file_they_were_cut_from() {
        let dir = scratch("join");
        let bytes: Vec<u8> = (0..1000u32)
            .map(|i| u8::try_from(i * 7 % 251).unwrap())
            .collect();
        let mut pieces = split(&dir, "world", &bytes, 3);
        pieces.reverse();
        let (last, ordered) = in_order(&pieces).unwrap();
        assert_eq!((last.index, last.count), (3, 3));
        let joined = dir.join("world.oqx");
        join(&last, &ordered, &joined).unwrap();
        assert_eq!(std::fs::read(&joined).unwrap(), bytes);
        // Never over a file already there.
        assert!(matches!(
            join(&last, &ordered, &joined),
            Err(PiecesError::Io(_))
        ));
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn missing_mixed_or_twice_picked_pieces_are_refused_before_anything_is_copied() {
        let dir = scratch("refused");
        let pieces = split(&dir, "world", &[1; 30], 3);
        let other = split(&dir, "other", &[2; 30], 3);
        assert!(matches!(
            in_order(&pieces[1..2]),
            Err(PiecesError::Missing { count: 3, ref missing, .. }) if missing == &[1, 3]
        ));
        assert!(matches!(
            in_order(&[pieces[0].clone(), pieces[1].clone(), other[2].clone()]),
            Err(PiecesError::Mixed(..))
        ));
        let resplit = split(&dir, "world-2", &[1; 30], 2);
        let renamed = dir.join("world.1of2.oqxpart");
        std::fs::copy(&resplit[0], &renamed).unwrap();
        assert!(matches!(
            in_order(&[pieces[0].clone(), renamed]),
            Err(PiecesError::Mixed(..))
        ));
        let copy = dir.join("copy");
        std::fs::create_dir_all(&copy).unwrap();
        let again = copy.join("world.2of3.oqxpart");
        std::fs::copy(&pieces[1], &again).unwrap();
        let mut picked = pieces.clone();
        picked.push(again);
        assert!(matches!(
            in_order(&picked),
            Err(PiecesError::Twice { index: 2, .. })
        ));
        let whole = dir.join("world.oqx");
        std::fs::write(&whole, b"PK").unwrap();
        assert!(matches!(
            in_order(&[pieces[0].clone(), whole]),
            Err(PiecesError::NotAPiece(name)) if name == "world.oqx"
        ));
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_piece_cut_short_or_of_another_split_is_refused_by_its_size() {
        let dir = scratch("size");
        let pieces = split(&dir, "world", &[1; 30], 3);
        // A download that stopped early.
        std::fs::write(&pieces[1], [1; 4]).unwrap();
        assert!(matches!(
            in_order(&pieces),
            Err(PiecesError::Size {
                index: 2,
                size: 4,
                ..
            })
        ));
        // A last piece larger than the others, or empty.
        let pieces = split(&dir, "world", &[1; 30], 3);
        std::fs::write(&pieces[2], [1; 11]).unwrap();
        assert!(matches!(
            in_order(&pieces),
            Err(PiecesError::Size { index: 3, .. })
        ));
        std::fs::write(&pieces[2], b"").unwrap();
        assert!(matches!(
            in_order(&pieces),
            Err(PiecesError::Size { index: 3, .. })
        ));
        // A last piece smaller than the others is how a split ends.
        std::fs::write(&pieces[2], [1; 3]).unwrap();
        assert!(in_order(&pieces).is_ok());
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_piece_that_changes_while_it_is_joined_is_refused() {
        let dir = scratch("changed");
        let pieces = split(&dir, "world", &[1; 30], 3);
        let (last, ordered) = in_order(&pieces).unwrap();
        std::fs::write(&pieces[1], [1; 5]).unwrap();
        assert!(matches!(
            join(&last, &ordered, &dir.join("world.oqx")),
            Err(PiecesError::Changed { index: 2, .. })
        ));
        std::fs::remove_dir_all(dir).unwrap();
    }
}
