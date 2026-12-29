# ADR 0050 — Trainers over the network with Direct Connect

- Status: accepted; confirmed on a KICKR CORE 2 (2026-12-29)
- Date: 2026-12-28

## Context

Wahoo's trainers with Wi-Fi or a network adapter offer *Direct Connect*: Bluetooth's services and
characteristics carried over TCP. It avoids Bluetooth's range, interference and connection
limits, and works where a computer has no Bluetooth. Wahoo publishes no specification that we
found.

A KICKR CORE 2 on a contributor's network, asked on 2026-12-28, announces
`_wahoo-fitness-tnp._tcp` by mDNS, listens on TCP port 36866 and answers without pairing or a
login. It lists FTMS (`0x1826`), Cycling Power (`0x1818`), Zwift's shifter service (`0xFC82`) and
the Heart Rate service (`0x180D`), which its announcement leaves out; the last reported the heart
rate of the strap paired with the trainer (KICKR Bridge).

## Decision

- Add `orqwa_devices::direct_connect`, original code written from the messages that trainer sent.
  No new dependency: Tokio's TCP is enough.
- A message is a six-byte header (version 1, message number, sequence number, response code, and
  the payload's length, big-endian) and a payload that starts with the characteristic's 128-bit
  UUID. Used are: discover services (1), read (3), write (4), enable notifications (5) and the
  trainer's notifications (6). An answer repeats the request's message and sequence numbers.
- Values inside are Bluetooth's own, so `ftms` and `heart_rate` decode and encode them unchanged.
- The driver is separate from `ble.rs`, whose discovery, pairing of pods and reconnection are
  bound to `btleplug`; both end in the same `DeviceHandle`. FTMS only: the trainers with Direct
  Connect we know of offer it.
- Each event tells the trainer's latest readings together with the strap's heart rate, as one
  FTMS notification does.
- Ten seconds without a message count as a lost connection: the trainer reports about once a
  second even when nobody pedals, and TCP alone takes minutes to notice a device without power.
- A control the trainer refuses is logged and the connection kept, since the next one follows.
- First by address only, in `orqwa-cli ride --trainer-address <host>`. Finding trainers by mDNS
  and choosing them in the app follow separately, with the dependency and the systems'
  local-network permissions that needs.

## Consequences

Straps paired with the trainer, ANT+ ones included, reach ORQWA without ANT+ support in it. Zwift's
shifters bridged by the trainer are left out: Wahoo documents pairing them in Zwift only.

The connection is neither encrypted nor authenticated: anyone on the same network can read and
control the trainer, which is the trainer's design and not something ORQWA adds.

A test ride on the KICKR CORE 2 confirmed power, cadence, speed, the strap's heart rate, slope,
ERG, and reconnection after the trainer lost its power. Not checked on it: fixed resistance,
whether the restored slope is felt after a reconnection (nobody pedalled then), and how soon the
strap's heart rate comes back once the trainer has restarted (not within 17 seconds).

Not known yet: whether the trainer accepts several apps at once over the network, and how other
Direct Connect trainers behave. Each needs its own hardware check, as in ADR 0028.
