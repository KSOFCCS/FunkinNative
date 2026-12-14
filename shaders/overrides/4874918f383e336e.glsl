// Funkin' glow fragment shader: vBlurCoords[6] split into six vec2 varyings to match the vertex override.
precision highp float;
varying vec2 openfl_TextureCoordv;
uniform sampler2D openfl_Texture;
uniform vec2 openfl_TextureSize;
uniform vec4 uColor;
uniform float uStrength;
varying vec2 vTexCoord;
varying vec2 vBlur0;
varying vec2 vBlur1;
varying vec2 vBlur2;
varying vec2 vBlur3;
varying vec2 vBlur4;
varying vec2 vBlur5;
void main() {
	vec4 texel = texture2D(openfl_Texture, vTexCoord);
	vec3 contributions = vec3(0.00443, 0.05399, 0.24197);
	vec3 top = vec3(texture2D(openfl_Texture, vBlur0).a, texture2D(openfl_Texture, vBlur1).a, texture2D(openfl_Texture, vBlur2).a);
	vec3 bottom = vec3(texture2D(openfl_Texture, vBlur3).a, texture2D(openfl_Texture, vBlur4).a, texture2D(openfl_Texture, vBlur5).a);
	float a = texel.a * 0.39894;
	a += dot(top, contributions.xyz);
	a += dot(bottom, contributions.zyx);
	gl_FragColor = uColor * clamp(a * uStrength, 0.0, 1.0);
}
