//
//  BrillenVerbindung.swift
//  Lernbrille
//
//  Alles rund um die Brille: Verknüpfung mit Meta AI, Verbindung
//  (im SDK heißt das „Sitzung“) und die Einzelfoto-Aufnahme (camera.photo).
//
//  Ablauf eines Fotos:
//  1. Verbinden (falls nötig) und warten, bis die Sitzung läuft
//  2. Kamera der Brille in Meta AI freigegeben?  →  sonst nachfragen
//  3. Frische Kamera anhängen, Fotofunktion starten, warten bis sie bereit ist
//  4. Auslösen und das Bild über Bluetooth empfangen
//  5. Fotofunktion und Kamera wieder stoppen – so empfiehlt es Meta
//

import Foundation
import Observation
import MWDATCore
import MWDATCamera

// MARK: - Kleine Hilfstypen

/// Verbindungsstatus für die Anzeige.
nonisolated enum BrillenStatus: Equatable, Sendable {
    case sdkFehler           // Das Meta-SDK konnte nicht starten (meist Info.plist)
    case nichtVerknuepft     // App ist noch nicht mit Meta AI verknüpft
    case verknuepfungLaeuft  // Meta AI ist offen, Verknüpfung läuft
    case keineBrille         // Verknüpft, aber keine Brille in Reichweite
    case getrennt            // Brille gefunden, aber nicht verbunden
    case verbindet           // Verbindung wird aufgebaut
    case pausiert            // Die Brille hat die Verbindung angehalten
    case verbunden           // Alles bereit
}

/// Aktueller Schritt während einer Aufnahme (Anzeige im Foto-Knopf).
nonisolated enum FotoSchritt: Equatable, Sendable {
    case verbinden, freigabe, kameraStart, aufnahme, uebertragung
}

/// Meldungen an das App-Modell (für Sprachausgabe und Hinweise).
nonisolated enum BrillenEreignis: Sendable {
    case verbunden
    case getrennt
    case fotoWirdAusgeloest
    case problem(BrillenFehler)
}

/// Alles, was beim Verknüpfen, Verbinden oder Fotografieren schiefgehen kann.
nonisolated enum BrillenFehler: Error, Sendable {
    case sdkNichtBereit(String)
    case nichtVerknuepft
    case verknuepfungFehlgeschlagen(String)
    case verknuepfungNichtErlaubt
    case keinInternet
    case metaAIFehlt
    case nichtVerbunden
    case brilleBeschaeftigt
    case kameraNichtFreigegeben
    case freigabeLaeuftNoch
    case kameraStartetNicht
    case foto(PhotoError)
    case aufnahmeAbgebrochen
    case zeitueberschreitung
    case zuWarm
    case akkuLeer
    case brillenUpdate
    case brillenAppUpdate
    case appZuAlt
}

/// Was während einer Aufnahme passiert – in genau der Reihenfolge, in der es eintrifft.
private nonisolated enum FotoEreignis: Sendable {
    case zustand(PhotoState)
    case fortschritt(Double)
    case bild(Data)
    case fehler(PhotoError)
    case verbindungWeg
    case uhr  // kommt jede halbe Sekunde, damit die Zeitgrenzen geprüft werden
}

// MARK: - Verbindung zur Brille

@Observable
@MainActor
final class BrillenVerbindung {

    // MARK: Fotoeinstellungen (hier darfst du experimentieren)

    /// Bildgröße: .small, .medium, .large oder .full.
    /// .full ist am schärfsten, braucht über Bluetooth aber deutlich länger.
    static let fotoAufloesung: PhotoResolution = .large
    /// Bildqualität (JPEG-Kompression): .low, .medium oder .high.
    static let fotoQualitaet: PhotoQuality = .high

    // MARK: Zustand für die Oberfläche

    private(set) var fotoSchritt: FotoSchritt?
    /// 0 … 1, solange ein Foto übertragen wird.
    private(set) var uebertragung: Double?

