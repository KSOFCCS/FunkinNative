// Override for fragment b8c681670d54844d (pixelate), flixel_texture2D inlined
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

uniform vec2 uBlocksize;

void main()
{
  vec2 blocks = openfl_TextureSize / uBlocksize;
  vec2 coord = floor(openfl_TextureCoordv * blocks) / blocks;
  vec4 color = texture2D(bitmap, coord);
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
  gl_FragColor = color;
}
