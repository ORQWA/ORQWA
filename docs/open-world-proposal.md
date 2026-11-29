# Proposal — Ride anywhere: an open road world for ORQWA

- Status: **draft for maintainer discussion**
- Date: 2026-11-29
- This is not an ADR and assigns no requirement IDs yet. It proposes a direction, a
  staged delivery and the decisions needed to start.
- Related: [ADR 0005](adr/0005-elevation-data.md) (terrain), [ADR 0007](adr/0007-course-files.md)
  (course files), [ADR 0008](adr/0008-vector-tiles.md) (OpenStreetMap), [ADR 0020](adr/0020-realistic-look.md)
  (realistic look), [ADR 0025](adr/0025-kept-worlds.md) (kept worlds), [ADR 0035](adr/0035-group-rides.md)
  (group rides), [ADR 0040](adr/0040-world-residency.md) (world residency),
  [ADR 0042](adr/0042-world-files.md) and [ADR 0043](adr/0043-signed-licensed-worlds.md)
  (authored and signed worlds).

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
6. Make area data shareable by content hash, with IPFS as an optional transport.

**Ride anywhere is bounded to roads.** The rider chooses any road, but the bike follows the
road graph. There is no riding across fields, parks or open terrain. This is a deliberate
constraint, not a temporary limitation: it keeps the simulation honest, avoids cutting through
buildings and ground, and makes the mapped road network the content.

The first slice — free riding along the existing corridor's road — is already being prototyped.
It is small and useful, but it is not the open world. It validates road-following, surface
resistance and trainer grade before area generation changes the world pipeline.

## Design rule: the rider stays on the road network

“Ride anywhere” means **any road**, not any point on the terrain. The bike moves along a road
graph:

- A ride position is an edge, a distance along it and a lane offset, not a free 2D point.
- Steering changes the lane, chooses a branch at a junction, or turns round at a dead end.
- The grade and surface come from the road under the wheels.
- Leaving the network is not possible. A short driveway or a missing link is handled by the
  graph, not by cutting across the ground.

This rule shapes every stage below. The first prototype now keeps the rider on the route's
carriageway; Stage 1 replaces that one road with the area's road graph.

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
| **World → Downloads** | Prepared areas and their size; storage limit; prefetch ahead; delete an area; allow downloads over mobile data |
| **World → Sources** | HTTP mirrors; IPFS on or off; verify by hash; publish an area (off by default) |
| **Sessions → Privacy** | Default mode (solo, private, online); public listing; friends-only; share the area with a joiner; block and report |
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
the in-ride indicators and their translations. The stage sizes below include them.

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
| Authored and sold worlds | Signed `.oqx` worlds with streamed sections, licences and attribution |
| Physics and trainer control | Full speed model, grade, difficulty, descent modes; trainer receives simulated grade |

What is missing is the **area** as a first-class object. That is a large change, but it reuses
most of the generation code rather than replacing it.

## Relationship to the current roadmap

The proposal is additive. It does not replace a committed phase and it does not require a
rewrite of the world pipeline.

| Current work | Relationship |
| --- | --- |
| Route courses and `.oqc` files (R32–R37, ADR 0007) | Stay as they are. A route becomes one way to choose a line through an area. |
| Authored and signed worlds (R282–R299, ADR 0042–0043) | Complementary. Generated areas give breadth; authored worlds give hero places. Paid worlds keep their signed, non-public path. |
| Group rides (R159–R169, ADR 0035) | Reused. World sessions add a place-based way to meet, from an offline private group on a LAN to an online session with other people; they do not replace invite-based group rides. |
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
- The rider's ground is the route's elevation. There is no road graph to move along once the
  route's own road ends or branches.
- Surfaces are coarse: road, street, track or terrain. The free-ride prototype scales rolling
  resistance by surface, but the classification is not yet taken from map tags or weather, and
  the prototype can leave the road.
- Weather is a preset. Nothing connects the place and the day to the ride.
- Riders meet only through an invite. There is no notion of “who is riding near here”.
- Scenery is shared as files. There is no content-addressed way to fetch a known area.

## Proposal at a glance

