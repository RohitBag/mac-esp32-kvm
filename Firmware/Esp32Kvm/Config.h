#pragma once

#include <Arduino.h>

#if __has_include("Secrets.h")
#include "Secrets.h"
#endif

#ifndef WIFI_SSID
#define WIFI_SSID "YOUR_WIFI_SSID"
#endif

#ifndef WIFI_PASSWORD
#define WIFI_PASSWORD "YOUR_WIFI_PASSWORD"
#endif

// Set to 1 for wired USB-Serial mode (460800 baud, Wi-Fi disabled for zero radio contention).
#ifndef USE_SERIAL_TRANSPORT
#define USE_SERIAL_TRANSPORT 0
#endif

// Stealth HP Peripheral BLE Identity
constexpr const char* BLE_DEVICE_NAME = "HP 240 Bluetooth Mouse";
constexpr const char* BLE_MANUFACTURER = "HP Inc.";
constexpr uint16_t BLE_VENDOR_ID = 0x03F0;   // HP Inc.
constexpr uint16_t BLE_PRODUCT_ID = 0x1041;
constexpr uint16_t BLE_VERSION = 0x0100;
constexpr uint8_t BLE_BATTERY_LEVEL = 92;

// Network & mDNS Configuration
constexpr uint16_t KVM_UDP_PORT = 4210;
constexpr const char* KVM_MDNS_HOST = "esp32-kvm";
constexpr const char* KVM_MDNS_SERVICE = "esp32kvm";
constexpr const char* KVM_MDNS_PROTO = "udp";

// Safety & Autonomous Keep-Awake Timing
constexpr uint32_t KVM_FAILSAFE_TIMEOUT_MS = 1500;
constexpr uint8_t KEEP_AWAKE_MIN_IDLE_SEC = 45;
constexpr uint8_t KEEP_AWAKE_DEFAULT_MAX_SEC = 110;
constexpr uint32_t KEEP_AWAKE_RETURN_DELAY_MS = 80;

// USB-Serial Transport Baud Rate (460800 = 0.11ms per 5B packet, 0.16% error on CH340 12MHz)
constexpr uint32_t KVM_SERIAL_BAUD = 460800;
