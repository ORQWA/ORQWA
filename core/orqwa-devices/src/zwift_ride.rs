//! The Zwift Ride's handlebar over Bluetooth: two controllers built into the bar, the left
//! with four arrows, the right with **Y**, **Z**, **A** and **B**, and on each side two shift
//! buttons, a side button, the on/off button and an orange paddle. They speak the plain
//! protocol of the Click v2's pods ([`crate::zwift_click_v2`]), under the same
//! characteristics ([`crate::zwift_click`]): the app writes `RideOn`, the controller answers
//! `RideOn`, and from then on notifies the state of the buttons as one bit map whenever it
//! changes.
//!
//! Both controllers advertise, as "Zwift SF2", but only **one is connected**: the left one
//! relays the right one's buttons, as it does for Zwift's own app, so its map holds them all.
//!
//! The protocol is not published by Zwift; it is as the community documented it
//! ([Makinolo](https://www.makinolo.com/blog/2024/07/26/zwift-ride-protocol/), `BikeControl`)
//! and as a rider's handlebar answered the handshake (ADR 0003).

use std::time::Instant;

use orqwa_domain::shifting::ButtonPress;

use crate::bytes::ParseError;
use crate::zwift_click::{Button, varint, varint_fields};
use crate::zwift_click_v2::Side;

/// The right controller's device type, the first byte of Zwift's advertising data.
pub const RIGHT_CONTROLLER: u8 = 7;
/// The left controller's device type.
pub const LEFT_CONTROLLER: u8 = 8;
/// What both controllers advertise as, for stacks that pass Zwift's advertising data not on.
pub const ADVERTISED_NAME: &str = "Zwift SF2";
/// What ORQWA calls the handlebar.
pub const NAME: &str = "Zwift Ride";

/// A notification of the buttons' states, as a Click v2's.
const BUTTON_STATES: u8 = 0x23;
/// Its field: the map of all buttons, a bit clear while its button is down.
const MAP_FIELD: u64 = 1;
/// Its field of the paddles: a message of one [`PADDLE_FIELD`] for each.
const PADDLES_FIELD: u64 = 2;
/// A paddle in it: a message of which paddle it is ([`LOCATION_FIELD`]: [`LEFT_PADDLE`],
/// [`RIGHT_PADDLE`], and two more that tell of a paddle pushed past its end) and how far it
/// is pushed ([`TRAVEL_FIELD`]).
const PADDLE_FIELD: u64 = 1;
const LOCATION_FIELD: u64 = 1;
/// A zigzag-coded −100 to 100, the sign for the way the paddle is pushed: 0 when let go.
const TRAVEL_FIELD: u64 = 2;
const LEFT_PADDLE: u64 = 0;
const RIGHT_PADDLE: u64 = 1;
/// A paddle pushed this far, either way, is a button down. Well into its travel: the paddles
/// lie under the fingers, and a hand reaching for a button moved one a quarter of the way
/// when a rider's handlebar was checked.
const PADDLE_DOWN: u64 = 80;
/// Back to this, the paddle is up again. Below [`PADDLE_DOWN`], so a paddle held near it
/// does not flutter between down and up.
const PADDLE_UP: u64 = 40;
/// The right and the left paddle's numbers in the shifter's assignments, after [`BUTTONS`].
const PADDLES: [(u64, u8); 2] = [(RIGHT_PADDLE, 17), (LEFT_PADDLE, 18)];

/// The buttons as the shifter's assignments number them (#139), each with its bit in the map.
/// The first ten are a Click v2's, bit for bit, so a rider's habits and the default map (1
/// shifts up, 2 down) carry over: the right and left upper shift buttons where a Click v2
/// has + and −, then Y, Z, A, B and ↑, ↓, ←, →. Then what a Click v2 lacks: the right and
/// left lower shift buttons, side buttons and on/off buttons. The bits are those of
/// `BikeControl`'s code, as a rider's handlebar confirmed for all but the on/off buttons.
const BUTTONS: [u32; 16] = [
    0x1000, 0x0100, 0x0040, 0x0080, 0x0010, 0x0020, 0x0002, 0x0008, 0x0001, 0x0004, 0x2000, 0x0200,
    0x4000, 0x0400, 0x8000, 0x0800,
];

/// Which controller a device type names, if a Ride's.
#[must_use]
pub fn side(device_type: u8) -> Option<Side> {
    match device_type {
        RIGHT_CONTROLLER => Some(Side::Right),
        LEFT_CONTROLLER => Some(Side::Left),
        _ => None,
    }
}

