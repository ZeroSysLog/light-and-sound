#include "score.h"
#include <math.h>
#include <stdint.h>
#include <string.h>

/* FLYBACK: 144 BPM, 48 bars. Times below count from zero. One beat is
   exactly 20,000 frames. Reconstruct the echoes from the score itself so
   skipping to a shot has the same phase and stereo field as a full run. */
enum { Rate=48000, Step=5000, Beat=Step*4, End=Beat*192 };
static float sat(float x) {return fminf(1,fmaxf(0,x));}
static float ramp(float x) {x=sat(x);return x*x*(3-2*x);}
static float wave(float x) {return sinf(6.2831853f*x);}
static float soft(float x) {return x/sqrtf(1+x*x);}
static float decay(float x) {
    x=fmaxf(0,1-x*(1.f/32));
    x*=x;x*=x;x*=x;x*=x;return x*x;
}
static float rand1(uint32_t i) {
    i*=0x9e3779b9u;i^=i>>16;i*=0x21f0aaadu;i^=i>>15;
    return (float)(i>>8)*(1.f/8388608)-1;
}
/* Linear noise at a variable spectral cutoff, indexed in samples. */
static float air(float f) {
    unsigned i=(unsigned)f;
    float a=rand1(i);
    return a+(rand1(i+1)-a)*(f-i);
}
static float thump(float t) {
    float p=46.25f*t+2.24f*(1-decay(t*61))+.44f*(1-decay(t*1290));
    float body=wave(p)+.17f*wave(2*p)*decay(t*26);
    return soft(body*(1.82f+1.35f*decay(t*46)))*decay(t*6.4f);
}

