#include "score.h"
#include <math.h>
#include <stdint.h>
#include <string.h>

/* RUNOUT. Each bar lasts two seconds. The sixteenth-note grid belongs to
   both the sequencer and the city. The needle marks eighths 1, 4 and 7. */
enum Instrument { NEEDLE, KICK, SKIN, HAT, BASS, GLASS, REED, STAR, BOW, SWELL, GROOVE, WALL };

typedef struct {
    float *out;
    unsigned rate, count;
    unsigned long long frame;
} Window;

typedef struct {
    unsigned char step, pitch, length, accent;
} Note;

/* Eight bars: Dm9 / Dm9 / Bbmaj9 / Bbmaj9 / Gm9 / Fmaj9/A / A7 / A7. */
static const int bass_root[8] = {38, 38, 34, 34, 31, 33, 33, 33};
static const int voicing[8][4] = {
    {53,57,60,64}, {53,57,62,64}, {53,57,60,62}, {53,57,62,65},
    {53,58,62,69}, {53,55,60,64}, {52,55,59,62}, {52,55,58,61}
};

static const Note tune[8][4] = {
    {{2,69,3,83}, {6,76,5,98}, {13,74,3,71}},
    {{1,77,6,100}, {9,76,3,77}, {13,72,3,68}},
    {{0,74,6,95}, {8,69,4,77}, {14,72,3,66}},
    {{3,65,4,86}, {9,69,6,83}},
    {{0,70,5,96}, {7,74,4,84}, {12,79,3,76}},
    {{2,77,6,99}, {11,76,4,78}},
    {{0,74,5,91}, {6,71,3,74}, {12,69,3,69}},
    {{2,73,7,94}, {12,67,2,63}, {15,69,1,56}}
};
static const Note answer[8][3] = {
    {{0,62,5,80}, {11,65,4,70}}, {{6,64,6,86}},
    {{5,65,4,79}, {11,62,3,71}}, {{0,60,5,76}, {7,62,6,85}},
    {{5,62,5,81}}, {{0,60,6,76}, {9,65,4,88}},
    {{4,64,6,82}}, {{0,61,5,88}, {9,64,4,73}}
};
static const Note high[8][3] = {
    {{0,81,8,89}}, {{5,79,5,79}, {12,81,3,74}},
    {{3,77,6,86}}, {{4,81,7,84}},
    {{2,82,7,98}, {11,81,3,73}}, {{0,79,7,87}, {10,77,4,78}},
    {{3,76,7,94}}, {{1,79,4,88}, {7,76,5,80}}
};
static const Note afterglow[6][2]={
    {{0,81,7,91},{10,76,4,77}}, {{2,74,8,87},{13,69,2,62}},
    {{1,70,5,72},{9,74,6,74}}, {{3,73,7,72}},
    {{0,74,6,80},{9,69,4,65}}, {{2,64,3,67},{7,62,7,65}}
};

/* Both the audio voices and their corresponding city lights read this
   arrangement. Echoes are acoustics and do not trigger a second light. */
typedef struct { const Note *notes; unsigned count; } Phrase;
static Phrase melody_for_bar(int bar, enum Instrument voice) {
    if (bar>=8 && bar<32) {
        if (voice==GLASS) return (Phrase){tune[bar%8],4};
        if (voice==REED && bar>=16) return (Phrase){answer[bar%8],3};
        if (voice==STAR && bar>=24) return (Phrase){high[bar%8],3};
    }
    if (voice==GLASS && bar>=33 && bar<39) return (Phrase){afterglow[bar-33],2};
    return (Phrase){NULL,0};
}

