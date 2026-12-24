#include "pku.fxh"
#include "pkuDither.fxh"
#ifndef PERSPECTIVE_CORRECTION
#define PERSPECTIVE_CORRECTION 1
#endif
#if PERSPECTIVE_CORRECTION
#include "pkuPerspectiveCorrection.fxh"
#endif
#ifndef CHROMATIC_ABERRATION
#define CHROMATIC_ABERRATION 0
#endif
#if CHROMATIC_ABERRATION
#include "pkuChromaticAberration.fxh"
#endif
#ifndef VIGNETTE
#define VIGNETTE 0
#endif
#if VIGNETTE
#include "pkuVignette.fxh"
#endif
#ifndef FILM_GRAIN
#define FILM_GRAIN 0
#endif
#if FILM_GRAIN
#include "pkuFilmGrain.fxh"
#endif

#if CHROMATIC_ABERRATION
uint pcg(uint v) {
  uint state = v * 747796405u + 2891336453u;
  uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
  return (word >> 22u) ^ word;
}

float WhiteNoise1(float2 p, uint seed) {
  uint2 q = asuint(p);
  uint h = pcg(q.x ^ pcg(q.y ^ pcg(seed)));
  return float(h >> 8u) * (1.0 / 16777216.0);
}
#endif
#if FILM_GRAIN
uint3 pcg3d(uint3 v) {
  v = v * 1664525u + 1013904223u;

  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;

  v ^= v >> 16u;

  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;

  return v;
}

float3 WhiteNoise3(float2 p, uint seed) {
  uint3 q = pcg3d(uint3(asuint(p), seed));
  return float3(q >> 8u) * (1.0 / 16777216.0);
}
#endif
float3 PS_Effects(float4 pos : SV_Position, float2 uv : TEXCOORD0,
                  float2 viewCoord : TEXCOORD1)
    : SV_Target {
#if PERSPECTIVE_CORRECTION | CHROMATIC_ABERRATION | VIGNETTE
  float2 viewProp = normalize(BUFFER_SCREEN_SIZE);
  float radius = length(viewCoord);
#endif
  float fs = 0f;
#if PERSPECTIVE_CORRECTION
  float modRad =
      applyPerspectiveCorrection(pos.xy, radius / ZoomFactor, viewProp, fs);
  float2 viewCoordDistort = modRad * normalize(viewCoord) / viewProp;
  float2 uv_distort = 0.5f * viewCoordDistort + 0.5f;
#endif
#if CHROMATIC_ABERRATION
  float white_noise = 0.5;

  if (jitter) {
    white_noise = WhiteNoise1(pos.xy, framecount);
  }
#if PERSPECTIVE_CORRECTION
  float3 display = applyChromaticAberration(uv_distort, viewCoord, viewProp,
                                            radius, white_noise);
#else
  float3 display =
      applyChromaticAberration(uv, viewCoord, viewProp, radius, white_noise);
#endif

#elif PERSPECTIVE_CORRECTION
  float3 display = tex2D(BackBuffer, uv_distort).rgb;
#else
  float3 display = tex2Dfetch(BackBuffer, pos.xy).rgb;
#endif

#if VIGNETTE
  display = applyVignette(display, radius, fs);
#endif

#if FILM_GRAIN
  float3 film_noise = WhiteNoise3(pos.xy, framecount);
  display = applyFilmGrain(display, film_noise);
#endif

#if PERSPECTIVE_CORRECTION
#if TEST_GRID
  display = GridModeViewPass(display, viewCoordDistort * viewProp);
#endif
  display = applyBorder(display, viewCoordDistort);
#endif
  return applyDither(display, uint2(pos.xy));
}
technique pkuFX {
#if LIVE_LUT
  pass {
    VertexShader = pku_VS; // the included fullscreen‐quad VS
    PixelShader = PS_Texture_Gen;
    RenderTarget = PCTex; // render into texTarget
  }
#endif
  pass {
    VertexShader = pku_VS;
    PixelShader = PS_Effects;
  }
}