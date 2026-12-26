#include "mosh.h"
#include <stdlib.h>
#include <string.h>
#include <limits.h>
void mosh_free(Mosh *m){free(m->previous);free(m->history);free(m->previousUV);free(m->historyUV);memset(m,0,sizeof *m);}
static unsigned min(unsigned a,unsigned b){return a<b?a:b;}
static int lum(const uint8_t *p,unsigned b){return b==1?p[0]:(p[0]+2*p[1]+p[2])/4;}
static void copyrows(uint8_t *d,size_t ds,const uint8_t *s,size_t ss,unsigned n,unsigned rows){for(unsigned y=0;y<rows;y++)memcpy(d+y*ds,s+y*ss,n);}
int mosh_frame(Mosh *m,unsigned w,unsigned h,unsigned b,const uint8_t *s,size_t ss,const uint8_t *uv,size_t us,uint8_t *d,size_t ds,uint8_t *duv,size_t dus,int active){
 if(!m||!s||!d||!w||!h||w>4096||h>4096||(b!=1&&b!=4)||ss<(size_t)w*b||ds<(size_t)w*b)return 0;
 if(b==1&&(!uv||!duv||(w&1)||(h&1)||us<w||dus<w))return 0;
 size_t r=(size_t)w*b,n=r*h; int fresh=0;
 if(m->w!=w||m->h!=h||m->bpp!=b||!m->previous||!m->history){
  mosh_free(m);m->previous=malloc(n);m->history=malloc(n);
  if(b==1){m->previousUV=malloc((size_t)w*h/2);m->historyUV=malloc((size_t)w*h/2);}
  if(!m->previous||!m->history||(b==1&&(!m->previousUV||!m->historyUV))){mosh_free(m);return 0;}
  m->w=w;m->h=h;m->bpp=b;fresh=1;
 }
 if(!active||fresh){copyrows(d,ds,s,ss,(unsigned)r,h);if(b==1)copyrows(duv,dus,uv,us,w,h/2);}
 else for(unsigned y=0;y<h;y+=16)for(unsigned x=0;x<w;x+=16){
  unsigned bw=min(16,w-x),bh=min(16,h-y);int bx=0,by=0;unsigned best=UINT_MAX;
  // Coarse block motion from current frame to previous raw frame.
  for(int dy=-8;dy<=8;dy+=4)for(int dx=-8;dx<=8;dx+=4){
   int xx=(int)x+dx,yy=(int)y+dy;
   if(xx<0||yy<0||xx+(int)bw>(int)w||yy+(int)bh>(int)h)continue;
   unsigned cost=(unsigned)(abs(dx)+abs(dy))*2;
   for(unsigned j=0;j<bh;j+=4)for(unsigned i=0;i<bw;i+=4){
    int a=lum(s+(y+j)*ss+(x+i)*b,b),v=lum(m->previous+(yy+j)*r+(xx+i)*b,b);cost+=(unsigned)abs(a-v);
   }
   if(cost<best){best=cost;bx=dx;by=dy;}
  }
  unsigned blend= (bx||by)? 22:6;
  for(unsigned j=0;j<bh;j++)for(unsigned i=0;i<bw;i++){
   uint8_t *o=d+(y+j)*ds+(x+i)*b;
   const uint8_t *a=s+(y+j)*ss+(x+i)*b,*p=m->history+((int)y+by+j)*r+((int)x+bx+i)*b;
   for(unsigned k=0;k<b;k++)o[k]=(b==4&&k==3)?a[k]:(uint8_t)((p[k]*(256-blend)+a[k]*blend+128)>>8);
  }
  if(b==1)for(unsigned j=0;j<bh/2;j++)for(unsigned i=0;i<bw;i++){
   uint8_t a=uv[(y/2+j)*us+x+i],p=m->historyUV[((int)y/2+by/2+j)*w+(int)x+bx+i];
   duv[(y/2+j)*dus+x+i]=(uint8_t)((p*(256-blend)+a*blend+128)>>8);
  }
 }
 copyrows(m->previous,r,s,ss,(unsigned)r,h);copyrows(m->history,r,d,ds,(unsigned)r,h);
 if(b==1){copyrows(m->previousUV,w,uv,us,w,h/2);copyrows(m->historyUV,w,duv,dus,w,h/2);}
 return 1;
}