| Stage | Outcome | Size (rough) |
| --- | --- | --- |
| 0. Free ride on the corridor's road | Road-following with auto-follow and manual steering, surface resistance and trainer grade proven in the current world | 2–3 PRs; prototype rework |
| 1. Area builder | A rideable world around any point, with all roads in the area | 6–10 PRs |
| 2. Ring streaming | Seamless movement across area boundaries with bounded memory | 4–6 PRs |
| 3. Ride anywhere | Choose a place, ride without a route, save the ride | 3–4 PRs |
| 4. Surface, sound, weather | The place is felt: resistance, tyre sound, live conditions | 4–6 PRs |
| 5. World sessions | Solo, a private group offline or online, or an online session with other people | 4–6 PRs |
| 6. Distributed scenery | Content-addressed area bundles, HTTP first, IPFS optional | 4–8 PRs |
| 7. Scheduled meetups | Optional events with shared weather and time | later |

Each stage is independently useful and can stop without leaving the product broken. Stages 1
and 2 are the core investment; the rest builds on them. The sizes include the screens and
settings each stage adds, not only the Rust work.

## Stage 0 — Free ride on the current corridor's road

**Purpose.** Prove road-following, surface resistance and trainer grade before area generation
changes the world pipeline.

**Scope.**

- A `RoadSurface` value in `orqwa-domain` (asphalt, concrete, paving, cobbles, gravel, dirt,
  grassy track) and a resistance factor.
- The route's road becomes a small road graph: distance along it, lane offset, and the ability
  to turn round. Side roads join it in Stage 1.
- `Ride::free` keeps a road position, not a free 2D position. A single `Steer` intent — follow,
  left, right, back — is produced by whichever input mode is active, so auto-follow, the
  keyboard and the phone sensor all drive the same code.
- Auto-follow keeps the bike on the route's road and turns round at its end. Manual steering
  changes the lane and can turn round.
- `RoadWidths::on_road` and the road mesh supply the surface and grade; the rider cannot leave
  the carriageway.
- No finish, no route distance, no records tied to a route line.
- The ride saves with a GPS track.

**Acceptance.**

- The rider can move along the road, change lane and turn round.
- A ride completes with no steering input at all, using auto-follow.
- Manual steering can take over and hand control back.
- The rider cannot leave the road network, cross a verge or cut through a field.
- Gravel and cobbles are measurably slower than asphalt at the same power.
- The trainer's resistance follows the road's grade.
- The ride can be saved and reopened.

**Status.** A prototype is on a feature branch. It currently allows leaving the road; that
steering is a throwaway spike. The ground sampling and surface resistance remain useful, but the
target is the road-constrained movement above. Stage 1 provides the graph that makes it useful
beyond one road.

## Stage 1 — Area builder

**Purpose.** Make `orqwa-world` able to build a world from an area, not only from a route.

**Scope.**

- An `AreaKey` (projection origin, size, source zoom, generator version) and an area manifest.
- A **routable road graph** for every road in the area, built from `MapData::roads`, with
  junctions, bridges, tunnels, surfaces, widths, traffic side and connectivity. The existing
  route road becomes one path through that graph.
- The rider's free position is on the graph: an edge, a distance and a lane offset. Auto-follow
  keeps the current road and picks a branch at junctions; manual steering overrides it. There is
  no off-road movement.
- A **wander** mode picks connected branches with a stated preference (paved, quiet, scenic) and
  a seed, so a group can ride the same generated loop.
- Reuse the current chunk pipeline: terrain, land cover, buildings, urban surfaces, water,
  vegetation, props, barriers, earthworks.
- A deterministic build: the same inputs and generator version produce the same world. This is
  what makes caching, verification and sharing possible later.
- Area chunks written to the existing world store, indexed by area key.

**Acceptance.**

- Build a 2 × 2 km area around a point with no GPX file.
- Ride across it on the generated roads; junctions connect; no holes at the edges.
- The rider cannot leave the road graph; a branch is taken by auto-follow or by steering, not
  by crossing the verge.
- A wander ride leaves the start, crosses several junctions and returns without leaving the
  graph or entering a dead end it cannot leave.
- The same area built twice produces the same chunk hashes.
- A prepared area rides offline from its cached terrain and map tiles.
- Existing route worlds still build and ride unchanged.

**Open questions.**

- Area shape and size: square tiles on the local projection, or hexagons? Start with square
  tiles aligned to the chunk grid.
- How much detail at the edge: build a margin beyond the playable area so the horizon and
  prefetch have data.
- How to handle borders, coastlines and very dense cities without a route to guide the build.
- How to handle dead ends, ferries, private roads and construction: turn round, refuse the
  branch, or route around it? The first version should turn round rather than invent a link.

## Stage 2 — Ring streaming

**Purpose.** Move across area boundaries without a loading screen.

**Scope.**

- A streamer in `orqwa-app` that keeps a ring of chunks around the rider, loads ahead along the
  road and speed, and releases what falls behind.
