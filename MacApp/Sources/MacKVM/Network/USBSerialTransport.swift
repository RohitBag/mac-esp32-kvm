import Darwin
import Foundation

public final class USBSerialTransport: @unchecked Sendable {
    public var onStatusUpdate: ((_ reachable: Bool, _ rttMs: Int?, _ pong: StatusPong?) -> Void)?

    private let queue = DispatchQueue(label: "com.mackvm.serial", qos: .userInteractive)
    private let lock = NSLock()

    private var fileDescriptor: Int32 = -1
    private var heartbeatTimer: DispatchSourceTimer?
    private var readTimer: DispatchSourceTimer?
    private var rxBuffer: [UInt8] = []
    private var sequenceID: UInt8 = 0
    private var pingTimestamps: [UInt8: TimeInterval] = [:]
    private var lastPongTimestamp: TimeInterval = 0

    public var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fileDescriptor >= 0
    }

    public init() {}

    deinit {
        close()
    }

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

    public func configure(portPath: String) {
        close()
        let fd = Darwin.open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            onStatusUpdate?(false, nil, nil)
            return
        }

        var options = termios()
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(B230400))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            tcsetattr(fd, TCSANOW, &options)
        }
        tcflush(fd, TCIOFLUSH)

        lock.lock()
        fileDescriptor = fd
        rxBuffer.removeAll()
        pingTimestamps.removeAll()
        lastPongTimestamp = 0
        lock.unlock()

        startTimers(initialDelayMs: 1800)
    }

    public func send(_ data: Data) {
        queue.async { [weak self] in
            self?.writeSync(data)
        }
    }

    public func sendSync(_ data: Data) {
        queue.sync {
            self.writeSync(data)
        }
    }

    public func close() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        readTimer?.cancel()
        readTimer = nil

        lock.lock()
        let fd = fileDescriptor
        fileDescriptor = -1
        rxBuffer.removeAll()
        pingTimestamps.removeAll()
        lock.unlock()

        if fd >= 0 {
            Darwin.close(fd)
        }
        onStatusUpdate?(false, nil, nil)
    }

    private func writeSync(_ data: Data) {
        lock.lock()
        let fd = fileDescriptor
        lock.unlock()
        guard fd >= 0 else { return }

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            _ = Darwin.write(fd, base, rawBuffer.count)
        }
    }

    private func startTimers(initialDelayMs: Int) {
        let hb = DispatchSource.makeTimerSource(queue: queue)
        hb.schedule(deadline: .now() + .milliseconds(initialDelayMs), repeating: .seconds(1), leeway: .milliseconds(50))
        hb.setEventHandler { [weak self] in self?.sendHeartbeat() }
        hb.resume()
        heartbeatTimer = hb

        let rd = DispatchSource.makeTimerSource(queue: queue)
        rd.schedule(deadline: .now() + .milliseconds(initialDelayMs), repeating: .milliseconds(15), leeway: .milliseconds(5))
        rd.setEventHandler { [weak self] in self?.pollRead() }
        rd.resume()
        readTimer = rd
    }

    private func sendHeartbeat() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        sequenceID &+= 1
        let seq = sequenceID
        pingTimestamps[seq] = now
        let stale = lastPongTimestamp > 0 && (now - lastPongTimestamp) > 3.2
        let neverConnected = lastPongTimestamp == 0
        lock.unlock()

        if stale || neverConnected {
            onStatusUpdate?(false, nil, nil)
        }
        writeSync(KVMPacket.heartbeatPing(sequenceID: seq))
    }

    private func pollRead() {
        lock.lock()
        let fd = fileDescriptor
        lock.unlock()
        guard fd >= 0 else { return }

        var buf = [UInt8](repeating: 0, count: 64)
        let n = Darwin.read(fd, &buf, buf.count)
        guard n > 0 else { return }

        rxBuffer.append(contentsOf: buf.prefix(n))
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
                lastPongTimestamp = now
                let sentAt = pingTimestamps.removeValue(forKey: pong.sequenceID)
                if pingTimestamps.count > 16 { pingTimestamps.removeAll() }
                lock.unlock()
                let rttMs = sentAt.map { max(1, Int((now - $0) * 1000.0)) }
                onStatusUpdate?(true, rttMs, pong)
            }
        }
    }
}
