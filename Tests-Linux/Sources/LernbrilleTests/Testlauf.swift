// Kleines Testgerüst (ohne XCTest): Testfälle, Prüfungen, Warten, Zurücksetzen der Nachbauten.
import Foundation
import MWDATCore
import MWDATCamera
import MWDATMockDevice
import UIKit
import Photos
import AVFoundation
import SwiftUI
import TestHilfen

struct Testfall {
    let name: String
    let lauf: @MainActor () async throws -> Void
    init(_ name: String, _ lauf: @escaping @MainActor () async throws -> Void) {
        self.name = name
        self.lauf = lauf
    }
}

enum Lauf {
    static var fehler: [String] = []
    static var brillen: [BrillenVerbindung] = []
    static var modelle: [LernbrilleModell] = []
}

func pruefe(_ bedingung: Bool, _ text: @autoclosure () -> String, zeile: UInt = #line, datei: StaticString = #fileID) {
    if !bedingung { Lauf.fehler.append("\(datei):\(zeile)  \(text())") }
}

func gleich<T: Equatable>(_ ist: T, _ soll: T, _ text: String, zeile: UInt = #line, datei: StaticString = #fileID) {
    if ist != soll { Lauf.fehler.append("\(datei):\(zeile)  \(text): ist \(ist), soll \(soll)") }
}

/// Wartet, bis die Bedingung stimmt (höchstens `sekunden`).
@discardableResult
func warteBis(_ sekunden: Double = 5, _ bedingung: () -> Bool) async -> Bool {
    let ende = Date.now.addingTimeInterval(sekunden)
    while !bedingung() {
        if Date.now > ende { return false }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return true
}

func schlafe(_ sekunden: Double) async {
    try? await Task.sleep(for: .milliseconds(Int(sekunden * 1000)))
}

/// Alles auf Anfang: Nachbauten, gespeicherte Schalter, abgelegte Dateien.
func allesZuruecksetzen() {
    for b in Lauf.brillen { b.trennen() }
    for m in Lauf.modelle { m.brille.trennen() }
    Lauf.brillen = []
    Lauf.modelle = []
    if MockDeviceKit.shared.isEnabled { MockDeviceKit.shared.disable() }
    TestSDK.shared.zuruecksetzen()
    TestKamera.shared.zuruecksetzen()
    TestFotos.zuruecksetzen()
    TestSprache.zuruecksetzen()
    TestUI.zuruecksetzen()
    UserDefaults.standard.removeObject(forKey: Einstellungen.album)
    UserDefaults.standard.removeObject(forKey: Einstellungen.sprachausgabe)
    try? FileManager.default.removeItem(at: TeilenOrdner.ordner)
    try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "Testblatt.jpg"))
}

// MARK: - Hilfen für die Brille

final class EreignisListe {
    var liste: [String] = []
    func anzahl(_ name: String) -> Int { liste.filter { $0 == name }.count }
}

func kurz(_ e: BrillenEreignis) -> String {
    switch e {
    case .verbunden: "verbunden"
    case .getrennt: "getrennt"
    case .fotoWirdAusgeloest: "auslösen"
    case .problem(let f): "problem:\(f)"
    }
}

func neueBrille() -> (BrillenVerbindung, EreignisListe) {
    let b = BrillenVerbindung(sdkStartFehler: nil)
    let l = EreignisListe()
    b.beiEreignis = { l.liste.append(kurz($0)) }
    b.beobachtungStarten()
    Lauf.brillen.append(b)
    return (b, l)
}

func verbundeneBrille(zeile: UInt = #line) async -> (BrillenVerbindung, EreignisListe) {
    let (b, l) = neueBrille()
    await b.verbinden()
    let ok = await warteBis { b.status == .verbunden }
    pruefe(ok, "Brille sollte verbunden sein, Status \(b.status)", zeile: zeile)
    return (b, l)
}

func neuesModell(verbinden: Bool = true, zeile: UInt = #line) async -> LernbrilleModell {
    let m = LernbrilleModell(sdkStartFehler: nil)
    Lauf.modelle.append(m)
    m.appPhaseGeaendert(.active)
    if verbinden {
        let ok = await warteBis { m.brille.status == .verbunden }
        pruefe(ok, "Modell sollte verbunden sein, Status \(m.brille.status)", zeile: zeile)
    }
    return m
}

func name(_ ergebnis: Result<Data, Error>) -> String {
    switch ergebnis {
    case .success: "Erfolg"
    case .failure(let f): String(describing: f)
    }
}

/// Nimmt ein Foto auf und misst die Dauer.
func foto(_ b: BrillenVerbindung) async -> (ergebnis: Result<Data, Error>, sekunden: Double) {
    let start = Date.now
    let ergebnis: Result<Data, Error>
    do { ergebnis = .success(try await b.fotoAufnehmen()) } catch { ergebnis = .failure(error) }
    return (ergebnis, Date.now.timeIntervalSince(start))
}

/// Schreibt mit, welche Foto-Schritte und Übertragungsanteile die Oberfläche zu sehen bekäme.
final class Aufzeichnung {
    var schritte: [FotoSchritt] = []
    var anteile: [Double] = []
    var aufgabe: Task<Void, Never>?
    init(_ b: BrillenVerbindung) {
        aufgabe = Task { [unowned self] in
            while !Task.isCancelled {
                if let s = b.fotoSchritt, schritte.last != s { schritte.append(s) }
                if let u = b.uebertragung, anteile.last != u { anteile.append(u) }
                try? await Task.sleep(for: .milliseconds(1))
            }
        }
    }
    func stop() { aufgabe?.cancel() }
}

// MARK: - Ablauf

func allesTesten(_ faelle: [Testfall], filter: String?) async -> Int32 {
    var bestanden = 0, durchgefallen: [String] = []
    let gesamt = Date.now
    for fall in faelle where filter.map({ fall.name.hasPrefix($0) }) ?? true {
        allesZuruecksetzen()
        Lauf.fehler = []
        let start = Date.now
        do { try await fall.lauf() } catch { Lauf.fehler.append("geworfen: \(error)") }
        let dauer = String(format: "%.1f s", Date.now.timeIntervalSince(start))
        if Lauf.fehler.isEmpty {
            bestanden += 1
            print("✅ \(fall.name)  (\(dauer))")
        } else {
            durchgefallen.append(fall.name)
            print("❌ \(fall.name)  (\(dauer))")
            for f in Lauf.fehler { print("     • \(f)") }
            print("     Protokoll der Nachbauten (Ende):")
            for zeile in TestSDK.shared.protokollZeilen.suffix(25) { print("       \(zeile)") }
        }
    }
    allesZuruecksetzen()
    print(String(format: "\n%d bestanden, %d durchgefallen (%.0f s)", bestanden, durchgefallen.count, Date.now.timeIntervalSince(gesamt)))
    for n in durchgefallen { print("   ❌ \(n)") }
    return durchgefallen.isEmpty ? 0 : 1
}
