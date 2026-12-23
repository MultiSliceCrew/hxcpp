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


struct HxhCrcTables
{
   uint32_t t[8][256];

   HxhCrcTables()
   {
      for (uint32_t i = 0; i < 256; i++)
      {
         uint32_t c = i;
         for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320U ^ (c >> 1) : c >> 1;
         t[0][i] = c;
      }
      for (uint32_t i = 0; i < 256; i++)
         for (int k = 1; k < 8; k++)
            t[k][i] = t[0][t[k-1][i] & 0xFF] ^ (t[k-1][i] >> 8);
   }
};

static inline uint32_t hxh_crc32(const unsigned char *p, size_t len, uint32_t crc)
{
   static const HxhCrcTables tables;
   const uint32_t (*t)[256] = tables.t;

   crc = ~crc;
   while (len >= 8)
   {
      uint32_t low = crc ^ ((uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24));
      crc = t[7][low & 0xFF] ^ t[6][(low >> 8) & 0xFF] ^ t[5][(low >> 16) & 0xFF] ^ t[4][low >> 24] ^
            t[3][p[4]] ^ t[2][p[5]] ^ t[1][p[6]] ^ t[0][p[7]];
      p += 8;
      len -= 8;
   }
   for (size_t i = 0; i < len; i++) crc = t[0][(crc ^ p[i]) & 0xFF] ^ (crc >> 8);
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

static inline uint32_t hxh_load32be(const unsigned char *p)
{
   return ((uint32_t)p[0]<<24) | ((uint32_t)p[1]<<16) | ((uint32_t)p[2]<<8) | (uint32_t)p[3];
}

static inline uint32_t hxh_load32le(const unsigned char *p)
{
   return ((uint32_t)p[3]<<24) | ((uint32_t)p[2]<<16) | ((uint32_t)p[1]<<8) | (uint32_t)p[0];
}

static inline void hxh_md5_block(uint32_t *state, const unsigned char *data)
{
   static const uint32_t k[64] = {
      0xd76aa478,0xe8c7b756,0x242070db,0xc1bdceee,0xf57c0faf,0x4787c62a,0xa8304613,0xfd469501,
      0x698098d8,0x8b44f7af,0xffff5bb1,0x895cd7be,0x6b901122,0xfd987193,0xa679438e,0x49b40821,
      0xf61e2562,0xc040b340,0x265e5a51,0xe9b6c7aa,0xd62f105d,0x02441453,0xd8a1e681,0xe7d3fbc8,
      0x21e1cde6,0xc33707d6,0xf4d50d87,0x455a14ed,0xa9e3e905,0xfcefa3f8,0x676f02d9,0x8d2a4c8a,
      0xfffa3942,0x8771f681,0x6d9d6122,0xfde5380c,0xa4beea44,0x4bdecfa9,0xf6bb4b60,0xbebfbc70,
      0x289b7ec6,0xeaa127fa,0xd4ef3085,0x04881d05,0xd9d4d039,0xe6db99e5,0x1fa27cf8,0xc4ac5665,
      0xf4292244,0x432aff97,0xab9423a7,0xfc93a039,0x655b59c3,0x8f0ccc92,0xffeff47d,0x85845dd1,
      0x6fa87e4f,0xfe2ce6e0,0xa3014314,0x4e0811a1,0xf7537e82,0xbd3af235,0x2ad7d2bb,0xeb86d391 };

   uint32_t x[16];
   for(int i=0;i<16;i++)
      x[i] = hxh_load32le(data + i*4);

   uint32_t a = state[0], b = state[1], c = state[2], d = state[3];

   #define HXH_MD5(f,a,b,c,d,i,g,s) a = b + hxh_rotl32(a + (f) + k[i] + x[(g)&15], s);
   for(int i=0;i<16;i+=4)
   {
      HXH_MD5(d ^ (b & (c ^ d)), a,b,c,d, i, i, 7)
      HXH_MD5(c ^ (a & (b ^ c)), d,a,b,c, i+1, i+1, 12)
      HXH_MD5(b ^ (d & (a ^ b)), c,d,a,b, i+2, i+2, 17)
      HXH_MD5(a ^ (c & (d ^ a)), b,c,d,a, i+3, i+3, 22)
   }
   for(int i=16;i<32;i+=4)
   {
      HXH_MD5(c ^ (d & (b ^ c)), a,b,c,d, i, 5*i+1, 5)
      HXH_MD5(b ^ (c & (a ^ b)), d,a,b,c, i+1, 5*(i+1)+1, 9)
      HXH_MD5(a ^ (b & (d ^ a)), c,d,a,b, i+2, 5*(i+2)+1, 14)
      HXH_MD5(d ^ (a & (c ^ d)), b,c,d,a, i+3, 5*(i+3)+1, 20)
   }
   for(int i=32;i<48;i+=4)
   {
      HXH_MD5(b ^ c ^ d, a,b,c,d, i, 3*i+5, 4)
      HXH_MD5(a ^ b ^ c, d,a,b,c, i+1, 3*(i+1)+5, 11)
      HXH_MD5(d ^ a ^ b, c,d,a,b, i+2, 3*(i+2)+5, 16)
      HXH_MD5(c ^ d ^ a, b,c,d,a, i+3, 3*(i+3)+5, 23)
   }
   for(int i=48;i<64;i+=4)
   {
      HXH_MD5(c ^ (b | ~d), a,b,c,d, i, 7*i, 6)
      HXH_MD5(b ^ (a | ~c), d,a,b,c, i+1, 7*(i+1), 10)
      HXH_MD5(a ^ (d | ~b), c,d,a,b, i+2, 7*(i+2), 15)
      HXH_MD5(d ^ (c | ~a), b,c,d,a, i+3, 7*(i+3), 21)
   }
   #undef HXH_MD5

   state[0] += a;
   state[1] += b;
   state[2] += c;
   state[3] += d;
}

static inline void hxh_sha1_block(uint32_t *state, const unsigned char *data)
{
   uint32_t w[80];
   for(int i=0;i<16;i++)
      w[i] = hxh_load32be(data + i*4);
   for(int i=16;i<80;i++)
      w[i] = hxh_rotl32(w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16], 1);

   uint32_t a = state[0], b = state[1], c = state[2], d = state[3], e = state[4];

   #define HXH_SHA1(f,k) { uint32_t t = hxh_rotl32(a,5) + (f) + e + (k) + w[i]; e = d; d = c; c = hxh_rotl32(b,30); b = a; a = t; }
   int i = 0;
   for(;i<20;i++) HXH_SHA1(d ^ (b & (c ^ d)), 0x5a827999)
   for(;i<40;i++) HXH_SHA1(b ^ c ^ d, 0x6ed9eba1)
   for(;i<60;i++) HXH_SHA1((b & c) | (d & (b | c)), 0x8f1bbcdc)
   for(;i<80;i++) HXH_SHA1(b ^ c ^ d, 0xca62c1d6)
   #undef HXH_SHA1

   state[0] += a;
   state[1] += b;
   state[2] += c;
   state[3] += d;
   state[4] += e;
}

