shader_type spatial;
// The ground (R89, ADR 0020): smooth terrain textured by land cover. The vertex colour names the
// cover from OpenStreetMap (one palette colour per kind, alpha marking the bed under water);
// meadows, orchards and gardens are grass, fields grass gone golden, forests a floor of earth
// with some grass, industrial land gravel, rock rock. Covers blend over a grid cell; steep
// ground is bare rock, mapped from three sides so cliffs do not smear; high ground is snow.
// Textures are mapped in metres on the world's x and z, at two scales mixed by large patches,
// so the tile does not show.

#include "res://shaders/route_position.gdshaderinc"
#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/rock.gdshaderinc"
#include "res://shaders/winter.gdshaderinc"

uniform sampler2D winter_ground_mask : filter_linear, repeat_disable;
uniform vec2 winter_ground_origin = vec2(0.0);
uniform vec2 winter_ground_size = vec2(0.0);
#include "res://shaders/spring.gdshaderinc"
#include "res://shaders/autumn.gdshaderinc"

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paving_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paving_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D canopy_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D canopy_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// The vertex colours of the covers (palette `ground.*`, sRGB): they identify, not colour.
uniform vec3 cover_meadow = vec3(0.698, 0.757, 0.471);
uniform vec3 cover_farmland = vec3(0.749, 0.776, 0.498);
uniform vec3 cover_orchard = vec3(0.647, 0.71, 0.416);
uniform vec3 cover_forest = vec3(0.482, 0.498, 0.267);
uniform vec3 cover_town = vec3(0.761, 0.769, 0.604);
uniform vec3 cover_industrial = vec3(0.788, 0.765, 0.706);
uniform vec3 cover_rock = vec3(0.765, 0.733, 0.706);
uniform vec3 cover_urban = vec3(0.545, 0.553, 0.561);
uniform vec3 cover_commercial = vec3(0.412, 0.424, 0.451);

uniform vec3 snow_color : source_color = vec3(0.86, 0.88, 0.9);
uniform float snow_line = 2400.0;
// Ground steeper than this (its normal's vertical part below it, ~53°) is bare rock; somewhat
// less steep ground shows earth through the grass.
uniform float rock_slope = 0.6;
// Tile sizes in metres.
uniform float grass_tile = 3.0;
uniform float dirt_tile = 2.5;
uniform float gravel_tile = 1.5;
uniform float rock_tile = 7.0;
// Beyond dense_forest metres from the route the generator thins the woods out (R103), and the
// lighter presets draw fewer trees (R108), so the floor between them would show as a pale
// green (R146). There forest ground is the canopy seen from above: wherever the woods are
// thinned, whichever way the camera looks at them (a free camera may hover above them), and
// from canopy_from to canopy_full metres from the camera on, out to the horizon.
uniform float canopy_tile = 32.0;
uniform float canopy_from = 150.0;
uniform float canopy_full = 300.0;
uniform float dense_forest = 300.0;
// How far the land lies from the route, from route_origin (x and z) across route_size metres:
// the red channel holds steps of route_step metres, up to 255. No route, no size.
uniform sampler2D route_distance : filter_linear, repeat_disable;
uniform vec2 route_origin = vec2(0.0);
uniform vec2 route_size = vec2(0.0);
uniform float route_step = 2.0;
// Covers come one per vertex, 16 m apart, so the edge between two would run straight across
// each triangle and a wood's outline would show the grid in steps. Forest edges instead wander:
// up to forest_edge_near metres either way from forest_edge_from metres off, where drawn trees
// still stand on the map's forest, up to forest_edge_far from forest_edge_far_from on. Nearer,
// the trees carry the outline. Never half a cell or more: beyond that the colours no longer say
// where the edge is. 1 adds a finer scale (High, Ultra).
const float COVER_GRID = 16.0;
uniform float forest_edge_near = 4.0;
uniform float forest_edge_far = 7.5;
uniform float forest_edge_from = 120.0;
uniform float forest_edge_far_from = 500.0;
uniform float forest_edge_detail = 1.0;

varying vec3 world_position;
varying vec3 world_normal;
varying vec4 cover;

