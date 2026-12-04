#include "MouseSmoother.h"
#include <esp_timer.h>

uint32_t MouseSmoother::intervalUs(uint16_t connIntervalUnits) {
    return (connIntervalUnits > 0)
        ? constrain(static_cast<uint32_t>(connIntervalUnits) * 1250U, 7500U, 15000U)
        : 7500U;
}

bool MouseSmoother::hasPending() const {
    return remX_ != 0 || remY_ != 0 || remScroll_ != 0 || buttons_ != lastSentButtons_;
}

uint32_t MouseSmoother::remainingWaitUs(uint16_t connIntervalUnits) const {
    if (!hasPending()) {
        return 0;
    }
    const uint32_t periodUs = intervalUs(connIntervalUnits);
    if (lastEmitUs_ == 0) {
        return 0;
    }
    const int64_t elapsedUs = esp_timer_get_time() - lastEmitUs_;
    if (elapsedUs >= static_cast<int64_t>(periodUs)) {
        return 0;
    }
    return static_cast<uint32_t>(static_cast<int64_t>(periodUs) - elapsedUs);
}

void MouseSmoother::push(
    uint8_t buttons,
    int8_t dx,
    int8_t dy,
    int8_t scroll,
    BleHidStealth& hid
) {
    buttons_ = buttons & 0x1F;
    remX_ += dx;
    remY_ += dy;
    remScroll_ += scroll;

    const int64_t nowUs = esp_timer_get_time();
    const uint32_t periodUs = intervalUs(hid.connIntervalUnits());
    const bool buttonChanged = (buttons_ != lastSentButtons_);
    const bool idleReady = (lastEmitUs_ == 0) || ((nowUs - lastEmitUs_) >= static_cast<int64_t>(periodUs));

    // Emit immediately on click transitions or when at least one BLE interval has elapsed.
    if (buttonChanged || idleReady) {
        flushNow(hid, nowUs);
    }
}

void MouseSmoother::update(BleHidStealth& hid) {
    if (!hasPending()) {
        return;
    }

    const int64_t nowUs = esp_timer_get_time();
    const uint32_t periodUs = intervalUs(hid.connIntervalUnits());
    if (lastEmitUs_ != 0 && (nowUs - lastEmitUs_) < static_cast<int64_t>(periodUs)) {
        return;
    }

    flushNow(hid, nowUs);
}

void MouseSmoother::flushNow(BleHidStealth& hid, int64_t nowUs) {
    int8_t outX = clampDelta(remX_);
    int8_t outY = clampDelta(remY_);
    int8_t outScroll = clampDelta(remScroll_);

    if (outX != 0 || outY != 0 || outScroll != 0 || buttons_ != lastSentButtons_) {
        lastSentButtons_ = buttons_;
        lastEmitUs_ = nowUs;
        hid.sendMouse(buttons_, outX, outY, outScroll);
    }
}

void MouseSmoother::reset() {
    remX_ = 0;
    remY_ = 0;
    remScroll_ = 0;
    buttons_ = 0;
    lastSentButtons_ = 0;
}

int8_t MouseSmoother::clampDelta(int32_t& remainder) {
    if (remainder == 0) {
        return 0;
    }
    int32_t step = remainder;
    if (step > 127) step = 127;
    if (step < -127) step = -127;
    remainder -= step;
    return static_cast<int8_t>(step);
}
