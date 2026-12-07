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

float vnoise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Corre un poco el punto donde se consulta la grilla, con ruido suave: así los
// bordes entre terrenos son orgánicos y no escalones de una celda. Se cuantiza
// a bloques de 2 px para que el borde siga siendo pixel art.
vec2 warp(vec2 p) {
	vec2 q = floor(p / 2.0) * 2.0;
	float a = vnoise(q / 14.0) + 0.5 * vnoise(q / 5.0 + 17.0);
	float b = vnoise(q / 14.0 + 31.0) + 0.5 * vnoise(q / 5.0 + 47.0);
	return p + (vec2(a, b) / 1.5 - 0.5) * 20.0;
}

int tat(vec2 p) {
	return tid(floor(warp(p) / 32.0));
}

vec4 tex(int t, vec2 p) {
	vec2 q = mod(p, 64.0);
	return texelFetch(atlas, ivec2(int(q.x) + t * 64, int(q.y)), 0);
}

void fragment() {
	vec2 p = floor(wpos);
	int t = tat(p);
	vec4 col = tex(t, p);
	// Contorno del terreno que queda "arriba" (más prioridad) sobre el vecino.
	int lower = 0;
	int hi_n = 0;
	for (int k = 0; k < 4; k++) {
		vec2 o = k == 0 ? vec2(2.0, 0.0) : (k == 1 ? vec2(-2.0, 0.0) : (k == 2 ? vec2(0.0, 2.0) : vec2(0.0, -2.0)));
		int nt = tat(p + o);
		if (pri(nt) < pri(t)) lower = 1;
		if (pri(nt) > pri(t)) hi_n = 1;
	}
	if (lower == 1) col.rgb *= 0.8;
	else if (hi_n == 1) col.rgb *= 0.9;  // sombrita al pie del borde
	if (t == 3) {
		// Distancia aproximada a la orilla: muestras en anillos de 3 y 7 px.
		float shore = 99.0;
		for (int k = 0; k < 8; k++) {
			float ang = float(k) * 0.785398;
			vec2 dir = vec2(cos(ang), sin(ang));
			if (tat(p + dir * 3.0) != 3) shore = min(shore, 3.0);
			else if (tat(p + dir * 7.0) != 3) shore = min(shore, 7.0);
		}
		float w = sin((p.x * 0.7 + p.y * 0.35) * 0.18 + TIME * 1.3 + hash(floor(p / 16.0)) * 6.28);
		float w2 = sin((p.x * 0.3 - p.y * 0.6) * 0.21 - TIME * 0.9);
		if (w > 0.92 && w2 > 0.0) col.rgb = mix(col.rgb, vec3(0.61, 0.78, 0.84), 0.7);
		else if (w > 0.8 && w2 > 0.3) col.rgb = mix(col.rgb, vec3(0.36, 0.56, 0.69), 0.6);
		float pulse = sin(TIME * 1.6 + p.x * 0.15 + p.y * 0.1);
		if (shore <= 3.0 && pulse > -0.4) col.rgb = mix(col.rgb, vec3(0.85, 0.92, 0.9), 0.5);
		else if (shore <= 7.0) col.rgb = mix(col.rgb, vec3(0.36, 0.56, 0.69), 0.35);
	}
	COLOR = col;
}
