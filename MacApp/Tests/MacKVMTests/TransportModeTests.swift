import XCTest
@testable import MacKVM

final class TransportModeTests: XCTestCase {
    func testShouldUseSerialTransportResolution() {
        let ports = ["/dev/cu.usbserial-110"]
        XCTAssertTrue(AppState.shouldUseSerialTransport(mode: .auto, availablePorts: ports))
        XCTAssertFalse(AppState.shouldUseSerialTransport(mode: .auto, availablePorts: []))
        XCTAssertFalse(AppState.shouldUseSerialTransport(mode: .wifiUDP, availablePorts: ports))
        XCTAssertTrue(AppState.shouldUseSerialTransport(mode: .usbSerial, availablePorts: []))
    }

    @MainActor
    func testAutoModeSwitchesBetweenUSBCAndWifiFallback() {
        let suiteName = "com.mackvm.tests.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let state = AppState(defaults: testDefaults, initialPorts: [])
        XCTAssertEqual(state.transportMode, .auto)
        state.useManualHost = true
        state.manualHost = "192.168.0.107"
        state.port = 4210

        // Simulate USB-C ESP32 plug-in (nonexistent path so no real hardware is touched).
        state.handleSerialPortsChanged(["/dev/cu.usbserial-test-nonexistent"])
        XCTAssertTrue(state.activeTransportIsSerial)
        XCTAssertEqual(state.activeEndpointLabel, "USB-C Direct • Wi-Fi OFF")
        XCTAssertEqual(state.serialPortPath, "/dev/cu.usbserial-test-nonexistent")
        XCTAssertFalse(state.networkTransport.isStarted)

        // Simulate USB-C unplug -> falls back to Wi-Fi UDP.
        state.handleSerialPortsChanged([])
        XCTAssertFalse(state.activeTransportIsSerial)
        XCTAssertEqual(state.activeEndpointLabel, "192.168.0.107:4210")
        XCTAssertFalse(state.serialTransport.isOpen)

        state.networkTransport.stop()
    }
}
