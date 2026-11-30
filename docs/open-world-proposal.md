# Proposal — Ride anywhere: an open road world for ORQWA

- Status: **draft for maintainer discussion**
- Date: 2026-11-30
- This is not an ADR. It proposes a direction, a staged delivery and the decisions needed to
  start.
- Related: [ADR 0002](adr/0002-sync-safe-storage.md) (profiles and file sync),
  [ADR 0005](adr/0005-elevation-data.md) (terrain), [ADR 0007](adr/0007-course-files.md)
  (course files), [ADR 0008](adr/0008-vector-tiles.md) (OpenStreetMap),
  [ADR 0020](adr/0020-realistic-look.md) (realistic look), [ADR 0025](adr/0025-kept-worlds.md)
  (kept worlds), [ADR 0035](adr/0035-group-rides.md) (group rides),
  [ADR 0040](adr/0040-world-residency.md) (world residency),
  [ADR 0042](adr/0042-world-files.md) and [ADR 0043](adr/0043-signed-licensed-worlds.md)
  (authored and signed worlds), and [ADR 0049](adr/0049-rider-identity-and-discovery.md)
  (identity, profile transfer and serverless discovery).

![Concept mockup of a Ride anywhere entry screen](images/open-world/ride-anywhere-mockup.png)

<sub>Concept mockup, not a screenshot. The scenery below is rendered by ORQWA today.</sub>

| Current ORQWA scenery | Current group riding |
| --- | --- |
| ![Alpine road below Mount Fuji](images/showcase/fuji-lake-spring.jpg) | ![A group climb on the Furka](images/showcase/alpenbrevet-furka-group-climb.jpg) |
| ![Rain over a Finnish ridge](images/showcase/saimaa-ridge-rain-group.jpg) | ![Autumn hairpins in Japan](images/showcase/wada-hairpin-autumn-group.jpg) |

## Summary

ORQWA already renders real places from terrain and OpenStreetMap, streams them within a memory
budget, and lets riders share a course over a bounded peer-to-peer connection. What it does not
do is let a rider **start anywhere on the road network and keep riding**. Every 3D ride is still
tied to a GPX route and a 1.5 km corridor around it.

This proposal makes the world the primary object and the route optional:

1. Build a world for an **area**, not only for a route.
2. Stream that world around the rider as they move.
3. Let the rider choose a start point anywhere **on the road network** and ride without a
   finish, either following a navigation or steering by hand.
4. Make surface, sound and weather follow the place.
5. Let riders meet in the same area, online with other people or in a private group
   offline, over the existing bounded networking.
6. Make area data shareable by content hash, from peers, mirrors or optional IPFS.

None of this needs an ORQWA account or an ORQWA-run server. A rider's identity is a local key,
a session starts from an invite, and an area is content-addressed and can come from a peer, a
mirror or the rider's own build. A server stays an optional convenience, never a dependency.

**Ride anywhere is bounded to roads.** The rider chooses any road, but the bike follows the
road graph; there is no riding across fields, parks or open terrain. The next section states
the rule and why it stays.

Stage 0, free riding along the existing corridor's road, is done. It proved road-following,
surface resistance and trainer grade before area generation changes the world pipeline.

## Design rule: the rider stays on the road network

“Ride anywhere” means **any road**, not any point on the terrain. The bike moves along a road
graph:

- A ride position is an edge, a distance along it and a lane offset, not a free 2D point.
- Steering changes the lane, chooses a branch at a junction, or turns round at a dead end.
- The grade and surface come from the road under the wheels.
- Leaving the network is not possible. A short driveway or a missing link is handled by the
  graph, not by cutting across the ground.

This rule shapes every stage below; Stage 1c replaces the route's single road with the area's
road graph.

## Implementation invariants

These must hold before an area is rideable. Each is a test, not a convention.

1. **One fitted line, two products.** A road's graph and its drawn carriageway come from the same
   fitted centreline. The graph adds topology and edge IDs; the mesh adds surface, width and
   height. A test walks every graph sample and requires `RoadWidths::on_road` to find the drawn
   road at that height. Generated separately, the two drift at junctions, bridges and village
   pinch points, and the rider floats or clips.
2. **Stable edge identity, and a way back when it changes.** An edge is named by the map way it
   comes from, its segment range and a geometry fingerprint, never by array order. Rebuilding
   the same extract keeps every edge ID, so saved rides, ghosts, group peers and area hashes
   agree. A later extract may split or merge a way, so a saved ride also keeps a short anchor
   polyline; reopening relocates to the nearest point on the same way, or to the nearest
   ridable road, and says it did. The area key carries the graph version, so peers and hashes
   never mix extracts.
3. **Direction and lane are part of the position.** An edge knows its direction, one-way status,
   traffic side and lane count. A free position is `(edge, distance, lane, direction)`, and the
   lane is relative to the direction of travel. Turning round mirrors the lane instead of leaving
   the rider on the oncoming side.
4. **One frame per session.** A ride chooses one projection origin for the whole session. An
   area's chunks are placed in that frame; a boundary is a chunk boundary, not a new origin. If
   an area must carry its own origin, the streamer rebases every loaded chunk, the rider, ghosts
   and peers in one step, and the transition is tested.
5. **Height comes from the drawn road.** A road's elevation and grade are read from its drawn
   surface — terrain, bridge deck or tunnel — not from a route profile. The trainer's grade and
   the rolling resistance use that height.
6. **The build is deterministic.** Every chunk is a pure function of the area key, the map tiles,
   the elevation samples and the generator version. Parallelism may change the order chunks
   finish, never their bytes. Geometry is hashed at a fixed quantization, so an x86-64 build and
   an ARM build agree; a rebuild test hashes every chunk, and a cross-build check compares the
   two where CI provides them.
7. **The live state has a migration.** Moving from `(along, lateral)` to `(edge, distance, lane)`
   changes `ride_state`, the HUD, saved positions, ghosts and group state. The old fields stay
   for one release or are translated at the boundary; a saved free ride reopens on the same edge.

## Identity, profiles and trust without accounts

A world session outlives a single ride: friends should recognize each other next week, and a
rider should keep the same name, avatar and profile on a new device. ORQWA has neither accounts
nor a server, and this proposal adds neither. The answer is a **local key pair and a signed
card**, not a login. The same card works in a group ride; a world session is simply where it
matters most.

