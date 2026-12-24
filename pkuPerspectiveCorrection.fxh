#pragma once

#ifndef LIVE_LUT
#define LIVE_LUT 1
#endif
#ifndef TEST_GRID
#define TEST_GRID 0
#endif
#ifndef LUT_SIZE
#define LUT_SIZE 128
#endif

uniform float ScreenDistance < ui_type = "slider";
ui_label = "Distance";
ui_tooltip = "Physical distance from screen. Units for screen distance and "
             "screen diagonal should match.";
ui_step = 1f;
ui_min = 1f;
ui_max = 200f;
ui_category = "Perspective Correction";
> = 22f;

uniform float ScreenDiagonal < ui_type = "slider";
ui_label = "Diagonal";
ui_tooltip = "Physical length of screen diagonal. Units for screen distance "
             "and screen diagonal should match.";
ui_step = 1f;
ui_min = 1f;
ui_max = 200f;
ui_category = "Perspective Correction";
> = 27f;

uniform uint GameFov < ui_type = "slider";
ui_units = "°";
ui_label = "FOV";
ui_tooltip = "Should match in-game FOV value.";
ui_min = 1u;
ui_max = 160u;
ui_category = "Perspective Correction";
> = 75u;

uniform uint FovType < ui_type = "combo";
ui_label = "FOV Type";
ui_tooltip = "How field of view is measured.";
ui_items = "horizontal\0"
           "vertical\0"
           "diagonal\0";
ui_category = "Perspective Correction";
> = 0f;

uniform float ZoomFactor < ui_type = "slider";
ui_label = "Zoom";
ui_tooltip = "Zooms entire window to compensate for the border.";
ui_min = 0.5;
ui_max = 2f;
ui_category = "Perspective Correction";
> = 1f;

uniform uint Steps < ui_type = "slider";
ui_label = "Steps";
ui_tooltip = "Number of iterations used by the numerical solver.";
ui_min = 1u;
ui_max = 16u;
ui_category = "Perspective Correction";
> = 4u;

#if TEST_GRID
uniform uint GridSize < ui_type = "slider";
ui_text = "Calibration Grid";
ui_category = "Perspective Correction";
ui_label = "Size";
ui_tooltip = "Adjust calibration grid size.";
ui_min = 2;
ui_max = 32;
ui_category = "Perspective Correction";
> = 16;

uniform uint GridThickness < ui_type = "slider";
ui_category = "Perspective Correction";
ui_units = " pixels";
ui_label = "Thickness";
ui_tooltip = "Adjust calibration grid bar width in pixels.";
ui_min = 2;
ui_max = 16;
> = 4;

uniform float BackgroundDim < ui_type = "slider";
ui_category = "Perspective Correction";
ui_label = "Background dimming";
ui_tooltip = "Choose the calibration background dimming.";
ui_min = 0f;
ui_max = 1f;
ui_step = 0.01;
> = 0.5;
#endif

texture2D PCTex < pooled = true;
> {
  Width = LUT_SIZE;
  Height = LUT_SIZE;
  Format = R32F;
};

sampler2D PCSamp { Texture = PCTex; };

float cot(float x) { return cos(x) / sin(x); }

float fastRadians(float degrees) { return degrees * 0.008726646; }

float getPhysicalDimension(float2 aspect_ratio) {
  float value;
  if (FovType < 2) {
    // float factor = ScreenDiagonal / sqrt(dot(aspect_ratio, aspect_ratio));
    // sopt: within budget, cost 56 -> 36, dxbc 5 -> 5
    float factor = ScreenDiagonal * rsqrt(dot(aspect_ratio, aspect_ratio));
    float2 dims = factor * aspect_ratio;
    if (FovType == 0) {
      value = dims.x;
    } else if (FovType == 1) {
      value = dims.y;
    }
  } else {
    value = ScreenDiagonal;
  }
  return value;
}
///* Linear pixel step function for anti-aliasing by Jakub Max Fober.
//   This algorithm is part of scientific paper:
//  � arXiv:2010.04077 [cs.GR] (2020) */
float aastep(float grad) {
  // Differential vector
  float2 Del = float2(ddx(grad), ddy(grad));
  // Gradient normalization to pixel size, centered at the step edge
  return saturate(mad(rsqrt(dot(Del, Del)), grad, 0.5)); // half-pixel offset
}

