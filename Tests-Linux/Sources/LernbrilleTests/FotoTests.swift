// Einzelfoto-Aufnahme in BrillenVerbindung.
import Foundation
import MWDATCore
import MWDATCamera
import TestHilfen

let fotoTests: [Testfall] = [

    Testfall("F01 Foto klappt: Schritte, Fortschritt, Einstellungen, Aufräumen") {
        let (b, l) = await verbundeneBrille()
        let aufzeichnung = Aufzeichnung(b)
        let (ergebnis, _) = await foto(b)
        aufzeichnung.stop()
        gleich(try? ergebnis.get(), TestKamera.shared.e.bilddaten, "Bilddaten")
        let reihenfolge: [FotoSchritt] = [.verbinden, .freigabe, .kameraStart, .aufnahme, .uebertragung]
        let positionen = aufzeichnung.schritte.compactMap { reihenfolge.firstIndex(of: $0) }
        gleich(positionen, positionen.sorted(), "Schritte in der richtigen Reihenfolge \(aufzeichnung.schritte)")
        for s in [FotoSchritt.kameraStart, .aufnahme, .uebertragung] {
            pruefe(aufzeichnung.schritte.contains(s), "Schritt \(s) angezeigt, gesehen: \(aufzeichnung.schritte)")
        }
        let anteile = aufzeichnung.anteile
        pruefe(anteile.count == 4 && anteile == anteile.sorted() && anteile.last == 1.0, "Übertragungsanteile steigen bis 1.0: \(anteile)")
        gleich(b.fotoSchritt, nil, "Schritt danach")
        gleich(b.uebertragung, nil, "Übertragung danach")
        gleich(l.liste, ["verbunden", "auslösen"], "Ereignisse")
        let kamera = TestKamera.shared.kameras.first
        gleich(kamera?.photo.testEinstellung?.0, .large, "Auflösung")
        gleich(kamera?.photo.testEinstellung?.1, .high, "Qualität")
        gleich(kamera?.photo.testAusloeseAufrufe, 1, "einmal ausgelöst")
        pruefe(await warteBis(2) { kamera?.state == .stopped && kamera?.photo.testZuhoerer == 0 }, "Kamera aus und Zuhörer abgemeldet: \(String(describing: kamera?.state)), \(kamera?.photo.testZuhoerer ?? -1)")
        gleich(kamera?.photo.testZustand, .stopped, "Fotofunktion aus")
        gleich(b.status, .verbunden, "Verbindung bleibt")
    },

    Testfall("F02 Zwei Fotos direkt hintereinander") {
        let (b, _) = await verbundeneBrille()
        let erstes = await foto(b)
        let zweites = await foto(b)
        gleich(name(erstes.ergebnis), "Erfolg", "erstes Foto")
        gleich(name(zweites.ergebnis), "Erfolg", "zweites Foto")
        gleich(TestKamera.shared.kameras.count, 2, "zwei frische Kameras")
        let zeilen = TestSDK.shared.protokollZeilen
        let ausIndex = zeilen.firstIndex { $0.hasSuffix("Kamera 1: stopped") }
        let neuIndex = zeilen.firstIndex { $0.hasSuffix("Kamera 2 angehängt") }
        pruefe(ausIndex != nil && neuIndex != nil && ausIndex! < neuIndex!, "Kamera 2 erst nach dem Ende von Kamera 1")
    },

    Testfall("F03 Fotofunktion geht kurz vor den Daten aus → Bild kommt trotzdem an") {
        TestKamera.shared.e.ausloesen = .gestopptKurzVorDenDaten(0.3)
        let (b, _) = await verbundeneBrille()
        gleich(name(await foto(b).ergebnis), "Erfolg", "Ergebnis")
    },

    Testfall("F04 Brille meldet „beschäftigt“") {
        TestKamera.shared.e.ausloesen = .fehler(.busy)
        let (b, _) = await verbundeneBrille()
        let n = name(await foto(b).ergebnis)
        pruefe(n.hasPrefix("foto(") && n.contains("busy"), "Fehler: \(n)")
    },

    Testfall("F05 Kamera wird nicht bereit → nach 15 s „kameraStartetNicht“") {
        TestKamera.shared.e.fotoStart = .haengt
        let (b, _) = await verbundeneBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "kameraStartetNicht", "Fehler")
        pruefe(sekunden > 14.9 && sekunden < 16.5, "Dauer \(sekunden) s")
        pruefe(await warteBis(2) { TestKamera.shared.kameras.first?.state == .stopped }, "Kamera wieder aus")
        TestKamera.shared.e.fotoStart = .normal
        gleich(name(await foto(b).ergebnis), "Erfolg", "nächster Versuch")
    },

    Testfall("F06 Fotofunktion geht aus, ohne Bild → nach 2 s „aufnahmeAbgebrochen“") {
        TestKamera.shared.e.ausloesen = .gestopptOhneDaten
        let (b, _) = await verbundeneBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "aufnahmeAbgebrochen", "Fehler")
        pruefe(sekunden > 1.9 && sekunden < 3.0, "Dauer \(sekunden) s")
    },

    Testfall("F07a Verbindung bricht während der Übertragung ab") {
        TestKamera.shared.e.ausloesen = .keineAntwort
        let (b, l) = await verbundeneBrille()
        let aufgabe = Task { await foto(b) }
        pruefe(await warteBis { b.fotoSchritt == .aufnahme }, "Aufnahme läuft")
        TestSDK.shared.brilleBeendetSitzung()
        let (ergebnis, sekunden) = await aufgabe.value
        gleich(name(ergebnis), "nichtVerbunden", "Fehler")
        pruefe(sekunden < 3, "sofort abgebrochen (\(sekunden) s)")
        gleich(l.anzahl("getrennt"), 1, "Ansage „getrennt“")
    },

    Testfall("F07b Akku leer während der Übertragung → passender Fehler") {
        TestKamera.shared.e.ausloesen = .keineAntwort
        let (b, _) = await verbundeneBrille()
        let aufgabe = Task { await foto(b) }
        pruefe(await warteBis { b.fotoSchritt == .aufnahme }, "Aufnahme läuft")
        TestSDK.shared.sitzungen[0].testFehler(.batteryCritical)
        await schlafe(0.1)
        TestSDK.shared.brilleBeendetSitzung()
        gleich(name(await aufgabe.value.ergebnis), "akkuLeer", "Fehler")
    },

    Testfall("F08 Kamera-Freigabe: abgelehnt, dann erteilt, dann Anfrage noch offen") {
        TestSDK.shared.e.freigabe = .denied
        TestSDK.shared.e.freigabeAntwort = .denied
        let (b, _) = await verbundeneBrille()
        gleich(name(await foto(b).ergebnis), "kameraNichtFreigegeben", "abgelehnt")
        gleich(TestKamera.shared.kameras.count, 0, "ohne Freigabe keine Kamera")
        TestSDK.shared.e.freigabeAntwort = .granted
        gleich(name(await foto(b).ergebnis), "Erfolg", "nach Freigabe")
        TestSDK.shared.e.freigabeFehler = .requestInProgress
        gleich(name(await foto(b).ergebnis), "freigabeLaeuftNoch", "Anfrage offen")
        TestSDK.shared.e.freigabeFehler = .metaAINotInstalled
        gleich(name(await foto(b).ergebnis), "metaAIFehlt", "Meta AI fehlt")
        TestSDK.shared.e.freigabeFehler = .noDeviceWithConnection
        gleich(name(await foto(b).ergebnis), "nichtVerbunden", "keine Brille")
    },

    Testfall("F09 Nicht verknüpft → sofort „nichtVerknuepft“") {
        TestSDK.shared.e.registrierung = .available
        let (b, _) = neueBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "nichtVerknuepft", "Fehler")
        pruefe(sekunden < 0.5, "sofort (\(sekunden) s)")
    },

    Testfall("F10 Keine Brille: wartet 5 s; kommt sie in der Zeit, klappt das Foto") {
        TestSDK.shared.e.aktiveBrille = nil
        let (b, _) = neueBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "nichtVerbunden", "Fehler")
        pruefe(sekunden > 4.9 && sekunden < 6, "Dauer \(sekunden) s")
        testNach(1) { TestSDK.shared.setzeBrille("brille-1") }
        gleich(name(await foto(b).ergebnis), "Erfolg", "Brille kommt nach 1 s")
    },

    Testfall("F11 Sitzung hängt beim Start → nach 15 s Fehler, nächster Versuch klappt") {
        TestSDK.shared.e.start = .haengtBeimStarten
        let (b, _) = neueBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "nichtVerbunden", "Fehler")
        pruefe(sekunden > 14.9 && sekunden < 16.5, "Dauer \(sekunden) s")
        TestSDK.shared.e.start = .normal
        gleich(name(await foto(b).ergebnis), "Erfolg", "nächster Versuch")
        gleich(TestSDK.shared.sitzungen.count, 2, "frische Sitzung")
    },

    Testfall("F12 Brille pausiert (z. B. von Meta AI belegt) → nach 15 s „brilleBeschaeftigt“") {
        TestSDK.shared.e.start = .pausiertNachStart
        TestSDK.shared.e.fortsetzenKlappt = false
        let (b, _) = neueBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "brilleBeschaeftigt", "Fehler")
        pruefe(sekunden > 14.9 && sekunden < 16.5, "Dauer \(sekunden) s")
    },

    Testfall("F13 Bild kommt nie an → nach 60 s „zeitueberschreitung“") {
        TestKamera.shared.e.ausloesen = .keineAntwort
        let (b, _) = await verbundeneBrille()
        let (ergebnis, sekunden) = await foto(b)
        gleich(name(ergebnis), "zeitueberschreitung", "Fehler")
        pruefe(sekunden > 59.9 && sekunden < 61.5, "Dauer \(sekunden) s")
    },

    Testfall("F14 Kamera lässt sich nicht anhängen") {
        let (b, _) = await verbundeneBrille()
        TestKamera.shared.e.anhaengenFehler = .thermalEmergency
        gleich(name(await foto(b).ergebnis), "zuWarm", "zu warm")
        TestKamera.shared.e.anhaengenFehler = .capabilityAlreadyActive
        gleich(name(await foto(b).ergebnis), "kameraStartetNicht", "schon belegt")
        TestKamera.shared.e.anhaengenFehler = nil
        TestKamera.shared.e.anhaengenLiefertNil = true
        gleich(name(await foto(b).ergebnis), "kameraStartetNicht", "keine Kamera")
        TestKamera.shared.e.anhaengenLiefertNil = false
        gleich(name(await foto(b).ergebnis), "Erfolg", "danach")
    },

    Testfall("F15 Foto, während die alte Sitzung noch stoppt (SDK meldet spät)") {
        TestSDK.shared.e.stopp = .verzoegert(0.4)
        let (b, _) = await verbundeneBrille()
        b.trennen()
        let (ergebnis, _) = await foto(b)
        gleich(name(ergebnis), "Erfolg", "Foto")
        gleich(TestSDK.shared.sitzungen.count, 2, "Foto über die neue Sitzung")
        gleich(TestKamera.shared.kameras.first.map { $0.testNummer }, 1, "eine Kamera")
    },
]
