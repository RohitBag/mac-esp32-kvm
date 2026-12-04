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
static bool gWifiInitialized = false;
static volatile bool gSerialMode = false;
static volatile bool gSwitchToSerialPending = false;

static void sendUdpPong(const uint8_t* packet, size_t len, void* ctx) {
    WiFiUDP* udp = static_cast<WiFiUDP*>(ctx);
    udp->beginPacket(udp->remoteIP(), udp->remotePort());
    udp->write(packet, len);
    udp->endPacket();
}

static void sendSerialPong(const uint8_t* packet, size_t len, void*) {
    Serial.write(packet, len);
}

static void onModeSwitchRequest(bool wantSerial, void*) {
    if (wantSerial) {
        gSwitchToSerialPending = true;
    }
}

static void disableWifiCompletely() {
    if (gMdnsStarted) {
        MDNS.end();
        gMdnsStarted = false;
    }
    gUdp.stop();
    if (gWifiInitialized) {
        WiFi.disconnect(true, true);
    }
    WiFi.mode(WIFI_OFF);
    esp_wifi_stop();
    esp_wifi_deinit();
    gWifiInitialized = false;
}

static void enterSerialModeInPlace() {
    gSwitchToSerialPending = false;
    gSerialMode = true;
    gHid.setSerialLogEnabled(false);
    disableWifiCompletely();
    Serial.flush();
    Serial.updateBaudRate(KVM_SERIAL_BAUD);
    while (Serial.available() > 0) {
        Serial.read();
    }
}

static void startMdnsIfNeeded() {
    if (gSerialMode || gMdnsStarted || WiFi.status() != WL_CONNECTED) {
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
        if (gSwitchToSerialPending) {
            enterSerialModeInPlace();
        }

        bool processedPacket = false;
        if (!gSerialMode) {
            int packetSize = gUdp.parsePacket();
            while (packetSize > 0) {
                if (packetSize == 5) {
                    int readLen = gUdp.read(buf, 5);
                    if (readLen == 5) {
                        gProtocol.handlePacket(
                            buf, gHid, gSmoother, gKeepAwake, gWifiConfig,
                            sendUdpPong, &gUdp, onModeSwitchRequest, nullptr
                        );
                        processedPacket = true;
                    }
                } else {
                    gUdp.flush();
                }
                if (gSwitchToSerialPending) {
                    break;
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
                    gProtocol.handlePacket(
                        buf, gHid, gSmoother, gKeepAwake, gWifiConfig,
                        sendSerialPong, nullptr, onModeSwitchRequest, nullptr
                    );
                    processedPacket = true;
                }
            }
        }

        if (gSwitchToSerialPending) {
            enterSerialModeInPlace();
        }

        gSmoother.update(gHid);
        gHid.update();
        gProtocol.checkFailsafe(gHid, gSmoother);
        gKeepAwake.update(gHid);

        if (processedPacket) {
            taskYIELD();
        } else if (gSmoother.hasPending()) {
            uint32_t waitUs = gSmoother.remainingWaitUs(gHid.connIntervalUnits());
            if (waitUs > 1500U) {
                vTaskDelay(pdMS_TO_TICKS(1));
            } else if (waitUs > 0U) {
                esp_rom_delay_us(waitUs < 250U ? waitUs : 250U);
                taskYIELD();
            } else {
                taskYIELD();
            }
        } else {
            vTaskDelay(pdMS_TO_TICKS(1));
        }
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
        disableWifiCompletely();
    } else {
        Serial.begin(115200);
        gWifiInitialized = true;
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

    // Pin packet parser, direct-flush mouse dispatcher, and Keep-Awake to Core 1.
    xTaskCreatePinnedToCore(kvmWorkerTask, "kvm_worker", 4096, nullptr, 3, nullptr, 1);
}

void loop() {
    if (!gSerialMode && !gSwitchToSerialPending) {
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
            if (gWifiConfig.isSerialMode()) {
                gSwitchToSerialPending = true;
            } else {
                delay(50);
                ESP.restart();
            }
        }

        if (!gSwitchToSerialPending) {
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
        }
        vTaskDelay(pdMS_TO_TICKS(50));
    } else {
        vTaskDelay(pdMS_TO_TICKS(500));
    }
}
