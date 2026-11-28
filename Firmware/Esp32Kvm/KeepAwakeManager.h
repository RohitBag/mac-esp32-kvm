#pragma once

#include <Arduino.h>
#include <Preferences.h>
#include "BleHidStealth.h"

class KeepAwakeManager {
public:
    void begin();
    void configure(bool enabled, uint8_t maxIdleSec);
    void notifyRealInput();
    void update(BleHidStealth& hid);

    bool isEnabled() const { return enabled_; }
    uint8_t maxIdleSeconds() const { return maxIdleSec_; }

private:
    void scheduleNextInterval();

    Preferences prefs_;
    bool enabled_ = true;
    uint8_t maxIdleSec_ = 110;

    uint32_t lastInputMs_ = 0;
    uint32_t nextIntervalMs_ = 60000;
    bool nudgePendingReturn_ = false;
    uint32_t nudgeStartMs_ = 0;
};
