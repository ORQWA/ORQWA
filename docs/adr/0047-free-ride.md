# ADR 0047 — A free ride on the current corridor's road

- Status: accepted (Stage 0 of the [open-world proposal](../open-world-proposal.md))
- Date: 2026-11-29
- Requirements: R308

## Context

Every ride in ORQWA follows a route: a GPX line, or the points of a course or an authored
world. The route supplies the position, the grade, the climbs, the finish and the records. A
rider who wants to pick a road and ride it without a route has nothing to open.

The open world ([ADR 0048](0048-open-world.md), proposed) changes how worlds are built: an
area instead of a corridor, and a road graph instead of one line. That is a large change to
the world pipeline. Before it starts, the ride loop should already be road-bounded, so the
graph only replaces where the road comes from, not what the rider does.

Options considered:

- **Free 2D movement.** The rider moves anywhere in the world, including fields and parks.
  Cheapest to write, but it breaks the premise the open world rests on: a bike rides roads, and
  the trainer's grade, the surface and the scenery all come from the road. It also makes the
  world's edges and the horizon meaningless.
- **A chosen road from a map.** The rider picks a road and the app builds a route along it.
  Closer to the destination, but it needs the area builder and the road graph first.
- **A free ride on the corridor's road.** The loaded course already has a drawn carriageway,
  a width, a surface and an elevation model. The rider can move along it, change lane, turn
  round at its ends and feel the ground, without a route, a finish or a new world.

## Decision

- **The road is the ride.** `Ride::free(route)` keeps a position on the loaded course's road:
  a distance along it and a lane offset within the drawn carriageway. There is no free 2D
  position and no way to leave the road.
- **The lane is relative to travel.** The rider's lateral offset is measured to the right of
  the carriageway's middle in the direction of travel, bounded by half the drawn width less a
  rider clearance. Turning round at either end mirrors the offset, so the rider keeps the same
  side of the road, and negates the grade, so the trainer feels the slope ahead.
- **The drawn road is the source of truth.** On every update the app reads the road under the
  wheels: half its drawn width and how far its middle lies off the route's line
  (`RoadWidths`), the ground height and cover (`RoadWidths::on_road`, then the chunk's streets,
  tracks and terrain), and the gradient from the route's elevation over a few metres either
  side. The session stores what it is told and uses it for the trainer and the rolling
  resistance.
- **Surface is felt, not guessed.** `orqwa-domain` has a `GroundSurface` value with a coarse
  rolling-resistance factor: asphalt 1.0, paved 1.3, gravel 2.5, grass 5.0. The session scales
  the setup's `crr` by it. Stage 4 takes the classification from map tags; Stage 0 only needs
  the value and the factor.
- **Auto-follow is the default.** The rider pedals; the ride holds the middle of the lane and
  turns round at the ends. A turn by hand takes the lane immediately and hands it back after
  four seconds without one. One steering value changes the lane, so auto-follow, the keyboard
  and a later phone sensor share the same code.
- **No route line.** A free ride has no finish, no route distance, no climb and no ghost on the
  HUD, and its ride state has no `position_m` or `remaining_m`. It saves as a FIT activity whose
  samples carry the rider's place on the road; it sets no route records.
- **Godot presents only.** A/D or the plain arrows steer, Shift + arrows still look round, and
  the ride screen names the mode and the surface. The minimap and profile show the rider's
  place; the profile hides the course line.
- **Not the open-world direction.** The area's road graph, junctions, side roads and the seeded
  wander are [ADR 0048](0048-open-world.md)'s Stage 1. This ADR is Stage 0: the same road,
  ridden free of the route's line.

## Consequences

- A rider can ride without a route on any course already prepared, with no new data and no
  network.
- The free ride is bounded by the course's corridor (`CORRIDOR = 1500 m`) and by the one road
  the course follows. Side roads and junctions wait for Stage 1b.
- The lane is a position offset, not a traffic model. One-way streets, traffic side and lane
  counts arrive with the road graph.
- The surface is the drawn road's asphalt or the ground under the wheels. OSM tag
  classification, cobbles, dirt and wetness come in Stage 4.
- The phone handlebar is optional and not implemented yet; `steer` is the seam it will use.
- `ride_state` differs between a course and a free ride. Consumers must branch on `free` and
  must not read a course-only key: a missing key in a Godot `Dictionary` is a script error.
- A saved free ride is a track, not a course effort. It has no route key, no route time and no
  climb times.
