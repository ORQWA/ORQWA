shader_type spatial;
render_mode specular_disabled;

uniform sampler2D base_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base_colour : source_color = vec4(1.0);
uniform bool tint_is_srgb = false;
uniform float cutoff = 0.5;
uniform float roughness = 1.0;

instance uniform vec2 fade_range = vec2(0.0, 1.0);
instance uniform float fade_in = 1.0;
varying flat float coverage;

void vertex() {
	float distance_m = distance(MODEL_MATRIX[3].xz, MAIN_CAM_INV_VIEW_MATRIX[3].xz);
	coverage = (1.0 - smoothstep(fade_range.x, fade_range.y, distance_m)) * fade_in;
	if (coverage <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	// Screen-space dithering keeps the cards in the cutout path with depth and shadows.
	if (coverage < 1.0) {
		float dither = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (coverage <= dither) {
			discard;
		}
	}
	vec4 texel = texture(base_texture, UV) * base_colour;
	vec3 tint = COLOR.rgb;
	if (tint_is_srgb) {
		tint = mix(tint / 12.92, pow((tint + 0.055) / 1.055, vec3(2.4)), step(0.04045, tint));
	}
	ALBEDO = texel.rgb * tint;
	ALPHA = texel.a * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	ROUGHNESS = roughness;
}
