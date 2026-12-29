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
- `orqwa-cli ride --trainer-address <host>` connects by address. Trainers are found by mDNS
  (R344) with [`mdns-sd`](https://github.com/keepsimple1/mdns-sd) (MIT or Apache-2.0, actively
  maintained, no async runtime of its own), rather than each system's own service (Bonjour, Avahi,
  Windows' DNS-SD), which would be three implementations and a daemon Linux may not run.
- `discovery::scan` searches Bluetooth and the network at once and only fails if Bluetooth does
  and the network has nothing either. macOS leaves Bluetooth waiting for a permission nobody
  gave, so three seconds after the scan's time the network's trainers are shown without it. The
  network's trainers come after the Bluetooth devices, so
  a row's search still takes the nearest one over Bluetooth unless the rider chose otherwise.
- A trainer on the network is known by the MAC address it announces, which stays when its IP
  address changes; after a drop it is looked up again by it. Remembered identifiers start with
  `network:`, telling them from Bluetooth's. Found only the other way, the trainer is ridden that
  way without replacing what the rider chose.
- The reconnection at start searches the network only for riders whose trainer is there, as
  macOS 15 and later ask before an app may. The app states its reason
  (`NSLocalNetworkUsageDescription`) and the service it looks for (`NSBonjourServices`).
- The heart rate of a strap paired with the trainer counts while the rider's own is not connected.
- Not on Android yet: it drops multicast unless an app holds a `MulticastLock`, which needs its
  own change and a tablet to check it on.

## Consequences

Straps paired with the trainer, ANT+ ones included, reach ORQWA without ANT+ support in it. Zwift's
shifters bridged by the trainer are left out: Wahoo documents pairing them in Zwift only.

The connection is neither encrypted nor authenticated: anyone on the same network can read and
control the trainer, which is the trainer's design and not something ORQWA adds.

Test rides on the KICKR CORE 2 confirmed power, cadence, speed, the strap's heart rate, slope, ERG
and fixed resistance. After the trainer lost its power, ORQWA was connected again within about 20
seconds of noticing, with the slope as set before and the strap's heart rate back at once. In the macOS app
(2026-12-29) the trainer was found and chosen, followed a climb, came back after a loss of power
during the ride and was connected again after a restart.

The KICKR CORE 2 takes one app at a time over the network: while ORQWA was connected it refused
a second connection, and took it once ORQWA had quit.

It connects by itself to a strap and a Click v2 it has bridged before, and a shifter it holds is
not found over Bluetooth. Its Zwift service (`0xFC82`) tells nothing of the buttons until an app
writes `RideOn`, and `RideOn` makes the trainer let go of both: the heart rate falls to 0 and the
Click is found over Bluetooth again, until the app disconnects (2026-12-29). Zwift presumably then
tells the trainer which devices to take; that command is not documented. So ORQWA does not write
`RideOn` to a trainer, and shifters stay on Bluetooth. The bridged heart rate also falls to 0 for
seconds at a time now and then, which ORQWA takes as no reading.

Not known yet: how other Direct Connect trainers behave. Each needs its own hardware check, as in
ADR 0028.
