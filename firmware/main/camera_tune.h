// Camera (OV3660) picture settings as numbered presets.
// CAM_PRESET in app_main.cpp picks the one used normally; TUNE mode steps through all of them.
#pragma once
#include "esp_camera.h"
#include <cstdio>

#define SHARP_AUTO 99 // leave sharpness on the sensor's automatic setting

struct cam_preset_t {
    const char *name;
    int contrast;   // -3..3   (0 = default)
    int saturation; // -4..4   (0 = default)
    int sharpness;  // -3..3 or SHARP_AUTO (default)
    int ae_level;   // -5..5   (0 = default) target brightness of auto exposure
    int denoise;    // 0 = automatic (default), 1..8 = fixed strength
    int night;      // 1 = night mode: longer exposure in the dark (can blur motion)
    int gain_max;   // 1 = allow the maximum sensor gain (brighter in the dark, more noise)
};

static const cam_preset_t CAM_PRESETS[] = {
    // name                contrast sat sharp       ae denoise night gain_max
    {"default",                   0,  0, SHARP_AUTO, 0, 0, 0, 0}, // 0
    {"contrast+2",                2,  0, SHARP_AUTO, 0, 0, 0, 0}, // 1
    {"sharp+2",                   0,  0, 2,          0, 0, 0, 0}, // 2
    {"sharp+3",                   0,  0, 3,          0, 0, 0, 0}, // 3
    {"exposure+2",                0,  0, SHARP_AUTO, 2, 0, 0, 0}, // 4
    {"denoise4",                  0,  0, SHARP_AUTO, 0, 4, 0, 0}, // 5
    {"saturation-2",              0, -2, SHARP_AUTO, 0, 0, 0, 0}, // 6
    {"night",                     0,  0, SHARP_AUTO, 0, 0, 1, 0}, // 7
    {"gain_max",                  0,  0, SHARP_AUTO, 0, 0, 0, 1}, // 8
    {"contrast+1 sharp+2 exp+1",  1,  0, 2,          1, 0, 0, 0}, // 9
    {"contrast+2 sharp+3 exp+2",  2, -1, 3,          2, 0, 0, 0}, // 10
};
static const int CAM_PRESET_COUNT = sizeof(CAM_PRESETS) / sizeof(CAM_PRESETS[0]);

class CamTuner {
    // Registers touched by set_sharpness()/set_denoise(); saved so "automatic" can be restored exactly.
    static const int N_REGS = 10;
    const int regs[N_REGS] = {0x5300, 0x5301, 0x5302, 0x5303, 0x5306, 0x5308, 0x5309, 0x530a, 0x530b, 0x530c};
    int saved[N_REGS] = {};
    int gain_default = 0;
    bool ready = false;

public:
    // Call once right after the camera starts, before any setting is changed.
    void save_defaults(sensor_t *s)
    {
        for (int i = 0; i < N_REGS; i++) {
            saved[i] = s->get_reg(s, regs[i], 0xFF);
        }
        gain_default = s->get_reg(s, 0x3A18, 0x3FF);
        ready = true;
        printf("camera defaults: gain ceiling %d, sharpness/denoise control 0x%02x\n", gain_default, saved[5]);
    }

    void apply(sensor_t *s, int index)
    {
        if (!ready || index < 0 || index >= CAM_PRESET_COUNT) {
            return;
        }
        const cam_preset_t &p = CAM_PRESETS[index];
        for (int i = 0; i < N_REGS; i++) { // back to the automatic sharpness/denoise first
            if (saved[i] >= 0) {
                s->set_reg(s, regs[i], 0xFF, saved[i]);
            }
        }
        s->set_contrast(s, p.contrast);
        s->set_saturation(s, p.saturation);
        s->set_ae_level(s, p.ae_level);
        s->set_aec2(s, p.night);
        s->set_reg(s, 0x3A18, 0x3FF, p.gain_max ? 0x3FF : gain_default); // gain ceiling (10-bit register)
        if (p.denoise > 0) {
            s->set_denoise(s, p.denoise);
        }
        if (p.sharpness != SHARP_AUTO) {
            s->set_sharpness(s, p.sharpness);
        }
    }
};
