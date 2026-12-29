#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 uSize;
#include "film.glsl"
uniform vec2 uFrame;   // source pixel size after quarter turns
uniform vec4 uCrop;    // x, y, w, h
uniform vec4 uGeo;     // straighten(rad), skewX, skewY, flip
uniform vec2 uMisc;    // quarter turns, time
uniform vec4 uB1;      // exposure, contrast, highlights, shadows
uniform vec4 uB2;      // temp, tint, saturation, skin
uniform vec4 uB3;      // fade, vignette, grain, sharpen
uniform vec4 uB4;      // clarity, halation, shadow tint, highlight tint
uniform vec3 uShTint;
uniform vec3 uHiTint;
uniform vec3 uHslR;
uniform vec3 uHslO;
uniform vec3 uHslY;
uniform vec3 uHslG;
uniform vec3 uHslB;
uniform vec3 uHslP;
uniform vec4 uFx;      // type, amount, seed, speed
uniform vec4 uLeak;    // type, amount, seed, hue
uniform vec4 uDust;    // dust, scratches, burn, grain size
uniform sampler2D uImg;
uniform sampler2D uBlur;
uniform sampler2D uMask;
out vec4 fragColor;

vec2 srcUv(vec2 p) {
  vec2 q = uCrop.xy + p * uCrop.zw - 0.5;
  float w = 1.0 + uGeo.y * q.x + uGeo.z * q.y;
  q = q / w * (1.0 - 0.5 * (abs(uGeo.y) + abs(uGeo.z)));
  float s = sin(uGeo.x);
  float c = cos(uGeo.x);
  float asp = max(uFrame.x / uFrame.y, uFrame.y / uFrame.x);
  vec2 v = q * uFrame / (c + abs(s) * asp);
  v = vec2(c * v.x + s * v.y, -s * v.x + c * v.y);
  q = v / uFrame;
  q.x *= uGeo.w;
  if (uMisc.x > 2.5) q = vec2(-q.y, q.x);
  else if (uMisc.x > 1.5) q = -q;
  else if (uMisc.x > 0.5) q = vec2(q.y, -q.x);
  return clamp(q + 0.5, 0.001, 0.999);
}
vec3 rgb2hsv(vec3 c) {
  vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
  vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
  vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
  float d = q.x - min(q.w, q.y);
  return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-5)), d / (q.x + 1e-5), q.x);
}
vec3 hsv2rgb(vec3 c) {
  vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
  return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
vec3 band(float h, float center, float width, vec3 v) {
  float d = abs(fract(h - center + 0.5) - 0.5);
  return v * (1.0 - smoothstep(width * 0.35, width, d));
}
vec3 leakColor(float t, float hue) {
  vec3 a = mix(vec3(1.0, 0.16, 0.03), vec3(1.0, 0.72, 0.25), t);
  vec3 b = mix(vec3(0.9, 0.08, 0.38), vec3(0.35, 0.6, 1.0), t);
  return mix(a, b, hue);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;
  float aspect = uSize.x / uSize.y;
  vec2 q = p;
  float type = uFx.x;
  float amt = uFx.y;
  float shift = 0.0;

  if (type > 0.5 && type < 1.5) {          // VHS
    float line = floor(p.y * 240.0);
    q.x += (hash(vec2(line, floor(uMisc.y * 12.0) + uFx.z)) - 0.5) * 0.012 * amt;
    q.x += smoothstep(0.93, 1.0, p.y) * sin(p.y * 90.0 + uMisc.y * 7.0) * 0.05 * amt;
    shift = 0.006 * amt;
  } else if (type > 1.5 && type < 2.5) {   // chroma
    shift = 0.022 * amt * length(p - 0.5) * 1.6;
  } else if (type > 2.5 && type < 3.5) {   // glitch
    float t = floor(uMisc.y * 5.0) + uFx.z * 17.0;
    float b = hash(vec2(floor(p.y * (7.0 + 9.0 * hash(vec2(t, 3.0)))), t));
    q.x += step(0.62, b) * (b - 0.8) * 0.5 * amt;
    shift = 0.018 * amt * step(0.5, b);
  } else if (type > 3.5 && type < 4.5) {   // kaleido
    vec2 k = (p - 0.5) * vec2(aspect, 1.0);
    float n = 3.0 + floor(uFx.z * 6.0);
    float seg = 3.14159265 / n;
    float a = atan(k.y, k.x) + 1.5707963;
    a = abs(mod(a, 2.0 * seg) - seg);
    vec2 kk = vec2(sin(a), cos(a)) * length(k) * (1.6 - amt) / vec2(aspect, 1.0) + 0.5; // More of it: the mirrors come closer.
    q = mix(p, kk, step(0.02, amt));
  }
  float tick = floor(uMisc.y * 18.0) + uFx.z * 23.0;
  if (type > 6.5 && type < 7.5) {          // 8 mm camera: the gate never holds the film quite still
    q += (vec2(hash(vec2(tick, 1.0)), hash(vec2(tick, 2.0))) - 0.5) * vec2(0.006, 0.012) * amt;
  } else if (type > 7.5) {                 // failed scan: the carriage slipped
    float strip = floor(p.y * 14.0 + noise(vec2(uFx.z * 40.0, p.y * 5.0)) * 3.0);
    float slip = hash(vec2(strip, floor(uFx.z * 60.0)));
    q.x += step(0.72, slip) * (slip - 0.86) * 0.35 * amt;
    shift = 0.006 * amt * step(0.55, slip);
  }
  q = abs(1.0 - abs(1.0 - q));             // mirror at the edges

  vec2 uv = srcUv(q);
  vec3 c = texture(uImg, uv).rgb;
  if (shift > 0.0) {
    vec2 d = type > 1.5 && type < 2.5 ? normalize(p - 0.5 + 1e-4) * shift : vec2(shift, 0.0);
    c.r = texture(uImg, srcUv(q + d)).r;
    c.b = texture(uImg, srcUv(q - d)).b;
  }
  if (type > 4.5 && type < 5.5) {          // double exposure
    vec3 d2 = texture(uImg, srcUv(vec2(1.0 - q.x, q.y * 0.8 + 0.1))).rgb;
    c = mix(c, 1.0 - (1.0 - c) * (1.0 - d2 * 0.75), amt);
  } else if (type > 5.5 && type < 6.5) {   // trichrome: three exposures drifting apart
    float o = 0.035 * amt;
    c.r = texture(uImg, srcUv(clamp(q + vec2(o, o * 0.4), 0.0, 1.0))).r;
    c.b = texture(uImg, srcUv(clamp(q - vec2(o, -o * 0.6), 0.0, 1.0))).b;
  }
  vec3 bl = texture(uBlur, uv).rgb;

  // Detail
  if (uB3.w > 0.001) {
    vec2 px = max(uFrame.x, uFrame.y) / 2400.0 / uFrame; // The same share of the picture at every size, so the print is as crisp as the preview.
    if (mod(uMisc.x, 2.0) > 0.5) px = px.yx; // The frame is measured after the turn, the source before it.
    vec3 n = texture(uImg, uv + vec2(px.x, 0.0)).rgb + texture(uImg, uv - vec2(px.x, 0.0)).rgb
           + texture(uImg, uv + vec2(0.0, px.y)).rgb + texture(uImg, uv - vec2(0.0, px.y)).rgb;
    c += (c - n * 0.25) * uB3.w * 2.2;
  }
  float lb = luma(bl);
  c += (luma(c) - lb) * uB4.x * 0.9 * (1.0 - pow(abs(2.0 * lb - 1.0), 3.0));

  // Light
  vec3 lin = pow(max(c, 0.0), vec3(2.2)) * exp2(uB1.x * 2.0);
  vec4 mk = texture(uMask, uv);
  lin *= exp2((mk.r - mk.g) * 1.6);
  lin = mix(lin, 1.0 - exp(-lin * 1.35), smoothstep(0.55, 1.4, luma(lin)));
  c = pow(max(lin, 0.0), vec3(1.0 / 2.2));
  float lz = mix(luma(c), lb, 0.5);
  c += uB1.w * 0.42 * (1.0 - smoothstep(0.0, 0.55, lz)) * (c * 1.4 + 0.06);
  c += uB1.z * 0.34 * smoothstep(0.42, 1.0, lz) * mix(c, 1.0 - c, step(0.0, uB1.z) * 0.5);
  c = clamp(c, 0.0, 1.0);
  c = uB1.y > 0.0 ? scurve(c, uB1.y * 1.1) : mix(vec3(0.5), c, 1.0 + uB1.y * 0.55);

  // Colour
  c *= vec3(1.0 + 0.22 * uB2.x + 0.08 * uB2.y, 1.0 - 0.13 * uB2.y, 1.0 - 0.22 * uB2.x + 0.08 * uB2.y);
  c = clamp(c, 0.0, 1.0);
  vec3 h = rgb2hsv(c);
  vec3 adj = band(h.x, 0.0, 0.07, uHslR) + band(h.x, 0.083, 0.07, uHslO) + band(h.x, 0.167, 0.08, uHslY)
           + band(h.x, 0.34, 0.14, uHslG) + band(h.x, 0.6, 0.15, uHslB) + band(h.x, 0.82, 0.12, uHslP);
  adj *= smoothstep(0.02, 0.15, h.y);
  float skin = (1.0 - smoothstep(0.03, 0.09, abs(h.x - 0.065))) * smoothstep(0.08, 0.2, h.y);
  h.x = fract(h.x + adj.x * 0.09 - uB2.w * 0.03 * skin + 1.0);
  h.y = clamp(h.y * (1.0 + adj.y) * (1.0 - 0.18 * abs(uB2.w) * skin), 0.0, 1.0);
  h.z = clamp(h.z * (1.0 + adj.z * 0.5), 0.0, 1.0);
  c = hsv2rgb(h);
  c = mix(vec3(luma(c)), c, 1.0 + uB2.z);
  c = clamp(c, 0.0, 1.0);

  // Film
  c = applyFilm(c);
  float hal = uB4.y + uFilm2.w * uFilm.x;
  c += vec3(1.0, 0.27, 0.09) * smoothstep(0.55, 1.0, lb) * hal * 0.6 * (1.0 - c);

  // Toning
  float l = luma(c);
  c = mix(c, c * (0.55 + uShTint), uB4.z * 0.75 * (1.0 - smoothstep(0.0, 0.62, l)));
  c = mix(c, 1.0 - (1.0 - c) * (1.0 - uHiTint * 0.35), uB4.w * smoothstep(0.38, 1.0, l));
  c = mix(c, c * 0.72 + 0.16, uB3.x);

  // Lens and overlays. Everything is sized relative to the frame, so export equals preview.
  vec2 e = (p - 0.5) * vec2(min(aspect, 1.6), min(1.0 / aspect, 1.6));
  c *= 1.0 - uB3.y * smoothstep(0.12, 0.95, length(e) * 1.25);
  vec2 g = p * vec2(aspect, 1.0) / min(aspect, 1.0);

  if (uLeak.x > 0.5) {
    float n = noise(g * 1.7 + uLeak.z * 31.0) * 0.6 + noise(g * 4.1 - uLeak.z * 9.0) * 0.25;
    float m = 0.0;
    if (uLeak.x < 1.5) m = smoothstep(0.62, 0.0, p.x + n * 0.35);
    else if (uLeak.x < 2.5) m = smoothstep(0.85, 0.05, length((p - vec2(1.0, 0.0)) * vec2(1.0, 0.8)) + n * 0.4);
    else if (uLeak.x < 3.5) m = smoothstep(0.24, 0.0, abs(p.y - 0.28 - 0.25 * uLeak.z + (n - 0.4) * 0.3));
    else if (uLeak.x < 4.5) m = smoothstep(0.1, 0.0, abs(p.x + p.y * 0.35 - 0.75 + n * 0.06)) * 0.9;
    else {
      vec2 fp = (p - vec2(0.74 - 0.4 * abs(sin((uLeak.z - 0.4) * 9.0)), 0.22 + 0.2 * abs(sin((uLeak.z - 0.4) * 15.0)))) * vec2(aspect, 1.0);
      float r = length(fp);
      m = 0.55 * exp(-r * 5.0) + 0.3 * smoothstep(0.012, 0.0, abs(r - 0.27)) + 0.35 * exp(-abs(fp.y) * 60.0) * exp(-abs(fp.x) * 2.2);
    }
    m = clamp(m, 0.0, 1.0);
    vec3 lc = uLeak.x > 3.5 && uLeak.x < 4.5
        ? hsv2rgb(vec3(fract((p.x + p.y * 0.35) * 5.0), 0.65, 1.0)) : leakColor(m, uLeak.w);
    c = 1.0 - (1.0 - c) * (1.0 - lc * m * uLeak.y);
  }
  if (uDust.x > 0.001) {
    vec2 cell = floor(g * 26.0);
    vec2 f = fract(g * 26.0) - 0.5;
    float r = hash(cell + 7.7);
    vec2 o = vec2(hash(cell + 1.3), hash(cell + 5.1)) - 0.5;
    float a = r * 40.0;
    vec2 d = f - o * 0.7;
    d = vec2(cos(a) * d.x + sin(a) * d.y, (cos(a) * d.y - sin(a) * d.x) * (1.0 + 4.0 * hash(cell + 9.0)));
    c += step(1.0 - uDust.x * 0.22, r) * smoothstep(0.09, 0.03, length(d)) * 0.75;
  }
  if (uDust.y > 0.001) {
    float col = floor(g.x * 90.0);
    float on = step(1.0 - uDust.y * 0.09, hash(vec2(col, 2.0)));
    float wob = noise(vec2(p.y * 3.0, col)) - 0.5;
    float ln = smoothstep(0.10, 0.02, abs(fract(g.x * 90.0) - 0.5 + wob * 0.5));
    c += on * ln * step(0.35, noise(vec2(p.y * 6.0, col * 3.0))) * 0.5;
  }
  if (uDust.z > 0.001) {
    float ed = min(min(p.x, 1.0 - p.x) * min(aspect, 1.0), min(p.y, 1.0 - p.y));
    float b = smoothstep(0.0, 0.16 * uDust.z, ed - 0.07 * uDust.z * noise(g * 7.0));
    c = mix(vec3(0.10, 0.035, 0.015), c, b);
  }
  float gr = uB3.z + uFilm2.z * uFilm.x;
  if (gr > 0.001) {
    vec2 gp = g * 620.0 / (0.55 + uDust.w);
    float n = noise(gp) + noise(gp * 1.9 + 41.0) - 1.0;
    float gl = luma(c);
    c += n * gr * 0.26 * (1.0 - 0.65 * abs(2.0 * gl - 1.0));
  }
  if (type > 0.5 && type < 1.5) {
    c *= 1.0 - 0.16 * amt * (0.5 + 0.5 * sin(p.y * 1500.0));
    c = mix(c, c * vec3(0.92, 1.02, 1.08) + 0.03, amt);
  }
  if (type > 6.5 && type < 7.5) {
    float hair = floor(p.x * 60.0);
    float on = step(0.965, hash(vec2(hair, floor(tick / 3.0))));
    c += on * smoothstep(0.08, 0.0, abs(fract(p.x * 60.0) - 0.5)) * 0.45 * amt;
    float speck = smoothstep(0.012, 0.006, length((p - vec2(hash(vec2(tick, 5.0)), hash(vec2(tick, 6.0)))) * vec2(aspect, 1.0)));
    c = mix(c, vec3(0.04), speck * amt * step(0.55, hash(vec2(tick, 8.0))));
    c *= 1.0 + (hash(vec2(tick, 3.0)) - 0.5) * 0.16 * amt;
    c *= mix(1.0, 1.0 - 0.75 * smoothstep(0.42, 0.78, length((p - 0.5) * vec2(1.0, 1.0))), amt);
    c = mix(c, c * vec3(1.06, 1.0, 0.88) + vec3(0.02, 0.01, 0.0), amt);
  } else if (type > 7.5) {
    float row = floor(p.y * 220.0);
    float line = step(0.93, hash(vec2(row, floor(uFx.z * 90.0))));
    vec3 ink = 0.5 + 0.5 * cos(6.2831 * (hash(vec2(row, 4.0)) + vec3(0.0, 0.33, 0.67)));
    c = mix(c, ink, line * 0.55 * amt * step(0.3, noise(vec2(p.x * 7.0, row))));
    float cut = 0.80 + 0.12 * uFx.z;
    c = mix(c, mix(vec3(luma(c)), vec3(0.1, 0.9, 0.8), 0.35), step(cut, p.y) * 0.8 * amt);
  }
  fragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
}
