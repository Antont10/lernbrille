# Gegenprobe: baut absichtlich alte bzw. kaputte Logik in die KOPIE von BrillenVerbindung.swift ein.
# Die Tests müssen dann durchfallen – sonst prüfen sie nichts.
import sys
art, pfad = sys.argv[1], sys.argv[2]
s = open(pfad).read()
ersetzungen = {
    # Stand vor dem Fix: ohne stoppAngefordert zählt eine Sitzung, die gerade beendet wird, noch als laufend.
    "stopp": [
        ("if !stoppAngefordert, alte.state != .stopping, alte.state != .stopped {", "if alte.state != .stopping, alte.state != .stopped {"),
        ("guard let sitzung, !stoppAngefordert, sitzung.state == .started else { return nil }", "guard let sitzung, sitzung.state == .started else { return nil }"),
    ],
    # Stand vor dem Fix: Update-Prüfung nur, wenn die Brille später dazukommt.
    "update": [("        if let aktiveBrille { updatePruefen(aktiveBrille) }\n", "")],
    # Ohne die 2 Sekunden Gnadenfrist nach „Fotofunktion aus“.
    "frist": [("frist = min(frist, Date.now.addingTimeInterval(2))", "throw BrillenFehler.aufnahmeAbgebrochen")],
    # Ohne Warten auf das Ende der alten Kamera.
    "kamera": [("_ = await warten(sekunden: 3) { alte.state == .stopped }\n        }\n        guard sitzung === bereiteSitzung", "_ = alte\n        }\n        guard sitzung === bereiteSitzung")],
}[art]
for alt, neu in ersetzungen:
    assert s.count(alt) == 1, f"nicht gefunden: {alt}"
    s = s.replace(alt, neu)
open(pfad, "w").write(s)
print(f"Gegenprobe „{art}“ eingebaut")
