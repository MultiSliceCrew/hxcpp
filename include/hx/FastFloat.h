#ifndef HX_FAST_FLOAT_H
#define HX_FAST_FLOAT_H

#include <stddef.h>
#include <string.h>
#include <math.h>

#if defined(__ARM_NEON) && (defined(__aarch64__) || defined(_M_ARM64))
#include <arm_neon.h>
#define HXF_NEON64 1
#elif defined(__SSE2__) || defined(_M_X64) || (defined(_M_IX86_FP) && _M_IX86_FP >= 2)
#include <emmintrin.h>
#define HXF_SSE2 1
#endif

#if defined(_MSC_VER)
#define HXF_RESTRICT __restrict
#else
#define HXF_RESTRICT __restrict__
#endif

static inline void hxf_to_f32(float *HXF_RESTRICT dst, const double *HXF_RESTRICT src, size_t count)
{
   size_t i = 0;
#if defined(HXF_NEON64)
   for (; i + 4 <= count; i += 4)
   {
      float32x2_t low = vcvt_f32_f64(vld1q_f64(src + i));
      vst1q_f32(dst + i, vcvt_high_f32_f64(low, vld1q_f64(src + i + 2)));
   }
#elif defined(HXF_SSE2)
   for (; i + 4 <= count; i += 4)
   {
      __m128 low = _mm_cvtpd_ps(_mm_loadu_pd(src + i));
      __m128 high = _mm_cvtpd_ps(_mm_loadu_pd(src + i + 2));
      _mm_storeu_ps(dst + i, _mm_movelh_ps(low, high));
   }
#endif
   for (; i < count; i++) dst[i] = (float)src[i];
}

static inline void hxf_to_f64(double *HXF_RESTRICT dst, const float *HXF_RESTRICT src, size_t count)
{
   for (size_t i = 0; i < count; i++) dst[i] = (double)src[i];
}

static inline void hxf_fill(float *dst, float value, size_t count)
{
   for (size_t i = 0; i < count; i++) dst[i] = value;
}

static inline void hxf_scale(float *data, float factor, size_t count)
{
   for (size_t i = 0; i < count; i++) data[i] *= factor;
}

static inline void hxf_add(float *HXF_RESTRICT dst, const float *HXF_RESTRICT src, float factor, size_t count)
{
   for (size_t i = 0; i < count; i++) dst[i] += src[i] * factor;
}

static inline void hxf_clamp(float *data, float low, float high, size_t count)
{
   for (size_t i = 0; i < count; i++)
   {
      float v = data[i];
      v = v < low ? low : v;
      data[i] = v > high ? high : v;
   }
}

static inline float hxf_peak(const float *data, size_t count)
{
   float best = 0;
   for (size_t i = 0; i < count; i++)
   {
      float v = fabsf(data[i]);
      best = v > best ? v : best;
   }
   return best;
}

static inline double hxf_sum_squares(const float *data, size_t count)
{
   double a = 0, b = 0, c = 0, d = 0;
   size_t i = 0;
   for (; i + 4 <= count; i += 4)
   {
      a += (double)data[i] * data[i];
      b += (double)data[i + 1] * data[i + 1];
      c += (double)data[i + 2] * data[i + 2];
      d += (double)data[i + 3] * data[i + 3];
   }
   for (; i < count; i++) a += (double)data[i] * data[i];
   return a + b + c + d;
}

static inline void hxf_transform_points(float *points, size_t count, size_t stride, double a, double b, double c, double d, double tx, double ty)
{
   for (size_t i = 0; i < count; i++, points += stride)
   {
      double x = points[0];
      double y = points[1];
      points[0] = (float)(x * a + y * c + tx);
      points[1] = (float)(x * b + y * d + ty);
   }
}

/*
   Writes four x, y, u, v vertices for each quad, in the order top left, top right, bottom left, bottom right.
   stride is how many numbers each transform has: 0 (none), 2 (tx, ty), 4 (a, b, c, d) or 6 (all).
   Quads with a bad index or no area are written as zeros, so they draw nothing.
*/
static inline void hxf_quads(float *HXF_RESTRICT dst, const double *HXF_RESTRICT rects, int rectCount, const int *HXF_RESTRICT indices,
   const double *HXF_RESTRICT transforms, int stride, int count, double width, double height)
{
   for (int i = 0; i < count; i++, dst += 16)
   {
      int index = indices ? indices[i] : i;
      if (index < 0 || index >= rectCount)
      {
         memset(dst, 0, 16 * sizeof(float));
         continue;
      }

      const double *rect = rects + (size_t)index * 4;
      double w = rect[2];
      double h = rect[3];
      if (!(w > 0 && h > 0))
      {
         memset(dst, 0, 16 * sizeof(float));
         continue;
      }

      double a = 1, b = 0, c = 0, d = 1, tx = rect[0], ty = rect[1];
      if (stride)
      {
         const double *t = transforms + (size_t)i * stride;
         if (stride >= 4)
         {
            a = t[0];
            b = t[1];
            c = t[2];
            d = t[3];
            if (stride == 6)
            {
               tx = t[4];
               ty = t[5];
            }
         }
         else
         {
            tx = t[0];
            ty = t[1];
         }
      }

      double wx = w * a, wy = w * b;
      double hx = h * c, hy = h * d;
      float u0 = (float)(rect[0] / width);
      float v0 = (float)(rect[1] / height);
      float u1 = (float)((rect[0] + w) / width);
      float v1 = (float)((rect[1] + h) / height);

      dst[0] = (float)tx;
      dst[1] = (float)ty;
      dst[2] = u0;
      dst[3] = v0;
      dst[4] = (float)(wx + tx);
      dst[5] = (float)(wy + ty);
      dst[6] = u1;
      dst[7] = v0;
      dst[8] = (float)(hx + tx);
      dst[9] = (float)(hy + ty);
      dst[10] = u0;
      dst[11] = v1;
      dst[12] = (float)(wx + hx + tx);
      dst[13] = (float)(wy + hy + ty);
      dst[14] = u1;
      dst[15] = v1;
   }
}

#endif