**A profile is local; an identity is a key.**

- Each profile gets an Ed25519 key pair the first time it is used. The private key lives in
  `profiles/<id>/identity.toml` with owner-only permissions where the platform supports them;
  the data directory is already the rider's trust boundary, because it holds training-platform
  tokens and ride history (ADR 0002).
  A rider who syncs that directory syncs the key too; a device without the sync uses the
  encrypted export below.
- `RiderId` is the SHA-256 of the public key, shown as a short base32 fingerprint. It is stable
  across devices when the profile is moved; no registry assigns or reserves it.
- A **rider card** is a small signed document: format version, suite, `RiderId`, public key,
  display name, avatar and, if the rider chooses, mass. It carries no FTP, heart rate, birth
  year, accounts, rides or location. It is a label, not a credential.
- A `RiderId` is a stable pseudonym, not a real name. It links a rider's sessions, so a rider
  who does not want that joins as a guest or shares a card only with friends.
- A card does not admit a rider to a session. Admission stays with the per-ride certificate and
  invite of ADR 0035. A rider may put the card and a signature over
  `(RideId, certificate fingerprint, RiderId)` in the reply, so the host can check a block
  before admitting and peers can check that the card belongs to the link. Without it, the card
  is fetched after admission and a block applies then. The attestation is optional: riding
  works without an identity.

**Moving a profile.** The profile already holds body and bike mass, drivetrain, power and
heart-rate zones, units and display choices; the export carries them, so a new device starts
with the same bike and zones, not only the name.

- **Move to my device**: export an encrypted `.oqrider` file with the profile, the identity key
  and, optionally, rider settings and HUD layout; never the training accounts or computer
  settings. Encryption reuses primitives already in the tree (PBKDF2-HMAC-SHA-512 and
  AES-256-GCM, ADR 0043); the passphrase never leaves the rider.
- **Share my card**: export only the public card, as a file or a QR code. It cannot be used to
  join as the rider and reveals only what the rider chose to show.
- **Import**: verify the format and signature, show what will be created or merged, and never
  overwrite an existing profile silently. Two profiles with the same `RiderId` offer a merge;
  a different key is a different rider.
- Transport is the rider's choice: the existing file-sync setup, a USB stick, a messenger or a
  QR code in person. ORQWA uploads nothing.

**Friends, blocks and reports.**

- `friends.toml` and `blocks.toml` are local lists of `RiderId`s with pet names and dates.
  There is no global friends graph and no friend request that needs a server.
- A block refuses admission when the reply carries that card with a valid attestation and
  hides the rider's card; otherwise the host removes the rider when the card arrives. It is a
  convenience, not a security boundary: a determined rider can make a new key.
- Without a hosted service there is no in-app report channel. **Report** means block locally and
  optionally export the session details for the maintainers; the UI says so instead of
  promising a report that goes nowhere.

**What a session shares.**

- The roster keeps today's minimum: name, rider-plus-bike mass, rider weight and avatar.
- Power and cadence are exchanged as ride state. FTP, heart rate, birth year, accounts, ride
  history and exact location are never part of a roster, a card or a peer message.
- A card travels in the reply when the rider allows it, or is fetched after admission. A guest
  can join with an ephemeral key and no card.
- Changing weight or avatar updates the roster at a low rate. Changing profile during a ride is
  not allowed; it ends the session or waits for the next one.

**Loss and rotation.**

- Losing the private key means a new `RiderId`. Friends re-add the new card; there is no
  recovery service.
- A card may name a successor key, signed by the old key, so friends can follow a deliberate
  rotation. It does not recover a lost key or undo a block.

**Why Ed25519, not the world suite.** A card must fit a QR code and be cheap to verify on a
phone. The hybrid Ed25519 + ML-DSA-65 suite of ADR 0043 is right for multi-year world
signatures but too large for a card. Cards carry a suite name, so a later post-quantum card
format can be added without guessing which one a file uses.

## Discovery and distribution without a central server

No core flow may depend on an ORQWA-operated server. The project has no budget for one, riders
ride offline, and a central directory would learn who rides where. Servers may appear as
optional conveniences run by riders, clubs or mirrors; they are never the only path.

| Need | First version | Optional later | Not built |
| --- | --- | --- | --- |
| Find a session | Invite code or QR over any channel | LAN beacon, community directory | ORQWA directory |
| Connect across NAT | Direct QUIC and STUN; LAN or hotspot | Rider- or club-run relay | Project relay |
| Move a profile | Encrypted file; card by file or QR | — | Account service |
| Friends and blocks | Local lists | Signed friend lists | Global social graph |
| Find an area | Local build or cache; peer seeding | HTTP mirrors, IPFS | Central CDN |
| Weather | Preset | Free API | Paid or account API |

**Finding a session.**

- **First version: the invite is the rendezvous.** A host shares a code or QR through any
  private channel. The code already carries the host's certificate pin, ride identifier,
  addresses and, in a world session, the area key. No account, directory or presence service is
  involved.
- **Same network: a local beacon.** A host can announce a session on the LAN or hotspot,
  opt-in, with no internet. A bounded UDP broadcast needs no new dependency; mDNS/DNS-SD is
  nicer but is a new crate and needs approval. The beacon carries the same signed session
  record as an invite, never ride state.
- **Different homes: direct QUIC with STUN, no relay.** This is the existing ADR 0035 model.
  STUN is a lookup, not a service the ride depends on: riders can name their own servers, and
  LAN or hotspot needs none. Some networks, especially carrier-grade NAT, cannot connect. The
  app says so and offers a local network, IPv6, port forwarding, or waiting for a later
  rider-provided relay. A relay is a role a club or a technical rider can run; it is not a
  project service, and it sees only ciphertext and connection metadata.
- **Public discovery is not in the first version.** Finding strangers nearby needs hosting,
  moderation and a privacy story the project does not have. If it comes later, the options are
  a community-run directory of signed records, DNS records published by hosts, or a DHT; none
  is an ORQWA-operated service. “Nearby” should be a coarse area chosen by the rider, never a
  device location.
- **Scheduled meetups** put a start time and time zone in the invite. Riders' clocks differ, so
  the app shows a countdown and allows a bounded late join; there is no time server.

**Finding an area.**

- Two names keep request and result apart:
  - `AreaKey` is the request: bounds, source snapshot date, zoom, generator version, road graph
    version and format version.
  - `BuildId` is the result: the hash of the manifest and its chunk list.