    /// Verbindungsstatus für die Anzeige. Er ergibt sich aus dem, was das SDK meldet.
    var status: BrillenStatus {
        if sdkStartFehler != nil { return .sdkFehler }
        switch registrierung {
        case .unavailable, .available: return .nichtVerknuepft
        case .registering: return .verknuepfungLaeuft
        case .registered:
            switch sitzungsZustand {
            case .started?: return .verbunden
            case .paused?: return .pausiert
            case .idle?, .starting?: return .verbindet
            default: return aktiveBrille == nil ? .keineBrille : .getrennt
            }
        }
    }

    /// Name der Brille, z. B. „Ray-Ban Meta“.
    var brillenName: String? {
        aktiveBrille.flatMap { Wearables.shared.deviceForIdentifier($0)?.nameOrId() }
    }

    /// Hier hängt sich das App-Modell ein (Sprachausgabe und Hinweise).
    @ObservationIgnored var beiEreignis: (@MainActor (BrillenEreignis) -> Void)?

    // MARK: Intern

    private let sdkStartFehler: String?
    private var registrierung: RegistrationState = .unavailable
    private var aktiveBrille: DeviceIdentifier?
    private var sitzungsZustand: DeviceSessionState?

    /// true, solange die App verbunden sein möchte. verbinden() schaltet es ein, trennen() aus.
    /// Nur dann verbindet sich die App von selbst, z. B. wenn die Brille aufgeklappt wird.
    @ObservationIgnored private var verbindungGewuenscht = false
    @ObservationIgnored private var beobachtung: [Task<Void, Never>] = []
    @ObservationIgnored private var sitzung: DeviceSession?
    @ObservationIgnored private var sitzungsAufgaben: [Task<Void, Never>] = []
    @ObservationIgnored private var verbindungsAufbau: Task<Void, Never>?
    @ObservationIgnored private var warVerbunden = false
    /// true, sobald die App die aktuelle Sitzung beenden will. Das SDK meldet „gestoppt“
    /// erst etwas später – bis dahin zählt die Sitzung schon nicht mehr.
    @ObservationIgnored private var stoppAngefordert = false
    @ObservationIgnored private var letzterSitzungsFehler: DeviceSessionError?
    @ObservationIgnored private var updateGemeldet = false
    /// Kamera des letzten Fotos. Sie muss ganz aus sein, bevor die nächste angehängt wird.
    @ObservationIgnored private var letzteKamera: Camera?
    /// Eingang für die Ereignisse des laufenden Fotos (nil, wenn gerade keins läuft).
    @ObservationIgnored private var fotoEingang: AsyncStream<FotoEreignis>.Continuation?

    init(sdkStartFehler: String?) {
        self.sdkStartFehler = sdkStartFehler
    }

    // MARK: - Beobachten

    /// Beobachtet Verknüpfung und Brille. Läuft ab dem Start der App
    /// und wird nach dem Umschalten des Testmodus neu gestartet.
    func beobachtungStarten() {
        guard sdkStartFehler == nil else { return }
        beobachtung.forEach { $0.cancel() }

        let wearables = Wearables.shared
        let auswahl = AutoDeviceSelector(wearables: wearables)
        registrierung = wearables.registrationState
        aktiveBrille = auswahl.activeDevice
        if let aktiveBrille { updatePruefen(aktiveBrille) }

        beobachtung = [
            Task { [weak self] in
                for await neu in wearables.registrationStateStream() {
                    guard !Task.isCancelled else { return }
                    self?.registrierungGeaendert(neu)
                }
            },
            Task { [weak self] in
                for await brille in auswahl.activeDeviceStream() {
                    guard !Task.isCancelled else { return }
                    self?.aktiveBrilleGeaendert(brille)
                }
            },
        ]
    }

    private func registrierungGeaendert(_ neu: RegistrationState) {
        let vorher = registrierung
        registrierung = neu
        // Gerade frisch verknüpft → gleich verbinden.
        if neu == .registered, vorher != .registered {
            vonSelbstVerbinden()
        }
    }

    private func aktiveBrilleGeaendert(_ brille: DeviceIdentifier?) {
        let vorher = aktiveBrille
        aktiveBrille = brille
        guard let brille, brille != vorher else { return }
        updatePruefen(brille)
        // Brille ist (wieder) da, z. B. aufgeklappt → automatisch verbinden.
        vonSelbstVerbinden()
    }

