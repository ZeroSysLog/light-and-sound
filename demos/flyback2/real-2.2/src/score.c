#include "score.h"
#include <math.h>
#include <stdint.h>
#include <pthread.h>
#include <string.h>

/* FIRST LIGHT / 薄明. 25 long measures at 75 bpm. A tick is a sixteenth.
   All instruments, the room, and its decay are generated before playback.
   An immutable print makes seeks and the film's block renders bit-identical. */
enum { Hz=48000, Tick=9600, Bar=16*Tick, End=25*Bar, N=4096 };
static pthread_once_t once=PTHREAD_ONCE_INIT;
static float master[End][2], strings[3][N];
static const double tau=6.283185307179586;
static float pitch(float n) { return 440*exp2f((n-69)/12); }
static float ramp(float x) {
    x=fminf(1,fmaxf(0,x));
    return x*x*(3-2*x);
}
static float random1(uint32_t *s) {
    *s=1664525u*(*s)+1013904223u;
    return (*s>>8)*(1.f/8388608)-1;
}

/* Voicings are written low to high, including non-root bass notes.
   The top dyads move against the line on the climb. */
enum { Dm,Bb,F,Ce,Gm,Df,Eb,As,A,C,Fa,Fmaj,Dmaj };
static const int chord[][6]={
  {38,45,53,60,64,69}, {34,41,53,57,60,62}, {29,41,53,57,60,67},
  {28,43,52,55,60,62}, {31,43,53,57,58,62}, {29,41,50,57,60,65},
  {39,46,55,58,62,65}, {33,45,52,55,62,64}, {33,45,52,55,61,64},
  {36,43,52,55,62,69}, {33,41,53,60,65,67}, {29,41,52,57,60,67},
  {38,45,54,57,62,64}
};
static const int changes[25][2]={
  {Dm,Dm},{Bb,Bb}, {F,F},  {Ce,Ce},{Gm,Gm},{Df,Df},{Eb,Eb},{As,A},
  {Bb,Bb},{C,C},   {Dm,Dm},{Fa,Fa},{Bb,C},
  {Fmaj,Fmaj},{Ce,Ce},{Bb,Bb},{As,A},
  {Dm,Dm},{Bb,Bb}, {Gm,Gm},{As,A}, {Bb,Bb},{C,C}, {Dmaj,Dmaj},{Dmaj,Dmaj}
};

// A phrase is a row of (tick, pitch, length, velocity) groups. Silence is explicit.
typedef struct {unsigned char tick,key,hold,vel;} Note;
static const Note line[25][8]={
  {{0,74,6,83},{6,69,2,67},{9,72,3,72},{12,77,3,85},{15,76,1,69}},
  {{0,74,7,80},{9,65,2,57},{11,69,2,64},{14,72,2,71}},
  {{0,79,3,91},{3,77,4,82},{8,72,2,64},{10,69,5,70}},
  {{2,67,2,66},{5,72,2,77},{8,74,4,79},{12,76,3,74}},
  {{0,70,6,81},{6,69,2,63},{9,67,3,74},{12,74,3,87},{15,72,1,69}},
  {{0,69,6,76},{7,65,1,60},{8,64,3,76},{11,65,3,71},{14,69,2,78}},
  {{0,70,6,84},{6,67,2,68},{8,74,3,77},{11,77,5,89}},
  {{0,76,3,82},{3,74,5,75},{8,73,4,79},{12,69,2,63},{14,76,2,81}},
  {{0,77,7,96},{7,74,1,76},{8,72,3,79},{11,74,3,83},{14,77,2,85}},
  {{0,79,6,94},{6,76,2,78},{9,74,3,82},{12,76,3,79},{15,79,1,79}},
  {{0,81,9,100},{10,77,2,74},{12,76,2,71},{14,74,2,79}},
  {{0,72,4,85},{4,69,3,72},{7,72,1,73},{8,77,5,90},{14,79,2,83}},
  {{0,81,5,94},{5,77,3,73},{8,79,5,88},{13,76,2,70}},
  {{0,72,10,77},{12,69,3,57},{15,67,1,53}},
  {{0,64,6,65},{8,67,3,58},{11,74,5,72}},
  {{0,77,8,78},{9,74,3,62},{12,72,4,73}},
  {{0,71,3,66},{3,69,4,69},{8,73,4,80},{12,76,2,75},{14,81,2,82}},
  {{0,86,6,86},{6,81,2,74},{9,84,3,81},{12,77,3,87},{15,76,1,71}},
  {{0,74,6,92},{7,69,1,67},{8,70,3,76},{11,72,3,82},{14,74,2,85}},
  {{0,79,6,96},{6,77,2,74},{8,74,3,82},{11,70,2,69},{13,69,3,72}},
  {{0,67,3,73},{3,69,4,74},{8,73,3,85},{11,76,3,94},{14,79,2,82}},
  {{0,81,8,102},{9,77,3,74},{12,74,2,77},{14,72,2,74}},
  {{0,76,3,90},{3,74,4,80},{8,72,3,88},{11,67,2,74},{13,69,3,77}},
  {{0,74,6,88},{6,69,2,69},{9,73,3,66},{12,78,3,76},{15,76,1,62}},
  {{0,74,12,80},{4,69,8,56},{7,64,8,50},{9,62,6,53}}
};