void vertex() {
	world_position = route_position((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	cover = COLOR;
	if (winter_strength > 0.0) {
		float clearance = 1.0;
		if (winter_ground_size.x > 0.0) {
			vec2 cell = (world_position.xz - winter_ground_origin) / winter_ground_size;
			if (all(greaterThanEqual(cell, vec2(0.0))) && all(lessThanEqual(cell, vec2(1.0)))) {
				clearance = textureLod(winter_ground_mask, cell, 0.0).r;
			}
		}
		float depth = winter_depth(world_position) * winter_ground_cover(world_position, world_normal)
			* clearance * (1.0 - smoothstep(0.3, 0.7, cover.a));
		depth *= 0.85 + 0.15 * ground_noise(world_position.xz / 11.0);
		VERTEX.y += depth;
		world_position.y += depth;
	}
}

float distance2(vec3 colour, vec3 kind) {
	vec3 d = colour - kind;
	return dot(d, d);
}

// How much the interpolated cover colour is `kind`'s, against the closest cover's distance
// `nearest`: 1 for the closest, fading towards the neighbouring cover across the cell. Relative
// to the closest, so a colour halfway between two far-apart covers still belongs to both.
// A share under a thousandth, a quarter of an 8-bit colour step, is dropped, so a cover is only
// textured where it can show: tablets cannot afford every layer on every pixel. Where a layer
// switches off it adds nothing visible, so a 2x2 quad sampled across that edge cannot show.
float weight(vec3 colour, vec3 kind, float nearest) {
	float w = exp(-(distance2(colour, kind) - nearest) * 400.0);
	return w < 0.001 ? 0.0 : w;
}

// Forest edges stay on the 16 m grid on the Mobile renderer, Android's (R339): with this pass the
// Adreno 830's driver draws the whole ground in flickering screen-sized blocks, near the camera
// too, where the pass does nothing.
#if CURRENT_RENDERER != RENDERER_MOBILE
// Keeps the line from forest to `kind` if `colour` lies nearer it than to the lines kept so far:
// `residual` its squared distance off the line, `t` the share of the way to forest along it,
// `far` the cover at its other end.
void forest_line(vec3 colour, vec3 kind, inout float residual, inout float t, inout vec3 far) {
	vec3 run = kind - cover_forest;
	float along = clamp(dot(colour - cover_forest, run) / dot(run, run), 0.0, 1.0);
	vec3 off = colour - cover_forest - run * along;
	float r = dot(off, off);
	if (r < residual) {
		residual = r;
		t = 1.0 - along;
		far = kind;
	}
}

// How far, as a share (-1 to 1) of the largest shift, the forest edge at `place` moves: noise
// of two scales, each faded out before it shrinks below a pixel across the screen (`footprint`,
// metres per pixel along the screen's finer axis), so edges never crawl as the camera moves.
float forest_edge_offset(vec2 place, float footprint) {
	float offset = (ground_noise(place / 40.0) - 0.5) * 2.2
		* (1.0 - smoothstep(10.0, 20.0, footprint));
	if (forest_edge_detail > 0.0) {
		offset += (ground_noise(place / 13.0) - 0.5) * 0.8
			* (1.0 - smoothstep(3.0, 6.0, footprint));
	}
	return clamp(offset, -1.0, 1.0);
}

#endif

// A texture laid on the ground from above, `patches` mixing its two scales: albedo out, the
// bent normal returned.
vec3 from_above(sampler2D albedo, sampler2D normal_map, float tile, float strength, float patches,
		out vec3 colour) {
	vec2 uv = ground_tiles(world_position.xz, tile);
	vec3 near = texture(albedo, uv).rgb;
	// Wrapped on its own, unturned: a turned copy would break at the wrap.
	vec3 far = texture(albedo, ground_tiles(world_position.xz, tile * 2.7) + 0.31).rgb;
	colour = mix(near, far, 0.25 + 0.35 * patches);
	vec3 detail = ground_unpack(texture(normal_map, uv));
	return ground_bend(world_normal, detail, vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), strength);
}

// Rock from three sides, weighted by which way the ground faces. A side with less than a
// hundredth of the blend is left out: flat rock then reads one side, a cliff two.
vec3 rock_sides(out vec3 colour) {
	vec3 blend = pow(abs(world_normal), vec3(4.0));
	blend /= blend.x + blend.y + blend.z;
	blend *= step(vec3(0.01), blend);
	blend /= blend.x + blend.y + blend.z;
	vec3 p = ground_tiles3(world_position, rock_tile);
	vec3 n = world_normal;
	colour = vec3(0.0);
	vec3 normal = vec3(0.0);
	if (blend.x > 0.0) {
		colour += texture(rock_albedo, p.zy).rgb * blend.x;
		normal += ground_bend(n, ground_unpack(texture(rock_normal, p.zy)), vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0, 0.0), 1.0) * blend.x;
	}
	if (blend.y > 0.0) {
		colour += texture(rock_albedo, p.xz).rgb * blend.y;
		normal += ground_bend(n, ground_unpack(texture(rock_normal, p.xz)), vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), 1.0) * blend.y;
	}
	if (blend.z > 0.0) {
		colour += texture(rock_albedo, p.xy).rgb * blend.z;
		normal += ground_bend(n, ground_unpack(texture(rock_normal, p.xy)), vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), 1.0) * blend.z;
	}
	normal = normalize(normal);
	rock_weathering(world_position, world_normal, 8.0, colour, normal);
	return normal;
}

