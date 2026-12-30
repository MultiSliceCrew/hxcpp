#include "GcRegCapture.h"

#if defined(HXCPP_CAPTURE_GNU) // {

namespace hx {

#if defined(__has_feature)
  #if __has_feature(address_sanitizer) || __has_feature(thread_sanitizer)
  __attribute__((no_sanitize("address","thread")))
  #endif
#endif
__attribute__((noinline)) void CaptureRegisters(RegisterCaptureBuffer &outBuffer, void *inTopOfStack)
{
   void **regs = outBuffer.regs;
   #if defined(__aarch64__)
   __asm__ volatile(
      "stp x19, x20, [%0]\n\t"
      "stp x21, x22, [%0, #16]\n\t"
      "stp x23, x24, [%0, #32]\n\t"
      "stp x25, x26, [%0, #48]\n\t"
      "stp x27, x28, [%0, #64]\n\t"
      "stp d8, d9, [%0, #80]\n\t"
      "stp d10, d11, [%0, #96]\n\t"
      "stp d12, d13, [%0, #112]\n\t"
      "stp d14, d15, [%0, #128]\n\t"
      : : "r"(regs) : "memory");
   #else
   __asm__ volatile(
      "movq %%rbx, (%0)\n\t"
      "movq %%rbp, 8(%0)\n\t"
      "movq %%r12, 16(%0)\n\t"
      "movq %%r13, 24(%0)\n\t"
      "movq %%r14, 32(%0)\n\t"
      "movq %%r15, 40(%0)\n\t"
      : : "r"(regs) : "memory");
   #endif

   void **frame = (void **)__builtin_frame_address(0);
   void **top = (void **)inTopOfStack;
   const int count = (int)(sizeof(outBuffer.frames)/sizeof(outBuffer.frames[0]));
   for(int i=0;i<count;i++)
      outBuffer.frames[i] = !top || frame+i<top ? ((void * volatile *)frame)[i] : 0;
}

} // end namespace hx

#elif defined(HXCPP_CAPTURE_SETJMP) // } {

// Nothing

#elif defined(HXCPP_CAPTURE_x86) // }  {

#pragma optimize( "", off )


namespace hx {

void CaptureX86(RegisterCaptureBuffer &outBuffer)
{
   void *regEsi;
   void *regEdi;
   void *regEbx;
   #ifdef __GNUC__
   asm ("mov %%esi, %0\n\t" : "=r" (regEsi) );
   asm ("mov %%edi, %0\n\t" : "=r" (regEdi) );
   asm ("mov %%ebx, %0\n\t" : "=r" (regEbx) );
   #else
   __asm {
      mov regEsi, esi
      mov regEdi, edi
      mov regEbx, ebx
   }
   #endif
   outBuffer.esi = regEsi;
   outBuffer.edi = regEdi;
   outBuffer.ebx = regEbx;
}

} // end namespace hx

#elif defined(HXCPP_CAPTURE_x64) // } {

#if !defined(__GNUC__)
#include <windows.h>
#endif

namespace hx {

void CaptureX64(RegisterCaptureBuffer &outBuffer)
{
   #if !defined(__GNUC__)
      CONTEXT context;

      context.ContextFlags = CONTEXT_INTEGER;
      RtlCaptureContext(&context);

      outBuffer.rbx = (void *)context.Rbx;
      outBuffer.rbp = (void *)context.Rbp;
      outBuffer.rdi = (void *)context.Rdi;
      outBuffer.r12 = (void *)context.R12;
      outBuffer.r13 = (void *)context.R13;
      outBuffer.r14 = (void *)context.R14;
      outBuffer.r15 = (void *)context.R15;
      memcpy(outBuffer.xmm, &context.Xmm0, sizeof(outBuffer.xmm));
   #else
      void *regBx;
      void *regBp;
      void *regDi;
      void *reg12;
      void *reg13;
      void *reg14;
      void *reg15;
      asm ("movq %%rbx, %0\n\t" : "=r" (regBx) );
      asm ("movq %%rbp, %0\n\t" : "=r" (regBp) );
      asm ("movq %%rdi, %0\n\t" : "=r" (regDi) );
      asm ("movq %%r12, %0\n\t" : "=r" (reg12) );
      asm ("movq %%r13, %0\n\t" : "=r" (reg13) );
      asm ("movq %%r14, %0\n\t" : "=r" (reg14) );
      asm ("movq %%r15, %0\n\t" : "=r" (reg15) );
      outBuffer.rbx = regBx;
      outBuffer.rbp = regBp;
      outBuffer.r12 = reg12;
      outBuffer.r13 = reg13;
      outBuffer.r14 = reg14;
      outBuffer.r15 = reg15;
   #endif
}

} // end namespace hx


#elif defined(HXCPP_CAPTURE_ARM64) // } {

namespace hx {

void CaptureArm64(RegisterCaptureBuffer &outBuffer)
{
   void *regX19;
   void *regX20;
   void *regX21;
   void *regX22;
   void *regX23;
   void *regX24;
   void *regX25;
   void *regX26;
   void *regX27;
   void *regX28;
   asm ("mov %0, x19\n\t" : "=r" (regX19) );
   asm ("mov %0, x20\n\t" : "=r" (regX20) );
   asm ("mov %0, x21\n\t" : "=r" (regX21) );
   asm ("mov %0, x22\n\t" : "=r" (regX22) );
   asm ("mov %0, x23\n\t" : "=r" (regX23) );
   asm ("mov %0, x24\n\t" : "=r" (regX24) );
   asm ("mov %0, x25\n\t" : "=r" (regX25) );
   asm ("mov %0, x26\n\t" : "=r" (regX26) );
   asm ("mov %0, x27\n\t" : "=r" (regX27) );
   asm ("mov %0, x28\n\t" : "=r" (regX28) );
   outBuffer.x19 = regX19;
   outBuffer.x20 = regX20;
   outBuffer.x21 = regX21;
   outBuffer.x22 = regX22;
   outBuffer.x23 = regX23;
   outBuffer.x24 = regX24;
   outBuffer.x25 = regX25;
   outBuffer.x26 = regX26;
   outBuffer.x27 = regX27;
   outBuffer.x28 = regX28;
}

} // end namespace

#else // }  {

#include <string.h>

namespace hx {

// Put this function here so we can be reasonablly sure that "this" register and
// the 4 registers that may be used to pass args are on the stack.
int RegisterCapture::Capture(int *inTopOfStack,int **inBuf,int &outSize,int inMaxSize, int *inBottom)
{
	int size = ( (char *)inTopOfStack - (char *)inBottom )/sizeof(void *);
	if (size>inMaxSize)
		size = inMaxSize;
	outSize = size;
	if (size>0)
	   memcpy(inBuf,inBottom,size*sizeof(void*));
	return 1;
}


RegisterCapture *gRegisterCaptureInstance = 0;
RegisterCapture *RegisterCapture::Instance()
{
	if (!gRegisterCaptureInstance)
		gRegisterCaptureInstance = new RegisterCapture();
	return gRegisterCaptureInstance;
}

} // end namespace hx

#endif // }

