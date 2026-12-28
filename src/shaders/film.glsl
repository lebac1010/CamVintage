// Shared film emulation. 32 floats, declared right after uSize in every shader.
uniform vec4 uFilm;   // strength, character, warmth, mono
uniform vec3 uMr;
uniform vec3 uMg;
uniform vec3 uMb;
uniform vec3 uLift;
uniform vec3 uGamma;
uniform vec3 uGain;
uniform vec3 uFSh;
uniform vec3 uFHi;
uniform vec4 uFilm2;  // contrast, saturation, grain, halation

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec3 scurve(vec3 c, float k) { return mix(c, c * c * (3.0 - 2.0 * c), k); }

vec3 applyFilm(vec3 c) {
  vec3 o = vec3(dot(uMr, c), dot(uMg, c), dot(uMb, c));
  float l = luma(o);
  o = mix(vec3(l), o, uFilm2.y);
  o = mix(o, vec3(l), uFilm.w);
  o = pow(clamp(o, 0.0001, 1.0), uGamma);
  o = scurve(o, uFilm2.x + uFilm.y * 0.55);
  o = uLift + o * (uGain - uLift);
  l = luma(o);
  o += uFSh * (1.0 - smoothstep(0.0, 0.6, l)) + uFHi * smoothstep(0.35, 1.0, l);
  o += vec3(0.07, 0.012, -0.07) * uFilm.z * (0.3 + 0.7 * l);
  return mix(c, clamp(o, 0.0, 1.0), uFilm.x);
}
