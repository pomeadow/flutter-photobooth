#version 460 core
#include <flutter/runtime_effect.glsl>

// Recolours a photo with a level-12 HaldCLUT (1728x1728, 144 steps per
// colour). Drawn 1:1, one output pixel per photo pixel.

precision highp float;

uniform vec2 uSize;
uniform float uIntensity; // 0 = unchanged, 1 = the full look
uniform float uGrain; // typical speck, 0-255; 0 = none
uniform float uSeed; // another number, another grain pattern
uniform sampler2D uTexture;
uniform sampler2D uLut;

out vec4 fragColor;

const float kSteps = 144.0;
const float kPerRow = 12.0; // green steps side by side in one LUT row
const float kLutSize = 1728.0;

// A HaldCLUT is one long run of pixels: red changes fastest, then green, then
// blue. So a LUT row holds 12 green steps, and 12 rows hold one blue step.
vec3 entry(vec3 c) {
  float row = floor((c.g + 0.5) / kPerRow);
  float col = c.g - row * kPerRow;
  vec2 p = vec2(c.r + col * kSteps, row + c.b * kPerRow);
  return texture(uLut, (p + 0.5) / kLutSize).rgb;
}

// Blends the 8 nearest entries by hand: green and blue neighbours are not
// next to each other in the image, so texture filtering can't do it.
vec3 lookUp(vec3 color) {
  vec3 at = clamp(color, 0.0, 1.0) * (kSteps - 1.0);
  vec3 lo = floor(at);
  vec3 hi = min(lo + 1.0, kSteps - 1.0);
  vec3 f = at - lo;
  vec3 b0 = mix(
      mix(entry(lo), entry(vec3(hi.r, lo.g, lo.b)), f.r),
      mix(entry(vec3(lo.r, hi.g, lo.b)), entry(vec3(hi.r, hi.g, lo.b)), f.r),
      f.g);
  vec3 b1 = mix(
      mix(entry(vec3(lo.r, lo.g, hi.b)), entry(vec3(hi.r, lo.g, hi.b)), f.r),
      mix(entry(vec3(lo.r, hi.g, hi.b)), entry(hi), f.r),
      f.g);
  return mix(b0, b1, f.b);
}

// Even noise, 0-1, for a whole-numbered cell (Dave Hoskins' hash12).
float noise(vec2 cell) {
  vec3 p = fract(vec3(cell.xyx) * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

// Fine film grain: one speck per print pixel (kGrainsAcross over the photo's
// width, so every size looks alike), strongest in the mid-tones and faint on
// white clothes.
const float kGrainsAcross = 516.0;

vec3 grain(vec3 rgb, vec2 uv) {
  vec2 cell = floor(uv * vec2(1.0, uSize.y / uSize.x) * kGrainsAcross);
  cell += uSeed * 37.0;
  // Three even noises added up: roughly a bell curve, spread 0.5.
  float n = noise(cell) + noise(cell + 1031.0) + noise(cell + 2063.0) - 1.5;
  float v = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
  float weight = 0.25 + 1.5 * sqrt(max(0.0, v * (1.0 - v)));
  if (v > 0.75) weight *= max(0.3, 1.0 - (v - 0.75) * 2.8);
  return clamp(rgb + n * 2.0 * uGrain / 255.0 * weight, 0.0, 1.0);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = texture(uTexture, uv);
  vec3 rgb = src.a > 0.0 ? src.rgb / src.a : vec3(0.0);
  vec3 graded = mix(rgb, lookUp(rgb), uIntensity);
  if (uGrain > 0.0) graded = grain(graded, uv);
  fragColor = vec4(graded * src.a, src.a);
}
