// Das App-Modell: Foto → Datei → Teilen-Fenster → Fotos-App, Meldungen, Sprache, Testmodus.
import Foundation
import SwiftUI
import UIKit
import Photos
import AVFoundation
import MWDATCore
import MWDATCamera
import TestHilfen

func gesagt() -> [String] { TestSprache.gesagt.aktuell }

/// Prüft, dass die Texte in dieser Reihenfolge gesagt wurden (andere dürfen dazwischen liegen).
func inReihenfolge(_ erwartet: [String], _ ist: [String]) -> Bool {
    var rest = erwartet[...]
    for satz in ist where satz == rest.first { rest.removeFirst() }
    return rest.isEmpty
}

/// Damit der Compiler meckert, wenn ein neuer Fehlerfall dazukommt, der hier fehlt.
func abgedeckt(_ f: BrillenFehler) -> Bool {
    switch f {
    case .sdkNichtBereit, .nichtVerknuepft, .verknuepfungFehlgeschlagen, .verknuepfungNichtErlaubt,
         .keinInternet, .metaAIFehlt, .nichtVerbunden, .brilleBeschaeftigt, .kameraNichtFreigegeben,
         .freigabeLaeuftNoch, .kameraStartetNicht, .foto, .aufnahmeAbgebrochen, .zeitueberschreitung,
         .zuWarm, .akkuLeer, .brillenUpdate, .brillenAppUpdate, .appZuAlt: true
    }
}