- Chunks are content-addressed. A chunk store can share chunks between neighbouring areas, so a
  new area downloads only what it lacks. Whole-area bundles remain useful for export and for
  devices that cannot build.
- Sources, in order: local cache, an admitted peer over the session link, HTTP mirrors, optional
  IPFS, then local generation. Every result is verified by hash before use.
- Map and elevation tiles still come from their public sources or a mirror; ORQWA does not
  proxy them. A prepared area is offline.
- Peer seeding is opt-in and bounded: only admitted riders, a byte budget, a stop control, and
  no seeding of paid or licensed worlds.
- A hash proves integrity, not authorship. A publisher can sign a manifest with its own key;
  maintainer worlds keep the hybrid signature of ADR 0043. Neither is a central authority.
- **A hash is also a fingerprint of a place.** Fetching a private area by hash from a public
  source reveals where the rider is going. Private areas travel only over authenticated peer
  links; public manifests use coarse bounds and never the rider's exact start or home.
- Attribution and source dates travel with the manifest and are shown in the app and in exports.
- An area is a snapshot. A newer map or elevation extract makes a new `AreaKey`; chunks from
  different keys are never mixed. Updating keeps the old area until the new build is complete.

**What a server would still be good for.** A mirror for popular areas, a relay for unreachable
networks, a directory for public events. Each is optional, replaceable and outside the core
ride. The app must work with none of them.

## How the rider chooses a direction

The road graph answers where a bike *can* go. It does not answer how the rider *asks* it to go
there. Three input modes share one small interface, so the ride loop never depends on any one of
them:

| Mode | How it works | Best for |
| --- | --- | --- |
| **Auto-follow** (default) | The app keeps the bike on the current road and handles junctions: continue on the same road, follow a chosen line, or wander by picking a connected branch. The rider pedals; the next turn is announced on the HUD and can be accepted or declined. | Most rides, trainers without a controller, riders who want to look around |
| **Manual steering** | A/D or the arrow keys, a gamepad stick, or on-screen left/right buttons change lane and choose a branch at a junction. | Junctions, short manoeuvres, riders who want control |
| **Phone as handlebars** | The phone's gyroscope and accelerometer, with the phone docked on the bars, turn a lean or a bar rotation into steering. Opt-in, calibrated before the ride, with a dead zone and a recentre action. | A more physical feel on a trainer; never required |

**Recommendation.** Ship auto-follow first: it makes “ride anywhere” work with the least input
and no new hardware. Add manual steering at the same time so a rider can take a junction
deliberately. Treat the phone sensor as an optional extra behind a setting, not a requirement.

**Rules that keep it honest.**

- Auto-follow is navigation, not teleportation. The rider still pedals, the grade still comes
  from the road, and a turn is a real turn.
- “Random road pick” is a **wander** preference, not a dice roll: it prefers ridable, connected
  roads, avoids dead ends, ferries and private ways, and can be seeded so a group shares the
  same wander.
- Auto-follow never fights the rider. Touching the controls hands control back immediately, and
  the next junction waits for a decision.
- The phone mode reads sensors only while the ride screen is active, asks once, and falls back
  to auto-follow if the sensor is missing, drifting, or the phone is picked up.
- No input mode changes physics or the trainer's resistance. They only choose the line.

## Interface and settings

The open world adds screens, not only scenery. Every new choice gets a home in the existing
interface, and the defaults keep a rider who never opens settings on the simplest path.

![Concept mockup of the Riding settings page](images/open-world/settings-mockup.png)

<sub>Concept mockup, not a screenshot. It shows the steering, sensitivity and surface-audio
settings a road-bounded free ride needs.</sub>

**Entry points.**

| Where | What it does |
| --- | --- |
| Course page | **Ride** follows the course. **Free ride** rides its road, changing lane, with no finish. |
| Ride anywhere | A map, a place or road search, a pin that snaps to the nearest ridable road, **Ride here** and **Surprise me**. |
| Session panel | The current world session: solo, private group or online, the invite code and who is present. |

**In the ride.**

- A small steering indicator names the active mode and shows the lane position. Auto-follow
  announces the next junction and offers a way to decline it.
- The HUD adds surface, weather and, in a session, nearby riders. The existing metrics stay
  where they are.
- While an area downloads, the ride screen says what is coming and how long it will take
  instead of showing an empty world.
- No new control is required to ride. Auto-follow is the default.

**Settings pages.** New settings live in the existing settings window, grouped by the task a
rider is doing:

| Page | Settings |
| --- | --- |
| **Riding → Steering** | Mode (auto-follow, manual, phone); sensitivity; dead zone; recentre; invert; gamepad; whether the plain arrows steer or move the camera |
| **Riding → Surfaces & sound** | Surface audio volume and layers (tyre, gravel, cobbles, dirt); live weather opt-in; time of day |
| **Rider → Identity** | My card and QR; move a profile to another device; import a card or profile; known riders; blocked riders |
| **World → Downloads** | Prepared areas and their size; shared chunk store; storage limit; prefetch ahead; delete an area; seed to friends (off by default); allow downloads over mobile data |
| **World → Sources** | HTTP mirrors; IPFS on or off; verify by hash; publish an area (off by default) |
| **Sessions → Privacy** | Default mode (solo, private, online); invite-only; share the area with a joiner; block; export details; public listing (later, disabled) |
| **Sessions → Group** | Invite code, QR code, LAN and offline mode, voice, rider limit |

**Rules for the interface.**

- Defaults are safe: solo, auto-follow, no publishing, no mobile downloads, no live location.
- A setting that cannot work on this device (no gyroscope, no IPFS daemon, no cached area) is
  shown disabled with the reason, not hidden.
- Phone sensor settings are set on the phone that provides the sensor. The desktop shows
  their status and can recentre them, but does not pretend to own the hardware.
- Destructive actions (delete an area, leave a session, stop publishing) are confirmed.
- The map draws the ridable network, not every OpenStreetMap way, so it never promises a road
  the graph does not have.
- Keyboard, touch and gamepad reach the same actions. The ride itself never requires a
  pointer.

**What this costs.** These are real screens and states: roughly one PR per page group, plus
the in-ride indicators and their translations. Profile identity and transfer add one storage
format, one reply field and one settings page, not a new service. The stage sizes below include
them.

## Why this is a natural next step