static inline void hxh_sha256_block(uint32_t *state, const unsigned char *data)
{
   static const uint32_t k[64] = {
      0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
      0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
      0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
      0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
      0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
      0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
      0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
      0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2 };

   uint32_t w[64];
   for(int i=0;i<16;i++)
      w[i] = hxh_load32be(data + i*4);
   for(int i=16;i<64;i++)
   {
      uint32_t s0 = hxh_rotl32(w[i-15],25) ^ hxh_rotl32(w[i-15],14) ^ (w[i-15]>>3);
      uint32_t s1 = hxh_rotl32(w[i-2],15) ^ hxh_rotl32(w[i-2],13) ^ (w[i-2]>>10);
      w[i] = w[i-16] + s0 + w[i-7] + s1;
   }

   uint32_t v[8];
   memcpy(v, state, sizeof(v));
   for(int i=0;i<64;i++)
   {
      uint32_t s1 = hxh_rotl32(v[4],26) ^ hxh_rotl32(v[4],21) ^ hxh_rotl32(v[4],7);
      uint32_t t1 = v[7] + s1 + (v[6] ^ (v[4] & (v[5] ^ v[6]))) + k[i] + w[i];
      uint32_t s0 = hxh_rotl32(v[0],30) ^ hxh_rotl32(v[0],19) ^ hxh_rotl32(v[0],10);
      uint32_t t2 = s0 + ((v[0] & v[1]) | (v[2] & (v[0] | v[1])));
      v[7] = v[6];
      v[6] = v[5];
      v[5] = v[4];
      v[4] = v[3] + t1;
      v[3] = v[2];
      v[2] = v[1];
      v[1] = v[0];
      v[0] = t1 + t2;
   }
   for(int i=0;i<8;i++)
      state[i] += v[i];
}

