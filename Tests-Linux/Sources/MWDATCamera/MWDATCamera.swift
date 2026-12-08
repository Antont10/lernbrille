// Nachbau von MWDATCamera (Meta Wearables DAT SDK 1.1.0) für Tests unter Linux.
// Öffentliche Signaturen wie in MWDATCamera.swiftinterface – nur die Teile, die die App benutzt.
// Das Verhalten wird über TestKamera.shared gesteuert.
import Foundation
import MWDATCore
import TestHilfen

@frozen public enum CameraState: Sendable {
    case starting, started, stopping, stopped
}

public enum PhotoState: Sendable {
    case stopped, starting, started, stopping
}

public enum PhotoResolution: String, CaseIterable, Sendable {
    case small, medium, large, full
}

public enum PhotoQuality: String, CaseIterable, Sendable {
    case low, medium, high
}

public struct PhotoCaptureData: Sendable {
    public let imageData: Data
    public let metadata: Data?
    public let timestamp: Date
    public init(imageData: Data, metadata: Data?, timestamp: Date) {
        self.imageData = imageData
        self.metadata = metadata
        self.timestamp = timestamp
    }
}

public struct PhotoTransferProgress: Sendable {
    public let bytesReceived: UInt64
    public let totalBytes: UInt64
    public var fraction: Double { totalBytes == 0 ? 0 : Double(bytesReceived) / Double(totalBytes) }
    init(bytesReceived: UInt64, totalBytes: UInt64) {
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
    }
}

public enum PhotoError: DatError {
    case notReady
    case captureFailure(underlying: (any Error)?)
    case sessionSetupFailed(underlying: (any Error)?)
    case busy
    case serviceUnavailable
    case permissionDenied
    case deviceHealthCritical
    case deviceDisconnected
    public var description: String { "PhotoError.\(String(describing: self))" }
}

public struct StreamConfiguration: Sendable {
    public init() {}
}

extension DeviceSession {
    public func addCamera(config: StreamConfiguration = StreamConfiguration()) throws(DeviceSessionError) -> Camera? {
        try TestKamera.shared.anhaengen(an: self)
    }
}

// MARK: - Kamera

public final class Camera: @unchecked Sendable {
    public let photo: Photo
    public let testNummer: Int
    let sitzung: DeviceSession
    private let zustand = TestLock(CameraState.started)
    private let zustandsMelder = TestAnnouncer<CameraState>()

    init(sitzung: DeviceSession, nummer: Int) {
        self.sitzung = sitzung
        testNummer = nummer
        photo = Photo(nummer: nummer)
        photo.kamera = self
    }

    public var state: CameraState { zustand.aktuell }
    public var statePublisher: any Announcer<CameraState> { zustandsMelder }

    public func stop() {
        guard state == .started || state == .starting else { return }
        setze(.stopping)
        photo.testKameraAus()
        testNach(TestKamera.shared.e.kameraStoppDauer) { [self] in setze(.stopped) }
    }

    func testSitzungWeg() {
        guard state != .stopped else { return }
        photo.testKameraAus()
        setze(.stopped)
    }

    private func setze(_ neu: CameraState) {
        zustand.mit { $0 = neu }
        TestSDK.shared.protokoll("Kamera \(testNummer): \(neu)")
        zustandsMelder.senden(neu)
    }
}

// MARK: - Fotofunktion

public final class Photo: @unchecked Sendable {
    private let zustandsMelder = TestAnnouncer<PhotoState>()
    private let datenMelder = TestAnnouncer<PhotoCaptureData>()
    private let fehlerMelder = TestAnnouncer<PhotoError>()
    private let fortschrittsMelder = TestAnnouncer<PhotoTransferProgress>()
    private let zustand = TestLock(PhotoState.stopped)
    private let zaehler = TestLock((start: 0, stopp: 0, ausloesen: 0))
    private let einstellung = TestLock<(PhotoResolution, PhotoQuality)?>(nil)
    private let warteschlange: DispatchQueue
    weak var kamera: Camera?
    public let testNummer: Int

    init(nummer: Int) {
        testNummer = nummer
        warteschlange = DispatchQueue(label: "foto-\(nummer)")
    }

    public var statePublisher: any Announcer<PhotoState> { zustandsMelder }
    public var photoDataPublisher: any Announcer<PhotoCaptureData> { datenMelder }
    public var errorPublisher: any Announcer<PhotoError> { fehlerMelder }
    public var transferProgressPublisher: any Announcer<PhotoTransferProgress> { fortschrittsMelder }

    public var testZustand: PhotoState { zustand.aktuell }
    public var testStartAufrufe: Int { zaehler.aktuell.start }
    public var testStoppAufrufe: Int { zaehler.aktuell.stopp }
    public var testAusloeseAufrufe: Int { zaehler.aktuell.ausloesen }
    public var testEinstellung: (PhotoResolution, PhotoQuality)? { einstellung.aktuell }
    public var testZuhoerer: Int {
        zustandsMelder.anzahlZuhoerer + datenMelder.anzahlZuhoerer
            + fehlerMelder.anzahlZuhoerer + fortschrittsMelder.anzahlZuhoerer
    }

    public func start() {
        zaehler.mit { $0.start += 1 }
        let e = TestKamera.shared.e
        guard kamera?.state == .started else {
            senden(nach: 0) { self.fehlerMelder.senden(.notReady) }
            return
        }
        guard testZustand == .stopped else { return }
        switch e.fotoStart {
        case .normal:
            senden(nach: 0) { self.setze(.starting) }
            senden(nach: e.fotoStartDauer) { if self.testZustand == .starting { self.setze(.started) } }
        case .haengt:
            senden(nach: 0) { self.setze(.starting) }
        case .fehler(let fehler):
            senden(nach: 0) { self.setze(.starting) }
            senden(nach: e.fotoStartDauer) {
                self.fehlerMelder.senden(fehler)
                self.setze(.stopped)
            }
        }
    }

