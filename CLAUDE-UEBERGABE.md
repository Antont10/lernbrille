# Übergabe: App „Lernbrille“ (für Claude)

Lies diese Datei zuerst. Sie fasst zusammen, was in einer früheren Sitzung gebaut, geprüft und getestet wurde,
damit du nahtlos weitermachen kannst. Stand: 8. Dezember 2026.

## 1. Worum es geht

Eine iPhone-App mit einem Bildschirm (SwiftUI). Man tippt „Foto machen“, die Ray-Ban-Meta-Brille macht ein Foto
(z. B. von einem Übungsblatt), und sofort öffnet sich das Teilen-Fenster, um das Bild an die Claude-App zu schicken.

Rahmen, der so gewollt ist:
- **Kein** API-Schlüssel, **keine** KI-Anfrage aus der App, **kein** Server. Die App teilt nur eine Bilddatei.
- Die Person ist **neu in Xcode** und signiert mit einer **kostenlosen Apple-ID** (Personal Team).
  Also: keine Capabilities, die einen bezahlten Account brauchen. Xcode-Schritte bitte Klick für Klick erklären.
- Sprache in App und Gesprächen: **Deutsch, „du“**.
- Meta Wearables Device Access Toolkit (DAT) **SDK 1.1.0** per Swift Package Manager
  (`meta-wearables-dat-ios`), Entwicklermodus mit `MetaAppID` 0.
- Fotos über die SDK-Funktion `camera.photo` (Einzelfoto per Bluetooth, kein Video-Stream).

## 2. Was im Paket liegt

```
Lernbrille/                 ← das, was in Xcode kommt
  ANLEITUNG.md              Schritt-für-Schritt-Anleitung für Xcode + Test-Checklisten A/B/C
  Info.plist                MWDAT-Block, URL-Schema lernbrille://, Bluetooth- und Fotos-Texte
  Swift-Dateien/
    LernbrilleApp.swift     Start: Wearables.configure(), onOpenURL → Modell
    ContentView.swift       Oberfläche (Status, Foto-Knopf, Vorschau, Meldung, Schalter, Testmodus-Bereich)
    LernbrilleModell.swift  „Gehirn“: Foto → Datei → Teilen → Fotos-App, Meldungen, Sprache, App-Phasen
    BrillenVerbindung.swift Verknüpfung, Sitzung (Verbindung), Einzelfoto – die heikelste Datei
    FotoAblage.swift        Fotos-App: „Nur hinzufügen“ + optional Album „Lernbrille“ (braucht Vollzugriff)
    TeilenFenster.swift     UIActivityViewController + Ordner für die JPEG-Dateien (Caches/Teilen, 7 Tage)
    Sprachausgabe.swift     AVSpeechSynthesizer, deutsche Stimme, andere Audio-Apps kurz leiser
    Testmodus.swift         Nur DEBUG: simulierte Brille über MockDeviceKit + gezeichnetes Test-Übungsblatt
Tests-Linux/                ← Testpaket (läuft NUR unter Linux, siehe Abschnitt 6)
CLAUDE-UEBERGABE.md         diese Datei
```

## 3. Wie die App arbeitet

**Ablauf eines Fotos** (`LernbrilleModell.fotoMachen` → `BrillenVerbindung.fotoAufnehmen`):
1. Fotos-Berechtigung „Nur hinzufügen“ vorab klären (damit die iOS-Abfrage nicht später über dem Teilen-Fenster liegt).
2. Laufende Sitzung sicherstellen (verbinden, warten bis `.started`).
3. Kamera-Freigabe in Meta AI prüfen, sonst anfragen (öffnet Meta AI).
4. **Für jedes Foto eine frische Kamera** anhängen (`addCamera`). Die Kamera vom letzten Foto muss vorher ganz aus
   sein (`letzteKamera`, bis 3 s warten), sonst lehnt das SDK ab.
