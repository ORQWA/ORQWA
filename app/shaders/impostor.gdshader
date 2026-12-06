shader_type spatial;
render_mode cull_disabled;
// A tree's fourth form (R331, ADR 0047): three cards carrying the full model as it renders from
// the side and from above (art/vegetation/impostors.py), cut out by their alpha, the leaves
// tinted per tree as the full model's are (COLOR, sRGB, from the palette) where the mask is
// white, the bark its own colour where it is black. Lit as one soft volume: the normal leans
// up and towards the camera, so neither side of a card is dark. Fades with its level
// (tree_fade.gdshaderinc). No wind: at its distance none would show.
#include "res://shaders/winter.gdshaderinc"
uniform bool winter_broadleaf = false;
#include "res://shaders/spring.gdshaderinc"
#include "res://shaders/autumn.gdshaderinc"
#include "res://shaders/tree_fade.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mask_texture : filter_linear_mipmap, repeat_disable;

varying vec3 tint;
varying vec3 winter_position;
varying float winter_dormancy;
varying float flowering;
varying flat float coverage;
varying flat float parity;

vec3 to_linear(vec3 srgb) {
	return mix(srgb / 12.92, pow((srgb + 0.055) / 1.055, vec3(2.4)), step(0.04045, srgb));
}

void vertex() {
	vec2 place = MODEL_MATRIX[3].xz;
	coverage = tree_fade_coverage(INSTANCE_CUSTOM, distance(place, MAIN_CAM_INV_VIEW_MATRIX[3].xz));
	parity = mod(INSTANCE_CUSTOM.z, 2.0);
	// The tint as foliage.gdshader makes it, by season.
	tint = to_linear(COLOR.rgb);
	float height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	tint = mix(tint, autumn_colour(place), autumn_amount(height));
	flowering = spring_amount(place, height);
	tint = mix(tint, spring_colour(place), flowering);
	winter_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	winter_dormancy = winter_broadleaf ? winter_strength
		* smoothstep(winter_deciduous_from, winter_deciduous_from + 80.0, winter_position.y) : 0.0;
	tint = mix(tint, winter_leaf_color.rgb, winter_dormancy);
}

void fragment() {
	if (tree_fade_hides(coverage, parity, FRAGCOORD.xy)) {
		discard;
	}
	vec4 texel = texture(albedo_texture, UV);
	float leaf = texture(mask_texture, UV).r;
	vec3 albedo = texel.rgb * mix(vec3(1.0), tint, leaf);
	// Dormant broadleaves show their bare branches: the leaves thin out of the cards.
	float snow = winter_cover(winter_position, vec3(0.0, 1.0, 0.0));
	albedo = mix(albedo, winter_snow_color.rgb, snow * 0.9 * leaf);
	ALBEDO = albedo;
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = mix(0.5, 0.93, winter_dormancy * leaf);
	// A crown's own shading is baked in; the card is lit as a rounded volume facing the eye.
	vec3 facing = normalize(-VERTEX);
	NORMAL = normalize(mix(facing, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.5));
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