    public func stop() {
        zaehler.mit { $0.stopp += 1 }
        let jetzt = testZustand
        guard jetzt == .started || jetzt == .starting else { return }
        senden(nach: 0) { self.setze(.stopping) }
        senden(nach: 0.05) { self.setze(.stopped) }
    }

    public func capturePhoto(resolution: PhotoResolution = .medium, quality: PhotoQuality = .medium) {
        zaehler.mit { $0.ausloesen += 1 }
        einstellung.mit { $0 = (resolution, quality) }
        var e = TestKamera.shared.e
        if e.einmalFehlschlagen {
            TestKamera.shared.e.einmalFehlschlagen = false
            e.ausloesen = .fehler(.captureFailure(underlying: nil))
        }
        guard testZustand == .started else {
            senden(nach: 0) { self.fehlerMelder.senden(.notReady) }
            return
        }
        let daten = e.bilddaten
        let gesamt = UInt64(daten.count)
        let schritte = max(1, e.uebertragungsSchritte)
        let fertig = PhotoCaptureData(imageData: daten, metadata: nil, timestamp: Date())
        switch e.ausloesen {
        case .normal:
            for i in 1...schritte {
                let fortschritt = PhotoTransferProgress(bytesReceived: gesamt * UInt64(i) / UInt64(schritte), totalBytes: gesamt)
                senden(nach: Double(i) * e.schrittDauer) { self.fortschrittsMelder.senden(fortschritt) }
            }
            senden(nach: Double(schritte + 1) * e.schrittDauer) { self.datenMelder.senden(fertig) }
        case .fehler(let fehler):
            senden(nach: e.schrittDauer) { self.fehlerMelder.senden(fehler) }
        case .gestopptKurzVorDenDaten(let abstand):
            let haelfte = PhotoTransferProgress(bytesReceived: gesamt / 2, totalBytes: gesamt)
            senden(nach: e.schrittDauer) { self.fortschrittsMelder.senden(haelfte) }
            senden(nach: 2 * e.schrittDauer) {
                self.setze(.stopping)
                self.setze(.stopped)
            }
            senden(nach: 2 * e.schrittDauer + abstand) { self.datenMelder.senden(fertig) }
        case .gestopptOhneDaten:
            senden(nach: e.schrittDauer) {
                self.setze(.stopping)
                self.setze(.stopped)
            }
        case .keineAntwort:
            break
        }
    }

    func testKameraAus() {
        guard testZustand != .stopped else { return }
        senden(nach: 0) { self.setze(.stopped) }
    }

    private func setze(_ neu: PhotoState) {
        zustand.mit { $0 = neu }
        TestSDK.shared.protokoll("Foto \(testNummer): \(neu)")
        zustandsMelder.senden(neu)
    }

    private func senden(nach sekunden: Double, _ arbeit: @escaping @Sendable () -> Void) {
        warteschlange.asyncAfter(deadline: .now() + sekunden, execute: arbeit)
    }
}

// MARK: - Steuerung für die Tests

public final class TestKamera: @unchecked Sendable {
    public static let shared = TestKamera()

    public enum FotoStart: Sendable { case normal, haengt, fehler(PhotoError) }
    public enum Ausloesen: Sendable {
        case normal
        case fehler(PhotoError)
        case gestopptKurzVorDenDaten(Double)
        case gestopptOhneDaten
        case keineAntwort
    }

    public struct Einstellungen: Sendable {
        public var anhaengenFehler: DeviceSessionError? = nil
        public var anhaengenLiefertNil = false
        public var zweiteKameraAblehnen = true
        public var kameraStoppDauer: Double = 0.3
        public var fotoStart: FotoStart = .normal
        public var fotoStartDauer: Double = 0.05
        public var ausloesen: Ausloesen = .normal
        public var bilddaten = Data([0xFF, 0xD8, 0xFF, 0xE0] + Array("W:4032;H:3024;".utf8) + Array(repeating: 0x42, count: 64))
        public var uebertragungsSchritte = 4
        public var schrittDauer: Double = 0.02
        public var einmalFehlschlagen = false
        public init() {}
    }

    private struct Innen {
        var e = Einstellungen()
        var kameras: [Camera] = []
    }
    private let innen = TestLock(Innen())

    public var e: Einstellungen {
        get { innen.mit { $0.e } }
        set { innen.mit { $0.e = newValue } }
    }
    public var kameras: [Camera] { innen.mit { $0.kameras } }

    public func zuruecksetzen() { innen.mit { $0 = Innen() } }

    func anhaengen(an sitzung: DeviceSession) throws(DeviceSessionError) -> Camera? {
        let e = self.e
        if let fehler = e.anhaengenFehler { throw fehler }
        guard sitzung.state == .started else { throw .sessionIdle }
        if e.zweiteKameraAblehnen, kameras.contains(where: { $0.sitzung === sitzung && $0.state != .stopped }) {
            TestSDK.shared.protokoll("addCamera abgelehnt: alte Kamera ist noch nicht gestoppt")
            throw .capabilityAlreadyActive
        }
        if e.anhaengenLiefertNil { return nil }
        let kamera = innen.mit { i -> Camera in
            let neu = Camera(sitzung: sitzung, nummer: i.kameras.count + 1)
            i.kameras.append(neu)
            return neu
        }
        sitzung.testBeimStopp { [weak kamera] in kamera?.testSitzungWeg() }
        TestSDK.shared.protokoll("Kamera \(kamera.testNummer) angehängt")
        return kamera
    }
}