let modellTests: [Testfall] = [

    Testfall("M01 Foto: Datei, Vorschau, Teilen-Fenster, Fotos-App, Ansagen") {
        let m = await neuesModell()
        await m.fotoMachen()
        gleich(m.hinweis?.titel, nil, "keine Meldung")
        gleich(m.nimmtAuf, false, "Knöpfe wieder frei")
        guard let datei = m.letzteDatei else { pruefe(false, "keine Datei"); return }
        pruefe(datei.lastPathComponent.hasPrefix("Uebungsblatt_") && datei.pathExtension == "jpg", "Dateiname \(datei.lastPathComponent)")
        gleich(FileManager.default.contents(atPath: datei.path), TestKamera.shared.e.bilddaten, "Dateiinhalt")
        gleich(m.letztesFoto?.size, CGSize(width: 1200, height: 900), "Vorschau verkleinert")
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster geöffnet")
        let inhalte = (TestUI.praesentiert.first as? UIActivityViewController)?.testInhalte
        gleich(inhalte?.count, 1, "nur ein Inhalt")
        gleich(inhalte?.first as? URL, datei, "geteilt wird die Bilddatei")
        gleich(TestFotos.assets.map(\.datei), [datei.lastPathComponent], "in der Fotos-App gesichert")
        gleich(TestFotos.alben.count, 0, "kein Album (Schalter aus)")
        gleich(TestFotos.anfragen, [.addOnly], "einmal nach „Nur hinzufügen“ gefragt")
        pruefe(inReihenfolge(["Brille verbunden.", "Foto wird aufgenommen. Bitte kurz stillhalten.", "Foto ist da."], gesagt()), "Ansagen: \(gesagt())")
        gleich(TestSprache.falscheStimme.aktuell, 0, "deutsche Stimme")
        pruefe(await warteBis(1) { !TestSprache.audioAktiv.aktuell }, "Audio danach wieder freigegeben")
    },

    Testfall("M02 Fehler zeigt Meldung, „Nochmal versuchen“ klappt dann") {
        TestKamera.shared.e.ausloesen = .fehler(.busy)
        let m = await neuesModell()
        await m.fotoMachen()
        gleich(m.hinweis?.titel, "Foto fehlgeschlagen", "Titel")
        gleich(m.hinweis?.text, "Die Brille ist gerade beschäftigt, zum Beispiel mit einer eigenen Aufnahme. Warte kurz.", "Text")
        gleich(m.hinweis?.wiederholung, .foto, "Wiederholung")
        pruefe(gesagt().contains("Foto fehlgeschlagen"), "Titel vorgelesen")
        gleich(TestUI.praesentiert.count, 0, "kein Teilen-Fenster")
        TestKamera.shared.e.ausloesen = .normal
        m.nochmalVersuchen()
        pruefe(await warteBis { m.letzteDatei != nil && !m.nimmtAuf }, "zweiter Versuch fertig")
        gleich(m.hinweis?.titel, nil, "Meldung weg")
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster")
    },

    Testfall("M03 Album „Lernbrille“ wird einmal angelegt und gefüllt") {
        UserDefaults.standard.set(true, forKey: Einstellungen.album)
        TestFotos.setzeStatus(.addOnly, .authorized)
        TestFotos.setzeStatus(.readWrite, .authorized)
        let m = await neuesModell()
        await m.fotoMachen()
        await m.fotoMachen()
        gleich(m.hinweis?.titel, nil, "keine Meldung")
        gleich(TestFotos.alben.map(\.titel), ["Lernbrille"], "genau ein Album")
        gleich(TestFotos.alben.first?.inhalt.count, 2, "beide Fotos im Album")
        gleich(TestFotos.assets.count, 2, "beide Fotos gesichert")
        gleich(TestFotos.anfragen, [], "keine Nachfrage nötig")
    },

    Testfall("M04 Album-Schalter geht aus, wenn der volle Zugriff entzogen wurde") {
        UserDefaults.standard.set(true, forKey: Einstellungen.album)
        TestFotos.setzeStatus(.addOnly, .authorized)
        TestFotos.setzeStatus(.readWrite, .limited)
        let m = await neuesModell()
        await m.fotoMachen()
        gleich(UserDefaults.standard.bool(forKey: Einstellungen.album), false, "Schalter aus")
        gleich(m.hinweis?.titel, "Album ausgeschaltet", "Meldung")
        gleich(m.hinweis?.zusatz, .einstellungen, "Knopf Einstellungen")
        gleich(TestFotos.assets.count, 1, "Foto trotzdem gesichert")
        gleich(TestFotos.alben.count, 0, "kein Album")
    },

    Testfall("M05 Album einschalten: Zugriff nur auf ausgewählte / voll / abgelehnt") {
        let m = await neuesModell(verbinden: false)
        TestFotos.setzeAntwort(.readWrite, .limited)
        gleich(await m.albumErlauben(), false, "nur ausgewählte")
        pruefe(m.hinweis?.text.contains("ausgewählte Fotos") == true, "Text: \(m.hinweis?.text ?? "-")")
        TestFotos.setzeStatus(.readWrite, .denied)
        gleich(await m.albumErlauben(), false, "abgelehnt")
        pruefe(m.hinweis?.text.hasPrefix("Ohne vollen Zugriff") == true, "Text: \(m.hinweis?.text ?? "-")")
        TestFotos.setzeStatus(.readWrite, .notDetermined)
        TestFotos.setzeAntwort(.readWrite, .authorized)
        m.hinweisSchliessen()
        gleich(await m.albumErlauben(), true, "voll")
        gleich(m.hinweis?.titel, nil, "keine Meldung")
    },

    Testfall("M06 Keine Fotoberechtigung: Foto wird trotzdem geteilt") {
        TestFotos.setzeAntwort(.addOnly, .denied)
        let m = await neuesModell()
        await m.fotoMachen()
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster")
        gleich(TestFotos.assets.count, 0, "nicht gesichert")
        gleich(m.hinweis?.titel, "Keine Fotoberechtigung", "Meldung")
        gleich(m.hinweis?.zusatz, .einstellungen, "Knopf Einstellungen")
        m.zusatzAusfuehren()
        gleich(UIApplication.shared.testGeoeffnet.map(\.absoluteString), [UIApplication.openSettingsURLString], "Einstellungen geöffnet")
    },

    Testfall("M07 Speichern schlägt fehl, „Nochmal versuchen“ sichert nach und sperrt so lange die Knöpfe") {
        TestFotos.setzeSpeichernFehler(true)
        let m = await neuesModell()
        await m.fotoMachen()
        gleich(m.hinweis?.titel, "Speichern fehlgeschlagen", "Meldung")
        gleich(m.hinweis?.wiederholung, .speichern, "Wiederholung")
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster trotzdem")
        TestFotos.setzeSpeichernFehler(false)
        m.nochmalVersuchen()
        gleich(m.nimmtAuf, true, "Knöpfe gesperrt")
        pruefe(await warteBis { !m.nimmtAuf }, "fertig")
        gleich(TestFotos.assets.count, 1, "jetzt gesichert")
        gleich(m.hinweis?.titel, nil, "Meldung weg")
        gleich(TestKamera.shared.kameras.count, 1, "kein neues Foto")
    },

    Testfall("M08 Datei vom System gelöscht → Meldung beim Teilen") {
        let m = await neuesModell()
        await m.fotoMachen()
        try FileManager.default.removeItem(at: m.letzteDatei!)
        m.teilen()
        gleich(m.hinweis?.titel, "Foto nicht mehr da", "Meldung")
        gleich(m.letzteDatei, nil, "Datei vergessen")
        pruefe(m.letztesFoto == nil, "Vorschau weg")
        gleich(TestUI.praesentiert.count, 1, "kein zweites Teilen-Fenster")
    },

    Testfall("M09 Teilen-Fenster geht nicht auf → Meldung, Nochmal versuchen") {
        let m = await neuesModell()
        UIApplication.shared.connectedScenes = []
        await m.fotoMachen()
        gleich(m.hinweis?.titel, "Teilen nicht möglich", "Meldung")
        gleich(m.hinweis?.wiederholung, .teilen, "Wiederholung")
        TestUI.zuruecksetzen()
        m.nochmalVersuchen()
        gleich(TestUI.praesentiert.count, 1, "jetzt geöffnet")
    },

    Testfall("M10 Teilen-Fenster liegt schon offen → neues kommt obendrauf") {
        let m = await neuesModell()
        await m.fotoMachen()
        m.teilen()
        gleich(TestUI.praesentiert.count, 2, "zweites Fenster")
        pruefe(TestUI.praesentiert[0].presentedViewController === TestUI.praesentiert[1], "auf dem obersten Bildschirm geöffnet")
    },

    Testfall("M11 App geht während des Fotos in den Hintergrund") {
        TestKamera.shared.e.schrittDauer = 0.1
        let m = await neuesModell()
        let aufgabe = Task { await m.fotoMachen() }
        pruefe(await warteBis { m.brille.fotoSchritt == .aufnahme || m.brille.fotoSchritt == .uebertragung }, "Aufnahme läuft")
        m.appPhaseGeaendert(.background)
        gleich(TestSDK.shared.sitzungen[0].testStoppAufrufe, 0, "nicht getrennt, solange das Foto läuft")
        await aufgabe.value
        gleich(m.hinweis?.titel, nil, "Foto klappt")
        gleich(TestUI.praesentiert.count, 0, "Teilen-Fenster wartet")
        gleich(TestFotos.assets.count, 1, "gesichert")
        pruefe(await warteBis { m.brille.status == .getrennt }, "danach getrennt, Status \(m.brille.status)")
        m.appPhaseGeaendert(.active)
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster beim Zurückkommen")
        pruefe(await warteBis { m.brille.status == .verbunden }, "wieder verbunden")
        pruefe(!gesagt().contains("Verbindung zur Brille getrennt."), "keine Ansage „getrennt“ bei Absicht")
    },

    Testfall("M12 Doppeltipp und „Nochmal versuchen“ während einer Aufnahme werden ignoriert") {
        TestKamera.shared.e.ausloesen = .gestopptOhneDaten
        TestKamera.shared.e.schrittDauer = 0.5
        let m = await neuesModell()
        let a1 = Task { await m.fotoMachen() }
        let a2 = Task { await m.fotoMachen() }
        pruefe(await warteBis { m.brille.fotoSchritt == .aufnahme }, "Aufnahme läuft")
        TestSDK.shared.sitzungen[0].testFehler(.thermalCritical)
        pruefe(await warteBis { m.hinweis?.titel == "Brille zu warm" }, "Meldung während der Aufnahme")
        m.nochmalVersuchen()
        await a1.value
        await a2.value
        gleich(TestKamera.shared.kameras.count, 1, "nur eine Aufnahme")
        gleich(m.hinweis?.titel, "Foto fehlgeschlagen", "Meldung danach")
        gleich(m.hinweis?.text, "Die Brille hat die Aufnahme abgebrochen.", "Text danach")
    },

    Testfall("M13 Alle 19 Fehlermeldungen") {
        let m = await neuesModell(verbinden: false)
        typealias Z = (BrillenFehler, String, Wiederholung?, Zusatzknopf?)
        let tabelle: [Z] = [
            (.sdkNichtBereit("X"), "Meta-SDK nicht bereit", nil, nil),
            (.nichtVerknuepft, "Noch nicht mit Meta AI verknüpft", .verknuepfen, nil),
            (.verknuepfungFehlgeschlagen("Y"), "Verknüpfung fehlgeschlagen", .verknuepfen, nil),
            (.verknuepfungNichtErlaubt, "Verknüpfung abgelehnt", .verknuepfen, nil),
            (.keinInternet, "Keine Internetverbindung", .verknuepfen, nil),
            (.metaAIFehlt, "Meta AI fehlt", .verknuepfen, nil),
            (.nichtVerbunden, "Brille nicht verbunden", .foto, nil),
            (.brilleBeschaeftigt, "Brille ist beschäftigt", .foto, nil),
            (.kameraNichtFreigegeben, "Kamera der Brille nicht freigegeben", .foto, nil),
            (.freigabeLaeuftNoch, "Freigabe läuft noch", .foto, nil),
            (.kameraStartetNicht, "Foto fehlgeschlagen", .neuVerbindenUndFoto, nil),
            (.foto(.busy), "Foto fehlgeschlagen", .foto, nil),
            (.aufnahmeAbgebrochen, "Foto fehlgeschlagen", .foto, nil),
            (.zeitueberschreitung, "Foto fehlgeschlagen", .foto, nil),
            (.zuWarm, "Brille zu warm", .foto, nil),
            (.akkuLeer, "Akku der Brille fast leer", .foto, nil),
            (.brillenUpdate, "Update für die Brille nötig", nil, .brillenUpdate),
            (.brillenAppUpdate, "Update für die Brille nötig", nil, .brillenAppUpdate),
            (.appZuAlt, "App-Update nötig", nil, nil),
        ]
        gleich(tabelle.filter { abgedeckt($0.0) }.count, 19, "19 Fälle")
        for (fehler, titel, wiederholung, zusatz) in tabelle {
            m.hinweisSchliessen()
            TestSprache.zuruecksetzen()
            m.brille.beiEreignis?(.problem(fehler))
            gleich(m.hinweis?.titel, titel, "Titel für \(fehler)")
            gleich(m.hinweis?.wiederholung, wiederholung, "Wiederholung für \(fehler)")
            gleich(m.hinweis?.zusatz, zusatz, "Zusatzknopf für \(fehler)")
            pruefe((m.hinweis?.text.count ?? 0) > 0, "Text für \(fehler)")
            gleich(gesagt(), [titel], "vorgelesen für \(fehler)")
        }
        // Gleicher Titel direkt nochmal: nicht ein zweites Mal vorlesen.
        m.brille.beiEreignis?(.problem(.appZuAlt))
        gleich(gesagt(), ["App-Update nötig"], "nicht doppelt vorgelesen")
        m.hinweisSchliessen()
        m.brille.beiEreignis?(.problem(.sdkNichtBereit("Info.plist fehlt")))
        pruefe(m.hinweis?.text.hasPrefix("Info.plist fehlt\n") == true, "SDK-Text übernommen")
        m.brille.beiEreignis?(.problem(.verknuepfungFehlgeschlagen("Abbruch")))
        gleich(m.hinweis?.text, "Abbruch", "Verknüpfungstext übernommen")
    },

    Testfall("M14 Texte für die Fotofehler der Brille") {
        let m = await neuesModell(verbinden: false)
        let erwartet: [(PhotoError, String)] = [
            (.busy, "beschäftigt"), (.deviceHealthCritical, "zu warm"), (.deviceDisconnected, "abgebrochen"),
            (.permissionDenied, "nicht freigegeben"), (.serviceUnavailable, "nicht verfügbar"),
            (.notReady, "noch nicht bereit"), (.captureFailure(underlying: nil), "konnte kein Foto"),
            (.sessionSetupFailed(underlying: nil), "konnte kein Foto"),
        ]
        for (fehler, teil) in erwartet {
            m.brille.beiEreignis?(.problem(.foto(fehler)))
            pruefe(m.hinweis?.text.contains(teil) == true, "Text für \(fehler): \(m.hinweis?.text ?? "-")")
        }
    },

    Testfall("M15 Update-Knopf öffnet Meta AI, ohne Meta AI kommt eine Meldung") {
        let m = await neuesModell(verbinden: false)
        m.brille.beiEreignis?(.problem(.brillenUpdate))
        m.zusatzAusfuehren()
        pruefe(await warteBis { TestSDK.shared.protokollZeilen.contains { $0.hasSuffix("Meta AI öffnet: Firmware-Update") } }, "Firmware-Update geöffnet")
        m.brille.beiEreignis?(.problem(.brillenAppUpdate))
        m.zusatzAusfuehren()
        pruefe(await warteBis { TestSDK.shared.protokollZeilen.contains { $0.hasSuffix("Meta AI öffnet: Brillen-App-Update") } }, "Brillen-App-Update geöffnet")
        TestSDK.shared.e.navigationsFehler = .metaAINotInstalled
        m.zusatzAusfuehren()
        pruefe(await warteBis { m.hinweis?.titel == "Meta AI fehlt" }, "Meldung: \(m.hinweis?.titel ?? "-")")
    },

    Testfall("M16 Testmodus: einschalten, Testblatt fotografieren, klappen, Fehler, ausschalten") {
        TestSDK.shared.e.registrierung = .available
        TestSDK.shared.e.aktiveBrille = nil
        let m = await neuesModell(verbinden: false)
        gleich(m.brille.status, .nichtVerknuepft, "ohne Brille")
        await m.testmodusUmschalten(true)
        gleich(m.testmodus.aktiv, true, "aktiv")
        pruefe(await warteBis { m.brille.status == .verbunden }, "Testbrille verbunden, Status \(m.brille.status)")
        await m.fotoMachen()
        gleich(m.hinweis?.titel, nil, "keine Meldung")
        gleich(m.letztesFoto?.size.width, 1200, "Vorschau-Breite")
        let hoehe = m.letztesFoto?.size.height ?? 0
        pruefe(abs(hoehe - 1200 * 1754 / 1240) < 1, "Vorschau-Höhe \(hoehe) (A4-Testblatt)")
        gleich(TestUI.praesentiert.count, 1, "Teilen-Fenster")

        m.testmodus.klappen()
        pruefe(await warteBis { m.brille.status == .keineBrille }, "zugeklappt, Status \(m.brille.status)")
        pruefe(await warteBis(1) { gesagt().contains("Verbindung zur Brille getrennt.") }, "Ansage „getrennt“")
        m.testmodus.klappen()
        pruefe(await warteBis(4) { m.brille.status == .verbunden }, "aufgeklappt → verbunden, Status \(m.brille.status)")

        m.testmodus.naechstesFotoFehlschlagen()
        await m.fotoMachen()
        pruefe(m.hinweis?.text.contains("konnte kein Foto") == true, "simulierter Fehler: \(m.hinweis?.text ?? "-")")
        await m.fotoMachen()
        gleich(m.hinweis?.titel, nil, "danach klappt es wieder")

        m.testmodus.kameraErlauben(false)
        await m.fotoMachen()
        gleich(m.hinweis?.titel, "Kamera der Brille nicht freigegeben", "ohne Freigabe")
        m.testmodus.kameraErlauben(true)

        await m.testmodusUmschalten(false)
        gleich(m.testmodus.aktiv, false, "aus")
        pruefe(await warteBis { m.brille.status == .nichtVerknuepft }, "wieder ohne Brille, Status \(m.brille.status)")
    },

    Testfall("M17 Sprachausgabe aus: nichts wird gesagt") {
        let m = await neuesModell(verbinden: false)
        m.sprache.eingeschaltet = false
        pruefe(await warteBis { m.brille.status == .verbunden }, "verbunden")
        await m.fotoMachen()
        gleich(gesagt(), [], "stumm")
    },

    Testfall("M18 Letztes Foto ist nach einem Neustart wieder da") {
        let m = await neuesModell()
        await m.fotoMachen()
        let datei = m.letzteDatei
        let neu = await neuesModell(verbinden: false)
        gleich(neu.letzteDatei, datei, "gleiche Datei")
        gleich(neu.letztesFoto?.size, CGSize(width: 1200, height: 900), "Vorschau")
    },

    Testfall("M19 Neu verbinden ohne Verknüpfung startet die Verknüpfung") {
        TestSDK.shared.e.registrierung = .available
        let m = await neuesModell(verbinden: false)
        m.neuVerbinden()
        pruefe(await warteBis { m.brille.status == .verbunden }, "verknüpft und verbunden, Status \(m.brille.status)")
        pruefe(TestSDK.shared.protokollZeilen.contains { $0.hasSuffix("Meta AI öffnet sich zum Verknüpfen") }, "Meta AI geöffnet")
    },

    Testfall("M20 Link von Meta AI: nur Meta-Links gehen ans SDK") {
        let m = await neuesModell(verbinden: false)
        m.linkVonMetaAI(URL(string: "lernbrille://irgendwas")!)
        m.linkVonMetaAI(URL(string: "lernbrille://callback?metaWearablesAction=register&x=1")!)
        pruefe(await warteBis { TestSDK.shared.protokollZeilen.contains { $0.contains("handleUrl") } }, "Meta-Link verarbeitet")
        await schlafe(0.2)
        gleich(TestSDK.shared.protokollZeilen.filter { $0.contains("handleUrl") }.count, 1, "nur einmal")
    },

    Testfall("M21 Meta-SDK startet nicht: Meldung, Foto und Neu verbinden sagen Bescheid") {
        let m = LernbrilleModell(sdkStartFehler: "Info.plist unvollständig")
        Lauf.modelle.append(m)
        gleich(m.brille.status, .sdkFehler, "Status")
        gleich(m.hinweis?.titel, "Meta-SDK nicht bereit", "Meldung beim Start")
        m.appPhaseGeaendert(.active)
        m.hinweisSchliessen()
        await m.fotoMachen()
        gleich(m.hinweis?.titel, "Meta-SDK nicht bereit", "Meldung beim Foto")
        m.hinweisSchliessen()
        m.neuVerbinden()
        gleich(m.hinweis?.titel, "Meta-SDK nicht bereit", "Meldung bei Neu verbinden")
        gleich(TestSDK.shared.sitzungen.count, 0, "keine Sitzung")
    },
]
