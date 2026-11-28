#pragma once

#include <Arduino.h>
#include <Preferences.h>

class WifiConfigStore {
public:
    void begin();
    bool saveCredentials(const String& ssid, const String& password);
    void clearCredentials();
    void setSerialMode(bool enabled);
    bool isSerialMode() const { return serialMode_; }

    bool pollSerialProvisioning(String& outSsid, String& outPassword, bool& outModeChanged);

    const String& ssid() const { return ssid_; }
    const String& password() const { return password_; }

private:
    Preferences prefs_;
    String ssid_;
    String password_;
    String rxBuffer_;
    bool serialMode_ = false;
};