// Complex modal resonator. Double precision keeps the long unisons in tune.
static void mode(int at,float f,float peak,float pan,float attack,float decay,float gate,float damp) {
    if(at>=End||f>15000)return;
    double w=tau*f/Hz, r=exp(-1./(Hz*decay));
    double x=peak,y=0,dx=r*cos(w),dy=r*sin(w);
    int n=(int)((gate+5*damp)*Hz);
    if(n>End-at)n=End-at;
    int release=(int)(gate*Hz);
    float left=1-pan,right=1+pan;
    for(int i=0;i<n;i++){
        if(i==release) {
            double mute=exp(-1./(Hz*damp));
            dx*=mute;dy*=mute;
        }
        float v=(float)y*fminf(1,i/(attack*Hz));
        master[at+i][0]+=left*v;
        master[at+i][1]+=right*v;
        double next=x*dx-y*dy;
        y=x*dy+y*dx;x=next;
    }
}
static void felt(int at,int key,float amp,float hold,float pan) {
    float f=pitch(key), ring=.59f*sqrtf(440/f);
    // Coupled near-unisons beat slowly. Stiffer, higher modes die away first.
    static const float strength[]={1,.48f,.247f,.102f,.066f,.04f,.021f,.013f};
    for(int j=1;j<=8;j++){
        float bend=.000059f*(j*j-1)*(f/430);
        float level=amp*strength[j-1]*(j<3?1:.52f+amp*3);
        float life=ring/(1+.103f*(j*j-1));
        mode(at,j*f*(1+bend),level*.71f,pan-.13f,.003f,life,hold,.122f);
        if(j<4)mode(at+11,j*f*(1.00112f+bend),level*.39f,pan+.22f,.004f,life*1.27f,hold,.15f);
    }
    // A broad, damped soundboard knock and the softer release of the key.
    mode(at,173,amp*.18f,pan,.0015f,.015f,.08f,.01f);
    mode(at+83,311,amp*.112f,-.17f,.0026f,.042f,.13f,.02f);
    mode(at+133,493,amp*.061f,.16f,.003f,.026f,.09f,.019f);
    if(hold>.36f){
        uint32_t seed=(uint32_t)at+1435;
        float pressure=0,grain=0;
        for(int i=0;i<2052&&at+i<End;i++){
            float x=random1(&seed);
            pressure+=.051f*(x-pressure);
            grain+=.29f*(x-grain);
            float a=(grain-pressure)*amp*.224f*ramp(i/88.f)*ramp(1-i/2052.f);
            master[at+i][0]+=a;
            master[at+i][1]+=a*.71f;
        }
        mode(at+(int)(Hz*hold),212,amp*.057f,pan,.005f,.022f,.07f,.02f);
    }
}
static void bridge(int at,int direction) {
    for(int k=0;k<3;k++){
        float pan=direction*(k-1)*.63f;
        float f=pitch(k==0?74:k==1?69:62);
        int start=at+Tick/2*k;
        mode(start,f,.117f,pan,.0015f,.52f,2,.18f);
        mode(start,f*2.73f,.043f,pan,.001f,.236f,1,.12f);
        mode(start,f*4.168f,.023f,pan,.0008f,.105f,.6f,.08f);
        mode(start,f*6.79f,.011f,pan,.0007f,.048f,.4f,.04f);
    }
}

