precision highp float;
varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;

uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;
uniform sampler2D bitmap;

uniform float u_time;

float rand2(vec2 co) { return fract(sin(dot(co.xy, vec2(12.9898, 78.233))) * 43758.5453); }

void main() {
  vec2 s = vec2(1.0, 1.7320508);
  vec4 col = texture2D(bitmap, openfl_TextureCoordv);
  float tileAmount = 10.0;

  vec2 uv = (2.0 * openfl_TextureCoordv.xy * -1.0);
  uv *= 50.0;

  vec4 hexCenter = floor(vec4(uv, uv - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
  vec4 offset = vec4(uv - hexCenter.xy * s, uv - (hexCenter.zw + 0.5) * s);
  vec4 hexInfo = vec4(offset.zw, hexCenter.zw);
  if (dot(offset.xy, offset.xy) < dot(offset.zw, offset.zw)) {
    hexInfo = vec4(offset.xy, hexCenter.xy);
  }

  vec2 p = abs(hexInfo.xy);
  float edgeDist = max(dot(p, normalize(vec2(1.0, sqrt(3.0)))), p.x);
  float edgeWidth = 0.05 * tileAmount;
  float edgeSharpness = 0.011 * tileAmount;

  float outline = smoothstep(edgeWidth - edgeSharpness, edgeWidth, edgeDist);
  float color_mix = mix(0.0, 0.3, outline);

  float flicker = (sin(u_time) * 0.05) + 1.0;
  float sinshit = smoothstep(-3.0, 1.0, sin(uv.y * 3.0));

  col = vec4(vec3(0.0), color_mix);
  col = mix(col, vec4(0.0, 0.0, 0.0, sinshit), 0.5 * flicker);

  float specs = rand2(uv.xy);
  vec4 noise = vec4(0.0, 0.0, 0.0, specs);
  col = mix(col, noise, 0.1);

  gl_FragColor = col;
}