/// Turns the handlebar's button-state notifications into presses, each once, as
/// [`crate::zwift_click::Buttons`] does for the original Click: a hold once a button has been
/// down for [`crate::zwift_click::HOLD`], a press when it comes up before that.
#[derive(Debug, Clone, Default)]
pub struct Buttons {
    buttons: [Button; BUTTONS.len()],
    paddles: [Paddle; PADDLES.len()],
}

/// A paddle as a button: down once pushed far, up once nearly let go.
#[derive(Debug, Clone, Copy, Default)]
struct Paddle {
    down: bool,
    button: Button,
}

impl Buttons {
    /// The presses one notification, received at `now`, tells of.
    ///
    /// # Errors
    /// [`ParseError`] if the notification is empty or cut short.
    pub fn presses(&mut self, data: &[u8], now: Instant) -> Result<Vec<ButtonPress>, ParseError> {
        let (&kind, fields) = data.split_first().ok_or(ParseError::TooShort {
            needed: 1,
            actual: 0,
        })?;
        if kind != BUTTON_STATES {
            return Ok(Vec::new());
        }
        let map = varint_fields(fields)?
            .into_iter()
            .find(|&(field, _)| field == MAP_FIELD)
            .map(|(_, value)| value);
        let Some(map) = map else {
            return Ok(Vec::new());
        };
        let mut presses = Vec::new();
        for ((button, &bit), number) in self.buttons.iter_mut().zip(&BUTTONS).zip(1..) {
            let down = map & u64::from(bit) == 0;
            if let Some(press) = button.update(down, now) {
                presses.push(ButtonPress {
                    channel: number,
                    press,
                });
            }
        }
        let travels = paddle_travels(fields)?;
        for (paddle, &(location, number)) in self.paddles.iter_mut().zip(&PADDLES) {
            // A frame that leaves a paddle out says nothing new of it.
            let travel = travels.iter().find(|&&(told, _)| told == location);
            if let Some(&(_, travel)) = travel {
                paddle.down = travel >= if paddle.down { PADDLE_UP } else { PADDLE_DOWN };
            }
            if let Some(press) = paddle.button.update(paddle.down, now) {
                presses.push(ButtonPress {
                    channel: number,
                    press,
                });
            }
        }
        Ok(presses)
    }
}

/// How far each paddle a button-state message tells of is pushed, either way, as
/// `(location, travel)`.
fn paddle_travels(message: &[u8]) -> Result<Vec<(u64, u64)>, ParseError> {
    let mut travels = Vec::new();
    for paddles in messages(message, PADDLES_FIELD)? {
        for paddle in messages(paddles, PADDLE_FIELD)? {
            let fields = varint_fields(paddle)?;
            // Protocol buffers leave a field out when it is zero.
            let field = |number| {
                fields
                    .iter()
                    .find(|&&(field, _)| field == number)
                    .map_or(0, |&(_, value)| value)
            };
            let zigzag = field(TRAVEL_FIELD);
            travels.push((field(LOCATION_FIELD), (zigzag >> 1) + (zigzag & 1)));
        }
    }
    Ok(travels)
}

