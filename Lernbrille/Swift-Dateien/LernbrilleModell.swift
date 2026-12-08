//
//  LernbrilleModell.swift
//  Lernbrille
//
//  Das „Gehirn“ der App: verbindet Brille, Fotos-App, Teilen-Fenster
//  und Sprachausgabe und macht aus Fehlern verständliche Meldungen.
//

import Foundation
import SwiftUI
import UIKit
import Observation
import MWDATCamera

/// Schlüssel für die gespeicherten Schalter.
nonisolated enum Einstellungen {
    static let sprachausgabe = "sprachausgabe"
    static let album = "albumLernbrille"
}

/// Was „Nochmal versuchen“ tun soll.
nonisolated enum Wiederholung: Sendable {
    case foto, neuVerbindenUndFoto, verknuepfen, speichern, teilen
}

/// Zusätzlicher Knopf in einer Meldung.
nonisolated enum Zusatzknopf: Sendable {
    case einstellungen, brillenUpdate, brillenAppUpdate

    var titel: String {
        switch self {
        case .einstellungen: "Einstellungen öffnen"
        case .brillenUpdate, .brillenAppUpdate: "Update in Meta AI"
        }
    }
}

/// Eine Meldung, die oben auf dem Bildschirm erscheint.
nonisolated struct Hinweis: Identifiable, Sendable {
    let id = UUID()
    let titel: String
    let text: String
    var wiederholung: Wiederholung? = nil
    var zusatz: Zusatzknopf? = nil
}

@Observable
@MainActor
final class LernbrilleModell {
    let brille: BrillenVerbindung
    let sprache = Sprachausgabe()
    #if DEBUG
    let testmodus = Testmodus()
    #endif

    private(set) var letztesFoto: UIImage?
    private(set) var letzteDatei: URL?
    /// true, solange ein Foto aufgenommen oder gesichert wird. Die Knöpfe sind dann gesperrt.
    private(set) var nimmtAuf = false
    private(set) var hinweis: Hinweis?

    @ObservationIgnored private var appPhase: ScenePhase = .active
    @ObservationIgnored private var teilenWartet = false

    init(sdkStartFehler: String?) {
        brille = BrillenVerbindung(sdkStartFehler: sdkStartFehler)
        letztesFotoLaden()
        brille.beiEreignis = { [weak self] ereignis in
            self?.brillenEreignis(ereignis)
        }
        brille.beobachtungStarten()
        if let sdkStartFehler {
            hinweis = Self.meldung(fuer: BrillenFehler.sdkNichtBereit(sdkStartFehler))
        }
    }

    // MARK: - Vordergrund / Hintergrund

    func appPhaseGeaendert(_ phase: ScenePhase) {
        appPhase = phase
        switch phase {
        case .active:
            // Nach dem Öffnen der App automatisch wieder verbinden.
            Task { await brille.verbinden() }
            if teilenWartet {
                teilenWartet = false
                teilen()
            }
        case .background:
            // Brille für andere Apps freigeben – außer es läuft gerade ein Foto.
            if !nimmtAuf {
                brille.trennen()
            }
        default:
            break
        }
    }

    // MARK: - Foto machen

    func fotoMachen() async {
        guard !nimmtAuf else { return }
        nimmtAuf = true
        defer {
            nimmtAuf = false
            if appPhase == .background { brille.trennen() }
        }
        hinweis = nil

        // 1. Fotos-Berechtigung vorab klären. So erscheint die Abfrage von iOS
        //    nicht später über dem Teilen-Fenster.
        _ = await FotoAblage.hinzufuegenErlaubt()

        // 2. Foto von der Brille holen.
        let rohdaten: Data
        do {
            rohdaten = try await brille.fotoAufnehmen()
        } catch {
            hinweisZeigen(Self.meldung(fuer: error))
            return
        }

        // 3. Als JPEG-Datei ablegen und Vorschau zeigen.
        guard let jpeg = Self.alsJPEG(rohdaten), let bild = UIImage(data: jpeg) else {
            hinweisZeigen(Hinweis(titel: "Foto fehlgeschlagen",
                                  text: "Das Bild von der Brille war beschädigt.",
                                  wiederholung: .foto))
            return
        }
        let datei: URL
        do {
            datei = try TeilenOrdner.ablegen(jpeg)
        } catch {
            hinweisZeigen(Hinweis(titel: "Foto fehlgeschlagen",
                                  text: "Das Foto konnte nicht abgelegt werden: \(error.localizedDescription)",
                                  wiederholung: .foto))
            return
        }
        letzteDatei = datei
        letztesFoto = Self.vorschau(bild)
        sprache.sagen("Foto ist da.")

        // 4. Teilen-Fenster sofort öffnen.
        teilen()

        // 5. Zusätzlich in der Fotos-App sichern.
        await sichern(datei)
    }

