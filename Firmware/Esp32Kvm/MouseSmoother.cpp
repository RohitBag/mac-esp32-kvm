#include "MouseSmoother.h"
#include <esp_timer.h>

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

    // Clicks are never delayed by pacing: flush button transitions immediately.
    if (buttons_ != lastSentButtons_) {
        uint16_t itvl = hid.connIntervalUnits();
        uint32_t periodUs = (itvl > 0) ? constrain(static_cast<uint32_t>(itvl) * 1250U, 7500U, 15000U) : 7500U;
        int8_t outX = takeSmoothStep(remX_, periodUs);
        int8_t outY = takeSmoothStep(remY_, periodUs);
        int8_t outScroll = takeSmoothStep(remScroll_, periodUs);
        lastSentButtons_ = buttons_;
        lastEmitUs_ = esp_timer_get_time();
        hid.sendMouse(buttons_, outX, outY, outScroll);
    }
}

void MouseSmoother::update(BleHidStealth& hid) {
    if (remX_ == 0 && remY_ == 0 && remScroll_ == 0) {
        return;
    }

    const int64_t nowUs = esp_timer_get_time();
    const uint16_t itvl = hid.connIntervalUnits();
    const uint32_t periodUs = (itvl > 0)
        ? constrain(static_cast<uint32_t>(itvl) * 1250U, 7500U, 15000U)
        : 7500U;

    if (lastEmitUs_ != 0 && (nowUs - lastEmitUs_) < static_cast<int64_t>(periodUs)) {
        return;
    }

    int8_t outX = takeSmoothStep(remX_, periodUs);
    int8_t outY = takeSmoothStep(remY_, periodUs);
    int8_t outScroll = takeSmoothStep(remScroll_, periodUs);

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

int8_t MouseSmoother::takeSmoothStep(int32_t& remainder, uint32_t periodUs) {
    if (remainder == 0) {
        return 0;
    }

    int32_t absRem = (remainder >= 0) ? remainder : -remainder;
    int32_t directLimit = (periodUs <= 8000U) ? 2 : 3;
    int32_t step;

    if (absRem <= directLimit) {
        step = remainder;
    } else {
        // Emit ~55% per frame so 60Hz bursts split smoothly across 7.5-15ms BLE intervals.
        step = (remainder > 0) ? ((remainder * 11 + 9) / 20) : ((remainder * 11 - 9) / 20);
        if (step == 0) {
            step = (remainder > 0) ? 1 : -1;
        }
    }

    if (step > 127) step = 127;
    if (step < -127) step = -127;
    remainder -= step;
    return static_cast<int8_t>(step);
}
