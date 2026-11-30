# ADR 0048 — The open world: areas, a road graph and ring streaming

- Status: proposed (awaiting maintainer approval; the staged plan is
  [open-world-proposal.md](../open-world-proposal.md))
- Date: 2026-11-29
- Requirements: none yet (the proposal asks for IDs when the scope is agreed)

## Context

ORQWA's world is route-centric. `orqwa_world::generate` builds the corridor around a `Route`,
walks `cells_near_route`, and stops at `CORRIDOR = 1500 m` either side. The road the rider
follows is the route's own road. There is no road graph for an area, no way to choose a road
without a GPX file, and no notion of who else is riding nearby.

The free ride ([ADR 0047](0047-free-ride.md)) proves the ride loop is road-bounded: a position
along the road, a lane offset, a surface, a grade, auto-follow and a turn-round. What it does
not have is a road network to move through once the course's road ends or branches.

The destination is the cycling version of “ride anywhere”: open ORQWA, choose a place, and
ride the roads there without preparing a route first. The world should be as believable as the
existing generated one, the trainer should feel the road, and a rider should be able to ride
alone or with friends.

## Decision

- **The world becomes the primary object.** A route remains a supported way to ride, and
  authored worlds, video courses, workouts and group rides stay as they are. The open world is
  additive: it does not replace the route-based product.
- **The unit is an area, not a corridor.** An `AreaKey` (bounds, source snapshot, zoom,
  generator and graph versions, format version) names a world built around a point; a separate
  `BuildId` hashes the result. `orqwa_world` gains an area builder beside `generate`, sharing
  the existing chunk pipeline.
- **The rider follows a road graph.** Every ridable road in the area becomes an edge with
  junctions, bridges, tunnels, surfaces, widths, one-way and traffic side, layers and
  connectivity. A free position is `(edge, distance, lane, direction)`. The route's road is one
  path through the graph. Leaving the graph is not possible: there is no off-road movement.
- **One fitted line, two products.** The graph and the drawn carriageway come from the same
  fitted centreline. The graph adds topology and stable edge IDs; the mesh adds surface, width
  and height. A test requires every graph sample to lie on the drawn road.
- **Ring streaming.** Areas are streamed around the rider with bounded memory, using the
  existing residency store. One projection origin per session, so crossing an area boundary
  changes chunks, not coordinates.
- **One build, deterministic.** A chunk is a pure function of the area key, map tiles,
  elevation samples and generator version. The same inputs produce the same bytes, which is
  what makes caching, verification and sharing possible.
- **Sessions are solo, a private group, or online.** A private group can run offline on a local
  network or over the internet with invite codes. Online means invite-only over the internet
  in the first version. Public discovery is a separate, later decision; no directory, relay or
  CDN is required.
- **Identity is a local key, not an account.** A profile gets an Ed25519 key; a signed card
  carries its `RiderId`, name, avatar and optional mass. A profile moves as an encrypted file;
  a card introduces it. The card never admits a connection; the per-ride certificate does
  ([ADR 0049](0049-rider-identity-and-discovery.md)).
- **Scenery can be shared by content address.** `AreaKey` names the request and `BuildId` names
  the result. Chunks are content-addressed, so neighbouring areas share them; sources are the
  local cache, admitted peers, HTTP mirrors and optional IPFS, with local generation as the
  fallback. A hash proves integrity, not authorship.
- **No new external dependency for Stage 1.** IPFS, live weather, a LAN beacon and any
  rendezvous service each need their own decision.
- **Staged, and stoppable.** Stage 0 (the free ride) is done. Stage 1 is split into an area
  world, a road graph and the rider on the graph; Stage 2 is ring streaming. Each stage is
  useful on its own, and the product is not broken if the work stops after any of them.

The proposal's [implementation invariants](../open-world-proposal.md#implementation-invariants)
are part of this decision: one fitted line, stable edge identity, direction and lane in the
position, one frame per session, height from the drawn road, a deterministic build, and a
migration for the live ride state. They are tests, not conventions.

## Consequences

- `orqwa-world`, `orqwa-app`, the Godot scenes and the world store gain an area path beside the
  route path. Existing route worlds must build and ride unchanged.
- The live ride state changes from route distance to `(edge, distance, lane, direction)`. The
  HUD, minimap, saved tracks, ghosts and group state need a migration, not a silent change.
- Memory and storage follow the rider's surroundings and the graphics preset, as they do for a
  long route today. Android's memory and storage guards still apply.
- The area builder is the largest piece of work in the project so far. The split into 1a, 1b
  and 1c is there to keep each review small and to allow stopping.
- Rider identity, profile transfer and serverless discovery are settled separately in
  [ADR 0049](0049-rider-identity-and-discovery.md). Public sessions, public area publishing and
  paid content still need their own privacy, moderation and licensing decisions; this ADR does
  not settle them.
- Generated scenery remains weaker away from roads. Authored worlds stay the path for hero
  places.

## Alternatives considered

- **Extend the corridor around the route.** Cheaper, but still route-bound; it does not deliver
  “ride anywhere”.
- **A global persistent world.** A server, an always-on world state and an MMO's moderation
  burden. Explicitly out of scope.
- **Off-road movement across terrain.** A game, not a cycling trainer; it breaks the grade,
  surface and scenery contract.
- **Build areas on the fly with no graph.** The rider would have no bounded place to be, and
  every consumer (HUD, peers, saved rides) would need a second position model.
- **Ship the area builder before the free ride.** The free ride is the cheap proof that the
  ride loop is road-bounded; doing it first keeps the area builder from carrying ride design
  as well as world generation.