void score_light_ages(float seconds, float ages[3]) {
    if (!ages) return;
    ages[0]=ages[1]=ages[2]=4.f;
    if (!(seconds>=16.f && seconds<80.f) || (seconds>=64.f && seconds<66.f)) return;
    static const enum Instrument voices[3]={GLASS,REED,STAR};
    int current_bar=(int)(seconds*0.5f);
    int first_bar=seconds>=66.f ? 33 : 8;
    for (int bar=current_bar; bar>=first_bar && bar>=current_bar-2; --bar) {
        for (int v=0;v<3;++v) {
            Phrase p=melody_for_bar(bar,voices[v]);
            for (unsigned i=0;i<p.count;++i) {
                Note n=p.notes[i];
                float age=seconds-(2.f*bar+0.125f*n.step);
                if (n.length && age>=0.f && age<ages[v]) ages[v]=age;
            }
        }
    }
}

static inline float clamp01(float x) { return fminf(1.f, fmaxf(0.f, x)); }
static inline float smooth(float x) { x = clamp01(x); return x*x*(3.f-2.f*x); }

/* Symmetric seventh-order sine, phase measured in turns. */
static inline float wave(float phase) {
    phase += 0.25f;
    float x = 1.f - 4.f*fabsf(phase-floorf(phase)-0.5f);
    float z = x*x;
    return x*(1.570794f+z*(-0.645921f+z*(0.079487f-0.004361f*z)));
}

/* Binomial exponential envelope, smooth to zero at its finite end. */
static inline float decay(float x) {
    float y = fmaxf(0.f, 1.f - 0.03125f*x);
    y *= y; y *= y; y *= y; y *= y; return y*y;
}

static inline float random_value(uint32_t n) {
    n ^= n >> 16; n *= 0x21f0aaadu; n ^= n >> 15;
    n *= 0x735a2d97u; n ^= n >> 15;
    return (float)(n >> 9) * (2.f/8388608.f) - 1.f;
}

static inline float noise(float position, uint32_t salt) {
    uint32_t i = (uint32_t)position;
    float a = random_value(i + salt), b = random_value(i + salt + 1);
    return a + (b-a)*(position-(float)i);
}

/* Render into an intersecting block. Coordinates are always reconstructed
   from the note's first sample, so splitting a block cannot alter the mix. */
