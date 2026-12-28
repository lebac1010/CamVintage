#version 460 core
#include <flutter/runtime_effect.glsl>
precision mediump float;
// Safelight over liquid. Backdrop for the darkroom.
uniform vec2 uSize;
uniform vec4 uState;   // time, tiltX, tiltY, light 0..1
uniform vec3 uTouch;
out vec4 fragColor;
float wave(vec2 p, float t) {
  float h = sin(p.x * 3.1 + t * 0.7 + sin(p.y * 2.3 + t * 0.4)) + sin(p.y * 4.3 - t * 0.6 + sin(p.x * 2.9 - t * 0.3));
  h += 0.5 * sin((p.x + p.y) * 7.0 + t * 0.9);
  float d = distance(p, uTouch.xy);
  return h * 0.5 + sin(d * 26.0 - t * 7.0) * exp(-d * 3.2) * uTouch.z * 1.6;
}
void main() {
  vec2 f = FlutterFragCoord().xy;
  vec2 p = f / uSize.x;
  float t = uState.x;
  float h = wave(p, t);
  vec2 g = vec2(wave(p + vec2(0.02, 0.0), t) - h, wave(p + vec2(0.0, 0.02), t) - h) / 0.02;
  vec2 lamp = vec2(0.72 + uState.y * 0.5, 0.16 + uState.z * 0.3);
  vec2 d = p - lamp + g * 0.035;
  float glow = exp(-dot(d, d) * 2.6);
  float core = exp(-dot(d, d) * 60.0);
  float line = pow(clamp(1.0 - abs(h) * 0.9, 0.0, 1.0), 7.0) * glow;
  vec3 c = vec3(0.055, 0.012, 0.014) + vec3(0.50, 0.035, 0.025) * glow + vec3(1.0, 0.22, 0.10) * (line * 0.34 + core * 0.75);
  c *= uState.w * (0.55 + 0.45 * smoothstep(uSize.y / uSize.x, 0.1, p.y));
  fragColor = vec4(c, 1.0);
}
