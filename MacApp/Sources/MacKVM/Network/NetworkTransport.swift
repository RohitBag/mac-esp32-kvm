import Foundation
import Network

public final class NetworkTransport: @unchecked Sendable {
    public var onStatusUpdate: ((_ reachable: Bool, _ rttMs: Int?, _ pong: StatusPong?) -> Void)?

    private let queue = DispatchQueue(label: "com.mackvm.network", qos: .userInteractive)
    private let lock = NSLock()

    private var connection: NWConnection?
    private var heartbeatTimer: DispatchSourceTimer?
    private var sequenceID: UInt8 = 0
    private var pingTimestamps: [UInt8: TimeInterval] = [:]
    private var lastPongTimestamp: TimeInterval = 0

    public var isStarted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return connection != nil
    }

    public init() {}

    deinit {
        stop()
    }

    public func connect(host: String, port: UInt16) {
        queue.async { [weak self] in
            self?.setupConnection(host: host, port: port)
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.teardownConnection()
        }
    }

    public func send(_ data: Data) {
        lock.lock()
        let conn = connection
        lock.unlock()

        conn?.send(content: data, completion: .idempotent)
    }

    private func setupConnection(host: String, port: UInt16) {
        teardownConnection()

        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.udp
        params.serviceClass = .interactiveVoice

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveLoop(on: conn)
                self.sendHeartbeat()
            case .failed, .cancelled:
                self.onStatusUpdate?(false, nil, nil)
            default:
                break
            }
        }

        lock.lock()
        connection = conn
        lastPongTimestamp = 0
        pingTimestamps.removeAll()
        lock.unlock()

        conn.start(queue: queue)
        startHeartbeatTimer()
    }

    private func teardownConnection() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil

        lock.lock()
        let conn = connection
        connection = nil
        pingTimestamps.removeAll()
        lock.unlock()

        conn?.cancel()
        onStatusUpdate?(false, nil, nil)
    }

    private func startHeartbeatTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            self?.sendHeartbeat()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func sendHeartbeat() {
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        sequenceID &+= 1
        let seq = sequenceID
        pingTimestamps[seq] = now
        let stale = lastPongTimestamp > 0 && (now - lastPongTimestamp) > 3.2
        let neverConnected = lastPongTimestamp == 0
        let conn = connection
        lock.unlock()

        if stale || neverConnected {
            onStatusUpdate?(false, nil, nil)
        }

        let ping = KVMPacket.heartbeatPing(sequenceID: seq)
        conn?.send(content: ping, completion: .idempotent)
    }

    private func receiveLoop(on conn: NWConnection) {
        conn.receiveMessage { [weak self] content, _, _, error in
            guard let self else { return }
            if let content, let pong = KVMPacket.decodeStatusPong(content) {
                let now = ProcessInfo.processInfo.systemUptime
                self.lock.lock()
                self.lastPongTimestamp = now
                let sentAt = self.pingTimestamps.removeValue(forKey: pong.sequenceID)
                if self.pingTimestamps.count > 16 {
                    self.pingTimestamps.removeAll()
                }
                self.lock.unlock()

                let rttMs = sentAt.map { max(1, Int((now - $0) * 1000.0)) }
                self.onStatusUpdate?(true, rttMs, pong)
            }

            if error == nil {
                self.receiveLoop(on: conn)
            }
        }
    }
}