// Border mask shader
float GetBorderMask(float2 borderCoord) {
  // Get coordinates for each corner
  borderCoord = abs(borderCoord);

  return aastep(max(borderCoord.x, borderCoord.y) - 1f);
}

//  The vector field:  dk/dr = f(k, r)
float3 field(float3 k, float r, float fa, float fs) {
  float x = k.x, y = k.y, s = k.z;
  float q = fa - y;
  float A = fs * x - s * q;
  float B = s * x + fs * q;
  float C = sqrt(A * A + B * B);
  float dxdr = q * q * B / (fa * (B * q + x * A));    // dx/dr
  float dydr = q * q * A / (fa * (B * q + x * A));    // dy/dr
  float dsdr = q * q * C / (fa * B * q + fa * x * A); // ds/dr
  return float3(dxdr, dydr, dsdr);
}

//  A simple in‐shader RK4
float3 integrateRK4(float radius, float2 aspect_ratio, float fa, float fs) {
  float h = radius / Steps;
  float r = 0f;
  float3 k = float3(0f, 0f, 0f);

  for (int i = 0; i < Steps; i++) {
    float3 k1 = field(k, r, fa, fs);
    float3 k2 = field(k + 0.5 * h * k1, r + 0.5 * h, fa, fs);
    float3 k3 = field(k + 0.5 * h * k2, r + 0.5 * h, fa, fs);
    float3 k4 = field(k + h * k3, r + h, fa, fs);

    k += (h / 6f) * (k1 + 2f * k2 + 2f * k3 + k4);
    r += h;
  }
  return k;
}
float getOmega(float2 viewProp) {
  if (FovType == 0)
    return viewProp.x;
  else if (FovType == 1)
    return viewProp.y;
  else
    return 1f;
}

float getFs(float omega) {
  return omega * (ZoomFactor * cot(fastRadians(float(GameFov))));
}
float getFa(float omega, float2 viewProp) {
  float dim = getPhysicalDimension(viewProp);
  float realHalfRads = atan(0.5 * dim / ScreenDistance);
  return omega * cot(realHalfRads);
}
float calculateCorrection(float radius, float2 viewProp, float omega,
                          float fs) {
  float fa = getFa(omega, viewProp);
  float3 k = integrateRK4(radius, viewProp, fa, fs);
  return k.z;
}
float applyPerspectiveCorrection(float2 pos, float radius, float2 viewProp,
                                 out float fs) {
  float omega = getOmega(viewProp);
  fs = omega * (ZoomFactor * cot(fastRadians(float(GameFov))));
  float total_pixels = LUT_SIZE * LUT_SIZE;
  float pixel_index = radius * (total_pixels - 1f);
  float row = floor(pixel_index / LUT_SIZE);
  float column = pixel_index - (row * LUT_SIZE);
  float u = (column + 0.5) / LUT_SIZE;
  float v = (row + 0.5) / LUT_SIZE;
  return tex2D(PCSamp, float2(u, v)).r;
}

