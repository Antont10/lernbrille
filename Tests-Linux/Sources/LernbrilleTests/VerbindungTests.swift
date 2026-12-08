// Verknüpfen, Verbinden, Trennen, Neu verbinden.
import Foundation
import MWDATCore

let verbindungsTests: [Testfall] = [

    Testfall("V01 Verknüpfen mit Meta AI, danach verbindet die App von selbst") {
        TestSDK.shared.e.registrierung = .available
        let (b, l) = neueBrille()
        gleich(b.status, .nichtVerknuepft, "Status vor dem Verknüpfen")
        await b.verbinden()  // wie beim App-Start: noch nicht verknüpft → passiert nichts
        gleich(TestSDK.shared.sitzungen.count, 0, "Sitzungen vor dem Verknüpfen")
        try await b.verknuepfen()
        gleich(b.status, .verknuepfungLaeuft, "Status, während Meta AI offen ist")
        pruefe(await warteBis { b.status == .verbunden }, "nach dem Verknüpfen verbunden, Status \(b.status)")
        gleich(l.liste, ["verbunden"], "Ereignisse")
        gleich(b.brillenName, "Ray-Ban Meta", "Brillenname")
    },

    Testfall("V02 Verbinden: genau eine Sitzung, auch bei doppeltem Aufruf") {
        let (b, l) = neueBrille()
        gleich(b.status, .getrennt, "Status vor dem Verbinden")
        let a1 = Task { await b.verbinden() }
        let a2 = Task { await b.verbinden() }
        await a1.value
        await a2.value
        pruefe([.verbindet, .verbunden].contains(b.status), "Status direkt nach verbinden(): \(b.status)")
        pruefe(await warteBis { b.status == .verbunden }, "verbunden")
        await b.verbinden()
        gleich(TestSDK.shared.sitzungen.count, 1, "Anzahl Sitzungen")
        gleich(l.liste, ["verbunden"], "Ereignisse")
    },

    Testfall("V03 Neu verbinden (SDK stoppt sofort)") {
        let (b, l) = await verbundeneBrille()
        await b.neuVerbinden()
        pruefe(await warteBis { b.status == .verbunden && TestSDK.shared.sitzungen.count == 2 }, "zweite Sitzung läuft, Status \(b.status)")
        let s = TestSDK.shared.sitzungen
        gleich(s.first?.state, .stopped, "alte Sitzung")
        gleich(s.last?.state, .started, "neue Sitzung")
        gleich(l.anzahl("getrennt"), 0, "keine Ansage „getrennt“ bei Absicht")
        gleich(l.anzahl("verbunden"), 2, "Ansage „verbunden“")
    },

    Testfall("V04 Neu verbinden, wenn das SDK „gestoppt“ erst spät meldet") {
        TestSDK.shared.e.stopp = .verzoegert(0.4)
        let (b, l) = await verbundeneBrille()
        await b.neuVerbinden()
        pruefe(await warteBis(3) { b.status == .verbunden && TestSDK.shared.sitzungen.count == 2 }, "zweite Sitzung läuft, Status \(b.status), Sitzungen \(TestSDK.shared.sitzungen.count)")
        gleich(TestSDK.shared.sitzungen.first?.state, .stopped, "alte Sitzung")
        gleich(l.anzahl("getrennt"), 0, "keine Ansage „getrennt“")
        pruefe(!TestSDK.shared.protokollZeilen.contains { $0.contains("createSession abgelehnt") }, "keine neue Sitzung, bevor die alte zu ist")
    },

    Testfall("V05 Nach dem Trennen verbindet die App nicht von selbst") {
        let (b, l) = await verbundeneBrille()
        b.trennen()
        pruefe(await warteBis { b.status == .getrennt }, "getrennt, Status \(b.status)")
        TestSDK.shared.setzeBrille(nil)
        TestSDK.shared.setzeBrille("brille-1")  // Brille kurz weg und wieder da
        await schlafe(0.5)
        gleich(TestSDK.shared.sitzungen.count, 1, "keine neue Sitzung")
        gleich(b.status, .getrennt, "Status")
        gleich(l.liste, ["verbunden"], "keine Ansage „getrennt“ bei Absicht")
    },

    Testfall("V06 Schnell zurück in die App, während das SDK noch stoppt") {
        TestSDK.shared.e.stopp = .verzoegert(0.4)
        let (b, _) = await verbundeneBrille()
        b.trennen()           // App geht in den Hintergrund
        await b.verbinden()   // … und ist sofort wieder vorne
        pruefe(await warteBis(3) { b.status == .verbunden && TestSDK.shared.sitzungen.count == 2 }, "wieder verbunden, Status \(b.status), Sitzungen \(TestSDK.shared.sitzungen.count)")
        await schlafe(0.3)
        gleich(b.status, .verbunden, "bleibt verbunden")
    },

    Testfall("V07 Brille zuklappen und wieder aufklappen") {
        let (b, l) = await verbundeneBrille()
        TestSDK.shared.brilleBeendetSitzung()
        TestSDK.shared.setzeBrille(nil)
        pruefe(await warteBis { b.status == .keineBrille }, "keine Brille, Status \(b.status)")
        await schlafe(0.2)
        TestSDK.shared.setzeBrille("brille-1")
        pruefe(await warteBis { b.status == .verbunden }, "von selbst wieder verbunden, Status \(b.status)")
        gleich(l.liste, ["verbunden", "getrennt", "verbunden"], "Ereignisse")
    },

    Testfall("V08 Sitzungsfehler: nur wichtige werden gemeldet") {
        let (b, l) = await verbundeneBrille()
        let s = TestSDK.shared.sitzungen[0]
        s.testFehler(.capabilityNotFound)
        s.testFehler(.thermalCritical)
        s.testFehler(.batteryCritical)
        s.testFehler(.datAppOnTheGlassesUpdateRequired)
        pruefe(await warteBis { l.liste.count == 4 }, "drei Meldungen, Ereignisse \(l.liste)")
        gleich(l.liste, ["verbunden", "problem:zuWarm", "problem:akkuLeer", "problem:brillenAppUpdate"], "Ereignisse")
        _ = b
    },

    Testfall("V09a Update-Hinweis: Brille kommt nach dem Start dazu, nur einmal melden") {
        TestSDK.shared.e.aktiveBrille = nil
        TestSDK.shared.e.kompatibilitaet = .deviceUpdateRequired
        let (_, l) = neueBrille()
        TestSDK.shared.setzeBrille("brille-1")
        pruefe(await warteBis { l.liste.contains("problem:brillenUpdate") }, "Update gemeldet, Ereignisse \(l.liste)")
        TestSDK.shared.setzeBrille(nil)
        TestSDK.shared.setzeBrille("brille-1")
        await schlafe(0.3)
        gleich(l.anzahl("problem:brillenUpdate"), 1, "nur einmal gemeldet")
    },

    Testfall("V09b Update-Hinweis: Brille ist schon beim App-Start da") {
        TestSDK.shared.e.kompatibilitaet = .sdkUpdateRequired
        let (_, l) = neueBrille()
        pruefe(await warteBis(1) { l.liste.contains("problem:appZuAlt") }, "„App zu alt“ gemeldet, Ereignisse \(l.liste)")
    },

    Testfall("V10 Sitzung lässt sich nicht erzeugen oder starten, danach klappt es") {
        TestSDK.shared.e.sitzungErzeugenFehler = .unexpectedError(description: "test")
        let (b, l) = neueBrille()
        await b.verbinden()
        gleich(b.status, .getrennt, "Status nach Fehler beim Erzeugen")
        TestSDK.shared.e.sitzungErzeugenFehler = nil
        TestSDK.shared.e.startFehler = .thermalCritical
        await b.verbinden()
        pruefe(await warteBis { l.liste.contains("problem:zuWarm") }, "„zu warm“ gemeldet, Ereignisse \(l.liste)")
        gleich(b.status, .getrennt, "Status nach Startfehler")
        TestSDK.shared.e.startFehler = nil
        await schlafe(0.2)  // die abgelehnte Sitzung wird zu
        await b.verbinden()
        pruefe(await warteBis { b.status == .verbunden }, "jetzt verbunden, Status \(b.status)")
    },

    Testfall("V11 Pausierte Sitzung wird beim Verbinden fortgesetzt") {
        TestSDK.shared.e.start = .pausiertNachStart
        TestSDK.shared.e.fortsetzenKlappt = false
        let (b, _) = neueBrille()
        await b.verbinden()
        pruefe(await warteBis { b.status == .pausiert }, "pausiert, Status \(b.status)")
        TestSDK.shared.e.fortsetzenKlappt = true
        await b.verbinden()
        pruefe(await warteBis { b.status == .verbunden }, "fortgesetzt, Status \(b.status)")
        gleich(TestSDK.shared.sitzungen.count, 1, "dieselbe Sitzung")
    },
]