    /// JPEG-Dateien beginnen immer mit den Bytes FF D8 FF.
    /// Kommt etwas anderes, wird es in JPEG umgewandelt.
    private static func alsJPEG(_ daten: Data) -> Data? {
        if daten.starts(with: [0xFF, 0xD8, 0xFF]) { return daten }
        return UIImage(data: daten)?.jpegData(compressionQuality: 0.95)
    }

    /// Verkleinerte Kopie für die Vorschau (spart Speicher).
    private static func vorschau(_ bild: UIImage) -> UIImage {
        let breite: CGFloat = 1200
        guard bild.size.width > breite else { return bild }
        let groesse = CGSize(width: breite, height: breite * bild.size.height / bild.size.width)
        return bild.preparingThumbnail(of: groesse) ?? bild
    }

    /// Zeigt nach einem Neustart der App wieder das letzte Foto.
    private func letztesFotoLaden() {
        guard let datei = TeilenOrdner.neuesteDatei(),
              let bild = UIImage(contentsOfFile: datei.path) else { return }
        letzteDatei = datei
        letztesFoto = Self.vorschau(bild)
    }

    // MARK: - Fotos-App

    /// Sichert das Foto in der Fotos-App – auf Wunsch auch im Album „Lernbrille“.
    private func sichern(_ datei: URL) async {
        guard await FotoAblage.hinzufuegenErlaubt() else {
            hinweisZeigen(Hinweis(
                titel: "Keine Fotoberechtigung",
                text: "Das Foto ist in der App, wurde aber nicht in der Fotos-App gesichert. Erlaube in den Einstellungen bei „Fotos“ mindestens „Nur hinzufügen“.",
                wiederholung: .speichern,
                zusatz: .einstellungen))
            return
        }
        var mitAlbum = UserDefaults.standard.bool(forKey: Einstellungen.album)
        if mitAlbum && !FotoAblage.hatVollzugriff {
            // Der volle Zugriff wurde in den Einstellungen entzogen: Schalter aus, einmal Bescheid geben.
            UserDefaults.standard.set(false, forKey: Einstellungen.album)
            mitAlbum = false
            hinweisZeigen(Hinweis(
                titel: "Album ausgeschaltet",
                text: "Die App hat keinen vollen Fotozugriff mehr. Das Foto liegt trotzdem in der Fotos-App. Fürs Album: vollen Zugriff erlauben und den Schalter wieder einschalten.",
                zusatz: .einstellungen))
        }
        do {
            let imAlbum = try await FotoAblage.speichern(datei, insAlbum: mitAlbum)
            if mitAlbum && !imAlbum {
                hinweisZeigen(Hinweis(
                    titel: "Nicht im Album gespeichert",
                    text: "Das Foto liegt in der Fotos-App, das Album „Lernbrille“ konnte aber nicht angelegt werden.",
                    wiederholung: .speichern))
            }
        } catch {
            hinweisZeigen(Hinweis(titel: "Speichern fehlgeschlagen",
                                  text: error.localizedDescription,
                                  wiederholung: .speichern))
        }
    }

    /// Wird aufgerufen, wenn der Album-Schalter eingeschaltet wird.
    /// Gibt false zurück, wenn kein voller Zugriff erlaubt wurde.
    func albumErlauben() async -> Bool {
        let zugriff = await FotoAblage.vollzugriffAnfragen()
        if zugriff == .ja { return true }
        hinweisZeigen(Hinweis(
            titel: "Album braucht vollen Fotozugriff",
            text: zugriff == .nurAusgewaehlte
                ? "Du hast nur ausgewählte Fotos freigegeben. Damit kann iOS kein Album anlegen. Wähle in den Einstellungen bei „Fotos“ den vollen Zugriff."
                : "Ohne vollen Zugriff kann die App kein Album anlegen. Deine Fotos werden trotzdem in der Fotos-App gesichert.",
            zusatz: .einstellungen))
        return false
    }

    // MARK: - Teilen

    func teilen() {
        guard let datei = letzteDatei else { return }
        guard FileManager.default.fileExists(atPath: datei.path) else {
            // iOS darf den Zwischenspeicher der App leeren, wenn das iPhone fast voll ist.
            letzteDatei = nil
            letztesFoto = nil
            hinweisZeigen(Hinweis(
                titel: "Foto nicht mehr da",
                text: "iOS hat den Zwischenspeicher der App geleert. In der Fotos-App ist das Foto noch, falls es dort gesichert wurde. Sonst mach einfach ein neues."))
            return
        }
        guard appPhase == .active else {
            teilenWartet = true  // sobald die App wieder vorne ist
            return
        }
        if !TeilenFenster.zeigen(datei) {
            hinweisZeigen(Hinweis(titel: "Teilen nicht möglich",
                                  text: "Das Teilen-Fenster konnte nicht geöffnet werden.",
                                  wiederholung: .teilen))
        }
    }

