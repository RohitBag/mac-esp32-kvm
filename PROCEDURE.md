# Developer Procedure & Deployment Manual

This manual explains how to build, sign, grant macOS permissions to, and run the **MacKVM** macOS menu bar application.

## 1. Prerequisites
- **macOS 13.0+** (Apple Silicon M1/M2/M3/M4 recommended)
- **Xcode 15+** or Xcode Command Line Tools (`swift --version` and `codesign` available)

## 2. Running Unit Tests
From the repository root:
```bash
cd MacApp && swift test
```

## 3. Building & Packaging `MacKVM.app`
Because macOS `CGEventTap`, `LSUIElement`, and Local Network mDNS discovery require a proper `.app` bundle with `Info.plist` and code signing, always build the app bundle using the provided script:

```bash
./scripts/build_app.sh
```

This outputs a signed bundle at `build/MacKVM.app`.

### Tip: Persisting Permissions Across Rebuilds
By default, `build_app.sh` checks your login keychain for an `Apple Development` signing identity.
- **With an Apple Development certificate:** macOS recognizes the stable signature across rebuilds, so you do not need to re-grant Accessibility/Input Monitoring every time you compile.
- **Ad-hoc fallback (`-s -`):** If no Apple Development cert is found, the script ad-hoc signs the bundle. On some macOS versions, ad-hoc rebuilds require toggling the app off and on in System Settings if permissions stop working.

You can pass a specific identity explicitly:
```bash
CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build_app.sh
```

## 4. Starting the Application
Launch the bundled app:
```bash
open build/MacKVM.app
```
Notice there is **no Dock icon** (`LSUIElement = YES`); look for the keyboard/display icon in the top-right macOS Menu Bar.

## 5. Granting Required macOS Permissions
Remote input capture requires two macOS Privacy & Security permissions:
1. Click the **MacKVM** circuit-board icon in the Menu Bar → **Settings...** → **Permissions** tab.
2. Click **Grant Access** for **Accessibility** and toggle `MacKVM.app` **ON** in System Settings.
3. Click **Grant Access** for **Input Monitoring** and toggle `MacKVM.app` **ON** in System Settings.
4. If you copied `MacKVM.app` to `/Applications` after running it from `build/MacKVM.app` (or rebuilt with ad-hoc signing), remove any stale `MacKVM.app` entry in Accessibility using **`−`**, add `/Applications/MacKVM.app` using **`+`**, turn it **ON**, and click **Relaunch MacKVM**.
5. On first connection/discovery, allow **Local Network** access when macOS prompts.

## 6. Using Remote Mode
- **Target ESP32:** By default, MacKVM listens via mDNS for `_esp32kvm._udp.local` (`esp32-kvm.local:4210`), or you can set a manual IP/port in **Settings → Connection & Power**.
- **Toggle Remote Mode:** Press the active shortcut (default: **Double-Tap Right `Option` (`⌥⌥`)** within 450 ms) or click **Switch to ProBook** in the Menu Bar popover.
- **Safety Escape:** The toggle shortcut is intercepted *before* event swallowing, so double-tapping Right `⌥` always returns control to your Mac—even if Wi-Fi drops.

## 7. Opening in Xcode (Optional)
You can also inspect or edit sources in Xcode via:
```bash
open MacApp/Package.swift
```
Note: For testing `CGEventTap` and permissions in full Menu Bar app mode, prefer building and running `build/MacKVM.app` via `./scripts/build_app.sh`.

---

## 8. Building & Flashing ESP32-WROOM-32 Firmware

### Prerequisites
- **Arduino IDE 2.x** (already includes `arduino-cli`) with **esp32** board core (`3.x`) installed
- **NimBLE-Arduino** library (`2.x`, installed via Arduino Library Manager or `arduino-cli lib install "NimBLE-Arduino"`)

