#include "WifiConfigStore.h"
#include "Config.h"

void WifiConfigStore::begin() {
    prefs_.begin("mackvm_wifi", false);
    serialMode_ = prefs_.getBool("serial_mode", USE_SERIAL_TRANSPORT != 0);
    String savedSsid = prefs_.getString("ssid", "");
    if (savedSsid.length() > 0) {
        ssid_ = savedSsid;
        password_ = prefs_.getString("pass", "");
    } else {
        ssid_ = WIFI_SSID;
        password_ = WIFI_PASSWORD;
    }
}

bool WifiConfigStore::saveCredentials(const String& ssid, const String& password) {
    if (ssid.length() == 0 || ssid.length() > 32 || password.length() > 64) {
        return false;
    }
    prefs_.putString("ssid", ssid);
    prefs_.putString("pass", password);
    ssid_ = ssid;
    password_ = password;
    return true;
}

void WifiConfigStore::clearCredentials() {
    prefs_.remove("ssid");
    prefs_.remove("pass");
    ssid_ = WIFI_SSID;
    password_ = WIFI_PASSWORD;
}

void WifiConfigStore::setSerialMode(bool enabled) {
    if (serialMode_ != enabled) {
        serialMode_ = enabled;
        prefs_.putBool("serial_mode", enabled);
    }
}

bool WifiConfigStore::pollSerialProvisioning(String& outSsid, String& outPassword, bool& outModeChanged) {
    outModeChanged = false;
    while (Serial.available() > 0) {
        if (rxBuffer_.length() == 0 && Serial.peek() == 0x07) {
            uint32_t waitStart = millis();
            while (Serial.available() < 5 && (millis() - waitStart) < 10) {
                delay(1);
            }
            if (Serial.available() >= 5) {
                uint8_t pkt[5] = {0};
                Serial.readBytes(pkt, 5);
                setSerialMode(pkt[1] == 1);
                outModeChanged = true;
                return false;
            }
        }
        char c = static_cast<char>(Serial.read());
        if (c == '\r') {
            continue;
        }
        if (c != '\n') {
            if (rxBuffer_.length() < 128) {
                rxBuffer_ += c;
            }
            continue;
        }

        String line = rxBuffer_;
        rxBuffer_ = "";
        line.trim();
        if (line.length() == 0) {
            continue;
        }

        if (line == "WIFI_CLEAR") {
            clearCredentials();
            outSsid = ssid_;
            outPassword = password_;
            Serial.printf("WIFI_SAVED:%s\n", ssid_.c_str());
            return true;
        }

        if (line == "MODE_SERIAL") {
            setSerialMode(true);
            outModeChanged = true;
            return false;
        }

        if (line == "MODE_WIFI") {
            setSerialMode(false);
            outModeChanged = true;
            return false;
        }

        if (line.startsWith("WIFI_SET:")) {
            String payload = line.substring(9);
            int tabIdx = payload.indexOf('\t');
            String newSsid = (tabIdx >= 0) ? payload.substring(0, tabIdx) : payload;
            String newPass = (tabIdx >= 0) ? payload.substring(tabIdx + 1) : "";
            if (saveCredentials(newSsid, newPass)) {
                outSsid = ssid_;
                outPassword = password_;
                Serial.printf("WIFI_SAVED:%s\n", ssid_.c_str());
                return true;
            } else {
                Serial.println("WIFI_ERR:INVALID_CREDENTIALS");
            }
        }
    }
    return false;
}
