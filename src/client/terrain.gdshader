shader_type canvas_item;
// Terreno de todo el mapa en un solo dibujo: cada celda toma su textura y los
// bordes entre terrenos se mezclan con un borde irregular de pixel art. El agua
// tiene brillos que se mueven y espuma en la orilla.

uniform sampler2D ids : filter_nearest;      // un pixel por celda: id de terreno en rojo (0..255)
uniform sampler2D atlas : filter_nearest;    // 5 texturas de 64x64 lado a lado
uniform vec2 map_size = vec2(100.0, 100.0);

varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

int tid(vec2 cell) {
	cell = clamp(cell, vec2(0.0), map_size - 1.0);
	return int(texelFetch(ids, ivec2(cell), 0).r * 255.0 + 0.5);
}

// Prioridad: quién se monta sobre quién en los bordes.
int pri(int t) {
	if (t == 0) return 4;  // pasto
	if (t == 1) return 3;  // tierra fértil
	if (t == 2) return 1;  // arena
	if (t == 3) return 0;  // agua
	return 2;              // suelo rocoso
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec4 tex(int t, vec2 p) {
	vec2 q = mod(p, 64.0);
	return texelFetch(atlas, ivec2(int(q.x) + t * 64, int(q.y)), 0);
}

void fragment() {
	vec2 p = floor(wpos);
	vec2 cell = floor(p / 32.0);
	vec2 lp = p - cell * 32.0;
	int t = tid(cell);
	int best = t;
	int bestp = pri(t);
	float edge = 99.0;
	float shore = 99.0;
	float n = hash(floor(p / 2.0));
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			if (dx == 0 && dy == 0) continue;
			int nt = tid(cell + vec2(float(dx), float(dy)));
			float ex = dx < 0 ? lp.x + 0.5 : (dx > 0 ? 31.5 - lp.x : 0.0);
			float ey = dy < 0 ? lp.y + 0.5 : (dy > 0 ? 31.5 - lp.y : 0.0);
			float d = (dx != 0 && dy != 0) ? length(vec2(ex, ey)) : max(ex, ey);
			if (t == 3 && nt != 3) shore = min(shore, d);
			if (pri(nt) <= pri(t)) continue;
			float reach = 4.0 + n * 5.0;
			if (d < reach && pri(nt) > bestp) {
				best = nt;
				bestp = pri(nt);
				edge = reach - d;
			}
		}
	}
	vec4 col = tex(best, p);
	if (edge < 1.3) col.rgb *= 0.8;  // borde del terreno que se monta
	if (best == 3) {
		float w = sin((p.x * 0.7 + p.y * 0.35) * 0.18 + TIME * 1.3 + hash(floor(p / 16.0)) * 6.28);
		float w2 = sin((p.x * 0.3 - p.y * 0.6) * 0.21 - TIME * 0.9);
		if (w > 0.92 && w2 > 0.0) col.rgb = mix(col.rgb, vec3(0.61, 0.78, 0.84), 0.7);
		else if (w > 0.8 && w2 > 0.3) col.rgb = mix(col.rgb, vec3(0.36, 0.56, 0.69), 0.6);
		float foam = shore - 2.0 - sin(TIME * 1.6 + p.x * 0.15 + p.y * 0.1) * 1.5;
		if (foam < 1.0 && foam > -2.0) col.rgb = mix(col.rgb, vec3(0.85, 0.92, 0.9), 0.55);
		else if (shore < 7.0) col.rgb = mix(col.rgb, vec3(0.36, 0.56, 0.69), 0.35);
	}
	COLOR = col;
}
