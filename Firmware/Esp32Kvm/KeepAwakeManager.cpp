#include "KeepAwakeManager.h"
#include "Config.h"
#include <esp_random.h>

void KeepAwakeManager::begin() {
    prefs_.begin("mackvm", false);
    enabled_ = prefs_.getBool("ka_on", true);
    uint8_t storedMax = prefs_.getUChar("ka_max", KEEP_AWAKE_DEFAULT_MAX_SEC);
    maxIdleSec_ = (storedMax >= 30 && storedMax <= 240) ? storedMax : KEEP_AWAKE_DEFAULT_MAX_SEC;
    lastInputMs_ = millis();
    scheduleNextInterval();
}

void KeepAwakeManager::configure(bool enabled, uint8_t maxIdleSec) {
    uint8_t clampedMax = (maxIdleSec >= 30 && maxIdleSec <= 240) ? maxIdleSec : KEEP_AWAKE_DEFAULT_MAX_SEC;
    if (enabled_ != enabled) {
        enabled_ = enabled;
        prefs_.putBool("ka_on", enabled_);
    }
    if (maxIdleSec_ != clampedMax) {
        maxIdleSec_ = clampedMax;
        prefs_.putUChar("ka_max", maxIdleSec_);
    }
    nudgePendingReturn_ = false;
    lastInputMs_ = millis();
    scheduleNextInterval();
}

void KeepAwakeManager::notifyRealInput() {
    lastInputMs_ = millis();
    nudgePendingReturn_ = false;
    scheduleNextInterval();
}

void KeepAwakeManager::update(BleHidStealth& hid) {
    if (!enabled_ || !hid.isConnected()) {
        nudgePendingReturn_ = false;
        return;
    }

    const uint32_t now = millis();
    if (nudgePendingReturn_) {
        if ((now - nudgeStartMs_) >= KEEP_AWAKE_RETURN_DELAY_MS) {
            hid.sendMouse(0, -2, -1, 0);
            nudgePendingReturn_ = false;
            lastInputMs_ = now;
            scheduleNextInterval();
        }
        return;
    }

    if ((now - lastInputMs_) >= nextIntervalMs_) {
        hid.sendMouse(0, 2, 1, 0);
        nudgePendingReturn_ = true;
        nudgeStartMs_ = now;
    }
}

void KeepAwakeManager::scheduleNextInterval() {
    uint32_t minSec = (maxIdleSec_ > KEEP_AWAKE_MIN_IDLE_SEC) ? KEEP_AWAKE_MIN_IDLE_SEC : 30;
    uint32_t maxSec = (maxIdleSec_ >= minSec) ? maxIdleSec_ : minSec;
    uint32_t spanMs = (maxSec - minSec) * 1000UL;
    uint32_t offsetMs = (spanMs > 0) ? (esp_random() % (spanMs + 1)) : 0;
    nextIntervalMs_ = (minSec * 1000UL) + offsetMs;
}
