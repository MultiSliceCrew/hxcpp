#ifndef HX_FAST_JSON_H
#define HX_FAST_JSON_H

#include <math.h>
#include <stdint.h>
#include <string.h>
#include <algorithm>
#include <string>
#include <vector>

namespace hxjson
{

enum Kind
{
   kNull,
   kTrue,
   kFalse,
   kInt,
   kFloat,
   kString,
   kEscaped,
   kObject,
   kArray,
   kKey,
   kOtherKey
};

enum { maxDepth = 512, maxFixed = 90, shortString = 24, stringSlots = 256 };

struct Token
{
   int kind;
   int a;
   union
   {
      double number;
      struct
      {
         int b;
         int c;
      };
   };
};

struct Key
{
   unsigned int hash;
   int start;
   int length;
};

struct Field
{
   unsigned int hash;
   int key;
   int token;
   int order;

   inline bool operator<(const Field &inRHS) const
   {
      if (hash != inRHS.hash)
         return (int)hash < (int)inRHS.hash;
      return key != inRHS.key ? key < inRHS.key : order < inRHS.order;
   }
};

static inline bool isSpace(int c) { return c == ' ' || c == '\n' || c == '\r' || c == '\t'; }

static inline int hexDigit(int c)
{
   if (c >= '0' && c <= '9') return c - '0';
   if (c >= 'a' && c <= 'f') return c - 'a' + 10;
   if (c >= 'A' && c <= 'F') return c - 'A' + 10;
   return -1;
}

static inline double powerOfTen(int inExponent)
{
   static const double powers[] = {
      1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22
   };
   return powers[inExponent];
}

template<typename C>
static inline const C *findStringEnd(const C *p, const C *end)
{
   while (p < end && *p != '"' && *p != '\\') p++;
   return p;
}

template<>
inline const unsigned char *findStringEnd<unsigned char>(const unsigned char *p, const unsigned char *end)
{
   const uint64_t ones = 0x0101010101010101ULL, highs = 0x8080808080808080ULL;
   while (end - p >= 8)
   {
      uint64_t word;
      memcpy(&word, p, 8);
      const uint64_t quote = word ^ (ones * '"'), slash = word ^ (ones * '\\');
      if ((((quote - ones) & ~quote) | ((slash - ones) & ~slash)) & highs)
         break;
      p += 8;
   }
   while (p < end && *p != '"' && *p != '\\') p++;
   return p;
}

template<typename C>
class Scanner
{
   const C *begin;
   const C *p;
   const C *end;
   std::vector<int> table;
   std::vector<Field> fields;

public:
   ::String source;
   std::vector<Token> tokens;
   std::vector<Key> keys;

   Scanner(const ::String &inSource, const C *inText) : begin(inText), p(inText), end(inText + inSource.length), source(inSource)
   {
      tokens.reserve(inSource.length / 8 + 16);
      table.resize(64, -1);
   }

   bool scan()
   {
      if (!value(0))
         return false;
      skip();
      return p == end;
   }

private:
   inline void skip()
   {
      while (p < end && isSpace(*p)) p++;
   }

   inline Token &add(int inKind)
   {
      Token token;
      token.kind = inKind;
      token.a = 0;
      token.number = 0;
      tokens.push_back(token);
      return tokens.back();
   }

   bool word(const char *inRest, int inLength, int inKind)
   {
      if (end - p < inLength)
         return false;
      for (int i = 0; i < inLength; i++)
         if (p[i] != inRest[i])
            return false;
      p += inLength;
      add(inKind);
      return true;
   }

   bool value(int inDepth)
   {
      skip();
      if (p >= end || inDepth > maxDepth)
         return false;
      const int c = *p++;
      switch (c)
      {
         case '{': return object(inDepth);
         case '[': return array(inDepth);
         case '"': return string();
         case 't': return word("rue", 3, kTrue);
         case 'f': return word("alse", 4, kFalse);
         case 'n': return word("ull", 3, kNull);
         default:
            if (c == '-' || (c >= '0' && c <= '9'))
            {
               p--;
               return number();
            }
      }
      return false;
   }

