import Foundation
import Network

public final class DiscoveryService: @unchecked Sendable {
    public var onDevicesChanged: (([DiscoveredDevice]) -> Void)?

    private let queue = DispatchQueue(label: "com.mackvm.discovery", qos: .utility)
    private var browser: NWBrowser?

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        stop()
        let descriptor = NWBrowser.Descriptor.bonjour(type: "_esp32kvm._udp", domain: "local.")
        let params = NWParameters.udp
        let newBrowser = NWBrowser(for: descriptor, using: params)

        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let devices: [DiscoveredDevice] = results.compactMap { result in
                guard case .service(let name, _, let domain, _) = result.endpoint else {
                    return nil
                }
                let sanitized = name.lowercased().replacingOccurrences(of: " ", with: "-")
                let host = sanitized.hasSuffix(".local") ? sanitized : "\(sanitized).\(domain)".trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return DiscoveredDevice(
                    id: "\(name).\(domain)",
                    name: name,
                    host: host.hasSuffix(".local") ? host : "esp32-kvm.local",
                    port: KVMPacket.defaultPort
                )
            }
            self.onDevicesChanged?(devices)
        }

        newBrowser.start(queue: queue)
        browser = newBrowser
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }
}
