// Funkin' angled reveal shader (endPosition, extraTint) with 5-pass antialiasing, unrolled.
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

// flixel_texture2D applied to a texel already sampled; flags are passed in because
// uniforms and varyings are only visible inside main() after translation
vec4 flixelColor(vec4 color, float premultiply, float anyTransform, float colorTransform, vec4 mult, vec4 offs, float alphav) {
	if (premultiply > 0.5) {
		color.rgb *= color.a;
	}
	if (anyTransform < 0.5) {
		return color;
	}
	if (color.a == 0.0) {
		return vec4(0.0, 0.0, 0.0, 0.0);
	}
	if (colorTransform > 0.5) {
		color = vec4(color.rgb / color.a, color.a);
		color = clamp(offs + color * vec4(mult.rgb, 1.0), 0.0, 1.0);
		if (color.a == 0.0) {
			return vec4(0.0, 0.0, 0.0, 0.0);
		}
		return vec4(color.rgb * color.a * alphav, color.a * alphav);
	}
	return color * alphav;
}

uniform vec3 extraTint;
uniform vec2 endPosition;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// mainPass of the original: the texel is kept below the line from (0,0) to (endPosition.x / width, 1)
vec4 revealPass(vec4 base, vec2 uv, float angle) {
	if (atan(uv.y, uv.x) < angle) {
		return base;
	}
	return vec4(0.0);
}

void main() {
float fxPremultiply = premultiplyAlpha ? 1.0 : 0.0;
	float fxAny = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float fxColor = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;
	vec2 uv = openfl_TextureCoordv;
	float angle = atan(1.0, endPosition.x / openfl_TextureSize.x);
	vec2 texel = 1.0 / openfl_TextureSize.xy;
	vec2 o00 = 0.5 * (2.0 * hash22(vec2(0.0, 0.0)) - 1.0) * texel;
	vec2 o01 = 0.5 * (2.0 * hash22(vec2(0.0, 1.0)) - 1.0) * texel;
	vec2 o10 = 0.5 * (2.0 * hash22(vec2(1.0, 0.0)) - 1.0) * texel;
	vec2 o11 = 0.5 * (2.0 * hash22(vec2(1.0, 1.0)) - 1.0) * texel;
	vec4 col = revealPass(flixelColor(texture2D(bitmap, uv), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav), uv, angle);
	col += revealPass(flixelColor(texture2D(bitmap, uv + o00), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav), uv + o00, angle);
	col += revealPass(flixelColor(texture2D(bitmap, uv + o01), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav), uv + o01, angle);
	col += revealPass(flixelColor(texture2D(bitmap, uv + o10), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav), uv + o10, angle);
	col += revealPass(flixelColor(texture2D(bitmap, uv + o11), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav), uv + o11, angle);
	col /= 5.0;
	col.xyz = col.xyz * extraTint.xyz;
	gl_FragColor = col;
}
