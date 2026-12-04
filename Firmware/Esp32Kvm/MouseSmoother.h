#pragma once

#include <Arduino.h>
#include "BleHidStealth.h"

class MouseSmoother {
public:
    void push(uint8_t buttons, int8_t dx, int8_t dy, int8_t scroll, BleHidStealth& hid);
    void update(BleHidStealth& hid);
    void reset();

    bool hasPending() const;
    uint32_t remainingWaitUs(uint16_t connIntervalUnits) const;

private:
    static uint32_t intervalUs(uint16_t connIntervalUnits);
    static int8_t clampDelta(int32_t& remainder);
    void flushNow(BleHidStealth& hid, int64_t nowUs);

    int32_t remX_ = 0;
    int32_t remY_ = 0;
    int32_t remScroll_ = 0;
    uint8_t buttons_ = 0;
    uint8_t lastSentButtons_ = 0;
    int64_t lastEmitUs_ = 0;
};