   bool string()
   {
      const C *start = p;
      p = findStringEnd(p, end);
      const int kind = p < end && *p == '\\' ? kEscaped : kString;
      while (p < end && *p == '\\')
      {
         if (end - p < 2)
            return false;
         const int c = p[1];
         p += 2;
         if (c == 'u')
         {
            if (end - p < 4)
               return false;
            for (int i = 0; i < 4; i++)
               if (hexDigit(p[i]) < 0)
                  return false;
            p += 4;
         }
         else if (c != 'n' && c != '"' && c != '\\' && c != '/' && c != 't' && c != 'r' && c != 'b' && c != 'f')
            return false;
         p = findStringEnd(p, end);
      }
      if (p >= end)
         return false;
      Token &token = add(kind);
      token.a = (int)(start - begin);
      token.b = (int)(p - start);
      p++;
      return true;
   }

   bool number()
   {
      const C *start = p;
      const bool negative = *p == '-';
      if (negative) p++;
      if (p >= end || *p < '0' || *p > '9')
         return false;
      uint64_t digits = 0;
      int count = 0;
      int exponent = 0;
      bool simple = true;
      if (*p == '0')
      {
         p++;
         if (p < end && ((*p >= '0' && *p <= '9') || *p == 'e' || *p == 'E'))
            return false;
      }
      else
         while (p < end && *p >= '0' && *p <= '9')
         {
            digits = digits * 10 + (*p++ - '0');
            count++;
         }
      const bool point = p < end && *p == '.';
      if (point)
      {
         p++;
         const C *fraction = p;
         while (p < end && *p >= '0' && *p <= '9')
         {
            digits = digits * 10 + (*p++ - '0');
            if (digits) count++;
         }
         if (p == fraction)
            return false;
         exponent = -(int)(p - fraction);
      }
      if (count > 18)
         simple = false;
      if (p < end && (*p == 'e' || *p == 'E'))
      {
         if (digits == 0)
            return false;
         p++;
         bool down = false;
         if (p < end && (*p == '+' || *p == '-'))
            down = *p++ == '-';
         const C *power = p;
         int amount = 0;
         while (p < end && *p >= '0' && *p <= '9')
         {
            if (amount < 100000) amount = amount * 10 + (*p - '0');
            p++;
         }
         if (p == power)
            return false;
         exponent += down ? -amount : amount;
      }
      if (p < end && (*p == '.' || *p == '+' || *p == '-' || *p == 'e' || *p == 'E' || (*p >= '0' && *p <= '9')))
         return false;

      double result;
      if (simple && exponent == 0 && digits <= 0x7fffffff)
      {
         if (!point)
         {
            add(kInt).b = negative ? -(int)digits : (int)digits;
            return true;
         }
         result = (double)digits;
      }
      else if (simple && digits <= 9007199254740992ULL && exponent >= -22 && exponent <= 22)
         result = exponent < 0 ? (double)digits / powerOfTen(-exponent) : (double)digits * powerOfTen(exponent);
      else
      {
         result = __hxcpp_parse_substr_float(source, (int)(start - begin), (int)(p - start));
         return number(result, point);
      }
      return number(negative ? -result : result, point);
   }

   bool number(double inValue, bool inPoint)
   {
      const double lowest = inPoint ? -1 : -2147483648.0;
      const double highest = inPoint ? 255 : 2147483647.0;
      if (inValue >= lowest && inValue <= highest && inValue == (double)(int)inValue)
         add(kInt).b = (int)inValue;
      else
         add(kFloat).number = inValue;
      return true;
   }

   bool array(int inDepth)
   {
      const size_t at = tokens.size();
      add(kArray);
      int count = 0;
      int kinds = 0;
      skip();
      if (p < end && *p == ']')
         p++;
      else
         for (;;)
         {
            const size_t item = tokens.size();
            if (!value(inDepth + 1))
               return false;
            kinds |= 1 << tokens[item].kind;
            count++;
            skip();
            if (p >= end)
               return false;
            const int c = *p++;
            if (c == ']')
               break;
            if (c != ',')
               return false;
         }
      tokens[at].a = count;
      tokens[at].b = kinds;
      return true;
   }

