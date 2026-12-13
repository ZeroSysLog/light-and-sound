#pragma once
#include <math.h>

// MINAMO · hammered rim. One character per sixteenth at 120 bpm.
// A..O move from the front to the far end. Lowercase hits the opposite edge.
// Both edges lock to the same hammer from bar 21 until the long release.
static int strike(int tick, float *y, float *left, float *right) {
    static const char line[] =
        "    F  I  K     " "                " "e               " "                "
        "F  I  K   i     " "f  i  k  j  h   " "D  F  I   f  k  " "c  j  H  g  e   "
        "D  i  K  f  N i " "e  J  n  I  L k " "C  h  J  e  M j " "b  f  I l k i f "
        "D iK f N iK f I " "e Ik e L j K j i" "C hJ f M gJ h L " "b iL k I h F i k"
        "DfiKfnIkFniKfInK" "CehJemHjEmhJeHmJ" "BiFkIlKnFiKlInOk" "                "
        "F   I   K   N   " "D   F   I   K   " "C   H   J   M   " "B   E   I   L   "
        "D   K   M   N   " "C   J   L   M   " "B   I   K   L   " "D   F   I   O   "
        "                " "                " "F               " "                ";
    int c = line[tick], pair = tick>=320 && tick<448;
    float v = c==32 ? 0 : tick%16==0 || tick==4 ? 1 : tick%4==0 ? .8f : tick%2==0 ? .63f : .41f;
    *y = (c&15)*.0625f;
    *left = c<96 ? v : 0;
    *right = pair || c>=96 ? v : 0;
    return c!=32;
}

// Sum velocity impulses at tuned positions. Even and odd flexural pairs
// receive L+R and L-R. The odd modes die away during paired unison.
// Destination holds 3,072,000 zeroed stereo frames, interleaved.
static void synth(float *stereo) {
    static const unsigned short hz10[] = {0,490,550,654,734,1100,1468,1746,1960,2200,2616,2937,3296,3492,4400,5873};
    static const float mode[][3] = {
        {1,.19f,2.7f},{1.006f,.11f,4},
        {2.003f,.117f,3.2f},{2.019f,.061f,4.8f},
        {3.004f,.082f,4.5f},{3.013f,.037f,7},
        {5.373f,.054f,9},{6.18f,.042f,13},
        {8.274f,.045f,24},{10.765f,.035f,36},
        {15.69f,.045f,92},{21.14f,.04f,135}
    };
    for(int t=0;t<512;t++) {
        float y,l,r;
        if(!strike(t,&y,&l,&r)) continue;
        for(int m=0; m<12;m++) {
            float w=hz10[(int)(y*16)]*(6.2831853f/480000)*mode[m][0];
            float d=expf(-mode[m][2]/48000);
            float a=cosf(w)*d,b=sinf(w)*d,s=m&1?-1:1;
            float x=mode[m][1]*(l+s*r),z=0;
            for(int i=t*12000;i<(t+32)*12000;i+=2) {
                stereo[i]+=z;
                stereo[i+1]+=s*z;
                float q=a*x-b*z;
                z=b*x+a*z;
                x=q;
            }
        }
    }
    // Crossed room returns. Keep the centre image and let the rim ring away.
    for(int i=16800;i<6144000;i++)
        stereo[i]+=.27f*stereo[i-((i&1)?16729:14503)]+.23f*stereo[i-8018];
}
