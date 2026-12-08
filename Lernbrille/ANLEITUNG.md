# Lernbrille – Schritt-für-Schritt-Anleitung

Mit „Lernbrille“ fotografierst du mit deiner Ray-Ban-Meta-Brille ein Übungsblatt. Das Foto kommt per Bluetooth aufs iPhone, die App öffnet sofort das Teilen-Fenster, und du schickst es mit einem Tipp an die Claude-App.
Es gibt keinen API-Schlüssel, keine KI in der App und keinen Server.

## Inhalt des Pakets

| Datei | Wofür |
|---|---|
| `Info.plist` | Einstellungen für das Meta-SDK, Bluetooth, Fotos und den Rücksprung von Meta AI |
| `Swift-Dateien/LernbrilleApp.swift` | Start der App, richtet das Meta-SDK ein |
| `Swift-Dateien/ContentView.swift` | Der eine Bildschirm |
| `Swift-Dateien/LernbrilleModell.swift` | Ablauf Foto → Teilen → Sichern, Fehlermeldungen, Sprachansagen |
| `Swift-Dateien/BrillenVerbindung.swift` | Verknüpfung, Verbindung und Fotoaufnahme mit `camera.photo` |
| `Swift-Dateien/FotoAblage.swift` | Speichern in der Fotos-App (auf Wunsch im Album „Lernbrille“) |
| `Swift-Dateien/TeilenFenster.swift` | iOS-Teilen-Fenster und Bilddateien |
| `Swift-Dateien/Sprachausgabe.swift` | Deutsche Sprachausgabe ohne Internet |
| `Swift-Dateien/Testmodus.swift` | Simulierte Brille (MockDeviceKit), nur in Debug-Builds |

## Was du brauchst

- Einen Mac mit **Xcode 26.4 oder neuer** (kostenlos im Mac App Store). Ältere Xcode-Versionen können das Meta-SDK 1.1.0 nicht verwenden.
- Ein iPhone mit **iOS 17.2 oder neuer** und ein USB-Kabel.
- Eine **Apple-ID**. Die normale, kostenlose reicht.
- Auf dem iPhone die Apps **Meta AI** (mit deiner Brille gekoppelt) und **Claude**.
- Für Teil C der Checkliste deine **Ray-Ban-Meta-Brille**, geladen und auf dem neuesten Stand.

Xcode ist nur auf Englisch verfügbar. Deshalb stehen die Xcode-Begriffe hier auf Englisch, die iPhone-Begriffe auf Deutsch.

---

## Schritt 1: Projekt öffnen

1. Lade das Projekt von GitHub: grüner Knopf **Code › Download ZIP**, entpacken.
2. Doppelklick auf **`Lernbrille.xcodeproj`**. Xcode öffnet das Projekt und lädt das Meta-SDK (1.1.0) von selbst. Das dauert beim ersten Mal ein paar Minuten (unten links steht „Resolving Package Graph“).
3. Probe: Menü **Product › Build** (⌘B). Oben erscheint „Build Succeeded“.

Alles andere ist schon eingestellt: iOS 17.2, Meta-SDK, Info.plist, alle Swift-Dateien.

## Schritt 2: Signieren mit kostenloser Apple-ID

1. Menü **Xcode › Settings…** (⌘,) → Reiter **Accounts** (je nach Version „Apple Accounts“) → unten links **+** → **Apple Account** (früher „Apple ID“) → mit deiner Apple-ID anmelden.
2. Schließe das Fenster. Blaues Projektsymbol → **TARGETS › Lernbrille** → Reiter **Signing & Capabilities**.
3. Setze den Haken bei **Automatically manage signing**.
4. **Team:** „Dein Name (Personal Team)“.
5. **Bundle Identifier:** Er muss weltweit eindeutig sein, z. B. `de.deinname.lernbrille`. Meldet Xcode „Failed Registering Bundle Identifier“, hänge etwas an, z. B. `de.deinname.lernbrille2`.
6. Füge **keine Capability** hinzu (kein „+ Capability“). Die App braucht keine.

Gut zu wissen bei der kostenlosen Apple-ID:
- Die App läuft **7 Tage**. Danach öffnet sie sich nicht mehr. Spiele sie dann einfach mit Xcode neu auf (Schritt 3, ▶).
- Auf dem iPhone können höchstens **3 eigene Apps** gleichzeitig installiert sein.