void fragment() {
	vec3 colour = cover.rgb;
	float d_forest = distance2(colour, cover_forest);
	float nearest_rest = min(min(min(distance2(colour, cover_meadow), distance2(colour, cover_orchard)),
		min(distance2(colour, cover_town), distance2(colour, cover_farmland))),
		min(min(distance2(colour, cover_industrial), distance2(colour, cover_rock)),
		min(distance2(colour, cover_urban), distance2(colour, cover_commercial))));
	float nearest = min(d_forest, nearest_rest);
	float w_meadow = weight(colour, cover_meadow, nearest) + weight(colour, cover_orchard, nearest)
		+ weight(colour, cover_town, nearest);
	float w_farmland = weight(colour, cover_farmland, nearest);
	float w_forest = weight(colour, cover_forest, nearest);
	float w_industrial = weight(colour, cover_industrial, nearest);
	float w_rock = weight(colour, cover_rock, nearest);
	float w_urban = weight(colour, cover_urban, nearest);
	float w_commercial = weight(colour, cover_commercial, nearest);
	float total = w_meadow + w_farmland + w_forest + w_industrial + w_rock + w_urban + w_commercial;
#if CURRENT_RENDERER != RENDERER_MOBILE
	// Forest edges. Between a forest vertex and another cover's the colour runs along the straight
	// line between their colours: the line it lies on names the other cover, and how far along
	// gives t, the share of the way to forest, exactly. t runs from 0 to 1 over one grid cell, so
	// it moves 1 / COVER_GRID per metre (a little more across the diagonal): the edge, at t = ½,
	// moves by noise in metres without screen derivatives. Under half a cell, the edge stays
	// within the cells where the colours mix and meets the cells of one cover without a step.
	// Vertex colours are 8-bit, and so are the palette colours the covers' uniforms come from, so
	// on its line a colour lies off it by float rounding only. Off every line (a triangle with
	// forest and two other covers, or none) the edges stay as they were: a mix of two other covers
	// passes 0.0008 from a forest line at the nearest (town and commercial, by forest-urban, at
	// t 0.19), three covers cross one only at specks under a centimetre across.
	// Only where the colours mix, beyond where the shift starts: inside a cell of one cover the
	// colour is that cover's own. t's softness comes from the ground under a pixel, as t moves
	// 1 / COVER_GRID per metre, so it needs no screen derivatives inside the branch.
	float footprint = min(length(dFdx(world_position.xz)), length(dFdy(world_position.xz)));
	float t_soft = clamp(length(fwidth(world_position.xz)) / COVER_GRID, 0.002, 0.02);
	float distance_m = length(VERTEX);
	float edge_fade = smoothstep(forest_edge_from, forest_edge_from * 2.0, distance_m);
	float residual = 1.0;
	float t = 0.0;
	vec3 other = cover_meadow;
	if (edge_fade > 0.0 && nearest > 1e-8) {
		forest_line(colour, cover_meadow, residual, t, other);
		forest_line(colour, cover_farmland, residual, t, other);
		forest_line(colour, cover_orchard, residual, t, other);
		forest_line(colour, cover_town, residual, t, other);
		forest_line(colour, cover_industrial, residual, t, other);
		forest_line(colour, cover_rock, residual, t, other);
		forest_line(colour, cover_urban, residual, t, other);
		forest_line(colour, cover_commercial, residual, t, other);
	}
	float on_line = 1.0 - smoothstep(0.00005, 0.0002, sqrt(residual));
	if (edge_fade * on_line > 0.0 && t > 1e-4 && t < 1.0 - 1e-4) {
		float reach = mix(forest_edge_near, forest_edge_far,
			smoothstep(forest_edge_far_from * 0.6, forest_edge_far_from, distance_m));
		float metres = forest_edge_offset(world_position.xz, footprint) * reach * edge_fade;
		float shifted = t + metres / COVER_GRID;
		float wooded = smoothstep(0.5 - t_soft, 0.5 + t_soft, shifted);
		// What is not forest takes the shares the other cover's own cells have, so the edge cell
		// meets them without a seam.
		float nearest_other = min(min(min(distance2(other, cover_meadow), distance2(other, cover_orchard)),
			min(distance2(other, cover_town), distance2(other, cover_farmland))),
			min(min(distance2(other, cover_industrial), distance2(other, cover_rock)),
			min(distance2(other, cover_urban), distance2(other, cover_commercial))));
		float r_meadow = weight(other, cover_meadow, nearest_other)
			+ weight(other, cover_orchard, nearest_other) + weight(other, cover_town, nearest_other);
		float r_farmland = weight(other, cover_farmland, nearest_other);
		float r_industrial = weight(other, cover_industrial, nearest_other);
		float r_rock = weight(other, cover_rock, nearest_other);
		float r_urban = weight(other, cover_urban, nearest_other);
		float r_commercial = weight(other, cover_commercial, nearest_other);
		float rest = (1.0 - wooded)
			/ (r_meadow + r_farmland + r_industrial + r_rock + r_urban + r_commercial);
		// Faded in from the edges as they were, both with distance and off the line, so no
		// ring shows where the shift starts and no seam where a colour leaves its line.
		float shown = edge_fade * on_line;
		float keep = (1.0 - shown) / total;
		w_forest = w_forest * keep + wooded * shown;
		w_forest = w_forest < 0.001 ? 0.0 : w_forest;
		w_meadow = w_meadow * keep + r_meadow * rest * shown;
		w_farmland = w_farmland * keep + r_farmland * rest * shown;
		w_industrial = w_industrial * keep + r_industrial * rest * shown;
		w_rock = w_rock * keep + r_rock * rest * shown;
		w_urban = w_urban * keep + r_urban * rest * shown;
		w_commercial = w_commercial * keep + r_commercial * rest * shown;
		total = w_meadow + w_farmland + w_forest + w_industrial + w_rock + w_urban + w_commercial;
	}
#endif

	float patches = ground_noise(world_position.xz / 23.0);
	float bed = smoothstep(0.3, 0.7, cover.a);
	// Each layer only where it can show. Earth breaks through on banks no flatter than this,
	// whatever the texture's red (see `bank` below), rock on slopes no flatter than that
	// (see `steep`); unsampled, their black never reaches either threshold.
	bool banks = world_normal.y < rock_slope + 0.18;
	bool cliffs = world_normal.y < rock_slope + 0.15;
	vec3 grass = vec3(0.0);
	vec3 grass_n = world_normal;
	if (w_meadow + w_farmland + w_forest > 0.0) {
		grass_n = from_above(grass_albedo, grass_normal, grass_tile, 0.8, patches, grass);
	}
	vec3 dirt = vec3(0.0);
	vec3 dirt_n = world_normal;
	if (w_forest > 0.0 || bed > 0.0 || banks) {
		dirt_n = from_above(dirt_albedo, dirt_normal, dirt_tile, 1.0, patches, dirt);
	}
	vec3 gravel = vec3(0.0);
	vec3 gravel_n = world_normal;
	if (w_industrial > 0.0) {
		gravel_n = from_above(gravel_albedo, gravel_normal, gravel_tile, 1.0, patches, gravel);
	}
	vec3 rock = vec3(0.0);
	vec3 rock_n = world_normal;
	if (w_rock > 0.0 || cliffs) {
		rock_n = rock_sides(rock);
	}
	vec3 paving = vec3(0.0);
	vec3 asphalt = vec3(0.0);
	vec3 paving_n = world_normal;
	vec3 asphalt_n = world_normal;
	if (w_urban + w_commercial + w_industrial > 0.0) {
		paving_n = from_above(paving_albedo, paving_normal, 2.0, 1.0, patches, paving);
		asphalt_n = from_above(asphalt_albedo, asphalt_normal, 2.5, 1.0, patches, asphalt);
	}

	// Grass as it grows here: a deep green. The texture is baked about three times too bright for
	// grass in sunlight, a pale lime from afar.
	vec3 green = grass * vec3(0.34, 0.44, 0.27);
	// Fields: green grass, ripening towards straw in patches.
	vec3 field = vec3(0.0);
	if (w_farmland > 0.0) {
		float ripe = ground_noise(world_position.xz / 60.0);
		field = mix(green, grass * vec3(0.9, 0.72, 0.4), 0.1 + 0.3 * ripe);
	}
	// Forest floor: dark moss and grass, earth and needles showing through in patches.
	vec3 floor_colour = vec3(0.0);
	vec3 floor_normal = world_normal;
	if (w_forest > 0.0) {
		float bare = smoothstep(0.5, 0.8, ground_noise(world_position.xz / 7.0));
		vec3 moss = grass * vec3(0.6, 0.68, 0.5);
		floor_colour = mix(moss, dirt * 0.7, bare * 0.7);
		floor_normal = normalize(mix(grass_n, dirt_n, bare * 0.7));
	}
	// Far off and where the woods are thinned, the crowns cover the floor; `canopy` is how much
	// of the ground here they cover.
	float far = 0.0;
	if (w_forest > 0.0) {
		far = smoothstep(canopy_from, canopy_full, length(VERTEX));
		if (route_size.x > 0.0) {
			vec2 cell = (world_position.xz - route_origin) / route_size;
			float metres = texture(route_distance, cell).r * 255.0 * route_step;
			// Outside the grid lies the land beyond the corridor.
			if (any(lessThan(cell, vec2(0.0))) || any(greaterThan(cell, vec2(1.0)))) {
				metres = dense_forest * 2.0;
			}
			far = max(far, smoothstep(dense_forest - 60.0, dense_forest, metres));
		}
	}
	float canopy = far * w_forest / total;
	if (canopy > 0.001) {
		vec3 crowns;
		vec3 crowns_n = from_above(canopy_albedo, canopy_normal, canopy_tile, 1.0, patches, crowns);
		vec2 patch = floor(world_position.xz / 24.0);
		vec3 blossom = spring_colour(patch);
		float brightness = dot(crowns, vec3(0.2126, 0.7152, 0.0722));
		crowns = mix(crowns, blossom * brightness * 2.0, spring_amount(patch, world_position.y) * 0.35);
		// Broadleaf-dominant groves turn orange/russet; other collections retain evergreen green.
		float grove = autumn_collection(world_position.xz);
		vec3 autumn_crown = mix(autumn_colors[1].rgb, autumn_colors[3].rgb, autumn_noise(world_position.xz / 75.0));
		float autumn_light = max(dot(autumn_crown, vec3(0.2126, 0.7152, 0.0722)), 0.03);
		crowns = mix(crowns, autumn_crown * brightness / autumn_light * 1.18,
			autumn_amount(world_position.y) * mix(0.18, 1.0, grove));
		floor_colour = mix(floor_colour, crowns, far);
		floor_normal = normalize(mix(floor_normal, crowns_n, far));
	}

	// Meadows vary as growth does: lusher and drier patches over a hundred metres and more,
	// drier on steep ground, yellower above the tree line.
	vec3 meadow = vec3(0.0);
	if (w_meadow > 0.0) {
		float lush = ground_noise(world_position.xz / 90.0) * 0.6
			+ ground_noise(world_position.xz / 310.0) * 0.4;
		meadow = green * mix(vec3(1.08, 1.04, 1.04), vec3(0.82, 0.9, 0.96), lush);
		float dry = smoothstep(0.97, 0.8, world_normal.y) * 0.25
			+ smoothstep(1700.0, 2300.0, world_position.y) * 0.6;
		meadow = mix(meadow, meadow * vec3(1.25, 1.08, 0.62), clamp(dry, 0.0, 1.0));
	}
	vec3 albedo = (meadow * w_meadow + field * w_farmland + floor_colour * w_forest
		+ mix(gravel, asphalt, 0.7) * w_industrial + rock * w_rock
		+ paving * w_urban + mix(asphalt, paving, 0.2) * w_commercial) / total;
	vec3 normal = normalize(grass_n * (w_meadow + w_farmland) + floor_normal * w_forest
		+ mix(gravel_n, asphalt_n, 0.7) * w_industrial + rock_n * w_rock
		+ paving_n * w_urban + mix(asphalt_n, paving_n, 0.2) * w_commercial);
	float roughness = 0.92;

	// The bed under water: dark wet earth.
	albedo = mix(albedo, dirt * 0.45, bed);
	normal = normalize(mix(normal, dirt_n, bed));

	// Steep banks show earth through the grass, steeper ground is bare rock; the edges broken up
	// by the textures themselves.
	if (banks) {
		float bank = 1.0 - smoothstep(rock_slope + 0.02, rock_slope + 0.12, world_normal.y + (dirt.r - 0.3) * 0.2);
		// Crowns hide the earth of steep wooded slopes, and their rock up to cliffs.
		bank *= 1.0 - canopy;
		albedo = mix(albedo, dirt * 0.8, bank * 0.6 * (1.0 - bed));
		normal = normalize(mix(normal, dirt_n, bank * 0.6 * (1.0 - bed)));
	}
	if (cliffs) {
		// Exposure breaks through in patches rather than tracing straight terrain cells.
		vec2 face = vec2(world_position.x + world_position.z * 0.73, world_position.y);
		float exposure = (ground_noise(face / 5.0) - 0.5) * 0.16;
		float steep = 1.0 - smoothstep(rock_slope - 0.03, rock_slope + 0.03, world_normal.y + exposure + (rock.r - 0.4) * 0.1);
		steep *= 1.0 - canopy * smoothstep(0.3, 0.45, world_normal.y);
		// Exposed channel sides are rock too; triplanar mapping avoids stretched vertical mud.
		albedo = mix(albedo, rock * mix(1.0, 0.55, bed), steep);
		normal = normalize(mix(normal, rock_n, steep));
	}

	// Snow above the snow line, thinning out over a hundred metres, gone from steep faces.
	float snow = 0.0;
	if (world_position.y > snow_line - 120.0) {
		snow = smoothstep(snow_line - 60.0, snow_line + 60.0, world_position.y + (ground_noise(world_position.xz / 30.0) - 0.5) * 120.0);
		snow *= smoothstep(0.6, 0.8, world_normal.y) * (1.0 - bed);
	}
	snow = mix(snow, winter_ground_cover(world_position, world_normal) * (1.0 - bed), winter_strength);
	albedo = mix(albedo, snow_color, snow);
	normal = normalize(mix(normal, world_normal, snow * 0.7));
	roughness = mix(roughness, 0.7, snow);

	// Large, soft variations in brightness and hue, as soil and growth vary.
	float tone = ground_noise(world_position.xz / 140.0) * 0.6 + ground_noise(world_position.xz / 35.0) * 0.4;
	albedo *= mix(vec3(0.88, 0.9, 0.86), vec3(1.08, 1.06, 1.0), tone);

	ALBEDO = albedo;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
}
