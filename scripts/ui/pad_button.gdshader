// 觸控按鍵的底：逐像素計算，任何解析度邊緣都平滑。p 以按鍵半徑為 1。
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;
uniform int kind = 0;  // 0 按鍵、1 搖桿底盤、2 搖桿頭
uniform vec3 tint = vec3(0.25, 0.9, 1.0);
uniform float usable = 1.0;
uniform float pressed = 0.0;
uniform float charged = 0.0;
uniform float ready_part = 1.0;
uniform float opacity = 1.0;  // 玩家設定的透明度
uniform float extent = 1.6;  // 畫布半寬是半徑的幾倍

vec4 over(vec4 under, vec3 c, float a) { return vec4(c * a, a) + under * (1.0 - a); }
float disc(float d, float r, float aa) { return 1.0 - smoothstep(r - aa, r + aa, d); }
float ring(float d, float r, float w, float aa) { return 1.0 - smoothstep(w - aa, w + aa, abs(d - r)); }

// 拉絲金屬：沿圓周有幾道反光
vec3 metal(float a, float d, vec3 hue) {
	float shine = pow(0.5 + 0.5 * cos(2.0 * (a + 0.9)), 5.0) + 0.45 * pow(0.5 + 0.5 * cos(3.0 * (a - 0.5)), 9.0);
	float brushed = 0.02 * sin(d * 420.0);
	return mix(vec3(0.13, 0.16, 0.22), vec3(0.93, 0.97, 1.0), clamp(0.16 + shine * 0.8 + brushed, 0.0, 1.0)) * mix(vec3(1.0), hue, 0.22);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * extent;
	float d = length(p);
	float aa = max(fwidth(d) * 0.75, 0.0005);
	float a = atan(p.y, p.x);
	vec3 hue = mix(vec3(0.42, 0.47, 0.56), tint, 0.25 + 0.75 * usable);
	vec4 o = vec4(0.0);
	// 落在地上的影子與外光
	o = over(o, vec3(0.0), 0.5 * (1.0 - smoothstep(0.85, 1.22, length(p - vec2(0.0, 0.09)))));
	float halo = exp(-max(d - 1.0, 0.0) * 7.0) * (1.0 - smoothstep(1.2, extent, d));
	float power = kind == 1 ? 0.12 : 0.16 * usable + 0.75 * pressed + charged * (0.4 + 0.15 * sin(TIME * 6.0));
	o.rgb += hue * halo * power;

	if (kind == 1) {
		o = over(o, mix(vec3(0.03, 0.07, 0.14), vec3(0.01, 0.02, 0.05), d), disc(d, 1.0, aa) * 0.6);
		o = over(o, metal(a, d, hue), ring(d, 0.975, 0.025, aa) * 0.9);
		o = over(o, hue, ring(d, 0.925, 0.007, aa) * 0.9);
		o.rgb += hue * exp(-abs(d - 0.925) * 34.0) * 0.28 * disc(d, 0.95, aa);
		float tick = smoothstep(0.82, 0.9, cos(a * 48.0)) * ring(d, 0.855, 0.022, aa);
		o = over(o, hue, tick * 0.42);
		o = over(o, hue, ring(d, 0.5, 0.005, aa) * 0.3);
	} else {
		o = over(o, vec3(0.01, 0.015, 0.03), disc(d, 1.03, aa) * 0.95);
		o = over(o, metal(a, d, hue), disc(d, 1.0, aa));
		o = over(o, vec3(1.0), ring(d, 0.985, 0.008, aa) * 0.35 * (0.5 - 0.5 * p.y));
		o = over(o, vec3(0.008, 0.012, 0.03), disc(d, 0.885, aa));
		// 光環，同時是冷卻進度
		float turn = fract(a / TAU + 0.25);
		float lit = ready_part >= 1.0 ? 1.0 : 1.0 - smoothstep(ready_part - 0.004, ready_part + 0.004, turn);
		vec3 neon = ready_part >= 1.0 ? hue : tint;
		float glow_on = kind == 2 ? 1.0 : max(usable, 1.0 - step(1.0, ready_part));
		o = over(o, neon * 0.22, ring(d, 0.835, 0.03, aa));
		o = over(o, mix(neon, vec3(1.0), 0.25), ring(d, 0.835, 0.024, aa) * lit * (0.3 + 0.7 * glow_on));
		// 寶石透鏡
		float R = 0.775;
		float in_lens = disc(d, R, aa);
		vec2 q = p / R;
		float qd = length(q);
		float depth = clamp(length(q - vec2(0.0, 0.75)) / 1.7, 0.0, 1.0);
		vec3 body = mix(hue * 0.95, hue * 0.13 + vec3(0.0, 0.004, 0.02), smoothstep(0.05, 0.85, depth));
		body = mix(body, hue * 1.05 + 0.18, pressed * 0.55);
		body *= 1.0 - 0.5 * smoothstep(0.72, 1.0, qd) * (0.5 - 0.5 * q.y);
		// 六邊形細紋
		vec2 h = q * 7.0;
		vec2 s = vec2(1.0, 1.7320508);
		vec2 g1 = mod(h, s) - s * 0.5;
		vec2 g2 = mod(h - s * 0.5, s) - s * 0.5;
		vec2 g = abs(dot(g1, g1) < dot(g2, g2) ? g1 : g2);
		float edge = 0.5 - max(g.x, dot(g, normalize(s)));
		body += hue * (1.0 - smoothstep(0.02, 0.07, edge)) * 0.09 * smoothstep(0.25, 0.95, qd);
		o = over(o, body, in_lens);
		// 下緣透光、上緣弧形反光
		o.rgb += hue * smoothstep(0.8, 1.0, qd) * smoothstep(0.1, 1.0, q.y) * 0.85 * in_lens * (0.35 + 0.65 * usable);
		float cap = disc(length(q - vec2(0.0, 0.02)), 0.93, aa * 1.5) * smoothstep(-0.02, 0.05, length((q - vec2(0.0, 0.62)) * vec2(0.8, 1.0)) - 1.02);
		o.rgb += vec3(0.85, 0.95, 1.0) * cap * mix(0.1, 0.5, clamp(-q.y, 0.0, 1.0)) * (0.35 + 0.65 * usable) * in_lens;
		if (charged > 0.5) {
			float sweep = pow(0.5 + 0.5 * cos(a * 3.0 - TIME * 5.0), 6.0);
			o.rgb += mix(tint, vec3(1.0), 0.55) * ring(d, 1.13, 0.022, aa) * sweep;
		}
	}
	COLOR = o * COLOR.a * opacity;
}