   int findKey(const C *inStart, int inLength, unsigned int inHash)
   {
      const unsigned int mask = (unsigned int)table.size() - 1;
      unsigned int slot = inHash & mask;
      while (table[slot] >= 0)
      {
         const Key &key = keys[table[slot]];
         if (key.hash == inHash && key.length == inLength && !memcmp(begin + key.start, inStart, inLength * sizeof(C)))
            return table[slot];
         slot = (slot + 1) & mask;
      }
      Key key;
      key.hash = inHash;
      key.start = (int)(inStart - begin);
      key.length = inLength;
      const int id = (int)keys.size();
      keys.push_back(key);
      table[slot] = id;
      if (keys.size() * 2 > table.size())
         growTable();
      return id;
   }

   void growTable()
   {
      const size_t size = table.size() * 2;
      table.assign(size, -1);
      for (size_t i = 0; i < keys.size(); i++)
      {
         unsigned int slot = keys[i].hash & (unsigned int)(size - 1);
         while (table[slot] >= 0) slot = (slot + 1) & (unsigned int)(size - 1);
         table[slot] = (int)i;
      }
   }

   bool key(int inOrder)
   {
      const C *start = p;
      unsigned int hash = 0;
      while (p < end && *p != '"' && *p != '\\' && *p < 0x80)
         hash = hash * 223 + (unsigned int)*p++;
      if (p < end && *p == '"')
      {
         Field field;
         field.hash = hash;
         field.key = findKey(start, (int)(p - start), hash);
         field.token = (int)tokens.size();
         field.order = inOrder;
         fields.push_back(field);
         add(kKey).a = field.key;
         p++;
         return true;
      }
      p = start;
      add(kOtherKey);
      return string() && tokens.back().kind == kString;
   }

   bool object(int inDepth)
   {
      const size_t at = tokens.size();
      const size_t firstField = fields.size();
      add(kObject);
      int count = 0;
      skip();
      if (p < end && *p == '}')
         p++;
      else
         for (;;)
         {
            skip();
            if (p >= end || *p != '"')
               return false;
            p++;
            if (!key(count))
               return false;
            skip();
            if (p >= end || *p != ':')
               return false;
            p++;
            if (!value(inDepth + 1))
               return false;
            count++;
            skip();
            if (p >= end)
               return false;
            const int c = *p++;
            if (c == '}')
               break;
            if (c != ',')
               return false;
         }

      const size_t size = fields.size() - firstField;
      int slots = 0;
      if (size)
      {
         Field *list = &fields[firstField];
         if (size <= 12)
            for (size_t i = 1; i < size; i++)
            {
               const Field field = list[i];
               size_t j = i;
               while (j > 0 && field < list[j - 1])
               {
                  list[j] = list[j - 1];
                  j--;
               }
               list[j] = field;
            }
         else
            std::sort(list, list + size);
         int order = 0;
         for (size_t i = 0; i < size; i++)
         {
            if (i == 0 || list[i].key != list[i - 1].key)
            {
               slots++;
               order = list[i].order;
            }
            Token &token = tokens[list[i].token];
            token.b = slots - 1;
            token.c = order;
         }
         fields.resize(firstField);
      }
      tokens[at].a = slots <= maxFixed ? slots : 0;
      tokens[at].b = count;
      return true;
   }
};

template<typename C>
class Builder
{
   const C *text;
   const Token *token;
   const std::vector<Key> &keys;
   ::Array< ::String> names;
   ::String recent[stringSlots];

   static inline ::String make(const unsigned char *inText, int inLength)
   {
      if (inLength == 0) return ::String::emptyString;
      if (inLength == 1 && inText[0] < 0x80) return ::String::fromCharCode(inText[0]);
      return ::String::create((const char *)inText, inLength);
   }

   static inline ::String make(const char16_t *inText, int inLength)
   {
      if (inLength == 0) return ::String::emptyString;
      if (inLength == 1) return ::String::fromCharCode(inText[0]);
      return ::String::create(inText, inLength);
   }

   ::String text8or16(int inStart, int inLength)
   {
      const C *start = text + inStart;
      if (inLength < 2 || inLength > shortString)
         return make(start, inLength);
      unsigned int hash = 0;
      for (int i = 0; i < inLength; i++)
         hash = hash * 223 + (unsigned int)start[i];
      ::String &known = recent[(hash ^ (hash >> 8)) & (stringSlots - 1)];
      if (known.length == inLength && same(known, start, inLength))
         return known;
      return known = make(start, inLength);
   }

