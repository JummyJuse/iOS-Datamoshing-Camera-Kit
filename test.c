#include "mosh.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
int main(void){
 Mosh m={0}; unsigned w=32,h=32; unsigned char a[4096],d[4096],uv[512],duv[512];
 memset(a,20,sizeof a);memset(uv,120,sizeof uv);
 assert(mosh_frame(&m,w,h,4,a,128,0,0,d,128,0,0,0));assert(!memcmp(a,d,sizeof a));
 memset(a,200,sizeof a);assert(mosh_frame(&m,w,h,4,a,128,0,0,d,128,0,0,1));assert(d[0]>20&&d[0]<200&&d[3]==200);
 assert(mosh_frame(&m,w,h,4,a,128,0,0,d,128,0,0,0));assert(!memcmp(a,d,sizeof a));
 assert(mosh_frame(&m,w,h,1,a,32,uv,32,d,32,duv,32,0));assert(!memcmp(uv,duv,512));
 memset(a,10,sizeof a);memset(uv,220,sizeof uv);
 assert(mosh_frame(&m,w,h,1,a,32,uv,32,d,32,duv,32,1));assert(d[0]>10&&d[0]<200);assert(duv[0]>120&&duv[0]<220);
 assert(!mosh_frame(&m,31,h,1,a,32,uv,32,d,32,duv,32,1));mosh_free(&m);
 puts("PASS: BGRA and NV12 passthrough, feedback, format switch, invalid dimensions");
}
