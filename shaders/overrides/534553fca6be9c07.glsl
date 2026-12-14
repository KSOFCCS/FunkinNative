// Funkin' hue-cycling shader with optional white outline (menu items).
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
uniform float uTime;
uniform float money;
uniform bool awesomeOutline;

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

// alpha of flixel_texture2D for a raw texel: only zero / non-zero matters for the outline test
float flixelAlpha(vec4 texel, float premultiply, float anyTransform, float colorTransform, vec4 offsetv, float alphav) {
	float a = texel.a;
	if (anyTransform < 0.5 || a == 0.0) {
		return a;
	}
	if (colorTransform > 0.5) {
		a = clamp(offsetv.a + a, 0.0, 1.0);
		return a * alphav;
	}
	return a * alphav;
}

void main() {
	float premultiply = premultiplyAlpha ? 1.0 : 0.0;
	float anyTransform = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float colorTransform = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;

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
	hsv.x += uTime;
	color = vec4(hsv2rgb(hsv), color.a);

	if (awesomeOutline && color.a <= 0.5) {
		float w = 3.0 / openfl_TextureSize.x;
		float h = 3.0 / openfl_TextureSize.y;
		vec2 uv = openfl_TextureCoordv;
		float a1 = flixelAlpha(texture2D(bitmap, vec2(uv.x + w, uv.y)), premultiply, anyTransform, colorTransform, openfl_ColorOffsetv, openfl_Alphav);
		float a2 = flixelAlpha(texture2D(bitmap, vec2(uv.x - w, uv.y)), premultiply, anyTransform, colorTransform, openfl_ColorOffsetv, openfl_Alphav);
		float a3 = flixelAlpha(texture2D(bitmap, vec2(uv.x, uv.y + h)), premultiply, anyTransform, colorTransform, openfl_ColorOffsetv, openfl_Alphav);
		float a4 = flixelAlpha(texture2D(bitmap, vec2(uv.x, uv.y - h)), premultiply, anyTransform, colorTransform, openfl_ColorOffsetv, openfl_Alphav);
		if (a1 != 0.0 || a2 != 0.0 || a3 != 0.0 || a4 != 0.0) {
			color = vec4(1.0, 1.0, 1.0, 1.0);
		}
	}

	gl_FragColor = color;
}
