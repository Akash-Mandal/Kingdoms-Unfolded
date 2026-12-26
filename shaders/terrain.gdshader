shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

// Ground splatting without a control map: the biome follows from height, slope
// and moisture (vertex alpha), the same rules as HeightField.surface().
// Only the two strongest layers are sampled per pixel.

// Layer order matches assets/textures/terrain/*.jpg.
const int GRASS = 0;
const int FOREST = 1;
const int LOAM = 2;
const int STEPPE = 3;
const int SAND = 4;
const int ROCK = 5;
const int SNOW = 6;
const int DIRT = 7;
const int COBBLE = 8;
const float SEA_Y = 0.75;

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap, repeat_enable;
// Normal x, normal y, roughness.
uniform sampler2DArray normal_layers : filter_linear_mipmap, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// Roads: red is worn dirt, green is cobble. Covers the whole island.
uniform sampler2D wear_map : filter_linear, repeat_disable, hint_default_black;
uniform float world_half = 512.0;
uniform int quality = 2;
uniform float snow_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 season_tint : source_color = vec3(1.0);
uniform float snow_line = 30.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = NORMAL;
}

vec3 layer_tint(int layer) {
	if (layer == GRASS) return vec3(0.82, 0.92, 0.80);
	if (layer == FOREST) return vec3(0.34, 0.50, 0.30);
	if (layer == LOAM) return vec3(1.15, 1.25, 0.95);
	if (layer == STEPPE) return vec3(0.82, 0.68, 0.58);
	if (layer == SAND) return vec3(0.80, 0.76, 0.68);
	if (layer == ROCK) return vec3(1.25, 1.20, 1.18);
	if (layer == SNOW) return vec3(1.05, 1.08, 1.14);
	if (layer == DIRT) return vec3(0.68, 0.60, 0.50);
	return vec3(0.85);
}

