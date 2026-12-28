#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
// A sheet of paper in the developer tray: shadows arrive first, highlights last.
uniform vec2 uSize;
uniform vec4 uState;   // progress, time, tiltX, tiltY
uniform vec3 uTouch;   // x, y, strength
uniform sampler2D uImg;
out vec4 fragColor;
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
  vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}
float water(vec2 p, float t) {
  float d = distance(p, uTouch.xy);
  return noise(p * 5.0 + vec2(t * 0.5, t * 0.3)) * 0.6 + noise(p * 11.0 - vec2(t * 0.4, t * 0.7)) * 0.3
       + sin(d * 46.0 - t * 9.0) * exp(-d * 5.0) * uTouch.z * 0.5;
}
void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  float t = uState.y;
  float wet = 1.0 - smoothstep(0.82, 1.0, uState.x);
  vec2 a = p * vec2(uSize.x / uSize.y, 1.0);
  float w0 = water(a, t);
  vec2 g = vec2(water(a + vec2(0.012, 0.0), t) - w0, water(a + vec2(0.0, 0.012), t) - w0) / 0.012;
  vec3 img = texture(uImg, clamp(p + g * 0.006 * wet, 0.0, 1.0)).rgb;
  float l = dot(img, vec3(0.2126, 0.7152, 0.0722));
  float local = uState.x * 1.75 - noise(a * 3.0) * 0.28 - l * 0.55;
  float dev = smoothstep(0.0, 0.42, local);
  vec3 paper = vec3(0.945, 0.925, 0.9);
  vec3 c = mix(paper, mix(vec3(l), img, smoothstep(0.55, 0.95, uState.x)), dev);
  float lamp = smoothstep(0.6, 1.0, uState.x);
  float cl = dot(c, vec3(0.3, 0.59, 0.11));
  c = mix(vec3(1.0, 0.17, 0.09) * cl * 0.95, c, lamp);
  vec3 n = normalize(vec3(-g * 0.05 + uState.zw * 0.35, 1.0));
  float spec = pow(max(dot(n, normalize(vec3(-0.35, -0.55, 0.9))), 0.0), 90.0);
  c += mix(vec3(1.0, 0.35, 0.22), vec3(1.0), lamp) * spec * 0.55 * wet;
  float sheen = smoothstep(0.16, 0.0, abs(p.x + p.y * 0.45 - 0.72 - uState.z * 1.4));
  c += sheen * 0.07 * (1.0 - wet);
  fragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
}