    /// Braucht die Brille ein Update? Das wird nur einmal pro App-Start gemeldet.
    private func updatePruefen(_ brille: DeviceIdentifier) {
        guard !updateGemeldet, let geraet = Wearables.shared.deviceForIdentifier(brille) else { return }
        switch geraet.compatibility() {
        case .deviceUpdateRequired:
            updateGemeldet = true
            beiEreignis?(.problem(.brillenUpdate))
        case .sdkUpdateRequired:
            updateGemeldet = true
            beiEreignis?(.problem(.appZuAlt))
        default:
            break
        }
    }

    /// Verbindet automatisch – aber nur, wenn die App gerade verbunden sein möchte.
    private func vonSelbstVerbinden() {
        guard verbindungGewuenscht else { return }
        Task { await verbinden() }
    }

    // MARK: - Verbinden und Trennen

    /// Baut die Verbindung auf, falls nötig. Kehrt zurück, sobald die Sitzung gestartet wurde
    /// (bis sie läuft, kann es noch ein paar Sekunden dauern). Mehrfache Aufrufe sind harmlos:
    /// Läuft schon ein Aufbau, wird auf ihn gewartet.
    func verbinden() async {
        verbindungGewuenscht = true
        if verbindungsAufbau == nil {
            verbindungsAufbau = Task {
                await self.sitzungBereitstellen()
                self.verbindungsAufbau = nil
            }
        }
        await verbindungsAufbau?.value
    }

    /// Knopf „Neu verbinden“: alte Sitzung beenden, frische starten.
    func neuVerbinden() async {
        sitzungStoppen()
        await verbinden()
    }

    /// Gibt die Brille frei, z. B. wenn die App in den Hintergrund geht.
    /// Bis zum nächsten verbinden() verbindet sich die App nicht mehr von selbst.
    func trennen() {
        verbindungGewuenscht = false
        sitzungStoppen()
    }

    /// Trennt und wartet, bis die Sitzung wirklich zu ist (für den Testmodus).
    func trennenUndWarten() async {
        trennen()
        guard let alte = sitzung else { return }
        _ = await warten(sekunden: 3) { alte.state == .stopped }
        sitzungVerwerfen(alte)
    }

    /// Sorgt dafür, dass eine Sitzung läuft oder gerade startet.
    private func sitzungBereitstellen() async {
        guard sdkStartFehler == nil, registrierung == .registered, aktiveBrille != nil else { return }
        if let alte = sitzung {
            if !stoppAngefordert, alte.state != .stopping, alte.state != .stopped {
                if alte.state == .paused { alte.resume() }
                return  // läuft schon oder startet gerade
            }
            // Erst warten, bis die alte Sitzung ganz zu ist, sonst lehnt das SDK die neue ab.
            _ = await warten(sekunden: 3) { alte.state == .stopped }
            sitzungVerwerfen(alte)
        }
        // Während des Wartens kann die App in den Hintergrund gegangen sein.
        guard verbindungGewuenscht, sitzung == nil else { return }
        sitzungStarten()
    }

    private func sitzungStarten() {
        letzterSitzungsFehler = nil
        let wearables = Wearables.shared
        let neue: DeviceSession
        do throws(DeviceSessionError) {
            neue = try wearables.createSession(deviceSelector: AutoDeviceSelector(wearables: wearables))
        } catch {
            sitzungsFehler(error)
            return
        }
        sitzung = neue
        sitzungsZustand = neue.state
        warVerbunden = false
        stoppAngefordert = false

        // Zuerst zuhören, dann starten – sonst verpasst man Meldungen.
        let zustaende = neue.stateStream()
        let fehler = neue.errorStream()
        sitzungsAufgaben = [
            Task { [weak self] in
                for await zustand in zustaende {
                    self?.sitzungsZustandGeaendert(zustand, von: neue)
                }
            },
            Task { [weak self] in
                for await problem in fehler {
                    self?.sitzungsFehler(problem, von: neue)
                }
            },
        ]

        do throws(DeviceSessionError) {
            try neue.start()
        } catch {
            sitzungsFehler(error, von: neue)
            sitzungVerwerfen(neue)
        }
    }