    // MARK: - Verbinden

    /// Knopf „Neu verbinden“.
    func neuVerbinden() {
        hinweis = nil
        switch brille.status {
        case .nichtVerknuepft, .verknuepfungLaeuft:
            Task { await verknuepfen() }
        case .sdkFehler:
            hinweisZeigen(Hinweis(titel: "Meta-SDK nicht bereit",
                                  text: "Lade das Projekt neu von GitHub (die Info.plist wurde verändert) und spiele die App neu auf."))
        default:
            Task { await brille.neuVerbinden() }
        }
    }

    func verknuepfen() async {
        do {
            try await brille.verknuepfen()
        } catch {
            hinweisZeigen(Self.meldung(fuer: error))
        }
    }

    func linkVonMetaAI(_ url: URL) {
        Task {
            do {
                try await brille.linkVerarbeiten(url)
            } catch {
                hinweisZeigen(Self.meldung(fuer: error))
            }
        }
    }

    private func brillenEreignis(_ ereignis: BrillenEreignis) {
        switch ereignis {
        case .verbunden:
            sprache.sagen("Brille verbunden.")
        case .getrennt:
            sprache.sagen("Verbindung zur Brille getrennt.")
        case .fotoWirdAusgeloest:
            sprache.sagen("Foto wird aufgenommen. Bitte kurz stillhalten.")
        case .problem(let fehler):
            hinweisZeigen(Self.meldung(fuer: fehler))
        }
    }

    // MARK: - Meldungen

    func nochmalVersuchen() {
        guard let wiederholung = hinweis?.wiederholung, !nimmtAuf else { return }
        hinweis = nil
        switch wiederholung {
        case .foto:
            Task { await fotoMachen() }
        case .neuVerbindenUndFoto:
            Task {
                await brille.neuVerbinden()
                await fotoMachen()
            }
        case .verknuepfen:
            Task { await verknuepfen() }
        case .speichern:
            guard let datei = letzteDatei else { return }
            nimmtAuf = true  // sperrt die Knöpfe, bis gesichert ist
            Task {
                await sichern(datei)
                nimmtAuf = false
            }
        case .teilen:
            teilen()
        }
    }

    func zusatzAusfuehren() {
        guard let zusatz = hinweis?.zusatz else { return }
        switch zusatz {
        case .einstellungen:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .brillenUpdate, .brillenAppUpdate:
            Task {
                do {
                    try await brille.updateOeffnen(brillenApp: zusatz == .brillenAppUpdate)
                } catch {
                    hinweisZeigen(Self.meldung(fuer: error))
                }
            }
        }
    }

    func hinweisSchliessen() {
        hinweis = nil
    }

    private func hinweisZeigen(_ neuer: Hinweis) {
        if hinweis?.titel != neuer.titel {
            sprache.sagen(neuer.titel)
        }
        hinweis = neuer
    }