enum { hxhMd5 = 0, hxhSha1 = 1, hxhSha256 = 2 };

static inline int hxh_digest(int kind, const unsigned char *data, size_t length, unsigned char *out)
{
   static const uint32_t start[3][8] = {
      { 0x67452301,0xefcdab89,0x98badcfe,0x10325476,0,0,0,0 },
      { 0x67452301,0xefcdab89,0x98badcfe,0x10325476,0xc3d2e1f0,0,0,0 },
      { 0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19 } };
   typedef void (*BlockFunc)(uint32_t *, const unsigned char *);
   static const BlockFunc blocks[3] = { hxh_md5_block, hxh_sha1_block, hxh_sha256_block };

   uint32_t state[8];
   memcpy(state, start[kind], sizeof(state));
   BlockFunc block = blocks[kind];

   size_t whole = length & ~(size_t)63;
   for(size_t i=0;i<whole;i+=64)
      block(state, data+i);

   unsigned char tail[128];
   size_t rest = length - whole;
   size_t tailSize = rest<56 ? 64 : 128;
   memset(tail, 0, sizeof(tail));
   if (rest)
      memcpy(tail, data+whole, rest);
   tail[rest] = 0x80;
   uint64_t bits = (uint64_t)length * 8;
   for(int i=0;i<8;i++)
      tail[ kind==hxhMd5 ? tailSize-8+i : tailSize-1-i ] = (unsigned char)(bits >> (i*8));
   for(size_t i=0;i<tailSize;i+=64)
      block(state, tail+i);

   int words = kind==hxhMd5 ? 4 : kind==hxhSha1 ? 5 : 8;
   for(int i=0;i<words;i++)
      for(int b=0;b<4;b++)
         out[i*4+b] = (unsigned char)( state[i] >> (kind==hxhMd5 ? b*8 : 24-b*8) );
   return words*4;
}

static inline void hxh_hex(const unsigned char *data, int length, char *out)
{
   for(int i=0;i<length;i++)
   {
      out[i*2] = "0123456789abcdef"[data[i]>>4];
      out[i*2+1] = "0123456789abcdef"[data[i]&15];
   }
}

static inline void hxh_base64_encode(const unsigned char *data, size_t length, const char *digits, char *out)
{
   size_t i = 0;
   for(;i+3<=length;i+=3)
   {
      uint32_t v = ((uint32_t)data[i]<<16) | ((uint32_t)data[i+1]<<8) | data[i+2];
      out[0] = digits[v>>18];
      out[1] = digits[(v>>12)&63];
      out[2] = digits[(v>>6)&63];
      out[3] = digits[v&63];
      out += 4;
   }
   if (i<length)
   {
      uint32_t v = (uint32_t)data[i]<<16;
      if (i+1<length)
         v |= (uint32_t)data[i+1]<<8;
      out[0] = digits[v>>18];
      out[1] = digits[(v>>12)&63];
      if (i+1<length)
         out[2] = digits[(v>>6)&63];
   }
}

static inline bool hxh_base64_decode(const char *text, size_t length, const char *digits, unsigned char *out)
{
   unsigned char table[256];
   memset(table, 255, sizeof(table));
   for(int i=0;i<64;i++)
      table[(unsigned char)digits[i]] = (unsigned char)i;

   size_t size = (length*6) >> 3;
   size_t i = 0;
   size_t o = 0;
   for(;i+4<=length;i+=4)
   {
      unsigned int a = table[(unsigned char)text[i]];
      unsigned int b = table[(unsigned char)text[i+1]];
      unsigned int c = table[(unsigned char)text[i+2]];
      unsigned int d = table[(unsigned char)text[i+3]];
      if ((a|b|c|d) & 0xC0)
         return false;
      uint32_t v = (a<<18) | (b<<12) | (c<<6) | d;
      out[o++] = (unsigned char)(v>>16);
      out[o++] = (unsigned char)(v>>8);
      out[o++] = (unsigned char)v;
   }
   if (o<size)
   {
      uint32_t v = 0;
      size_t rest = length - i;
      for(size_t r=0;r<rest;r++)
      {
         unsigned int digit = table[(unsigned char)text[i+r]];
         if (digit & 0xC0)
            return false;
         v |= digit << (18-6*r);
      }
      for(size_t r=0;o<size;r++)
         out[o++] = (unsigned char)(v >> (16-8*r));
   }
   return true;
}

#endif
