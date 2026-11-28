# MacKVM — Mac-to-PC Wireless & Wired KVM via ESP32

**Control any Bluetooth-enabled PC or device right from your MacBook keyboard, trackpad, multi-finger gestures, or external mouse/keyboard—with zero software or drivers installed on the target machine.**

MacKVM pairs a lightweight native macOS Menu Bar app with an inexpensive **ESP32-WROOM-32** board (~$5) that acts as a standard Bluetooth Low Energy (BLE HID) mouse and keyboard (`HP 240 Bluetooth Mouse`).

---

## What Problems This Solves

- **Locked-Down Corporate Laptops & Multi-OS Desks:** Enterprise laptops (Windows or Linux) often block tools like Synergy, Barrier, Mouse Without Borders, and unauthorized USB dongles. MacKVM installs **nothing** on your target machine—the OS simply sees a standard Bluetooth mouse and keyboard.
- **Keep Using Your MacBook Setup:** Keep typing on your Mac keyboard (with configurable `Cmd ↔ Ctrl` remapping for Windows/Linux or 1:1 mapping for macOS), scrolling smoothly, and using **3- & 4-finger trackpad swipe gestures** mapped to any keyboard shortcut.
- **Zero-Latency Desk Mode *or* Wireless Mode:** Run over **USB-Serial** when at your desk to eliminate 2.4 GHz Wi-Fi/BLE radio contention, or switch to **Wi-Fi UDP** with one click.
- **Autonomous Keep-Awake:** Keeps your target PC awake with randomized, zero-drift micro-nudges stored directly on the ESP32—so it keeps working even when your MacBook is asleep or its lid is closed (when powered from a USB wall adapter).

---

## How It Works

```text
┌───────────────────────────┐   USB-Serial (230400)    ┌───────────────────────────┐     BLE HID Combo     ┌───────────────────────────┐
│        MacBook            │ ────────── OR ─────────► │      ESP32-WROOM-32       │ ──────────────────────► │  Any Bluetooth PC/Device  │
│  Native Swift Menu App    │   Wi-Fi UDP (Port 4210)  │  NimBLE HID + Smoother    │  "HP 240 Bluetooth Mouse"│  Windows / Linux / macOS  │
│  (CGEventTap + Gestures)  │ ◄──────────────────────  │  + Autonomous Keep-Awake  │  Keyboard + Mouse       │  (Zero Software Needed)   │
└───────────────────────────┘   Live Ping & BLE Rate   └───────────────────────────┘                         └───────────────────────────┘
```

- **USB-Serial Mode (Lowest Latency):** Disables Wi-Fi on the ESP32 (`WIFI_OFF`) so 100% of the 2.4 GHz radio is dedicated to Bluetooth LE HID.
- **Wi-Fi UDP Mode (Wireless + Lid-Closed Keep-Awake):** Sends compact 5-byte binary UDP packets over your local Wi-Fi network (`esp32-kvm.local:4210`), with Bluetooth coexistence priority and ESP32-side sub-frame motion smoothing.

---

## Key Features

- **Universal BLE HID Compatibility:** Works out of the box with any device supporting Bluetooth Low Energy mice/keyboards—Windows, Linux, macOS, ChromeOS, iPadOS, and Android (even on login/lock screens once paired).
- **Built-In + External Input:** Transfers MacBook trackpad/keyboard **and** external USB/Bluetooth mice (all 5 buttons + scroll) and keyboards (including full Numpad).
- **Configurable 3- & 4-Finger Swipe Gestures:** Map 8 trackpad swipes (`3F`/`4F` Left/Right/Up/Down) to any modifier + key combo (Windows-ready defaults like `Win+Ctrl+←/→` Virtual Desktops, `Win+Tab` Task View, `Win+D` Show Desktop, `Alt+←/→` Back/Forward, customizable for Linux/macOS too).
- **Cursor Lock & Floating HUD:** Freezes and hides the Mac cursor while controlling the target device, shows a top-center pill + optional 2px green screen border, and restores your previous Mac app on exit.
- **Never-Lockout Escape Shortcut:** Evaluated *before* input swallowing (`Ctrl + ~`, `Option + Esc`, `Double-Tap Right Option`, or `Double-Tap Fn`).
- **No-Reflash Wi-Fi Provisioning:** Change your ESP32's Wi-Fi SSID/password anytime over USB from the Mac app Settings or via CLI.
- **Autonomous Keep-Awake:** Randomized `45–110s` (configurable) `+2,+1` / `-2,-1` micro-nudge persisted in ESP32 flash (NVS).

