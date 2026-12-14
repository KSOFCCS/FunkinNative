// OpenFL ColorMatrixFilter shader: vec4 * mat4 written as one dot product per matrix column
// (columns are read as M * basis vector: the translator supports mat * vec only).
precision highp float;
varying vec2 openfl_TextureCoordv;
uniform sampler2D openfl_Texture;
uniform vec2 openfl_TextureSize;
uniform mat4 uMultipliers;
uniform vec4 uOffsets;
void main() {
	vec4 color = texture2D(openfl_Texture, openfl_TextureCoordv);
	if (color.a == 0.0) {
		gl_FragColor = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		color = vec4(color.rgb / color.a, color.a);
		vec4 c0 = uMultipliers * vec4(1.0, 0.0, 0.0, 0.0);
		vec4 c1 = uMultipliers * vec4(0.0, 1.0, 0.0, 0.0);
		vec4 c2 = uMultipliers * vec4(0.0, 0.0, 1.0, 0.0);
		vec4 c3 = uMultipliers * vec4(0.0, 0.0, 0.0, 1.0);
		color = uOffsets + vec4(dot(color, c0), dot(color, c1), dot(color, c2), dot(color, c3));
		gl_FragColor = vec4(color.rgb * color.a, color.a);
	}
}
