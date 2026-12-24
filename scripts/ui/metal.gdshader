// 金屬字：依高度上色，再加一道會掃過去的亮光。
shader_type canvas_item;
uniform float top = 0.0;
uniform float bottom = 100.0;
uniform vec3 light : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 middle : source_color = vec3(0.45, 0.85, 1.0);
uniform vec3 dark : source_color = vec3(0.1, 0.35, 0.75);
varying vec2 at;
void vertex() { at = VERTEX; }
void fragment() {
	float a = texture(TEXTURE, UV).a * COLOR.a;
	float k = clamp((at.y - top) / (bottom - top), 0.0, 1.0);
	vec3 c = k < 0.5 ? mix(light, middle, smoothstep(0.1, 0.5, k)) : mix(dark, light, smoothstep(0.5, 1.15, k));
	float sweep = fract(TIME * 0.28) * 2600.0 - 500.0;
	float s = 1.0 - smoothstep(0.0, 46.0, abs(at.x + at.y * 0.5 - sweep));
	COLOR = vec4(c + s * 0.7, a);
}