The expensive parts are already here:

| Capability | Where it stands |
| --- | --- |
| Real terrain and map data | `orqwa-terrain` and `orqwa-osm`, cached offline; `Osm::area(bbox, zoom)` already loads an arbitrary area |
| World generation | `orqwa-world` builds terrain chunks, road, streets, tracks, buildings, water, vegetation and props |
| Realistic look | ADR 0020: smooth shading, PBR materials, baked textures, real proportions |
| Memory-bounded worlds | ADR 0040: chunks are built into a store and read on demand; `WorldChunks` streams what is drawn |
| Streaming around the rider | `world_streaming.gd` already uploads chunks near the rider first and keeps a bounded residency |
| Weather, seasons and sound | Time-of-day and weather presets, rain, wind, drivetrain sound, seasonal materials |
| Group riding | `orqwa-net`: host-star QUIC, invite codes, TLS pinning, bounded state at 5 Hz, up to eight riders |
| Rider profiles | `profiles/<id>/profile.toml` per rider, file-synced (ADR 0002); no account, but no stable cross-session identity either |
| Discovery | Invite codes only; no LAN beacon, directory or relay |
| Authored and sold worlds | Signed `.oqx` worlds with streamed sections, licences and attribution |
| Physics and trainer control | Full speed model, grade, difficulty, descent modes; trainer receives simulated grade |

What is missing is the **area** as a first-class object, and the identity and distribution
pieces that let riders share one without a service. That is a large change, but it reuses most
of the generation and networking code rather than replacing it.

## Relationship to the current roadmap

The proposal is additive. It does not replace a committed phase and it does not require a
rewrite of the world pipeline.

| Current work | Relationship |
| --- | --- |
| Route courses and `.oqc` files (R32–R37, ADR 0007) | Stay as they are. A route becomes one way to choose a line through an area. |
| Authored and signed worlds (R282–R299, ADR 0042–0043) | Complementary. Generated areas give breadth; authored worlds give hero places. Paid worlds keep their signed, non-public path. |
| Group rides (R159–R169, ADR 0035) | Reused. World sessions add a place-based way to meet, from an offline private group on a LAN to an online session with other people; they do not replace invite-based group rides. |
| Profiles and file sync (ADR 0002) | Reused. A profile stays a local file; an identity key and a signed card are added beside it, not an account. |
| World residency and streaming (ADR 0040, R223–R224) | Reused. Area chunks go into the same store and are read on demand. |
| Realistic look and graphics presets (R89, ADR 0020) | Reused. The area builder produces the same kinds of meshes; quality presets still decide detail. |
| Map detail and road surfaces (R142–R144, ADR 0033) | Extended. Area roads use the same surface detail; free riding makes it matter. |
| Weather, seasons and sound (R114, R153) | Extended. Presets remain the offline fallback; surface-aware sound and live weather come later. |
| Android limits (R100, R254–R255) | Respected. Ring streaming and storage checks are part of the design, not an afterthought. |

The main scheduling question is not whether this conflicts with current work, but whether the
area builder should start before or after the authored-world shop and the remaining graphics
acceptance items. That is a maintainer decision, not a technical dependency.

## The gap

- `orqwa-world::generate` is route-centric: it builds a road from a `Route`, walks
  `cells_near_route`, and limits terrain and map features to `CORRIDOR = 1500 m` either side.
  There is no road graph for an area without a route.
- `CHUNK_SIZE = 480 m`; visibility is 4.5 km and detail 1.8 km. The machinery for streaming is
  there, but the chunk index belongs to one route's world.
- A free ride moves along the route's road, but there is no graph to move along once that road
  ends or branches.
- Surfaces are coarse: road, street, track or terrain. The free-ride prototype scales rolling
  resistance by surface and stays on the road, but the classification is not yet taken from
  map tags or weather.
- Weather is a preset. Nothing connects the place and the day to the ride.
- Riders meet only through an invite. There is no stable rider identity, no LAN beacon and no
  directory; public listing would need hosting and moderation the project does not have.
- Scenery is shared as whole files. There is no chunk-level content addressing, so neighbouring
  areas cannot share work and a group cannot seed one area to each other.
- Profiles are local files with no identity across devices or sessions. Group rides
  authenticate a per-ride certificate, not a rider.

## Proposal at a glance

| Stage | Outcome | Size (rough) |
| --- | --- | --- |
| 0. Free ride on the corridor's road | Road-following with auto-follow and manual steering, surface resistance and trainer grade proven in the current world | done |
| 1a. Area world | A world around any point, built without a route | 3–5 PRs |
| 1b. Road graph | Every ridable road as a connected graph with stable IDs | 4–6 PRs |
| 1c. Rider on the graph | A free ride across the area, junctions and wander | 3–5 PRs |
| 2. Ring streaming | Seamless movement across area boundaries with bounded memory | 4–6 PRs |
| 3. Ride anywhere | Choose a place, ride without a route, save the ride | 3–4 PRs |
| 4. Surface, sound, weather | The place is felt: resistance, tyre sound, live conditions | 4–6 PRs |
| 5. World sessions | Solo, a private group offline or over the internet, or an invite-only online session | 4–6 PRs |
| 6. Distributed scenery | Content-addressed chunks and area bundles from peers, mirrors or optional IPFS | 4–8 PRs |
| 7. Scheduled meetups | Optional events with shared weather and time | later |

Each stage is independently useful and can stop without leaving the product broken. Stages 1
and 2 are the core investment; the rest builds on them. The sizes include the screens and
settings each stage adds, not only the Rust work.

## Stage 0 — Free ride on the current corridor's road

**Purpose.** Prove road-following, surface resistance and trainer grade before area generation
changes the world pipeline.

**Scope.**

- A `GroundSurface` value in `orqwa-domain` and a rolling-resistance factor per surface. Stage 4
  takes the classification from map tags; Stage 0 only needs the value and the factor.
- The route's road becomes a small road graph: distance along it, lane offset, and the ability
  to turn round. Side roads join it in Stage 1b.
- `Ride::free` keeps a road position, not a free 2D position. One steering value changes the
  lane, so auto-follow, the keyboard and the phone sensor can share the same code.
- Auto-follow keeps the bike on the route's road and holds the middle of the lane; manual
  steering changes the lane. Both turn round at either end.