5. Alle Meldungen der Fotofunktion (Zustand, Fortschritt, Bild, Fehler, Verbindung weg, Uhr-Tick alle 0,5 s)
   laufen in **einen** `AsyncStream` und werden in einer Schleife der Reihe nach abgearbeitet.
6. Nach dem Bild: Fotofunktion, dann Kamera stoppen (so empfiehlt es Meta), Zuhörer abmelden.
7. JPEG in `Caches/Teilen/Uebungsblatt_<Datum>.jpg` ablegen, Vorschau zeigen, Teilen-Fenster öffnen,
   danach in der Fotos-App sichern (Album nur, wenn der Schalter an ist und voller Zugriff besteht).

**Zeitgrenzen:** Kamerastart 15 s (`kameraStartetNicht`), Übertragung 60 s (`zeitueberschreitung`),
2 s Gnadenfrist, wenn die Fotofunktion „gestoppt“ meldet, bevor das Bild da ist (`aufnahmeAbgebrochen`),
5 s Warten auf eine Brille, 15 s Warten auf die Sitzung (`nichtVerbunden`, bzw. `brilleBeschaeftigt` bei „paused“).

**Verbindung – wichtige Entscheidungen:**
- `status` wird **berechnet** aus Registrierung, aktiver Brille und Sitzungszustand – kein eigener Zustandsautomat.
- `verbindungGewuenscht`: nur wenn true, verbindet die App von selbst (frisch verknüpft, Brille aufgeklappt).
  `verbinden()` setzt es, `trennen()` löscht es (App im Hintergrund → Brille für andere Apps freigeben).
- `stoppAngefordert`: sobald die App eine Sitzung beendet, zählt sie nicht mehr als laufend – auch wenn das SDK
  „stopped“ erst später meldet. Neue Sitzung erst, wenn die alte wirklich „stopped“ ist (bis 3 s warten).
  Ohne das blieb „Neu verbinden“ bzw. schnelles Zurückkehren in die App hängen (per Test bestätigt, s. u.).
- Absichtliches Trennen gibt keine Ansage „getrennt“, unerwartetes schon.
- Update-Hinweis (Brille/SDK zu alt) nur einmal pro App-Start (`updatePruefen`).
- Im Hintergrund wird nicht getrennt, solange ein Foto läuft; das Teilen-Fenster wartet dann, bis die App wieder vorne ist.

**Meldungen:** 19 Fehlerfälle (`BrillenFehler`) → deutsche Meldung mit Titel, Text, optional „Nochmal versuchen“
(`Wiederholung`) und Zusatzknopf (Einstellungen / Update in Meta AI). Titel werden vorgelesen, aber nicht zweimal hintereinander.

## 4. Fakten zum Meta-SDK 1.1.0 (gegen die .swiftinterface-Dateien geprüft)

- `RegistrationState` (@frozen): unavailable, available, registering, registered.
- `DeviceSessionState` (@frozen): idle, starting, started, paused, stopping, stopped.
  Laut Meta-Doku: bei `stopping` auf den Endzustand warten; nach `stopped` eine **neue** Sitzung erzeugen.
- `DeviceSession`: `start() throws(DeviceSessionError)`, `pause()`, `resume()`, `stop()` (werfen nicht),
  `stateStream()` / `errorStream()` (AsyncStream), `state`.
- `addCamera(config: StreamConfiguration = StreamConfiguration()) throws(DeviceSessionError) -> Camera?`
  (definiert in MWDATCamera).
- `Camera`: `photo`, `state: CameraState` (@frozen: starting, started, stopping, stopped), `statePublisher`, `stop()`.
- `Photo`: `statePublisher`, `photoDataPublisher` (`.imageData`), `errorPublisher`, `transferProgressPublisher`
  (`.fraction`), `start()`, `stop()`, `capturePhoto(resolution:quality:)` ohne Rückgabewert.
  `PhotoState` ist **nicht** @frozen. Auflösung small/medium/large/full, Qualität low/medium/high (App: large + high).
