#pragma once

#if BUFFER_COLOR_SPACE <= 2 // 8-bit quantization
#define QUANTIZATION_LEVEL 255u
#else // 10-bit quantization
#define QUANTIZATION_LEVEL 1023u
#endif

#define TEX_SIZE 64u
uniform uint framecount < source = "framecount";
> ;

texture2D Dither_Noise_Tex < source = "pkuBlueNoise.png";
pooled = true;
> {
  Format = RGBA8;
  Width = TEX_SIZE;
  Height = TEX_SIZE;
};

sampler Noise_Sampler {
  Texture = Dither_Noise_Tex;
  AddressU = REPEAT;
  AddressV = REPEAT;
};

float3 fastSign(float3 x) {
  return mad(saturate(mad(x, 1e+38, 0.5)), 2.0, -1.0);
}

float fastSign(float x) { return mad(saturate(mad(x, 1e+38, 0.5)), 2.0, -1.0); }

float3 triangle(float3 noise) {
  return fastSign(noise) * (1.0 - sqrt(1.0 - abs(noise)));
}

float triangle(float noise) {
  return fastSign(noise) * (1.0 - sqrt(1.0 - abs(noise)));
}

float3 applyDither(float3 color, uint2 pixelPos) {
  uint2 dip = (framecount * uint2(43, 17) + pixelPos) % TEX_SIZE;
  float3 noise = triangle(tex2Dfetch(Noise_Sampler, dip).rgb * 2f - 1f);
  return color + (noise + 0.5) / QUANTIZATION_LEVEL;
}