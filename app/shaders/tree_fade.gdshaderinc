// A tree's level of detail fading in and out (TreeLevels, ADR 0047): the core gives each copy,
// in its instance's custom data, where its level fades in (x, 0 for the nearest level), where it
// fades out (y, infinite for the farthest) and the level's number (z). Two levels share the band
// around a switch; one is dithered away as the other is dithered in, with the pattern turned
// over between neighbouring levels, so every pixel is drawn by exactly one of them and no tree
// pops. Copies with no such data (bushes, rocks, the benchmark's) are drawn whole.

// Half the band, as a share of the switch distance between fade_min and fade_max metres: as
// TreeLevels.BAND_SHARE, BAND_MIN_M and BAND_MAX_M sort the copies.
uniform float fade_share = 0.05;
uniform float fade_min = 4.0;
uniform float fade_max = 60.0;

// How much of the copy shows, 0 to 1, for a camera `distance_m` away (horizontally).
float tree_fade_coverage(vec4 custom, float distance_m) {
	float coverage = 1.0;
	float fade_in = custom.x;
	if (fade_in > 0.0) {
		float half_band = clamp(fade_share * fade_in, fade_min, fade_max);
		coverage = min(coverage, smoothstep(fade_in - half_band, fade_in + half_band, distance_m));
	}
	float fade_out = custom.y;
	if (fade_out > 0.0 && fade_out < 1.0e8) {
		float half_band = clamp(fade_share * fade_out, fade_min, fade_max);
		coverage = min(coverage, 1.0 - smoothstep(fade_out - half_band, fade_out + half_band, distance_m));
	}
	return coverage;
}

// Whether the fragment at `fragcoord` is left to the neighbouring level: screen-space dithering
// keeps the copy in the opaque or cut-out path, with depth and shadows.
bool tree_fade_hides(float coverage, float parity, vec2 fragcoord) {
	if (coverage >= 1.0) {
		return false;
	}
	float dither = fract(52.9829189 * fract(dot(floor(fragcoord), vec2(0.06711056, 0.00583715))));
	if (parity > 0.5) {
		dither = 1.0 - dither;
	}
	return coverage <= dither;
}
