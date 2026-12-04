# MacKVM Latency Reduction & Zero-Wi-Fi USB-C Plan

## Goal

Eliminate avoidable pointer lag, rubber-banding, and jitter across the Mac → ESP32 → BLE HID → Target PC pipeline, and ensure that **whenever the ESP32 is directly connected via USB-C**, Wi-Fi is completely disabled on the ESP32 (`WIFI_OFF` / zero radio contention) and bypassed on macOS so transport latency is effectively zero (`< 1 ms`).

---

## Current Bottlenecks (Root Cause Summary)

| Layer | File | Current Behavior | Latency / Feel Impact |
| :--- | :--- | :--- | :--- |
| **ESP32 Smoother** | `Firmware/Esp32Kvm/MouseSmoother.cpp` | `takeSmoothStep()` emits only ~55% of `remX_`/`remY_` per BLE interval and holds 45% back | **+22–60 ms** exponential tail lag ("floaty" / drifting stop) |
| **Double Pacing + 1 ms Tick** | `HIDTranslator.swift` + `MouseSmoother.cpp` + `Esp32Kvm.ino` | Mac coalesces on a 7.5 ms timer; ESP32 re-paces on an independent 7.5–15 ms timer checked every 1 ms (`vTaskDelay(1)` → 8 ms cadence) | **+7.5–22 ms** cascaded delay + beat-frequency micro-stutters |
| **BLE Conn Interval** | `Firmware/Esp32Kvm/BleHidStealth.cpp` | Requests `(6, 9)` (7.5–11.25 ms) on connect/auth instead of `(6, 6)` | **+3.75 ms** if host immediately settles on 11.25 ms (89 Hz) |
| **Wi-Fi Coex on USB-C** | `Esp32Kvm.ino` + `AppState+Transport.swift` | Switching to USB-Serial is manual; if left in Wi-Fi mode, `WIFI_PS_MIN_MODEM` shares the 2.4 GHz radio and buffers UDP on DTIM beacons | **+10–100 ms** jitter spikes even when plugged in via USB-C |
| **macOS Event Tap** | `MacApp/Sources/MacKVM/Input/InputCaptureEngine.swift` | `CGEventTap` runs on `CFRunLoopGetMain()` alongside SwiftUI/AppKit UI updates | UI-induced pointer hitching during HUD/popover updates |
| **Serial RX Polling** | `MacApp/Sources/MacKVM/Network/USBSerialTransport.swift` | `readTimer` polls every 15 ms at `230400` baud | Inflates displayed RTT ping by 5–15 ms; slower wire turnaround |

---

## Phase 1: Automatic USB-C Direct Mode (Zero Wi-Fi Latency)

Ensure that plugging the ESP32 directly into the Mac via USB-C automatically disables Wi-Fi on both sides so 100% of the ESP32's 2.4 GHz radio is dedicated exclusively to BLE HID.

### 1.1 ESP32 Firmware (`Esp32Kvm.ino`, `ProtocolHandler.cpp`, `Config.h`, `WifiConfigStore.cpp`)
- **Full Wi-Fi Teardown in Wired Mode:** When `gSerialMode` is active, call `WiFi.disconnect(true, true)`, `WiFi.mode(WIFI_OFF)`, and `esp_wifi_stop()` / `esp_wifi_deinit()` (if initialized) so the Wi-Fi stack consumes zero CPU and zero 2.4 GHz radio airtime.
- **Instant Runtime Switch Without Losing Usability:**
  - When a `0x07` (`OP_TRANSPORT_MODE`, `wantSerial = 1`) packet or `MODE_SERIAL` line arrives over USB-Serial while booted in Wi-Fi mode, persist `serial_mode = true` in NVS and immediately shut down Wi-Fi (`WiFi.mode(WIFI_OFF)`)—or perform a fast clean restart into serial-only mode—so Wi-Fi is never left running while tethered over USB-C.
  - Note: Keep `MODE_WIFI` / `0x07` (`wantSerial = 0`) working cleanly so unplugging and powering the ESP32 from a USB wall charger still supports Wi-Fi UDP and lid-closed Keep-Awake.
