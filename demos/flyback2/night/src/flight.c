#include "flight.h"
#include <math.h>

// World units are city blocks. Angles are degrees, lens = tan(vertical FOV/2).
// The bank column leans into each bend a fraction before the heading changes.
// Rolls below are extra winding about the current sightline, never folded at pi.
static const float path[][8] = {
 // bar         x       y       z    yaw  pitch   bank   lens
  {   -4,        0,   0.14f,     -24,    0,    0,    0, 0.59f},
  {    0,   0.075f,  0.105f,  -13.7f,   -1,    5,   -2, 0.61f},
  {    1,   -0.12f,  0.076f,  -10.6f,    3,    4,    7, 0.63f},
  {    2,   0.134f,  0.123f,  -7.65f,    1,    2,   -6, 0.66f},
  {    3,   -0.09f,  0.107f,      -4,   -2,    4,    4, 0.68f},
  {    4,  -0.012f,  0.203f,       0,    1,    5,   -1, 0.71f},
 // The west bank. Lift over the embankment, then split the first two rows.
  { 4.5f,   0.025f,   0.32f,   1.95f,   -9,   20,  -28,  0.7f},
  {    5,  -0.355f,   0.99f,   3.81f,  -42,   18,  -53, 0.69f},
  { 5.5f,  -1.795f,   1.43f,  4.945f,  -69,    6,  -24, 0.64f},
  {    6,  -3.725f,  1.295f,  5.405f,  -64,  -10,   30, 0.66f},
  { 6.5f,   -5.51f, 0.6792f,  6.445f,  -42,   -8,    5, 0.68f},
  {    7,   -6.28f, 0.5978f,  7.965f,  -62,    4,  -49,  0.7f},
  { 7.5f,   -7.98f, 0.7068f,  8.055f,  -92,    4,  -25, 0.71f},
 // Turn between the row at x = -13 and the next glass front.
  {    8,  -10.05f, 0.7106f,  7.915f,  -88,    1,   19, 0.67f},
  { 8.5f, -11.735f, 0.5796f,   8.33f,  -57,    1,   48,  0.7f},
  {    9, -12.805f, 0.4974f,  9.405f,  -19,    3,   45, 0.69f},
  { 9.5f,  -13.03f,  0.496f,  11.09f,    1,    3,   12, 0.67f},
  {   10,  -12.99f, 0.5292f, 12.865f,   14,    5,   26,  0.7f},
  {10.5f, -12.415f, 0.5766f,  14.44f,   50,   10,   36, 0.68f},
  {   11,  -10.81f, 0.9186f, 15.245f,   61,   13,    1, 0.69f},
  {11.5f,  -9.105f, 1.2878f, 16.135f,   34,    6,  -44, 0.68f},
 // Cross the transverse canal on an oblique line, passing above a roof edge.
  {   12,   -8.38f, 1.2754f, 17.825f,   -3,   -9,  -44,  0.7f},
  {12.5f,   -8.71f, 0.6782f,  19.41f,  -53,   -9,  -53, 0.69f},
  {   13, -10.255f, 0.3946f,  19.93f,  -78,    3,    4, 0.72f},
  {13.5f, -12.315f, 0.5132f,  20.15f,  -58,    9,   46, 0.68f},
  {   14, -13.785f, 0.8332f, 21.245f,  -14,    5,   39, 0.66f},
  {14.5f, -13.905f, 0.6806f, 23.305f,   12,   -2,   27,  0.7f},
  {   15,  -13.33f, 0.5432f, 25.185f,   40,    3,   31, 0.68f},
  {15.5f, -11.925f, 0.6096f, 26.635f,   54,    4,   -2, 0.66f},
 // Reverse the bank again into the offices west of the tower.
  {   16, -10.405f, 0.5608f,  27.71f,   40,    4,  -27, 0.67f},
  {16.5f,  -9.665f, 0.6074f, 29.055f,    0,    2,  -44, 0.69f},
  {   17,  -10.04f, 0.5598f, 30.715f,  -35,    3,  -36, 0.71f},
  {17.5f,  -11.18f, 0.4926f,   32.2f,  -54,    8,   -1, 0.68f},
  {   18, -12.735f, 0.7566f, 33.125f,  -43,    6,   25, 0.68f},
  {18.5f, -13.825f, 0.8668f, 34.555f,  -12,    0,   39, 0.68f},
  {   19, -13.995f, 0.6962f,  36.46f,    3,    3,    9, 0.71f},
  {19.5f, -13.775f,  0.733f,  38.48f,   -5,   24,  -24, 0.69f},
 // Climb around the west and north sides of the tower.
  {   20, -13.975f,  2.025f,  40.26f,  -15,   34,    1, 0.64f},
  {20.5f,  -14.42f,   3.03f,  42.03f,   -8,   37,   18, 0.63f},
  {   21,  -14.52f,   4.34f,  43.82f,   13,   37,   32, 0.61f},
  {   22,  -13.52f,   7.41f,  47.42f,   36,   28,   39, 0.63f},
  {   23,  -11.07f,   10.5f,   50.2f,   67,   17,   34, 0.59f},
  {   24,   -8.26f,  13.17f,  51.57f,  108,   10,   28, 0.56f},
  {   25,   -5.79f,  15.27f,  51.94f,  161,    1,   16,  0.5f},
 // Leave the sun and the crown on opposite sides of the frame.
  {   26,   -4.02f,  16.94f,  50.98f,  209,   -6,    3, 0.44f},
  {26.5f,   -3.29f,  17.62f,   50.1f,  217,   -8,    0, 0.43f},
  {27.5f,   -1.97f,   18.8f,  47.86f,  215,   -9,   -5, 0.45f},
  {28.5f,    -0.4f,  19.73f,  45.44f,  205,  -11,   -8, 0.47f},
  {   30,    2.96f,  20.21f,  42.92f,  177,  -18,  -18,  0.5f},
  {31.5f,    5.03f,  20.44f,  39.52f,  158,  -23,   -8, 0.54f},
  {   33,    5.77f,   20.8f,  35.31f,  177,  -30,   17, 0.51f},
 // One arcing roll into the eastern district.
  {   34,    5.58f,  20.69f,  32.71f,  197,  -47,   13, 0.51f},
  {   35,    4.97f,  18.55f,  30.75f,  208,  -67,    0, 0.63f},
  {   36,    3.84f,  14.02f,   29.3f,  206,  -77,    0,  0.7f},
  {   37,    3.12f,   8.55f,   28.7f,  198,  -79,    0, 0.73f},
  {   38,    2.88f,  3.785f,  28.12f,  179,  -64,    0, 0.73f},
  {38.5f,    3.16f,   2.21f, 27.045f,  163,  -30,  -14, 0.71f},
 // Thread the east side, passing just below a crosstown deck.
  {   39,    3.62f,   1.52f,  25.63f,  178,  -23,   18,  0.7f},
  {39.5f,   3.475f, 0.7078f, 23.925f,  194,   -9,   23, 0.67f},
  {   40,   3.015f, 0.5412f, 22.195f,  186,    3,  -29, 0.69f},
  {40.5f,    2.99f, 0.5286f,  20.36f,  162,    3,  -32, 0.72f},
  {   41,    3.72f, 0.5678f,  18.41f,  149,    4,    2, 0.69f},
  {41.5f,    4.82f, 0.6654f, 16.795f,  165,    7,   43, 0.72f},
  {   42,   5.135f, 0.7648f,  15.02f,  198,    8,   35, 0.68f},
  {42.5f,    4.39f, 0.9896f, 13.065f,  214,    1,    4, 0.72f},
  {   43,    3.07f, 0.9476f, 11.445f,  202,    0,  -31, 0.72f},
  {43.5f,   2.745f, 0.7436f,   9.67f,  179,    6,    2, 0.68f},
  {   44,    2.72f,  0.861f,  7.935f,  204,    6,   44, 0.71f},
  {44.5f,     1.6f, 0.9282f,   6.12f,  213,    1,    3, 0.73f},
  {   45,   0.425f,  1.065f,  4.155f,  201,  -19,  -31, 0.71f},
  {45.5f,   0.027f,  0.325f,   2.08f,  184,  -11,  -16, 0.74f},
 // The same three spans lead back to open water.
  {   46,  -0.011f,  0.148f,       0,  178,    0,    1, 0.75f},
  {   47,   0.111f,  0.127f, -5.475f,  181,    1,    6, 0.72f},
  {   48,  -0.105f,  0.136f, -11.32f,  181,    4,   -5, 0.67f},
  {   49,    0.11f,  0.189f, -17.67f,  179,    5,    1, 0.58f},
  {   50,    0.22f,   0.25f, -24.33f,  179,    4,    0, 0.54f},
  {   52,    0.33f,   0.36f, -37.39f,  179,    4,    0, 0.54f},
};
// Bar, duration, half-turns, excursion perpendicular to the sightline.
static const float moves[][4]={
    {35,3,-2,.42f}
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
