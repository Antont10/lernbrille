//
//  Testmodus.swift
//  Lernbrille
//
//  Nur in Debug-Builds: eine simulierte Ray-Ban-Meta-Brille aus dem
//  MockDeviceKit des Meta-SDK. So testest du alles ohne echte Brille,
//  sogar im Simulator. Die simulierte Brille „fotografiert“ ein Test-Übungsblatt.
//

#if DEBUG
import Foundation
import UIKit
import Observation
import MWDATCore
import MWDATMockDevice

@Observable
@MainActor
final class Testmodus {
    private(set) var aktiv = false
    private(set) var zugeklappt = false
    private(set) var kameraErlaubt = true

    @ObservationIgnored private var brille: (any MockGlasses)?

    /// Simulierte Brille koppeln, einschalten, aufklappen und aufsetzen.
    func einschalten() throws {
        guard !aktiv else { return }
        let kit = MockDeviceKit.shared
        if !kit.isEnabled {
            kit.enable()  // startet „verknüpft“, Kamera-Freigabe erteilt
        }
        let testbild = try Testblatt.datei()
        let neueBrille = try kit.pairGlasses(model: .rayBanMeta)
        neueBrille.powerOn()
        neueBrille.unfold()
        neueBrille.don()
        neueBrille.services.cameraCapture.setCapturedPhoto(fileURL: testbild)
        brille = neueBrille
        aktiv = true
        zugeklappt = false
        kameraErlauben(true)
    }

    /// Simulierte Brille entfernen und Testmodus beenden.
    func ausschalten() {
        if let brille {
            MockDeviceKit.shared.unpairDevice(brille)
        }
        MockDeviceKit.shared.disable()
        brille = nil
        aktiv = false
        zugeklappt = false
    }

    /// Zuklappen trennt die Verbindung, aufklappen macht die Brille wieder verfügbar.
    func klappen() {
        guard let brille else { return }
        if zugeklappt {
            brille.unfold()
        } else {
            brille.fold()
        }
        zugeklappt.toggle()
    }

    /// Das nächste Foto schlägt einmal fehl.
    func naechstesFotoFehlschlagen() {
        brille?.services.cameraCapture.simulateCaptureFailure()
    }

    /// Simuliert die Kamera-Freigabe, die du sonst in Meta AI erteilst.
    func kameraErlauben(_ erlaubt: Bool) {
        let status: PermissionStatus = erlaubt ? .granted : .denied
        MockDeviceKit.shared.permissions.set(.camera, status)
        MockDeviceKit.shared.permissions.setRequestResult(.camera, result: status)
        kameraErlaubt = erlaubt
    }
}

/// Zeichnet ein Test-Übungsblatt und speichert es als JPEG.
@MainActor
enum Testblatt {
    static func datei() throws -> URL {
        let datei = URL.cachesDirectory.appending(path: "Testblatt.jpg")
        let groesse = CGSize(width: 1240, height: 1754)  // A4 bei 150 dpi
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let bild = UIGraphicsImageRenderer(size: groesse, format: format).image { kontext in
            UIColor.white.setFill()
            kontext.fill(CGRect(origin: .zero, size: groesse))

            func schreibe(_ text: String, y: CGFloat, schrift: UIFont, farbe: UIColor = .black) {
                NSAttributedString(string: text, attributes: [.font: schrift, .foregroundColor: farbe])
                    .draw(at: CGPoint(x: 100, y: y))
            }
            schreibe("Übungsblatt Mathematik", y: 110, schrift: .boldSystemFont(ofSize: 64))
            schreibe("Testbild aus dem Testmodus der App Lernbrille", y: 210,
                     schrift: .italicSystemFont(ofSize: 34), farbe: .darkGray)

            let aufgaben = [
                "1)  3 · (4 + 5) = ______",
                "2)  Löse nach x auf:  2x + 6 = 14",
                "3)  Kürze den Bruch:  18/24 = ______",
                "4)  15 % von 80 = ______",
                "5)  Ein Rechteck ist 7 cm lang und 4 cm breit.",
                "      Wie groß ist sein Umfang?",
            ]
            for (nummer, aufgabe) in aufgaben.enumerated() {
                schreibe(aufgabe, y: 380 + CGFloat(nummer) * 130, schrift: .systemFont(ofSize: 46))
            }
        }

        guard let jpeg = bild.jpegData(compressionQuality: 0.9) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try jpeg.write(to: datei, options: .atomic)
        return datei
    }
}
#endif
