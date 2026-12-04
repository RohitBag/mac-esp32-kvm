import Foundation
import IOKit
import IOKit.serial

public final class USBSerialMonitor: @unchecked Sendable {
    public var onPortsChanged: ((_ ports: [String]) -> Void)?

    private let queue = DispatchQueue(label: "com.mackvm.serial.monitor", qos: .utility)
    private var notifyPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var lastPorts: [String] = []
    private var debounceWork: DispatchWorkItem?
    private var isRunning = false

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        queue.async { [weak self] in
            self?.startLocked()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func startLocked() {
        guard !isRunning else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, queue)
        notifyPort = port
        isRunning = true
        lastPorts = USBSerialTransport.availableSerialPorts()

        registerNotification(type: kIOFirstMatchNotification, port: port, iterator: &addedIterator)
        registerNotification(type: kIOTerminatedNotification, port: port, iterator: &removedIterator)
    }

    private func stopLocked() {
        debounceWork?.cancel()
        debounceWork = nil
        if addedIterator != 0 {
            IOObjectRelease(addedIterator)
            addedIterator = 0
        }
        if removedIterator != 0 {
            IOObjectRelease(removedIterator)
            removedIterator = 0
        }
        if let port = notifyPort {
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
        isRunning = false
    }

    private func registerNotification(
        type: UnsafePointer<Int8>,
        port: IONotificationPortRef,
        iterator: inout io_iterator_t
    ) {
        guard let matching = IOServiceMatching("IOSerialBSDClient") else { return }
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let kr = IOServiceAddMatchingNotification(
            port,
            type,
            matching,
            USBSerialMonitor.ioCallback,
            selfPtr,
            &iterator
        )
        if kr == KERN_SUCCESS {
            drainIterator(iterator)
        }
    }

    private static let ioCallback: IOServiceMatchingCallback = { refcon, iterator in
        guard let refcon else { return }
        let monitor = Unmanaged<USBSerialMonitor>.fromOpaque(refcon).takeUnretainedValue()
        monitor.drainIterator(iterator)
        monitor.schedulePortRefresh()
    }

    private func drainIterator(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
        }
    }

    private func schedulePortRefresh() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let ports = USBSerialTransport.availableSerialPorts()
            guard ports != self.lastPorts else { return }
            self.lastPorts = ports
            self.onPortsChanged?(ports)
        }
        debounceWork = work
        queue.asyncAfter(deadline: .now() + .milliseconds(120), execute: work)
    }
}
