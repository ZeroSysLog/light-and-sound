/* DIE PRESS | FLYBACK II REAL. 150 bpm, 50 bars, 48 kHz.
   A single machine changes gear at the top of the flight. */
#include "score.h"
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <string.h>

enum { Hz=48000, Tick=4800, Beat=4*Tick, End=200*Beat };
enum { Ram, Return, Air, Shear, Plate, Motor, Flywheel };
typedef float Pair[2];
static Pair print[End], room[End];
static pthread_once_t once=PTHREAD_ONCE_INIT;
static uint32_t seed=371;
static float wave(float p) { return sinf(6.2831853f*p); }
static float sat(float x) { return x/sqrtf(1+x*x); }
static float ramp(float x) { return fminf(1,fmaxf(x,0)); }

// One impulse may drive the whole plate, a strip of sheet metal or a valve.
// Do not send the low piston cycle to the side walls.
static void hit(int at,int voice,float pitch,float volume,float pan,float decay){
    float lo=0,hi=0;
    int n=(int)(6*Hz/decay);
    if(voice==Return)n=Tick;
    if(n>End-at)n=End-at;
    for(int j=0;j<n;j++){
        int i=at+j;
        float t=j/(float)Hz, e=expf(-decay*t), p=pitch*t;
        seed=1664525u*seed+1013904223u;
        float raw=(int32_t)seed*(1.f/2147483648.f);
        hi+=.73f*(raw-hi);
        lo+=(voice==Air?.46f:.085f)*(hi-lo);
        float grit=hi-lo, edge=expf(-112*t), x;
        if(voice==Ram){
            // Two stages of pitch fall, first the hammer, then the shell.
            p+=1.95f*(1-expf(-44*t))+.51f*(1-expf(-450*t));
            x=sat((2.2f+3*edge)*wave(p)+.35f*wave(2*p)+grit*edge*2);
        }else if(voice==Return){
            x=sat(1.7f*wave(p+.106f*e*wave(3*p))+.58f*wave(2*p)+.2f*wave(5*p));
            x*=ramp(j/120.f)*ramp((n-j)/680.f);
        }else if(voice==Air){
            x=2.4f*grit+.24f*wave(p+.19f*wave(p*1.37f));
        }else if(voice==Shear){
            float snaps=t<.031f?expf(-182*fmodf(t,.010f)):0;
            x=sat((1.5f+2*snaps)*grit+.58f*wave(p+.42f*(1-edge))*e);
        }else if(voice==Plate){
            // Asymmetric partials ring after the short, noisy impact.
            x=wave(p)+.58f*wave(1.479f*p)+.54f*wave(2.711f*p)*e+
              .42f*wave(4.57f*p)*e+1.3f*grit*edge;
        }else if(voice==Motor){
            float mod=wave(2.013f*p)+.66f*wave(5.67f*p);
            x=sat(1.9f*wave(p+(.11f+.72f*e*e)*mod)+.48f*wave(1.494f*p));
        }else{
            // A slow run-up into the brake, a faster spin-down on release.
            float u=j/(float)n, f=p*(.48f+.7f*u);
            if(pitch<0){ f=p*(1.3f-.52f*u); u=1-u; }
            x=wave(f+.38f*wave(f*3.1f))+.53f*wave(1.012f*f)+grit*.9f;
            e=u*u*ramp((n-j)/1700.f)*ramp(j/800.f);
            pan=.74f*wave(u*2);
        }
        float y=volume*x*e*ramp(j/30.f)*ramp((n-j)/185.f);
        for(int k=0;k<2;k++){
            float v=y*(1+(k?pan:-pan));
            print[i][k]+=v;
            if(voice>=Air)room[i][k]+=v;
        }
    }
}