// Each desk has its own bow pressure and vibrato. A broad, fixed body resonance
// shapes a harmonic source, with separate bandwidth limits for the three ranges.
static void tables(void) {
    for(int row=0;row<3;row++){
        int count=row==0?57:row==1?32:16;
        for(int k=1;k<=count;k++) {
            float f=k*(row==0?183:row==1?352:630);
            float body=.77f+.32f*cosf(k*1.685f)+.64f*expf(-fabsf(f-552)/203)
                         +.35f*expf(-fabsf(f-2260)/510);
            float a=body/(k*(1+f*f/5800000.f));
            for(int i=0;i<N;i++)strings[row][i]+=a*sinf((float)(tau*i*k/N)+.12f*k*k);
        }
    }
}
static void bow(int at,int key,float level,float pan,float span,int count,uint32_t *rng) {
    int kind=key<59?0:key<72?1:2;
    int shortBow=span<.39f;
    float attack=shortBow?.022f:.25f+random1(rng)*.073f;
    float decay=shortBow?.071f:.41f;
    int n=(int)((span+decay)*Hz);
    if(at+n>End)n=End-at;
    for(int j=0;j<count;j++){
        float side=2.f*(j+.5f)/count-1;
        float speed=5.23f+.91f*random1(rng);
        double phase=.73+.5*random1(rng);
        double step=pitch(key)*(1+.0058*side+.0013*random1(rng))/Hz;
        float stereo=.69f*side+.18f*random1(rng)+pan;
        float vibrato=(float)phase;
        float amp=level/sqrtf(count);
        for(int i=0;i<n;i+=64) {
            float t=(float)i/Hz;
            float vib=sinf((float)tau*(vibrato+t*speed));
            float rate=1+.0034f*vib*ramp(t*3)+.00086f*sinf(10*t+2*j);
            float pressure=.83f+.15f*sinf((float)tau*(t/2.7f+vibrato))+.02f*vib;
            for(int e=i;e<i+64&&e<n;e++){
                phase+=step*rate;
                if(phase>=1)phase-=1;
                float u=(float)e/Hz;
                float env=ramp(u/attack)*ramp((span+decay-u)/decay);
                if(shortBow)env*=1-.82f*ramp(u/span);
                float v=amp*pressure*env*strings[kind][(int)(phase*N)&(N-1)];
                master[at+e][0]+=v*(1-stereo);
                master[at+e][1]+=v*(1+stereo);
            }
        }
    }
}

static void brush(int at,float amp,float tauSec,float pan,uint32_t *rng,int high) {
    float low=0,mid=0,prev=0;
    float r=expf(-1/(tauSec*Hz));
    int n=(int)(tauSec*Hz*7);
    if(at+n>End)n=End-at;
    for(int i=0;i<n;i++){
        float x=random1(rng);
        low+=.094f*(x-low);mid+=.48f*(x-mid);
        float v=amp*(high?.67f*(x-prev):mid-low)*fminf(1,i*.011f);
        master[at+i][0]+=v*(1-pan);
        master[at+i][1]+=v*(1+pan);
        prev=x;amp*=r;
    }
}
static void drum(int at,float f,float gain,float pan,uint32_t *rng) {
    brush(at,gain*.31f,.029f,pan,rng,0);
    mode(at,f*1.55f,gain*.21f,pan,.002f,.092f,.38f,.052f);
    mode(at,f*2.16f,gain*.12f,pan,.001f,.061f,.26f,.04f);
    float bend=1.48f;
    double phase=0;
    int n=Hz*3/4;
    if(n>End-at)n=End-at;
    for(int i=0;i<n;i++){
        phase+=f*(1+bend)/Hz;
        float v=gain*sinf((float)(tau*phase))*fminf(1,i*.010f);
        master[at+i][0]+=v*(1-pan);
        master[at+i][1]+=v*(1+pan);
        bend*=.99893f;
        gain*=.99979f;
    }
}