- `RoadWidths::on_road` and the road mesh supply the surface and the ground under the wheels;
  the route's elevation supplies the grade. The rider cannot leave the carriageway.
- No finish, no route distance, no records tied to a route line; the ride saves with a GPS
  track.

**Acceptance.**

- The rider can move along the road, change lane and turn round.
- A rider can ride with no steering input at all, using auto-follow.
- Manual steering can take over and hand control back.
- The rider cannot leave the road network, cross a verge or cut through a field.
- Gravel and paving are measurably slower than asphalt at the same power.
- The trainer's resistance follows the road's grade.
- The ride can be saved and reopened.

**Status.** Stage 0 is done on `feat/open-world`. The rider moves along the route's
carriageway, changes lane within it, turns round at either end, and the ground under the wheels
sets the grade and the rolling resistance. Auto-follow holds the lane and hands it back after a
turn by hand, and the ride screen names the mode and the surface. A free ride saves as a track
with no route records. The phone handlebar stays optional; Stage 1a starts the area world.

## Stage 1 — Area world, road graph, rider

Stage 1 is three deliverables, each reviewable on its own. The first two can land without
changing the ride.

### Stage 1a — Area world

**Purpose.** Build the existing world from an area, with no route and no rider.

**Scope.**

- An `AreaKey` (bounds, source snapshot, zoom, generator and graph versions, format version)
  and an area manifest. `AreaKey` names the request; a separate `BuildId` hashes the result.
- `orqwa_world::generate_area` beside `generate`: the same chunk pipeline — terrain, land cover,
  buildings, urban surfaces, water, vegetation, props, barriers, earthworks — driven by the
  area's bounds and `Osm::area`, not a `Route`.
- A fixed test path through the area for the builder and the render tools, so the area can be
  inspected before a rider exists.
- A deterministic build and chunk hashes (invariant 6).
- Area chunks written to the existing world store, content-addressed and indexed by `AreaKey`.
  Prefer a global geographic chunk grid over area-local chunks, so neighbouring areas share
  chunks; the session frame is a rendering transform, not a storage key. If the existing store
  cannot take that shape yet, keep the manifest chunk-level so a later move does not invalidate
  areas.

**Acceptance.**

- Build a 2 × 2 km area around a point with no GPX file.
- Terrain, roads, buildings and water match the same area built from a route through it.
- The same area built twice produces the same chunk hashes, including across the x86-64 and
  ARM builds CI provides.
- A prepared area renders offline from its cached terrain and map tiles.
- Existing route worlds still build and ride unchanged.

### Stage 1b — Routable road graph

**Purpose.** Turn the area's mapped roads into a graph the rider can be placed on.

**Scope.**

- A graph of edges and nodes from `MapData::roads`, with junctions, bridges, tunnels, surfaces,
  widths, one-way and traffic side, layers and connectivity.
- One fitted centreline per edge, shared with the drawn road (invariant 1); each graph sample
  carries its edge ID, distance, width and height.
- Stable edge IDs from the map way, its segment range and a geometry fingerprint (invariant 2);
  a saved ride also keeps an anchor polyline so a later extract can relocate it.
- Dead ends, turn restrictions, ferries and private ways are classified, not invented.
- Validation: every edge connects, every sample is on the drawn carriageway, stacked roads are
  separated by height, and a rebuild keeps every ID.

**Acceptance.**

- A 2 × 2 km area's graph connects every ridable road; only mapped islands stay separate.
- Every graph sample passes `RoadWidths::on_road` at the sample's height.
- A rebuild keeps every edge ID and every chunk hash.
- The graph reports dead ends, ferries and private ways instead of routing through them.
- A saved ride reopens after an extract update, or names the road it lost and where.

### Stage 1c — Rider on the graph

**Purpose.** Move the free ride from one route road to the graph.

**Scope.**

- `FreeState` becomes `(edge, distance, lane, direction)` (invariant 3); the lane is relative to
  travel, and turning round mirrors it.
- Auto-follow holds the current edge and picks a branch at junctions; manual steering changes
  lane and takes a branch; the seeded **wander** uses the graph's preferences.
- The HUD, minimap, saved track, ghost and group state read the new position (invariant 7).
- The route's own road is one path through the graph; existing route rides still work.

**Acceptance.**

- Ride across the area on the generated roads; junctions connect; no holes at the edges.
- The rider cannot leave the graph; a branch is taken by auto-follow or by steering, not by
  crossing the verge.
- A wander ride leaves the start, crosses several junctions and returns without entering a dead
  end it cannot leave.
- A saved free ride reopens on the same edge, or on the nearest point after an extract change,
  with a warning.
- A rider crossing a tile boundary keeps a continuous position (invariant 4).
- Existing route worlds still build and ride unchanged.

**Open questions.**

- How much detail at the edge: build a margin beyond the playable area so the horizon and
  prefetch have data.
- How to handle borders, coastlines and very dense cities without a route to guide the build.
- How much relocation is acceptable when a way splits or merges, and when should the app ask
  instead of choosing?

## Stage 2 — Ring streaming

**Purpose.** Move across area boundaries without a loading screen.

**Scope.**

- A streamer in `orqwa-app` that keeps a ring of chunks around the rider, loads ahead along the
  road and speed, and releases what falls behind.
- Area stores keyed by `AreaKey` and content-addressed chunks; a small LRU of recent areas;
  prefetch of the next tile and the roads that leave the current one.
- Seamless terrain and road stitching across tiles; shared elevation and map inputs; the road
  graph stays connected across the boundary.
- One session frame (invariant 4): crossing a boundary changes chunks, not coordinates; if an
  area must carry its own origin, rebase the loaded chunks, rider, ghosts and peers in one step.
- Prefetch ahead along the current road and the likely next branch, not only a ring; cancel
  work the rider has passed or turned away from.
- The existing quality presets and memory checks apply; Android keeps its storage and memory
  guards.
- A coarse horizon that fills gaps while detailed chunks arrive, as the current distant land
  does.
- A download and prefetch indicator shows what is coming, its size and the time left, and can
  be cancelled from the ride screen.

**Acceptance.**

- Ride 20 km along roads through town and countryside without a visible loading pause.
- Memory stays within the same budget as a long route today.
- No cracks, doubled roads, missing buildings or broken junctions at tile boundaries.
- A rider crossing a tile boundary keeps a continuous position, heading and speed; nothing
  jumps when the frame or the area changes.