- **Higher Serial Baud Rate:** Increase `KVM_SERIAL_BAUD` from `230400` to `460800` (or `921600`, verified against the board's USB-UART bridge—CP2102/CH340) to cut 5-byte frame serialization time from `0.22 ms` to `0.05–0.11 ms`.

### 1.2 macOS App (`USBSerialTransport.swift`, `AppState.swift`, `AppState+Transport.swift`, `SettingsModels.swift`, `ConnectionSettingsTab.swift`)
- **Auto-Prefer USB-C Transport Mode:**
  - Add an `auto` (`Auto — Prefer USB-C`) option to `TransportMode` (or a default-on toggle **"Auto-switch to USB-C when plugged in"**).
  - Monitor USB serial port arrival/removal (via `IOKit` `IOServiceAddMatchingNotification` on `IOSerialBSDClient` or a lightweight watcher on `/dev/cu.usb*`, `/dev/cu.SLAB*`, `/dev/cu.wchusb*`).
  - **On USB-C Plug-In:**
    1. Immediately stop `NetworkTransport` (zero UDP packets, zero Wi-Fi path).
    2. Open the detected USB-C serial port, send `MODE_SERIAL` / `0x07 (1)` if the ESP32 was previously in Wi-Fi mode, and route `translator.packetSender` exclusively to `serialTransport`.
    3. Display clear status in the Menu Bar popover (e.g., `USB-C Direct • Wi-Fi OFF • <1 ms`).
  - **On USB-C Unplug:** Automatically fall back to Wi-Fi UDP mode if configured.
- **Event-Driven Serial Read (`USBSerialTransport.swift`):**
  - Replace the 15 ms `readTimer` polling loop with `DispatchSource.makeReadSource(fileDescriptor:queue:)` so incoming `OP_PONG` frames wake the handler immediately, reporting accurate sub-millisecond / `1 ms` wired RTT instead of timer-inflated 8–15 ms values.
  - Match the updated baud rate (`B460800` / `921600` via `IOSSIOSPEED` ioctl on macOS).

---

## Phase 2: Eliminate Firmware Pointer Lag & Stutter

### 2.1 Direct-Flush Mouse Pipeline (`Firmware/Esp32Kvm/MouseSmoother.h`, `MouseSmoother.cpp`, `ProtocolHandler.cpp`)
- **Remove 55% Exponential Decay:** Replace `takeSmoothStep()` with a direct flush that emits 100% of `remX_`, `remY_`, and `remScroll_` (clamped to `[-127, 127]`) with zero artificial remainder held back across frames.
- **Immediate Send on Arrival:** When `push()` receives a mouse packet and either:
  - Button state changed, **or**
  - The mouse was idle (elapsed time since `lastEmitUs_` >= BLE interval),
  flush immediately to `hid.sendMouse()` inside `push()` instead of waiting for the next `update()` tick.
- **Single-Interval Coalescing Only:** If multiple packets arrive *within* a single BLE connection interval (e.g., from a high-polling mouse), accumulate into `remX_`/`remY_` and flush 100% as soon as the interval elapses—never splitting deltas across multiple intervals.

### 2.2 Tighten `kvmWorkerTask` Loop (`Firmware/Esp32Kvm/Esp32Kvm.ino`)
- Remove the hard `vTaskDelay(pdMS_TO_TICKS(1))` quantization stall when serial/UDP data is actively arriving or a mouse flush is imminent.
- Use `taskYIELD()` / microsecond-aware pacing (or a short `vTaskDelay(1)` only when idle with no pending packets or deltas) so the loop does not drift to an 8 ms cadence against a 7.5 ms BLE interval.

### 2.3 Aggressive 7.5 ms BLE Interval Negotiation (`Firmware/Esp32Kvm/BleHidStealth.cpp`)
- Change initial `requestConnParams(6, 9)` on `onConnect` and `onAuthenticationComplete` to **`requestConnParams(6, 6)`** (strict 7.5 ms / 133 Hz, slave latency `0`, supervision timeout `400` = 4.0 s for better Windows acceptance).
- Keep a clean fallback ladder in `BleHidStealth::update()`:
  - Stage 0 (2.0 s): if `connIntervalUnits_ > 6`, retry `(6, 8)` (7.5–10 ms).
  - Stage 1 (4.5 s): if `connIntervalUnits_ > 10`, retry `(6, 12)` (7.5–15 ms).
  - Stage 2 (7.0 s): if `connIntervalUnits_ > 14`, retry `(8, 16)` (10–20 ms).

---

## Phase 3: Tighten macOS Input Capture & Translation

### 3.1 Dedicated High-Priority Thread for `CGEventTap` (`MacApp/Sources/MacKVM/Input/InputCaptureEngine.swift`)
- Move `CFRunLoopAddSource` off `CFRunLoopGetMain()` onto a dedicated `Thread` with `qualityOfService = .userInteractive` and its own `CFRunLoop`.
- Ensure `startCapture()` / `stopCapture()` / `teardownEventTap()` remain thread-safe and re-enable the tap immediately if `.tapDisabledByTimeout` fires.
- Minimize unnecessary `CGWarpMouseCursorPosition` calls in the hot path once `CGAssociateMouseAndMouseCursorPosition(0)` is active to avoid WindowServer IPC overhead and local event suppression.

### 3.2 Remove Cascaded Coalescing (`MacApp/Sources/MacKVM/Input/HIDTranslator.swift`)
- Reduce the Mac-side coalesce interval from `7500 µs` to **`2000–3000 µs`** (or send directly for ≤ 125 Hz trackpad/mouse streams and only coalesce bursts > 250 Hz), eliminating the beat frequency against 125 Hz mice and 60–120 Hz trackpads.
- Update `handleScroll(deltaY:)` to dispatch the first scroll tick immediately when `!pacerActive` (matching `handleMouseMove`), removing the 7.5 ms initial scroll delay.

---

## Phase 4: Verification & Benchmarking

1. **Unit Tests:** Run `cd MacApp && swift test` and add tests for:
   - Immediate first-tick scroll dispatch and tighter coalescing in `HIDTranslatorTests.swift`.
   - Auto USB-C mode selection / Wi-Fi teardown state transitions.
2. **Firmware Build & Flash:** Run `./scripts/build_firmware.sh` and flash the ESP32-WROOM-32 over USB-C.
3. **USB-C Zero-Wi-Fi Check:**
   - Plug ESP32 into Mac via USB-C → verify Mac app automatically switches to USB-C Direct mode, stops UDP traffic, and reports `BLE: 7.5ms • 133Hz` (or host minimum) with `≤ 1 ms` serial RTT.
   - Confirm ESP32 does not associate with the Wi-Fi AP or advertise mDNS while in USB-C Direct mode.
4. **Target PC Responsiveness Check:**
   - Disable **Enhance pointer precision** on the target Windows PC to avoid double acceleration (macOS + Windows).
   - Test rapid flicks, circles, and micro-positioning to confirm zero rubber-banding, zero trailing drift on stop, and crisp click-drag alignment.
5. **Unplug / Wall-Power Fallback Check:**
   - Unplug ESP32 from Mac and power via wall adapter (after switching to Wi-Fi mode) → verify Wi-Fi UDP reconnect and autonomous Keep-Awake still work as before.
