import Darwin
import Foundation

extension USBSerialTransport {
    public static func availableSerialPorts() -> [String] {
        let devURL = URL(fileURLWithPath: "/dev")
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: devURL,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return entries
            .map(\.path)
            .filter { path in
                let name = (path as NSString).lastPathComponent
                return name.hasPrefix("cu.usb") || name.hasPrefix("cu.SLAB") || name.hasPrefix("cu.wchusb")
            }
            .sorted()
    }

    func configurePortAttributes(fd: Int32, baudRate: Int) {
        var options = termios()
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(B115200))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            tcsetattr(fd, TCSANOW, &options)
        }
        var speed = speed_t(baudRate)
        _ = ioctl(fd, Self.iossIOSpeed, &speed)
    }

    func writeSync(_ data: Data) {
        lock.lock()
        let fd = fileDescriptor
        lock.unlock()
        guard fd >= 0 else { return }

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            _ = Darwin.write(fd, base, rawBuffer.count)
        }
    }

    func startReadSource(fd: Int32) {
        let rs = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        rs.setEventHandler { [weak self] in
            self?.handleReadAvailable()
        }
        rs.resume()
        readSource = rs
    }

    func startHeartbeatTimer(initialDelayMs: Int) {
        let hb = DispatchSource.makeTimerSource(queue: queue)
        hb.schedule(deadline: .now() + .milliseconds(initialDelayMs), repeating: .milliseconds(500), leeway: .milliseconds(20))
        hb.setEventHandler { [weak self] in self?.sendHeartbeat() }
        hb.resume()
        heartbeatTimer = hb
    }

    private func sendHeartbeat() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let fd = fileDescriptor
        sequenceID &+= 1
        let seq = sequenceID
        pingTimestamps[seq] = now
        let stale = lastPongTimestamp > 0 && (now - lastPongTimestamp) > 3.2
        let neverConnected = lastPongTimestamp == 0
        if neverConnected { unansweredPings += 1 }
        let shouldHandshake = (fd >= 0 && neverConnected && !attemptedSerialHandshake && unansweredPings >= 3)
        if shouldHandshake { attemptedSerialHandshake = true }
        lock.unlock()

        if stale || neverConnected {
            onStatusUpdate?(false, nil, nil)
        }
        if shouldHandshake {
            sendSerialModeUpgradeAt115200(fd: fd)
        }
        writeSync(KVMPacket.heartbeatPing(sequenceID: seq))
    }

    private func sendSerialModeUpgradeAt115200(fd: Int32) {
        guard fd >= 0 else { return }
        configurePortAttributes(fd: fd, baudRate: 115200)
        let cmd = Array("\nMODE_SERIAL\n".utf8) + [UInt8](KVMPacket.setTransportMode(serialEnabled: true))
        cmd.withUnsafeBytes { raw in
            if let base = raw.baseAddress { _ = Darwin.write(fd, base, raw.count) }
        }
        tcdrain(fd)
        usleep(80_000)
        configurePortAttributes(fd: fd, baudRate: Self.defaultBaudRate)
        tcflush(fd, TCIFLUSH)
    }

    private func handleReadAvailable() {
        lock.lock()
        let fd = fileDescriptor
        lock.unlock()
        guard fd >= 0 else { return }

        var buf = [UInt8](repeating: 0, count: 128)
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n > 0 {
                rxBuffer.append(contentsOf: buf.prefix(n))
            } else if n == 0 {
                teardownOnQueue(notifyOffline: true)
                return
            } else {
                break
            }
        }

        while rxBuffer.count >= KVMPacket.packetLength {
            if rxBuffer[0] != KVMPacketOpcode.statusPong.rawValue {
                rxBuffer.removeFirst()
                continue
            }
            let frame = Data(rxBuffer.prefix(KVMPacket.packetLength))
            rxBuffer.removeFirst(KVMPacket.packetLength)
            if let pong = KVMPacket.decodeStatusPong(frame) {
                let now = ProcessInfo.processInfo.systemUptime
                lock.lock()
                let isFirstPong = (lastPongTimestamp == 0)
                lastPongTimestamp = now
                unansweredPings = 0
                let sentAt = pingTimestamps.removeValue(forKey: pong.sequenceID)
                if pingTimestamps.count > 16 { pingTimestamps.removeAll() }
                lock.unlock()

                if isFirstPong {
                    heartbeatTimer?.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(50))
                }
                let rttMs = sentAt.map { max(0, Int((now - $0) * 1000.0)) }
                onStatusUpdate?(true, rttMs, pong)
            }
        }
    }
}
