#ifdef HX_TLS_H_OVERRIDE
// Users can define their own header to use here, but there is no API
// compatibility gaurantee for future changes.
#include HX_TLS_H_OVERRIDE
#else

#ifndef HX_TLS_INCLUDED
#define HX_TLS_INCLUDED

#ifdef HX_WINDOWS

  #ifdef HX_WINRT
    // Nothing
  #else

   #if ! defined(__GNUC__) && !defined(__BORLANDC__)
   #include <intrin.h>
   #endif

   extern "C"
   {
      __declspec(dllimport)
     int __stdcall TlsSetValue(unsigned long  dwTlsIndex, void *lpTlsValue);

     __declspec(dllimport)
     void * __stdcall TlsGetValue(unsigned long  dwTlsIndex);

     __declspec(dllimport)
     unsigned long __stdcall TlsAlloc(void);
   }


   namespace hx {

   template<typename DATA,bool FAST=false>
   struct TLSData
   {
      static const size_t kMaxInlineSlots = 64;

      TLSData()
      {
         mSlot = TlsAlloc();
         TlsSetValue(mSlot,0);
         #ifdef HXCPP_M64
         mFastOffset = mSlot*sizeof(void *) + 0x1480;
         #else
         if (FAST || mSlot < kMaxInlineSlots)
            mFastOffset = mSlot*sizeof(void *) + 0xE10;
         else
            mFastOffset = mSlot - kMaxInlineSlots;
         #endif
      }
      inline DATA *operator=(DATA *inData)
      {
         TlsSetValue(mSlot,inData);
         return inData;
      }

      inline operator DATA *()
      {
         #if !defined(HXCPP_M64) && (_MSC_VER >= 1400)
         const size_t kTibExtraTlsOffset = 0xF94;

         if (FAST || mSlot < kMaxInlineSlots)
           return (DATA *)__readfsdword(mFastOffset);

         DATA **extra = (DATA **)(__readfsdword(kTibExtraTlsOffset));
         return extra[mFastOffset];
         #elif (_MSC_VER >= 1400) & !defined(HXCPP_DEBUG) && !defined(HXCPP_ARM64)// 64 bit version...
         if (mSlot < 64)
           return (DATA *)__readgsqword(mFastOffset);
         else
           return (DATA *)TlsGetValue(mSlot);
         #else
         return (DATA *)TlsGetValue(mSlot);
         #endif
      }

      int mSlot;
      int mFastOffset;
   };

   } // end namespace hx


   #define DECLARE_TLS_DATA(TYPE,NAME) \
      ::hx::TLSData<TYPE> NAME;
   #define DECLARE_FAST_TLS_DATA(TYPE,NAME) \
      ::hx::TLSData<TYPE,true> NAME;
   #define EXTERN_TLS_DATA(TYPE,NAME) \
      extern ::hx::TLSData<TYPE> NAME;
   #define EXTERN_FAST_TLS_DATA(TYPE,NAME) \
      extern ::hx::TLSData<TYPE,true> NAME;


  #endif
#else // not HX_WINDOWS

#include <pthread.h>

#if !defined(HXCPP_NO_FAST_TLS) && !defined(HXCPP_THREAD_LOCAL) && !defined(HXCPP_TLS_OWNER)
   #if defined(__linux__) && !defined(ANDROID) && !defined(__ANDROID__) && !defined(EMSCRIPTEN)
      #define HXCPP_THREAD_LOCAL
   #elif (defined(ANDROID) || defined(__ANDROID__)) && (defined(__aarch64__) || defined(__x86_64__))
      #define HXCPP_TLS_OWNER
   #endif
#endif

namespace hx
{

template<typename DATA,bool FAST=false>
struct TLSData
{
   TLSData()
   {
      pthread_key_create(&mSlot, 0);
   }
   DATA *Get()
   {
      return (DATA *)pthread_getspecific(mSlot);
   }
   void Set(DATA *inData)
   {
      pthread_setspecific(mSlot,inData);
   }
   inline DATA *operator=(DATA *inData)
   {
      pthread_setspecific(mSlot,inData);
      return inData;
   }
   inline operator DATA *() { return (DATA *)pthread_getspecific(mSlot); }

