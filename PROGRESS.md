# Project Progress & Todo Tracker

Last Updated: 2026-12-04

## Phase 1: ESP32 Standalone Stealth BLE HID Verification
- [x] Create `Firmware/Esp32Kvm/` sketch using NimBLE-Arduino (`HP 240 Bluetooth Mouse`, VID `0x03F0`, PID `0x1041`, Appearance `0x03C2`, Battery `92%`)
- [x] Flash ESP32-WROOM-32 (`ESP32-D0WD-V3`, `/dev/cu.usbserial-110`)
- [x] Pair with HP ProBook (`HP 240 Bluetooth Mouse`) and verify cursor/keyboard HID input

## Phase 2: Wi-Fi UDP Bridge, Autonomous Keep-Awake & Prototype Test
- [x] Implement Wi-Fi UDP server on port `4210` & mDNS (`_esp32kvm._udp.local` / `esp32-kvm.local`)
- [x] Implement 5-byte binary packet parser (`0x01`–`0x06`) pinned to Core 1
- [x] Implement NVS-persisted autonomous Keep-Awake micro-jiggler (`+2,+1` / `-2,-1` non-blocking)
- [x] Implement `1500 ms` stuck-key failsafe timeout
- [x] Verify live Wi-Fi (`192.168.0.107`), mDNS (`esp32-kvm.local`), and UDP `0x04`/`0x05` Ping/Pong
- [ ] Validate live end-to-end pointer feel & lid-close Keep-Awake behavior interactively on HP ProBook

## Phase 3: Native macOS Menu Bar App (Core Capture)
- [x] Configure Swift project (`Package.swift`, `Info.plist` with `LSUIElement=YES`, no App Sandbox)
- [x] Implement `InputCaptureEngine` (`CGEventTap`, cursor lock/hide, event swallowing)
- [x] Implement `ToggleDetector` (Double-Tap Right Option default + Fn, Option+Esc, Ctrl+`)
- [x] Implement `PermissionsManager` (Accessibility & Input Monitoring status + deep links)

## Phase 4: Translation, Coalescing & UI Polish
- [x] Implement `HIDUsageTable` (`CGKeyCode` → USB HID Usage IDs) & `HIDTranslator` (modifier swaps + delta coalescing)
- [x] Implement `NetworkTransport` (`NWConnection` UDP, 1s heartbeat/pong sync, `0x06` Keep-Awake config)
- [x] Implement `DiscoveryService` (`NWBrowser` for `_esp32kvm._udp`)
- [x] Build Menu Bar popover (status header, Keep-Awake indicator, quick sliders/toggles)
- [x] Build Active Mode HUD (`NSPanel` floating pill + optional 2px screen border overlay)
- [x] Build 4-tab Settings window (Connection, Input, Gestures, Permissions)
- [x] Add configurable 3- & 4-finger trackpad swipe gestures via `MultitouchSupport` → Windows shortcut macros
- [x] Add unit tests for protocol encoding, toggle detection, HID translation, and gesture recognition

## Phase 5: Hardening & USB-C Direct Zero-Wi-Fi Latency Optimization
- [x] Implement bidirectional `USBSerialTransport` (`460800` baud via `IOSSIOSPEED`, event-driven `DispatchSourceRead`) and runtime `0x07` Wi-Fi ↔ USB-Serial switching (`WIFI_OFF` + `esp_wifi_deinit()`)
- [x] Add `Auto (Prefer USB-C)` transport mode with `IOKit` `USBSerialMonitor` hot-plug detection and automatic Wi-Fi UDP fallback
- [x] Replace 55% exponential decay in `MouseSmoother` with 100% direct-flush + immediate push on idle/button change
- [x] Tighten `kvmWorkerTask` loop with microsecond-aware pacing and negotiate `(6, 6)` (7.5 ms / 133 Hz) BLE connection params
- [x] Move `CGEventTap` to dedicated `.userInteractive` thread (`InputCaptureEngine`) and tighten `HIDTranslator` coalescing to `2500 µs` with immediate first-scroll dispatch
- [x] Add unit tests for scroll dispatch, tight coalescing, and auto USB-C state transitions (`swift test`: 13/13 passing)
- [x] Build & flash updated ESP32 firmware over USB-C and verify live `460800` baud `OP_PONG` (`ble=1, itvl=6 / 7.5ms`) with mDNS/Wi-Fi offline
- [x] Rebuild `build/MacKVM.app`
- [ ] Perform interactive target Windows PC feel test (rapid flicks, circles, micro-positioning with Enhance pointer precision OFF) and wall-power unplug fallback test
