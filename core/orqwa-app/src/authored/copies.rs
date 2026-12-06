//! Levels of detail for copies placed many times: an `instances` file's (ADR 0042) and ORQWA's
//! own trees (ADR 0020, ADR 0047). Each copy takes the level its own distance from the camera
//! asks for: a section or chunk is hundreds of metres across, and one level for all its trees
//! left the far side of a near section in near detail and the near side of a far one in far
//! detail. Two levels overlap in a band around each switch, so the front end can cross-fade
//! them instead of popping; copies standing in a crowd switch nearer, where their neighbours
//! hide the change.

use std::collections::HashMap;

/// Floats a copy's matrix takes; its translation is at 3 (x) and 11 (z).
const MATRIX: usize = 12;
/// Floats appended to a copy with its fades: where it fades in, where it fades out, its level.
pub const FADES: usize = 4;

/// Copies standing in a crowd: a copy with `crowded` set switches to a coarser level at
/// `factor` of the distance the others do.
#[derive(Debug, Clone, Copy)]
pub struct Crowding<'a> {
    /// One flag per copy, as [`crowded`] gives them; shorter than the copies means none.
    pub crowded: &'a [bool],
    /// 0 to 1: how much nearer crowded copies switch.
    pub factor: f32,
}

/// An asset's levels of detail and how far they reach.
#[derive(Debug, Clone, Copy, Default)]
pub struct Levels<'a> {
    /// Each level's end in metres, ascending; the last may be infinite.
    pub until: &'a [f32],
    /// Half the width of the band either side of each level's end that it shares with the
    /// next; zero or missing for a sharp switch.
    pub bands: &'a [f32],
    /// Beyond `thinning[0]` metres every second copy is drawn, beyond `thinning[1]` every
    /// fourth, and so on ([`thinned_reach`]); empty for all of them.
    pub thinning: &'a [f32],
}

/// Where a copy's own reach ends when the copies are thinned with distance (R331): beyond
/// `from[0]` metres every second copy is drawn, beyond `from[1]` every fourth, and so on,
/// each copy's share chosen by a hash of where it stands, so the same copies stay from
/// every viewpoint. A thinned copy fades out at its distance like any level's end.
#[must_use]
pub fn thinned_reach(copy: &[f32], from: &[f32]) -> f32 {
    // Position bits mixed as the ground shader hashes its lattice: stable, and even.
    let east = (copy[3] * 8.0).round().to_bits();
    let north = (copy[11] * 8.0).round().to_bits();
    let mut hash = east.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
    hash ^= north.wrapping_mul(22_695_477).wrapping_add(1);
    hash ^= hash >> 16;
    hash = hash.wrapping_mul(2_246_822_519);
    hash ^= hash >> 13;
    let mut reach = f32::INFINITY;
    for (step, &distance) in from.iter().enumerate() {
        // Every second step keeps copies whose bit is clear: half of those that stayed.
        if (hash >> step) & 1 == 1 {
            reach = reach.min(distance);
            break;
        }
    }
    reach
}

/// The copies in `buffer`, `per_copy` floats each (the 3 × 4 matrix row by row, then any tint),
/// sorted into an asset's levels of detail (`spread`): a copy goes to every level whose range
/// its horizontal distance from `here` (x, z, in the copies' own frame) falls in. Level `k`
/// reaches from `until[k-1] - bands[k-1]` to `until[k] + bands[k]`, so neighbouring levels
/// share the band around their switch; thinned copies end earlier. Copies the `crowding` marks
/// take every switch at its factor; the last level's end is the copies' reach, not a switch,
/// and stays. With `fades`, each copy is followed by [`FADES`] floats: the distance its level
/// fades in at (0 for the first level), fades out at (the reach, infinite if there is none)
/// and the level's number, for the shader that fades it. Copies keep their order and are
/// drawn by no level beyond the last.
///
/// # Panics
/// If `per_copy` is less than a matrix or does not divide `buffer`.
#[must_use]
pub fn by_distance(
    buffer: &[f32],
    per_copy: usize,
    here: [f32; 2],
    spread: Levels,
    crowding: Option<Crowding>,
    fades: bool,
) -> Vec<Vec<f32>> {
    assert!(
        per_copy >= MATRIX && buffer.len().is_multiple_of(per_copy),
        "copies of {per_copy} floats"
    );
    let Levels {
        until,
        bands,
        thinning,
    } = spread;
    let mut levels = vec![Vec::new(); until.len()];
    let band = |level: usize| bands.get(level).copied().unwrap_or(0.0);
    let last = until.len() - 1;
    for (index, copy) in buffer.chunks_exact(per_copy).enumerate() {
        let distance = (copy[3] - here[0]).hypot(copy[11] - here[1]);
        let factor = match crowding {
            Some(crowd) if crowd.crowded.get(index).copied().unwrap_or(false) => crowd.factor,
            _ => 1.0,
        };
        // Thinned out, a copy ends where its share of the thinning says, within its level's
        // band so that it fades like a level's end.
        let reach = thinned_reach(copy, thinning);
        for (level, &limit) in until.iter().enumerate() {
            let from = if level == 0 {
                f32::NEG_INFINITY
            } else {
                (until[level - 1] - band(level - 1)) * factor
            };
            let end_factor = if level == last { 1.0 } else { factor };
            let end = (limit * end_factor).min(reach);
            let to = end + band(level) * end_factor;
            if distance < from || distance >= to {
                continue;
            }
            levels[level].extend_from_slice(copy);
            if fades {
                let fade_in = if level == 0 {
                    0.0
                } else {
                    until[level - 1] * factor
                };
                #[allow(clippy::cast_precision_loss)] // a handful of levels
                levels[level].extend_from_slice(&[fade_in, end, level as f32, 0.0]);
            }
        }
    }
    levels
}

