// AXLE, 50 bars at 150 BPM. The signal is a function of the absolute
// sample number. A 3/16 echo is cheap enough to recompute instead of storing.
#include <math.h>

enum { rate = 48000, step = 4800, beat = 4*step, end = 200*beat };

typedef struct { float l,r; } Pair;
__attribute__((noinline)) static Pair tone(unsigned i) {

    int k=i/step, j=k&3, b=k/4;
    float l=0, r=0;
    if (i<end && (b<134 || b>=136)) {
        float t=(i%beat)*(1.f/rate), u=(i%step)*(1.f/rate);
        float f=fminf(1,fminf(320*u,10-100*u));
        unsigned x=i*0x9e3779b9u;
        float w=(int)((x^(x>>16))*0x21f0aaadu)*0x1p-31f;
        int live=b<112 || b>=136;
        float d=0;
        if (live) {
            // Swept kick, E1 gallop, accented hi-hat and snare.
            d=1.3f*sinf(274*t+16-16*expf(-57*t))*expf(-8*t);
            if (j && b>=8 && b<199) {
                float p=u*((k&31)==31 ? 388 : 259)+.9f;
                d+=(j==2?.86f:.62f)*f*expf(-7*u)*sinf(p+expf(-21*u)*sinf(2*p));
            }
            d+=w*expf((j==2?-24:-80)*u)*(j==2?.35f:.14f);
        }
        if (live ? b>=16 && (b&1) && b<199 : b>=120) {
            float v=live?t:(i%(b<128?9600:b<132?4800:2400))*(1.f/rate);
            d+=(w*.58f+.36f*sinf(1250*v))*expf(-35*v);
        }
        // Swell the fifth in the eight beats preceding the break.
        float pad=b<64?.04f:b<104||b>=136?.11f:b<112?.11f+.024f*(b-104):.3f;
        d+=pad*sinf(7.854f*t)*(sinf(i*.02155f)+sinf(i*.03235f)+sinf(i*.02165f));
        l=r=d;
        if (b==16 || b==184) {
            static const unsigned short toll[]={6208,4142,1035,0};
            float z=u*toll[j];
            float bell=.45f*f*expf(-15*u)*sinf(z+3*expf(-30*u)*sinf(2.41f*z));
            float pan=b==16?2-j:j;
            l+=bell*pan;
            r+=bell*(2-pan);
        }
        // Two different early reflections, both derived from earlier notes.
        float gain=.38f*f*expf(-14*u);
        for (int a=0;a<3;a++,k-=3,gain*=.62f) {
            int m=k/4;
            if (m<4 || m>=199 || (m>=134 && m<136)) continue;
            if (((m>=136?0xc94a:m<64?0x4249:0x9492)>>(k&15))&1) {
                static const unsigned short pitch[]={1035,1551,1231,1844,1035,2070,1551,1231,
                                                    1035,1231,1551,2324,2070,1844,1551,1162};
                float q=u*pitch[m&15]*((k&3)==2?2:1);
                float note=gain*sinf(q+2*expf(-28*u)*sinf(q*2.01f));
                l+=a==1?0:note;
                r+=a==1?note:.5f*note;
            }
        }
        float amp=.68f*fminf(1,fminf(i/128.f,b==133 ? 40-100*t : (end-1-i)*(1.f/beat)));
        l=amp*tanhf(l);
        r=amp*tanhf(r);
    }
    return (Pair){l,r};
}

void synth(float *left, float *right, unsigned start, unsigned count) {
    for (unsigned n=0; n<count; ++n) {
        Pair lr=tone(start+n);
        left[n]=lr.l; right[n]=lr.r;
    }
}
