#!/bin/bash
# Kopiert die echten App-Dateien, baut in Swift 5 und 6 und führt die Tests aus.
# NUR UNTER LINUX (die Nachbauten heißen wie Apples Frameworks und würden auf dem Mac kollidieren).
# Aufruf: ./lauf.sh [5|6|beide] [Filter]      Filter = Anfang des Testnamens, z. B. V, F05, M1
# Umgebung: SWIFT=/pfad/zu/swift (Standard: swift im PATH)
#           QUELLE=/pfad/zu/Swift-Dateien (Standard: ../Lernbrille/Swift-Dateien)
#           MUTATION=stopp|update|frist|kamera (Gegenprobe, siehe mutation.py)
set -euo pipefail
cd "$(dirname "$0")"
SWIFT="${SWIFT:-swift}"
QUELLE="${QUELLE:-../Lernbrille/Swift-Dateien}"
# Eigener HOME-Ordner: TeilenOrdner und UserDefaults schreiben dorthin, nicht in dein echtes HOME.
export HOME="${TEST_HOME:-$(pwd)/.testhome}"
mkdir -p "$HOME" Sources/LernbrilleTests/App
for f in BrillenVerbindung LernbrilleModell FotoAblage Sprachausgabe TeilenFenster Testmodus; do
  cp "$QUELLE/$f.swift" Sources/LernbrilleTests/App/
done
# Einzige Linux-Anpassung: Prädikat-Texte gibt es in Foundation unter Linux nicht.
sed -i 's/NSPredicate(format: /TestFotos.praedikat(format: /' Sources/LernbrilleTests/App/FotoAblage.swift
grep -c "TestFotos.praedikat" Sources/LernbrilleTests/App/FotoAblage.swift >/dev/null
if [ -n "${MUTATION:-}" ]; then python3 mutation.py "$MUTATION" Sources/LernbrilleTests/App/BrillenVerbindung.swift; fi
MODI=${1:-beide}; [ "$MODI" = "beide" ] && MODI="5 6"
for m in $MODI; do
  echo "=== Swift-Sprachmodus $m ==="
  if ! LERN_SWIFT_MODUS=$m $SWIFT build --scratch-path .build$m > bau$m.log 2>&1; then
    grep -v "library evolution" bau$m.log | sed 's/\x1b\[[0-9;]*m//g' | grep -E "error|warning: " | grep -v "^ *|" | sort -u
    echo "Bau fehlgeschlagen"; exit 1
  fi
  grep -v "library evolution" bau$m.log | sed 's/\x1b\[[0-9;]*m//g' | grep -E "warning: |Build complete" | grep -v "^ *|" | sort -u
  .build$m/debug/LernbrilleTests "${2:-}"
done