    private func sitzungsZustandGeaendert(_ zustand: DeviceSessionState, von betroffene: DeviceSession) {
        guard betroffene === sitzung else { return }
        sitzungsZustand = zustand
        switch zustand {
        case .started:
            if !warVerbunden {
                warVerbunden = true
                beiEreignis?(.verbunden)
            }
        case .stopped:
            // Absichtliches Trennen setzt warVerbunden vorher zurück, dann gibt es keine Ansage.
            let unerwartet = warVerbunden
            sitzungVerwerfen(betroffene)
            if unerwartet { beiEreignis?(.getrennt) }
        default:
            break
        }
    }

    private func sitzungsFehler(_ fehler: DeviceSessionError, von betroffene: DeviceSession? = nil) {
        if let betroffene, betroffene !== sitzung { return }
        letzterSitzungsFehler = fehler
        if let wichtig = Self.anzeigen(fehler) {
            beiEreignis?(.problem(wichtig))
        }
    }

    /// Sitzungsfehler, die man anzeigen sollte. Alle anderen regelt die App selbst.
    private static func anzeigen(_ fehler: DeviceSessionError) -> BrillenFehler? {
        switch fehler {
        case .thermalCritical, .thermalEmergency: return .zuWarm
        case .batteryCritical, .peakPowerShutdown: return .akkuLeer
        case .datAppOnTheGlassesUpdateRequired: return .brillenAppUpdate
        case .insufficientSDKVersion: return .appZuAlt
        case .notRegistered: return .nichtVerknuepft
        default: return nil
        }
    }

    /// Der passende Fehler, wenn keine Verbindung zustande kam.
    private func verbindungsFehler() -> BrillenFehler {
        if let letzterSitzungsFehler, let fehler = Self.anzeigen(letzterSitzungsFehler) {
            return fehler
        }
        return .nichtVerbunden
    }

    /// Stoppt die Sitzung. Sie bleibt gemerkt, bis sie „gestoppt“ meldet,
    /// damit eine neue Sitzung erst danach startet.
    private func sitzungStoppen() {
        guard let sitzung, !stoppAngefordert else { return }
        stoppAngefordert = true
        warVerbunden = false  // absichtlich – keine Ansage „getrennt“
        if sitzung.state != .stopping, sitzung.state != .stopped {
            sitzung.stop()
        }
    }

    /// Die Sitzung, wenn sie läuft und nicht gerade beendet wird.
    private var bereiteSitzung: DeviceSession? {
        guard let sitzung, !stoppAngefordert, sitzung.state == .started else { return nil }
        return sitzung
    }

    /// Vergisst eine Sitzung samt ihren Meldungen. Ein laufendes Foto wird sofort beendet.
    private func sitzungVerwerfen(_ alte: DeviceSession) {
        guard alte === sitzung else { return }
        sitzungsAufgaben.forEach { $0.cancel() }
        sitzungsAufgaben = []
        if alte.state != .stopping, alte.state != .stopped {
            alte.stop()
        }
        sitzung = nil
        sitzungsZustand = nil
        letzteKamera = nil
        fotoEingang?.yield(.verbindungWeg)
    }

    // MARK: - Verknüpfung mit Meta AI

    /// Öffnet Meta AI, damit du die App mit deiner Brille verknüpfst.
    func verknuepfen() async throws {
        if let sdkStartFehler { throw BrillenFehler.sdkNichtBereit(sdkStartFehler) }
        do throws(RegistrationError) {
            try await Wearables.shared.startRegistration()
        } catch {
            switch error {
            case .alreadyRegistered: return
            case .metaAINotInstalled: throw BrillenFehler.metaAIFehlt
            case .networkUnavailable: throw BrillenFehler.keinInternet
            case .unauthorized: throw BrillenFehler.verknuepfungNichtErlaubt
            default: throw BrillenFehler.verknuepfungFehlgeschlagen(error.localizedDescription)
            }
        }
    }

