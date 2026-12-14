// Funkin' custom blend mode shader (sourceSwag over backgroundSwag, blendMode).
// flixel_texture2D inlined, blendMode passed as an argument, vector == written per component.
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
uniform sampler2D sourceSwag;
uniform sampler2D backgroundSwag;
uniform int blendMode;

float minVec3(vec3 c) { return min(min(c.r, c.g), c.b); }
float maxVec3(vec3 c) { return max(max(c.r, c.g), c.b); }
float lum(vec3 c) { return dot(c, vec3(0.30, 0.59, 0.11)); }
float sat(vec3 c) { return maxVec3(c) - minVec3(c); }

vec3 clipColor(vec3 c) {
	float l = lum(c);
	float lo = minVec3(c);
	float hi = maxVec3(c);
	if (lo < 0.0) {
		c = l + ((c - l) * l) / (l - lo);
	}
	if (hi > 1.0) {
		c = l + ((c - l) * (1.0 - l)) / (hi - l);
	}
	return c;
}

vec3 setLum(vec3 base, vec3 target) {
	vec3 delta = target - lum(base);
	return clipColor(base + delta);
}

vec3 setSat(vec3 c, float s) {
	float lo = minVec3(c);
	float hi = maxVec3(c);
	if (hi > lo) {
		if (c.r > lo && c.r < hi) {
			c.r = ((c.r - lo) * s) / (hi - lo);
		} else if (c.g > lo && c.g < hi) {
			c.g = ((c.g - lo) * s) / (hi - lo);
		} else if (c.b > lo && c.b < hi) {
			c.b = ((c.b - lo) * s) / (hi - lo);
		}
		if (c.r == hi) {
			c.r = s;
		} else if (c.r == lo) {
			c.r = 0.0;
		}
		if (c.g == hi) {
			c.g = s;
		} else if (c.g == lo) {
			c.g = 0.0;
		}
		if (c.b == hi) {
			c.b = s;
		} else if (c.b == lo) {
			c.b = 0.0;
		}
	} else {
		c = vec3(0.0);
	}
	return c;
}

vec3 screenBlend(vec3 bg, vec3 src) { return 1.0 - (1.0 - bg) * (1.0 - src); }

vec3 hardlight(vec3 bg, vec3 src) {
	vec3 c1 = bg * src * 2.0;
	vec3 c2 = screenBlend(bg, 2.0 * src - 1.0);
	return mix(c2, c1, step(src, vec3(0.5)));
}

vec3 colordodge(vec3 bg, vec3 src) {
	if (bg.r == 0.0 && bg.g == 0.0 && bg.b == 0.0) {
		return vec3(0.0);
	}
	if (src.r == 1.0 && src.g == 1.0 && src.b == 1.0) {
		return vec3(1.0);
	}
	return min(vec3(1.0), bg / (vec3(1.0) - src));
}

vec3 colorburn(vec3 bg, vec3 src) {
	if (bg.r == 1.0 && bg.g == 1.0 && bg.b == 1.0) {
		return vec3(1.0);
	}
	if (src.r == 0.0 && src.g == 0.0 && src.b == 0.0) {
		return vec3(0.0);
	}
	return 1.0 - min(vec3(1.0), (vec3(1.0) - bg) / src);
}

vec3 softlight(vec3 bg, vec3 src) {
	vec3 blended = mix(((16.0 * bg - 12.0) * bg + 4.0) * bg, sqrt(bg), step(0.25, bg));
	return mix(bg - (1.0 - 2.0 * src) * bg * (1.0 - bg), bg + (2.0 * src - 1.0) * (blended - bg), step(0.5, src));
}

vec3 blendColors(vec3 bg, vec3 src, int mode) {
	if (mode == 2) return min(bg, src);                                   // DARKEN
	if (mode == 5) return hardlight(bg, src);                             // HARDLIGHT
	if (mode == 8) return max(bg, src);                                   // LIGHTEN
	if (mode == 11) return hardlight(src, bg);                            // OVERLAY
	if (mode == 3) return abs(bg - src);                                  // DIFFERENCE
	if (mode == 6) return vec3(1.0) - bg;                                 // INVERT
	if (mode == 15) return colordodge(bg, src);                           // COLORDODGE
	if (mode == 16) return colorburn(bg, src);                            // COLORBURN
	if (mode == 17) return softlight(bg, src);                            // SOFTLIGHT
	if (mode == 18) return bg + src - vec3(2.0) * bg * src;               // EXCLUSION
	if (mode == 19) return setLum(setSat(src, sat(bg)), vec3(lum(bg)));   // HUE
	if (mode == 20) return setLum(setSat(bg, sat(src)), vec3(lum(bg)));   // SATURATION
	if (mode == 21) return setLum(src, vec3(lum(bg)));                    // COLOR
	if (mode == 22) return setLum(bg, vec3(lum(src)));                    // LUMINOSITY
	return vec3(1.0, 0.0, 1.0);
}

void main() {
	float fxPremultiply = premultiplyAlpha ? 1.0 : 0.0;
	float fxAny = (hasTransform || openfl_HasColorTransform) ? 1.0 : 0.0;
	float fxColor = (openfl_HasColorTransform || hasColorTransform) ? 1.0 : 0.0;
	vec4 bg = flixelColor(texture2D(backgroundSwag, openfl_TextureCoordv), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	vec4 src = flixelColor(texture2D(sourceSwag, screenCoord), fxPremultiply, fxAny, fxColor, openfl_ColorMultiplierv, openfl_ColorOffsetv, openfl_Alphav);
	if (src.a > 0.0) {
		src.rgb = src.rgb / src.a;
	}
	vec3 res = blendColors(bg.rgb, src.rgb, blendMode);
	gl_FragColor = vec4(mix(bg.rgb, res, src.a), mix(bg.a, 1.0, src.a));
}
