/* Imprint the finished stereo mix on the two walls of every record groove. */
#include <math.h>
#include <stdio.h>
#include "score.h"

int main(void) {
    enum { Rate = 48000, BinsPerSecond = 32, Block = Rate / BinsPerSecond };
    float samples[Block * 2];
    puts("constant unsigned int scoreCutData[2560] = {");
    for (unsigned bin = 0; bin < 80 * BinsPerSecond; ++bin) {
        score_render(samples, Block, Rate, (unsigned long long)bin * Block);
        unsigned entry = 0;
        for (unsigned side = 0; side < 2; ++side) {
            double power = 0;
            for (unsigned n = 0; n < Block; ++n) {
                double sample = samples[2 * n + side];
                power += sample * sample;
            }
            // Square-root companding preserves the faint opening scratches.
            double excursion = sqrt(fmin(1.0, sqrt(power / Block) * 2.5));
            entry |= (unsigned)lround(255.0 * excursion) << (8 * side);
        }
        printf("%u,%s", entry, bin % 16 == 15 ? "\n" : "");
    }
    puts("};\n"
         "float2 cutBin(int index) {\n"
         "    unsigned int word = scoreCutData[index];\n"
         "    return float2(float(word & 255u), float(word >> 8)) / 255.0f;\n"
         "}\n"
         "float2 scoreCut(float songTime) {\n"
         "    if (songTime < .5f || songTime >= 80.0f || (songTime >= 64.0f && songTime < 66.0f)) return float2(0);\n"
         "    float pos = clamp(songTime * 32.0f - .5f, 0.0f, 2559.0f);\n"
         "    int i = int(pos);\n"
         "    return mix(cutBin(i), cutBin(i < 2559 ? i + 1 : i), pos - float(i));\n"
         "}");
    return ferror(stdout) ? 1 : 0;
}
