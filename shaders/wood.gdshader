shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Proseduraalinen puupinta: vuosirenkaat, puun syyt ja tummennetut reunat.
// Ei tarvita tekstuureja. Jokainen palikka saa oman siemenen (wood_seed),
// jolloin syykuvio on jokaisessa palikassa erilainen.

uniform vec3 color_light : source_color = vec3(0.93, 0.77, 0.55);
uniform vec3 color_dark : source_color = vec3(0.72, 0.51, 0.30);
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 half_size = vec3(0.75, 0.15, 0.25);
uniform float wood_seed = 0.0;
uniform float ring_frequency = 9.0;
uniform float warp_strength = 1.6;
// > 0: pinta jaetaan lankkuihin (pöytälevy), arvo = lankun leveys metreinä.
uniform float plank_width = 0.0;
uniform float fiber_strength = 0.14;
uniform float edge_width = 0.02;
uniform float edge_darkness = 0.35;
uniform float base_roughness : hint_range(0.0, 1.0) = 0.62;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.35;
uniform float highlight : hint_range(0.0, 1.0) = 0.0;
uniform vec3 highlight_color : source_color = vec3(1.0, 0.78, 0.32);

varying vec3 local_pos;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash13(i);
	float b = hash13(i + vec3(1.0, 0.0, 0.0));
	float c = hash13(i + vec3(0.0, 1.0, 0.0));
	float d = hash13(i + vec3(1.0, 1.0, 0.0));
	float e = hash13(i + vec3(0.0, 0.0, 1.0));
	float g = hash13(i + vec3(1.0, 0.0, 1.0));
	float h = hash13(i + vec3(0.0, 1.0, 1.0));
	float k = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 p = local_pos;
	float seed = wood_seed;
	float seam = 0.0;
	if (plank_width > 0.0) {
		// Lankut: jokaisella lankulla oma syykuvio ja tumma sauma välissä.
		float pz = p.z / plank_width;
		seed += hash13(vec3(floor(pz), 3.7, 1.3)) * 50.0;
		float to_seam = (0.5 - abs(fract(pz) - 0.5)) * plank_width;
		seam = 1.0 - smoothstep(0.002, 0.009, to_seam);
		p.z = (fract(pz) - 0.5) * plank_width;
	}
	vec3 s = vec3(seed * 1.37, seed * 2.11, seed * 0.73);

	// Puun ydin on palikan ulkopuolella, joten renkaat näkyvät kaarina.
	vec2 pith = vec2(0.25 + fract(seed * 0.618) * 0.45, -0.35 - fract(seed * 0.371) * 0.5);
	float warp = value_noise(vec3(p.x * 0.9, p.y * 2.5, p.z * 2.5) + s);
	float r = length(p.yz - pith) * ring_frequency + warp * warp_strength + p.x * 0.25;
	float ring = fract(r);
	float late_wood = smoothstep(0.55, 0.85, ring) * (1.0 - smoothstep(0.92, 1.0, ring));

	// Pitkät syyt palikan pituussuunnassa.
	float fibers = value_noise(vec3(p.x * 3.0, p.y * 70.0, p.z * 70.0) + s * 3.0);

	vec3 col = mix(color_light, color_dark, late_wood * 0.85 + warp * 0.15);
	col *= (1.0 - fiber_strength * 0.5) + fiber_strength * fibers;

	// Reunojen tummennus (näyttää viisteeltä). Mediaani etäisyyksistä = etäisyys lähimpään reunaan.
	vec3 d = half_size - abs(p);
	float edge_dist = max(min(d.x, d.y), min(max(d.x, d.y), d.z));
	float edge = 1.0 - smoothstep(0.0, edge_width, edge_dist);
	col *= 1.0 - edge * edge_darkness;
	col *= 1.0 - seam * 0.6;
	col *= tint;

	ALBEDO = col;
	ROUGHNESS = clamp(base_roughness + late_wood * 0.08 + edge * 0.15 + seam * 0.2, 0.0, 1.0);
	SPECULAR = specular_amount;
	EMISSION = highlight_color * highlight * 0.6;
}
