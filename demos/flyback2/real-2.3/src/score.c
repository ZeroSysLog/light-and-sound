/* PRESSURE LINE • FLYBACK II REAL
   150 BPM, 50 bars. All pitched voices, drums and effects are synthesized here.
   The same immutable stereo print is addressed by the player and film renderer. */
#include "score.h"
#include <stdint.h>
#include <math.h>
#include <string.h>
#include <pthread.h>

enum { Hz=48000, Step=4800, Beat=4*Step, Bar=16*Step, End=50*Bar, Size=4096 };
typedef float Stereo[2];
static Stereo master[End], tonal[End], send[End];
static pthread_once_t once=PTHREAD_ONCE_INIT;
static float tables[5][Size+1];
static const float pi=3.14159265359f;
static uint32_t seed=0x5503c4ed;

static inline float rand1(void) {
    seed ^= seed<<13; seed ^= seed>>17; seed ^= seed<<5;
    return (float)(seed>>8)*(1.f/8388608)-1;
}
static inline float sweep(float a){
    a=fminf(1,fmaxf(a,0));
    return a*a*(3-2*a);
}
static inline float hz(int midi){return 440.f*exp2f((midi-69)/12.f);}
static inline float soft(float x){return x/sqrtf(1+x*x);}
static inline float osc(float phase){return sinf(2*pi*phase);}
static inline void put(Stereo *b,int i,float s,float pan){
    b[i][0]+=s*(1-pan);
    b[i][1]+=s*(1+pan);
}
static int span(int at,int samples){return samples>End-at?End-at:samples;}
static void waves(void){
    // The tables use harmonic roll-off at the upper end of each register.
    const int partials[5]={1,13,22,44,93};
    for(int j=0;j<5;j++){
        for(int k=0;k<Size;k++){
            float v=osc(k/(float)Size);
            for(int n=2;n<=partials[j];n++)
                v+=osc((float)(k*n%Size)/Size)*(1-.82f*sweep((float)n/partials[j]))/n;
            tables[j][k]=j==0?v:v*.535f;
        }
        tables[j][Size]=tables[j][0];
    }
}
static inline float wave(int reg,float p){
    float s=(p-floorf(p))*Size;
    int k=(int)s & (Size-1);
    return tables[reg][k]+(tables[reg][k+1]-tables[reg][k])*(s-floorf(s));
}
// Two integrators with a trapezoidal update. The band output gives the
// plucks their resonant edge while the bass favours the low-pass tap.
typedef struct {float x,y;} Filter;
static inline float lp(Filter *f,float v,float cutoff,float loss,float edge){
    float g=cutoff*(3.14159265f/Hz);
    g*=1+.364f*g*g;
    float b=(f->x+g*(v-f->y))/(1+g*(g+loss));
    float l=f->y+g*b;
    f->x=2*b-f->x; f->y=2*l-f->y;
    return l+edge*b;
}
static int kickOn(int b){
    if(b>=196||(b>=104 && b<136))return 0;
    return !(b==15||b==47||b==63||b==95||b==103||b==151||b==167||b==183);
}
static void kick(int beat){
    int at=beat*Beat;
    int n=span(at,beat==196?Hz:17040);
    float low=0, tap=0;
    float velocity=(beat<16?.89f:1.f)*(beat%4==0?1.05f:.967f);
    for(int j=0;j<n;j++){
        float t=j/(float)Hz;
        // Pitch comes down onto F#1, with a very short noisy beater.
        float phase=46.25f*t+2.08f*(1-expf(-42*t))+.72f*(1-expf(-297*t))+
                    .28f*(1-expf(-1850*t));
        float s=osc(phase)+.113f*osc(phase*2+.12f)*expf(-15*t);
        float input=rand1();
        tap+=.66f*(input-tap);
        low+=.103f*(tap-low);
        float click=(tap-low)*.63f*expf(-410*t)+.15f*osc(1840*t)*expf(-760*t);
        float hold=beat==196?2.53f:7.34f;
        float tail=expf(-hold*t)*sweep((n-j)/2300.f);
        float attack=sweep(j/22.f);
        float body=soft(s*(2.87f+2.9f*expf(-55*t))*expf(-hold*t*.79f));
        put(master,at+j,velocity*attack*(.568f*body*tail+click*.66f),0);
        put(send,at+j,click*.051f,0);
    }
}
static void snare(int at,float gain,float tune,float pan,int roll){
    int n=span(at,roll?8200:13800);
    float lo=0,hi=0;
    Filter silk={0};
    for(int i=0;i<n;i++){
        float t=(float)i/Hz;
        float w=rand1();
        hi+=.68f*(w-hi); lo+=.084f*(hi-lo);
        float body=osc((185+tune)*t+.82f*(1-expf(-85*t)))+
                   .36f*osc((328+1.3f*tune)*t+.067f);
        float burst=expf(-25*t);
        float clap=0;
        if(!roll){
            float u=t-.002f;
            if(u>0 && u<.032f)clap=expf(-215*fmodf(u,.010f));
            if(u>.029f)clap+=.47f*expf(-19*(u-.029f));
        }
        float x=(.59f*body*expf(-36*t)+(hi-lo)*(1.54f*burst+1.13f*clap));
        x=soft(x*1.62f)*gain*sweep(i/12.f)*sweep((n-i)/590.f);
        x=lp(&silk,x,9090.f,1.54f,.074f);
        put(master,at+i,x,pan);
        put(send,at+i,x*(roll?.193f:.33f),-pan);
    }
}
static void cymbal(int at, float gain, float pan, float decay, int wash){
    int n=span(at,(int)fminf(2.35f*Hz,6.2f*Hz/decay));
    float band=0,low=0,noise=0;
    Filter top={0};
    float shimmer=.98f+.034f*rand1();
    for(int i=0;i<n;i++){
        float t=i/(float)Hz;
        float metal=wave(0,t*4073*shimmer+.69f*wave(0,5929*t))+
                    wave(0,t*9081*shimmer+.3f*wave(0,t*3743));
        float v=rand1();
        float tick=v-noise; noise=v;
        float ring=.179f*metal*(wash?.67f:1);
        band+=.77f*(tick+ring-band);
        low+=.467f*(band-low);
        float e=expf(-decay*t)*sweep(i/28.f)*sweep((n-i)/220.f);
        float x=1.31f*gain*lp(&top,band-low,10460.f,1.52f,.08f)*e;
        put(master,at+i,x,pan);
        put(send,at+i,x*.17f,pan);
    }
}
static void rim(int at,float pitch,float gain,float pan){
    const float ratios[]={1,1.459f,2.77f,4.017f,7.738f};
    for(int k=0;k<5;k++){
        int n=span(at,11200);
        float phase=.05f*rand1(),decay=22+14*k;
        for(int j=0;j<n;j++){
            float t=j/(float)Hz;
            float x=gain/(k+1)*osc(phase+pitch*ratios[k]*t+.21f*(1-expf(-455*t)));
            x*=sweep(j/11.f)*expf(-decay*t)*sweep((n-j)/120.f);
            put(master,at+j,x,pan);
            put(send,at+j,x*.39f,pan);
        }
    }
}
static void drums(void){
    for(int b=0;b<196;b++){
        int at=b*Beat;
        if(kickOn(b))kick(b);
        if(b>=104 && b<136)continue;
        float force=b<16?.61f:b>=136?1.04f:.94f;
        if((b&1)&&b>=8&&b!=183)
            snare(at+41,.225f*force,rand1()*5,-.052f,0);
        if(kickOn(b)){
            cymbal(at+2*Step+19,(.165f+.011f*rand1())*force,.19f,b<16?36:14.9f,0);
            if(b>=8)cymbal(at+3*Step+126,.092f*force,-.32f,65.f,0);
            if(b%4!=3 || b>=136)cymbal(at+Step+102,.074f*force,.32f,78.f,0);
            if(b>=64 && (b<96||b>=136))cymbal(at+6,.069f,-.24f,35,0);
        }
        if(b>=16 && b%8==6)rim(at+Step+93,557,.061f,-.43f);
        if(b>=32 && b%8==2)rim(at+3*Step,371,.064f,.41f);
        if(b==47||b==63||b==95||b==151||b==167){
            for(int j=0;j<4;j++)
                snare(at+j*Step,.099f+.022f*j,18*j,(j-1.5f)*.166f,1);
        }
    }
    for(int u=0;u<90;){
        int spacing=u<32?8:u<64?4:u<80?2:1;
        float q=u/90.f;
        snare(28*Bar+u*Step,.046f+.126f*q*q,124*q*q,.115f*rand1(),1);
        if(u>=80)snare(28*Bar+u*Step+Step/2,.07f+.04f*q,118+19*q,-.12f,1);
        u+=spacing;
    }
    for(int k=0;k<2;k++){
        int at=(k?46:4)*Bar;
        for(int i=0;i<3;i++)rim(at+i*Step,370.f+i*92.5f,.122f-i*.015f,(k?-1:1)*.53f*(i-1));
    }
    const int marks[]={0,4,12,16,24,26,34,38,42,46,49};
    for(unsigned j=0;j<sizeof(marks)/sizeof(*marks);j++){
        int at=marks[j]*Bar;
        cymbal(at,.117f,-.39f,3.27f,1);
        cymbal(at+173,.102f,.42f,3.06f,1);
    }
    kick(196);
}

