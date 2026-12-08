# Lernbrille

iPhone-App (SwiftUI) für die Ray-Ban-Meta-Brille: Tippe auf „Foto machen“, die Brille fotografiert ein Übungsblatt, und das iOS-Teilen-Fenster geht sofort auf. So schickst du das Bild mit einem Tipp an die Claude-App.

- Kein API-Schlüssel, keine KI in der App, kein Server. Die App teilt nur eine Bilddatei.
- Meta Wearables Device Access Toolkit (iOS SDK 1.1.0), Einzelfoto über `camera.photo`.
- Läuft mit kostenloser Apple-ID (Personal Team) im Meta-Entwicklermodus.

## Loslegen

1. `Lernbrille.xcodeproj` in Xcode 26.4 oder neuer öffnen.
2. Unter Signing & Capabilities dein Team und eine eigene Bundle-ID wählen.
3. Auf dem iPhone starten (iOS 17.2 oder neuer).

Die ausführliche Anleitung Klick für Klick, mit Test-Checklisten, steht in [Lernbrille/ANLEITUNG.md](Lernbrille/ANLEITUNG.md).

## Aufbau

| Pfad | Inhalt |
|---|---|
| `Lernbrille/Swift-Dateien/` | App-Code |
| `Lernbrille/Info.plist` | MWDAT-Block, URL-Schema `lernbrille://`, Bluetooth/WLAN/Fotos |
| `project.yml` | Vorlage für [XcodeGen](https://github.com/yonaskolb/XcodeGen), aus der `Lernbrille.xcodeproj` erzeugt wird |
| `Tests-Linux/` | Logik-Tests gegen nachgebaute SDK-Schnittstellen (nur Linux) |
| `CLAUDE-UEBERGABE.md` | Technische Übergabe-Notizen |

Die Einzelfoto-Funktion ist bei Meta noch „experimentell“. Für Entwicklung und eigene Tests ist sie erlaubt, im App Store aber noch nicht.