- Turning round and riding back reuses cached chunks.

## Stage 3 — Ride anywhere

**Purpose.** Make the open world reachable from the interface.

**Scope.**

- A **Ride anywhere** entry beside the course library: a map, place search, a start pin and
  “Ride here”; optionally “Surprise me”.
- The pin snaps to the nearest ridable road, up to 2 km away, and shows which road it chose.
  Beyond that it says there is no road nearby instead of starting in a field.
- The download prompt and prefetch indicator from Stage 2, with the mobile-data setting from
  the interface section.
- A free ride has no finish and no route profile. The HUD shows position, elevation, grade,
  surface and weather, and announces the next junction. The minimap follows the rider along the
  road.
- The **steering** setting from the interface section, changeable without restarting the ride.
- The ride saves as a normal activity with its GPS track, so history, FIT export and uploads
  keep working.
- Return to the start is a normal ride along the roads, not a teleport.

**Acceptance.**

- Pick a point anywhere with internet, snap to a road, prepare the area, ride, save and reopen
  it offline.
- A rider can ride without touching the controls, and can take a junction by hand.
- The phone mode works when docked, recentres on demand, and falls back cleanly when disabled.
- The rider cannot start or continue off the road network.
- The course library and existing route rides are unchanged.
- A rider who never imports a GPX can use ORQWA from the first start.
- Every new screen, tooltip and setting is translated, German included.

## Stage 4 — Surface, sound, weather

**Purpose.** Make the place felt, not only seen.

**Scope.**

- Extend the `GroundSurface` classification from Stage 0 with OSM tags (`surface`, `tracktype`,
  `highway`) and the road graph: asphalt, concrete, paving, cobbles, gravel, dirt and grassy
  tracks. A grassy track is still a mapped way, not open ground.
- A documented Crr table and a wetness multiplier. The trainer grade still comes from the road;
  resistance changes with the surface.
- Surface-aware audio layers: tyre roll on asphalt, gravel crunch, cobbles and dirt, in
  addition to the existing wind, drivetrain and rain.
- Optional live weather for the rider's place from a free source, with the current presets as
  the offline fallback. Weather affects visuals and sound; its effect on resistance stays
  small and documented.
- Time of day can follow the real local time or the rider's choice.

**Acceptance.**

- The same power is measurably slower on gravel than on asphalt, and slower again on a grassy
  track.
- Surface changes are audible without reading the HUD.
- Rain, wind and wet surfaces change together.
- Offline, the chosen preset still works.

## Stage 5 — World sessions: solo, private group, online

**Purpose.** Let riders share the open world without a central game server, or ride it alone.

**Session modes.** A **world session** is an area, a road graph version, a generator version and
a set of riders. It has three modes:

- **Solo.** No network. The default, and always available offline.
- **Private group.** A host and invited riders, up to the existing eight. Invite codes and the
  same authenticated transport as group rides. It can run **entirely offline** on a local
  network, a hotspot or a direct link, with no internet and no rendezvous service, or over the
  internet with the same codes. A joiner who lacks the area can receive a bounded, verified
  area bundle from the host over the connection; otherwise each rider prepares the area from
  their own cache.
