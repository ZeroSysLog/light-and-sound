#include "score.h"
#include <math.h>
#include <stdint.h>
#include <string.h>

/* AXLE / 150 BPM, 50 bars. Absolute sample clocks also drive the delayed
   voices. Even a single sample after a seek gets the correct reflections. */
enum { Rate=48000, Step=4800, Beat=4*Step, End=200*Beat };
static float curve(float x) {
    x=fminf(1,fmaxf(0,x));
    return x*x*(3-2*x);
}
static float wave(float p) {return sinf(6.2831853f*p);}
static float drive(float x) {return x/sqrtf(1+x*x);}
static float env(float t) {
    float x=fmaxf(0,1-t/32);
    x*=x;x*=x;x*=x;x*=x;return x*x;
}
static float noise(uint32_t i) {
    i*=0x9e3779b9u;i^=i>>16;i*=0x21f0aaadu;i^=i>>15;
    return (float)(i>>8)*(1.f/8388608)-1;
}
static float air(float t) {
    unsigned i=(unsigned)t;
    float x=noise(i);
    return x+(noise(i+1)-x)*(t-i);
}

static void frame(float *out, unsigned i) {
    int b=i/Beat, step=i/Step, j=step&3, bar=b>>2;
    float t=(i%Beat)*(1.f/Rate), u=(i%Step)*(1.f/Rate), a=b+2.5f*t;
    int live=b<112||(b>=136&&b<199);
    int snare=b>=120&&b<134;
    int fill=b==31||b==47||b==63||b==103||b==151||b==167||b==183||b==197;
    float climb=curve((a-58)/26)*curve((112-a)/12);
    float dive=curve(a-135)*curve((199-a)/4);
    float build=curve((a-116)/18)*curve((134-a)*3);
    float edge=curve(a/48)*(.66f+.34f*wave(a*.046875f));
    float pump=curve(t*8)*curve((.4f-t)*25);
    float w=noise(i), high=w-noise(i-1);
    float mid=0, side=0, kick=0;

    // Bent drum skin, saturated low tail and a separate hard beater.
    if(live||snare||b==199){
        float p=42*t+2.63f*(1-env(t*50))+.37f*(1-env(t*1830));
        float body=wave(p)+.13f*wave(p*3-.1f)*env(t*25);
        float hit=1.4f*drive(body*(2.15f+2*env(t*29)))*env(t*(b==199?5:7))
                  +env(t*380)*(.49f*w+.36f*wave(t*2060));
        kick=hit*curve(t*3800)*(b==199?1:curve((.153f-t)*21))*(snare?.49f:1);
    }
    // E1 gallop. Accent the offbeat, rotate the harmonic at the front
    // of each note, and let the last note answer a fifth above the root.
    if(live&&b>=8&&j){
        float f=j==3&&(b%8==7||fill)?61.74f:(j==1&&(b&7)==5?43.65f:41.2f);
        float p=f*u+.16f+.074f*(1-env(170*u));
        float tone=(.23f+.49f*edge+.28f*dive)*env(u*19);
        float bass=wave(p+tone*.16f*wave(2*p))+.29f*wave(2*p+tone*.29f*wave(5*p));
        float note=j==1?.60f:j==2?1:.84f;
        mid+=.755f*note*drive(bass*1.86f)*curve(u*510)*curve((.1f-u)*89)*env(u*4.4f);
    }

    // Shuffled ghost strokes under straight sixteenths and the offbeat bell.
    if(live||snare){
        float h=fmaxf(0,u-.004f*(j&1));
        float hat=(.049f+.048f*edge)*high*env(h*(fill?50:79))*curve(h*4400);
        if(j==2)hat+=.188f*(.71f*high+.29f*wave(u*6040+.38f*wave(8930*u)))
                       *env(u*(b<16?45:16))*curve(u*3600)*curve((.1f-u)*140);
        mid+=hat;side+=hat*(j==3?.71f:-.32f);
        float ride=.063f*(climb+dive)*(.26f+.74f*pump);
        float cym=ride*(.62f*high+wave(3350*t+.43f*wave(4832*t)+.48f*wave(5733*t)))
                 *curve(t*1500)*curve((.4f-t)*60);
        mid+=cym; side+=.46f*cym;
    }
    if((b>=16&&live&&((b&1)||fill))||snare){
        float v=snare&&b>=132?(i%(Step/2))*(1.f/Rate):fill||(snare&&b>=128)?u:snare?t-.2f*(j>=2):t;
        float m=curve(v*2600)*curve((.05f-v)*95)*(fill?.75f:snare?.25f+.56f*build:1);
        float skin=wave(v*197+.83f*(1-env(v*40)))*env(v*33);
        float brush=env(v*92)+env(fabsf(v-.012f)*132)+.84f*env(fabsf(v-.023f)*54);
        mid+=m*(.34f*skin+.32f*brush*(air(.31f*i)-air(.31f*i-1)+.15f*high));
        side+=m*.17f*brush*air(.23f*i);
    }
    // Crossing the bridge reverses the direction of a three-note steel rattle.
    if(bar==4||bar==46)for(int k=0;k<3;k++){
        float v=((int)(i%(Beat*4))-k*Step)*(1.f/Rate);
        if(v>0){
            float p=(k==2?164.8f:k?659.2f:988)*v;
            float ring=wave(p+.81f*env(v*15)*wave(p*2.41f))+.34f*wave(p*3.02f);
            float x=curve(1900*v)*(.42f*ring*env(v*(k==2?7:13))+.25f*w*env(v*175));
            mid+=x;side+=x*(k-1)*(bar==4?.74f:-.74f);
        }
    }

    // Phase-folded acid stabs. Two banks of accents trade places on
    // the drop. The echoes bounce between buildings at 3/16.
    float gain=1;
    for(int n=0;n<4;n++,gain*=.48f){
        int k=step-3*n;
        if(k<6)break;
        static const unsigned short accents[]={0x4042,0x2208,0x9224,0xa508,0xc912,0x4289,0x9492,0xa424};
        int slot=k&15, pattern=((k>>4)&3)+4*(k>=544);
        if((k<448||k>=544)&&(accents[pattern]>>slot&1)){
            float p=(slot==9||slot==14?246.96f:164.8f)*u;
            float bite=(.41f+.64f*edge+.42f*dive)*env(u*21);
            float x=wave(p+.23f*wave(p)+bite*wave(2*p))+.38f*wave(2.01f*p+bite*wave(5*p));
            x*=gain*(.110f+.166f*edge+.069f*dive)*env(u*13)*curve(1200*u)*curve((.1f-u)*83);
            mid+=x;side+=x*(n?(n&1?.8f:-.8f):.27f*wave(a*.125f));
        }
    }

    // Detuned rotating turbine, crossing centre at every half revolution.
    // Ratios are multiples of 0.2 Hz at the five-second phase reset.
    float phase=(i%(Rate*5))*(1.f/Rate);
    float hover=curve((a-100)/12)*curve((134-a)/6);
    float amp=(.044f+.06f*climb+.123f*hover+.042f*dive)*(.22f+.78f*pump)*curve(134-a)
              +.076f*pump*dive*curve((a-136)*10);
    for(int ch=-1;ch<=1;ch+=2){
        float p=(164.8f+ch*.6f)*phase;
        float x=wave(p+.21f*wave(p))+.72f*wave((247.2f+ch*.8f)*phase)
                 +.52f*wave((329.6f-ch*1.2f)*phase)+.3f*wave((350+ch*.4f)*phase)*hover;
        x*=amp*.5f;
        mid+=x;side+=ch*x;
    }
    // Zero-based beat, duration, signed number of half turns.
    static const short turns[][3]={{8,6,1},{18,6,1},{31,4,-1},{45,5,1},{51,8,-2},
                                        {76,12,2},{106,6,1},{124,6,-1},{136,16,-4},{168,10,2}};
    for(int n=0;n<10;n++){
        float v=(a-turns[n][0])/turns[n][1];
        if(v>0&&v<1){
            float r=.5f*turns[n][2]*curve(v);
            float z=wave(r+.25f);
            float p=a*79-1.7f*z;
            float rotor=.112f*(air(.097f*i)-air(.017f*i))+.07f*wave(p+.28f*wave(2*p));
            float x=rotor*curve(v*5)*curve(5-5*v)*(.76f+.24f*z);
            mid+=x;side+=.94f*x*wave(r);
        }
    }
    float spray=.010f+.107f*build+.089f*env((a-8*(b/8))*1.55f);
    mid+=spray*(air(.13f*i)-air(.01f*i));
    side+=spray*air(.17f*i);
    // One reverse inhale before the two spins, then a wide metallic wash
    // each time the axis comes back to upright.
    if(b>=134&&b<160){
        float v=a-136;
        float hit=v<0?curve(a-134)*.064f:env((a-8*(b/8))*.94f)*.19f;
        mid+=hit*(.45f*high+air(.38f*i)-air(.095f*i));
        side+=hit*(air(.26f*i)-air(.055f*i));
    }
    float fade=curve((199-a)*4);
    float volume=.714f*curve(i*.008f)*curve((End-1-i)*.000146f);
    out[0]=volume*drive(kick+fade*(mid+side));
    out[1]=volume*drive(kick+fade*(mid-side));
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