## Schritt 3: App auf dein iPhone spielen

1. Verbinde das iPhone per USB-Kabel mit dem Mac und entsperre es. Frage „Diesem Computer vertrauen?“ → **Vertrauen** → Code eingeben.
2. Klicke in Xcode oben in der Mitte (neben „Lernbrille“) auf die Geräteauswahl und wähle dein **iPhone**, keinen Simulator.
3. Schalte am iPhone einmalig den **Entwicklermodus** ein: **Einstellungen › Datenschutz & Sicherheit › Entwicklermodus** → einschalten → **Neustart**. Bestätige nach dem Neustart mit **Einschalten** und deinem Code.
   Der Punkt „Entwicklermodus“ erscheint erst, wenn das iPhone einmal mit Xcode verbunden war.
4. Klicke in Xcode auf **▶** (Run) oder drücke ⌘R. Beim ersten Mal bereitet Xcode das iPhone vor, das kann einige Minuten dauern. Fragt der Mac nach dem Schlüsselbund („codesign möchte …“), gib dein Mac-Passwort ein und wähle **Immer erlauben**.
5. Meldet das iPhone „Nicht vertrauenswürdiger Entwickler“: **Einstellungen › Allgemein › VPN & Geräteverwaltung** → unter „Entwickler-App“ deine Apple-ID → **vertrauen** → bestätigen. Klicke dann in Xcode noch einmal auf ▶.

## Schritt 4: Meta AI und Brille vorbereiten (für die echte Brille)

1. Installiere **Meta AI** aus dem App Store, melde dich an und kopple die Brille.
2. Installiere in Meta AI alle Updates für die Brille.
3. **Ab 9. Dezember 2026 verlangt Meta für den Entwicklermodus ein geprüftes Konto im Wearables Developer Center** (Ausweis und Live-Selfie, **erst ab 18 Jahren**). Bist du unter 18, muss ein Elternteil das Konto prüfen lassen und sein eigenes Meta-Konto als Testkonto nutzen. Mit diesem Konto muss dann auch die Brille in Meta AI gekoppelt sein. Quelle: https://wearables.developer.meta.com/docs/develop/verification/
4. Schalte den **Entwicklermodus** ein: In Meta AI **Einstellungen › App-Info** → 5-mal auf die Versionsnummer tippen → **Entwicklermodus** einschalten. Die Brille startet eventuell neu.
   Nach einem Firmware-Update der Brille ist der Entwicklermodus wieder aus. Schalte ihn dann neu ein.
   Mindestens nötig: Meta AI Version 292, Brillen-Firmware 130.
5. Bluetooth am iPhone an, Internet an (für die Verknüpfung).

---

## So benutzt du die App

1. **Erstes Öffnen:** Der Status zeigt „Nicht verbunden – Noch nicht mit Meta AI verknüpft“. Tippe auf **Neu verbinden**. Meta AI öffnet sich, bestätige dort die Verbindung. Danach springst du automatisch zurück.
2. Schalte die Brille ein, klappe sie auf und setze sie auf. Der Status wird grün („Verbunden“), und die App sagt „Brille verbunden.“
3. Tippe auf **Foto machen**. Beim ersten Mal fragt iOS nach der Fotos-Berechtigung. Beim ersten Foto öffnet sich außerdem Meta AI für die **Kamera-Freigabe** der Brille: erlauben.
4. Die App sagt „Foto wird aufgenommen. Bitte kurz stillhalten.“ Schau dabei aufs Blatt.
5. Der Knopf zeigt „Foto wird übertragen … %“. Danach sagt die App „Foto ist da.“, und das **Teilen-Fenster** geht auf. Tippe auf **Claude**, schreib eine Frage dazu (z. B. „Erklär mir Aufgabe 2“) und sende sie.
   Fehlt Claude in der Reihe der Apps? Wische nach rechts → **Mehr** → Claude suchen und bei Bedarf zu den Favoriten hinzufügen.
