import Darwin
import Foundation

public enum WifiProvisioner {
    public static func provisionESP32(
        portPath: String,
        ssid: String,
        password: String
    ) async -> Result<String, Error> {
        let trimmedSsid = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSsid.isEmpty, trimmedSsid.count <= 32 else {
            return .failure(ProvisionError.invalidInput("SSID must be 1–32 characters."))
        }
        guard !trimmedSsid.contains("\t"), !password.contains("\t") else {
            return .failure(ProvisionError.invalidInput("Credentials cannot contain tabs."))
        }

        return await Task.detached(priority: .userInitiated) {
            performSerialWrite(portPath: portPath, ssid: trimmedSsid, password: password)
        }.value
    }

    public static func sendModeCommand(portPath: String, serialEnabled: Bool) -> Bool {
        let fd = Darwin.open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var options = termios()
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(B115200))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            tcsetattr(fd, TCSANOW, &options)
        }
        Thread.sleep(forTimeInterval: 1.8)
        let cmd = serialEnabled ? "MODE_SERIAL\n" : "MODE_WIFI\n"
        let bytes = Array(cmd.utf8)
        let written = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        return written == bytes.count
    }

    private static func performSerialWrite(
        portPath: String,
        ssid: String,
        password: String
    ) -> Result<String, Error> {
        let fd = Darwin.open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            return .failure(ProvisionError.openFailed("Cannot open \(portPath). Is the ESP32 plugged in?"))
        }
        defer { Darwin.close(fd) }

        var options = termios()
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(B115200))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            tcsetattr(fd, TCSANOW, &options)
        }

        // Opening USB-UART resets many ESP32 boards; allow ~1.8s to finish booting.
        Thread.sleep(forTimeInterval: 1.8)
        // If ESP32 was in binary USB-Serial mode (460800), switch it back to Wi-Fi mode first.
        var highSpeed = speed_t(USBSerialTransport.defaultBaudRate)
        if ioctl(fd, 0x80085402, &highSpeed) == 0 {
            let wifiModePkt = [UInt8](KVMPacket.setTransportMode(serialEnabled: false))
            _ = wifiModePkt.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            tcdrain(fd)
            Thread.sleep(forTimeInterval: 0.45)
        }
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(B115200))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            tcsetattr(fd, TCSANOW, &options)
        }
        Thread.sleep(forTimeInterval: 1.2)
        tcflush(fd, TCIFLUSH)

        let command = "\nWIFI_SET:\(ssid)\t\(password)\n"
        let bytes = Array(command.utf8)
        let written = bytes.withUnsafeBytes { buf in
            Darwin.write(fd, buf.baseAddress, buf.count)
        }
        guard written == bytes.count else {
            return .failure(ProvisionError.writeFailed("Failed writing credentials to serial port."))
        }

        var response = ""
        var buffer = [UInt8](repeating: 0, count: 256)
        let deadline = Date().addingTimeInterval(3.0)
        while Date() < deadline {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0, let chunk = String(bytes: buffer.prefix(count), encoding: .utf8) {
                response += chunk
                if response.contains("WIFI_SAVED:\(ssid)") {
                    return .success("Saved Wi-Fi \"\(ssid)\" on ESP32. Reconnecting...")
                }
                if response.contains("WIFI_ERR:") {
                    return .failure(ProvisionError.rejected("ESP32 rejected credentials."))
                }
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        return .failure(ProvisionError.timeout("No confirmation from ESP32 on \(portPath)."))
    }
}

private enum ProvisionError: LocalizedError {
    case invalidInput(String)
    case openFailed(String)
    case writeFailed(String)
    case rejected(String)
    case timeout(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let msg), .openFailed(let msg),
             .writeFailed(let msg), .rejected(let msg), .timeout(let msg):
            return msg
        }
    }
}
