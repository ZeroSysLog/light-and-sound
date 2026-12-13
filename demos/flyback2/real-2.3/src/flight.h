#ifndef FLYBACK2_FLIGHT_H
#define FLYBACK2_FLIGHT_H
#ifdef __cplusplus
extern "C" {
#endif
/* Six float4s. 0: width, height, time, EDR. 1: eye, lens. 2..4: forward,
   right, up and three score envelopes. 5: dawn, speed, flare, fade. */
void flight_frame(float seconds, float width, float height, float headroom, float *out);
#ifdef __cplusplus
}
#endif
#endif