6. **Nochmal teilen** öffnet das Teilen-Fenster mit dem letzten Foto erneut.
7. Schalter **Sprachausgabe**: Ansagen an oder aus. Ist die Brille als Bluetooth-Kopfhörer verbunden, hörst du die Ansagen in der Brille.
8. Schalter **Zusätzlich ins Album „Lernbrille“**: siehe nächster Abschnitt.

## Fotos-App und Album „Lernbrille“: warum ein Schalter?

Du wolltest jedes Foto im Album „Lernbrille“ speichern, mit der Berechtigung „Nur hinzufügen“. Beides zusammen geht bei iOS nicht: Mit „Nur hinzufügen“ darf eine App laut Apple keine Alben lesen oder anlegen. Deshalb gibt es zwei Möglichkeiten:
- **Schalter aus (Standard):** Jedes Foto landet mit „Nur hinzufügen“ in deiner Mediathek, aber in keinem Album.
- **Schalter an:** Die App fragt nach **vollem Zugriff**, legt das Album „Lernbrille“ an und legt jedes Foto zusätzlich dort ab. Gibst du nur „ausgewählte Fotos“ frei, kann iOS kein Album anlegen. Die App sagt dir das.
- **Zugriff später entzogen:** Stellst du in den Einstellungen den Fotozugriff wieder auf „Nur hinzufügen“, schaltet die App den Schalter beim nächsten Foto selbst aus und sagt dir einmal Bescheid.

## Gut zu wissen

- **Nur der Knopf in der App** löst die Aufnahme für Lernbrille aus. Der Foto-Knopf an der Brille speichert wie gewohnt in Meta AI. Diese Fotos kommen nicht in Lernbrille.
- **Experimentell:** Die Einzelfoto-Aufnahme des SDK ist laut Meta experimentell. Sie ist für Entwicklung und Beta-Tests erlaubt, aber noch nicht für Apps im App Store. Für deine eigene App auf deinem iPhone ist das kein Problem.
- **Bildschärfe:** In `BrillenVerbindung.swift` steht oben `fotoAufloesung = .large`. Mit `.full` wird das Bild schärfer, braucht über Bluetooth aber deutlich länger.
- **Hintergrund:** Wechselst du in eine andere App, beendet Lernbrille die Verbindung, damit die Brille für andere Apps frei ist. Öffnest du Lernbrille wieder, verbindet sie sich automatisch neu.
- **Datenschutz:** Kein Server, kein API-Schlüssel, keine KI in der App. Die Fotos gehen nur dorthin, wohin du sie im Teilen-Fenster schickst.
- **Bilddateien:** Die App hebt die Fotos 7 Tage in ihrem Zwischenspeicher auf (für „Nochmal teilen“) und löscht ältere automatisch. Ist dein iPhone fast voll, darf iOS diesen Zwischenspeicher früher leeren. „Nochmal teilen“ meldet dann „Foto nicht mehr da“.
- **Testmodus:** Den Bereich „Testmodus ohne Brille“ gibt es nur, wenn du die App aus Xcode startest (Debug-Build).

## Wenn etwas nicht klappt

| Problem | Lösung |
|---|---|
| Build-Fehler „No such module 'MWDATCore'“ | Menü **File › Packages › Reset Package Caches**, dann noch einmal ⌘B. Internet muss an sein. |
| App meldet „Meta-SDK nicht bereit“ | Die Info.plist wurde verändert. Lade das Projekt neu von GitHub. |
| „Verknüpfung abgelehnt“ | Ist der Entwicklermodus in Meta AI an, und ist das Meta-Konto im Developer Center geprüft? (Schritt 4) |
| Status bleibt „Keine Brille gefunden“ | Brille an, aufgeklappt und in Meta AI verbunden? Bluetooth an? |
| „Foto fehlgeschlagen – Die Kamera der Brille ist nicht bereit geworden“ | Siehe „Bekanntes Risiko“ direkt darunter. |
| App startet nach einer Woche nicht mehr | Kostenlose Apple-ID: mit Xcode neu aufspielen (▶). |

### Bekanntes Risiko: Die Kamera wird nicht bereit

Metas Anleitung für Einzelfotos sagt: `photo.start()` aufrufen, auf „gestartet“ warten, dann auslösen. Genau so macht es die App.