static void play(Window w, enum Instrument voice, float start, float gate,
                 int note, float level, float pan, uint32_t seed) {
    if (level <= 0.f) return;
    float tail;
    switch (voice) {
        case NEEDLE: tail = 0.32f; break;
        case KICK: tail = 0.57f; break;
        case SKIN: tail = 0.39f; break;
        case HAT: tail = gate; break;
        case BASS: tail = gate + 0.14f; break;
        case GLASS: tail = gate + 0.55f; break;
        case REED: tail = gate + 0.34f; break;
        case STAR: tail = gate + 0.88f; break;
        case BOW: tail = gate + 0.86f; break;
        case SWELL: tail = gate; break;
        case GROOVE: tail = gate+0.38f; break;
        case WALL: tail = gate+0.42f; break;
        default: return;
    }
    float end = fminf(start+tail, start < 64.f ? 64.f : 80.f);
    uint64_t onset = (uint64_t)((double)start*w.rate + 0.5);
    uint64_t stop = (uint64_t)((double)end*w.rate + 0.5);
    uint64_t begin = w.frame > onset ? w.frame : onset;
    uint64_t limit = w.frame+w.count < stop ? w.frame+w.count : stop;
    if (begin >= limit) return;
    float inv_rate = 1.f/(float)w.rate;
    float hz = note ? 440.f * exp2f(((float)note-69.f)/12.f) : 0.f;
    float left = level * sqrtf(0.5f*(1.f-pan));
    float right = level * sqrtf(0.5f*(1.f+pan));
    float *dst = w.out + 2*(begin - w.frame);
    unsigned offset = (unsigned)(begin - onset);
    unsigned length = (unsigned)(limit - begin);

    /* Dispatch once per note, outside each independent synthesis loop. */
    #define SAMPLES for (unsigned k=0; k<length; ++k, dst+=2)
    #define AGE ((float)(offset+k)*inv_rate)
    #define MONO(s) do { float m_ = (s); dst[0]+=left*m_; dst[1]+=right*m_; } while (0)
    switch (voice) {
        case NEEDLE: {
            /* The diamond bounces inside the suspension before its two metal
               modes ring down. Only the actual landings excite the arm body. */
            float drift=(random_value(seed+53u)*0.013f+1.f);
            SAMPLES {
                float t=AGE;
                float strike=noise(t*11930.f,seed)-0.42f*noise(t*3610.f,seed+7);
                float attack=smooth(t*3100.f);
                float bounce=fmaxf(0.f,t-.0043f);
                float bristle=0.57f*strike*(decay(t*260.f)+0.57f*smooth(bounce*2200.f)*decay(bounce*290.f));
                float metal=0.32f*wave(t*1537.f*drift)*decay(t*61.f)
                           +0.23f*wave(t*3427.f*drift)*decay(t*118.f)
                           +0.11f*wave(t*5741.f*drift)*decay(t*164.f);
                float body=wave(96.f*t+0.46f*(1.f-decay(t*35.f)))+0.17f*wave(t*307.f);
                float heel=(note?0.71f:0.15f)*body*decay(t*(note?23.f:53.f));
                float shell=note?0.089f*wave(t*679.f)*decay(t*22.f):0.f;
                MONO((bristle+metal+heel+shell)*attack);
            }
            break;
        }
        case KICK:
            SAMPLES {
                float t=AGE;
                float phase=45.9f*t+3.96f*(1.f-decay(27.f*t));
                float body=wave(phase)+0.13f*wave(phase*2.f+0.06f)*decay(t*34.f);
                MONO(smooth(t*1250.f)*(body*decay(t*7.6f) + 0.17f*noise(t*4930.f,seed)*decay(164.f*t)));
            }
            break;
        case SKIN:
            SAMPLES {
                float t=AGE;
                float brush=noise(t*12600.f,seed)-0.65f*noise(t*3170.f,seed+10);
                float shell=wave(178.f*t+0.8f*(1.f-decay(t*42.f)))+0.43f*wave(t*327.4f);
                float flams=decay(t*55.f) + (t>.013f ? 0.63f*decay((t-.013f)*45.f) : 0.f)
                                  + (t>.026f ? 0.52f*decay((t-.026f)*24.f) : 0.f);
                MONO(smooth(1200.f*t)*(0.31f*shell*decay(t*20.f)+0.74f*brush*flams));
            }
            break;
        case HAT:
            SAMPLES {
                float t=AGE;
                float fizz=noise(t*15900.f,seed)-0.87f*noise(t*6300.f,seed+12);
                float brass=wave(3531.f*t+0.37f*wave(5873.f*t));
                MONO(smooth(t*1500.f)*(0.8f*fizz+0.20f*brass)*decay(6.9f*t/gate)*smooth((gate-t)*220.f));
            }
            break;
        case BASS:
            SAMPLES {
                float t=AGE, phase=hz*(t-.00082f*(1.f-decay(t*31.f)));
                float cusp=decay(t*9.f);
                float val=0.91f*wave(phase+0.026f*wave(phase*2.f)*cusp)
                         +(0.20f+0.17f*cusp)*wave(phase*2.f+0.031f)
                         +(0.13f+0.13f*cusp)*wave(phase*3.f)
                         +0.09f*cusp*wave(phase*5.f)*decay(t*8.f);
                float env=smooth(t*117.f)*(0.51f+0.49f*decay(t*8.f))*decay(fmaxf(0.f,t-gate)*37.f);
                MONO(val*env);
            }
            break;
        case GLASS: {
            /* A plate's partials are inharmonic and split slightly along its
               two axes. Hard strokes brighten the onset, not the entire note. */
            float hard=clamp01(level*2.7f);
            float upper=clamp01((0.46f*w.rate-8.93f*hz)/(0.08f*w.rate));
            float spread=.035f+.18f*smooth((start-9.f)/17.f);
            SAMPLES {
                float t=AGE,p=t*hz;
                float release=decay(fmaxf(0.f,t-gate)*11.f);
                float env=smooth(t*(155.f+170.f*hard))*release;
                float belly=(.72f+.28f*decay(2.6f*t))*wave(p+.015f*wave(1.997f*p)*decay(t*4.f));
                float rim=wave(2.738f*p+.052f), twin=wave(2.752f*p+.135f);
                float ring=(rim*.64f+twin*.36f)*(.22f+.09f*hard)*decay(t*4.5f);
                float hammer=(.155f*wave(p*5.397f+.03f)*decay(t*13.f)
                            +.079f*upper*wave(p*8.93f+.12f)*decay(t*27.f))*hard;
                float width=spread*(rim-twin)*decay(t*4.8f);
                dst[0]+=left*env*(belly+ring+hammer+width);
                dst[1]+=right*env*(belly+ring+hammer-width);
            }
            break;
        }
        case REED: {
            float reed3=0.27f+0.12f*clamp01(1.f-fabsf(3.f*hz-1000.f)/540.f);
            float reed5=0.13f+0.10f*clamp01(1.f-fabsf(5.f*hz-1550.f)/640.f);
            SAMPLES {
                float t=AGE;
                float p=hz*(t-.00072f*(1.f-decay(21.f*t)))+.048f*wave(t*5.18f)*smooth((t-.092f)*3.4f);
                float breath=noise(3700.f*t,seed+811)-.43f*noise(650.f*t,seed+112);
                float reed=.78f*wave(p)+reed3*wave(3.f*p+.064f)+reed5*wave(5.f*p+.19f)
                           +.047f*wave(7.f*p+.33f)*decay(t*5.f);
                float air=.078f*breath*(.24f+.76f*decay(t*11.f));
                float env=smooth(t*17.f)*(.79f+.21f*decay(t*3.1f))*decay(fmaxf(0.f,t-gate)*19.f);
                MONO((reed+air)*env);
            }
            break;
        }
        case STAR:
            SAMPLES {
                float t=AGE,p=hz*t;
                float draw=smooth(t*3.3f);
                float body=.73f*wave(p+.014f*draw*wave(4.6f*t));
                float edge=.22f*wave(2.013f*p+.071f)+.13f*wave(4.061f*p+.12f)*decay(t*2.2f);
                float halo=.22f*draw*wave(1.0039f*p+.17f);
                float env=smooth(t*16.f)*(.61f+.39f*decay(t*3.7f))*decay(fmaxf(0.f,t-gate)*7.9f);
                dst[0]+=left*env*(body+edge+halo);
                dst[1]+=right*env*(body+edge+.22f*draw*wave(.9965f*p+.17f));
            }
            break;
        case BOW:
            SAMPLES {
                float t=AGE,p=hz*t;
                float drift=0.021f*wave(t*1.31f + (float)(note%9)*0.13f);
                float env=smooth(t*2.4f)*(0.8f+0.2f*wave(t*0.33f+0.02f*note))
                         *decay(fmaxf(0.f,t-gate)*7.3f);
                float core=0.54f*wave(p+drift)+0.13f*wave(2.f*p+0.09f)+0.05f*wave(3.f*p+drift);
                dst[0]+=left*env*(core+0.31f*wave(p*0.9988f+0.31f));
                dst[1]+=right*env*(core+0.31f*wave(p*1.0013f+0.26f));
            }
            break;
        case SWELL:
            SAMPLES {
                float t=AGE, u=t/gate;
                float rise=smooth(u)*smooth((gate-t)*18.f);
                float air=noise(t*(1400.f+u*5100.f),seed);
                float tone=wave(t*hz+0.06f*wave(t*hz*1.994f));
                float v=rise*rise*(0.45f*tone+0.42f*air);
                dst[0]+=left*v;
                dst[1]+=right*(v+0.23f*rise*rise*noise(t*7500.f,seed+37));
            }
            break;
        case GROOVE: {
            /* The cutting edge sticks and slips. The amber scratch gradually
               leaves a pitched pair of wall resonances as the camera dives. */
            float depth=smooth((start-6.f)/17.f);
            float rough=.17f*(1.f-depth)+.045f;
            SAMPLES {
                float t=AGE,p=t*hz;
                float pressure=smooth(t*13.f)*decay(fmaxf(0.f,t-gate)*19.f);
                float drag=noise(t*803.f,seed+291)+.48f*noise(t*2760.f,seed+53);
                float rasp=rough*drag*(.40f+.60f*fabsf(wave(27.f*t+.36f*noise(t*29.f,seed))));
                float core=wave(p+.020f*noise(t*42.f,seed+740))*(.11f+.42f*depth);
                float leftWall=wave(2.713f*p+.09f), rightWall=wave(2.744f*p+.11f);
                float ring=(.22f-.07f*depth)*decay(t*1.7f);
                float metallic=.087f*wave(4.378f*p+.14f)*decay(4.2f*t);
                dst[0]+=left*pressure*(rasp+core+ring*leftWall+metallic);
                dst[1]+=right*pressure*(rasp+core+ring*rightWall+metallic);
            }
            break;
        }
        case WALL:
            /* A short reflection keeps pitch and loses the bright hammer.
               Two unequal wall distances give depth without delaying bass. */
            SAMPLES {
                float t=AGE, p=t*hz;
                float color=wave(p)+.22f*wave(p*2.742f+.11f)*decay(t*4.1f);
                float env=smooth(t*56.f)*(.48f+.52f*decay(5.7f*t))*decay(fmaxf(0.f,t-gate)*17.f);
                MONO(color*env);
            }
            break;
    }
    #undef SAMPLES
    #undef AGE
    #undef MONO
}

