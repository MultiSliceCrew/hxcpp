#ifndef HX_FAST_HASH_H
#define HX_FAST_HASH_H

#include <string.h>
#include <stdint.h>

static const uint64_t HXH_P64_1 = 0x9E3779B185EBCA87ULL;
static const uint64_t HXH_P64_2 = 0xC2B2AE3D27D4EB4FULL;
static const uint64_t HXH_P64_3 = 0x165667B19E3779F9ULL;
static const uint64_t HXH_P64_4 = 0x85EBCA77C2B2AE63ULL;
static const uint64_t HXH_P64_5 = 0x27D4EB2F165667C5ULL;
static const uint32_t HXH_P32_1 = 0x9E3779B1U;
static const uint32_t HXH_P32_2 = 0x85EBCA77U;
static const uint32_t HXH_P32_3 = 0xC2B2AE3DU;
static const uint32_t HXH_P32_4 = 0x27D4EB2FU;
static const uint32_t HXH_P32_5 = 0x165667B1U;

static inline uint64_t hxh_rotl64(uint64_t x, int r) { return (x << r) | (x >> (64 - r)); }
static inline uint32_t hxh_rotl32(uint32_t x, int r) { return (x << r) | (x >> (32 - r)); }
static inline uint64_t hxh_read64(const unsigned char *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static inline uint32_t hxh_read32(const unsigned char *p) { uint32_t v; memcpy(&v, p, 4); return v; }

static inline uint64_t hxh_round64(uint64_t acc, uint64_t input)
{
   acc += input * HXH_P64_2;
   acc = hxh_rotl64(acc, 31);
   return acc * HXH_P64_1;
}

static inline uint64_t hxh_merge64(uint64_t acc, uint64_t val)
{
   acc ^= hxh_round64(0, val);
   return acc * HXH_P64_1 + HXH_P64_4;
}

static inline uint64_t hxh_xxh64(const unsigned char *p, size_t len, uint64_t seed)
{
   const unsigned char *end = p + len;
   uint64_t h;
   if (len >= 32)
   {
      const unsigned char *limit = end - 32;
      uint64_t v1 = seed + HXH_P64_1 + HXH_P64_2;
      uint64_t v2 = seed + HXH_P64_2;
      uint64_t v3 = seed;
      uint64_t v4 = seed - HXH_P64_1;
      do
      {
         v1 = hxh_round64(v1, hxh_read64(p)); p += 8;
         v2 = hxh_round64(v2, hxh_read64(p)); p += 8;
         v3 = hxh_round64(v3, hxh_read64(p)); p += 8;
         v4 = hxh_round64(v4, hxh_read64(p)); p += 8;
      } while (p <= limit);
      h = hxh_rotl64(v1, 1) + hxh_rotl64(v2, 7) + hxh_rotl64(v3, 12) + hxh_rotl64(v4, 18);
      h = hxh_merge64(h, v1);
      h = hxh_merge64(h, v2);
      h = hxh_merge64(h, v3);
      h = hxh_merge64(h, v4);
   }
   else
   {
      h = seed + HXH_P64_5;
   }
   h += (uint64_t)len;
   while (p + 8 <= end)
   {
      h ^= hxh_round64(0, hxh_read64(p));
      h = hxh_rotl64(h, 27) * HXH_P64_1 + HXH_P64_4;
      p += 8;
   }
   if (p + 4 <= end)
   {
      h ^= (uint64_t)hxh_read32(p) * HXH_P64_1;
      h = hxh_rotl64(h, 23) * HXH_P64_2 + HXH_P64_3;
      p += 4;
   }
   while (p < end)
   {
      h ^= (*p) * HXH_P64_5;
      h = hxh_rotl64(h, 11) * HXH_P64_1;
      p++;
   }
   h ^= h >> 33;
   h *= HXH_P64_2;
   h ^= h >> 29;
   h *= HXH_P64_3;
   h ^= h >> 32;
   return h;
}

static inline uint32_t hxh_xxh32(const unsigned char *p, size_t len, uint32_t seed)
{
   const unsigned char *end = p + len;
   uint32_t h;
   if (len >= 16)
   {
      const unsigned char *limit = end - 16;
      uint32_t v1 = seed + HXH_P32_1 + HXH_P32_2;
      uint32_t v2 = seed + HXH_P32_2;
      uint32_t v3 = seed;
      uint32_t v4 = seed - HXH_P32_1;
      do
      {
         v1 = hxh_rotl32(v1 + hxh_read32(p) * HXH_P32_2, 13) * HXH_P32_1; p += 4;
         v2 = hxh_rotl32(v2 + hxh_read32(p) * HXH_P32_2, 13) * HXH_P32_1; p += 4;
         v3 = hxh_rotl32(v3 + hxh_read32(p) * HXH_P32_2, 13) * HXH_P32_1; p += 4;
         v4 = hxh_rotl32(v4 + hxh_read32(p) * HXH_P32_2, 13) * HXH_P32_1; p += 4;
      } while (p <= limit);
      h = hxh_rotl32(v1, 1) + hxh_rotl32(v2, 7) + hxh_rotl32(v3, 12) + hxh_rotl32(v4, 18);
   }
   else
   {
      h = seed + HXH_P32_5;
   }
   h += (uint32_t)len;
   while (p + 4 <= end)
   {
      h += hxh_read32(p) * HXH_P32_3;
      h = hxh_rotl32(h, 17) * HXH_P32_4;
      p += 4;
   }
   while (p < end)
   {
      h += (*p) * HXH_P32_5;
      h = hxh_rotl32(h, 11) * HXH_P32_1;
      p++;
   }
   h ^= h >> 15;
   h *= HXH_P32_2;
   h ^= h >> 13;
   h *= HXH_P32_3;
   h ^= h >> 16;
   return h;
}


static inline const uint32_t *hxh_crc_table()
{
   static uint32_t table[256];
   static bool ready = false;
   if (!ready)
   {
      for (uint32_t i = 0; i < 256; i++)
      {
         uint32_t c = i;
         for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320U ^ (c >> 1) : c >> 1;
         table[i] = c;
      }
      ready = true;
   }
   return table;
}

static inline uint32_t hxh_crc32(const unsigned char *p, size_t len, uint32_t crc)
{
   const uint32_t *table = hxh_crc_table();
   crc = ~crc;
   for (size_t i = 0; i < len; i++) crc = table[(crc ^ p[i]) & 0xFF] ^ (crc >> 8);
   return ~crc;
}

static inline uint64_t hxh_fnv1a64(const unsigned char *p, size_t len)
{
   uint64_t h = 0xCBF29CE484222325ULL;
   for (size_t i = 0; i < len; i++)
   {
      h ^= p[i];
      h *= 0x100000001B3ULL;
   }
   return h;
}

#endif
