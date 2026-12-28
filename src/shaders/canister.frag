#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
// A 35 mm cassette, ray traced analytically (no marching), lit by two moving softboxes.
uniform vec2 uSize;
uniform vec2 uRot;     // yaw, pitch
uniform vec2 uLight;   // device tilt
uniform vec2 uState;   // film pulled out 0..1, brightness
uniform vec3 uTint;    // film base colour
uniform sampler2D uLabel;
out vec4 fragColor;

vec4 cyl(vec3 ro, vec3 rd, float y0, float y1, float r) {
  float a = dot(rd.xz, rd.xz);
  float b = dot(ro.xz, rd.xz);
  float c = dot(ro.xz, ro.xz) - r * r;
  float h = b * b - a * c;
  if (h < 0.0) return vec4(-1.0);
  h = sqrt(h);
  float t = (-b - h) / a;
  float y = ro.y + t * rd.y;
  if (y > y0 && y < y1) return vec4(t, (ro.x + t * rd.x) / r, 0.0, (ro.z + t * rd.z) / r);
  float cap = rd.y < 0.0 ? y1 : y0;
  t = (cap - ro.y) / rd.y;
  if (abs(b + a * t) < h) return vec4(t, 0.0, rd.y < 0.0 ? 1.0 : -1.0, 0.0);
  return vec4(-1.0);
}
float box(float x, float c, float w, float s) { return smoothstep(w + s, w - s, abs(x - c)); }
vec3 env(vec3 d) {
  float a = atan(d.x, d.z) + uLight.x * 1.4;
  float y = d.y + uLight.y * 0.5;
  float key = box(a, -0.85, 0.24, 0.07) * box(y, 0.05, 0.75, 0.2);
  float rim = box(a, 1.25, 0.13, 0.05) * box(y, 0.0, 0.8, 0.2);
  vec3 c = vec3(0.045, 0.03, 0.03) + 0.13 * smoothstep(-0.2, 1.0, y);
  c += vec3(1.0, 0.97, 0.93) * key * 1.5;
  c += vec3(1.0, 0.24, 0.12) * rim * 1.3;
  return c;
}
vec4 shade(vec2 xy) {
  vec3 ro = vec3(xy * 2.3, 9.0);
  vec3 rd = normalize(vec3(xy * 0.35, -9.0));
  float cp = cos(uRot.y); float sp = sin(uRot.y);
  ro.yz = vec2(cp * ro.y - sp * ro.z, sp * ro.y + cp * ro.z);
  rd.yz = vec2(cp * rd.y - sp * rd.z, sp * rd.y + cp * rd.z);
  vec3 wro = ro; vec3 wrd = rd;
  float cy = cos(uRot.x); float sy = sin(uRot.x);
  ro.xz = vec2(cy * ro.x - sy * ro.z, sy * ro.x + cy * ro.z);
  rd.xz = vec2(cy * rd.x - sy * rd.z, sy * rd.x + cy * rd.z);

  float best = 1e5; vec3 n = vec3(0.0); float mat = 0.0;
  vec4 h = cyl(ro, rd, -1.36, 1.36, 1.0);
  if (h.x > 0.0) { best = h.x; n = h.yzw; mat = 1.0; }
  h = cyl(ro, rd, 1.30, 1.43, 1.05);
  if (h.x > 0.0 && h.x < best) { best = h.x; n = h.yzw; mat = 2.0; }
  h = cyl(ro, rd, -1.43, -1.30, 1.05);
  if (h.x > 0.0 && h.x < best) { best = h.x; n = h.yzw; mat = 2.0; }
  h = cyl(ro, rd, 1.4, 1.74, 0.36);
  if (h.x > 0.0 && h.x < best) { best = h.x; n = h.yzw; mat = 3.0; }
  // Film leader: a thin sheet tangent to the body, gently curling.
  float len = 0.35 + 1.75 * uState.x;
  float t = (0.42 - ro.z) / rd.z;
  for (int i = 0; i < 3; i++) {
    float xx = ro.x + t * rd.x;
    float zz = 0.42 - 0.13 * max(xx - 0.9, 0.0) * max(xx - 0.9, 0.0);
    t = (zz - ro.z) / rd.z;
  }
  vec3 fp = ro + t * rd;
  float half1 = fp.x > 0.9 + len * 0.72 ? 0.42 : 1.12;
  float yOff = fp.x > 0.9 + len * 0.72 ? -0.70 : 0.0;
  if (t > 0.0 && t < best && fp.x > 0.8 && fp.x < 0.9 + len && abs(fp.y - yOff) < half1) {
    vec2 hole = vec2(fract(fp.x * 4.6) - 0.5, abs(abs(fp.y) - 0.96));
    if (!(abs(hole.x) < 0.24 && hole.y < 0.075)) {
      best = t; n = normalize(vec3(0.26 * max(fp.x - 0.9, 0.0), 0.0, 1.0)); mat = 4.0;
      if (dot(n, rd) > 0.0) n = -n;
    }
  }
  if (mat < 0.5) {
    // Soft contact shadow on an invisible table.
    float tp = (-1.5 - wro.y) / wrd.y;
    if (wrd.y < 0.0 && tp > 0.0) {
      vec2 s = (wro + tp * wrd).xz;
      return vec4(0.0, 0.0, 0.0, 0.62 * exp(-dot(s, s) * vec2(0.85).x) * step(0.0, uRot.y));
    }
    return vec4(0.0);
  }
  vec3 pos = ro + best * rd;
  // Normals back to world space for lighting, so highlights stay put while the can spins.
  vec3 wn = vec3(cy * n.x + sy * n.z, n.y, -sy * n.x + cy * n.z);
  vec3 r = reflect(wrd, wn);
  float fres = pow(1.0 - clamp(dot(-wrd, wn), 0.0, 1.0), 4.0);
  float diff = clamp(dot(wn, normalize(vec3(-0.55 + uLight.x, 0.5 + uLight.y, 0.75))), 0.0, 1.0);
  vec3 col;
  if (mat < 1.5) {
    if (abs(n.y) > 0.5) col = env(r);
    else {
      vec2 luv = vec2(fract(atan(n.x, n.z) / 6.2831853 + 0.5), 0.5 - pos.y / 2.72);
      vec3 lab = texture(uLabel, luv).rgb;
      col = lab * (0.16 + 0.95 * diff) + env(r) * (0.13 + 0.7 * fres);
    }
  } else if (mat < 2.5) {
    float rad = length(pos.xz);
    float brush = 0.93 + 0.07 * sin(rad * 160.0);
    col = env(normalize(r + vec3(0.0, 0.25, 0.0))) * 0.95 * brush + vec3(0.17, 0.165, 0.16) * (0.35 + diff);
    if (abs(n.y) > 0.5) col *= 0.75 + 0.25 * smoothstep(0.36, 0.7, rad);
  } else if (mat < 3.5) {
    float slot = abs(n.y) > 0.5 && abs(pos.x) < 0.07 ? 0.15 : 1.0;
    col = (vec3(0.035) + 0.11 * diff + env(r) * 0.28) * slot;
  } else {
    col = uTint * (0.18 + 0.5 * diff) + env(r) * (0.22 + 0.6 * fres);
  }
  return vec4(clamp(col * uState.y, 0.0, 1.0), 1.0);
}
void main() {
  vec2 f = FlutterFragCoord().xy;
  float k = min(uSize.x, uSize.y);
  vec4 s = vec4(0.0);
  for (int i = 0; i < 4; i++) {
    vec2 o = vec2(i == 0 || i == 3 ? -0.17 : 0.17, i < 2 ? -0.17 : 0.17);
    vec2 xy = (f + o - uSize * 0.5) / k * 2.0;
    vec4 c = shade(vec2(xy.x, -xy.y));
    s += vec4(c.rgb * c.a, c.a);
  }
  fragColor = s * 0.25;
}
