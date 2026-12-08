// Nachbau: nur ScenePhase, mehr braucht LernbrilleModell.swift nicht aus SwiftUI.
public enum ScenePhase: Comparable, Hashable, Sendable {
    case background, inactive, active
}