- Area stores keyed by `AreaKey`; a small LRU of recent areas; prefetch of the next tile and
  the roads that leave the current one.
- Seamless terrain and road stitching across tiles; shared elevation and map inputs; the road
  graph stays connected across the boundary.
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
- Turning round and riding back reuses cached chunks.

## Stage 3 — Ride anywhere

**Purpose.** Make the open world reachable from the interface.

**Scope.**

- A **Ride anywhere** entry beside the course library: a map, place search, a start pin and
  “Ride here”; optionally “Surprise me”.
- The pin snaps to the nearest ridable road. Search results show that road; if there is none
  within a reasonable distance, say so instead of starting in a field.
- Before the first ride in a new area, tell the rider what will be downloaded and how large it
  is; ask before using mobile data.
- A free ride has no finish and no route profile. The HUD shows position, elevation, grade,
  surface and weather, and announces the next junction. The minimap follows the rider along the
  road.
- A **steering** setting offers auto-follow (default), manual keys or buttons, and the phone
  sensor when one is present. Changing it takes effect without restarting the ride.
- The Ride anywhere screen, its search results, the steering settings and the download prompt
  are translated; no string is hard-coded.
- The map shows the ridable network, not every OpenStreetMap way, and marks a search result
  with no road nearby instead of offering a start in a field.
- The ride saves as a normal activity with its GPS track, so history, FIT export and uploads
  keep working.
- Return to the start is a normal ride along the roads, not a teleport.

**Acceptance.**

- Pick a point anywhere with internet, snap to a road, prepare the area, ride, save and reopen
  it offline.
- A rider can complete a ride without touching the controls, and can take a junction by hand.
- The phone mode works when docked, recentres on demand, and falls back cleanly when disabled.
- The rider cannot start or continue off the road network.
- The course library and existing route rides are unchanged.
- A rider who never imports a GPX can use ORQWA from the first start.
- Every new screen, tooltip and setting is translated, German included.

## Stage 4 — Surface, sound, weather

**Purpose.** Make the place felt, not only seen.

**Scope.**

- Surface classification from OSM tags (`surface`, `tracktype`, `highway`) and the road graph:
  asphalt, concrete, paving, cobbles, gravel, dirt and grassy tracks. The rider stays on the
  road network; a grassy track is a mapped way, not open ground.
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
  area bundle from the host over the local connection; otherwise each rider prepares the area
  from their own cache.
- **Online with other people.** An opt-in area session that other ORQWA riders in the same area
  can find, or join by invitation. Public listing is a separate choice from riding online;
  friends-only and invite-only sessions stay private. A small rendezvous directory can come
  later; it is not required for the first version.

**Scope.**

- Extend `orqwa-net` from invite-only group rides to a world session: the host advertises the
  `AreaKey`, road graph version and generator version; joiners confirm they have the same area
  or receive it from the host.
- Exchange only rider state: road position, lane, heading, speed, power, cadence, avatar, name.
  Never trainer commands, heart rate or local recording.
- Interest management: nearby riders only, a bounded roster, 5 Hz coalesced state, the same
  resource limits as today.
- The offline private group uses the existing LAN and local-test modes; it starts no STUN, no
  public discovery and no internet connection.
- Privacy: off by default, explicit opt-in, coarse area in any public listing, block and report.
  A public session never reveals a rider's home area more precisely than the session's area.
- The session panel shows the mode, the invite code or QR, the riders present and a leave
  action. Public listing is a separate switch from joining or hosting.

**Acceptance.**

- Solo riding works with no network at all.
- A private group rides together on a LAN with no internet, including when one rider needs the
  area bundle from the host.
- An online session shows riders in the same area on the same roads; public listing is opt-in.
- A dropped rider reconnects or disappears without ending the local ride.
- A rider with a different area, road graph or generator is refused with a clear message.
- No remote message can change local physics, trainer control or the saved activity.

## Stage 6 — Distributed scenery

**Purpose.** Share prepared areas without every device rebuilding everything, and without a
central content server.

**Scope.**

- Content addressing: an area manifest hashes its inputs, road graph version, generator
  version, licence, attribution and chunk list. The hash is the area's identity.
- Two bundle types:
  - **Inputs bundle** (small): terrain and map tiles plus the manifest. Anyone can rebuild the
    area locally and verify the result.
  - **Built bundle** (large): the generated chunks, for devices that cannot afford the build.
    Verified against the manifest hash and, where trust matters, a signature.
