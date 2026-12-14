// Funkin' overlay blend shader (funnyShit over bitmap): flixel_texture2D inlined for both samplers.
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

uniform float alphaShit;
uniform float yPos;
uniform float xPos;
uniform sampler2D funnyShit;

void main() {
	float fxPremultiply = premultiplyAlpha ? 1.0 : 0.0;
	float fxAny = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float fxColor = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;
	vec4 base = flixelColor(texture2D(bitmap, openfl_TextureCoordv), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	vec4 over = flixelColor(texture2D(funnyShit, openfl_TextureCoordv.xy + vec2(0.1, 0.2)), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	gl_FragColor = mix(1.0 - 2.0 * (1.0 - base) * (1.0 - over), 2.0 * base * over, step(base, vec4(0.5)));
}