#if TEST_GRID
float3 GridModeViewPass(float3 color, float2 viewCoord) {
  // Dim calibration background
  color = saturate(color * (1f - BackgroundDim));
  // Get coordinates pixel size
  float2 delX = float2(ddx(viewCoord.x), ddy(viewCoord.x));
  float2 delY = float2(ddx(viewCoord.y), ddy(viewCoord.y));
  // Scale coordinates to grid size and center
  viewCoord = frac(viewCoord * GridSize) - 0.5;

  /* Scale coordinates to pixel size for anti-aliasing of grid
     using anti-aliasing step function from research paper
     arXiv:2010.04077 [cs.GR] (2020) */
  viewCoord *= float2(rsqrt(dot(delX, delX)), rsqrt(dot(delY, delY))) /
               GridSize; // pixel density
  // Set grid with
  viewCoord = saturate(GridThickness * 0.5 - abs(viewCoord)); // clamp values
  // Apply calibration grid colors
  float2 complement = 1f - viewCoord;
  color = lerp(float3(1f, 1f, 0f), color, complement.x * complement.y);
  if (complement.x * complement.y < 0f) {
    return float3(1f, 0f, 0f);
  }
  return color; // background picture with grid superimposed over it
}
#endif
float3 applyBorder(float3 color, float2 viewCoordDistort) {
  // Outside border mask with anti-aliasing
  float2 absDistort = abs(viewCoordDistort);

  //   float borderMask = GetBorderMask(viewCoordDistort);
  // return lerp(color, float3(0f, 0f, 0f), borderMask);
  // sopt: within budget, cost 24 -> 15, tail 24 -> 12, dxbc 4 -> 4
  return mad(-color, GetBorderMask(viewCoordDistort), color);
}

#if __RENDERER__ >= 0xa000 // sopt: pixel shader math to the vertex shader
                           // sopt_VS_PS_Texture_Gen (1 flat (uniforms only);
                           // calls F__pku_VS of pku.fxh:6)
void sopt_VS_PS_Texture_Gen(in uint id : SV_VertexID,
                            out float4 pos : SV_Position,
                            out float2 uv : TEXCOORD,
                            out float2 viewCoord : TEXCOORD1,
                            nointerpolation out float4 sopt_f0 : TEXCOORD2) {
  pku_VS(id, pos, uv, viewCoord);
  sopt_f0 = 0.0;
  sopt_f0.x = ZoomFactor * (cos(float(GameFov) * 0.008726646) /
                            sin(float(GameFov) * 0.008726646));
}

float PS_Texture_Gen(float4 pos : SV_POSITION, float2 uv : TEXCOORD,
                     nointerpolation float4 sopt_f0 : TEXCOORD2)
#else
float PS_Texture_Gen(float4 pos : SV_POSITION, float2 uv : TEXCOORD)
#endif
    : SV_Target {
  float2 viewProp = normalize(BUFFER_SCREEN_SIZE);
#if __RENDERER__ < 0xa000
  float radius = (pos.y + pos.x / (LUT_SIZE - 1f)) / LUT_SIZE;
#else
  float radius = (-0.5f + pos.y + pos.x / (LUT_SIZE - 1f)) / LUT_SIZE;
#endif
  float omega = getOmega(viewProp);
#if __RENDERER__ >= 0xa000 && !LIVE_LUT && !__RESHADE_PERFORMANCE_MODE__
  // sopt: pixel shader math to the
  // vertex shader
  // sopt_VS_PS_Texture_Gen (1 flat
  // (uniforms only); calls F__pku_VS
  // of pku.fxh:6)
  float fs = omega * sopt_f0.x;
#else
  float fs = getFs(omega);
#endif
  return calculateCorrection(radius, viewProp, omega, fs);
}

#if !LIVE_LUT
technique CreateCorrectionLUT {
  pass {
#if __RENDERER__ >= 0xa000 // sopt: pixel shader math to the vertex shader
                           // sopt_VS_PS_Texture_Gen (1 flat (uniforms only);
                           // calls F__pku_VS of pku.fxh:6)
    VertexShader = sopt_VS_PS_Texture_Gen; // the included fullscreen‐quad VS
#else
    VertexShader = pku_VS; // the included fullscreen‐quad VS
#endif
    PixelShader = PS_Texture_Gen;
    RenderTarget = PCTex; // render into texTarget
  }
}
#endif