static void frame(float *out, unsigned i) {
    int b=i/Beat, s=i/Step, j=s&3, bar=b>>2;
    float t=(i%Beat)*(1.f/Rate), u=(i%Step)*(1.f/Rate);
    float beats=b+t*2.4f;
    float drive=ramp((beats-7)*.0625f);
    float climb=ramp((beats-62)*.03125f);
    float thin=ramp((beats-96)*.03125f)*(b<128);
    float drop=b>=128;
    float edge=.21f+.25f*drive+.52f*climb-.62f*thin;
    float gate=ramp((191-beats)*4);
    float hush=1-ramp((beats-125.6f)*2)*ramp((128-beats)*12);
    float weight=1-.86f*thin;
    int breakbeat=(b==126||b==127);
    float w=rand1(i), hp=w-rand1(i-1);
    float mid=0, side=0;

    /* Short descending kick and a separately ducked, phase-distorted sub.
       Open up the two ghost notes around the offbeat for the tower climb. */
    float kick=0;
    if(!breakbeat) {
        float tail=b==191?1:ramp((.214f-t)*13);
        kick=((1.18f+.54f*decay(t*39))*thump(t)*tail+.39f*w*decay(t*410))
              *ramp(t*4000)*weight;
        int rolling=(b>=64&&b<96)||drop;
        if(b>=16 && (j==2||j==3||(rolling&&j==1))) {
            float a=rolling?u:t-2.f*Step/Rate;
            float h=rolling?.103f:.207f;
            float base=(rolling&&b%16==15&&j==3)?41.2f:46.25f;
            float p=base*a+.041f*(1-decay(a*170))+(rolling?.161f:.185f);
            float cutoff=edge*(.8f+.2f*wave(beats/8))*decay(a*25);
            float bass=wave(p+.25f*cutoff*wave(p))+.31f*wave(2*p+.24f*cutoff*wave(6*p));
            float level=(j==2||!rolling)?1.f:(j==1?.69f:.87f);
            mid+=.71f*level*weight*ramp(a*320)*ramp((h-a)*92)*decay(a*4.6f)
                 *soft(1.76f*bass);
        }
    }

    /* Metal, metal, impact: the two passes beneath the amber bridge. */
    if(bar==4||bar==44){
        for(int k=0;k<3;k++) {
            float a=((int)(i%80000)-k*Step)*(1.f/Rate);
            if(a>=0){
                float ring=wave((k?392:554)*a+.77f*decay(a*27)*wave(a*1927));
                float x=k==2?thump(a)*decay(a*4)+.22f*w*decay(67*a):
                        ramp(2400*a)*(.46f*ring*decay(a*18)+.23f*wave(2363*a)*decay(a*78));
                mid+=x;
                if(k<2)side+=x*(k?.58f:-.58f)*(bar==4?1:-1);
            }
        }
    }

    /* Tightly closed and open hats, ghost strokes, backbeat and turn fills. */
    int fill=(b&31)==31||b==46||b==60||b==124||b==125||b==189||b==190;
    if(b>=4&&!breakbeat){
        int open=j==2;
        float tick=fmaxf(0,u-(j&1)*.0041f);
        float x=.205f*(.69f*hp+.31f*wave(4944*u+.48f*wave(6720*u)))*
                decay(u*(b>=32?17:32))*ramp(u*4200)*ramp((.104f-u)*150)*open;
        float g=fill?.136f:(j==0?.048f:.089f)*drive;
        x+=g*hp*decay(tick*69)*ramp(tick*3100);
        mid+=x;
        side+=x*(j==3?.62f:-.34f);
        if(fill) {
            float a=(i%(Step/2))*(1.f/Rate);
            mid+=.106f*hp*decay(115*a)*ramp(a*3000);
        }
    }
    if(b>=31 && ((b&1)||fill) && !breakbeat) {
        float a=fill?u:t;
        float flutter=decay(a*95)+decay(fabsf(a-.011f)*180)+decay(fabsf(a-.024f)*30);
        float clap=air(i*.29f)-air(i*.29f-1)+.22f*w;
        float shell=wave(181*a+.64f*(1-decay(a*27)))*decay(a*24);
        float strength=ramp(a*1400)*(fill?.62f:1);
        mid+=strength*(.32f*flutter*clap+.21f*shell);
        side+=strength*.146f*flutter*air(i*.27f);
    }

    /* Metallic off-grid stab, sparse 3+3+2 accents. A dotted-eighth echo
       alternates walls. Pitch stays nearly fixed while brightness travels. */
    float echo=1;
    for(int tap=0;tap<4;tap++,echo*=.46f){
        int k=s-3*tap;
        if(k<8)break;
        int slot=k&15;
        static const unsigned short rhythm[8]={0x2492,0x4489,0x2092,0xa4a4,0x292,0x5494,0x4492,0x52};
        int mask=rhythm[(k>>4)&7];
        if((k<504||k>=512) && (mask>>slot&1)) {
            float p=u*(slot==10||slot==14?277.2f:185.f);
            float m=edge*(.69f+.31f*wave(beats*.078125f))*decay(u*12);
            float env=ramp(u*1100)*decay(u*21)*ramp((.104f-u)*95);
            float x=wave(p+.84f*m*wave(2*p+.17f*wave(p)))+
                    .48f*wave(p*2.01f+.47f*m*wave(p*4.02f));
            x*=env*echo*(.09f+.245f*edge)*hush;
            mid+=x;
            side+=x*(tap?(tap&1?.85f:-.85f):.19f*wave(beats*.125f));
        }
    }

    /* The skyline breathes between the kicks. Choose multiples of 0.2 Hz
       so these sustained pairs meet at the five-second phase boundary. */
    float phase=(i%(5*Rate))*(1.f/Rate);
    float pump=ramp(t*6.2f)*ramp((.416667f-t)*14);
    float pad=.053f+.036f*climb+.102f*thin;
    float spread=ramp((beats-65)*.018f)+drop*(.7f*decay((beats-128)*.067f)-.36f);
    float sweep=spread*(.2f+.8f*pump);
    for(int a=-1;a<=1;a+=2){
        float x=wave(phase*(185+.4f*a))+.69f*wave(phase*(277.2f+.6f*a))+
                .54f*wave(phase*(329.6f+.4f*a))+.36f*wave(phase*(554.4f+.8f*a));
        x*=pad*(.27f+.73f*pump);
        for(int k=0;k<5;k++){
            float p=phase*(k<3?370.f:554.4f)+phase*(.8f*(k-2)+a*.6f);
            x+=.047f*sweep*wave(p+.32f*sweep*wave(p));
        }
        mid+=x*.5f*hush;side+=a*x*.5f*hush;
    }
    /* Panned flybys in the two sharp turns and the pullout. The carrier
       follows the changing range to each wall, not a linear pitch bend. */
    static const unsigned char pass[]={16,33,47,64,96,149,176};
    for(unsigned n=0;n<sizeof(pass);n++){
        float d=beats-pass[n];
        if(fabsf(d)<3){
            float range=sqrtf(.085f+d*d);
            float p=107*d-47*range;
            float fly=decay(range*1.51f)*ramp(3-range);
            float tone=.064f*wave(p+.2f*wave(p*2))+.044f*wave(p*1.014f);
            float whoosh=air(.063f*i)-air(.017f*i);
            float x=fly*(tone+.165f*whoosh);
            mid+=x;side+=x*.85f*d/range*(n&1?1:-1);
        }
    }
    /* Soft gated air between accents, opening to a wide ride on the dive. */
    float lift=ramp((beats-69)/24)*ramp((108-beats)/16)+ramp((beats-127)*2)*ramp((191-beats)/5);
    float shimmer=.043f*lift*(.42f+.58f*wave(beats*2-.1f));
    mid+=shimmer*hp;
    side+=shimmer*(rand1(i+191)-rand1(i+192));
    float run=ramp((beats-116)/10)*ramp((129-beats)/3);
    float rush=.011f+.085f*run+.126f*decay((beats-32*(b/32))*1.6f);
    mid+=rush*(air(.17f*i)-air(.01f*i));
    side+=rush*air(.13f*i);
    /* The dive follows the two-beat vacuum. Sweep from thin air to a
       low wash, then raise the grit again at street height. */
    if(b>=128&&b<152){
        float d=beats-128;
        float a=d*(7000-135*d);
        float strength=.106f*ramp(d)*ramp((24-d)/4)*(.24f+.76f*pump);
        mid+=strength*(air(a)-air(.42f*a));
        side+=strength*air(.83f*a);
    }
    float gain=.80f*ramp(i*.008f)*ramp((End-1-i)*.00012f);
    out[0]=gain*soft(kick+gate*(mid+side));
    out[1]=gain*soft(kick+gate*(mid-side));
}

void score_render(float *stereo, unsigned frames, unsigned sample_rate,
                  unsigned long long first_frame) {
    if(sample_rate==Rate) {
        while(frames&&first_frame<End){
            frame(stereo,(unsigned)first_frame++);
            stereo+=2;frames--;
        }
    }
    if(frames)memset(stereo,0,sizeof(float)*2*frames);
}
