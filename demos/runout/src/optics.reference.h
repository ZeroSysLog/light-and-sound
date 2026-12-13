#ifndef RUNOUT_OPTICS_REFERENCE_H
#define RUNOUT_OPTICS_REFERENCE_H
#include <math.h>

/* Scalar Fraunhofer field of 16 reflecting ridges. Coordinates x,y are
 * texel indices; (0,0) corresponds to UV (0.5/64,0.5/64). GPU factors
 * the complex exponential into two FP16 operands and accumulates in FP32. */
static inline float optics_wave_number(int band) {
    const float wavelengths[3] = {625.0f, 535.0f, 460.0f};
    return 6.2831853f * 535.0f / wavelengths[band];
}
static inline float optics_x_path(int slot, int x) {
    float slit = (float)slot - 7.5f, u = ((float)x - 31.5f) / 32.0f;
    return (1.48f * slit + 0.05f * sinf(2.3f * slit)) * u;
}
static inline void optics_controls(float seconds, const float ages[3], float controls[4]) {
    controls[0] = 0.038f * sinf(0.43f * seconds);
    for (int b = 0; b < 3; ++b)
        controls[b + 1] = expf(-fmaxf(ages[b], 0.f) * 3.5f);
}
static inline void optics_pixel(int x, int y, const float controls[4], float rgb[3]) {
    const float v = ((float)y - 31.5f) / 32.0f;
    for (int band = 0; band < 3; ++band) {
        float re = 0, im = 0;
        for (int slot = 0; slot < 16; ++slot) {
            float s = (float)slot - 7.5f;
            float transverse = 0.073f*s*s + 0.26f*sinf(1.7f*s);
            float pressure = controls[1]*0.018f*s + controls[2]*0.0037f*s*s
                           + controls[3]*0.075f*sinf(0.76f*s);
            float path = optics_x_path(slot,x) + transverse*v + controls[0]*s + pressure;
            float phase = optics_wave_number(band)*path;
            float weight = expf(-0.020f*s*s);
            re += weight*cosf(phase);
            im += weight*sinf(phase);
        }
        rgb[band] = 1.f - expf(-0.034f*(re*re+im*im));
    }
}
#endif
