// Nachbau von MWDATCore (Meta Wearables DAT SDK 1.1.0) für Tests unter Linux.
// Öffentliche Signaturen wie in MWDATCore.swiftinterface – nur die Teile, die die App benutzt.
// Das Verhalten wird über TestSDK.shared gesteuert.
import Foundation
import TestHilfen

public typealias DeviceIdentifier = String

// MARK: - Fehler und Zustände

public protocol DatError: LocalizedError {
    var description: String { get }
}
extension DatError {
    public var errorDescription: String? { description }
}

@frozen public enum RegistrationState: Int, Sendable {
    case unavailable
    case available
    case registering
    case registered
}

public enum RegistrationError: Int, DatError {
    case alreadyRegistered, configurationInvalid, metaAINotInstalled, networkUnavailable, unknown, unauthorized
    public var description: String { "RegistrationError.\(String(describing: self))" }
}

public enum WearablesHandleURLError: Int, DatError {
    case registrationError, unregistrationError
    public var description: String { "WearablesHandleURLError.\(String(describing: self))" }
}

public enum NavigationError: Int, DatError {
    case metaAINotInstalled, notRegistered
    public var description: String { "NavigationError.\(String(describing: self))" }
}

public enum PermissionError: Int, DatError {
    case noDevice, noDeviceWithConnection, connectionError, metaAINotInstalled, requestInProgress, requestTimeout, internalError
    public var description: String { "PermissionError.\(String(describing: self))" }
}

public enum WearablesError: Int, DatError {
    case internalError, alreadyConfigured
    public var description: String { "WearablesError.\(String(describing: self))" }
}

public enum Permission: Sendable, CaseIterable {
    case camera, microphone
}

public enum PermissionStatus: Sendable {
    case granted, denied
}

public enum Compatibility: CaseIterable, Sendable {
    case undefined, compatible, deviceUpdateRequired, sdkUpdateRequired
}

@frozen public enum DeviceSessionState: Equatable, Sendable {
    case idle, starting, started, paused, stopping, stopped
}

public enum DeviceSessionError: DatError, Equatable {
    case noEligibleDevice
    case sessionAlreadyStopped
    case sessionAlreadyExists
    case sessionIdle
    case capabilityAlreadyActive
    case capabilityNotFound
    case unexpectedError(description: String)
    case thermalCritical
    case thermalEmergency
    case peakPowerShutdown
    case batteryCritical
    case datAppOnTheGlassesUpdateRequired
    case dwaUnavailable
    case insufficientSDKVersion
    case dwaOutOfStuRange
    case notRegistered
    public var description: String { "DeviceSessionError.\(String(describing: self))" }
}

// MARK: - Zuhörer

public protocol AnyListenerToken: Sendable {
    func cancel() async
}

extension AnyListenerToken {
    public func store(in bag: ListenerTokenBag) { bag.insert(self) }
}

public protocol Announcer<T> {
    associatedtype T
    func listen(_ listener: @escaping @Sendable (T) -> Void) -> any AnyListenerToken
}

public actor ListenerTokenBag {
    private let tokens = TestLock<[any AnyListenerToken]>([])
    public init() {}
    nonisolated public func insert(_ token: (any AnyListenerToken)?) {
        guard let token else { return }
        tokens.mit { $0.append(token) }
    }
    nonisolated public func clear() { tokens.mit { $0.removeAll() } }
    public func cancelAll() async {
        let alle = tokens.mit { liste -> [any AnyListenerToken] in
            let kopie = liste
            liste.removeAll()
            return kopie
        }
        for token in alle { await token.cancel() }
    }
}

/// Melder für die Nachbauten: ruft die Zuhörer auf dem Thread auf, auf dem gesendet wird.
public final class TestAnnouncer<T>: Announcer, @unchecked Sendable {
    private let zuhoerer = TestLock<[UUID: @Sendable (T) -> Void]>([:])
    public init() {}
    public func listen(_ listener: @escaping @Sendable (T) -> Void) -> any AnyListenerToken {
        let id = UUID()
        zuhoerer.mit { $0[id] = listener }
        let liste = zuhoerer
        return TestToken { liste.mit { $0[id] = nil } }
    }
    public func senden(_ wert: T) {
        let alle = zuhoerer.mit { Array($0.values) }
        for z in alle { z(wert) }
    }
    public var anzahlZuhoerer: Int { zuhoerer.mit { $0.count } }
}