static void stamp(void){
    for(int b=0;b<=196;b++){
        int at=b*Beat, bar=b/4, drop=b>=136;
        int fill=b==31||b==63||b==95||b==151||b==167||b==183;
        if(b<104||drop){
            if(!fill) hit(at,Ram,49,b%4?.66f:.73f,0,b==196?3:7.3f);
            if(b==196)break;
            if(b&1)hit(at+52,Shear,183,.23f,-.125f,20);
            if(!fill){
                // Syncopated return stroke. The bass is centered.
                float f=(bar%8==7?46.25f:49);
                for(int s=1;s<=3;s++){
                    float a=s==2?.554f:s==1?.153f:.234f;
                    if(drop && s==3)a*=1.34f;
                    if(b>=96&&!drop&&s!=2)a*=.4f;
                    if(s==3&&(b&3)==3)f*=1.5f;
                    if(b>=8||s==2)hit(at+s*Tick,Return,f,a,0,11);
                }
                hit(at+2*Tick,Air,6320,.16f,.28f,b<16?32:16);
                if(b>=8)hit(at+Tick+140,Air,5180,.077f,-.61f,62);
                if(b>=32)hit(at+3*Tick+111,Air,4197,.094f,-.43f,47);
            }else for(int s=0;s<4;s++)hit(at+s*Tick,Shear,180+s*31,.11f+.045f*s,.2f*s-.3f,29);
        }
        // The 3+3+2 cycle locks to the pistons or turns against them.
        int gap=b>=104&&b<136;
        for(int s=0;s<4;s++){
            int pos=4*(b&3)+s;
            if(b==135)continue;
            if(b>=104&&b<112&&pos%8)continue;
            if(((bar/4&1?0x2529:0x4949)>>pos)&1){
                int shift=(b/8+s+drop)&3;
                float ratio=shift==0?1.5f:shift==2?1.05946f:1;
                float pan=pos&1?.54f:-.51f;
                hit(at+s*Tick,Plate,(gap?294:392)*ratio,s?.113f:.139f,pan,gap?6:21);
                if((b>=16&&b<96)||drop||gap){
                    float f=(drop?98:b>=64?196:147)*ratio;
                    hit(at+s*Tick,Motor,f,drop?.198f:.142f,-pan*.4f,gap?4:drop?10:15);
                }
            }
        }
        if(gap&&b<135){
            int div=b<112?0:b<124?2:b<132?4:8;
            float u=(b-104)/31.f;
            for(int j=0;j<div;j++)hit(at+j*Beat/div,Shear,163+180*u,.055f+.14f*u,
                                       (j&1?.35f:-.35f)*u,15+30*u);
            if(!(b&3))hit(at,Motor,73.5f,.19f,0,1.9f);
        }
    }
    for(int direction=0;direction<2;direction++)
        for(int i=0;i<3;i++)
            hit((direction?184:16)*Beat+i*Tick,Plate,294+147*i,.19f,
                (direction?-.69f:.69f)*(i-1),9);
    const unsigned char marks[]={0,16,32,64,96,104,136,152,168,184,196};
    for(unsigned m=0;m<sizeof marks;m++){
        int b=marks[m], cut=b==136, length=cut?15:4;
        int at=b*Beat;
        if(b)hit(at-(length+cut)*Beat,Flywheel,184,.095f,0,15.f/length);
        hit(at,Flywheel,-132,cut?.162f:.106f,0,cut?2.5f:6);
        hit(at,Plate,147,.152f,.15f,2.9f);
    }
}

// Cross-coupled reflections from two short walls plus a dotted-eighth echo.
static void compose(void){
    stamp();
    float hp[2]={0}, lp[2]={0}, dc[2]={0}, air[2]={0}, high[2]={0};
    for(int i=0;i<End;i++){
        float stop=1-.96f*ramp((i-135*Beat)/840.f)*ramp((136*Beat-i)/90.f);
        float fade=ramp((End-i-1)/40200.f);
        for(int k=0;k<2;k++){
            int a=i-(k?1709:2287), b=i-3*Tick;
            float v=(a<0?0:.64f*room[a][1-k])+(b<0?0:.27f*room[b][k]);
            lp[k]+=.43f*(v-lp[k]);
            hp[k]+=.032f*(lp[k]-hp[k]);
            float echo=lp[k]-hp[k];
            room[i][k]+=echo;
            float x=print[i][k]+.61f*echo;
            dc[k]+=.00275f*(x-dc[k]);
            air[k]+=.68f*(sat(1.43f*(x-dc[k]))-air[k]);
            high[k]+=.72f*(air[k]-high[k]);
            print[i][k]=.88f*high[k]*stop*fade;
        }
    }
}
void score_render(float *out,unsigned frames,unsigned rate,unsigned long long first){
    if(rate==Hz&&frames&&first<End){
        pthread_once(&once,compose);
        unsigned n=End-(unsigned)first;
        if(n>frames)n=frames;
        memcpy(out,print[first],n*sizeof(Pair));
        frames-=n;
        out+=n*2;
    }
    if(frames)memset(out,0,frames*sizeof(Pair));
}
