# Open questions and findings

Things to review or decide together. Newest first; remove entries once settled. Work that is
decided but not done goes into a GitHub issue instead.

## Distant forest beyond the route's corridor (2026-11-30)

Trees are placed only within the corridor, 1.5 km either side of the route. Beyond it, the
coarse horizon land guesses forest from the slope on 240 m cells (`orqwa-world/src/horizon.rs`)
and draws it as R146's canopy texture. Native renders of Twann – Chasseral and Interlaken –
Brienz on High and Ultra show that guess going wrong: Lake Brienz's wooded south shore, beyond
the corridor, shows no forest. Most of that land lies in haze, so the guess shows mainly from
high cameras and across lakes.

Octahedral tree impostors for High and Ultra are parked. An upper bound came before any bake:
the corridor's own trees drawn as meshes out to 5500 m (instead of 2200 m on High and 3240 m
on Ultra) changed fewer than 0.3 % of the pixels in the far part of the frame by more than
20/255; with a finer LOD bias as well, 1.09 % in the worst view. Neither was visible to the
eye. Haze and the canopy texture
already read as forest at 2.2–5 km, and impostors can at best match the meshes they replace.
Placing impostor trees on the slope guess beyond the corridor would make its errors visible.

To decide:

- **Where forest data beyond the corridor comes from.** ORQWA World files (ADR 0042) can carry
  it: their land cover and trees may come from surveyed maps and lidar out to the horizon.
  Generated courses have only the slope guess.
- **When to reopen impostors:** once real forest data reaches beyond the corridor, and a
  render shows a view where trees beyond 5 km would be seen (clear air or a nearer far ridge).

2026-12-05: [ADR 0047](adr/0047-drawing-cheaper.md) brings impostors back for another purpose,
as a level of detail for the trees drawn as meshes today, between about 80 pixels of height and
the far card, to cut their cost on tablets and integrated GPUs. Forest beyond the corridor stays
as decided above.

## Group endings a friend cannot tell (2026-11-15)

Friends read whether the organizer removed them or ended the group from QUIC close codes
(R248, [Group ride connections](group-connections.md#how-a-connection-ends)). A close packet
can be lost, and an organizer who crashes or loses the internet for good sends none: friends
then try to reconnect for five and a half minutes and are offered a Join again nobody answers.
To decide:

- **Ending the group in the protocol:** the organizer tells everyone the group ends and waits
  briefly for each to confirm before closing. Covers lost close packets, not crashes, and
  needs a new protocol version.
- **Asking before offering Join again:** the friend's ORQWA tries the organizer's invitation
  once and offers Join again only if it answers. Covers crashes too, but costs a minute of
  waiting and the organizer's computer only answers while a reply is pending.
- **A relay** for networks that cannot connect directly at all. ADR 0035 has none, as it
  needs a service someone runs (R2, R3): whether to offer one anyway, who runs it, and what
  it may see.

## Battery levels are unchecked on the devices (R97, 2026-10-19)

The Devices tab tells a battery level wherever a device has Bluetooth's Battery Service or,
for a Zwift Click and the Click v2's pods, Zwift's `0x19` message. Only the left Click v2
pod's `0x19` was seen (80 %, #306). Still to see, with `RUST_LOG=orqwa_devices=debug`,
`orqwa-cli ride --fake --hr` for the strap and
`orqwa-cli gear-check --fake --controller <name>` for the shifters (both print
`battery …` as it changes): which of the Polar H9, the Venu 3, the Assioma pedals, the Di2
and the Clicks offer the Battery Service at all, whether reading it makes any of them ask to
pair, and whether the right Click v2 pod tells its level at all.

## The Zwift Ride's on/off buttons and keepalive (R342, 2026-12-23)

A rider's handlebar confirmed every button and both paddles except the two **on/off buttons**
(buttons 15 and 16): their bits are BikeControl's, and whether a short tap arrives as a press
without switching the side off is still to see. Also open: whether the handlebar **falls
asleep** without the handshake every 3 s (ORQWA sends it, as for a Click v2), whether it works
the same on the firmware since January 2025 (service `FC82`), and what the paddle messages'
locations 2 and 3 mean. Check with `RUST_LOG=orqwa_devices=debug` and
`orqwa-cli gear-check --fake --controller "Zwift Ride"`.

## Signing the macOS and Windows downloads (2026-10-19)

The macOS app is only signed ad hoc and the Windows `.exe` not at all, so Gatekeeper and
SmartScreen stop riders on the first start of every download (the wiki's Getting started says
how to get past them), and Windows' Smart App Control blocks ORQWA outright. To decide:

- **macOS:** only a Developer ID with notarization avoids it, and that needs the Apple
  Developer Program (US$99 a year). Apple waives it for nonprofits, schools and governments, not
  for individuals or open-source projects. With it, CI would sign through Godot's exporter and
  notarize, with the certificate and API key as secrets.
- **Windows:** SignPath Foundation signs open-source projects for free, in the Foundation's
  name: a maintainer applies, and each signing is approved there. Certum's open-source
  certificate (from €49) names the maintainer. Either satisfies Smart App Control, but
  SmartScreen still warns until the signed releases have built up a reputation.
