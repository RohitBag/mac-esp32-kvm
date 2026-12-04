import Darwin
import Foundation

public final class USBSerialTransport: @unchecked Sendable {
    public static let defaultBaudRate: Int = 460800
    static let iossIOSpeed: UInt = 0x80085402

    public var onStatusUpdate: ((_ reachable: Bool, _ rttMs: Int?, _ pong: StatusPong?) -> Void)?

    let queue = DispatchQueue(label: "com.mackvm.serial", qos: .userInteractive)
    let lock = NSLock()

    var fileDescriptor: Int32 = -1
    var currentPortPath: String?
    var pendingPortPath: String?
    var heartbeatTimer: DispatchSourceTimer?
    var readSource: DispatchSourceRead?
    var rxBuffer: [UInt8] = []
    var sequenceID: UInt8 = 0
    var pingTimestamps: [UInt8: TimeInterval] = [:]
    var lastPongTimestamp: TimeInterval = 0
    var unansweredPings = 0
    var attemptedSerialHandshake = false

    public var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fileDescriptor >= 0
    }

    public init() {}

    deinit {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        if let rs = readSource {
            let fd = fileDescriptor
            fileDescriptor = -1
            if fd >= 0 {
                rs.setCancelHandler { Darwin.close(fd) }
            }
            rs.cancel()
            readSource = nil
        } else if fileDescriptor >= 0 {
            Darwin.close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    public func configure(portPath: String) {
        queue.async { [weak self] in
            self?.configureOnQueue(portPath: portPath)
        }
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
        queue.async { [weak self] in
            self?.teardownOnQueue(notifyOffline: true)
        }
    }

    private func configureOnQueue(portPath: String) {
        lock.lock()
        let alreadyOpenSamePort = (fileDescriptor >= 0 && currentPortPath == portPath)
        lock.unlock()
        if alreadyOpenSamePort { return }

        if readSource != nil {
            pendingPortPath = portPath
            teardownOnQueue(notifyOffline: false)
            return
        }
        openPortOnQueue(portPath: portPath)
    }

    func openPortOnQueue(portPath: String) {
        pendingPortPath = nil
        let fd = Darwin.open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            onStatusUpdate?(false, nil, nil)
            return
        }

        configurePortAttributes(fd: fd, baudRate: Self.defaultBaudRate)
        tcflush(fd, TCIOFLUSH)

        lock.lock()
        fileDescriptor = fd
        currentPortPath = portPath
        rxBuffer.removeAll()
        pingTimestamps.removeAll()
        lastPongTimestamp = 0
        unansweredPings = 0
        attemptedSerialHandshake = false
        lock.unlock()

        startReadSource(fd: fd)
        startHeartbeatTimer(initialDelayMs: 300)
    }

    func teardownOnQueue(notifyOffline: Bool) {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil

        lock.lock()
        let fd = fileDescriptor
        fileDescriptor = -1
        currentPortPath = nil
        rxBuffer.removeAll()
        pingTimestamps.removeAll()
        lock.unlock()

        if let rs = readSource {
            readSource = nil
            rs.setCancelHandler { [weak self] in
                if fd >= 0 { Darwin.close(fd) }
                guard let self, let nextPort = self.pendingPortPath else { return }
                self.openPortOnQueue(portPath: nextPort)
            }
            rs.cancel()
        } else if fd >= 0 {
            Darwin.close(fd)
        }

        if notifyOffline {
            pendingPortPath = nil
            onStatusUpdate?(false, nil, nil)
        }
    }
}