- `Announcer<T>.listen(@Sendable (T)->Void) -> any AnyListenerToken`, `.store(in: ListenerTokenBag)`;
  `ListenerTokenBag` ist ein actor (`cancelAll() async`).
- Typed throws überall: `RegistrationError`, `PermissionError`, `NavigationError`, `WearablesHandleURLError`,
  `DeviceSessionError` (u. a. sessionAlreadyExists, capabilityAlreadyActive, thermalCritical/Emergency,
  batteryCritical, peakPowerShutdown, datAppOnTheGlassesUpdateRequired, insufficientSDKVersion, notRegistered).
- **Nicht dokumentiert** (deshalb defensiv programmiert): ob `stop()` den `state` sofort ändert, und ob
  `activeDeviceStream()` zuerst den aktuellen Wert liefert.

Quellen: github.com/meta/meta-wearables-dat-ios (README, AGENTS.md, Beispiel-Apps CameraAccess und BirdSpotter)
und wearables.developer.meta.com.

## 5. Stand

- **Code-Review („Jury“):** 15 Befunde, 14 behoben. Offen: **Befund 6 – kalte Kamera.** Metas Beispiel BirdSpotter
  sagt, `Photo.start()` kann bei kalter Kamera hängen; dort wird sie mit einem WLAN-Videostream geweckt. Das braucht die
  Capability „Hotspot Configuration“, die es mit kostenloser Apple-ID vermutlich nicht gibt. Die App bricht nach 15 s mit
  einer verständlichen Meldung ab, „Nochmal versuchen“ verbindet neu. Siehe ANLEITUNG, „Bekanntes Risiko“.
- **Tests (Linux, siehe unten):** 49/49 bestanden in Swift 5 und Swift 6. Dabei gefunden und behoben: War die Brille schon
  beim App-Start bekannt, wurde nie geprüft, ob sie ein Update braucht.
- **Noch nicht gemacht:** In Xcode gebaut, im Simulator oder auf dem iPhone gestartet, mit echter Brille ausprobiert.
  Nächster Schritt für die Person: ANLEITUNG durchgehen, dann Test-Checklisten A und B (ohne Brille, MockDeviceKit),
  danach C (echte Brille).

## 6. Testpaket `Tests-Linux/`

Kompiliert 6 der 8 App-Dateien (alle außer `ContentView` und `LernbrilleApp`, weil es SwiftUI-Oberflächen unter Linux
nicht gibt) gegen **Nachbauten** von Meta-SDK, UIKit, Photos, AVFoundation und SwiftUI (`ScenePhase`).
Die Meta-Nachbauten haben dieselben öffentlichen Signaturen wie SDK 1.1.0 und werden mit Library Evolution gebaut,
damit nicht-@frozen-Enums wie im echten SDK behandelt werden. Die App wird mit Xcode-ähnlichen Einstellungen gebaut
(Standard-Isolation MainActor, „Approachable Concurrency“, MemberImportVisibility, DEBUG).

```bash
cd Tests-Linux
SWIFT=/pfad/zu/swift ./lauf.sh            # beide Sprachmodi, alle Tests (~2 × 130 s wegen echter 15-/60-s-Wartezeiten)
./lauf.sh 5 F05                            # nur Swift 5, nur Tests, deren Name mit „F05“ beginnt
MUTATION=stopp ./lauf.sh 5 V0              # Gegenprobe: alte Stopp-Logik → V04 und V06 müssen durchfallen
```

- Getestet mit Swift 6.4.3 (Ubuntu 24.04). **Nicht auf dem Mac ausführen**: Die Nachbauten heißen wie Apples Frameworks.
- `lauf.sh` kopiert die App-Dateien aus `../Lernbrille/Swift-Dateien` und ersetzt dabei in der **Kopie** eine einzige
  Zeile (`NSPredicate(format:)` gibt es unter Linux nicht). `URL.cachesDirectory` liefert der UIKit-Nachbau.