- **Online with other people.** Invite-only over the internet in the first version: the same
  codes and transport as a private group, with riders in different places. Public discovery is
  a separate, later decision (see
  [Discovery and distribution](#discovery-and-distribution-without-a-central-server)); it is
  not part of this stage.

**Scope.**

- Extend `orqwa-net` from invite-only group rides to a world session that carries the `AreaKey`,
  road graph version and generator version.
- Exchange only rider state: road position, lane, heading, speed, power, cadence, avatar, name.
  A rider may also put a signed card in the reply or present it after admission (see
  [Identity, profiles and trust](#identity-profiles-and-trust-without-accounts)); the card is
  optional.
- Interest management: nearby riders only, a bounded roster, 5 Hz coalesced state, the same
  resource limits as today.
- The offline private group reuses the existing LAN and local-test modes.
- A joiner whose `AreaKey` differs is offered the host's verified bundle when the host allows
  sharing, or told which input differs. It is never silently placed in a different world.
- No relay is added; the discovery section states the limit and the later rider-run option.

**Acceptance.**

- Solo riding works with no network at all.
- A private group rides together on a LAN with no internet, including when one rider needs the
  area bundle from the host.
- An online session shows invited riders in the same area on the same roads; no directory is
  contacted.
- A guest, a local profile and an imported identity can all join; identity never changes
  physics, trainer control or the saved activity.
- A profile exported on one device imports on another with the same `RiderId`; a shared card
  carries no private key and no training accounts.
- Importing a profile or resolving a `RiderId` contacts no server.
- A dropped rider reconnects or disappears without ending the local ride.
- A rider with a different area, road graph or generator is offered the bundle or refused with
  a clear message.
- A host can block a card-bearing rider by `RiderId`; a guest can be removed but may return
  with a new key, as the guide says.
- No remote message can change local physics, trainer control or the saved activity.

## Stage 6 — Distributed scenery

**Purpose.** Share prepared areas without every device rebuilding everything, and without a
central content server.

**Scope.**

- `AreaKey` names the request and `BuildId` the result, as in
  [Discovery and distribution](#discovery-and-distribution-without-a-central-server).
- Content-addressed chunks, not only whole-area bundles: a chunk store shares chunks between
  neighbouring areas, so a new area downloads only what it lacks. Whole-area bundles remain a
  convenience for export and for devices that cannot build.
- Two bundle types:
  - **Inputs bundle** (small): terrain and map tiles plus the manifest. Anyone can rebuild the
    area locally and verify the result.
  - **Built bundle** (large): the generated chunks, for devices that cannot afford the build.
    Verified against the manifest hash and, where trust matters, a signature.
- A `ScenerySource` boundary: local cache, then an admitted peer over the session link, then
  HTTP mirrors, then optional IPFS, then local generation. The rest of the app does not know
  which one answered.
- Peer seeding is opt-in and bounded: admitted riders only, a byte budget, a stop control, and
  no seeding of paid or licensed worlds. It is the no-server path for a group.
- IPFS is a transport, not a guarantee: content must be pinned by someone, gateways can be
  slow, and the app must fall back to peers, direct downloads or local generation.
- A hash proves integrity, not authorship. A publisher can sign a manifest with its own key;
  maintainer worlds keep the hybrid signature of ADR 0043.
- Paid and licensed worlds stay out of public swarms; they keep the signed `.oqx` path of
  ADR 0043.
- Publishing an area reveals where it is; default to not publishing. A hash is also a
  fingerprint of a place, so private areas travel only over authenticated peer links, and
  public manifests use coarse bounds and never the rider's exact start or home. The World and
  Sources settings in the interface section hold the controls.
- Attribution and source dates travel with the manifest and are shown in the app and in
  exports.

**Acceptance.**

- Two devices with the same `AreaKey` produce the same `BuildId`.
- An adjacent area downloads only the chunks it lacks.
- A group with one prepared host serves the area to joiners over the session link, verified by
  hash; on a LAN, with no internet.
- A tampered chunk or bundle is refused before any chunk is used.
- A cached area rides offline; an uncached area falls back to generation.
- Removing IPFS support leaves peer seeding, HTTP and generation working.
- A public fetch reveals only the coarse area; a private area is not announced.

## Stage 7 — Scheduled meetups (optional)

**Purpose.** Turn a world session into a planned event: a start time, a meeting road and shared
weather and time.

**Scope.**

- A host schedules a session for an area and a road; friends join with a code or, once it
  exists, a public listing. The invite carries the start time; there is no time server.
- Shared conditions, rider state, voice (existing), no persistent world state.
- Same limits and moderation as group rides. No global MMO, no always-on world server.

This stage is deliberately last. It depends on Stages 1, 2 and 5 and should not delay them.

## Architecture

```mermaid
flowchart LR
  DEM[Terrain tiles] --> AREA[Area builder]
  OSM[OpenStreetMap tiles] --> AREA
  AREA --> ROAD[Road graph]
  AREA --> MANIFEST[Area manifest + BuildId]
  AREA --> CHUNKS[Content-addressed chunks]
  ROAD --> STREAM[Ring streamer]
  CHUNKS --> STORE[Chunk store]
  STORE --> STREAM
  STREAM --> WORLD[Godot world]
  ROAD --> RIDE[Road-constrained free ride]
  MANIFEST --> CACHE[Local cache]
  HTTP[HTTP / mirrors] --> CACHE
  IPFS[IPFS, optional] --> CACHE
  PEERS[Other riders] <--> CACHE
  CACHE --> AREA
  RIDER[Rider state] <--> NET[orqwa-net QUIC]
  NET <--> PEERS
  ID[Rider identity + card] --> NET
```

**Core boundaries.**

- `orqwa-world`: `AreaKey`, `BuildId`, area road graph, deterministic chunk build, road surface
  sampling.
- `orqwa-app`: area preparation, ring streaming, free-ride orchestration, session mode.
- `orqwa-session`: road-constrained free ride state, lane and junction choice, surface
  resistance.
- `orqwa-domain`: `GroundSurface` and the resistance table.
- `orqwa-storage`: profile identity, card export and import, friends and blocks.
- `orqwa-net`: world sessions (`solo`, `private group`, `online`), LAN/direct or internet
  transport, presence and bounded state, and a card exchange in the reply or after admission.
  An offline private group never starts discovery or internet access.
- `orqwa-gd` and Godot: presentation only, as today.

**What stays the same.**

- All logic in Rust; Godot renders.
- Existing route courses, video courses, workouts and authored worlds.
- Offline-first: a prepared area is a local cache; no account or game server is required to
  ride.
- Small, reviewable PRs and an ADR for each significant decision.

**Security and privacy principles.**

- No networking starts because the app opens. Area sessions and sharing are explicit opt-ins.
- Area sessions reuse the authenticated, pinned, bounded transport of ADR 0035; remote state
  never changes local physics, trainer commands, heart rate or the saved activity.
- A rider identity proves continuity, not a person. It never admits a connection; the per-ride
  certificate does. A copied card is a claim, not a key.
- Content is verified by hash before it is used. A hash proves integrity, not authorship; a
  signature names the publisher. Paid or licensed content is verified by the existing
  signatures before any parser sees it.
- Scenery data is data, never code. Parsers stay bounded and fuzzed.
- Exact location is private by default. Public listings, if any, use coarse areas and explicit
  consent; a private area is fetched over an authenticated link, not announced by its hash.
  Heart rate and home location never leave the rider's device.
- Paid worlds are never placed in public swarms.

## What this brings

Routes are a good workflow for training, but they put a preparation step in front of every ride
and limit the content to what a rider thought to import. An open world removes that step and
turns the map itself into the content, while keeping the physics and training tools ORQWA
already has.

- **Riders** get a ride without a GPX, every road and valley as reachable content, and a reason
  to open ORQWA on a day without a planned workout. Friends can meet on a road network in a
  private group or an online session instead of exchanging a course file first, and a profile
  moves between their own devices without an account.
- **The project** gets a clear difference from route-based indoor cycling apps: an open world
  with training physics, not a game with a trainer bolted on. It reuses the existing terrain,
  map, world, streaming, weather, audio and networking work, and gives community content a path:
  shared areas, authored places and the signed world shop.
- **The ecosystem** gets area bundles beside authored worlds: generated areas for breadth,
  authored worlds for hero places. IPFS stays optional, with no token, chain or subscription.

This is not a claim that ORQWA becomes Microsoft Flight Simulator. It is the cycling version of
the same idea: a believable world, real physics, and the freedom to choose which road to ride.

## Risks and mitigations

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Area generation is a large refactor | Slips the roadmap | Stage 1 behind an `AreaKey` boundary; route worlds unchanged; stop after any stage |
| Road graph gaps or disconnected ways | A ride reaches a dead end or an island | Build from the full mapped network; turn round at dead ends; report missing links; do not invent roads |
| Riders expect to cut across terrain | The road-only rule feels restrictive | State it in the UI and the guide; the map shows the ridable network; a grassy track is still a road |
| Settings sprawl | Riders cannot find the option they need | Group by task, not by subsystem; search; safe defaults; one page per group |
| Mobile settings overload | The ride screen becomes a cockpit | Settings live in the settings window; the ride screen shows only what changes |
| Phone sensor permission, drift or damage | The mode fails, pulls or distracts | Opt-in, calibrate, dead zone, recentre, fall back to auto-follow; only on a trainer; every mode works without it |
| The map promises a road the graph lacks | A rider starts and cannot move | Draw the ridable graph, mark a result with no road nearby, and explain the rule in the guide |
| Auto-follow takes an unwanted turn | The rider feels out of control | Announce the next turn, let the rider decline it, and hand control back the moment the controls are touched |
| Generated scenery is weaker away from roads | Looks empty or wrong | Start with roads, land cover, water and vegetation; authored worlds for hero places; quality gates per stage |
| Memory and GPU cost on mobile | Crashes or low FPS | Ring streaming, existing residency store, Android memory/storage checks, Low preset budgets |
| Data licensing | Cannot ship derived data | Keep OSM attribution and ODbL terms in manifests and exports; free data only; no proprietary imagery |
| IPFS latency and availability | Poor first ride | Local cache and peers first; HTTP mirrors; generation fallback; IPFS optional |
| Privacy | Exact location leaks | Off by default; coarse area if public listing is ever added; private areas over authenticated links; no heart rate or home location in state |
| A rider's identity key is lost or copied | Friends cannot recognize the rider, or someone claims the card | The key is a local file; export/import is explicit; a card is a claim, not a credential; friends re-add a new key; no recovery service |
| An area hash reveals a private place | Location privacy | Private areas only over authenticated peer links; public manifests use coarse bounds; never include the start point |
| Offline group lacks the area | Friends cannot join without internet | Host shares a bounded, verified area bundle over the local connection; otherwise each prepares it from their cache |
| No relay on carrier-grade NAT | Some friends cannot connect | State the limit; LAN/hotspot, IPv6, port forwarding; a rider-provided relay is a later decision, not a project service |
| Peer seeding costs upload | The host's connection saturates | Opt-in, byte budget, admitted riders only, stop control; prepare from cache first |
| Public discovery attracts abuse | Bad experiences, no one to report to | No public listing in the first version; invite-only sessions; local block; a hosted report channel is a separate decision, not a promise |
| Untrusted content | Parser or security bugs | Hash and signature checks; fuzz targets; bounded parsers; no code execution; paid worlds excluded from public swarms |
| Determinism drift | Hashes and caches invalidate | Version the generator and road graph in the area key; rebuild on change; never mix versions silently |
| Scope creep into an MMO | Endless work | Explicit non-goals; max eight riders; no persistent world state |

## Non-goals

- A global persistent MMO or an always-on public world.
- Off-road riding across terrain, parks or fields. The bike stays on the road network.
- Using the phone as a steering input while riding outdoors. The sensor mode is for a bike on a
  trainer.
- A route or world editor (authored worlds remain a separate, signed path).
- Streaming proprietary aerial imagery or paid map data.
- Replacing structured workouts, video courses or route rides.
- A user account, a global friends graph or an ORQWA-operated directory.
- A relay or content server operated by the project. Riders and clubs may run one; the app
  must work without it.
- A content delivery network. Peers, HTTP mirrors and IPFS are optional sources.
- Sharing paid worlds. Their licence and signature rules stay as they are.

## Delivery and decision requested

**Proposed order.** Stage 0 is done. Start Stage 1a (the area world) as the next major world
task, then 1b and 1c. Stages 3 and 4 can follow in either order once an area can be ridden.
Stage 5 depends on Stages 1 and 2. Stage 6 depends on the area manifest and a stable generator.
Stage 7 is optional and last.

**Decisions requested from the maintainers.**

1. Approve the direction: the world becomes the primary object; routes remain a supported way
   to ride.
2. Approve an ADR for the open-world direction ([ADR 0048](adr/0048-open-world.md), proposed)
   and assign requirement IDs when the scope is agreed.
3. Choose the next step:
   - **A (recommended):** an area-builder spike behind `AreaKey`, with a small 2 × 2 km test
     area, a road graph and a test rider that cannot leave it. No UI changes.
   - **B:** defer the open world and keep the current route-based roadmap.
4. Confirm that Stage 1 adds **no new external dependency**. IPFS, live weather, a LAN beacon
   and any rendezvous service come later, each behind its own decision.
5. Confirm the priority against the current roadmap (authored worlds and the shop, group-ride
   polish, graphics work) so the work does not compete silently with committed items.
6. Approve that a rider identity is a local key pair and a signed card, not an account; a
   profile moves as an encrypted file and a card introduces it, never through an ORQWA service
   ([ADR 0049](adr/0049-rider-identity-and-discovery.md), proposed).
7. Approve invite-first discovery: no ORQWA-operated directory, relay or CDN in the first
   version. LAN discovery, public listing and rider-run relays are separate later decisions.

**What the next PR would contain.** An `AreaKey` type and a `BuildId` hash,
`orqwa_world::generate_area` beside `generate`, a fixed test path through a small 2 × 2 km
area, and a chunk-hash test that builds the area twice. No rider, no road graph, no UI, no
networking, no new dependency.

## Appendix — alternatives considered

- **Extend the corridor around the route.** Cheaper, but still route-bound. It does not deliver
  “ride anywhere”.
- **Pre-generate the whole planet.** Impossible in storage and build time; the area tile model
  is the only bounded version.
- **Stream raw map tiles and draw them flat.** Fast to start, but loses the 3D world, physics
  and the realistic look that already exist.
- **Only authored `.oqx` worlds.** Excellent for hero places, but not for anywhere; they are
  built outside ORQWA and some are sold.
- **A central world server.** Contradicts offline-first, privacy and the project's zero-budget
  constraint. Content addressing and optional peer transport fit better.
- **A full MMO.** Out of scope; bounded area sessions keep the security and moderation surface
  small.

## Appendix — open questions

- Square tiles or hexagons, and what size gives a good build time on an M1 and an Android
  tablet?
- How much of a city can be built before the road graph and buildings dominate the frame?
- Which optional discovery is worth a dependency: a LAN beacon, DNS records published by
  hosts, or a community-run directory?
- Should a card always travel in the reply when the rider has one, or only on request after
  admission? What is the smallest useful profile export: card only, profile, or profile plus
  rides?
- Global chunk grid or area-local chunks: does the storage win justify the change now?
- Which phone mapping feels right: lean, bar rotation, or a blend — and how much dead zone?
- Are steering settings global, per rider profile or per bike?
- How much of the map is shown before an area is downloaded: a small radius, the whole graph,
  or a preview?
- Should the lane indicator be always visible, or only while steering manually?
- Which free weather source is acceptable under R2 (zero budget, no account), and what is the
  offline story?
