// Temporal filter for class detections.
//
//   ON  when the class was detected in at least ON_COUNT of the last WINDOW frames
//   OFF when the class was not detected for HOLD consecutive frames
//
// At about 6.7 frames per second, HOLD = 7 keeps the state for about 1 second after the last detection.
#pragma once
#include <cstdint>

struct Stabilizer {
    static const int CLASSES = 3;
    static const int MAX_WINDOW = 16;
    int window, on_count, hold;
    uint8_t hist[CLASSES][MAX_WINDOW] = {};
    int pos = 0;
    int miss[CLASSES] = {};
    bool on[CLASSES] = {};

    Stabilizer(int window_, int on_count_, int hold_) :
        window(window_ > MAX_WINDOW ? MAX_WINDOW : window_), on_count(on_count_), hold(hold_)
    {
    }

    // detected[c] = true if class c has at least one box in this frame. Returns the new state mask.
    int update(const bool detected[CLASSES])
    {
        for (int c = 0; c < CLASSES; c++) {
            hist[c][pos] = detected[c] ? 1 : 0;
            int sum = 0;
            for (int i = 0; i < window; i++) {
                sum += hist[c][i];
            }
            miss[c] = detected[c] ? 0 : miss[c] + 1;
            if (!on[c] && sum >= on_count) {
                on[c] = true;
            }
            if (on[c] && miss[c] >= hold) {
                on[c] = false;
            }
        }
        pos = (pos + 1) % window;
        return mask();
    }

    int mask() const { return (on[0] ? 1 : 0) | (on[1] ? 2 : 0) | (on[2] ? 4 : 0); }
};