    /// Verarbeitet den Rücksprung von Meta AI („lernbrille://…“).
    func linkVerarbeiten(_ url: URL) async throws {
        guard sdkStartFehler == nil,
              let teile = URLComponents(url: url, resolvingAgainstBaseURL: false),
              teile.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
        else { return }  // Link gehört nicht zum Meta-SDK
        do throws(WearablesHandleURLError) {
            _ = try await Wearables.shared.handleUrl(url)
        } catch {
            throw BrillenFehler.verknuepfungFehlgeschlagen(error.localizedDescription)
        }
    }

    /// Öffnet in Meta AI die Seite für ein nötiges Update.
    func updateOeffnen(brillenApp: Bool) async throws {
        if let sdkStartFehler { throw BrillenFehler.sdkNichtBereit(sdkStartFehler) }
        do throws(NavigationError) {
            if brillenApp {
                try await Wearables.shared.openDATGlassesAppUpdate()
            } else {
                try await Wearables.shared.openFirmwareUpdate()
            }
        } catch {
            switch error {
            case .metaAINotInstalled: throw BrillenFehler.metaAIFehlt
            default: throw BrillenFehler.nichtVerknuepft
            }
        }
    }

    // MARK: - Foto aufnehmen

    /// Nimmt ein Foto mit der Brille auf und liefert die Bilddaten.
    /// Kümmert sich selbst um Verbindung, Kamera-Freigabe und Kamera.
    func fotoAufnehmen() async throws -> Data {
        if let sdkStartFehler { throw BrillenFehler.sdkNichtBereit(sdkStartFehler) }
        guard registrierung == .registered else { throw BrillenFehler.nichtVerknuepft }
        defer {
            fotoSchritt = nil
            uebertragung = nil
        }

        // 1. Verbindung
        fotoSchritt = .verbinden
        _ = try await laufendeSitzung()

        // 2. Kamera-Freigabe (öffnet beim ersten Mal die Meta-AI-App)
        fotoSchritt = .freigabe
        try await kameraFreigabeSicherstellen()
        let aktiveSitzung = try await laufendeSitzung()  // Meta AI war vielleicht gerade offen

        // 3. Frische Kamera anhängen
        fotoSchritt = .kameraStart
        let kamera = try await kameraAnhaengen(an: aktiveSitzung)
        let photo = kamera.photo

        // Alle Meldungen der Fotofunktion landen der Reihe nach in „ereignisse“.
        let (ereignisse, eingang) = AsyncStream.makeStream(of: FotoEreignis.self)
        let zuhoerer = ListenerTokenBag()
        photo.statePublisher.listen { eingang.yield(.zustand($0)) }.store(in: zuhoerer)
        photo.transferProgressPublisher.listen { eingang.yield(.fortschritt($0.fraction)) }.store(in: zuhoerer)
        photo.photoDataPublisher.listen { eingang.yield(.bild($0.imageData)) }.store(in: zuhoerer)
        photo.errorPublisher.listen { eingang.yield(.fehler($0)) }.store(in: zuhoerer)
        let uhr = Task {
            while true {
                try await Task.sleep(for: .milliseconds(500))
                eingang.yield(.uhr)
            }
        }
        fotoEingang = eingang
        defer {
            // Aufräumen wie von Meta empfohlen: erst die Fotofunktion, dann die Kamera.
            uhr.cancel()
            fotoEingang = nil
            eingang.finish()
            photo.stop()
            kamera.stop()
            Task { await zuhoerer.cancelAll() }
        }

        // 4. Fotofunktion starten, auslösen und auf das Bild warten
        photo.start()
        var frist = Date.now.addingTimeInterval(15)  // so lange darf der Kamerastart dauern
        var ausgeloest = false
        var gestoppt = false

        for await ereignis in ereignisse {
            switch ereignis {
            case .zustand(.started) where !ausgeloest:
                ausgeloest = true
                frist = Date.now.addingTimeInterval(60)  // so lange darf die Übertragung dauern
                fotoSchritt = .aufnahme
                beiEreignis?(.fotoWirdAusgeloest)
                photo.capturePhoto(resolution: Self.fotoAufloesung, quality: Self.fotoQualitaet)
            case .zustand(.stopped) where ausgeloest && !gestoppt:
                // Die Fotofunktion ist ausgegangen. Kurz warten, ob das Bild noch ankommt.
                gestoppt = true
                frist = min(frist, Date.now.addingTimeInterval(2))
            case .zustand:
                break
            case .fortschritt(let anteil):
                fotoSchritt = .uebertragung
                uebertragung = anteil
            case .bild(let daten):
                return daten
            case .fehler(let fehler):
                throw BrillenFehler.foto(fehler)
            case .verbindungWeg:
                throw verbindungsFehler()
            case .uhr:
                guard Date.now > frist else { break }
                if !ausgeloest { throw BrillenFehler.kameraStartetNicht }
                throw gestoppt ? BrillenFehler.aufnahmeAbgebrochen : BrillenFehler.zeitueberschreitung
            }
        }
        throw BrillenFehler.aufnahmeAbgebrochen
    }

