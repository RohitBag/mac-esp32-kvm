#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "Usage: $0 <WIFI_SSID> <WIFI_PASSWORD> [/dev/cu.usbserial-XXX]" >&2
  exit 1
fi

SSID="$1"
PASS="$2"
PORT="${3:-}"

if [[ -z "$PORT" ]]; then
  PORT="$(ls /dev/cu.usbserial-* /dev/cu.SLAB_USBtoUART* 2>/dev/null | head -n 1 || true)"
fi

if [[ -z "$PORT" || ! -e "$PORT" ]]; then
  echo "Error: No ESP32 USB serial port found. Plug in ESP32 or pass port path." >&2
  exit 1
fi

echo "==> Updating Wi-Fi on $PORT (SSID: $SSID)..."
python3 - "$PORT" "$SSID" "$PASS" <<'PY'
import fcntl, os, struct, sys, termios, time

port, ssid, pwd = sys.argv[1], sys.argv[2], sys.argv[3]
IOSSIOSPEED = 0x80085402
fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
try:
    attrs = termios.tcgetattr(fd)
    attrs[0] = 0
    attrs[1] = 0
    attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    attrs[3] = 0
    attrs[4] = termios.B230400
    attrs[5] = termios.B230400
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    time.sleep(1.8)
    # If ESP32 was in binary USB-Serial mode (460800), switch it back to Wi-Fi mode first.
    try:
        fcntl.ioctl(fd, IOSSIOSPEED, struct.pack("Q", 460800))
        os.write(fd, bytes([0x07, 0x00, 0x00, 0x00, 0x00]))
        time.sleep(0.4)
    except OSError:
        os.write(fd, bytes([0x07, 0x00, 0x00, 0x00, 0x00]))
        time.sleep(0.4)

    attrs[4] = termios.B115200
    attrs[5] = termios.B115200
    termios.tcsetattr(fd, termios.TCSANOW, attrs)
    time.sleep(1.5)
    termios.tcflush(fd, termios.TCIFLUSH)
    os.write(fd, f"\nWIFI_SET:{ssid}\t{pwd}\n".encode("utf-8"))

    deadline = time.time() + 4.0
    buf = ""
    while time.time() < deadline:
        try:
            chunk = os.read(fd, 256).decode("utf-8", errors="ignore")
            if chunk:
                buf += chunk
                if f"WIFI_SAVED:{ssid}" in buf:
                    print("Success:", f"WIFI_SAVED:{ssid}")
                    for line in buf.splitlines():
                        if "[MacKVM]" in line:
                            print(line)
                    sys.exit(0)
        except BlockingIOError:
            pass
        time.sleep(0.05)

    print("Timed out waiting for WIFI_SAVED confirmation. Output:", buf, file=sys.stderr)
    sys.exit(2)
finally:
    os.close(fd)
PY
