// Free surface of a 300 x 480 mm basin. q[n*MX+m] is signed elevation
// (m) multiplying cos(m*pi*x/.30)*cos(n*pi*y/.48). The score is in music.h.
#ifndef MX
#define MX 16
#endif
#ifndef MY
#define MY 24
#endif
#ifndef WAVE_TICKS
#define WAVE_TICKS 96
#endif
static void waves(float t, float *q) {
    // A wall strike adds velocity, never displacement. Its Gaussian footprint
    // and the stronger damping of short waves suppress spectral ringing.
    q[0] = 0;
    for (int i=1; i<MX*MY; ++i) {
        int m=i%MX, n=i/MX;
        float x=m*10.47197551f, y=n*6.544984695f;
        float u=x*x+y*y, k=sqrtf(u);
        float d=1.f+.00004f*(u-438.649084f);
        float w=sqrtf((9.81f+.000072f*u)*k*tanhf(.048831083f*k)-d*d);
        float a=0;
        for(int j=(int)(t*8); j>=0 && j>(int)(t*8)-WAVE_TICKS; --j) {
            float p,l,r;
            if(j<512 && strike(j,&p,&l,&r)) {
                float s=t-j*.125f;
                a+=(l+(m&1?-r:r))*cosf(n*3.14159265f*p)*sinf(w*s)*expf(-d*s);
            }
        }
        // A local downward impulse excites short waves in proportion to k,
        // while the compliant rim lifts the symmetric transverse mode.
        q[i]=a*expf(-.000016f*u)/w*(i==2?.0075f:-.000014f*k);
    }
}
