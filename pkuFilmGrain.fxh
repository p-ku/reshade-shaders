#pragma once

uniform float FgIntensity < ui_type = "slider";
ui_label = "Intensity";
ui_min = 0f;
ui_max = 1f;
ui_text = "Film Grain";
> = 0.1;

float3 applyFilmGrain(float3 color, float3 noise) {
  float3 grain_factor = FgIntensity * (-color * color + color);
  return color + grain_factor * noise;
}