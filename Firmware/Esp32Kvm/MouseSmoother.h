#pragma once

#include <Arduino.h>
#include "BleHidStealth.h"

class MouseSmoother {
public:
    void push(uint8_t buttons, int8_t dx, int8_t dy, int8_t scroll, BleHidStealth& hid);
    void update(BleHidStealth& hid);
    void reset();

private:
    static int8_t takeSmoothStep(int32_t& remainder, uint32_t periodUs);

    int32_t remX_ = 0;
    int32_t remY_ = 0;
    int32_t remScroll_ = 0;
    uint8_t buttons_ = 0;
    uint8_t lastSentButtons_ = 0;
    int64_t lastEmitUs_ = 0;
};