// F# minor. Repeated G over a held F# and the E# of the dominant pull in
// opposite directions. The bass only follows the G on the second pass.
enum { Fs,Pedal,G,D,Bm,Cs,E };
typedef struct { int sub,chord[4],keys[6]; } Harmony;
static const Harmony harmonies[]={
    {30,{54,57,61,68},{54,61,66,69,73,76}},
    {30,{54,59,62,67},{54,61,66,67,71,74}},
    {31,{55,59,62,66},{55,62,67,71,74,78}},
    {26,{54,57,62,64},{50,57,62,66,69,73}},
    {35,{54,59,62,69},{47,54,59,62,66,73}},
    {25,{53,59,61,68},{49,56,61,65,68,71}},
    {28,{52,59,62,66},{52,59,64,68,71,74}}
};
static const int form[50]={
    Fs,Fs,Pedal,Fs,  Fs,Fs,Pedal,Fs,  D,E,Fs,Pedal,  D,G,Cs,Cs,
    Fs,Fs,D,D, Bm,Bm,G,Cs, G,Cs,
    D,D,Bm,Bm, G,G,Cs,Cs,
    Fs,Fs,D,D, Bm,Bm,G,Cs, Fs,D,G,Cs, Fs,Pedal,Fs,Fs
};
static void bass(int at,int note,float strength,float bite,int shortGate){
    float f=hz(note), phase=.0f;
    Filter envelope={0};
    int n=span(at,shortGate?3456:4740);
    for(int j=0;j<n;j++){
        float t=j/(float)Hz;
        float a=sweep(j/90.f)*sweep((n-j)/553.f);
        float edge=expf(-42*t);
        phase+=f*(1+.102f*edge*edge)/Hz;
        float saw=wave(4,phase+.086f)+.279f*wave(3,phase*2+.23f);
        float acid=lp(&envelope,saw,134+f*2+(320+890*bite)*edge,.85f,.11f);
        float sub=wave(0,phase);
        float driven=soft(1.31f*acid+.393f*sub);
        float v=(.438f*sub+.61f*driven)*(.85f+.15f*edge);
        put(master,at+j,strength*a*v,0);
    }
}
static void roll(void){
    for(int b=0;b<196;b++){
        if(!kickOn(b))continue;
        int bar=b/4;
        int root=harmonies[form[bar]].sub;
        int steps=b<8?2:1;
        float force=b<8?.67f:b<16?.83f:b>=136?1.02f:.913f;
        for(int i=steps;i<4;i++){
            if(i==3&&(b<8||b%16==14))continue;
            int note=root;
            if(i==3 && (b%8==2||b%8==5))note+=12;
            if(i==3 && b%8==7 && b<192)note=harmonies[form[bar+1]].sub+1;
            float hit=(i==1?.211f:i==2?.396f:.331f);
            float grit=.27f+.48f*(i==2)+.17f*osc(.021f*b)+.09f*rand1();
            bass(b*Beat+i*Step,note,force*hit,grit,(b%8==4&&i==3));
        }
    }
}
// Legato resonant sequencer, with grouped accents and short portamento.
static void sequence(void){
    static const int line[][16]={
        {0,-1,2,1,-1,0,3,-1, 0,2,-1,1, 3,-1,1,2},
        {0,1,2,0, 4,-1,3,2, 0,-1,1,3,-1,2,1,-1},
        {0,2,-1,1, 0,3,4,-1, 2,1,3,0, 5,-1,4,2},
        {0,-1,1,2, 3,1,2,-1, 4,3,1,4,-1,5,4,-1}
    };
    float phase=0,prior=hz(54);
    Filter a={0},b={0};
    for(int k=0;k<16*49;k++){
        int bar=k/16,j=k%16, at=k*Step;
        const Harmony *h=&harmonies[form[bar]];
        int idx=line[(bar%4 + (bar>33?2:0))%4][j];
        int mute=(bar<4 && ((j%3!=0&&j!=8)||j==15))||
                 (bar>=26&&bar<30&&j!=0&&j!=6&&j!=10)||
                 (bar==33&&j>10)||(bar==45&&j>=12)||
                 (bar>=48&&j>8)||(bar==25&&j>=12)||(bar==3&&j>=12);
        if(bar>=30&&bar<34)idx=(j%4==0)?0:(j%4==1)?1:(j%4==2)?2:3;
        if(idx<0||mute)continue;
        int key=h->keys[idx]-12;
        float dest=hz(key);
        int slide=(j==3||j==7||j==13);
        int accent=j==0||j==3||j==6||j==10||j==12;
        float energy=.44f+.18f*osc(bar*.127f-.15f)+.11f*rand1();
        if(bar<4)energy=.1f+.115f*bar;
        if(bar>=26 && bar<34)energy=.085f+.091f*(bar-26);
        if(bar>=34)energy+=.15f;
        float gain=(accent?.191f:.118f)*(bar<4?.83f:bar>=26&&bar<30?.69f:1.f);
        float pan=.17f*osc(k/25.f);
        float cutoff=500+2670*energy+871*accent;
        for(int j0=0;j0<Step;j0++){
            float t=j0/(float)Hz;
            float f=slide?dest+(prior-dest)*expf(-115*t):dest;
            phase+=f/Hz;phase-=floorf(phase);
            float v=wave(3,phase)+.21f*wave(2,phase*2+.3f);
            float freq=168+energy*289+cutoff*expf(-t*(accent?38:65));
            float x=lp(&a,v,freq,.49f,.14f);
            float y=lp(&b,soft(1.57f*x),freq*1.23f,1.11f,.03f);
            float env=sweep(j0/63.f)*expf(-t*(accent?11.f:16.f))*sweep((Step-j0)/527.f);
            float sig=gain*env*soft(2.1f*y);
            put(tonal,at+j0,sig,pan);
            put(send,at+j0,sig*(accent?.38f:.21f),pan);
        }
        a=(Filter){0};b=(Filter){0};prior=dest;
    }
}
// A bank of free-start, detuned, band-limited saws spread across the field.
// Slow envelopes are for the high air. Shorter ones form the lead and stabs.
static void unison(int at,int key,float level,int hold,int pad,float pan,float color){
    static const float cents[]={0,-5.7f,6.2f,12.1f,-13.2f,-19.9f,20.7f};
    static const float spread[]={0,-.65f,.65f,-.84f,.84f,.32f,-.32f};
    float vol[7],phase[7],step[7];
    float root=hz(key);
    int reg=key>79?1:key>68?2:key>55?3:4;
    int width=pad?5:7;
    int release=pad?25800:8050;
    int n=span(at,hold+release);
    Filter left={0},right={0};
    for(int k=0;k<width;k++){
        phase[k]=.5f+.489f*rand1();
        step[k]=root/Hz*exp2f(cents[k]*(pad?.68f:1)/1200.f);
        vol[k]=k==0?.475f:k<3?.33f:.219f;
    }
    for(int i=0;i<n;i++){
        float t=i/(float)Hz;
        float slide=1.f+(pad?.0008f*wave(0,.49f*t+pan):.018f*expf(-123*t));
        float l=0,r=0;
        for(int k=0;k<width;k++){
            phase[k]+=slide*step[k];
            phase[k]-=floorf(phase[k]);
            float s=wave(reg,phase[k])*vol[k];
            l+=s*(1-spread[k]); r+=s*(1+spread[k]);
        }
        float front=expf(-t*14);
        float edge=pad?.39f+.14f*wave(0,t*.56f+pan):.29f+.71f*front;
        float fc=634+(pad?1530:3200)*color*edge+root*1.2f;
        float attack=pad?9750:196;
        float env=sweep(i/attack)*sweep((hold+release-i)/(float)release);
        if(!pad)env*=(.64f+.36f*front)*expf(-fmaxf(i-hold,0)/2900.f);
        float x=lp(&left,l,fc,1.33f,0)*env*level*(1-pan);
        float y=lp(&right,r,fc,1.33f,0)*env*level*(1+pan);
        tonal[at+i][0]+=x; tonal[at+i][1]+=y;
        float wet=pad?.47f:.51f;
        send[at+i][0]+=wet*x;send[at+i][1]+=wet*y;
    }
}
static void pads(void){
    for(int bar=0;bar<50;){
        int end=bar+1;
        while(end<50&&form[end]==form[bar]&&end!=26&&end!=34&&end!=49)end++;
        const Harmony *h=&harmonies[form[bar]];
        float gain=bar<4?.049f:bar<16?.064f:bar<26?.082f:bar<34?.102f:.091f;
        float bright=bar<16?.38f:bar>=26&&bar<34?1.18f:.82f;
        for(int i=0;i<4;i++)
            unison(bar*Bar,h->chord[i],gain*(i==3?.75f:1),Bar*(end-bar)-10300,1,
                (i%2?.175f:-.175f),bright);
        bar=end;
    }
}
typedef struct {unsigned char tick,note,len,power;} Event;
static const Event theme[][7]={
    {{0,73,2,99},{3,78,4,119},{8,79,1,81},{10,78,2,108},{13,73,2,92}},
    {{2,69,2,104},{5,73,4,114},{11,71,1,88},{12,69,3,108}},
    {{0,66,2,92},{3,69,3,113},{6,73,2,95},{10,74,4,123},{15,73,1,73}},
    {{2,69,4,107},{7,66,1,89},{9,64,3,83},{13,66,2,91}},
    {{0,71,2,103},{3,74,4,118},{8,78,2,99},{11,81,3,107}},
    {{1,78,5,121},{7,74,2,91},{10,73,2,87},{13,71,2,102}},
    {{0,67,2,100},{3,71,3,108},{6,79,3,117},{10,78,3,116},{14,74,2,99}},
    {{2,73,2,111},{5,68,2,93},{8,71,1,75},{10,65,3,106}}
};
static void counterpulse(void){
    // Short stabs alternate with the long hook in the gaps between kicks.
    // Leave the final two bars clear for the hanging lead note.
    static const unsigned char placement[][4]={{2,7,11,0},{2,9,14,0},{2,5,11,14},{1,6,11,0}};
    for(int bar=4;bar<48;bar++){
        if(bar>=26 && bar<34)continue;
        int bright=bar>=34;
        const int *notes=harmonies[form[bar]].chord;
        for(int i=0;i<4;i++){
            int off=placement[bar%4][i];
            if(!off||(i==3&&bar<16)||((bar==25||bar==45)&&off>9))break;
            int at=bar*Bar+off*Step+87;
            float v=(bright?.082f:.069f)*(i==0?1:.72f);
            float pan=((i+bar)%2?.35f:-.35f);
            unison(at,notes[0],v,2440,0,pan,.84f);
            unison(at,notes[2],v*.83f,1970,0,-pan,1.27f);
            if(bar>=12)unison(at,notes[1]+12,v*.62f,1820,0,pan,.95f);
        }
    }
}
// A two-bar hook in displaced groups of three. The G rubs against F#.
static void melody(void){
    // A low octave introduces the motif before the wider, bright return.
    const int barMap[16]={0,1,2,3,4,5,6,7,0,2,6,7,0,6,0,0};
    for(int bar=0;bar<50;bar++){
        int line=-1,trans=0;
        float level=.0f,brightness=.0f;
        if(bar<16){
            static const int intro[16]={0,-1,6,-1,0,1,0,1,2,-1,0,6,2,6,7,7};
            line=intro[bar]; trans=-12;
            level=bar<4?.131f:.188f;brightness=.55f+.02f*bar;
        }else if(bar<26){
            line=(bar-16)%8;
            if(bar>=24)line=bar-18;
            level=.196f;brightness=.96f;
        }else if(bar<34){
            line=bar-24;
            if(bar==29)line=-1;
            if(bar==30)line=6;
            if(bar==31)line=-1;
            if(bar>=32)line=7;
            trans=bar>=32?-12:0;
            level=.138f;brightness=.54f;
        }else{
            line=barMap[bar-34];level=.254f;brightness=1.11f;
        }
        if(line<0)continue;
        for(int j=0;j<7;j++){
            Event e=theme[line][j];
            if(!e.len)break;
            if((bar<4&&j>1)||(bar>=26&&bar<34&&j>1)||(bar==49&&j>0))break;
            if((bar==25||bar==45)&&e.tick>10)break;
            if(bar==48&&j>1)break;
            int key=e.note+trans;
            if(bar==49)key=66;
            int at=bar*Bar+e.tick*Step;
            int length=(bar==49?9:bar==48&&j==1?11:e.len)*Step;
            float amp=level*e.power/111.f;
            unison(at,key,amp,length,0,.055f*rand1(),brightness);
            if(bar>=34 && key>=69)
                unison(at,key-12,amp*.381f,length,0,-.067f,.74f);
        }
    }
}

