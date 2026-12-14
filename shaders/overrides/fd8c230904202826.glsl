// Funkin' glow/blur vertex shader. The local 'r' is renamed (the translator reserves that name) and the
// vBlurCoords[6] varying array is split into six vec2 varyings (array varyings are not translated).
precision highp float;
attribute vec4 openfl_Position;
attribute vec2 openfl_TextureCoord;
varying vec2 openfl_TextureCoordv;
uniform mat4 openfl_Matrix;
uniform vec2 openfl_TextureSize;
uniform vec2 uRadius;
varying vec2 vTexCoord;
varying vec2 vBlur0;
varying vec2 vBlur1;
varying vec2 vBlur2;
varying vec2 vBlur3;
varying vec2 vBlur4;
varying vec2 vBlur5;
void main() {
	gl_Position = openfl_Matrix * openfl_Position;
	vTexCoord = openfl_TextureCoord;
	vec3 offset = vec3(0.5, 0.75, 1.0);
	vec2 radius = uRadius / openfl_TextureSize;
	vBlur0 = openfl_TextureCoord - radius * offset.z;
	vBlur1 = openfl_TextureCoord - radius * offset.y;
	vBlur2 = openfl_TextureCoord - radius * offset.x;
	vBlur3 = openfl_TextureCoord + radius * offset.x;
	vBlur4 = openfl_TextureCoord + radius * offset.y;
	vBlur5 = openfl_TextureCoord + radius * offset.z;
}