Metas Beispiel-App „BirdSpotter“ schreibt aber, dass `Photo.start()` bei einer „kalten“ Kamera hängen bleiben kann. Meta selbst nennt das einen gelegentlichen Startfehler. Der Rat von Meta: einmal mit einer frischen Kamera neu versuchen, sonst die Brille neu starten (GitHub-Issue #383). Genau das macht „Nochmal versuchen“.

Die App wartet höchstens 15 Sekunden auf die Kamera. Hilft „Nochmal versuchen“ nicht: Brille am Schalter aus- und wieder einschalten.

**Wartezeit:** Einzelfotos kommen im SDK 1.1.0 immer per Bluetooth, nie per WLAN. Gemessen wurden etwa 4 bis 9 Sekunden für mittlere und 12 bis 50 Sekunden für volle Auflösung, je nach Brille (Issue #363). Die App nutzt die Stufe dazwischen (`.large`).

---

## Test-Checkliste

### A) Ohne Brille im Simulator (MockDeviceKit)

Ziel: Oberfläche, Abläufe und Fehlermeldungen prüfen.

Achtung: Im Simulator mit iOS 27 liefert die simulierte Brille laut Meta derzeit keine Fotos (GitHub-Issue #331). Ab Punkt 5 kann es dort also hängen. Nimm dann gleich Teil B auf dem iPhone.

1. [ ] Wähle in Xcode oben als Gerät einen **iPhone-Simulator** und klicke auf ▶.
2. [ ] Die App startet. Der Status ist rot: „Nicht verbunden“.
3. [ ] Klappe unten **Testmodus ohne Brille** auf → **Simulierte Brille einschalten**.
4. [ ] Nach ein paar Sekunden wird der Status grün („Verbunden“). Die Ansage „Brille verbunden.“ kommt aus dem Mac-Lautsprecher.
5. [ ] **Foto machen** → Fotos-Zugriff erlauben → der Knopf zeigt die einzelnen Schritte → „Foto ist da.“ → das Teilen-Fenster mit dem **Test-Übungsblatt** geht auf.
6. [ ] Teilen-Fenster schließen. Die Vorschau zeigt das Test-Übungsblatt. **Nochmal teilen** öffnet es erneut.
7. [ ] In der Fotos-App des Simulators ist das Test-Übungsblatt gespeichert.
8. [ ] **Nächstes Foto schlägt fehl** → **Foto machen** → rote Meldung „Foto fehlgeschlagen“ mit „Nochmal versuchen“ → antippen → jetzt klappt es.
9. [ ] **Kamera-Freigabe verweigern** → **Foto machen** → Meldung „Kamera der Brille nicht freigegeben“ → **Kamera-Freigabe erlauben** → „Nochmal versuchen“ → klappt.
10. [ ] **Brille zuklappen** → der Status wird rot, Ansage „Verbindung zur Brille getrennt.“ → **Foto machen** → Meldung „Brille nicht verbunden“ → **Brille aufklappen** → „Nochmal versuchen“ → klappt.
11. [ ] Schalter **Sprachausgabe** aus → keine Ansagen mehr. Danach wieder einschalten.
12. [ ] Schalter **Zusätzlich ins Album „Lernbrille“** an:
    - Lehnst du den vollen Zugriff ab, erscheint „Album braucht vollen Fotozugriff“ und der Schalter springt zurück auf aus.
    - Erlaubst du ihn, liegt nach dem nächsten Foto in der Fotos-App ein Album „Lernbrille“ mit dem Foto.
13. [ ] Zum Home-Bildschirm wechseln und die App wieder öffnen → der Status wird nach kurzer Zeit wieder grün.
14. [ ] **Neu verbinden** tippen → der Status zeigt kurz „Nicht verbunden“ und „Verbinde …“ und wird nach ein paar Sekunden wieder grün.
15. [ ] Zwei Fotos direkt hintereinander machen → beide kommen an. (Die App hängt für jedes Foto eine frische Kamera an.)

### B) Ohne Brille auf dem iPhone (MockDeviceKit)

Ziel: echtes Teilen an Claude und die Fotos-Berechtigung auf dem iPhone prüfen.

1. [ ] App per Kabel aufspielen (Schritt 3) → **Testmodus ohne Brille** → **Simulierte Brille einschalten**.
2. [ ] **Foto machen** → Fotos-Berechtigung erlauben → Teilen-Fenster → **Claude** → das Test-Übungsblatt erscheint in Claude → z. B. „Löse Aufgabe 1“ senden → Claude antwortet zum Blatt.
3. [ ] Stelle in **Einstellungen › Apps › Lernbrille › Fotos** (bei iOS 17: Einstellungen › Lernbrille › Fotos) auf **Keine** → **Foto machen** → Teilen geht trotzdem, danach kommt „Keine Fotoberechtigung“ mit „Nochmal versuchen“ und „Einstellungen öffnen“ → **Einstellungen öffnen** → „Nur hinzufügen“ wählen → zurück in die App → **Nochmal versuchen** → das Foto wird gesichert.
4. [ ] Die Ansagen sind am iPhone hörbar (Lautstärke prüfen).
5. [ ] Album-Schalter an und vollen Zugriff erlauben → in den Einstellungen Fotos auf **Nur hinzufügen** stellen → zurück in die App → **Foto machen** → Meldung „Album ausgeschaltet“, der Schalter ist aus, das Foto liegt trotzdem in der Fotos-App.
6. [ ] **Simulierte Brille ausschalten**, bevor du mit der echten Brille testest.

### C) Mit der echten Brille

1. [ ] Schritt 4 ist erledigt: Meta AI installiert, Brille gekoppelt und aktuell, Entwicklermodus an.
2. [ ] Der Testmodus ist aus.
3. [ ] **Neu verbinden** → Meta AI öffnet sich → bestätigen → zurück in Lernbrille → Status „Verbunden“ und Ansage. Falls nicht: Brille aufklappen und aufsetzen.
4. [ ] **Foto machen** → beim ersten Mal öffnet sich Meta AI für die **Kamera-Freigabe** → erlauben → zurück in Lernbrille → die Aufnahme läuft weiter. Falls nicht: „Nochmal versuchen“.
5. [ ] Ansage „Foto wird aufgenommen …“, die Aufnahme-LED der Brille leuchtet kurz, „Foto wird übertragen … %“ zählt hoch.
6. [ ] Das Teilen-Fenster geht auf → an Claude schicken → Claude kann den Text auf dem Blatt lesen. Falls nicht: näher heran, mehr Licht oder `.full` (siehe „Gut zu wissen“).
7. [ ] Das Bild steht in der Vorschau und in Claude richtig herum.
8. [ ] Notiere, wie lange es vom Tippen bis zum Teilen-Fenster dauert.
9. [ ] Das Foto liegt in der Fotos-App (bzw. im Album, wenn eingeschaltet).
10. [ ] Brille zuklappen → Ansage „Verbindung zur Brille getrennt.“ → aufklappen → nach ein paar Sekunden wieder „Verbunden“, spätestens beim nächsten **Foto machen**.
11. [ ] App in den Hintergrund schicken, 1 Minute warten, wieder öffnen → sie verbindet sich automatisch.
12. [ ] Brille ganz ausschalten → **Foto machen** → Meldung „Brille nicht verbunden“ mit „Nochmal versuchen“.
13. [ ] Bleibt der Knopf bei „Kamera wird vorbereitet …“ hängen und kommt nach 15 Sekunden „Foto fehlgeschlagen“: **Nochmal versuchen**. Passiert das jedes Mal, siehe „Bekanntes Risiko“.

---

## Quellen

- Meta Wearables Device Access Toolkit für iOS (README, Beispiel-Apps CameraAccess und BirdSpotter, Anleitungen im Ordner `plugins/mwdat-ios/skills`): https://github.com/meta/meta-wearables-dat-ios
- Meta: Getting Started: https://wearables.developer.meta.com/docs/develop/dat/getting-started-toolkit/
- Meta: Mock Device Kit: https://wearables.developer.meta.com/docs/develop/dat/mock-device-kit/
- Apple: Berechtigung „Nur hinzufügen“ (`PHAccessLevel.addOnly`): https://developer.apple.com/documentation/photos/phaccesslevel/addonly
- Apple: Datenschutz und eingeschränkter Fotozugriff: https://developer.apple.com/documentation/photokit/delivering-an-enhanced-privacy-experience-in-your-photos-app