   static inline bool same(const ::String &inString, const unsigned char *inText, int inLength)
   {
      return inString.isAsciiEncodedQ() && !memcmp(inString.raw_ptr(), inText, inLength);
   }

   static inline bool same(const ::String &inString, const char16_t *inText, int inLength)
   {
      #ifdef HX_SMART_STRINGS
      if (!inString.isAsciiEncodedQ())
         return !memcmp(inString.raw_wptr(), inText, inLength * 2);
      #endif
      const unsigned char *narrow = (const unsigned char *)inString.raw_ptr();
      for (int i = 0; i < inLength; i++)
         if (narrow[i] != inText[i])
            return false;
      return true;
   }

   ::String unescape(int inStart, int inLength)
   {
      const C *p = text + inStart, *end = p + inLength;
      std::vector<char16_t> out;
      out.reserve(inLength);
      while (p < end)
      {
         int c = *p++;
         if (c == '\\')
         {
            c = *p++;
            switch (c)
            {
               case 'n': c = '\n'; break;
               case 't': c = '\t'; break;
               case 'r': c = '\r'; break;
               case 'b': c = 8; break;
               case 'f': c = 12; break;
               case 'u':
                  c = (hexDigit(p[0]) << 12) | (hexDigit(p[1]) << 8) | (hexDigit(p[2]) << 4) | hexDigit(p[3]);
                  p += 4;
                  if (c >= 0xD800 && c <= 0xDFFF)
                  {
                     int low = -1;
                     if (c <= 0xDBFF && end - p >= 6 && p[0] == '\\' && p[1] == 'u')
                        low = (hexDigit(p[2]) << 12) | (hexDigit(p[3]) << 8) | (hexDigit(p[4]) << 4) | hexDigit(p[5]);
                     if (low >= 0xDC00 && low <= 0xDFFF)
                     {
                        out.push_back((char16_t)c);
                        c = low;
                        p += 6;
                     }
                     else
                        broken = true;
                  }
                  break;
            }
         }
         out.push_back((char16_t)c);
      }
      if (out.empty())
         return ::String::emptyString;
      return make(&out[0], (int)out.size());
   }

public:
   bool broken;

   Builder(const Scanner<C> &inScanner, const C *inText) : text(inText), token(&inScanner.tokens[0]), keys(inScanner.keys), broken(false)
   {
      const int count = (int)keys.size();
      names = ::Array_obj< ::String>::__new(count, count);
      for (int i = 0; i < count; i++)
         names->__unsafe_set(i, make(text + keys[i].start, keys[i].length));
   }

   ::cpp::Variant value()
   {
      const Token &now = *token++;
      switch (now.kind)
      {
         case kTrue: return ::cpp::Variant(true);
         case kFalse: return ::cpp::Variant(false);
         case kInt: return ::cpp::Variant(now.b);
         case kFloat: return ::cpp::Variant(now.number);
         case kString: return ::cpp::Variant(text8or16(now.a, now.b));
         case kEscaped: return ::cpp::Variant(unescape(now.a, now.b));
         case kObject: return ::cpp::Variant(object(now));
         case kArray: return ::cpp::Variant(array(now));
      }
      return ::cpp::Variant();
   }

   hx::Object *object(const Token &inToken)
   {
      hx::Anon result = hx::Anon_obj::Create(inToken.a);
      for (int i = 0; i < inToken.b; i++)
      {
         const Token &name = *token++;
         if (name.kind == kKey && inToken.a == 0)
         {
            const ::Dynamic item = Dynamic(value());
            result->__SetField(names->__unsafe_get(name.a), item, hx::paccNever);
         }
         else if (name.kind == kKey)
         {
            const ::cpp::Variant item = value();
            result->setFixed(name.b, names->__unsafe_get(name.a), item, keys[name.a].hash, name.c);
         }
         else
         {
            const Token &other = *token++;
            const ::Dynamic item = Dynamic(value());
            result->__SetField(text8or16(other.a, other.b), item, hx::paccNever);
         }
      }
      return result.mPtr;
   }

