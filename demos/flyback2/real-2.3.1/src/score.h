#ifndef FLYBACK2_SCORE_H
#define FLYBACK2_SCORE_H
#ifdef __cplusplus
extern "C" {
#endif

/* Interleaved stereo, 48 kHz. Absolute ranges are independent. Unsupported
   rates and frames after the 80-second score give silence. */
void score_render(float *stereo, unsigned frames, unsigned sample_rate,
                  unsigned long long first_frame);

#ifdef __cplusplus
}
#endif
#endif
