#version 460 core

// Unsharp mask on brightness only, so edges get crisper without coloured
// fringes. Two guards keep poor scans from getting worse:
// - small differences (JPEG blocks, noise, screentone grain) are not boosted;
// - the result never goes past the darkest or lightest pixel around it, so
//   lines get steeper edges instead of a bright or dark halo. A halo would
//   also grow with the page when a small page is shown enlarged.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;     // the page's size in pixels
uniform float uAmount;  // how much of the edge difference is added back

uniform sampler2D uImage;

out vec4 fragColor;

float luma(vec3 c) {
  return dot(c, vec3(0.299, 0.587, 0.114));
}

// Samples past the page's edge read the edge pixel, so borders stay clean.
float at(vec2 uv) {
  vec2 half_texel = 0.5 / uSize;
  return luma(texture(uImage, clamp(uv, half_texel, 1.0 - half_texel)).rgb);
}

void main() {
  vec2 px = 1.0 / uSize;
  vec2 uv = FlutterFragCoord().xy * px;
  vec4 c = texture(uImage, uv);
  float l = luma(c.rgb);

  float e = at(uv + vec2(px.x, 0.0));
  float w = at(uv - vec2(px.x, 0.0));
  float s = at(uv + vec2(0.0, px.y));
  float n = at(uv - vec2(0.0, px.y));
  float se = at(uv + px);
  float nw = at(uv - px);
  float ne = at(uv + vec2(px.x, -px.y));
  float sw = at(uv + vec2(-px.x, px.y));

  // 3x3 gaussian: 1 2 1 / 2 4 2 / 1 2 1.
  float blur = (l * 4.0 + (e + w + s + n) * 2.0 + se + nw + ne + sw) / 16.0;
  float d = l - blur;
  d *= smoothstep(0.012, 0.04, abs(d));

  float lo = min(min(min(e, w), min(s, n)), min(min(se, nw), min(ne, sw)));
  float hi = max(max(max(e, w), max(s, n)), max(max(se, nw), max(ne, sw)));
  lo = min(lo, l);
  hi = max(hi, l);
  float sharpened = clamp(l + d * uAmount, lo, hi);

  // Colours are premultiplied: keep them within the pixel's alpha.
  fragColor = vec4(clamp(c.rgb + (sharpened - l), 0.0, c.a), c.a);
}
