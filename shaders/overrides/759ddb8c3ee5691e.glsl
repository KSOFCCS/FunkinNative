// flixel-animate mask shader: animate_mask() inlined (globals are only visible inside main after translation).
precision highp float;
varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;
uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;
uniform sampler2D bitmap;
uniform sampler2D maskBitmap;
uniform vec2 maskUVOffset;
uniform vec2 maskUVScale;
void main() {
	vec2 maskCoord = (openfl_TextureCoordv * maskUVScale) + maskUVOffset;
	vec4 maskerColor = texture2D(maskBitmap, maskCoord);
	vec4 color = vec4(0.0);
	if (maskerColor.a > 0.0) {
		color = texture2D(bitmap, openfl_TextureCoordv) * maskerColor.a;
	}
	gl_FragColor = color;
}
