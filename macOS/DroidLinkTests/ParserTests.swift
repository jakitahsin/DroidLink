import Foundation
import Network
import Testing
@testable import DroidLink

struct ParserTests {
    @Test func readsWirelessAndUSBDevices() throws {
        let devices = try ADBDeviceListParser.parse("""
        * daemon not running; starting now at tcp:5037
        * daemon started successfully
        List of devices attached
        192.168.1.20:37099     device product:blueline model:Pixel_3 device:blueline transport_id:1
        89UX0ABCD              unauthorized usb:1-1 transport_id:2

        """)
        #expect(devices.count == 2)
        #expect(devices[0].displayName == "Pixel 3")
        #expect(devices[0].state == .connected)
        #expect(devices[0].transport == .wireless)
        #expect(devices[0].codename == "blueline")
        #expect(devices[0].transportID == "1")
        #expect(devices[1].state == .unauthorized)
        #expect(devices[1].transport == .usb)
        #expect(devices[1].displayName == "Android device")
    }

    @Test func readsServiceNameContainingASpace() throws {
        let device = try #require(try ADBDeviceListParser.parse("""
        List of devices attached
        adb-89UX0ABCD-x1Y2z3 (2)._adb-tls-connect._tcp device product:blueline model:Pixel_3 device:blueline transport_id:4
        """).first)
        #expect(device.serial == "adb-89UX0ABCD-x1Y2z3 (2)._adb-tls-connect._tcp")
        #expect(device.state == .connected)
        #expect(device.transport == .wireless)
        #expect(device.address == nil)
    }

    @Test func keepsUnusualStates() throws {
        let devices = try ADBDeviceListParser.parse("""
        List of devices attached
        A1 offline transport_id:1
        A2 no permissions (missing udev rules); see [http://developer.android.com] usb:1-2 transport_id:2
        A3 somethingnew transport_id:3
        emulator-5554 device
        """)
        #expect(devices.map(\.state) == [.offline, .other("no permissions"), .other("somethingnew"), .connected])
        #expect(devices[3].transport == .emulator)
    }

    @Test func emptyListIsNotAnError() throws {
        #expect(try ADBDeviceListParser.parse("List of devices attached\n\n").isEmpty)
    }

    @Test func rejectsUnrelatedOutput() {
        #expect(throws: ADBDeviceListParser.ParserError.self) { try ADBDeviceListParser.parse("hello") }
    }
}

@MainActor
struct NearbyDeviceTests {
    @Test func readsAddressAndSerialNumber() throws {
        let ip = try #require(IPv4Address("192.168.1.20"))
        let address = try #require(NearbyDeviceBrowser.address(from: .hostPort(host: .ipv4(ip), port: 37099)))
        #expect(address.description == "192.168.1.20:37099")
        #expect(NearbyDevice(serviceName: "adb-89UX0ABCD-x1Y2z3", address: address).serialNumber == "89UX0ABCD")
        #expect(NearbyDevice(serviceName: "unusual", address: address).serialNumber == "unusual")
    }

    @Test func recognisesAConnectedPhone() throws {
        let nearby = NearbyDevice(serviceName: "adb-A1-x", address: try DeviceAddress("192.168.1.20:5555"))
        #expect(nearby.isSamePhone(as: AndroidDevice(serial: "192.168.1.20:5555", state: .connected)))
        #expect(nearby.isSamePhone(as: AndroidDevice(serial: "adb-A1-x._adb-tls-connect._tcp", state: .connected)))
        #expect(!nearby.isSamePhone(as: AndroidDevice(serial: "192.168.1.21:5555", state: .connected)))
    }
}

struct DeviceAddressTests {
    @Test(arguments: ["192.168.1.20:37099", " 10.0.0.2:5555 ", "pixel.local:5555"])
    func acceptsValidAddresses(_ text: String) throws {
        #expect(try DeviceAddress(text).description == text.trimmingCharacters(in: .whitespaces))
    }

    @Test(arguments: ["", "192.168.1.20", "192.168.1.20:0", "192.168.1.20:70000", "192.168.1:5555",
                      "300.1.1.1:5555", "-s:5555", "host; rm:5555", "a b:1", "1.2.3.4:5:6"])
    func rejectsInvalidAddresses(_ text: String) {
        #expect(throws: DeviceAddress.ValidationError.self) { try DeviceAddress(text) }
    }
}