   hx::Object *array(const Token &inToken)
   {
      const int count = inToken.a;
      const int kinds = inToken.b;
      if (count == 0)
         return ::cpp::VirtualArray_obj::__new(0).mPtr;
      if (kinds == (1 << kInt))
      {
         ::Array<int> items = ::Array_obj<int>::__new(count, count);
         int *out = (int *)items->GetBase();
         for (int i = 0; i < count; i++)
            out[i] = (token++)->b;
         return new ::cpp::VirtualArray_obj(items.mPtr);
      }
      if ((kinds & ~((1 << kInt) | (1 << kFloat))) == 0)
      {
         ::Array<double> items = ::Array_obj<double>::__new(count, count);
         double *out = (double *)items->GetBase();
         for (int i = 0; i < count; i++, token++)
            out[i] = token->kind == kInt ? (double)token->b : token->number;
         return new ::cpp::VirtualArray_obj(items.mPtr);
      }
      if ((kinds & ~((1 << kTrue) | (1 << kFalse))) == 0)
      {
         ::Array<bool> items = ::Array_obj<bool>::__new(count, count);
         bool *out = (bool *)items->GetBase();
         for (int i = 0; i < count; i++)
            out[i] = (token++)->kind == kTrue;
         return new ::cpp::VirtualArray_obj(items.mPtr);
      }
      if ((kinds & ~((1 << kString) | (1 << kEscaped))) == 0)
      {
         ::Array< ::String> items = ::Array_obj< ::String>::__new(count, count);
         for (int i = 0; i < count; i++)
         {
            const Token &now = *token++;
            items->set(i, now.kind == kEscaped ? unescape(now.a, now.b) : text8or16(now.a, now.b));
         }
         return new ::cpp::VirtualArray_obj(items.mPtr);
      }
      if ((kinds & ~((1 << kObject) | (1 << kArray))) == 0)
      {
         ::Array< ::Dynamic> items = ::Array_obj< ::Dynamic>::__new(count, count);
         for (int i = 0; i < count; i++)
         {
            const Token &now = *token++;
            items->set(i, Dynamic(now.kind == kObject ? object(now) : array(now)));
         }
         return new ::cpp::VirtualArray_obj(items.mPtr);
      }
      ::cpp::VirtualArray items = ::cpp::VirtualArray_obj::__new(0);
      for (int i = 0; i < count; i++)
         items->push(Dynamic(value()));
      return items.mPtr;
   }
};

template<typename C>
static bool parseText(const ::String &inSource, const C *inText, ::Dynamic &outResult)
{
   Scanner<C> scanner(inSource, inText);
   if (!scanner.scan())
      return false;
   Builder<C> builder(scanner, inText);
   const ::Dynamic result = Dynamic(builder.value());
   if (builder.broken)
      return false;
   outResult = result;
   return true;
}

static bool parse(const ::String &inSource, ::Dynamic &outResult)
{
   if (!inSource.raw_ptr())
      return false;
   #ifdef HX_SMART_STRINGS
   if (inSource.isUTF16Encoded())
      return parseText<char16_t>(inSource, inSource.raw_wptr(), outResult);
   return parseText<unsigned char>(inSource, (const unsigned char *)inSource.raw_ptr(), outResult);
   #else
   return false;
   #endif
}

class Writer
{
   std::string narrow;
   std::vector<char16_t> wide;
   bool isWide;
   bool pretty;
   ::String indent;
   ::Dynamic other;

public:
   Writer(const ::String &inIndent, const ::Dynamic &inOther) : isWide(false), pretty(inIndent.raw_ptr() != 0), indent(inIndent), other(inOther)
   {
      narrow.reserve(1024);
   }

   ::String result()
   {
      if (isWide)
         return ::String::create(&wide[0], (int)wide.size());
      return ::String::create(narrow.c_str(), (int)narrow.size());
   }

   inline void put(char c)
   {
      if (isWide)
         wide.push_back((char16_t)(unsigned char)c);
      else
         narrow.push_back(c);
   }

   void put(const char *inText, size_t inLength)
   {
      if (isWide)
         for (size_t i = 0; i < inLength; i++) wide.push_back((char16_t)(unsigned char)inText[i]);
      else
         narrow.append(inText, inLength);
   }

   void widen()
   {
      if (isWide) return;
      wide.reserve(narrow.size() * 2 + 1024);
      for (size_t i = 0; i < narrow.size(); i++) wide.push_back((char16_t)(unsigned char)narrow[i]);
      std::string().swap(narrow);
      isWide = true;
   }