- A `ScenerySource` boundary: local cache first, then HTTP, then optional IPFS. The rest of the
  app does not know which one answered.
- IPFS is a transport, not a guarantee: content must be pinned by someone, gateways can be
  slow, and the app must fall back to direct downloads or local generation.
- Paid and licensed worlds stay out of public swarms; they keep the signed `.oqx` path of
  ADR 0043.
- Privacy: publishing an area reveals where it is. Default to not publishing; offer coarse
  tiles or explicit consent.
- The World settings show the cache size, what each area is, a delete action and whether it is
  published. The Sources settings show HTTP and IPFS as separate switches.

**Acceptance.**

- Two devices fetch the same area by hash and produce the same world.
- A tampered bundle is refused before any chunk is used.
- A cached area rides offline; an uncached area falls back to generation.
- Removing IPFS support leaves the feature working over HTTP.

## Stage 7 — Scheduled meetups (optional)

**Purpose.** Turn a world session into a planned event: a start time, a meeting road and shared
weather and time.

**Scope.**

- A host schedules a session for an area and a road; friends join with a code or a public
  listing, as in Stage 5.
- Shared conditions, rider state, voice (existing), no persistent world state.
- Same limits and moderation as group rides. No global MMO, no always-on world server.

This stage is deliberately last. It depends on Stages 1, 2 and 5 and should not delay them.

## Architecture

```mermaid
flowchart LR
  DEM[Terrain tiles] --> AREA[Area builder]
  OSM[OpenStreetMap tiles] --> AREA
  AREA --> ROAD[Road graph]
  AREA --> MANIFEST[Area manifest + hash]
  AREA --> STORE[Chunk store]
  ROAD --> STREAM[Ring streamer]
  STORE --> STREAM
  STREAM --> WORLD[Godot world]
  ROAD --> RIDE[Road-constrained free ride]
  MANIFEST --> CACHE[Local cache]
  HTTP[HTTP / mirrors] --> CACHE
  IPFS[IPFS, optional] --> CACHE
  CACHE --> AREA
  RIDER[Rider state] <--> NET[orqwa-net QUIC]
  NET <--> PEERS[Other riders]
```

**Core boundaries.**

- `orqwa-world`: `AreaKey`, area road graph, deterministic chunk build, road surface sampling.
- `orqwa-app`: area preparation, ring streaming, free-ride orchestration, session mode.
- `orqwa-session`: road-constrained free ride state, lane and junction choice, surface
  resistance.
- `orqwa-domain`: `RoadSurface` and the resistance table.
- `orqwa-net`: world sessions (`solo`, `private group`, `online`), LAN/direct or internet
  transport, presence and bounded state. An offline private group never starts discovery or
  internet access.
- `orqwa-gd` and Godot: presentation only, as today.

**What stays the same.**

- All logic in Rust; Godot renders.
- Existing route courses, video courses, workouts and authored worlds.
- Offline-first: a prepared area is a local cache; no server is required to ride.
- Small, reviewable PRs and an ADR for each significant decision.

**Security and privacy principles.**

- No networking starts because the app opens. Area sessions and sharing are explicit opt-ins.
- Area sessions reuse the authenticated, pinned, bounded transport of ADR 0035; remote state
  never changes local physics, trainer commands, heart rate or the saved activity.
- Content is verified by hash before it is used. Paid or licensed content is verified by the
  existing signatures before any parser sees it.
- Scenery data is data, never code. Parsers stay bounded and fuzzed.
- Exact location is private by default. Public listings, if any, use coarse areas and explicit
  consent; heart rate and home location never leave the rider's device.
- Paid worlds are never placed in public swarms.

## What this brings

Indoor cycling is still organised around routes: find a GPX, import it, prepare it, ride it.
That is a good workflow for training, but it puts a preparation step in front of every ride and
limits the content to what a rider thought to import. An open world removes that step and turns
the map itself into the content, while keeping the physics and training tools ORQWA already has.

**For riders.**

- No GPX required to start. Pick a road and ride.
- Every road, valley and town becomes reachable, not only prepared courses.
- A reason to open ORQWA on a day without a planned workout.
- Friends can meet on a road network instead of exchanging a course file first: in a private
  group on a local network with no internet, or in an online session with other people.

**For the project.**

- A clear difference from route-based indoor cycling apps: an open world with training physics,
  not a game with a trainer bolted on.
- Reuse of the existing terrain, map, world, streaming, weather, audio and networking work.
- A path for community content: shared areas, authored places, and the signed world shop.
- Content addressing lowers the cost of sharing prepared areas and makes caching verifiable.

