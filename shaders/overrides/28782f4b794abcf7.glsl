// Override for fragment 28782f4b794abcf7 (fade to blue), flixel_texture2D inlined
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

uniform float fadeAmt;

void main()
{
  vec4 color = texture2D(bitmap, openfl_TextureCoordv);
  if (premultiplyAlpha)
    color.rgb *= color.a;
  if (hasTransform || openfl_HasColorTransform)
  {
    if (color.a == 0.0)
      color = vec4(0.0, 0.0, 0.0, 0.0);
    else if (openfl_HasColorTransform || hasColorTransform)
    {
      color = vec4(color.rgb / color.a, color.a);
      vec4 mult = vec4(openfl_ColorMultiplierv.rgb, 1.0);
      color = clamp(openfl_ColorOffsetv + (color * mult), 0.0, 1.0);
      if (color.a == 0.0)
        color = vec4(0.0, 0.0, 0.0, 0.0);
      else
        color = vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
    }
    else
      color = color * openfl_Alphav;
  }
  vec4 tex = color;
  gl_FragColor = mix(vec4(vec4(0.0, 0.0, tex.b, tex.a) * fadeAmt), vec4(tex * fadeAmt), fadeAmt);
}
