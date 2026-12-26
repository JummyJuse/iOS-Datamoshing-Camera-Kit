#ifndef MOSH_H
#define MOSH_H
#include <stdint.h>
#include <stddef.h>
typedef struct {
    unsigned w,h,bpp;
    uint8_t *previous,*history,*previousUV,*historyUV;
} Mosh;
void mosh_free(Mosh *m);
// BGRA (bpp=4) or NV12 (bpp=1, UV supplied). Returns 1 on success.
int mosh_frame(Mosh *m, unsigned w,unsigned h,unsigned bpp,
 const uint8_t *src,size_t stride,const uint8_t *uv,size_t uvstride,
 uint8_t *dst,size_t outstride,uint8_t *outuv,size_t outuvstride,int active);
#endif