struct TestToken: AnyListenerToken {
    let beimAbbrechen: @Sendable () -> Void
    func cancel() async { beimAbbrechen() }
}

// MARK: - Asynchrone Folgen

public struct AnyAsyncSequence<Element>: AsyncSequence, Sendable {
    private let erzeugen: @Sendable () -> AnyAsyncIterator
    public init(testStrom: AsyncStream<Element>) where Element: Sendable {
        erzeugen = {
            var iterator = testStrom.makeAsyncIterator()
            return AnyAsyncIterator { await iterator.next() }
        }
    }
    public func makeAsyncIterator() -> AnyAsyncIterator { erzeugen() }
    public struct AnyAsyncIterator: AsyncIteratorProtocol {
        let weiter: () async -> Element?
        public mutating func next() async -> Element? { await weiter() }
    }
}

// MARK: - Geräte

public final class Device: Sendable {
    public let identifier: DeviceIdentifier
    private let anzeigeName: String
    private let kompatibilitaet: Compatibility
    init(identifier: DeviceIdentifier, name: String, compatibility: Compatibility) {
        self.identifier = identifier
        anzeigeName = name
        kompatibilitaet = compatibility
    }
    public var name: String { anzeigeName }
    public func nameOrId() -> String { anzeigeName.isEmpty ? identifier : anzeigeName }
    public func compatibility() -> Compatibility { kompatibilitaet }
}

public protocol DeviceSelector: Sendable {
    var activeDevice: DeviceIdentifier? { get }
    func activeDeviceStream() -> AnyAsyncSequence<DeviceIdentifier?>
}

public typealias DeviceFilter = @Sendable (Device) -> Bool

public final class AutoDeviceSelector: DeviceSelector {
    public init(wearables: any WearablesInterface, filter: DeviceFilter? = nil) {}
    public var activeDevice: DeviceIdentifier? { TestSDK.shared.aktiveBrille }
    public func activeDeviceStream() -> AnyAsyncSequence<DeviceIdentifier?> { TestSDK.shared.brillenStrom() }
}

// MARK: - Wearables

public protocol WearablesInterface: Sendable {
    var registrationState: RegistrationState { get }
    func registrationStateStream() -> AsyncStream<RegistrationState>
    func startRegistration() async throws(RegistrationError)
    func handleUrl(_ url: URL) async throws(WearablesHandleURLError) -> Bool
    func openFirmwareUpdate() async throws(NavigationError)
    func openDATGlassesAppUpdate() async throws(NavigationError)
    var devices: [DeviceIdentifier] { get }
    func deviceForIdentifier(_ identifier: DeviceIdentifier) -> Device?
    func checkPermissionStatus(_ permission: Permission) async throws(PermissionError) -> PermissionStatus
    func requestPermission(_ permission: Permission) async throws(PermissionError) -> PermissionStatus
    func createSession(deviceSelector: any DeviceSelector) throws(DeviceSessionError) -> DeviceSession
}

public enum Wearables {
    public static func configure() throws(WearablesError) {}
    public static var shared: any WearablesInterface { TestWearables() }
}

final class TestWearables: WearablesInterface {
    var registrationState: RegistrationState { TestSDK.shared.registrierung }
    func registrationStateStream() -> AsyncStream<RegistrationState> { TestSDK.shared.registrierungsStrom() }
    func startRegistration() async throws(RegistrationError) { try TestSDK.shared.registrieren() }
    func handleUrl(_ url: URL) async throws(WearablesHandleURLError) -> Bool {
        TestSDK.shared.protokoll("handleUrl \(url.absoluteString)")
        return true
    }
    func openFirmwareUpdate() async throws(NavigationError) { try TestSDK.shared.navigieren("Firmware-Update") }
    func openDATGlassesAppUpdate() async throws(NavigationError) { try TestSDK.shared.navigieren("Brillen-App-Update") }
    var devices: [DeviceIdentifier] { TestSDK.shared.aktiveBrille.map { [$0] } ?? [] }
    func deviceForIdentifier(_ identifier: DeviceIdentifier) -> Device? { TestSDK.shared.geraet(identifier) }
    func checkPermissionStatus(_ permission: Permission) async throws(PermissionError) -> PermissionStatus {
        try TestSDK.shared.freigabePruefen()
    }
    func requestPermission(_ permission: Permission) async throws(PermissionError) -> PermissionStatus {
        try TestSDK.shared.freigabeAnfragen()
    }
    func createSession(deviceSelector: any DeviceSelector) throws(DeviceSessionError) -> DeviceSession {
        try TestSDK.shared.sitzungErzeugen()
    }
}

