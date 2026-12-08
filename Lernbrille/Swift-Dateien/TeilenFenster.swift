//
//  TeilenFenster.swift
//  Lernbrille
//
//  Öffnet das iOS-Teilen-Fenster (UIActivityViewController) mit dem Foto
//  und verwaltet die Bilddateien, die geteilt werden.
//

import Foundation
import UIKit

@MainActor
enum TeilenFenster {
    /// Zeigt das Teilen-Fenster mit der Bilddatei. Gibt false zurück, wenn es nicht ging.
    @discardableResult
    static func zeigen(_ datei: URL) -> Bool {
        guard let oben = obersterBildschirm() else { return false }
        // Nur die Bilddatei teilen, ohne Text: So erscheinen alle Apps,
        // die Bilder annehmen – z. B. Claude, Nachrichten oder „Bild sichern“.
        let teilen = UIActivityViewController(activityItems: [datei], applicationActivities: nil)
        if let popover = teilen.popoverPresentationController {  // nur auf dem iPad nötig
            popover.sourceView = oben.view
            popover.sourceRect = CGRect(x: oben.view.bounds.midX, y: oben.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        oben.present(teilen, animated: true)
        return true
    }

    /// Findet den Bildschirm, der gerade ganz oben liegt.
    private static func obersterBildschirm() -> UIViewController? {
        let szenen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let szene = szenen.first { $0.activationState == .foregroundActive } ?? szenen.first
        let fenster = szene?.windows.first { $0.isKeyWindow } ?? szene?.windows.first
        var oben = fenster?.rootViewController
        while let darueber = oben?.presentedViewController, !darueber.isBeingDismissed {
            oben = darueber
        }
        return oben
    }
}

/// Ordner für die Bilddateien („Uebungsblatt_Datum_Uhrzeit.jpg“).
/// Dateien, die älter als 7 Tage sind, werden automatisch gelöscht.
nonisolated enum TeilenOrdner {
    static var ordner: URL {
        URL.cachesDirectory.appending(path: "Teilen", directoryHint: .isDirectory)
    }

    /// Legt die JPEG-Daten als Datei ab und gibt ihre Adresse zurück.
    static func ablegen(_ jpeg: Data) throws -> URL {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        aufraeumen()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let datei = ordner.appending(path: "Uebungsblatt_\(format.string(from: Date())).jpg")
        try jpeg.write(to: datei, options: .atomic)
        return datei
    }

    /// Die zuletzt abgelegte Datei (für die Vorschau nach einem Neustart).
    static func neuesteDatei() -> URL? {
        dateien().max { $0.datum < $1.datum }?.url
    }

    private static func aufraeumen() {
        let grenze = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        for eintrag in dateien() where eintrag.datum < grenze {
            try? FileManager.default.removeItem(at: eintrag.url)
        }
    }

    private static func dateien() -> [(url: URL, datum: Date)] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: ordner, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "jpg" }.map { url in
            let datum = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return (url: url, datum: datum)
        }
    }
}
