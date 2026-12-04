#include "BleHidStealth.h"
#include "Config.h"
#include <cstring>

// Composite HID Report Map: Report ID 1 (Keyboard) + Report ID 2 (5-Button Mouse + Wheel)
static const uint8_t kCompositeHidReportMap[] = {
    // Keyboard (Report ID 1)
    0x05, 0x01,       // Usage Page (Generic Desktop)
    0x09, 0x06,       // Usage (Keyboard)
    0xA1, 0x01,       // Collection (Application)
    0x85, 0x01,       //   Report ID (1)
    0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
    0x19, 0xE0,       //   Usage Minimum (Left Control)
    0x29, 0xE7,       //   Usage Maximum (Right GUI)
    0x15, 0x00,       //   Logical Minimum (0)
    0x25, 0x01,       //   Logical Maximum (1)
    0x75, 0x01,       //   Report Size (1)
    0x95, 0x08,       //   Report Count (8)
    0x81, 0x02,       //   Input (Data, Variable, Absolute) - Modifiers
    0x95, 0x01,       //   Report Count (1)
    0x75, 0x08,       //   Report Size (8)
    0x81, 0x01,       //   Input (Constant) - Reserved
    0x95, 0x06,       //   Report Count (6)
    0x75, 0x08,       //   Report Size (8)
    0x15, 0x00,       //   Logical Minimum (0)
    0x25, 0x65,       //   Logical Maximum (101)
    0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
    0x19, 0x00,       //   Usage Minimum (0)
    0x29, 0x65,       //   Usage Maximum (101)
    0x81, 0x00,       //   Input (Data, Array) - Keycodes
    0xC0,             // End Collection

    // Mouse (Report ID 2)
    0x05, 0x01,       // Usage Page (Generic Desktop)
    0x09, 0x02,       // Usage (Mouse)
    0xA1, 0x01,       // Collection (Application)
    0x85, 0x02,       //   Report ID (2)
    0x09, 0x01,       //   Usage (Pointer)
    0xA1, 0x00,       //   Collection (Physical)
    0x05, 0x09,       //     Usage Page (Buttons)
    0x19, 0x01,       //     Usage Minimum (Button 1)
    0x29, 0x05,       //     Usage Maximum (Button 5)
    0x15, 0x00,       //     Logical Minimum (0)
    0x25, 0x01,       //     Logical Maximum (1)
    0x95, 0x05,       //     Report Count (5)
    0x75, 0x01,       //     Report Size (1)
    0x81, 0x02,       //     Input (Data, Variable, Absolute)
    0x95, 0x01,       //     Report Count (1)
    0x75, 0x03,       //     Report Size (3)
    0x81, 0x01,       //     Input (Constant) - Padding
    0x05, 0x01,       //     Usage Page (Generic Desktop)
    0x09, 0x30,       //     Usage (X)
    0x09, 0x31,       //     Usage (Y)
    0x09, 0x38,       //     Usage (Wheel)
    0x15, 0x81,       //     Logical Minimum (-127)
    0x25, 0x7F,       //     Logical Maximum (127)
    0x75, 0x08,       //     Report Size (8)
    0x95, 0x03,       //     Report Count (3)
    0x81, 0x06,       //     Input (Data, Variable, Relative)
    0xC0,             //   End Collection
    0xC0              // End Collection
};

class StealthServerCallbacks : public NimBLEServerCallbacks {
public:
    explicit StealthServerCallbacks(BleHidStealth* owner) : owner_(owner) {}

    void onConnect(NimBLEServer*, NimBLEConnInfo& connInfo) override {
        owner_->connected_ = true;
        owner_->connHandle_ = connInfo.getConnHandle();
        owner_->connIntervalUnits_ = connInfo.getConnInterval();
        owner_->connectedAtMs_ = millis();
        owner_->paramRetryStage_ = 0;
        owner_->requestConnParams(6, 6);
    }

    void onAuthenticationComplete(NimBLEConnInfo& connInfo) override {
        owner_->connHandle_ = connInfo.getConnHandle();
        owner_->connIntervalUnits_ = connInfo.getConnInterval();
        owner_->connectedAtMs_ = millis();
        owner_->paramRetryStage_ = 0;
        owner_->requestConnParams(6, 6);
    }

    void onConnParamsUpdate(NimBLEConnInfo& connInfo) override {
        owner_->connIntervalUnits_ = connInfo.getConnInterval();
        if (owner_->serialLogEnabled_) {
            float ms = owner_->connIntervalUnits_ * 1.25f;
            float hz = (ms > 0.0f) ? (1000.0f / ms) : 0.0f;
            Serial.printf("[MacKVM] BLE conn interval: %.2f ms (%.0f Hz)\n", ms, hz);
        }
    }

    void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int) override {
        owner_->connected_ = false;
        owner_->connHandle_ = BLE_HS_CONN_HANDLE_NONE;
        owner_->connIntervalUnits_ = 0;
        owner_->releaseAll();
    }