static void phrase(Window w, int bar, int step,
                   enum Instrument voice, float t, float velocity, float pan, uint32_t seed) {
    Phrase p=melody_for_bar(bar,voice);
    for (unsigned i=0; i<p.count; ++i) {
        Note n=p.notes[i];
        if (!n.length || n.step!=step) continue;
        float gate=0.125f*n.length-0.035f;
        float level=velocity*n.accent*0.01f;
        play(w,voice,t,gate,n.pitch,level,pan,seed);
        if (voice==GLASS) {
            float room=smooth((t-10.f)/19.f);
            /* The walls separate as the groove opens into a street. Their
               unequal distances move the reflection while the attack stays put. */
            play(w,WALL,t+.021f+.025f*room,gate*.74f,n.pitch,level*(.095f+.11f*room),.70f,seed);
            play(w,WALL,t+.057f+.047f*room,gate*.66f,n.pitch,level*(.065f+.10f*room),-.79f,seed);
            if (n.length>=5)
                play(w,WALL,t+.375f,gate*.50f,n.pitch,level*(bar>=33?.28f:.16f),.44f,seed);
        }
    }
}

static void conduct(Window w, unsigned tick) {
    int bar=(int)(tick/16), step=(int)(tick%16), h=bar%8;
    float t=(float)tick*0.125f;
    uint32_t seed=tick*19793u+9031u;
    if (bar==32) return;

    if (bar>=33) {
        int coda=bar-33;
        if ((coda==0 && step==0) || (bar==39 && step==8))
            play(w,NEEDLE,t,0.f,coda==0, coda==0 ? 0.76f : 0.31f,0.f,seed);
        if (coda==0 && step==0) play(w,KICK,t,0.f,0,0.31f,0.f,seed);
        if (coda<6 && step==0) {
            int chord=coda==0 ? 0 : coda==1 ? 2 : coda==2 ? 4 : coda==3 ? 6 : 0;
            static const float spread[4]={-0.68f,0.53f,-0.31f,0.74f};
            for (int i=0;i<4-coda/2;i++)
                play(w,BOW,t,1.6f,voicing[chord][i],0.088f*(1.f-0.085f*coda),spread[i],seed);
        }
        phrase(w,bar,step,GLASS,t,0.35f*(1.f-coda*0.07f),-0.14f,seed);
        if(coda<5 && step==0)
            play(w,BASS,t,0.82f,coda==1?34:coda==2?31:coda==3?33:38,0.32f*(1.f-coda*0.12f),0,seed);
        return;
    }

    /* Count the three marks in the opening. The first stylus has half a
       second to fall before impact; later bars restore the downbeat. */
    if ((bar==0 ? step==4 : step==0) || step==6 || step==12) {
        float strength=step==6?0.54f:step==12?0.72f:1.f;
        float distance=smooth((t-8.f)/22.f);
        float amp=bar==0 && step==4 ? 0.76f : .44f-.255f*distance;
        float pan=step==6 ? -0.24f : step==12 ? 0.30f : -0.04f;
        play(w,NEEDLE,t,0.f,bar==0 && step==4,amp*strength,pan,seed);
        if (bar<16)
            play(w,NEEDLE,t+.0125f+.090f*distance,0.f,0,amp*strength*(.12f+.12f*distance),-pan+.36f,seed+11);
    }

    if (bar>=2 && step==0) {
        static const float spread[4]={-0.76f,0.59f,-0.38f,0.82f};
        int chord=bar<8 ? (bar<5?0:bar<7?2:7) : h;
        int voices=bar<5?2:4;
        float level=bar<8 ? 0.038f+(bar-2)*0.014f : bar<16 ? 0.102f : 0.087f;
        /* Allow the single reed reply and the last inhale to speak. */
        if (bar==23 || bar==31) level*=.70f;
        for (int i=0;i<voices;i++) {
            float width=.31f+.69f*smooth((t-5.f)/22.f);
            play(w,BOW,t,bar==31?1.36f:1.80f,voicing[chord][i],level,spread[i]*width,seed);
        }
    }
    if (bar>=3 && bar<=14 && (step==0 || step==6 || step==12)) {
        /* Scrape the same rising fifth and falling step later sung by glass.
           Once the buildings become legible the grain takes a back seat. */
        static const int contour[3]={0,7,5};
        int hit=step==0?0:(step==6?1:2);
        int tonic=bar<8 ? (bar<6?62:bar==6?58:57) : bass_root[h]+24;
        float carved=smooth((t-5.f)/8.f)*(1.f-smooth((t-17.f)/13.f));
        float rotation=hit==0?-.20f:hit==1?.42f:-.53f;
        play(w,GROOVE,t+.014f,hit==0?.48f:hit==1?.36f:.29f,tonic+contour[hit],
             carved*(hit==1?.30f:.245f),rotation*(.35f+.65f*smooth((t-8.f)/14.f)),seed);
    }
    if (bar>=6 && bar<8 && (step==0 || step==12))
        play(w,BASS,t,.42f,bar==6?34:33,(.11f+.07f*(bar-6))*(step==0?1.f:.67f),0.f,seed);
    if (bar<8) return;

    /* The reflection grows out of the street before each change in scale. */
    if ((bar==15 || bar==23 || bar==27) && step==8)
        play(w,SWELL,t,1.0f,bar==27?81:76,bar==27?0.29f:0.19f,0.14f,seed);

    int root=bass_root[h];
    if (step==0 || step==6 || (bar>=12 && step==12) || (bar>=16 && step==15 && (h&1))) {
        int pitch=root+(step==12 ? (h==7?7:12) : 0);
        if (step==15) pitch=bass_root[(h+1)%8]+(h==7?-1:2);
        float dur=step==0 ? (bar<16?0.55f:0.39f) : step==6?0.37f:step==12?0.19f:0.086f;
        play(w,BASS,t+(step==0 && bar>=16?0.042f:0.f),dur,pitch,
             (.27f+.22f*smooth((t-16.f)/10.f))*(step==0?1.f:step==6?0.82f:0.66f),0.f,seed);
    }
    float entry=smooth((t-15.f)/10.f);
    phrase(w,bar,step,GLASS,t,.25f+.096f*entry,-0.16f,seed);
    phrase(w,bar,step,REED,t,.245f,.48f,seed);
    phrase(w,bar,step,STAR,t,.22f,-.52f,seed);

    /* The needle keeps the additive rhythm while the drums play across it.
       The last bar narrows down to a single breath before the stylus lift. */
    if ((bar==23 && step>=8) || (bar==31 && step>=8)) return;
    if (bar>=12 && (step==0 || (step==8 && bar>=14) ||
        (bar>=16 && (step==4 || step==12)) || (bar>=20 && h==3 && step==14))) {
        float amp=bar<16?0.31f:0.63f;
        play(w,KICK,t,0.f,0,amp*(step==14?0.56f:step==4?0.87f:1.f),0.f,seed);
    }
    if (bar>=14 && (step==12 || (bar>=16 && step==4) || (bar>=24 && h==5 && step==10))) {
        float amp=step==10?0.12f:bar<16?0.18f:0.39f;
        play(w,SKIN,t+0.008f,0.f,0,amp,-0.07f,seed);
        play(w,SKIN,t+0.103f,0.f,0,amp*0.095f,0.57f,seed+9);
    }
    if (bar>=12 && ((step%4==2) || (bar>=24 && (step%4==0 || (h==3 && step>12))))) {
        int open=step==14 && (h%2==0);
        float amp=(step%4==2?0.207f:0.094f)*(bar<16?0.62f:1.f);
        play(w,HAT,t+(step%4==2?0.007f:0.001f),open?0.24f:0.095f,0,
             amp*(step==6?0.81f:1.f),step%8<4?-0.41f:0.45f,seed);
    }
}

