#version 460 core

// One pass of a gaussian blur whose strength changes per pixel row: full
// down to uFull, thinning out smoothly to nothing at uEnd. Run twice, across
// and down, for the blur under a bar. One blur, so no seams between strips.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;   // set by the engine: the input's size
uniform float uFull;  // row (physical px) where full strength ends
uniform float uEnd;   // row where the blur is gone
uniform float uSigma; // full strength, physical px
uniform vec2 uDir;    // (1, 0) across, (0, 1) down

uniform sampler2D uTexture;

out vec4 fragColor;

const int TAPS = 16;

void main() {
  vec2 p = FlutterFragCoord().xy;
  // Stays strong across the title, then melts away near the end.
  float t = pow(1.0 - smoothstep(uFull, uEnd, p.y), 0.6);
  float sigma = uSigma * t;
  vec2 uv = p / uSize;
  if (sigma < 0.35) {
    fragColor = texture(uTexture, uv);
    return;
  }
  // Taps reach 2.5 sigma either side; linear sampling fills between them.
  float step = 2.5 * sigma / float(TAPS);
  vec2 delta = uDir * step / uSize;
  float k = step / sigma;
  vec4 sum = texture(uTexture, uv);
  float total = 1.0;
  for (int i = 1; i <= TAPS; i++) {
    float x = float(i) * k;
    float w = exp(-0.5 * x * x);
    sum += w * (texture(uTexture, uv + delta * float(i)) +
                texture(uTexture, uv - delta * float(i)));
    total += 2.0 * w;
  }
  fragColor = sum / total;
}
