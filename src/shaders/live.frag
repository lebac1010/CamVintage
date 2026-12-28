#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
// Used through ImageFilter.shader on the camera preview: size and sampler are bound by the engine.
uniform vec2 uSize;
#include "film.glsl"
uniform vec2 uLive;   // time, extra grain
uniform sampler2D uImg;
out vec4 fragColor;
void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  // No flip for OpenGL ES: this engine already hands the filter an upright image. The e2e probe asserts it.
  vec4 s = texture(uImg, p);
  vec3 c = applyFilm(s.rgb);
  float n = noise(p * uSize * 0.5 + fract(uLive.x) * 97.0) - 0.5;
  c += n * (uFilm2.z + uLive.y) * 0.22;
  c *= 1.0 - 0.18 * smoothstep(0.3, 0.8, length(p - 0.5));
  fragColor = vec4(clamp(c, 0.0, 1.0) * s.a, s.a);
}
