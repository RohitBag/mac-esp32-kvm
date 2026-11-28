#include <Arduino.h>
#include <WiFi.h>
#include <WiFiUdp.h>
#include <ESPmDNS.h>
#include <esp_coexist.h>
#include <esp_wifi.h>

#include "Config.h"
#include "BleHidStealth.h"
#include "KeepAwakeManager.h"
#include "MouseSmoother.h"
#include "ProtocolHandler.h"
#include "WifiConfigStore.h"

static BleHidStealth gHid;
static MouseSmoother gSmoother;
static KeepAwakeManager gKeepAwake;
static ProtocolHandler gProtocol;
static WifiConfigStore gWifiConfig;
static WiFiUDP gUdp;
static bool gMdnsStarted = false;
static bool gSerialMode = false;

static void sendUdpPong(const uint8_t* packet, size_t len, void* ctx) {
    WiFiUDP* udp = static_cast<WiFiUDP*>(ctx);
    udp->beginPacket(udp->remoteIP(), udp->remotePort());
    udp->write(packet, len);
    udp->endPacket();
}

static void sendSerialPong(const uint8_t* packet, size_t len, void*) {
    Serial.write(packet, len);
}

static void startMdnsIfNeeded() {
    if (gMdnsStarted || WiFi.status() != WL_CONNECTED) {
        return;
    }
    if (MDNS.begin(KVM_MDNS_HOST)) {
        MDNS.addService(KVM_MDNS_SERVICE, KVM_MDNS_PROTO, KVM_UDP_PORT);
        gMdnsStarted = true;
        Serial.printf("[MacKVM] Wi-Fi IP: %s | mDNS: %s.local:%u\n",
                      WiFi.localIP().toString().c_str(), KVM_MDNS_HOST, KVM_UDP_PORT);
    }
}

static void kvmWorkerTask(void*) {
    uint8_t buf[5];

    for (;;) {
        if (!gSerialMode) {
            int packetSize = gUdp.parsePacket();
            while (packetSize > 0) {
                if (packetSize == 5) {
                    int readLen = gUdp.read(buf, 5);
                    if (readLen == 5) {
                        gProtocol.handlePacket(buf, gHid, gSmoother, gKeepAwake, gWifiConfig, sendUdpPong, &gUdp);
                    }
                } else {
                    gUdp.flush();
                }
                packetSize = gUdp.parsePacket();
            }
        } else {
            while (Serial.available() > 0) {
                int head = Serial.peek();
                if (head < 0x01 || head > 0x07) {
                    Serial.read();
                    continue;
                }
                if (Serial.available() < 5) {
                    break;
                }
                size_t readLen = Serial.readBytes(buf, 5);
                if (readLen == 5) {
                    gProtocol.handlePacket(buf, gHid, gSmoother, gKeepAwake, gWifiConfig, sendSerialPong, nullptr);
                }
            }
        }

        gSmoother.update(gHid);
        gHid.update();
        gProtocol.checkFailsafe(gHid, gSmoother);
        gKeepAwake.update(gHid);
        vTaskDelay(pdMS_TO_TICKS(1));
    }
}

void setup() {
    gWifiConfig.begin();
    gSerialMode = gWifiConfig.isSerialMode();

    if (gSerialMode) {
        Serial.begin(KVM_SERIAL_BAUD);
        delay(50);
        while (Serial.available() > 0) {
            Serial.read();
        }
        WiFi.mode(WIFI_OFF);
    } else {
        Serial.begin(115200);
        WiFi.mode(WIFI_STA);
        WiFi.setSleep(WIFI_PS_MIN_MODEM);
        esp_coex_preference_set(ESP_COEX_PREFER_BT);
        WiFi.begin(gWifiConfig.ssid().c_str(), gWifiConfig.password().c_str());
        gUdp.begin(KVM_UDP_PORT);
        startMdnsIfNeeded();
    }

    gKeepAwake.begin();
    gHid.begin(!gSerialMode);

    if (!gSerialMode) {
        Serial.printf("[MacKVM] BLE ready: %s | BT Coex Priority ON | SSID: %s\n",
                      BLE_DEVICE_NAME, gWifiConfig.ssid().c_str());
    }

    // Pin packet parser, 133Hz mouse interpolator, and Keep-Awake to Core 1.
    xTaskCreatePinnedToCore(kvmWorkerTask, "kvm_worker", 4096, nullptr, 3, nullptr, 1);
}

void loop() {
    if (!gSerialMode) {
        static uint32_t lastWifiAttemptMs = 0;
        String updatedSsid;
        String updatedPass;
        bool modeChanged = false;
        if (gWifiConfig.pollSerialProvisioning(updatedSsid, updatedPass, modeChanged)) {
            gMdnsStarted = false;
            WiFi.disconnect(true, true);
            delay(100);
            WiFi.begin(updatedSsid.c_str(), updatedPass.c_str());
            lastWifiAttemptMs = millis();
        }
        if (modeChanged) {
            delay(50);
            ESP.restart();
        }

        const uint32_t now = millis();
        if (WiFi.status() != WL_CONNECTED) {
            gMdnsStarted = false;
            if ((now - lastWifiAttemptMs) >= 10000) {
                lastWifiAttemptMs = now;
                WiFi.reconnect();
            }
        } else {
            startMdnsIfNeeded();
        }
        vTaskDelay(pdMS_TO_TICKS(50));
    } else {
        vTaskDelay(pdMS_TO_TICKS(500));
    }
}