// MARK: - Sitzung

public final class DeviceSession: @unchecked Sendable {
    public let deviceId: DeviceIdentifier
    public let testNummer: Int

    private struct Innen {
        var zustand: DeviceSessionState = .idle
        var zustaende: [AsyncStream<DeviceSessionState>.Continuation] = []
        var fehler: [AsyncStream<DeviceSessionError>.Continuation] = []
        var beimStopp: [@Sendable () -> Void] = []
        var stoppAufrufe = 0
        var fortsetzenAufrufe = 0
    }
    private let innen = TestLock(Innen())

    init(deviceId: DeviceIdentifier, nummer: Int) {
        self.deviceId = deviceId
        testNummer = nummer
    }

    public var state: DeviceSessionState { innen.mit { $0.zustand } }
    public var testStoppAufrufe: Int { innen.mit { $0.stoppAufrufe } }
    public var testFortsetzenAufrufe: Int { innen.mit { $0.fortsetzenAufrufe } }

    public func start() throws(DeviceSessionError) {
        let e = TestSDK.shared.e
        if let fehler = e.startFehler { throw fehler }
        guard state == .idle else { throw .sessionAlreadyStopped }
        testZustand(.starting)
        switch e.start {
        case .normal:
            testNach(e.startDauer) { [self] in if state == .starting { testZustand(.started) } }
        case .haengtBeimStarten:
            break
        case .pausiertNachStart:
            testNach(e.startDauer) { [self] in
                if state == .starting {
                    testZustand(.started)
                    testZustand(.paused)
                }
            }
        }
    }

    public func pause() { testZustand(.paused) }

    public func resume() {
        innen.mit { $0.fortsetzenAufrufe += 1 }
        guard state == .paused, TestSDK.shared.e.fortsetzenKlappt else { return }
        testNach(0.05) { [self] in if state == .paused { testZustand(.started) } }
    }

    public func stop() {
        innen.mit { $0.stoppAufrufe += 1 }
        guard state != .stopping, state != .stopped else { return }
        let e = TestSDK.shared.e
        switch e.stopp {
        case .sofort:
            testZustand(.stopping)
            testNach(e.stoppDauer) { [self] in testZustand(.stopped) }
        case .verzoegert(let verzug):
            testNach(verzug) { [self] in testZustand(.stopping) }
            testNach(verzug + e.stoppDauer) { [self] in testZustand(.stopped) }
        case .nie:
            testZustand(.stopping)
        }
    }

    public func stateStream() -> AsyncStream<DeviceSessionState> {
        let (strom, eingang) = AsyncStream.makeStream(of: DeviceSessionState.self)
        let aktuell = innen.mit { i -> DeviceSessionState in
            i.zustaende.append(eingang)
            return i.zustand
        }
        if TestSDK.shared.e.zustandBeimAbonnierenSenden { eingang.yield(aktuell) }
        return strom
    }

    public func errorStream() -> AsyncStream<DeviceSessionError> {
        let (strom, eingang) = AsyncStream.makeStream(of: DeviceSessionError.self)
        innen.mit { $0.fehler.append(eingang) }
        return strom
    }

    /// Zustand setzen und melden (wie es die Brille tun würde). „stopped“ ist endgültig.
    public func testZustand(_ neu: DeviceSessionState) {
        let ergebnis = innen.mit { i -> ([AsyncStream<DeviceSessionState>.Continuation], [@Sendable () -> Void])? in
            guard i.zustand != neu, i.zustand != .stopped else { return nil }
            i.zustand = neu
            return (i.zustaende, neu == .stopped ? i.beimStopp : [])
        }
        guard let ergebnis else { return }
        TestSDK.shared.protokoll("Sitzung \(testNummer): \(neu)")
        for strom in ergebnis.0 { strom.yield(neu) }
        for haken in ergebnis.1 { haken() }
    }