// Diffuse stereo field. 0.296 combines the normalization of the eight-way
// butterfly with feedback loss. Each path has a different length and damping.
static void room(void) {
    static float linebuf[8][3840];
    static const int delay[]={1493,1789,2017,2347,2587,2857,3251,3761};
    int head[8]={0};
    float wall[8]={0},low[2]={0};
    for(int i=0;i<End;i++) {
        float a[8], input[2];
        for(int k=0;k<2;k++){
            low[k]+=.021f*(master[i][k]-low[k]);
            input[k]=(master[i][k]-.82f*low[k])*.197f;
        }
        for(int k=0;k<8;k++) {
            wall[k]+=(.33f+.041f*k)*(linebuf[k][head[k]]-wall[k]);
            a[k]=wall[k];
        }
        master[i][0]+=.469f*(a[0]-a[1]+a[4]+a[7]);
        master[i][1]+=.469f*(a[2]-a[3]+a[5]+a[6]);
        for(int d=1;d<8;d*=2)
            for(int j=0;j<8;j+=2*d)
                for(int k=j;k<j+d;k++) {
                    float v=a[k];a[k]+=a[k+d];a[k+d]=v-a[k+d];
                }
        for(int k=0;k<8;k++){
            linebuf[k][head[k]]=.296f*a[k]+input[k&1]*((k==1||k==4||k==6)?-1:1);
            if(++head[k]==delay[k])head[k]=0;
        }
    }
}