### Configure Wi-Fi Credentials
1. Copy `Firmware/Esp32Kvm/Secrets.h.example` to `Firmware/Esp32Kvm/Secrets.h` (gitignored):
   ```bash
   cp Firmware/Esp32Kvm/Secrets.h.example Firmware/Esp32Kvm/Secrets.h
   ```
2. Edit `Firmware/Esp32Kvm/Secrets.h` with your local 2.4 GHz Wi-Fi `WIFI_SSID` and `WIFI_PASSWORD`.
   *(Optional: To boot directly in wired USB-Serial mode at `460800` baud instead of Wi-Fi, set `#define USE_SERIAL_TRANSPORT 1` in `Secrets.h` or `Config.h`, or simply plug in via USB-C with **Auto (USB-C)** mode selected.)*

### Compile & Flash via CLI
1. Plug the ESP32-WROOM-32 into your Mac via USB and find its serial port:
   ```bash
   "/Applications/Arduino IDE.app/Contents/Resources/app/lib/backend/resources/arduino-cli" board list
   ```
2. Compile and upload:
   ```bash
   chmod +x scripts/build_firmware.sh
   ESP32_PORT=/dev/cu.usbserial-0001 ./scripts/build_firmware.sh
   ```
   *(Or open `Firmware/Esp32Kvm/Esp32Kvm.ino` in **Arduino IDE**, select **ESP32 Dev Module**, set **Partition Scheme → Minimal SPIFFS (1.9MB APP with OTA)** or **Huge APP**, and click **Upload**.)*

### Updating Wi-Fi Credentials Later (No Reflash Needed)
The ESP32 stores Wi-Fi credentials in non-volatile flash (NVS). If you change your router or SSID/password in the future:
- **Option A (MacKVM App UI):** Plug the ESP32 into your Mac via USB, open **MacKVM → Settings... → Connection**, scroll to **Update ESP32 Wi-Fi (via USB)**, enter the new SSID & password, and click **Save Wi-Fi to ESP32**.
- **Option B (CLI Utility):** Plug the ESP32 into your Mac via USB and run:
  ```bash
  ./scripts/set_esp32_wifi.sh "NEW_SSID" "NEW_PASSWORD"
  ```

### Switching Between Wi-Fi UDP and USB-C Direct Modes (Zero Radio Contention)
- **Auto (Prefer USB-C) — Default:** In **MacKVM → Settings... → Connection**, leave **Transport** on **Auto (USB-C)**. Whenever the ESP32 is plugged into your Mac via USB-C, MacKVM automatically stops UDP, switches the ESP32 to `460800` baud USB-Serial with `WIFI_OFF` (`esp_wifi_deinit()`), and shows `USB-C Direct • Wi-Fi OFF`. Unplugging automatically falls back to **Wi-Fi UDP**.
- **Manual Selection:** Switch the **Transport** picker to **USB-Serial** or **Wi-Fi UDP** anytime (or click **Re-Sync ESP32 Mode**). Switching to Wi-Fi UDP cleanly restarts the ESP32 into Wi-Fi STA + mDNS mode for wall-powered use.
- The Menu Bar popover displays the live negotiated BLE interval and rate (e.g., `BLE: 7.5ms • 133Hz`) plus your Mac capture rate (`Capture rate: XX Hz`) while Remote Mode is active.
- **Target PC Tip:** On Windows, disable **Enhance pointer precision** under *Mouse Settings → Additional mouse settings → Pointer Options* to prevent double acceleration.

### Pairing with the HP ProBook
1. Power the ESP32 from a **USB wall adapter** (recommended so Keep-Awake stays powered when the MacBook lid is closed; never plug a data USB cable into the ProBook).
2. On the HP ProBook, open **Windows Settings → Bluetooth & devices → Add device → Bluetooth** and pair **`HP 240 Bluetooth Mouse`**.
3. If the ESP32 was previously paired under another name, forget/remove the old Bluetooth entry in Windows before pairing again.
