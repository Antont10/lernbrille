// Nachbau von MWDATMockDevice 1.1.0 (Signaturen aus MWDATMockDevice.swiftinterface).
// Steuert die nachgebaute Brille in TestSDK und TestKamera.
import Foundation
import MWDATCore
import MWDATCamera
import TestHilfen

public enum GlassesModel: String, CaseIterable, Sendable {
    case rayBanMeta, oakleyMetaHSTN, oakleyMetaVanguard, rayBanMetaOptics, metaGlasses, metaRayBanDisplay
}

public protocol MockCameraCaptureKit: Sendable {
    func setCapturedPhoto(fileURL: URL)
    func simulateCaptureFailure()
}

public protocol MockDevice: Sendable {
    var deviceIdentifier: DeviceIdentifier { get }
    func powerOn()
    func powerOff()
    func don()
    func doff()
}

public enum MockDeviceKitError: DatError, Equatable {
    case notEnabled, testServerUnavailable
    public var description: String { "MockDeviceKitError.\(String(describing: self))" }
}

@frozen public struct MockDeviceKitConfig: Sendable {
    public let initiallyRegistered: Bool
    public let initialPermissionsGranted: Bool
    public init(initiallyRegistered: Bool = true, initialPermissionsGranted: Bool = true) {
        self.initiallyRegistered = initiallyRegistered
        self.initialPermissionsGranted = initialPermissionsGranted
    }
}

public protocol MockDeviceKitInterface: Sendable {
    var isEnabled: Bool { get }
    func enable(config: MockDeviceKitConfig)
    func disable()
    func disable() async
    func pairGlasses(model: GlassesModel) throws(MockDeviceKitError) -> any MockGlasses
    func unpairDevice(_ device: any MockDevice)
    func unpairDevice(_ device: any MockDevice) async
    var pairedDevices: [any MockDevice] { get }
    var permissions: any MockPermissions { get }
}

extension MockDeviceKitInterface {
    public func enable() { enable(config: MockDeviceKitConfig()) }
}

public enum MockDeviceKit: Sendable {
    public static let shared: any MockDeviceKitInterface = TestMockKit()
}

public protocol MockGlasses: MockDevice {
    func fold()
    func unfold()
    var services: any MockGlassesServices { get }
}

public protocol MockGlassesServices: Sendable {
    var cameraCapture: any MockCameraCaptureKit { get }
}

public protocol MockPermissions: Sendable {
    func set(_ permission: Permission, _ status: PermissionStatus)
    func setRequestResult(_ permission: Permission, result: PermissionStatus)
}

final class TestMockKit: MockDeviceKitInterface, @unchecked Sendable {
    private let zustand = TestLock((an: false, brillen: [TestMockBrille]()))

    var isEnabled: Bool { zustand.aktuell.an }

    func enable(config: MockDeviceKitConfig) {
        zustand.mit { $0.an = true }
        TestSDK.shared.protokoll("MockDeviceKit an")
        TestSDK.shared.e.freigabe = config.initialPermissionsGranted ? .granted : .denied
        TestSDK.shared.e.freigabeAntwort = .granted
        TestSDK.shared.setzeRegistrierung(config.initiallyRegistered ? .registered : .available)
    }

    func disable() { ausschalten() }
    func disable() async { ausschalten() }

    private func ausschalten() {
        zustand.mit { $0 = (false, []) }
        TestSDK.shared.protokoll("MockDeviceKit aus")
        TestSDK.shared.brilleBeendetSitzung()
        TestSDK.shared.setzeBrille(nil)
        TestSDK.shared.setzeRegistrierung(.available)
    }

    func pairGlasses(model: GlassesModel) throws(MockDeviceKitError) -> any MockGlasses {
        guard isEnabled else { throw .notEnabled }
        let brille = TestMockBrille(id: "mock-\(model.rawValue)")
        zustand.mit { $0.brillen.append(brille) }
        return brille
    }

    func unpairDevice(_ device: any MockDevice) { entkoppeln(device) }
    func unpairDevice(_ device: any MockDevice) async { entkoppeln(device) }

    private func entkoppeln(_ device: any MockDevice) {
        zustand.mit { $0.brillen.removeAll { $0.deviceIdentifier == device.deviceIdentifier } }
        if TestSDK.shared.aktiveBrille == device.deviceIdentifier {
            TestSDK.shared.brilleBeendetSitzung()
            TestSDK.shared.setzeBrille(nil)
        }
    }

    var pairedDevices: [any MockDevice] { zustand.aktuell.brillen }
    var permissions: any MockPermissions { TestMockFreigaben() }
}

final class TestMockBrille: MockGlasses, MockGlassesServices, MockCameraCaptureKit, @unchecked Sendable {
    let deviceIdentifier: DeviceIdentifier
    private let zustand = TestLock((an: false, offen: false, aufgesetzt: false))

    init(id: DeviceIdentifier) { deviceIdentifier = id }

    func powerOn() { zustand.mit { $0.an = true }; pruefen() }
    func powerOff() { zustand.mit { $0.an = false }; pruefen() }
    func don() { zustand.mit { $0.aufgesetzt = true } }
    func doff() { zustand.mit { $0.aufgesetzt = false } }
    func fold() { zustand.mit { $0.offen = false }; pruefen() }
    func unfold() { zustand.mit { $0.offen = true }; pruefen() }

    var services: any MockGlassesServices { self }
    var cameraCapture: any MockCameraCaptureKit { self }

    func setCapturedPhoto(fileURL: URL) {
        if let daten = try? Data(contentsOf: fileURL) { TestKamera.shared.e.bilddaten = daten }
        TestSDK.shared.protokoll("Mock-Foto gesetzt: \(fileURL.lastPathComponent)")
    }

    func simulateCaptureFailure() { TestKamera.shared.e.einmalFehlschlagen = true }

    private func pruefen() {
        let jetzt = zustand.aktuell
        let verfuegbar = jetzt.an && jetzt.offen
        if verfuegbar, TestSDK.shared.aktiveBrille != deviceIdentifier {
            TestSDK.shared.setzeBrille(deviceIdentifier)
        } else if !verfuegbar, TestSDK.shared.aktiveBrille == deviceIdentifier {
            TestSDK.shared.brilleBeendetSitzung()
            TestSDK.shared.setzeBrille(nil)
        }
    }
}

struct TestMockFreigaben: MockPermissions {
    func set(_ permission: Permission, _ status: PermissionStatus) { TestSDK.shared.e.freigabe = status }
    func setRequestResult(_ permission: Permission, result: PermissionStatus) { TestSDK.shared.e.freigabeAntwort = result }
}
