#include "mosh.h"
#include <stdlib.h>
#include <string.h>
#include <limits.h>

enum { BLOCK=16, SCALE=4, RADIUS=40 };
static int imin(int a,int b){return a<b?a:b;}
static int imax(int a,int b){return a>b?a:b;}
static int clamp(int a,int l,int h){return imax(l,imin(h,a));}
static int lum(const uint8_t *p,unsigned b){return b==1?p[0]:(p[0]+2*p[1]+p[2])/4;}
static void copyrows(uint8_t *d,size_t ds,const uint8_t *s,size_t ss,size_t n,unsigned rows){
    for(unsigned y=0;y<rows;y++)if(d+y*ds!=s+y*ss)memcpy(d+y*ds,s+y*ss,n);
}
void mosh_free(Mosh *m){
    free(m->previous);free(m->history);free(m->previousUV);free(m->historyUV);free(m->previousLow);free(m->currentLow);memset(m,0,sizeof *m);
}
static int valid(Mosh *m,unsigned w,unsigned h,unsigned b,const uint8_t *s,size_t ss,const uint8_t *uv,size_t us){
    return m&&s&&w&&h&&w<=4096&&h<=4096&&(b==1||b==4)&&ss>=(size_t)w*b&&
           (b==4||(uv&&!(w&1)&&!(h&1)&&us>=w));
}
static int allocate(Mosh *m,unsigned w,unsigned h,unsigned b){
    if(m->w==w&&m->h==h&&m->bpp==b&&m->previous)return 1;
    mosh_free(m);size_t n=(size_t)w*h*b,q=(size_t)((w+3)/4)*((h+3)/4);
    m->previous=malloc(n);m->history=malloc(n);m->previousLow=malloc(q);m->currentLow=malloc(q);
    if(b==1)m->historyUV=malloc((size_t)w*h/2);
    if(!m->previous||!m->history||!m->previousLow||!m->currentLow||(b==1&&!m->historyUV)){mosh_free(m);return 0;}
    m->w=w;m->h=h;m->bpp=b;return 1;
}
// True downsampled brightness: makes range search robust to fine sensor noise.
static void lowpass(uint8_t *q,const uint8_t *s,size_t stride,int w,int h,unsigned b){
    int qw=(w+3)/4;
    for(int y=0;y<h;y+=4)for(int x=0;x<w;x+=4){
        unsigned total=0,n=0;
        for(int j=y;j<imin(y+4,h);j++)for(int i=x;i<imin(x+4,w);i++){total+=(unsigned)lum(s+j*stride+i*b,b);n++;}
        q[(y/4)*qw+x/4]=(uint8_t)((total+n/2)/n);
    }
}
int mosh_prime(Mosh *m,unsigned w,unsigned h,unsigned b,const uint8_t *s,size_t ss,const uint8_t *uv,size_t us){
    if(!valid(m,w,h,b,s,ss,uv,us)||!allocate(m,w,h,b))return 0;
    size_t r=(size_t)w*b;
    copyrows(m->previous,r,s,ss,r,h);copyrows(m->history,r,s,ss,r,h);
    lowpass(m->previousLow,s,ss,(int)w,(int)h,b);
    if(b==1)copyrows(m->historyUV,w,uv,us,w,h/2);
    return 1;
}
typedef struct {int x,y,cost;} Vector;
static int low_cost(const uint8_t *a,const uint8_t *p,int qw,int qh,int x,int y,int bw,int bh,int dx,int dy){
    if(x+dx<0||y+dy<0||x+dx+bw>qw||y+dy+bh>qh)return INT_MAX;
    int sum=0;
    for(int j=0;j<bh;j++)for(int i=0;i<bw;i++)sum+=abs(a[(y+j)*qw+x+i]-p[(y+j+dy)*qw+x+i+dx]);
    // Small preference for zero displacement on textureless areas.
    return sum+abs(dx)+abs(dy);
}
static int full_cost(const uint8_t *a,size_t as,const uint8_t *p,size_t ps,unsigned b,
                     int w,int h,int x,int y,int bw,int bh,int dx,int dy){
    if(x+dx<0||y+dy<0||x+dx+bw>w||y+dy+bh>h)return INT_MAX;
    int sum=0;
    for(int j=1;j<bh;j+=3)for(int i=1;i<bw;i+=3)
        sum+=abs(lum(a+(y+j)*as+(x+i)*b,b)-lum(p+(y+j+dy)*ps+(x+i+dx)*b,b));
    return sum+(abs(dx)+abs(dy))/2;
}
static Vector motion(Mosh *m,const uint8_t *s,size_t stride,int x,int y,int bw,int bh){
    int w=(int)m->w,h=(int)m->h,b=(int)m->bpp,qw=(w+3)/4,qh=(h+3)/4;
    int qx=x/4,qy=y/4,qbw=(bw+3)/4,qbh=(bh+3)/4;
    int zero=low_cost(m->currentLow,m->previousLow,qw,qh,qx,qy,qbw,qbh,0,0);
    // A nearly unchanged camera patch must stay still, not slowly wander.
    if(zero<=2*qbw*qbh)return (Vector){0,0,zero};
    Vector best={0,0,zero};
    Vector shortlist[6];for(int k=0;k<6;k++)shortlist[k]=(Vector){0,0,INT_MAX};
    for(int dy=-RADIUS/SCALE;dy<=RADIUS/SCALE;dy++)for(int dx=-RADIUS/SCALE;dx<=RADIUS/SCALE;dx++){
        int cost=low_cost(m->currentLow,m->previousLow,qw,qh,qx,qy,qbw,qbh,dx,dy);
        if(cost<shortlist[5].cost){
            int k=5;while(k>0&&cost<shortlist[k-1].cost){shortlist[k]=shortlist[k-1];k--;}
            shortlist[k]=(Vector){dx,dy,cost};
        }
    }
    int cx=0,cy=0;
    size_t ps=(size_t)w*b;
    best=(Vector){0,0,full_cost(s,stride,m->previous,ps,(unsigned)b,w,h,x,y,bw,bh,0,0)};
    int base=best.cost;
    // The small exact search catches normal hand and face motion. Several coarse
    // candidates cover fast movement and avoid aliasing from the downsampled view.
    for(int dy=-8;dy<=8;dy+=2)for(int dx=-8;dx<=8;dx+=2){
        int cost=full_cost(s,stride,m->previous,ps,(unsigned)b,w,h,x,y,bw,bh,dx,dy);
        if(cost<best.cost)best=(Vector){dx,dy,cost};
    }
    for(int k=0;k<6;k++){
        if(shortlist[k].cost==INT_MAX)break;
        cx=shortlist[k].x*4;cy=shortlist[k].y*4;
        for(int dy=cy-2;dy<=cy+2;dy+=2)for(int dx=cx-2;dx<=cx+2;dx+=2){
            int cost=full_cost(s,stride,m->previous,ps,(unsigned)b,w,h,x,y,bw,bh,dx,dy);
            if(cost<best.cost)best=(Vector){dx,dy,cost};
        }
    }
    if(b==4){
        cx=best.x;cy=best.y;
        for(int dy=cy-1;dy<=cy+1;dy++)for(int dx=cx-1;dx<=cx+1;dx++){
            int cost=full_cost(s,stride,m->previous,ps,(unsigned)b,w,h,x,y,bw,bh,dx,dy);
            if(cost<best.cost)best=(Vector){dx,dy,cost};
        }
    }
    // Avoid unreliable movement when a candidate barely improves on a stationary match.
    if(best.cost+imax(3,base/20)>=base)return (Vector){0,0,base};
    return best;
}
int mosh_frame(Mosh *m,unsigned w,unsigned h,unsigned b,const uint8_t *s,size_t ss,const uint8_t *uv,size_t us,
               uint8_t *d,size_t ds,uint8_t *duv,size_t dus,int active){
    if(!valid(m,w,h,b,s,ss,uv,us)||!d||ds<(size_t)w*b||(b==1&&(!duv||dus<w)))return 0;
    size_t r=(size_t)w*b;
    int fresh=m->w!=w||m->h!=h||m->bpp!=b||!m->previous;
    if(!active||fresh){
        if(!mosh_prime(m,w,h,b,s,ss,uv,us))return 0;
        copyrows(d,ds,s,ss,r,h);if(b==1)copyrows(duv,dus,uv,us,w,h/2);return 1;
    }
    lowpass(m->currentLow,s,ss,(int)w,(int)h,b);
    for(int y=0;y<(int)h;y+=BLOCK)for(int x=0;x<(int)w;x+=BLOCK){
        int bw=imin(BLOCK,(int)w-x),bh=imin(BLOCK,(int)h-y);
        Vector v=motion(m,s,ss,x,y,bw,bh);
        // Motion vectors advance the CORRUPTED reference, not the current camera colors.
        // No residual, alpha mixing, decay, or keyframe refresh occurs while active.
        int px=clamp(x+v.x,0,(int)w-bw),py=clamp(y+v.y,0,(int)h-bh);
        for(int j=0;j<bh;j++)memcpy(d+(y+j)*ds+(size_t)x*b,m->history+(py+j)*r+(size_t)px*b,(size_t)bw*b);
        if(b==1)for(int j=0;j<bh/2;j++)memcpy(duv+(y/2+j)*dus+x,m->historyUV+(py/2+j)*w+px,(size_t)bw);
    }
    copyrows(m->previous,r,s,ss,r,h);copyrows(m->history,r,d,ds,r,h);
    if(b==1)copyrows(m->historyUV,w,duv,dus,w,h/2);
    uint8_t *temp=m->previousLow;m->previousLow=m->currentLow;m->currentLow=temp;
    return 1;
}
