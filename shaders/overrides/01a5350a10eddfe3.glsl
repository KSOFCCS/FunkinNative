// Funkin' HSV adjust shader (_hue, _sat, _val).
// flixel_texture2D is inlined: samplers cannot be function arguments and globals are only visible in main.
precision highp float;
varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;
uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;
uniform sampler2D bitmap;
uniform bool hasTransform;
uniform bool hasColorTransform;
uniform bool premultiplyAlpha;
uniform float _hue;
uniform float _sat;
uniform float _val;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void main() {
	vec4 color = texture2D(bitmap, openfl_TextureCoordv);
	if (premultiplyAlpha) {
		color.rgb *= color.a;
	}
	if (!(hasTransform || openfl_HasColorTransform)) {
		// unchanged
	} else if (color.a == 0.0) {
		color = vec4(0.0, 0.0, 0.0, 0.0);
	} else if (openfl_HasColorTransform || hasColorTransform) {
		color = vec4(color.rgb / color.a, color.a);
		color = clamp(openfl_ColorOffsetv + color * vec4(openfl_ColorMultiplierv.rgb, 1.0), 0.0, 1.0);
		if (color.a == 0.0) {
			color = vec4(0.0, 0.0, 0.0, 0.0);
		} else {
			color = vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
		}
	} else {
		color = color * openfl_Alphav;
	}

	vec3 hsv = rgb2hsv(color.rgb);
	hsv.x *= _hue;
	hsv.y *= _sat;
	hsv.z *= _val;
	hsv.z *= (_hue * 0.5) + 0.5;
	gl_FragColor = vec4(hsv2rgb(hsv), color.a);
}