// One-shots and pressure sweeps. Rise and fall have separate trajectories,
// so the low-pass sweep on the drop does not mask the kick transient.
static void sweepFX(int at,int n,int rise,float gain,float turn){
    Filter left={0},right={0};
    float p=.0f, q=.1f;
    int limit=span(at,n);
    for(int i=0;i<limit;i++){
        float t=i/(float)n;
        float f=rise?t:1-t;
        float pitch=115*exp2f(3.82f*f);
        float e=rise?sweep(t)*sweep((1-t)*16):expf(-4*t)*sweep(t*143)*sweep((1-t)*6);
        float c=431+6660*f*f;
        float a=lp(&left,rand1(),c,.43f,.1f);
        float b=lp(&right,rand1(),c*.964f,.44f,.1f);
        p+=pitch/Hz; p-=floorf(p);
        q+=pitch*1.017f/Hz; q-=floorf(q);
        float pan=.61f*wave(0,turn*t);
        float l=soft(a*1.87f)+wave(2,p)*(rise?.34f:.11f);
        float r=soft(b*1.87f)+wave(2,q)*(rise?.34f:.11f);
        tonal[at+i][0]+=gain*e*(1-pan)*l;
        tonal[at+i][1]+=gain*e*(1+pan)*r;
        send[at+i][0]+=.28f*gain*e*r;
        send[at+i][1]+=.28f*gain*e*l;
    }
}
static void effects(void){
    const int points[]={4,8,12,16,20,24,26,34,38,42,46,49};
    for(unsigned j=0;j<sizeof(points)/sizeof(*points);j++){
        int bar=points[j];
        int n=(bar==34?6*Bar:bar==16||bar==26?2*Bar:Bar);
        int drop=bar*Bar;
        float strength=bar==34?.122f:bar==26?.089f:.068f;
        sweepFX(drop-n,n-(bar==34?13100:760),1,strength,j%2?1:-1);
        sweepFX(drop,bar==34?4*Bar:2*Bar,0,strength*1.08f,bar==34?-2:.6f);
    }
    for(int b=104;b<128;b++){
        float pan=wave(0,(b-104)*.107f)*.39f;
        rim(b*Beat,b%4==0?370:739.989f,b%4==0?.061f:.034f,pan);
        if(b%4==0)bass(b*Beat,harmonies[form[b/4]].sub,.19f,.19f,0);
    }
    // Incoming 32nd notes spread across the stereo field on the final roll.
    for(int j=0;j<26;j++)
        cymbal(33*Bar+j*Step/2,.037f+.003f*j,((j&1)?1:-1)*(.11f+.017f*j),74,0);
}
// A high-passed dotted-eighth echo feeding an eight-line diffusion network.
static void space(void){
    static const int lengths[]={1307,1543,1711,2029,2129,2477,2647,2917};
    static float fd[8][2917];
    static Stereo echoes[24000];
    float damp[8]={0},smooth[2]={0},cut[2]={0},low[2]={0};
    for(int i=0;i<End;i++){
        int p=i%24000;
        float u=echoes[(i+9600)%24000][1],v=echoes[p][0];
        smooth[0]+=.389f*(u-smooth[0]);smooth[1]+=.375f*(v-smooth[1]);
        for(int c=0;c<2;c++){
            cut[c]+=.029f*(smooth[c]-cut[c]);
            low[c]+=.027f*(send[i][c]-low[c]);
            echoes[p][c]=send[i][c]-low[c]+.486f*(smooth[c]-cut[c]);
            tonal[i][c]+=.63f*(smooth[c]-cut[c]);
        }
        float a=send[i][0]-low[0]+.59f*smooth[0];
        float b=send[i][1]-low[1]+.59f*smooth[1];
        float sum=0;
        for(int k=0;k<8;k++){
            damp[k]+=.44f*(fd[k][i%lengths[k]]-damp[k]);
            sum+=damp[k];
        }
        for(int k=0;k<8;k++){
            float side=(k&1)?b:a;
            float diff=(k&2)?-side:side;
            fd[k][i%lengths[k]]=.887f*(damp[k]-.25f*sum)+.31f*diff;
        }
        tonal[i][0]+=.45f*(damp[0]+damp[3]-damp[4]+damp[7]);
        tonal[i][1]+=.45f*(damp[1]+damp[2]-damp[5]+damp[6]);
    }
}
// The skyline break exposes the held chords. Shorten the gate as the
// aircraft rolls over, leaving the delay and the room to fill the rests.
static void gateChords(void){
    static const float pattern[16]={1,.27f,.36f,.89f,.22f,.68f,1,.24f,.59f,.14f,.86f,.25f,1,.46f,.8f,.23f};
    for(int i=26*Bar;i<34*Bar;i++){
        float p=(i-26*Bar)/(float)Bar;
        float phase=(i%Step)/(float)Step;
        int j=(i/Step)%16;
        float amount=sweep(p/2.4f)*sweep((7.77f-p)/.9f);
        float hit=pattern[j]*sweep(phase*8)*sweep((1-phase)*4);
        float g=1+amount*(1.12f*hit-.8f);
        tonal[i][0]*=g;tonal[i][1]*=g;
    }
}
static void finish(void){
    float dc[2]={0},high[2]={0},follow=0;
    Filter floor[2]={{0}};
    for(int i=0;i<End;i++){
        int b=i/Beat;
        float t=(i%Beat)/(float)Beat;
        float bar=i/(float)Bar;
        float duck=1.f;
        if(kickOn(b)||b==196)duck=.24f+.76f*sweep(t/.47f);
        if(kickOn(b+1))duck*=.24f+.76f*sweep((1-t)/.034f);
        float breath=1-.97f*sweep((bar-33.76f)*19.f)*sweep((34-bar)*188.f);
        float breath2=1-.81f*sweep((bar-45.77f)*19.f)*sweep((46-bar)*144.f);
        float gain=sweep(i/65.f)*sweep((End-i-1)/37600.f)*breath*breath2;
        float peak=0;
        for(int k=0;k<2;k++){
            float x=master[i][k]+duck*tonal[i][k];
            dc[k]+=.00052f*(x-dc[k]);
            x-=dc[k];
            // High pass at 25 Hz to control infrasonic energy on D and C#.
            x-=lp(&floor[k],x,25.f,1.41421356f,1.41421356f);
            high[k]+=.27f*(x-high[k]);
            x+=.12f*(x-high[k]);
            master[i][k]=x;
            peak=fmaxf(peak,fabsf(x));
        }
        follow+=(peak-follow)*(peak>follow?.0048f:.000175f);
        gain*=1.37f/(1+.58f*fmaxf(follow-.439f,0));
        for(int k=0;k<2;k++)master[i][k]=.90f*soft(master[i][k]*gain);
    }
}
static void compose(void){
    waves();
    drums();
    roll();
    sequence();
    pads();
    melody();
    gateChords();
    counterpulse();
    effects();
    space();
    finish();
}
void score_render(float *stereo, unsigned frames, unsigned sample_rate,
                  unsigned long long first_frame){
    if(frames && sample_rate==Hz && first_frame<End){
        pthread_once(&once,compose);
        unsigned n=End-(unsigned)first_frame;
        if(n>frames)n=frames;
        memcpy(stereo,master[first_frame],n*2*sizeof(float));
        stereo+=2*n;
        frames-=n;
    }
    if(frames)memset(stereo,0,(size_t)frames*2*sizeof(float));
}
