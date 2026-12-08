//
//  LernbrilleApp.swift
//  Lernbrille
//
//  Startpunkt der App: richtet das Meta-SDK ein und zeigt den Hauptbildschirm.
//

import Foundation
import SwiftUI
import MWDATCore

@main
struct LernbrilleApp: App {
    @State private var modell: LernbrilleModell

    init() {
        // Das Meta-SDK genau einmal beim Start einrichten.
        var startFehler: String?
        do throws(WearablesError) {
            try Wearables.configure()
        } catch {
            if error != .alreadyConfigured {
                startFehler = error.localizedDescription
            }
        }
        _modell = State(initialValue: LernbrilleModell(sdkStartFehler: startFehler))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(modell: modell)
                // Meta AI springt nach der Verknüpfung über "lernbrille://…" zurück.
                .onOpenURL { url in
                    modell.linkVonMetaAI(url)
                }
        }
    }
}
