// Weekend 1 rain shader. Globals are passed as arguments, flixel_texture2D is inlined, and the parts the original
// never used (lights array, puddle reflection, light map) are left out.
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

varying vec2 screenCoord;
uniform vec2 uScreenResolution;
uniform vec4 uCameraBounds;
uniform vec4 uFrameBounds;
uniform float uScale;
uniform float uIntensity;
uniform float uTime;
uniform float uPuddleY;
uniform float uPuddleScaleY;
uniform sampler2D uBlurredScreen;
uniform sampler2D uMask;
uniform sampler2D uLightMap;
uniform int numLights;
uniform bool uSpriteMode;
uniform vec3 uRainColor;

float rand(vec2 a) {
	return fract(sin(dot(mod(a, vec2(1000.0)), vec2(12.9898, 78.233))) * 43758.5453);
}

float rainDist(vec2 p, float scale, float intensity, float time) {
	p *= 0.1;
	p.x += p.y * 0.1;
	p.y -= time * 500.0 / scale;
	p.y *= 0.03;
	float ix = floor(p.x);
	p.y += mod(ix, 2.0) * 0.5 + (rand(vec2(ix, ix)) - 0.5) * 0.3;
	float iy = floor(p.y);
	vec2 index = vec2(ix, iy);
	p -= index;
	p.x += (rand(index.yx) * 2.0 - 1.0) * 0.35;
	vec2 a = abs(p - 0.5);
	float res = max(a.x * 0.8, a.y * 0.5) - 0.1;
	float result = res;
	if (rand(index) < mix(1.0, 0.1, intensity)) {
		result = 1.0;
	}
	return result;
}

vec2 screenToWorld(vec2 s, vec4 cam) {
	return s * vec2(cam.z - cam.x, cam.w - cam.y) + cam.xy;
}

vec2 worldToScreen(vec2 w, vec4 cam) {
	return (w - cam.xy) / vec2(cam.z - cam.x, cam.w - cam.y);
}

vec2 screenToFrame(vec2 s, vec4 frame) {
	float cx = clamp(s.x, frame.x, frame.z);
	float cy = clamp(s.y, frame.y, frame.w);
	return vec2((cx - frame.x) / (frame.z - frame.x), (cy - frame.y) / (frame.w - frame.y));
}

void main() {
	float fxPremultiply = premultiplyAlpha ? 1.0 : 0.0;
	float fxAny = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float fxColor = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;

	vec2 wpos = screenToWorld(screenCoord, uCameraBounds);
	if (uSpriteMode) {
		wpos = screenToWorld(screenToFrame(openfl_TextureCoordv, uFrameBounds), uCameraBounds);
	}
	vec2 origWpos = wpos;

	vec3 add = vec3(0.0);
	float rainSum = 0.0;
	for (int i = 0; i < 4; i++) {
		float scale = 1.0;
		if (i == 1) scale = 1.8;
		if (i == 2) scale = 2.6;
		if (i == 3) scale = 4.8;
		float r = rainDist(wpos * scale / uScale + 500.0 * float(i), scale, uIntensity, uTime);
		if (r < 0.0) {
			float v = (1.0 - exp(r * 5.0)) / scale * 2.0;
			wpos.x += v * 10.0 * uScale;
			wpos.y -= v * 2.0 * uScale;
			add += vec3(0.1, 0.15, 0.2) * v;
			rainSum += (1.0 - rainSum) * 0.75;
		}
	}

	vec4 sampled;
	if (uSpriteMode) {
		vec2 rwpos = worldToScreen(wpos - origWpos, uCameraBounds);
		sampled = flixelColor(texture2D(bitmap, openfl_TextureCoordv + rwpos), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	} else {
		vec2 bitmapScale = openfl_TextureCoordv / screenCoord;
		sampled = texture2D(bitmap, worldToScreen(wpos, uCameraBounds) * bitmapScale);
	}

	vec3 color = sampled.xyz + add;
	color = mix(color, uRainColor, 0.1 * rainSum);
	gl_FragColor = vec4(color, sampled.w);
}