---

## What You Need

1. **Host Mac:** macOS 13.0+ (Ventura or newer; Apple Silicon recommended) with Xcode or Xcode Command Line Tools (`swift`, `codesign`).
2. **Hardware:** Any standard **ESP32-WROOM-32** dev board + USB cable *(plus a USB wall charger if using lid-closed Keep-Awake)*.
3. **ESP32 Toolchain:** [Arduino IDE 2.x](https://www.arduino.cc/en/software) (includes `arduino-cli`) with:
   - **esp32** board package (`3.x`) installed in Boards Manager
   - **NimBLE-Arduino** library (`2.x`) installed in Library Manager
4. **Target PC / Device:** Any computer or device with Bluetooth (Windows 10/11, Linux, macOS, ChromeOS, etc.).

---

## Quick Start

### Step 1: Configure & Flash the ESP32
1. Copy the Wi-Fi config template (gitignored so your password stays local):
   ```bash
   cp Firmware/Esp32Kvm/Secrets.h.example Firmware/Esp32Kvm/Secrets.h
   ```
   Open `Firmware/Esp32Kvm/Secrets.h` and set your 2.4 GHz `WIFI_SSID` and `WIFI_PASSWORD`.
2. Install `NimBLE-Arduino` if not installed yet:
   ```bash
   "/Applications/Arduino IDE.app/Contents/Resources/app/lib/backend/resources/arduino-cli" lib install "NimBLE-Arduino"
   ```
3. Plug the ESP32 into your Mac via USB, find its port (`board list`), and flash:
   ```bash
   "/Applications/Arduino IDE.app/Contents/Resources/app/lib/backend/resources/arduino-cli" board list
   chmod +x scripts/build_firmware.sh
   ESP32_PORT=/dev/cu.usbserial-XXXX ./scripts/build_firmware.sh
   ```
   *(Or open `Firmware/Esp32Kvm/Esp32Kvm.ino` in Arduino IDE → Board: **ESP32 Dev Module** → Partition Scheme: **Minimal SPIFFS (1.9MB APP with OTA)** → Upload Speed: **115200** → **Upload**.)*

### Step 2: Pair with Your Target PC / Device
1. On your target computer (Windows, Linux, macOS, etc.), open **Bluetooth Settings → Add / Pair New Device**.
2. Select **`HP 240 Bluetooth Mouse`** and pair.
   *(If you previously paired the ESP32 under a different name, remove/forget the old Bluetooth entry on that device first.)*

### Step 3: Install or Build the Mac App

**Option A — Download Prebuilt DMG Installer (Fastest):**
1. Download `MacKVM-macOS-Universal.dmg` from the [GitHub Releases](https://github.com/RohitBag/mac-esp32-kvm/releases) page, open it, and drag `MacKVM.app` into **Applications**.
2. Clear macOS quarantine for the ad-hoc build and launch it:
   ```bash
   xattr -cr /Applications/MacKVM.app
   open /Applications/MacKVM.app
   ```

**Option B — Build from Source:**
```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
cp -R build/MacKVM.app /Applications/MacKVM.app
open /Applications/MacKVM.app
```
Look for the **circuit-board icon** in the top-right macOS Menu Bar *(no Dock icon appears)*.
*(If you use a menu bar manager like Hidden Bar or Ice, click `<` and `⌘`-drag the circuit-board icon to the visible side.)*

### Step 4: Grant macOS Permissions
1. Click the **MacKVM** circuit-board icon → **Settings...** → **Permissions**.
2. Grant **Accessibility** and **Input Monitoring** to `/Applications/MacKVM.app` (both badges will turn green **Granted**).
3. Allow **Local Network** access if prompted on first launch.

### Step 5: Start Controlling Your Target PC
- Click **Switch to ProBook** (the target toggle button) in the Menu Bar popover, or press your toggle shortcut *(change it in **Settings → Input**; **`Ctrl + ~`** is great if macOS uses `Double-Tap Option` for another shortcut)*.
- Open **Settings → Connection** to switch between **USB-Serial** (lowest latency) and **Wi-Fi UDP**, adjust modifier mappings (`Cmd ↔ Ctrl` for Windows/Linux or 1:1 for another Mac), or customize 3/4-finger gestures under **Settings → Gestures**.

---

## Everyday Tips & Utilities

### Switching Between USB-Serial and Wi-Fi Mode
- Open **MacKVM → Settings... → Connection** and toggle the **Transport** picker between **USB-Serial** and **Wi-Fi UDP**. MacKVM automatically sends opcode `0x07` to switch the ESP32 and reconnects.
- The Menu Bar popover displays live round-trip ping (`ms`), negotiated BLE connection rate (e.g., `BLE: 11.3ms • 89Hz`), and Mac input capture rate (`Hz`).

### Updating Wi-Fi Credentials Later (No Reflash Required)
- **In the Mac App:** Plug the ESP32 into your Mac via USB → **Settings... → Connection → Update ESP32 Wi-Fi (via USB)** → enter new SSID & password → **Save Wi-Fi to ESP32**.
- **From Terminal:**
  ```bash
  ./scripts/set_esp32_wifi.sh "NEW_SSID" "NEW_PASSWORD"
  ```

### Running Unit Tests
```bash
cd MacApp && swift test
```

### Troubleshooting
- **Permissions reset after rebuilding:** By default, `build_app.sh` ad-hoc signs (`-s -`) if no `Apple Development` certificate is in your keychain. To avoid toggling permissions after code edits, sign with a local certificate: `CODESIGN_IDENTITY="Apple Development: ..." ./scripts/build_app.sh`.
- **Keep-Awake while MacBook lid is closed:** Power the ESP32 from a **USB wall adapter** in **Wi-Fi UDP** mode (macOS turns off MacBook USB port power during sleep), and verify `Keep-Awake ON` in the Menu Bar popover before closing the lid.
- **3/4-finger gestures also trigger Mac Spaces:** Set *macOS System Settings → Trackpad → More Gestures* to a different finger count than the gesture you use for remote control, or disable unused macOS gestures.

---

## 5-Byte Binary Protocol (Contributors)

All packets over UDP (`:4210`) and USB-Serial (`230400` baud) are fixed **5-byte** binary frames:

| Packet Type | Byte 0 (Opcode) | Byte 1 | Byte 2 | Byte 3 | Byte 4 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Mouse Event** | `0x01` | Buttons Bitmask | `dx` (`Int8`) | `dy` (`Int8`) | Scroll (`Int8`) |
| **Keyboard Event** | `0x02` | Action (`1`=Down, `0`=Up) | USB HID Usage ID | Modifier Bitmask | `0x00` |
| **Release All** | `0x03` | `0x00` | `0x00` | `0x00` | `0x00` |
| **Heartbeat / Ping** | `0x04` | Sequence ID (`UInt8`) | `0x00` | `0x00` | `0x00` |
| **Status / Pong** | `0x05` | Sequence ID (`UInt8`) | BLE Connected (`1`/`0`) | Keep-Awake Armed (`1`/`0`) | BLE Interval (`1.25ms` units) |
| **Keep-Awake Config** | `0x06` | Enabled (`1`/`0`) | Max Idle (sec) | `0x00` | `0x00` |
| **Transport Mode** | `0x07` | `1`=USB-Serial, `0`=Wi-Fi | `0x00` | `0x00` | `0x00` |

- **Mouse Buttons (Byte 1):** `0x01` Left · `0x02` Right · `0x04` Middle · `0x08` Back · `0x10` Forward
- **Keyboard Modifiers (Byte 3):** `0x01` LCtrl · `0x02` LShift · `0x04` LAlt · `0x08` LGUI (Win) · `0x10` RCtrl · `0x20` RShift · `0x40` RAlt · `0x80` RGUI

---

## Project Structure & Docs

- `MacApp/` — Native SwiftUI + AppKit macOS Menu Bar app & XCTest suite
- `Firmware/Esp32Kvm/` — Modular Arduino/NimBLE ESP32-WROOM-32 firmware
- `scripts/` — Helper scripts (`build_app.sh`, `build_firmware.sh`, `set_esp32_wifi.sh`)
- [PROCEDURE.md](PROCEDURE.md) — Detailed developer build, signing & deployment manual
- [PROGRESS.md](PROGRESS.md) — Phased implementation roadmap & checklist
