#pragma once

#include <Arduino.h>
#include "BleHidStealth.h"
#include "KeepAwakeManager.h"
#include "MouseSmoother.h"
#include "WifiConfigStore.h"

class ProtocolHandler {
public:
    using PongSender = void (*)(const uint8_t* pongPacket, size_t len, void* ctx);
    using ModeSwitchHandler = void (*)(bool wantSerial, void* ctx);

    void handlePacket(
        const uint8_t* buf,
        BleHidStealth& hid,
        MouseSmoother& smoother,
        KeepAwakeManager& keepAwake,
        WifiConfigStore& configStore,
        PongSender sendPong,
        void* pongCtx,
        ModeSwitchHandler onModeSwitch = nullptr,
        void* modeSwitchCtx = nullptr
    );

    void checkFailsafe(BleHidStealth& hid, MouseSmoother& smoother);

private:
    uint32_t lastPacketMs_ = 0;
    bool inputActive_ = false;
};