    /// Übersetzt Fehler in verständliche deutsche Meldungen.
    private static func meldung(fuer fehler: Error) -> Hinweis {
        guard let fehler = fehler as? BrillenFehler else {
            return Hinweis(titel: "Foto fehlgeschlagen", text: fehler.localizedDescription, wiederholung: .foto)
        }
        switch fehler {
        case .sdkNichtBereit(let text):
            return Hinweis(titel: "Meta-SDK nicht bereit",
                           text: "\(text)\nLade das Projekt neu von GitHub (die Info.plist wurde verändert) und spiele die App neu auf.")
        case .nichtVerknuepft:
            return Hinweis(titel: "Noch nicht mit Meta AI verknüpft",
                           text: "Tippe auf „Nochmal versuchen“. Die Meta-AI-App öffnet sich – bestätige dort die Verbindung.",
                           wiederholung: .verknuepfen)
        case .verknuepfungFehlgeschlagen(let text):
            return Hinweis(titel: "Verknüpfung fehlgeschlagen", text: text, wiederholung: .verknuepfen)
        case .verknuepfungNichtErlaubt:
            return Hinweis(titel: "Verknüpfung abgelehnt",
                           text: "Meta AI lässt die App nicht zu. Ist der Entwicklermodus an (Meta AI › Einstellungen › App-Info › 5× auf die Version tippen)? Seit 9.12.2026 braucht er außerdem ein geprüftes Meta-Entwicklerkonto (ab 18), siehe Anleitung Schritt 4.",
                           wiederholung: .verknuepfen)
        case .keinInternet:
            return Hinweis(titel: "Keine Internetverbindung",
                           text: "Für die Verknüpfung mit Meta AI braucht das iPhone Internet.",
                           wiederholung: .verknuepfen)
        case .metaAIFehlt:
            return Hinweis(titel: "Meta AI fehlt",
                           text: "Installiere die App „Meta AI“ aus dem App Store, melde dich an und verbinde dort deine Brille.",
                           wiederholung: .verknuepfen)
        case .nichtVerbunden:
            return Hinweis(titel: "Brille nicht verbunden",
                           text: "Ist die Brille eingeschaltet, aufgeklappt und in der Nähe? Ist Bluetooth am iPhone an und die Brille in Meta AI verbunden? „Nochmal versuchen“ baut die Verbindung neu auf.",
                           wiederholung: .foto)
        case .brilleBeschaeftigt:
            return Hinweis(titel: "Brille ist beschäftigt",
                           text: "Die Brille wird gerade anders genutzt, zum Beispiel von Meta AI. Warte einen Moment und versuche es dann noch einmal.",
                           wiederholung: .foto)
        case .kameraNichtFreigegeben:
            return Hinweis(titel: "Kamera der Brille nicht freigegeben",
                           text: "Erlaube in der Meta-AI-App den Kamerazugriff für „Lernbrille“. Beim nächsten Versuch fragt die App erneut.",
                           wiederholung: .foto)
        case .freigabeLaeuftNoch:
            return Hinweis(titel: "Freigabe läuft noch",
                           text: "Bestätige zuerst die offene Anfrage in der Meta-AI-App.",
                           wiederholung: .foto)
        case .kameraStartetNicht:
            return Hinweis(titel: "Foto fehlgeschlagen",
                           text: "Die Kamera der Brille ist nicht bereit geworden. „Nochmal versuchen“ verbindet neu und versucht es erneut.",
                           wiederholung: .neuVerbindenUndFoto)
        case .foto(let fotoFehler):
            return Hinweis(titel: "Foto fehlgeschlagen", text: fotoFehlerText(fotoFehler), wiederholung: .foto)
        case .aufnahmeAbgebrochen:
            return Hinweis(titel: "Foto fehlgeschlagen",
                           text: "Die Brille hat die Aufnahme abgebrochen.",
                           wiederholung: .foto)
        case .zeitueberschreitung:
            return Hinweis(titel: "Foto fehlgeschlagen",
                           text: "Das Foto kam nicht rechtzeitig an. Bleib mit dem iPhone in der Nähe der Brille.",
                           wiederholung: .foto)
        case .zuWarm:
            return Hinweis(titel: "Brille zu warm",
                           text: "Lass die Brille ein paar Minuten abkühlen.",
                           wiederholung: .foto)
        case .akkuLeer:
            return Hinweis(titel: "Akku der Brille fast leer",
                           text: "Lade die Brille kurz auf.",
                           wiederholung: .foto)
        case .brillenUpdate:
            return Hinweis(titel: "Update für die Brille nötig",
                           text: "Installiere in der Meta-AI-App das Update für deine Brille.",
                           zusatz: .brillenUpdate)
        case .brillenAppUpdate:
            return Hinweis(titel: "Update für die Brille nötig",
                           text: "Die Software auf der Brille muss in der Meta-AI-App aktualisiert werden.",
                           zusatz: .brillenAppUpdate)
        case .appZuAlt:
            return Hinweis(titel: "App-Update nötig",
                           text: "Die App wurde mit einer zu alten SDK-Version gebaut. Aktualisiere in Xcode das Paket „meta-wearables-dat-ios“ und spiele die App neu auf.")
        }
    }

    private static func fotoFehlerText(_ fehler: PhotoError) -> String {
        switch fehler {
        case .busy:
            "Die Brille ist gerade beschäftigt, zum Beispiel mit einer eigenen Aufnahme. Warte kurz."
        case .deviceHealthCritical:
            "Die Brille ist zu warm oder ihr Akku ist fast leer."
        case .deviceDisconnected:
            "Die Verbindung zur Brille ist während der Aufnahme abgebrochen."
        case .permissionDenied:
            "Die Kamera der Brille ist für diese App nicht freigegeben."
        case .serviceUnavailable:
            "Die Kamera der Brille ist gerade nicht verfügbar."
        case .notReady:
            "Die Kamera der Brille war noch nicht bereit."
        default:
            "Die Brille konnte kein Foto aufnehmen. (\(fehler.localizedDescription))"
        }
    }

    // MARK: - Testmodus (nur Debug)

    #if DEBUG
    func testmodusUmschalten(_ an: Bool) async {
        await brille.trennenUndWarten()
        do {
            if an {
                try testmodus.einschalten()
            } else {
                testmodus.ausschalten()
            }
        } catch {
            hinweisZeigen(Hinweis(titel: "Testmodus", text: error.localizedDescription))
        }
        brille.beobachtungStarten()
        await brille.verbinden()
    }
    #endif
}