private:
    BleHidStealth* owner_;
};

void BleHidStealth::begin(bool serialLogEnabled) {
    serialLogEnabled_ = serialLogEnabled;
    NimBLEDevice::init(BLE_DEVICE_NAME);
    NimBLEDevice::setSecurityAuth(true, false, true);
    NimBLEDevice::setPower(9);

    server_ = NimBLEDevice::createServer();
    server_->setCallbacks(new StealthServerCallbacks(this));
    server_->advertiseOnDisconnect(true);

    hid_ = new NimBLEHIDDevice(server_);
    inputKeyboard_ = hid_->getInputReport(1);
    inputMouse_ = hid_->getInputReport(2);

    hid_->setManufacturer(BLE_MANUFACTURER);
    hid_->setPnp(0x02, BLE_VENDOR_ID, BLE_PRODUCT_ID, BLE_VERSION);
    hid_->setHidInfo(0x00, 0x01);
    hid_->setReportMap(const_cast<uint8_t*>(kCompositeHidReportMap), sizeof(kCompositeHidReportMap));
    hid_->setBatteryLevel(BLE_BATTERY_LEVEL);

    server_->start();

    NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
    adv->setAppearance(HID_MOUSE);
    adv->addServiceUUID(hid_->getHidService()->getUUID());
    adv->setPreferredParams(6, 6);  // 7.5 ms preferred interval
    adv->setName(BLE_DEVICE_NAME);
    adv->enableScanResponse(true);
    adv->start();
}

void BleHidStealth::update() {
    if (!connected_) {
        return;
    }
    const uint32_t elapsed = millis() - connectedAtMs_;
    if (paramRetryStage_ == 0 && elapsed >= 2000) {
        paramRetryStage_ = 1;
        if (connIntervalUnits_ > 6) {
            requestConnParams(6, 8);   // Stage 0 fallback: 7.5-10ms
        }
    } else if (paramRetryStage_ == 1 && elapsed >= 4500) {
        paramRetryStage_ = 2;
        if (connIntervalUnits_ > 10) {
            requestConnParams(6, 12);  // Stage 1 fallback: 7.5-15ms
        }
    } else if (paramRetryStage_ == 2 && elapsed >= 7000) {
        paramRetryStage_ = 3;
        if (connIntervalUnits_ > 14) {
            requestConnParams(8, 16);  // Stage 2 fallback: 10-20ms
        }
    }
}

void BleHidStealth::requestConnParams(uint16_t minUnits, uint16_t maxUnits) {
    if (!server_ || connHandle_ == BLE_HS_CONN_HANDLE_NONE) {
        return;
    }
    server_->updateConnParams(connHandle_, minUnits, maxUnits, 0, 400);
}

bool BleHidStealth::isConnected() const {
    return connected_;
}

void BleHidStealth::sendMouse(uint8_t buttons, int8_t dx, int8_t dy, int8_t scroll) {
    lastButtons_ = buttons & 0x1F;
    if (!connected_ || !inputMouse_) {
        return;
    }

    uint8_t report[4] = {
        lastButtons_,
        static_cast<uint8_t>(dx),
        static_cast<uint8_t>(dy),
        static_cast<uint8_t>(scroll)
    };
    inputMouse_->notify(report, sizeof(report), connHandle_);
}

void BleHidStealth::handleKeyEvent(bool isDown, uint8_t usageId, uint8_t modifiers) {
    modifiers_ = modifiers;

    if (usageId >= 0xE0 && usageId <= 0xE7) {
        sendKeyboardReport();
        return;
    }

    if (usageId != 0) {
        if (isDown) {
            bool present = false;
            int emptySlot = -1;
            for (int i = 0; i < 6; ++i) {
                if (keys_[i] == usageId) {
                    present = true;
                    break;
                }
                if (keys_[i] == 0 && emptySlot < 0) {
                    emptySlot = i;
                }
            }
            if (!present && emptySlot >= 0) {
                keys_[emptySlot] = usageId;
            }
        } else {
            for (int i = 0; i < 6; ++i) {
                if (keys_[i] == usageId) {
                    keys_[i] = 0;
                }
            }
        }
    }

    sendKeyboardReport();
}

void BleHidStealth::releaseAll() {
    modifiers_ = 0;
    std::memset(keys_, 0, sizeof(keys_));
    lastButtons_ = 0;

    if (!connected_) {
        return;
    }
    sendKeyboardReport();
    sendMouse(0, 0, 0, 0);
}

void BleHidStealth::sendKeyboardReport() {
    if (!connected_ || !inputKeyboard_) {
        return;
    }
    uint8_t report[8] = {
        modifiers_,
        0x00,
        keys_[0],
        keys_[1],
        keys_[2],
        keys_[3],
        keys_[4],
        keys_[5]
    };
    inputKeyboard_->notify(report, sizeof(report), connHandle_);
}
