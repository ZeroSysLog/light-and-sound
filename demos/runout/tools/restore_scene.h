/* Appended to the generated scene.inc for the stereo-delta packing option.
   The prefix, suffix, two byte planes and final byte count precede this file. */
#include <dispatch/dispatch.h>
#include <stdint.h>
#include <string.h>

static char runout_scene_text[RUNOUT_SOURCE_BYTES + 1];

static void restore_scene(void *unused) {
    (void)unused;
    static const char digits[] = "0123456789abcdef";
    char *out = runout_scene_text;
    memcpy(out, cut_prefix, sizeof(cut_prefix) - 1);
    out += sizeof(cut_prefix) - 1;
    uint8_t left = 0;
    const unsigned count = sizeof(cut_planes) / 2;
    for (unsigned i = 0; i < count; ++i) {
        left = (uint8_t)(left + cut_planes[i]);
        uint8_t right = (uint8_t)(left + cut_planes[count + i]);
        unsigned word = ((unsigned)right << 8) | left;
        *out++ = '0';
        *out++ = 'x';
        unsigned shift = word >= 4096 ? 12 : word >= 256 ? 8 : word >= 16 ? 4 : 0;
        for (; shift > 0; shift -= 4) *out++ = digits[(word >> shift) & 15];
        *out++ = digits[word & 15];
        *out++ = ',';
        if ((i + 1) % 16 == 0) *out++ = '\n';
    }
    memcpy(out, cut_suffix, sizeof(cut_suffix));
}

static const char *runout_shader_text(void) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, restore_scene);
    return runout_scene_text;
}

#define shader_source runout_shader_text()