void score_render(float *stereo, unsigned frames, unsigned sample_rate, unsigned long long first_frame) {
    if (!stereo || frames==0) return;
    memset(stereo,0,(size_t)frames*2*sizeof(float));
    if (sample_rate==0 || first_frame>=80ull*sample_rate) return;
    unsigned long long left=80ull*sample_rate-first_frame;
    if (frames>left) frames=(unsigned)left;
    Window w={stereo,sample_rate,frames,first_frame};
    /* A bow lasts fewer than three seconds including its release. */
    unsigned tick=(unsigned)(8*first_frame/sample_rate);
    unsigned last=(unsigned)(8*(first_frame+frames-1)/sample_rate);
    /* A tick may round to the previous sample with odd sample rates. */
    if(last<639) ++last;
    for (unsigned i=tick>25?tick-25:0; i<=last; ++i) conduct(w,i);

    float inv_rate=1.f/(float)sample_rate;
    for (unsigned i=0;i<frames;++i) {
        uint64_t frame=first_frame+i;
        float t=(float)frame*inv_rate;
        if (frame>=64ull*sample_rate && frame<66ull*sample_rate) { stereo[2*i]=stereo[2*i+1]=0.f; continue; }
        float edge=t<64.f ? smooth((64.f-t)*18.f) : smooth((80.f-t)*6.f);
        float l=stereo[2*i],r=stereo[2*i+1];
        /* The same worn spot passes the stylus once per revolution. The
           noise floor follows contact and stops with the final dry tap. */
        float contact=t<64.f ? smooth((t-0.5f)*60.f) : smooth((t-66.f)*60.f)*smooth((79.05f-t)*6.f);
        if (contact>0.f) {
            float angle=t*(5.f/9.f);
            float wear=decay(31.f*fabsf(angle-floorf(angle)-0.71f));
            float grain=contact*(0.0038f+0.010f*wear);
            float center=noise(t*8797.f,89131u);
            l+=grain*(center+0.52f*noise(t*11353.f,971u));
            r+=grain*(center+0.52f*noise(t*10813.f,4349u));
        }
        float peak=fmaxf(fabsf(l),fabsf(r));
        /* A linked stereo soft knee leaves quieter passages at unity gain. */
        float gain=1.085f*edge/(1.f+0.58f*fmaxf(0.f,peak-0.42f));
        stereo[2*i]=fminf(0.985f,fmaxf(-0.985f,l*gain));
        stereo[2*i+1]=fminf(0.985f,fmaxf(-0.985f,r*gain));
    }
}