vec4 flat_sample(sampler2DArray tex, vec2 uv, vec2 dx, vec2 dy, float layer) {
	return textureGrad(tex, vec3(uv, layer), dx, dy);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec2 p = world_pos.xz;
	float moist = COLOR.a * 2.0 - 1.0;
	float broad = texture(macro_noise, p / 310.0).r - 0.5;
	float fine_noise = texture(macro_noise, p / 47.0).r - 0.5;
	float ragged = broad * 0.6 + fine_noise;
	float y = world_pos.y;
	float steep = length(n.xz) / max(n.y, 0.05);

	float rock = max(smoothstep(0.55, 0.80, steep + ragged * 0.3),
			smoothstep(0.60, 0.74, y / snow_line + ragged * 0.2));
	// Snow lies on the summits all year and creeps down in winter, first on
	// the shaded north faces. It slides off cliffs.
	float line = snow_line * (1.0 - snow_amount * 1.05) + n.z * snow_line * 0.22 * (1.0 - snow_amount * 0.5);
	float snow = smoothstep(-1.5, 1.5, y - line + ragged * 7.0) * (1.0 - smoothstep(0.75, 1.25, steep));
	snow *= smoothstep(SEA_Y + 0.2, SEA_Y + 0.9, y);
	float shore = 1.0 - smoothstep(SEA_Y + 0.1, SEA_Y + 0.6, y);

	vec3 colour;
	vec3 bump = vec3(0.0);
	float rough = 0.92;

	if (quality == 0) {
		colour = COLOR.rgb * season_tint;
		colour = mix(colour, vec3(0.88, 0.91, 0.96), snow);
	} else {
		float w[9];
		float m = moist + ragged * 0.16;
		float dry = 1.0 - smoothstep(-0.30, -0.14, m);
		float woods = smoothstep(0.0, 0.12, m);
		float fertile = smoothstep(0.24, 0.36, m) * (1.0 - smoothstep(4.0, 6.0, y)) * 0.8;
		float sand = 1.0 - smoothstep(SEA_Y + 0.8, SEA_Y + 1.5, y + ragged * 0.8);
		vec4 wear = texture(wear_map, p / (world_half * 2.0) + 0.5);
		float soft = (1.0 - sand) * (1.0 - rock);
		w[GRASS] = (1.0 - dry) * (1.0 - woods) * soft;
		w[FOREST] = woods * (1.0 - fertile) * soft;
		w[LOAM] = woods * fertile * soft;
		w[STEPPE] = dry * soft;
		w[SAND] = sand * (1.0 - rock);
		w[ROCK] = rock;
		w[SNOW] = 0.0;
		for (int i = 0; i < 7; i++) {
			w[i] *= (1.0 - snow) * (1.0 - max(wear.r, wear.g));
		}
		w[SNOW] = snow * (1.0 - max(wear.r, wear.g) * 0.8);
		w[DIRT] = wear.r * (1.0 - wear.g);
		w[COBBLE] = wear.g;
		int first = 0;
		int second = 1;
		if (w[1] > w[0]) {
			first = 1;
			second = 0;
		}
		for (int i = 2; i < 9; i++) {
			if (w[i] > w[first]) {
				second = first;
				first = i;
			} else if (w[i] > w[second]) {
				second = i;
			}
		}

		float dist = length(VERTEX);
		vec2 uv = p / 7.0;
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		// Cliffs project from the side they face.
		vec2 side_uv = abs(n.x) > abs(n.z) ? world_pos.zy : world_pos.xy;
		side_uv = vec2(side_uv.x, -side_uv.y) / 9.0;
		vec2 side_dx = dFdx(world_pos.xz + world_pos.y) / 9.0;
		vec2 side_dy = dFdy(world_pos.xz + world_pos.y) / 9.0;
		float cliff = quality >= 2 ? smoothstep(0.45, 0.8, steep) : 0.0;

		vec3 a = flat_sample(albedo_layers, uv, dx, dy, float(first)).rgb;
		vec3 b = flat_sample(albedo_layers, uv, dx, dy, float(second)).rgb;
		if (cliff > 0.0) {
			vec3 side = flat_sample(albedo_layers, side_uv, side_dx, side_dy, float(ROCK)).rgb;
			if (first == ROCK) a = mix(a, side, cliff);
			if (second == ROCK) b = mix(b, side, cliff);
		}
		// Far away the repeat shows: fade to a wider, rotated copy.
		float far_mix = smoothstep(50.0, 190.0, dist);
		if (quality >= 2 && far_mix > 0.0) {
			mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * 0.21;
			a = mix(a, flat_sample(albedo_layers, turn * uv, turn * dx, turn * dy, float(first)).rgb, far_mix * 0.7);
		}
		// Height blending: the brighter grain of each texture pokes through.
		float ha = w[first] + dot(a, vec3(0.5));
		float hb = w[second] + dot(b, vec3(0.5));
		float edge = max(ha, hb) - 0.25;
		float ka = max(ha - edge, 0.0);
		float kb = max(hb - edge, 0.0) * step(0.02, w[second]);
		float k = kb / (ka + kb);
		a *= layer_tint(first);
		b *= layer_tint(second);
		colour = mix(a, b, k) * season_tint * (1.0 + broad * 0.55 + fine_noise * 0.25);

		float near = 1.0 - smoothstep(70.0, 160.0, dist);
		if (quality >= 2 && near > 0.0) {
			vec3 na = flat_sample(normal_layers, uv, dx, dy, float(first)).rgb;
			vec3 nb = flat_sample(normal_layers, uv, dx, dy, float(second)).rgb;
			vec3 nr = mix(na, nb, k);
			bump = vec3(nr.x * 2.0 - 1.0, 0.0, 1.0 - nr.y * 2.0) * near * (1.0 - cliff * 0.6);
			rough = mix(rough, max(nr.z, 0.45), near);
		}
	}

	float soaked = max(wetness * (1.0 - snow), shore);
	colour *= mix(1.0, 0.62, soaked);
	rough = mix(rough, 0.38, soaked * n.y);
	ALBEDO = colour;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(n + bump, 0.0)).xyz);
}
