shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_opaque, diffuse_lambert;

uniform vec3 shallow : source_color = vec3(0.24, 0.55, 0.60);
uniform vec3 deep : source_color = vec3(0.07, 0.22, 0.38);
uniform float wave = 1.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = COLOR.a;
	// Two crossing ripple trains tilt the normal; no geometry is moved.
	vec2 p = world_pos.xz;
	float a = sin(dot(p, vec2(0.31, 0.17)) + TIME * 1.3);
	float b = sin(dot(p, vec2(-0.19, 0.43)) + TIME * 1.7);
	float c = sin(dot(p, vec2(0.83, -0.61)) + TIME * 2.3);
	// Calm with distance, or the regular ripples show as stripes.
	float swell = wave * mix(1.0, 0.12, smoothstep(40.0, 420.0, length(VERTEX)));
	vec3 n = normalize(vec3((a * 0.05 + c * 0.03) * swell, 1.0, (b * 0.05 - c * 0.02) * swell));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float foam = smoothstep(0.09, 0.0, d) * (0.55 + 0.45 * sin(dot(p, vec2(0.9, 0.7)) + TIME * 2.0));
	ALBEDO = mix(mix(shallow, deep, sqrt(d)), vec3(0.92, 0.95, 0.96), foam);
	ALPHA = clamp(0.55 + d * 0.9, 0.0, 1.0);
	ROUGHNESS = 0.14;
	METALLIC = 0.1;
}