    public func testFehler(_ fehler: DeviceSessionError) {
        let stroeme = innen.mit { $0.fehler }
        TestSDK.shared.protokoll("Sitzung \(testNummer) meldet Fehler \(fehler)")
        for strom in stroeme { strom.yield(fehler) }
    }

    public func testBeimStopp(_ haken: @escaping @Sendable () -> Void) {
        innen.mit { $0.beimStopp.append(haken) }
    }

    func testBeenden() {
        let (zustaende, fehler) = innen.mit { i in (i.zustaende, i.fehler) }
        zustaende.forEach { $0.finish() }
        fehler.forEach { $0.finish() }
    }
}

// MARK: - Steuerung für die Tests

public final class TestSDK: @unchecked Sendable {
    public static let shared = TestSDK()

    public enum Start: Sendable { case normal, haengtBeimStarten, pausiertNachStart }
    public enum Stopp: Sendable { case sofort, verzoegert(Double), nie }

    public struct Einstellungen: Sendable {
        public var registrierung: RegistrationState = .registered
        public var aktiveBrille: DeviceIdentifier? = "brille-1"
        public var brillenName = "Ray-Ban Meta"
        public var kompatibilitaet: Compatibility = .compatible
        public var registrierungsFehler: RegistrationError? = nil
        public var registrierungBestaetigen = true
        public var navigationsFehler: NavigationError? = nil
        public var freigabe: PermissionStatus = .granted
        public var freigabeAntwort: PermissionStatus = .granted
        public var freigabeFehler: PermissionError? = nil
        public var sitzungErzeugenFehler: DeviceSessionError? = nil
        public var startFehler: DeviceSessionError? = nil
        public var start: Start = .normal
        public var startDauer: Double = 0.05
        public var stopp: Stopp = .sofort
        public var stoppDauer: Double = 0.1
        public var fortsetzenKlappt = true
        public var zweiteSitzungAblehnen = true
        public var zustandBeimAbonnierenSenden = false
        public init() {}
    }

    private struct Innen {
        var e = Einstellungen()
        var generation = 0
        var registrierungsStroeme: [AsyncStream<RegistrationState>.Continuation] = []
        var brillenStroeme: [AsyncStream<DeviceIdentifier?>.Continuation] = []
        var sitzungen: [DeviceSession] = []
        var protokoll: [String] = []
    }
    private let innen = TestLock(Innen())
    private let beginn = Date()

    public var e: Einstellungen {
        get { innen.mit { $0.e } }
        set { innen.mit { $0.e = newValue } }
    }
    public var registrierung: RegistrationState { e.registrierung }
    public var aktiveBrille: DeviceIdentifier? { e.aktiveBrille }
    public var sitzungen: [DeviceSession] { innen.mit { $0.sitzungen } }
    public var protokollZeilen: [String] { innen.mit { $0.protokoll } }

    public func protokoll(_ zeile: String) {
        let zeit = String(format: "%7.2f", Date().timeIntervalSince(beginn))
        innen.mit { $0.protokoll.append("\(zeit) \(zeile)") }
    }

    /// Alles auf Anfang: Ströme beenden, Sitzungen vergessen, Standard-Einstellungen.
    public func zuruecksetzen() {
        let (r, b, s) = innen.mit { i -> ([AsyncStream<RegistrationState>.Continuation], [AsyncStream<DeviceIdentifier?>.Continuation], [DeviceSession]) in
            let alt = (i.registrierungsStroeme, i.brillenStroeme, i.sitzungen)
            let generation = i.generation + 1
            i = Innen()
            i.generation = generation
            return alt
        }
        r.forEach { $0.finish() }
        b.forEach { $0.finish() }
        s.forEach { $0.testBeenden() }
    }

    /// Wie testNach, aber wirkungslos, wenn inzwischen zurückgesetzt wurde.
    func spaeter(_ sekunden: Double, _ arbeit: @escaping @Sendable () -> Void) {
        let generation = innen.mit { $0.generation }
        testNach(sekunden) { [self] in
            guard innen.mit({ $0.generation }) == generation else { return }
            arbeit()
        }
    }

