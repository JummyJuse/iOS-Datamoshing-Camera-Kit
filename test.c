#include "mosh.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
static void persistent(void){
 Mosh m={0};unsigned w=32,h=32;unsigned char a[4096],d[4096],uv[512],duv[512];
 memset(a,20,sizeof a);memset(uv,120,sizeof uv);
 assert(mosh_prime(&m,w,h,4,a,128,NULL,0));
 memset(a,200,sizeof a);
 for(int k=0;k<180;k++){
  assert(mosh_frame(&m,w,h,4,a,128,NULL,0,d,128,NULL,0,1));
  for(size_t i=0;i<sizeof d;i++)assert(d[i]==20);
 }
 assert(mosh_frame(&m,w,h,4,a,128,NULL,0,d,128,NULL,0,0));assert(!memcmp(a,d,sizeof a));
 assert(mosh_frame(&m,w,h,1,a,32,uv,32,d,32,duv,32,0));
 memset(a,10,sizeof a);memset(uv,220,sizeof uv);
 for(int k=0;k<100;k++){
  assert(mosh_frame(&m,w,h,1,a,32,uv,32,d,32,duv,32,1));
  for(size_t i=0;i<1024;i++)assert(d[i]==200);
  for(size_t i=0;i<512;i++)assert(duv[i]==120);
 }
 assert(!mosh_frame(&m,31,h,1,a,32,uv,32,d,32,duv,32,1));mosh_free(&m);
}
static unsigned char pattern(int x,int y){return (unsigned char)(40+((x*17+y*31+(x/7)*(y/5)*13)&127));}
static void pixel(unsigned char *p,int x,int y,int swap){
 unsigned char g=pattern(x,y);p[0]=swap?160:20;p[1]=g;p[2]=swap?20:160;p[3]=255;
}
static void motion_test(void){
 enum{W=128,H=96};Mosh m={0};unsigned char a[W*H*4],d[W*H*4],seed[W*H*4];
 for(int y=0;y<H;y++)for(int x=0;x<W;x++)pixel(seed+(y*W+x)*4,x,y,0);
 assert(mosh_prime(&m,W,H,4,seed,W*4,NULL,0));
 for(int y=0;y<H;y++)for(int x=0;x<W;x++)pixel(a+(y*W+x)*4,x-6,y-4,1);
 assert(mosh_frame(&m,W,H,4,a,W*4,NULL,0,d,W*4,NULL,0,1));
 int good=0,total=0;
 for(int y=16;y<H-16;y++)for(int x=16;x<W-16;x++){
  const unsigned char *p=d+(y*W+x)*4;
  assert(p[0]==20&&p[2]==160); // absolutely no new camera color
  if(p[1]==pattern(x-6,y-4))good++;
  total++;
 }
 printf("Translated texture matched %.1f%% of interior pixels\n",100.0*good/total);
 assert(good>total*8/10);
 unsigned char stopped[sizeof d];memcpy(stopped,d,sizeof d);
 for(int k=0;k<20;k++)assert(mosh_frame(&m,W,H,4,a,W*4,NULL,0,d,W*4,NULL,0,1));
 assert(!memcmp(stopped,d,sizeof d));mosh_free(&m);
}
int main(void){persistent();motion_test();puts("PASS: permanent BGRA/NV12 color hold, real displacement, no drift, reset and validation");}
