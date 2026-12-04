#include "ProtocolHandler.h"
#include "Config.h"

namespace {
constexpr uint8_t OP_MOUSE = 0x01;
constexpr uint8_t OP_KEY = 0x02;
constexpr uint8_t OP_RELEASE_ALL = 0x03;
constexpr uint8_t OP_PING = 0x04;
constexpr uint8_t OP_PONG = 0x05;
constexpr uint8_t OP_KEEP_AWAKE = 0x06;
constexpr uint8_t OP_TRANSPORT_MODE = 0x07;
}  // namespace

void ProtocolHandler::handlePacket(
    const uint8_t* buf,
    BleHidStealth& hid,
    MouseSmoother& smoother,
    KeepAwakeManager& keepAwake,
    WifiConfigStore& configStore,
    PongSender sendPong,
    void* pongCtx,
    ModeSwitchHandler onModeSwitch,
    void* modeSwitchCtx
) {
    lastPacketMs_ = millis();

    switch (buf[0]) {
        case OP_MOUSE: {
            keepAwake.notifyRealInput();
            inputActive_ = true;
            smoother.push(
                buf[1],
                static_cast<int8_t>(buf[2]),
                static_cast<int8_t>(buf[3]),
                static_cast<int8_t>(buf[4]),
                hid
            );
            break;
        }
        case OP_KEY: {
            keepAwake.notifyRealInput();
            inputActive_ = true;
            hid.handleKeyEvent(buf[1] != 0, buf[2], buf[3]);
            break;
        }
        case OP_RELEASE_ALL: {
            inputActive_ = false;
            smoother.reset();
            hid.releaseAll();
            break;
        }
        case OP_PING: {
            if (sendPong) {
                uint16_t itvl = hid.connIntervalUnits();
                uint8_t cappedItvl = static_cast<uint8_t>(itvl > 255 ? 255 : itvl);
                uint8_t pong[5] = {
                    OP_PONG,
                    buf[1],
                    static_cast<uint8_t>(hid.isConnected() ? 1 : 0),
                    static_cast<uint8_t>(keepAwake.isEnabled() ? 1 : 0),
                    cappedItvl
                };
                sendPong(pong, sizeof(pong), pongCtx);
            }
            break;
        }
        case OP_KEEP_AWAKE: {
            keepAwake.configure(buf[1] != 0, buf[2]);
            break;
        }
        case OP_TRANSPORT_MODE: {
            bool wantSerial = (buf[1] == 1);
            if (configStore.isSerialMode() != wantSerial) {
                configStore.setSerialMode(wantSerial);
                if (wantSerial && onModeSwitch) {
                    onModeSwitch(true, modeSwitchCtx);
                } else {
                    smoother.reset();
                    hid.releaseAll();
                    delay(40);
                    ESP.restart();
                }
            } else if (wantSerial && onModeSwitch) {
                onModeSwitch(true, modeSwitchCtx);
            }
            break;
        }
        default:
            break;
    }
}

void ProtocolHandler::checkFailsafe(BleHidStealth& hid, MouseSmoother& smoother) {
    if (!inputActive_) {
        return;
    }
    if ((millis() - lastPacketMs_) >= KVM_FAILSAFE_TIMEOUT_MS) {
        inputActive_ = false;
        smoother.reset();
        hid.releaseAll();
    }
}