/// The nested messages in field `wanted` of a protocol-buffer `message`, in order. Reading
/// stops at a field that is neither a varint nor a nested message: the handlebar sends none.
fn messages(mut message: &[u8], wanted: u64) -> Result<Vec<&[u8]>, ParseError> {
    const VARINT: u64 = 0;
    const NESTED: u64 = 2;
    let mut found = Vec::new();
    while !message.is_empty() {
        let (tag, rest) = varint(message)?;
        let (value, rest) = varint(rest)?;
        message = match tag & 0b111 {
            VARINT => rest,
            NESTED => {
                let length = usize::try_from(value).unwrap_or(usize::MAX);
                let nested = rest.get(..length).ok_or(ParseError::TooShort {
                    needed: length,
                    actual: rest.len(),
                })?;
                if tag >> 3 == wanted {
                    found.push(nested);
                }
                &rest[length..]
            }
            _ => break,
        };
    }
    Ok(found)
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use orqwa_domain::shifting::Press;

    use super::*;
    use crate::zwift_click::HOLD;

    const ALL_UP: u32 = 0xFFFF_FFFF;
    const RIGHT_UPPER_SHIFT: u32 = 0x1000;
    const LEFT_UPPER_SHIFT: u32 = 0x0100;
    const RIGHT_LOWER_SHIFT: u32 = 0x2000;
    const LEFT_ARROW: u32 = 0x0001;

    /// A button-state notification with the buttons of `down` down.
    fn frame(down: u32) -> Vec<u8> {
        let mut map = ALL_UP & !down;
        let mut frame = vec![BUTTON_STATES, 0x08];
        while map >= 0x80 {
            frame.push((map & 0x7F) as u8 | 0x80);
            map >>= 7;
        }
        frame.push(u8::try_from(map).expect("below 0x80"));
        frame
    }

    fn press(channel: u8, press: Press) -> ButtonPress {
        ButtonPress { channel, press }
    }

    #[test]
    fn the_left_arrow_down_is_the_frame_the_community_documented() {
        // Makinolo's example: the map FFFFFFFE, bit 0 clear, is the left arrow.
        assert_eq!(
            frame(LEFT_ARROW),
            [0x23, 0x08, 0xFE, 0xFF, 0xFF, 0xFF, 0x0F]
        );
    }

    #[test]
    fn the_upper_shift_buttons_are_buttons_1_and_2_as_a_click_v2s_plus_and_minus() {
        let mut buttons = Buttons::default();
        let start = Instant::now();

        buttons.presses(&frame(RIGHT_UPPER_SHIFT), start).unwrap();
        let right = buttons
            .presses(&frame(0), start + Duration::from_millis(100))
            .unwrap();
        buttons
            .presses(&frame(LEFT_UPPER_SHIFT), start + Duration::from_millis(200))
            .unwrap();
        let left = buttons
            .presses(&frame(0), start + Duration::from_millis(300))
            .unwrap();

        assert_eq!(right, [press(1, Press::Short)]);
        assert_eq!(left, [press(2, Press::Short)]);
    }

    #[test]
    fn one_connection_tells_of_both_sides_buttons() {
        let mut buttons = Buttons::default();
        let start = Instant::now();

        // The left controller relays the right one's: both sides' buttons in one map.
        buttons
            .presses(&frame(RIGHT_LOWER_SHIFT | LEFT_ARROW), start)
            .unwrap();
        let up = buttons
            .presses(&frame(0), start + Duration::from_millis(100))
            .unwrap();

        assert_eq!(up, [press(9, Press::Short), press(11, Press::Short)]);
    }

    #[test]
    fn a_button_held_is_a_hold_once() {
        let mut buttons = Buttons::default();
        let start = Instant::now();

        buttons.presses(&frame(LEFT_UPPER_SHIFT), start).unwrap();
        let held = buttons
            .presses(&frame(LEFT_UPPER_SHIFT), start + HOLD)
            .unwrap();
        let up = buttons.presses(&frame(0), start + HOLD * 2).unwrap();

        assert_eq!(held, [press(2, Press::Long)]);
        assert_eq!(up, [], "a hold is not also a press when let go");
    }

    /// A frame as a rider's handlebar sent them (ADR 0003): the map with every button up,
    /// then the four paddle messages, the left paddle pushed `left` and the right `right`
    /// of 100.
    fn paddles(left: u8, right: u8) -> Vec<u8> {
        let paddle = |location: u8, travel: u8| {
            let zigzag = u16::from(travel) * 2;
            let mut fields = vec![0x08, location, 0x10];
            let last = if zigzag >= 0x80 {
                fields.push((zigzag & 0x7F) as u8 | 0x80);
                zigzag >> 7
            } else {
                zigzag
            };
            fields.push(u8::try_from(last).expect("a byte"));
            let mut message = vec![0x0A, u8::try_from(fields.len()).expect("short")];
            message.extend(fields);
            message
        };
        let nested: Vec<u8> = [
            paddle(0, left),
            paddle(1, right),
            paddle(2, 0),
            paddle(3, 0),
        ]
        .concat();
        let mut frame = frame(0);
        frame.extend_from_slice(&[0x12, u8::try_from(nested.len()).expect("short")]);
        frame.extend(nested);
        frame
    }

    /// The left paddle pushed all the way sideways, as the handlebar sent it: 200, two bytes.
    const LEFT_PADDLE_FULL: [u8; 34] = [
        0x23, 0x08, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F, 0x12, 0x19, 0x0A, 0x05, 0x08, 0x00, 0x10, 0xC8,
        0x01, 0x0A, 0x04, 0x08, 0x01, 0x10, 0x00, 0x0A, 0x04, 0x08, 0x02, 0x10, 0x00, 0x0A, 0x04,
        0x08, 0x03, 0x10, 0x00,
    ];
    /// The right paddle pushed all the way the other way: 199.
    const RIGHT_PADDLE_FULL: [u8; 34] = [
        0x23, 0x08, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F, 0x12, 0x19, 0x0A, 0x04, 0x08, 0x00, 0x10, 0x00,
        0x0A, 0x05, 0x08, 0x01, 0x10, 0xC7, 0x01, 0x0A, 0x04, 0x08, 0x02, 0x10, 0x00, 0x0A, 0x04,
        0x08, 0x03, 0x10, 0x00,
    ];

    #[test]
    fn the_paddles_frames_are_those_the_handlebar_sent() {
        assert_eq!(paddles(100, 0), LEFT_PADDLE_FULL);
    }

    #[test]
    fn a_paddle_pushed_all_the_way_either_way_is_a_press_of_its_button() {
        let mut buttons = Buttons::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);

        assert_eq!(buttons.presses(&LEFT_PADDLE_FULL, at(0)).unwrap(), []);
        let left = buttons.presses(&paddles(0, 0), at(200)).unwrap();
        assert_eq!(buttons.presses(&RIGHT_PADDLE_FULL, at(400)).unwrap(), []);
        let right = buttons.presses(&paddles(0, 0), at(600)).unwrap();

        assert_eq!(left, [press(18, Press::Short)]);
        assert_eq!(right, [press(17, Press::Short)]);
    }

    #[test]
    fn a_paddle_brushed_by_a_hand_presses_nothing() {
        let mut buttons = Buttons::default();
        let start = Instant::now();

        // A hand reaching for the side button moved the right paddle a quarter of the way.
        let brushed = [1, 12, 25, 27, 15, 0];
        let presses: Vec<_> = brushed
            .into_iter()
            .zip(0..)
            .flat_map(|(travel, step)| {
                buttons
                    .presses(
                        &paddles(0, travel),
                        start + Duration::from_millis(60 * step),
                    )
                    .unwrap()
            })
            .collect();

        assert_eq!(presses, []);
    }

    #[test]
    fn a_paddle_wavering_while_pushed_is_one_press() {
        let mut buttons = Buttons::default();
        let start = Instant::now();

        // Pushed past the travel that counts, back to just under it, in again, let go.
        let travels = [90, 95, 78, 90, 60, 95, 30, 0];
        let presses: Vec<_> = travels
            .into_iter()
            .zip(0..)
            .flat_map(|(travel, step)| {
                buttons
                    .presses(
                        &paddles(travel, 0),
                        start + Duration::from_millis(40 * step),
                    )
                    .unwrap()
            })
            .collect();

        assert_eq!(presses, [press(18, Press::Short)]);
    }

    #[test]
    fn a_frame_cut_short_in_its_paddles_is_an_error() {
        let mut buttons = Buttons::default();

        let cut = &LEFT_PADDLE_FULL[..20];

        assert!(buttons.presses(cut, Instant::now()).is_err());
    }

    #[test]
    fn every_button_has_a_bit_of_its_own() {
        for (index, bit) in BUTTONS.iter().enumerate() {
            assert_eq!(bit.count_ones(), 1);
            assert!(!BUTTONS[..index].contains(bit));
        }
    }

    #[test]
    fn other_messages_press_nothing() {
        let mut buttons = Buttons::default();
        let now = Instant::now();

        assert_eq!(buttons.presses(&[0x15], now).unwrap(), []);
        assert_eq!(buttons.presses(&[0x19, 0x10, 0x5D], now).unwrap(), []);
        assert_eq!(buttons.presses(&[0x23], now).unwrap(), []);
        assert!(buttons.presses(&[], now).is_err());
        assert!(buttons.presses(&[0x23, 0x08, 0xFF], now).is_err());
    }

    #[test]
    fn the_sides_come_from_the_device_types() {
        assert_eq!(side(RIGHT_CONTROLLER), Some(Side::Right));
        assert_eq!(side(LEFT_CONTROLLER), Some(Side::Left));
        assert_eq!(side(9), None, "the original Click");
        assert_eq!(side(11), None, "a Click v2's pod");
    }
}
