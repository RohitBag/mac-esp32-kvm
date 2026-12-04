#pragma once

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <NimBLEHIDDevice.h>

class BleHidStealth {
public:
    void begin(bool serialLogEnabled = true);
    void setSerialLogEnabled(bool enabled) { serialLogEnabled_ = enabled; }
    void update();
    bool isConnected() const;
    uint16_t connIntervalUnits() const { return connIntervalUnits_; }

    void sendMouse(uint8_t buttons, int8_t dx, int8_t dy, int8_t scroll);
    void handleKeyEvent(bool isDown, uint8_t usageId, uint8_t modifiers);
    void releaseAll();

private:
    void sendKeyboardReport();
    void requestConnParams(uint16_t minUnits, uint16_t maxUnits);

    NimBLEServer* server_ = nullptr;
    NimBLEHIDDevice* hid_ = nullptr;
    NimBLECharacteristic* inputKeyboard_ = nullptr;
    NimBLECharacteristic* inputMouse_ = nullptr;

    bool serialLogEnabled_ = true;
    bool connected_ = false;
    uint16_t connHandle_ = BLE_HS_CONN_HANDLE_NONE;
    uint16_t connIntervalUnits_ = 0;
    uint32_t connectedAtMs_ = 0;
    uint8_t paramRetryStage_ = 0;

    uint8_t modifiers_ = 0;
    uint8_t keys_[6] = {0, 0, 0, 0, 0, 0};
    uint8_t lastButtons_ = 0;

    friend class StealthServerCallbacks;
};
