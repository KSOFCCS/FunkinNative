// Funkin' outline shader (size, color): flixel_texture2D inlined.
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

uniform vec2 size;
uniform vec4 color;

void main() {
float fxPremultiply = premultiplyAlpha ? 1.0 : 0.0;
	float fxAny = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float fxColor = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;
	vec2 uv = openfl_TextureCoordv;
	vec4 base = flixelColor(texture2D(bitmap, uv), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	if (base.a == 0.0) {
		float w = size.x / openfl_TextureSize.x;
		float h = size.y / openfl_TextureSize.y;
		float a1 = flixelColor(texture2D(bitmap, vec2(uv.x + w, uv.y)), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav).a;
		float a2 = flixelColor(texture2D(bitmap, vec2(uv.x - w, uv.y)), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav).a;
		float a3 = flixelColor(texture2D(bitmap, vec2(uv.x, uv.y + h)), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav).a;
		float a4 = flixelColor(texture2D(bitmap, vec2(uv.x, uv.y - h)), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav).a;
		if (a1 != 0.0 || a2 != 0.0 || a3 != 0.0 || a4 != 0.0) {
			base = color;
		}
	}
	gl_FragColor = base;
}
