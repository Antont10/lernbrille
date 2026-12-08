//
//  ContentView.swift
//  Lernbrille
//
//  Der einzige Bildschirm: Meldungen, Verbindungsstatus, großer Foto-Knopf,
//  Vorschau des letzten Fotos und zwei Schalter.
//

import SwiftUI
import UIKit

struct ContentView: View {
    let modell: LernbrilleModell

    @AppStorage(Einstellungen.sprachausgabe) private var sprachausgabe = true
    @AppStorage(Einstellungen.album) private var album = false
    @Environment(\.scenePhase) private var phase

    init(modell: LernbrilleModell) {
        self.modell = modell
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let hinweis = modell.hinweis {
                        HinweisKarte(hinweis: hinweis, modell: modell)
                    }
                    StatusKarte(modell: modell)
                    FotoKnopf(modell: modell)
                    Vorschau(modell: modell)
                    einstellungen
                    #if DEBUG
                    TestmodusKarte(modell: modell)
                    #endif
                }
                .padding()
                .animation(.default, value: modell.hinweis?.id)
            }
            .navigationTitle("Lernbrille")
        }
        .onChange(of: phase, initial: true) { _, neu in
            modell.appPhaseGeaendert(neu)
        }
        .onChange(of: sprachausgabe, initial: true) { _, an in
            modell.sprache.eingeschaltet = an
        }
        .onChange(of: album) { _, an in
            guard an else { return }
            Task {
                let erlaubt = await modell.albumErlauben()
                if !erlaubt { album = false }
            }
        }
    }

    private var einstellungen: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Sprachausgabe", isOn: $sprachausgabe)
                Toggle("Zusätzlich ins Album „Lernbrille“", isOn: $album)
                Text("Fürs Album braucht die App vollen Fotozugriff. Ohne Album reicht „Nur hinzufügen“.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Meldung mit „Nochmal versuchen“

private struct HinweisKarte: View {
    let hinweis: Hinweis
    let modell: LernbrilleModell

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(hinweis.titel, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.red)
            Text(hinweis.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                if hinweis.wiederholung != nil {
                    Button("Nochmal versuchen") { modell.nochmalVersuchen() }
                        .buttonStyle(.borderedProminent)
                        .disabled(modell.nimmtAuf)
                }
                if let zusatz = hinweis.zusatz {
                    Button(zusatz.titel) { modell.zusatzAusfuehren() }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button("Schließen", systemImage: "xmark") { modell.hinweisSchliessen() }
                    .labelStyle(.iconOnly)
            }
        }
        .padding()
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Verbindungsstatus

private struct StatusKarte: View {
    let modell: LernbrilleModell

    var body: some View {
        let brille = modell.brille
        HStack(spacing: 12) {
            Circle()
                .fill(farbe(brille.status))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(titel(brille.status))
                    .font(.headline)
                Text(detail(brille))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Neu verbinden") { modell.neuVerbinden() }
                .buttonStyle(.bordered)
                .disabled(modell.nimmtAuf)
        }
        .padding()
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func titel(_ status: BrillenStatus) -> String {
        switch status {
        case .verbunden: "Verbunden"
        case .verbindet: "Verbinde …"
        case .pausiert: "Pausiert"
        case .verknuepfungLaeuft: "Verknüpfung läuft …"
        case .sdkFehler, .nichtVerknuepft, .keineBrille, .getrennt: "Nicht verbunden"
        }
    }

    private func detail(_ brille: BrillenVerbindung) -> String {
        switch brille.status {
        case .verbunden: brille.brillenName ?? "Brille bereit"
        case .verbindet: "Verbindung zur Brille wird aufgebaut."
        case .pausiert: "Die Brille hat die Verbindung angehalten."
        case .verknuepfungLaeuft: "Bestätige die Verbindung in der Meta-AI-App."
        case .nichtVerknuepft: "Noch nicht mit Meta AI verknüpft. Tippe auf „Neu verbinden“."
        case .keineBrille: "Keine Brille gefunden. Brille einschalten und aufklappen."
        case .getrennt: "\(brille.brillenName ?? "Brille") gefunden. Tippe auf „Neu verbinden“."
        case .sdkFehler: "Meta-SDK nicht bereit (Info.plist prüfen)."
        }
    }

    private func farbe(_ status: BrillenStatus) -> Color {
        switch status {
        case .verbunden: .green
        case .verbindet, .pausiert, .verknuepfungLaeuft: .orange
        case .sdkFehler, .nichtVerknuepft, .keineBrille, .getrennt: .red
        }
    }
}

// MARK: - Großer Foto-Knopf

private struct FotoKnopf: View {
    let modell: LernbrilleModell

    var body: some View {
        Button {
            Task { await modell.fotoMachen() }
        } label: {
            VStack(spacing: 12) {
                if modell.nimmtAuf {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Text(schrittText)
                        .font(.title3.bold())
                } else {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 48))
                    Text("Foto machen")
                        .font(.largeTitle.bold())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 170)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 24))
        .disabled(modell.nimmtAuf)
        .accessibilityHint("Nimmt mit der Brille ein Foto auf und öffnet danach das Teilen-Fenster.")
    }

    private var schrittText: String {
        let brille = modell.brille
        switch brille.fotoSchritt {
        case .verbinden?: return "Verbinde mit der Brille …"
        case .freigabe?: return "Prüfe die Kamera-Freigabe …"
        case .kameraStart?: return "Kamera wird vorbereitet …"
        case .aufnahme?: return "Foto wird aufgenommen …"
        case .uebertragung?:
            let prozent = Int((brille.uebertragung ?? 0) * 100)
            return "Foto wird übertragen … \(prozent) %"
        case nil: return "Einen Moment …"
        }
    }
}

// MARK: - Vorschau des letzten Fotos

private struct Vorschau: View {
    let modell: LernbrilleModell

    var body: some View {
        GroupBox("Letztes Foto") {
            if let bild = modell.letztesFoto {
                VStack(spacing: 12) {
                    Image(uiImage: bild)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Vorschau des letzten Fotos")
                    Button {
                        modell.teilen()
                    } label: {
                        Label("Nochmal teilen", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(modell.nimmtAuf)
                }
            } else {
                Text("Noch kein Foto. Tippe auf „Foto machen“.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }
}

// MARK: - Testmodus (nur in Debug-Builds)

#if DEBUG
private struct TestmodusKarte: View {
    let modell: LernbrilleModell

    var body: some View {
        let test = modell.testmodus
        GroupBox {
            DisclosureGroup("Testmodus ohne Brille") {
                VStack(alignment: .leading, spacing: 12) {
                    if test.aktiv {
                        Button("Simulierte Brille ausschalten") {
                            Task { await modell.testmodusUmschalten(false) }
                        }
                        Button(test.zugeklappt ? "Brille aufklappen" : "Brille zuklappen") {
                            test.klappen()
                        }
                        Button("Nächstes Foto schlägt fehl") {
                            test.naechstesFotoFehlschlagen()
                        }
                        Button(test.kameraErlaubt ? "Kamera-Freigabe verweigern" : "Kamera-Freigabe erlauben") {
                            test.kameraErlauben(!test.kameraErlaubt)
                        }
                    } else {
                        Button("Simulierte Brille einschalten") {
                            Task { await modell.testmodusUmschalten(true) }
                        }
                    }
                    Text("Nur in Debug-Builds sichtbar. Die simulierte Brille liefert ein Test-Übungsblatt.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .disabled(modell.nimmtAuf)  // nicht mitten in einer Aufnahme umschalten
            }
        }
    }
}
#endif