   void put(const ::String &inText)
   {
      if (!inText.raw_ptr())
         return put("null", 4);
      #ifdef HX_SMART_STRINGS
      if (inText.isUTF16Encoded())
      {
         widen();
         wide.insert(wide.end(), inText.raw_wptr(), inText.raw_wptr() + inText.length);
         return;
      }
      #endif
      put(inText.raw_ptr(), inText.length);
   }

   template<typename C>
   void quoted(const C *inText, int inLength)
   {
      put('"');
      int start = 0;
      for (int i = 0; i < inLength; i++)
      {
         const int c = inText[i];
         if (c >= 32 && c != '"' && c != '\\')
            continue;
         const char *escaped = c == '"' ? "\\\"" : c == '\\' ? "\\\\" : c == '\n' ? "\\n" : c == '\r' ? "\\r" : c == '\t' ? "\\t" : c == 8 ? "\\b"
            : c == 12 ? "\\f" : 0;
         if (!escaped)
            continue;
         plain(inText + start, i - start);
         put(escaped, 2);
         start = i + 1;
      }
      plain(inText + start, inLength - start);
      put('"');
   }

   inline void plain(const unsigned char *inText, int inLength) { put((const char *)inText, inLength); }
   inline void plain(const char16_t *inText, int inLength) { wide.insert(wide.end(), inText, inText + inLength); }

   void quote(const ::String &inText)
   {
      #ifdef HX_SMART_STRINGS
      if (inText.isUTF16Encoded())
      {
         widen();
         quoted(inText.raw_wptr(), inText.length);
         return;
      }
      #endif
      quoted((const unsigned char *)inText.raw_ptr(), inText.length);
   }

   void line(int inDepth)
   {
      if (!pretty)
         return;
      put('\n');
      for (int i = 0; i < inDepth; i++) put(indent);
   }

   void integer(int inValue)
   {
      char digits[12];
      int at = 12;
      unsigned int left = inValue < 0 ? 0u - (unsigned int)inValue : (unsigned int)inValue;
      do
      {
         digits[--at] = (char)('0' + left % 10);
         left /= 10;
      }
      while (left);
      if (inValue < 0) digits[--at] = '-';
      put(digits + at, 12 - at);
   }

   void write(const ::Dynamic &inValue, int inDepth)
   {
      hx::Object *object = inValue.mPtr;
      if (!object)
         return put("null", 4);
      switch (object->__GetType())
      {
         case vtBool:
            if (object->__ToInt()) put("true", 4);
            else put("false", 5);
            return;
         case vtInt:
            return integer(object->__ToInt());
         case vtFloat:
         {
            const double number = object->__ToDouble();
            if (number != number || number - number != 0)
               put("null", 4);
            else
               put(::String(number));
            return;
         }
         case vtFunction:
            return put("\"<fun>\"", 7);
         case vtString:
            return quote(object->__ToString());
         case vtArray:
            return array(object, inDepth);
         case vtObject:
            return fields(object, inDepth);
      }
      put(::String(other(inValue, inDepth)));
   }

   void array(hx::Object *inArray, int inDepth)
   {
      const int count = inArray->__length();
      put('[');
      for (int i = 0; i < count; i++)
      {
         if (i) put(',');
         line(inDepth + 1);
         write(inArray->__GetItem(i), inDepth + 1);
      }
      if (count) line(inDepth);
      put(']');
   }

   void fields(hx::Object *inObject, int inDepth)
   {
      ::Array< ::String> names = ::Array_obj< ::String>::__new(0, 0);
      inObject->__GetFields(names);
      bool empty = true;
      put('{');
      for (int i = 0; i < names->length; i++)
      {
         const ::String name = names->__unsafe_get(i);
         const ::Dynamic value = inObject->__Field(name, hx::paccNever);
         if (value.mPtr && value.mPtr->__GetType() == vtFunction)
            continue;
         if (empty)
            empty = false;
         else
            put(',');
         line(inDepth + 1);
         quote(name);
         put(':');
         if (pretty) put(' ');
         write(value, inDepth + 1);
      }
      if (!empty) line(inDepth);
      put('}');
   }
};

}

#endif
