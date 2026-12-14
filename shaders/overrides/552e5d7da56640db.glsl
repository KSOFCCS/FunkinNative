// Funkin' blur shader (_amount): blur13 inlined twice; the unused 3x3 box blur of the original is dropped (its result was never written).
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

uniform float _amount;

void main() {
	vec2 uv = openfl_TextureCoordv;
	vec2 res = openfl_TextureSize.xy;
	vec2 dirA = vec2(0.0, _amount * 2.0);
	vec2 dirB = vec2(_amount * 2.0, 0.0);
	vec2 a1 = vec2(1.411764705882353) * dirA / res;
	vec2 a2 = vec2(3.2941176470588234) * dirA / res;
	vec2 a3 = vec2(5.176470588235294) * dirA / res;
	vec2 b1 = vec2(1.411764705882353) * dirB / res;
	vec2 b2 = vec2(3.2941176470588234) * dirB / res;
	vec2 b3 = vec2(5.176470588235294) * dirB / res;
	vec4 center = texture2D(bitmap, uv) * 0.1964825501511404;
	vec4 blurA = center;
	blurA += texture2D(bitmap, uv + a1) * 0.2969069646728344;
	blurA += texture2D(bitmap, uv - a1) * 0.2969069646728344;
	blurA += texture2D(bitmap, uv + a2) * 0.09447039785044732;
	blurA += texture2D(bitmap, uv - a2) * 0.09447039785044732;
	blurA += texture2D(bitmap, uv + a3) * 0.010381362401148057;
	blurA += texture2D(bitmap, uv - a3) * 0.010381362401148057;
	vec4 blurB = center;
	blurB += texture2D(bitmap, uv + b1) * 0.2969069646728344;
	blurB += texture2D(bitmap, uv - b1) * 0.2969069646728344;
	blurB += texture2D(bitmap, uv + b2) * 0.09447039785044732;
	blurB += texture2D(bitmap, uv - b2) * 0.09447039785044732;
	blurB += texture2D(bitmap, uv + b3) * 0.010381362401148057;
	blurB += texture2D(bitmap, uv - b3) * 0.010381362401148057;
	gl_FragColor = mix(blurB, blurA, 0.5);
}