   pthread_key_t mSlot;
};

#ifdef HXCPP_TLS_OWNER
inline void *currentThreadPointer()
{
   void *result;
   #if defined(__aarch64__)
   __asm__("mrs %0, tpidr_el0" : "=r"(result));
   #elif defined(__x86_64__)
   __asm__("mov %%fs:0, %0" : "=r"(result));
   #else
   #error "HXCPP_TLS_OWNER needs arm64 or x86_64"
   #endif
   return result;
}

template<typename DATA>
struct OwnedTLSData
{
   OwnedTLSData()
   {
      pthread_key_create(&mSlot, onThreadExit);
   }

   inline DATA *operator=(DATA *inData)
   {
      pthread_setspecific(mSlot,inData);
      void *self = currentThreadPointer();
      if (inData)
      {
         void *nobody = 0;
         if (__atomic_load_n(&sOwner.thread,__ATOMIC_ACQUIRE)==self ||
             __atomic_compare_exchange_n(&sOwner.thread,&nobody,self,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE))
            sOwner.data = inData;
      }
      else
         release(self);
      return inData;
   }

   inline operator DATA *()
   {
      if (__builtin_expect(__atomic_load_n(&sOwner.thread,__ATOMIC_RELAXED)==currentThreadPointer(),1))
         return sOwner.data;
      return (DATA *)pthread_getspecific(mSlot);
   }

   static void release(void *inThread)
   {
      if (__atomic_load_n(&sOwner.thread,__ATOMIC_ACQUIRE)==inThread)
      {
         sOwner.data = 0;
         __atomic_store_n(&sOwner.thread,(void *)0,__ATOMIC_RELEASE);
      }
   }

   static void onThreadExit(void *)
   {
      release(currentThreadPointer());
   }

   pthread_key_t mSlot;
   struct Owner
   {
      void *thread;
      DATA *data;
   };
   static Owner sOwner;
};

template<typename DATA> typename OwnedTLSData<DATA>::Owner OwnedTLSData<DATA>::sOwner = { 0, 0 };
#endif

} // end namespace hx


#endif



#ifdef HX_WINRT

#define DECLARE_TLS_DATA(TYPE,NAME) \
   __declspec(thread) TYPE * NAME = nullptr;
#define DECLARE_FAST_TLS_DATA(TYPE,NAME) \
   __declspec(thread) TYPE * NAME = nullptr;
#define EXTERN_TLS_DATA(TYPE,NAME) \
   __declspec(thread) extern TYPE * NAME;
#define EXTERN_FAST_TLS_DATA(TYPE,NAME) \
   __declspec(thread) extern TYPE * NAME;

#else

#define DECLARE_TLS_DATA(TYPE,NAME) \
   ::hx::TLSData<TYPE> NAME;
#define EXTERN_TLS_DATA(TYPE,NAME) \
   extern ::hx::TLSData<TYPE> NAME;

#if defined(HXCPP_THREAD_LOCAL)

#define DECLARE_FAST_TLS_DATA(TYPE,NAME) \
   __thread TYPE *NAME __attribute__((tls_model("initial-exec"))) = 0;
#define EXTERN_FAST_TLS_DATA(TYPE,NAME) \
   extern __thread TYPE *NAME __attribute__((tls_model("initial-exec")));

#elif defined(HXCPP_TLS_OWNER)

#define DECLARE_FAST_TLS_DATA(TYPE,NAME) \
   ::hx::OwnedTLSData<TYPE> NAME;
#define EXTERN_FAST_TLS_DATA(TYPE,NAME) \
   extern ::hx::OwnedTLSData<TYPE> NAME;

#else

#define DECLARE_FAST_TLS_DATA(TYPE,NAME) \
   ::hx::TLSData<TYPE,true> NAME;
#define EXTERN_FAST_TLS_DATA(TYPE,NAME) \
   extern ::hx::TLSData<TYPE,true> NAME;

#endif

#endif




#endif

#endif