    /// Verbindet (falls nötig) und wartet, bis die Sitzung läuft.
    private func laufendeSitzung() async throws -> DeviceSession {
        if let bereit = bereiteSitzung { return bereit }
        if aktiveBrille == nil {
            // Die Brille braucht nach dem Aufklappen manchmal ein paar Sekunden.
            _ = await warten(sekunden: 5) { self.aktiveBrille != nil }
            guard aktiveBrille != nil else { throw BrillenFehler.nichtVerbunden }
        }
        await verbinden()
        _ = await warten(sekunden: 15) { self.sitzung == nil || self.bereiteSitzung != nil }
        if let bereit = bereiteSitzung { return bereit }
        if sitzung?.state == .paused { throw BrillenFehler.brilleBeschaeftigt }
        // Die Sitzung hängt: beenden, damit der nächste Versuch frisch beginnt.
        sitzungStoppen()
        throw verbindungsFehler()
    }

    /// Prüft, ob die Kamera der Brille für diese App freigegeben ist.
    /// Falls nicht, öffnet das SDK die Meta-AI-App zum Erlauben.
    private func kameraFreigabeSicherstellen() async throws {
        let wearables = Wearables.shared
        do throws(PermissionError) {
            if try await wearables.checkPermissionStatus(.camera) == .granted { return }
            if try await wearables.requestPermission(.camera) == .granted { return }
        } catch {
            switch error {
            case .metaAINotInstalled: throw BrillenFehler.metaAIFehlt
            case .noDevice, .noDeviceWithConnection, .connectionError: throw BrillenFehler.nichtVerbunden
            case .requestInProgress: throw BrillenFehler.freigabeLaeuftNoch
            default: throw BrillenFehler.kameraNichtFreigegeben
            }
        }
        throw BrillenFehler.kameraNichtFreigegeben
    }

    /// Hängt eine frische Kamera an die Sitzung. Die Kamera vom letzten Foto muss vorher ganz aus sein.
    private func kameraAnhaengen(an sitzung: DeviceSession) async throws -> Camera {
        if let alte = letzteKamera {
            _ = await warten(sekunden: 3) { alte.state == .stopped }
        }
        guard sitzung === bereiteSitzung else { throw verbindungsFehler() }
        let erzeugt: Camera?
        do throws(DeviceSessionError) {
            erzeugt = try sitzung.addCamera(config: StreamConfiguration())
        } catch {
            throw Self.anzeigen(error) ?? BrillenFehler.kameraStartetNicht
        }
        guard let kamera = erzeugt else { throw BrillenFehler.kameraStartetNicht }
        letzteKamera = kamera
        return kamera
    }

    // MARK: - Hilfsfunktion

    /// Wartet, bis `bedingung` erfüllt ist – höchstens `sekunden` lang.
    private func warten(sekunden: Double, bis bedingung: () -> Bool) async -> Bool {
        let ende = Date.now.addingTimeInterval(sekunden)
        while !bedingung() {
            if Date.now > ende || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }
}