/// Which copies in `buffer` (`per_copy` floats each, as [`by_distance`] takes them) stand in a
/// crowd: with at least `min_neighbours` other copies within `radius` metres, horizontally.
/// Trees inside a wood, whose neighbours hide them, against those along a road or alone in a
/// meadow.
///
/// # Panics
/// If `per_copy` is less than a matrix or does not divide `buffer`.
#[must_use]
pub fn crowded(buffer: &[f32], per_copy: usize, radius: f32, min_neighbours: usize) -> Vec<bool> {
    assert!(
        per_copy >= MATRIX && buffer.len().is_multiple_of(per_copy),
        "copies of {per_copy} floats"
    );
    let positions: Vec<[f32; 2]> = buffer
        .chunks_exact(per_copy)
        .map(|copy| [copy[3], copy[11]])
        .collect();
    if radius <= 0.0 || min_neighbours == 0 {
        return vec![min_neighbours == 0; positions.len()];
    }
    // Cells as wide as the radius: a copy's neighbours lie in its cell and the eight around it.
    #[allow(clippy::cast_possible_truncation)] // metres within a chunk or section
    let cell = |at: [f32; 2]| {
        (
            (at[0] / radius).floor() as i32,
            (at[1] / radius).floor() as i32,
        )
    };
    let mut cells: HashMap<(i32, i32), Vec<usize>> = HashMap::new();
    for (index, &at) in positions.iter().enumerate() {
        cells.entry(cell(at)).or_default().push(index);
    }
    let within = radius * radius;
    positions
        .iter()
        .enumerate()
        .map(|(index, &at)| {
            let (column, row) = cell(at);
            let mut neighbours = 0;
            for dx in -1..=1 {
                for dz in -1..=1 {
                    let Some(others) = cells.get(&(column + dx, row + dz)) else {
                        continue;
                    };
                    for &other in others {
                        if other == index {
                            continue;
                        }
                        let other_at = positions[other];
                        let apart = (other_at[0] - at[0]).powi(2) + (other_at[1] - at[1]).powi(2);
                        if apart <= within {
                            neighbours += 1;
                            if neighbours >= min_neighbours {
                                return true;
                            }
                        }
                    }
                }
            }
            false
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Copies standing at `x` along the x axis, each with a tint whose red is its index.
    fn row(xs: &[f32]) -> Vec<f32> {
        xs.iter()
            .enumerate()
            .flat_map(|(index, &x)| {
                #[allow(clippy::cast_precision_loss)] // a handful of copies
                let red = index as f32;
                [
                    1.0, 0.0, 0.0, x, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, red, 1.0, 1.0, 1.0,
                ]
            })
            .collect()
    }

    fn xs(level: &[f32]) -> Vec<f32> {
        level
            .as_chunks::<16>()
            .0
            .iter()
            .map(|copy| copy[3])
            .collect()
    }

    fn sharp(buffer: &[f32], per_copy: usize, here: [f32; 2], until: &[f32]) -> Vec<Vec<f32>> {
        by_distance(
            buffer,
            per_copy,
            here,
            Levels {
                until,
                ..Levels::default()
            },
            None,
            false,
        )
    }

    #[test]
    fn each_copy_takes_the_level_of_its_own_distance() {
        // A section 500 m across with the camera at one edge: its near trees in near detail,
        // its far ones in far detail.
        let copies = row(&[-240.0, -120.0, 40.0, 240.0]);
        let levels = sharp(&copies, 16, [-250.0, 0.0], &[150.0, f32::INFINITY]);
        assert_eq!(xs(&levels[0]), [-240.0, -120.0]);
        assert_eq!(xs(&levels[1]), [40.0, 240.0]);
    }

    #[test]
    fn distance_is_horizontal() {
        let mut copies = row(&[0.0]);
        copies[7] = 500.0;
        copies[11] = 100.0;
        let levels = sharp(&copies, 16, [0.0, 0.0], &[150.0, f32::INFINITY]);
        assert_eq!(
            levels[0].len(),
            16,
            "a copy high above the camera is still near"
        );
    }

    #[test]
    fn copies_beyond_the_last_level_are_left_out_and_tints_stay_with_their_copy() {
        let copies = row(&[10.0, 900.0, 20.0]);
        let levels = sharp(&copies, 16, [0.0, 0.0], &[150.0, 600.0]);
        assert_eq!(xs(&levels[0]), [10.0, 20.0]);
        assert_eq!(levels[1].len(), 0, "no copy is drawn beyond the last level");
        let reds: Vec<f32> = levels[0]
            .as_chunks::<16>()
            .0
            .iter()
            .map(|copy| copy[12])
            .collect();
        assert_eq!(reds, [0.0, 2.0]);
    }

    #[test]
    fn untinted_copies_split_alike() {
        let copies: Vec<f32> = row(&[10.0, 300.0])
            .as_chunks::<16>()
            .0
            .iter()
            .flat_map(|copy| copy[..MATRIX].to_vec())
            .collect();
        let levels = sharp(&copies, MATRIX, [0.0, 0.0], &[150.0, f32::INFINITY]);
        assert_eq!(levels[0], copies[..MATRIX]);
        assert_eq!(levels[1], copies[MATRIX..]);
    }

    #[test]
    fn two_levels_share_the_band_around_their_switch() {
        // Switch at 150 m with a 20 m band either side: 135 m and 165 m are in both levels, so
        // the front end can fade one out as it fades the other in; 120 m and 180 m are in one.
        let copies = row(&[120.0, 135.0, 165.0, 180.0]);
        let levels = by_distance(
            &copies,
            16,
            [0.0, 0.0],
            Levels {
                until: &[150.0, f32::INFINITY],
                bands: &[20.0, 0.0],
                thinning: &[],
            },
            None,
            false,
        );
        assert_eq!(xs(&levels[0]), [120.0, 135.0, 165.0]);
        assert_eq!(xs(&levels[1]), [135.0, 165.0, 180.0]);
    }

    #[test]
    fn crowded_copies_switch_nearer_and_carry_their_fades() {
        let copies = row(&[100.0, 100.0, 200.0, 200.0]);
        let crowded = [true, false, true, false];
        let levels = by_distance(
            &copies,
            16,
            [0.0, 0.0],
            Levels {
                until: &[150.0, 400.0, f32::INFINITY],
                bands: &[10.0, 10.0, 0.0],
                thinning: &[],
            },
            Some(Crowding {
                crowded: &crowded,
                factor: 0.5,
            }),
            true,
        );
        let level: Vec<Vec<f32>> = levels
            .iter()
            .map(|level| {
                level
                    .as_chunks::<20>()
                    .0
                    .iter()
                    .map(|copy| copy[3])
                    .collect()
            })
            .collect();
        // At half the distances a crowded copy at 100 m is already in the medium level (75 to
        // 200 m), one at 200 m in the far level (from 200 m, its band from 195 m).
        assert_eq!(
            level[0],
            [100.0],
            "only the lone copy at 100 m keeps full detail"
        );
        assert_eq!(level[1], [100.0, 200.0, 200.0]);
        assert_eq!(level[2], [200.0]);
        let fades: Vec<[f32; 4]> = levels[1]
            .as_chunks::<20>()
            .0
            .iter()
            .map(|copy| [copy[16], copy[17], copy[18], copy[19]])
            .collect();
        assert_eq!(
            fades,
            [
                [75.0, 200.0, 1.0, 0.0],
                [75.0, 200.0, 1.0, 0.0],
                [150.0, 400.0, 1.0, 0.0]
            ],
            "each copy fades at its own distances, crowded ones at half"
        );
        let far: Vec<f32> = levels[2].as_chunks::<20>().0[0][16..].to_vec();
        assert_eq!(far[0], 200.0);
        assert!(far[1].is_infinite(), "the last level fades out nowhere");
    }

    #[test]
    fn the_reach_is_no_switch_and_stays_for_crowded_copies() {
        // Trees end at 600 m: a crowded tree 500 m off is still drawn, in the far level, and
        // fades out at 600 m like any other; beyond 600 m none is drawn.
        let copies = row(&[500.0, 500.0, 700.0]);
        let crowded = [true, false, true];
        let levels = by_distance(
            &copies,
            16,
            [0.0, 0.0],
            Levels {
                until: &[50.0, 140.0, 600.0],
                bands: &[6.0, 16.8, 72.0],
                thinning: &[],
            },
            Some(Crowding {
                crowded: &crowded,
                factor: 0.5,
            }),
            true,
        );
        assert!(levels[0].is_empty() && levels[1].is_empty());
        let far: Vec<[f32; 2]> = levels[2]
            .as_chunks::<20>()
            .0
            .iter()
            .map(|copy| [copy[3], copy[17]])
            .collect();
        assert_eq!(far, [[500.0, 600.0], [500.0, 600.0]]);
    }

    #[test]
    fn thinning_keeps_half_then_a_quarter_of_the_copies_each_fading_at_its_distance() {
        let spread = Levels {
            until: &[100.0, 2500.0],
            bands: &[10.0, 60.0],
            thinning: &[600.0, 900.0],
        };
        // At 1,100 m, past both thinnings, only a quarter of the copies are drawn.
        let xs: Vec<f32> = (0..400u16).map(|i| 1100.0 + f32::from(i) * 0.7).collect();
        let far = by_distance(&row(&xs), 16, [0.0, 0.0], spread, None, true);
        let quarter = far[1].len() / 20;
        assert!(
            (60..=140).contains(&quarter),
            "a quarter of 400 stay past 900 m: {quarter}"
        );
        // At 700 m half of them stay, and of those half end at 900 m, the rest reach on.
        let xs: Vec<f32> = (0..400u16).map(|i| 700.0 + f32::from(i) * 0.3).collect();
        let copies = row(&xs);
        let levels = by_distance(&copies, 16, [0.0, 0.0], spread, None, true);
        let ends: Vec<f32> = levels[1]
            .as_chunks::<20>()
            .0
            .iter()
            .map(|copy| copy[17])
            .collect();
        let kept = ends.len();
        assert!(
            (150..=250).contains(&kept),
            "about half stay past 600 m: {kept}"
        );
        let to_quarter = ends
            .iter()
            .filter(|&&end| (end - 900.0).abs() < 0.5)
            .count();
        assert!(
            (60..=140).contains(&to_quarter),
            "about half of those end at 900 m: {to_quarter}"
        );
        assert!(
            ends.iter()
                .all(|&end| (end - 900.0).abs() < 0.5 || (end - 2500.0).abs() < 0.5)
        );
        // Seen from elsewhere, the same copies are the thinned ones.
        let same = by_distance(&copies, 16, [300.0, 50.0], spread, None, true);
        let here: Vec<f32> = levels[1].as_chunks::<20>().0.iter().map(|c| c[3]).collect();
        let there: Vec<f32> = same[1].as_chunks::<20>().0.iter().map(|c| c[3]).collect();
        assert!(
            there.iter().all(|x| here.contains(x)) || here.iter().all(|x| there.contains(x)),
            "the same copies are the thinned ones from another place"
        );
    }

    #[test]
    fn a_copy_is_crowded_with_enough_neighbours_within_reach() {
        // Three trees 4 m apart in a row and a lone one 50 m off.
        let copies = row(&[0.0, 4.0, 8.0, 50.0]);
        assert_eq!(
            crowded(&copies, 16, 5.0, 1),
            [true, true, true, false],
            "one neighbour within 5 m"
        );
        assert_eq!(
            crowded(&copies, 16, 5.0, 2),
            [false, true, false, false],
            "two neighbours within 5 m: only the middle tree"
        );
        assert_eq!(
            crowded(&copies, 16, 9.0, 2),
            [true, true, true, false],
            "two within 9 m: the row, not the lone tree"
        );
        assert_eq!(
            crowded(&copies, 16, 0.0, 2),
            [false; 4],
            "no reach, no crowd"
        );
    }
}
