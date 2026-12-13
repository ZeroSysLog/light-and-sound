#ifndef RUNOUT_SCORE_H
#define RUNOUT_SCORE_H

#ifdef __cplusplus
extern "C" {
#endif

/* Renders any absolute range of the 80-second score into interleaved L/R.
   Samples outside the piece are zero. Calls share no mutable state. */
void score_render(float *stereo, unsigned frames, unsigned sample_rate,
                  unsigned long long first_frame);

/* Seconds since each melodic onset (glass, reed, upper bell). Four seconds
   indicates no recent note, including throughout the stylus lift. */
void score_light_ages(float seconds, float ages[3]);

#ifdef __cplusplus
}
#endif
#endif