- Tests: V01–V11 Verbindung, F01–F15 Foto, M01–M21 App-Modell (Datei, Teilen, Fotos-App, Album, alle Meldungen,
  Hintergrund, Testmodus, Sprachausgabe, Neustart). Gegenproben `stopp`, `update`, `frist`, `kamera` schlagen alle an.
- Grenzen: Das Verhalten der echten Brille und des echten SDK (Timing, Reihenfolge der Meldungen) ist in den
  Nachbauten angenommen. Die Tests ersetzen die Checklisten auf iPhone und Brille nicht.

## 7. Wenn die Person mit Problemen zurückkommt

- **Kamera wird nie bereit** (Meldung nach 15 s): wahrscheinlich Befund 6. Erst prüfen: Brille aufgesetzt/aufgeklappt,
  Meta AI aktuell, Kamera-Freigabe erteilt, „Neu verbinden“. Ein WLAN-Stream zum Aufwecken wäre der nächste Schritt,
  ist aber mit kostenloser Apple-ID vermutlich nicht möglich.
- **„Meta-SDK nicht bereit“ beim Start:** fast immer die Info.plist (MWDAT-Block, URL-Schema) – Info.plist im Repo.
- **Verknüpfung kommt nicht zurück:** URL-Schema `lernbrille` in der Info.plist und `onOpenURL` in `LernbrilleApp`.
- Änderungen an `BrillenVerbindung.swift` danach mit dem Testpaket prüfen, falls du eine Linux-Shell mit Swift hast.

## 8. Nachtrag vom 8. Dezember 2026 (zweite Prüfung)

- **Behoben, kritisch:** In der Info.plist fehlten `external-accessory` (UIBackgroundModes), `UISupportedExternalAccessoryProtocols = com.meta.ar.wearable`,
  `NSLocalNetworkUsageDescription` und `NSBonjourServices`. Das SDK prüft diese Einträge im Binary
  („Neither .medium nor .low link levels are available. Missing requirements“). Laut CHANGELOG 0.9.0 prüft auch MockDeviceKit sie,
  der Testmodus wäre also ebenfalls gescheitert. Mit kostenloser Apple-ID ist **Bluetooth Classic (External Accessory)** der einzige
  Kamera-Transport (Meta-Antwort in Issue #276). Hotspot/WiFi-Info-Entitlements gibt es für Personal Teams nicht; das Projekt hat keine .entitlements-Datei.
  Die Linux-Nachbauten prüfen die Info.plist nicht – deshalb fiel das in den 49 Tests nicht auf.
- **Neu:** `project.yml` (XcodeGen) und das daraus erzeugte `Lernbrille.xcodeproj`. Die Anleitung startet jetzt mit „Projekt öffnen“ statt fünf Handschritten.
  Bauen auf dem Mac (Xcode 27.2) gegen das echte SDK 1.1.0: Debug für Simulator und Release für iOS-Gerät **ohne Fehler und Warnungen**.
  Nicht gestartet: Kein Simulator installiert, kein iPhone/keine Brille getestet.
- **Meta, ab 9.12.2026:** Entwicklermodus nur mit verifiziertem Wearables-Developer-Center-Konto (Ausweis + Selfie, **ab 18**).
  Minderjährige brauchen ein Elternteil als verifizierten Entwickler und dessen Konto als Testkonto.
- **Kalte Kamera:** Meta (Issue #383) rät, einmal mit frischer Kamera neu zu versuchen und sonst die Brille neu zu starten –
  „Nochmal versuchen“ macht das. Weil Bluetooth Classic jetzt verfügbar ist, wäre ein Aufwärm-Stream wie bei BirdSpotter möglich, ist aber nicht eingebaut.
- **Simulator iOS 27:** MockDeviceKit liefert keine Fotos (Issue #331, offen). Checkliste A dort nur bis zur Verbindung.
- Recherche-Bericht mit Quellen: `reports/Lernbrille iPhone Machbarkeit.md` (lokal, nicht im Repo).