    public func setzeRegistrierung(_ neu: RegistrationState) {
        let stroeme = innen.mit { i -> [AsyncStream<RegistrationState>.Continuation] in
            i.e.registrierung = neu
            return i.registrierungsStroeme
        }
        protokoll("Registrierung: \(neu)")
        for strom in stroeme { strom.yield(neu) }
    }

    public func setzeBrille(_ neu: DeviceIdentifier?) {
        let stroeme = innen.mit { i -> [AsyncStream<DeviceIdentifier?>.Continuation] in
            i.e.aktiveBrille = neu
            return i.brillenStroeme
        }
        protokoll("Brille: \(neu ?? "keine")")
        for strom in stroeme { strom.yield(neu) }
    }

    /// Die Brille beendet von sich aus alle Sitzungen (z. B. zugeklappt).
    public func brilleBeendetSitzung() {
        for sitzung in sitzungen where sitzung.state != .stopped {
            sitzung.testZustand(.stopping)
            testNach(0.05) { sitzung.testZustand(.stopped) }
        }
    }

    func registrierungsStrom() -> AsyncStream<RegistrationState> {
        let (strom, eingang) = AsyncStream.makeStream(of: RegistrationState.self)
        innen.mit { $0.registrierungsStroeme.append(eingang) }
        return strom
    }

    func brillenStrom() -> AnyAsyncSequence<DeviceIdentifier?> {
        let (strom, eingang) = AsyncStream.makeStream(of: DeviceIdentifier?.self)
        let aktuell = innen.mit { i -> DeviceIdentifier? in
            i.brillenStroeme.append(eingang)
            return i.e.aktiveBrille
        }
        eingang.yield(aktuell)  // Zustandsströme liefern zuerst den aktuellen Wert
        return AnyAsyncSequence(testStrom: strom)
    }

    func registrieren() throws(RegistrationError) {
        let e = self.e
        if let fehler = e.registrierungsFehler { throw fehler }
        if e.registrierung == .registered { throw .alreadyRegistered }
        protokoll("Meta AI öffnet sich zum Verknüpfen")
        setzeRegistrierung(.registering)
        if e.registrierungBestaetigen {
            spaeter(0.1) { TestSDK.shared.setzeRegistrierung(.registered) }
        }
    }

    func navigieren(_ ziel: String) throws(NavigationError) {
        protokoll("Meta AI öffnet: \(ziel)")
        if let fehler = e.navigationsFehler { throw fehler }
    }

    func freigabePruefen() throws(PermissionError) -> PermissionStatus {
        let e = self.e
        if let fehler = e.freigabeFehler { throw fehler }
        protokoll("Kamera-Freigabe geprüft: \(e.freigabe)")
        return e.freigabe
    }

    func freigabeAnfragen() throws(PermissionError) -> PermissionStatus {
        let e = self.e
        if let fehler = e.freigabeFehler { throw fehler }
        protokoll("Kamera-Freigabe angefragt: \(e.freigabeAntwort)")
        if e.freigabeAntwort == .granted { innen.mit { $0.e.freigabe = .granted } }
        return e.freigabeAntwort
    }

    func geraet(_ id: DeviceIdentifier) -> Device? {
        let e = self.e
        return Device(identifier: id, name: e.brillenName, compatibility: e.kompatibilitaet)
    }

    func sitzungErzeugen() throws(DeviceSessionError) -> DeviceSession {
        let e = self.e
        if let fehler = e.sitzungErzeugenFehler { throw fehler }
        guard e.registrierung == .registered else { throw .notRegistered }
        guard let brille = e.aktiveBrille else { throw .noEligibleDevice }
        let offen = sitzungen.filter { $0.state != .stopped }
        if e.zweiteSitzungAblehnen, !offen.isEmpty {
            protokoll("createSession abgelehnt: alte Sitzung ist noch \(offen.map { "\($0.state)" })")
            throw .sessionAlreadyExists
        }
        let neue = innen.mit { i -> DeviceSession in
            let sitzung = DeviceSession(deviceId: brille, nummer: i.sitzungen.count + 1)
            i.sitzungen.append(sitzung)
            return sitzung
        }
        protokoll("Sitzung \(neue.testNummer) erzeugt")
        return neue
    }
}
