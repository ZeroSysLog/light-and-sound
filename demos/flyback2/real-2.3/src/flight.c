#include "flight.h"
#include <math.h>

// World units are city blocks. Angles are degrees, lens = tan(vertical FOV/2).
// The bank column leans into each bend a fraction before the heading changes.
// Rolls below are extra winding about the current sightline, never folded at pi.
static const float path[][8] = {
 // bar        x    y       z      yaw pitch bank  lens
  { -4,       0, .18f,    -25,      0,  2,    0, .58f},
  {  0,   -.13f, .082f,   -14,      4,  2,    9, .61f},
  {  1,    .10f, .064f,   -11,      0,  3,   -8, .66f},
  {  2,    .015f,.115f,    -8,     -3,  5,    0, .67f},
  {  3.5f,-.08f, .21f,     -2.3f,   2,  2,    0, .71f},
  {  4,       0, .247f,      0,     2,  0,    0, .74f},
  {  4.5f, .04f, .19f,       2.4f, -3, -1,    0, .73f},
  {  6,   -.13f, .09f,       9,     2,  3,    0, .70f},
  {  7,    .15f, .126f,     13.6f,  1,  5,   14, .64f},
  {  7.6f, .05f, .171f,     16.6f, -3,  0,  -22, .68f},
  {  8,   -.14f, .152f,     18.5f,-22, -1,  -74, .76f},
  {  8.3f,-.73f, .116f,     19.57f,-59, 0,  -87, .79f},
  {  8.6f,-1.9f, .089f,     19.97f,-86, 4,  -56, .75f},
  {  9.1f,-4.28f,.10f,      20.12f,-94, 4,   13, .68f},
  { 10,   -8.9f, .41f,      19.82f,-88, 1,   -8, .62f},
  { 11,  -14,    .16f,      20.13f,-91, 0,   -5, .69f},
  { 11.5f,-16.3f,.093f,     20.03f,-76, 1,   61, .75f},
  { 11.87f,-17.59f,.165f,   20.8f, -36, 4,   86, .79f},
  { 12.2f,-18,   .256f,     22.18f, -4, 1,   41, .72f},
  { 12.75f,-18.11f,.166f,   24.69f,  3,-1,    0, .65f},
  { 13.75f,-18,  .244f,     29,      1, 3,    0, .78f},
  { 14.75f,-17.9f,.095f,    33.36f, -2, 4,    0, .73f},
  { 16,  -18.1f, .32f,      38,      8,14,   26, .62f},
  { 17,  -18,    .91f,      42,     22,21,   47, .66f},
  { 18,  -17.8f,2.43f,      46,     45,24,   67, .73f},
  { 19,  -16.3f,4.15f,      49.5f,  83,17,   18, .68f},
  { 20.5f,-12,  7.3f,       51.6f, 111,14,   33, .74f},
  { 22,   -7,  10.3f,       51.5f, 169, 7,   18, .65f},
  { 23.5f,-4.9f,13.8f,      48,    225, 5,   63, .66f},
  { 25,   -5.5f,16.9f,      43.8f, 265,11,   38, .61f},
  { 26.5f,-9,  19.1f,       41,    289, 1,    0, .59f},
  { 28,  -13,  21.2f,       43,    357,-22,   0, .54f},
  { 29,  -13,  22.1f,       46,    408,-32,  11, .61f},
  { 30,  -10,  22.78f,      48,    453,-31,  -9, .62f},
  { 31,   -5.5f,23.36f,     46.8f, 494,-35,   0, .57f},
  { 32.5f, -.6f,23.9f,      40.2f, 540,-32,   0, .47f},
  { 33.5f,  .22f,24,        36.3f, 542,-35,   2, .42f},
  { 34,     .08f,23.91f,    34.6f, 540,-42,   0, .47f},
  { 35,       0,21.45f,     32,    539,-72, -11, .68f},
  { 36,       0,17,         30,    540,-81,   0, .75f},
  { 37,       0,11.55f,     29,    540,-84,   7, .78f},
  { 38,     .02f,5.58f,     28.6f, 539,-75,   0, .75f},
  { 39,     .16f,1.46f,     27,    537,-38, -54, .73f},
  { 40,     .04f,.23f,      24,    546, -3,  38, .69f},
  { 40.5f, -.12f,.12f,      22.35f,543,  1,  14, .65f},
  { 41.5f,  .07f,.075f,     18.8f, 536,  4, -13, .69f},
  { 42,     .11f,.168f,     17,    541, 16,   0, .71f},
  { 42.75f, .01f,1.04f,     14,    543, 13,  12, .75f},
  { 43.25f,-.14f,1.56f,     12,    539, -9,   0, .66f},
  { 44,     .04f,.72f,       9,    536,-19, -21, .76f},
  { 44.5f,  .14f,.15f,       6.8f, 543, -5,   0, .71f},
  { 45.25f,-.12f,.084f,      3.6f, 541,  4,  19, .73f},
  { 46,    -.07f,.055f,      0,    537,  2,  -3, .77f},
  { 47.5f,  .13f,.158f,     -9,    541,  1,   9, .72f},
  { 49,    -.14f,.057f,    -19,    538,  1,  -6, .77f},
  { 50,     .04f,.10f,     -26,    540,  3,   0, .81f},
  { 52,     .04f,.10f,     -40,    540,  3,   0, .81f}
};
// Bar, duration, half-turns, excursion perpendicular to the sightline.
static const float moves[][4]={
    {2,1.5f,1,.059f}, {4.5f,1.5f,1,.06f}, {12.75f,2,-2,.093f},
    {19,3,2,.73f}, {26.5f,1.5f,1,.58f}, {31,1.5f,-1,.55f},
    {34,4,-4,.83f}, {42,2.5f,2,.079f}
};
static float ease(float x) {
    x=fminf(1,fmaxf(x,0));
    return x*x*(3-2*x);
}
// Integrate a trapezoidal angular velocity: one fifth entry and exit ramps.
static float spin(float t) {
    float h=fminf(t,1-t);
    float u=h<.2f?3.125f*h*h:1.25f*(h-.1f);
    return t<.5f?u:1-u;
}
void flight_frame(float seconds, float width, float height, float headroom, float *f) {
    float b=fminf(50,fmaxf(0,seconds*.625f));
    int k=1;
    while(path[k+1][0]<b)k++;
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
    float bank=pose[6], radius=0;
    for(unsigned j=0;j<sizeof moves/sizeof *moves;j++){
        const float *move=moves[j];
        float t=(b-move[0])/move[1];
        if(t<=0)break;
        if(t>=1){bank+=180*move[2];continue;}
        bank+=180*move[2]*spin(t);
        radius=move[3]*ease(5*t)*ease(5-5*t);
        break;
    }
    float s=sinf(bank*rad), c=cosf(bank*rad);
    f[0]=width; f[1]=height; f[2]=seconds; f[3]=headroom;
    f[8]=level*x; f[9]=down; f[10]=level*z;
    f[12]=z*c+x*down*s; f[13]=-level*s; f[14]=-x*c+z*down*s;
    f[16]=z*s-x*down*c; f[17]=level*c; f[18]=-x*s-z*down*c;
    // Offset the actual eye under the axis, so near surfaces move in parallax.
    for(int i=0;i<3;i++)f[4+i]=pose[1+i]-radius*f[16+i];
    f[7]=pose[7]+radius*.045f;
    int sample=(int)roundf(seconds*48000), beat=sample/19200;
    float y=(sample%19200)/19200.f;
    int live=beat<112||(beat>=120&&beat<134)||(beat>=136&&beat<200);
    f[11]=live?expf(-6*y)*(beat>=120&&beat<134?.5f:1):0;
    f[15]=((beat>=8&&beat<112)||(beat>=136&&beat<199))&&y>=.25f
        ?expf(-9*fmodf(y,.25f))*(y>=.5f&&y<.75f?1:.68f):0;
    f[19]=live&&beat<199?expf(-9*fmodf(y+.5f,1)):0;
    f[20]=ease((b-16)/10);
    f[21]=ease((pose[7]-.47f)/.28f);
    int chime=sample-(beat<100?16:184)*19200;
    f[22]=chime>=0&&chime<14400?expf(-7*(chime%4800)/4800.f):0;
    f[23]=1-ease((seconds-79.6f)*8);
}
