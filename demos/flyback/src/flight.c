#include "flight.h"
#include <math.h>

/* Bars from first kick. World grid in X,Z, Y up. Keep the heading unwrapped
   as we turn past the mast. Lens is tan(vertical field of view / 2). */
static const float path[][8] = {
  // bar      X     Y      Z    yaw  pitch bank   lens
  { -4,    -.11f,.155f, -24,    0,  0,     0,   .58f},
  {  0,    -.08f,.142f, -13,    2, -1,    -4,   .59f},
  {  2,     .10f,.074f,  -7,   -3,  3,     7,   .64f},
  {  4,    -.08f,.058f,   0,    0,  2,    -3,   .68f},
  {  6,     .06f,.22f,    9,    2,  5,     6,   .72f},
  {  7.5f, -.04f,.154f,  16,   -4,  0,    -9,   .68f},
  {  8,    -.13f,.118f,  18.4f,-22, 0,   -32,   .70f},
  {  8.5f,-1.62f,.107f,  20,  -76,  1,   -43,   .77f},
  {  9,   -4.05f,.09f,   20,  -94,  4,   -12,   .68f},
  { 10,   -9,   .34f,    20.1f,-89, 3,     7,   .61f},
  { 11.5f,-16,  .24f,    20,  -77, -4,    24,   .69f},
  { 12,   -17.8f,.145f,  21.44f,-27,0,    45,   .74f},
  { 12.5f,-18,  .11f,    23.7f,  2, 1,    14,   .67f},
  { 14,   -17.95f,.087f, 30,    -1, 4,    -6,   .64f},
  { 16,   -18,  .36f,    38,     9,11,     4,   .62f},
  { 17,   -18,  .97f,    42,     23,18,    18,   .64f},
  { 18,   -17.9f,2.28f,  46,    55,18,    30,   .69f},
  { 19,   -16.6f,3.95f,  49,    82,17,    37,   .71f},
  { 20,   -14.4f,5.9f,   51,    96,17,    31,   .69f},
  { 22,   -9,    9.8f,   52,   128,13,    40,   .65f},
  { 24,   -3,   14,      51,   208,-6,    33,   .62f},
  { 26,    1,   18.4f,   46,   233,-20,    20,   .54f},
  { 28,    1.2f,21,      40,   196,-24,   -5,   .51f},
  { 30,     .32f,22,     36,   181,-32,   -3,   .45f},
  { 31.5f,  .11f,22.14f, 34.1f,179,-35,    0,   .41f},
  { 32,     .08f,22.08f, 33.6f,180,-39,    3,   .45f},
  { 33,     .02f,20.5f,  32,   182,-70,   29,   .70f},
  { 34.5f, -.12f,14,     30,   184,-81,   55,   .75f},
  { 36,     .02f,5.4f,   28.6f,178,-74,   24,   .74f},
  { 37,     .12f,1.46f,  27,   179,-40,   -9,   .69f},
  { 38,     .07f,.23f,   24,   181, -3,  -14,   .64f},
  { 38.5f,  .03f,.12f,   22.35f,185, 1,   -5,   .61f},
  // On the way back skim OVER the tram at Z=12.5, under the next.
  { 39.5f, -.08f,.075f, 18.8f,181,  4,    6,   .65f},
  { 40,    -.11f,.168f,  17,   178, 15,   16,   .69f},
  { 40.75f, .01f,1.04f,  14,   175, 13,   23,   .72f},
  { 41.25f, .16f,1.51f,  12,   179, -9,   -9,   .65f},
  { 42,     .01f,.72f,    9,   184,-19,  -23,   .72f},
  { 42.65f,-.08f,.118f, 6.17f,178, -2,  -13,   .71f},
  { 43.25f, .01f,.084f, 3.5f, 178,  4,    3,   .68f},
  { 44,     .11f,.064f,   0,   182,  3,    5,   .72f},
  { 46,    -.08f,.063f, -11,   179,  1,   -4,   .74f},
  { 48,     .03f,.091f, -24,   180,  3,    0,   .76f},
  { 50,     .03f,.091f, -37,   180,  3,    0,   .76f}
};

static float ease(float x) {
    x=fminf(1,fmaxf(x,0));
    return x*x*(3-2*x);
}

void flight_frame(float seconds, float width, float height, float headroom, float *f) {
    float b=fminf(48,fmaxf(0,seconds*.6f));
    int k=1;
    while (path[k+1][0]<b) k++;
    const float *a=path[k-1], *p=path[k], *q=path[k+1], *d=path[k+2];
    float delta=q[0]-p[0], u=(b-p[0])/delta, v=1-u;
    float pose[8];
    for(int i=1;i<8;i++){
        float m=(q[i]-a[i])/(q[0]-a[0]);
        float n=(d[i]-p[i])/(d[0]-p[0]);
        pose[i]=p[i]+u*u*(3-2*u)*(q[i]-p[i])+delta*u*v*(v*m-u*n);
    }
    const float rad=.01745329252f;
    float x=sinf(pose[4]*rad), z=cosf(pose[4]*rad);
    float pitch=pose[5]*rad, down=sinf(pitch), level=cosf(pitch);
    float s=sinf(pose[6]*rad), c=cosf(pose[6]*rad);
    f[0]=width; f[1]=height; f[2]=seconds; f[3]=headroom;
    f[4]=pose[1]; f[5]=pose[2]; f[6]=pose[3]; f[7]=pose[7];
    f[8]=level*x; f[9]=down; f[10]=level*z;
    f[12]=z*c+x*down*s; f[13]=-level*s; f[14]=-x*c+z*down*s;
    f[16]=z*s-x*down*c; f[17]=level*c; f[18]=-x*s-z*down*c;
    // Derive event phases from the audio frame, never from a display counter.
    int sample=(int)roundf(seconds*48000);
    int beat=sample/20000;
    float y=(sample%20000)/20000.f;
    int live=beat<126||(beat>=128&&beat<192);
    f[11]=live?expf(-6*y):0;
    int rolling=(beat>=64&&beat<96)||beat>=128;
    f[15]=live&&beat>=16&&beat<191&&(rolling?y>=.25f:y>=.5f)
          ?expf(-9*(rolling?fmodf(y,.25f):y-.5f)):0;
    f[19]=live&&beat>=4&&beat<191?expf(-9*fmodf(y+.5f,1)):0;
    f[20]=ease((b-16)/11);
    f[21]=ease((pose[7]-.47f)/.26f);
    int chime=sample-(beat<96?16:176)*20000;
    f[22]=chime>=0&&chime<15000?expf(-7*(chime%5000)/5000.f):0;
    f[23]=1-ease((seconds-79.58f)*13);
}