// The ostinato passes between opposite sides of the orchestra. Leaving spaces
// around the opening and closing phrases gives the clock to the piano.
static const float weight[25]={
    .43f,.55f,.73f,.62f,.70f,.71f,.78f,.82f,
    .95f,1,1.11f,1.02f,1.04f,.58f,.48f,.60f,.84f,
    1.07f,1.01f,.88f,.90f,1.10f,1.12f,.87f,.53f
};
static const float motion[25]={
    0,.34f,.83f,.69f,.81f,.74f,.88f,.93f,
    .91f,.89f,.84f,.81f,.63f,0,0,.31f,.69f,
    1.17f,1.08f,1,.96f,1.1f,.91f,.37f,0
};
static void orchestra(void) {
    uint32_t rng=239761;
    static const int arp[][8]={{2,4,3,5,2,3,5,4},{3,5,4,3,2,5,3,4},{2,3,5,4,3,5,4,2}};
    for(int b=0;b<25;b++) {
        int start=b*Bar;
        float w=weight[b],m=motion[b];
        for(int j=0;j<8&&line[b][j].key;j++){
            Note n=line[b][j];
            int at=start+n.tick*Tick+(n.tick?(int)(416+382*random1(&rng)):0);
            float hold=.2f*n.hold;
            float level=.171f*n.vel*.01f;
            felt(at,n.key,level,hold+.068f,(n.key-74)*.022f-.045f);
            if(n.hold>=3) {
                // Three sixteenths across the quays, then a much softer answer.
                float wall=b>=13&&b<=16?.315f:b<8?.195f:.121f;
                mode(at+3*Tick,pitch(n.key),level*wall,.71f,.012f,.48f,.62f,.124f);
                mode(at+6*Tick,pitch(n.key)*1.001f,level*wall*.46f,-.66f,.016f,.50f,.59f,.114f);
            }
            if((b>=8&&b<=12)||(b>=17&&b<=22)) {
                int lead=n.key-(n.key>=82?12:0);
                bow(at+523,lead,.045f*w,.10f,hold,4,&rng);
                if(n.hold>=4)felt(at+162,lead-12,level*.41f,hold,-.175f);
            }
        }
        for(int h=0;h<2;h++){
            int at=start+8*Tick*h;
            const int *p=chord[changes[b][h]];
            if(h==0||changes[b][0]!=changes[b][1]){
                float span=(changes[b][0]==changes[b][1]?3.04f:1.46f);
                if(b==24)span=1.81f;
                for(int v=1;v<6;v++) {
                    int entry=at+(int)(1440+1413*random1(&rng));
                    float level=v==1?.067f:v==2?.049f:v==3?.043f:v==4?.040f:.033f;
                    bow(entry,p[v],w*level,(v%2?.071f:-.094f)*(v-1),span,4,&rng);
                }
                felt(at,p[1],.088f*w,span*.59f,-.33f);
                felt(at+764,p[2],.074f*w,span*.43f,-.23f);
            }
            int variation=(b+2*h)%3;
            for(int k=0;k<8;k++) {
                int pulse=at+k*Tick+(int)(267+260*random1(&rng))+(k%2)*191;
                if(b==16&&h==1&&k>=4){
                    int rising[]={64,67,69,73};
                    bow(pulse,rising[k-4],.071f,-.42f,.131f,3,&rng);
                    bow(pulse+Tick/2,rising[k-4],.047f,.43f,.104f,3,&rng);
                }
                if(k==0||k==3||k==6) {
                    int key=k==0?p[1]:k==3?p[2]:p[3];
                    if(m>.01f)bow(pulse,key,m*(k==0?.130f:.114f),h?.23f:-.23f,.167f,3,&rng);
                }
                if((k==1||k==4||k==7||((b>=17||b==7||b==16)&&k%2))&&m>.1f){
                    int note=p[arp[variation][k]];
                    felt(pulse,note,(k==1?.060f:.046f)*m,.24f,k%2?.48f:-.46f);
                }
                if(b>=13&&b<=15&&k%4==2)
                    felt(pulse,p[arp[variation][k]]+12,.045f,.81f,k==2?-.5f:.53f);
            }
        }
        if(b==2||b==23)bridge(start,b==2?1:-1);
        if(b==0||b==2||b==8||b==10||b==13||b==17||b==21||b==23) {
            brush(start,.070f*w,.69f,.71f,&rng,0);
            brush(start,.066f*w,.78f,-.64f,&rng,0);
        }
        if(m<.1f||b==23)continue;
        // Low frame drum, ensemble claps and a brush on the offbeats.
        for(int k=0;k<16;k++){
            int at=start+Tick*k;
            if(k==12||(k==4&&b%4!=0)) {
                drum(at+363,144,m*.14f,.12f,&rng);
                brush(at+241,.191f*m,.084f,.35f,&rng,0);
                brush(at+993,.127f*m,.11f,-.46f,&rng,0);
                brush(at+1783,.047f*m,.085f,-.09f,&rng,1);
            }
            if((k%2==0&&k>0)||m>=.8f)
                brush(at+652+(int)(221*random1(&rng)),m*(k%4==2?.065f:.026f),
                      (k%4==2?.043f:.022f),k%2?-.42f:.34f,&rng,1);
            if((b==7||b==16||b==20||b==22)&&k>=10){
                drum(at,163-7*(k-10),m*(.083f+.037f*(k-10)),(k-12)*.18f,&rng);
                brush(at+587,.102f*m,.04f,-.3f,&rng,0);
            }
        }
    }
}

