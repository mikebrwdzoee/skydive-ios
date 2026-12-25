// Local image analysis for the optional practice screen. BGRA input, top-left origin.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#define ROYALE_FEATURE_COUNT 144
bool royale_sample(const uint8_t *pixels, int width, int height, int stride,
                   double cx, double cy, double span, uint8_t *result);
int royale_match(const uint8_t *sample, const uint8_t *bank, int count);
int royale_recognize(const uint8_t *pixels,int w,int h,int stride,double cx,double cy,
                     const uint8_t *center,const uint8_t *bank,int count);
int royale_meter(const uint8_t *pixels, int width, int height, int stride,
                 double left, double right, double y);
int royale_choice(const int32_t *costs, const int32_t *roles,
                  int elixir, int reserve, int intent);
