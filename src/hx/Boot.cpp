#include <hxcpp.h>
#include <hxMath.h>

#if defined(__GLIBC__)
#include <malloc.h>
#include <stdlib.h>
#endif

#ifdef HX_WINRT
#include<Roapi.h>
#endif
namespace hx
{

void Boot()
{
   //__hxcpp_enable(false);
   #if defined(__GLIBC__) && !defined(HXCPP_KEEP_MALLOC_DEFAULTS)
   if (!getenv("MALLOC_MMAP_THRESHOLD_"))
      mallopt(M_MMAP_THRESHOLD, 128 * 1024);
   if (!getenv("MALLOC_TRIM_THRESHOLD_"))
      mallopt(M_TRIM_THRESHOLD, 128 * 1024);
   #endif

   #ifdef HX_WINRT
   HRESULT hr = ::RoInitialize(  RO_INIT_MULTITHREADED );
   #endif

	#ifdef GPH
	 setvbuf( stdout , 0 , _IONBF , 0 );
	 setvbuf( stderr , 0 , _IONBF , 0 );
	#endif

   __hxcpp_stdlibs_boot();
   Object::__boot();
	Dynamic::__boot();
	hx::Class_obj::__boot();
	String::__boot();
	Anon_obj::__boot();
	ArrayBase::__boot();
	EnumBase_obj::__boot();
   Math_obj::__boot();
}

}