// Sub-bass and close drums stay clear of the long reflections.
static void rhythm(void) {
    uint32_t rng=321369;
    for(int b=0;b<25;b++){
        int start=b*Bar;
        float m=motion[b],w=weight[b];
        unsigned mask=b%2?0x0941:0x2141;
        if(b>=17)mask=b%2?0x4929:0x2529;
        if(b==7||b==12||b==16||b==22)mask=0x0049;
        if(b==1||b==15)mask=0x0900;
        if(b==23)mask=1;
        for(int k=0;k<16;k++){
            int at=start+k*Tick;
            if(k%8==0){
                int key=chord[changes[b][k/8]][0];
                if(key>36)key-=12;
                float f=pitch(key);
                float a=w*(k==0?.184f:.144f);
                if(b==24&&k==8)break;
                mode(at,f,a,0,.08f,1.86f,1.43f,.127f);
                mode(at,2*f,.69f*a,0,.045f,1.16f,1.38f,.14f);
                mode(at,3*f,.25f*a,0,.04f,.81f,1.32f,.141f);
                mode(at,4.003f*f,.116f*a,-.17f,.032f,.57f,1.23f,.18f);
            }
            if(m>.05f&&(mask>>k&1))
                drum(at,k%8?61:52,k%8?.277f*m:.417f*m,0,&rng);
            if(k==0&&(b==2||b==8||b==13||b==17||b==23))
                drum(at,38,b==13?.19f:.315f,0,&rng);
        }
    }
}

// Independent filtered air at each edge of the field moves with the bank.
static void pass(int at,float seconds,float level,float turns,uint32_t *rng) {
    float l[2]={0},r[2]={0};
    int n=(int)(seconds*Hz);
    if(at+n>End)n=End-at;
    for(int i=0;i<n;i++){
        float u=(float)i/n;
        float env=level*ramp(u*2)*ramp(2-2*u);
        float pan=sinf((float)tau*(u-.5f)*turns);
        for(int ch=0;ch<2;ch++){
            float a=random1(rng);
            l[ch]+=(.038f+.049f*env)*(a-l[ch]);
            r[ch]+=.009f*(a-r[ch]);
            master[at+i][ch]+=env*(1+pan*(ch?.77f:-.77f))*(l[ch]-r[ch]);
        }
    }
}
static void finish(void) {
    uint32_t rng=374382;
    pass(2*Bar-3*Tick,1.2f,.23f,1,&rng);
    pass(6*Bar+3*Tick,3.2f,.18f,-1,&rng);
    pass(9*Bar+8*Tick,4.8f,.183f,1,&rng);
    pass(12*Bar+10*Tick,3.2f,.154f,-.5f,&rng);
    pass(16*Bar+8*Tick,3.2f,.22f,-1,&rng);
    pass(17*Bar,6.4f,.26f,-2,&rng);
    pass(21*Bar,4,.193f,1,&rng);
    pass(23*Bar-3*Tick,1.2f,.23f,-1,&rng);
    float dc[2]={0},follow=0;
    for(int i=0;i<End;i++){
        float t=i/(float)Hz;
        float breath=ramp((t-40.8f)/1.62f)*ramp((52.16f-t)/4.8f);
        float arc=.75f+.25f*ramp((t-2.4f)/4.f)-.32f*breath-.17f*ramp((t-74)/4);
        float gain=1.389f*arc*ramp(t/.008f)*ramp((End-i-1)/(1.047f*Hz));
        float a=fmaxf(fabsf(master[i][0]),fabsf(master[i][1]));
        follow+=(a>follow?.0021f:.000111f)*(a-follow);
        gain/=1+.7f*fmaxf(0,follow-.34f);
        for(int ch=0;ch<2;ch++){
            dc[ch]+=.0015f*(master[i][ch]-dc[ch]);
            float x=gain*(master[i][ch]-dc[ch]);
            master[i][ch]=.88f*x/sqrtf(1+x*x);
        }
    }
}
static void compose(void) {
    tables();
    orchestra();
    room();
    rhythm();
    finish();
}

void score_render(float *stereo, unsigned frames, unsigned sample_rate,
                  unsigned long long first_frame) {
    if(frames&&sample_rate==Hz&&first_frame<End){
        pthread_once(&once,compose);
        unsigned n=End-(unsigned)first_frame;
        if(n>frames)n=frames;
        memcpy(stereo,master[first_frame],n*2*sizeof(float));
        stereo+=2*n;
        frames-=n;
    }
    if(frames)memset(stereo,0,(size_t)frames*2*sizeof(float));
}