**For the ecosystem.**

- Area bundles and authored worlds can coexist: generated areas for breadth, authored worlds
  for hero places.
- IPFS is optional. The feature does not depend on a token, a chain or a subscription.
- The same data model can serve future community events without a central server.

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
| Sensor permission or hardware missing | The phone mode fails silently | Ask once, explain, show the setting disabled with the reason, fall back to auto-follow |
| The map promises a road the graph lacks | A rider starts and cannot move | Draw the ridable graph, mark a result with no road nearby, and explain the rule in the guide |
| Auto-follow takes an unwanted turn | The rider feels out of control | Announce the next turn, let the rider decline it, and hand control back the moment the controls are touched |
| Phone sensor drifts or the phone is picked up | Steering pulls or jumps | Opt-in, calibrate before the ride, dead zone, recentre, and fall back to auto-follow |
| Phone docked on the bars | Distraction or damage | Only while the bike is on a trainer; the app warns, and every mode works without it |
| Generated scenery is weaker away from roads | Looks empty or wrong | Start with roads, land cover, water and vegetation; authored worlds for hero places; quality gates per stage |
| Memory and GPU cost on mobile | Crashes or low FPS | Ring streaming, existing residency store, Android memory/storage checks, Low preset budgets |
| Data licensing | Cannot ship derived data | Keep OSM attribution and ODbL terms in manifests; free data only; no proprietary imagery |
| IPFS latency and availability | Poor first ride | HTTP first; local cache; generation fallback; IPFS optional |
| Privacy | Exact location leaks | Off by default; coarse area in public listings; explicit consent; no heart rate or home location in state |
| Offline group lacks the area | Friends cannot join without internet | Host shares a bounded, verified area bundle over the local connection; otherwise each prepares it from their cache |
| Public session abuse | Bad experiences | Opt-in public listing, bounded sessions, block/report, no global chat; friends-only remains the default |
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
- A content delivery network. IPFS is one optional source among others.
- Sharing paid worlds. Their licence and signature rules stay as they are.

## Delivery and decision requested

**Proposed order.** Rework the current free-roam slice into a road-constrained ride, then start
Stage 1 as the next major world task. Stages 3 and 4 can follow in either order once an area can
be ridden. Stage 5 depends on Stages 1 and 2. Stage 6 depends on the area manifest and a stable
generator. Stage 7 is optional and last.

**Decisions requested from the maintainers.**

1. Approve the direction: the world becomes the primary object; routes remain a supported way
   to ride.
2. Approve an ADR for the open-world direction (proposed ADR 0047) and assign requirement IDs
   when the scope is agreed.
3. Choose the first step:
   - **A (recommended):** an area-builder spike behind `AreaKey`, with a small 2 × 2 km test
     area, a road graph and a test rider that cannot leave it. No UI changes.
   - **B:** rework the free ride into a road-constrained ride on the corridor's road first, then
     the spike.
   - **C:** defer the open world and keep the current route-based roadmap.
4. Confirm that Stage 1 adds **no new external dependency**. IPFS, live weather and any
   rendezvous service come later, each behind its own decision.
5. Confirm the priority against the current roadmap (authored worlds and the shop, group-ride
   polish, graphics work) so the work does not compete silently with committed items.

**What a first PR would contain.** An ADR draft, an `AreaKey` type, a road graph built from
synthetic roads, a single `Steer` intent driven by a stub auto-follow, a test that a free rider
follows an edge and cannot leave it, and a short design note on how the road graph replaces the
route road. No UI, no networking, no new dependency.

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
- Should a free ride count for route records and segments, or only as an activity?
- How are areas named and discovered without turning ORQWA into a social network?
- Should an online session be public by default, or invite-only with public listing as an
  explicit choice?
- Which phone mapping feels right: lean, bar rotation, or a blend — and how much dead zone?
- Are steering settings global, per rider profile or per bike?
- Where is the phone sensor configured: on the phone, on the desktop, or both?
- How much of the map is shown before an area is downloaded: a small radius, the whole graph,
  or a preview?
- Should the lane indicator be always visible, or only while steering manually?
- Should auto-follow be the default for every rider, or only for riders who have not connected
  a controller?
- When a private group is offline, should the host share the area bundle, or should each rider
  prepare it beforehand?
- Which free weather source is acceptable under R2 (zero budget, no account), and what is the
  offline story?
- Does an area bundle include the generator's output, the inputs, or both by default?
