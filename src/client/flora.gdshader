shader_type canvas_item;
// Árboles y arbustos que se mecen con el viento: sólo se mueve la parte de arriba,
// de a un pixel entero para no romper el pixel art.

uniform float strength = 1.0;

void vertex() {
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	if (UV.y < 0.5) {
		float s = sin(TIME * 1.4 + world.x * 0.05 + world.y * 0.03) + 0.5 * sin(TIME * 2.3 + world.x * 0.11);
		VERTEX.x += round(s * strength);
	}
}
