// swift-tools-version: 6.2
// Testaufbau für die Lernbrille-App unter Linux.
// Die echten App-Dateien werden vor jedem Lauf nach Sources/LernbrilleTests/App kopiert.
// Meta-SDK, UIKit, Photos, AVFoundation und SwiftUI sind Nachbauten mit den Signaturen,
// die die App benutzt (Meta: aus den .swiftinterface-Dateien von SDK 1.1.0).
import PackageDescription
import Foundation

let streng = ProcessInfo.processInfo.environment["LERN_SWIFT_MODUS"] == "6"
let modus: SwiftLanguageMode = streng ? .v6 : .v5

// Nachbauten: Library Evolution an, damit nicht-@frozen-Enums wie im echten SDK behandelt werden.
let nachbau: [SwiftSetting] = [.unsafeFlags(["-enable-library-evolution"]), .swiftLanguageMode(.v5)]

// Wie ein neues Xcode-Projekt: Standard-Isolation MainActor, „Approachable Concurrency“,
// MemberImportVisibility. Sprachmodus 5 (Xcode-Standard) oder 6 (streng) über LERN_SWIFT_MODUS.
// (Drei der Features sind in Swift 6 ohnehin an und werden dort nicht extra eingeschaltet.)
let nurSwift5: [SwiftSetting] = streng ? [] : [
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("DisableOutwardActorInference"),
]
let app: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .define("DEBUG"),
    .swiftLanguageMode(modus),
] + nurSwift5

let package = Package(
    name: "LernbrilleTest",
    targets: [
        .target(name: "TestHilfen", swiftSettings: nachbau),
        .target(name: "MWDATCore", dependencies: ["TestHilfen"], swiftSettings: nachbau),
        .target(name: "MWDATCamera", dependencies: ["MWDATCore", "TestHilfen"], swiftSettings: nachbau),
        .target(name: "MWDATMockDevice", dependencies: ["MWDATCore", "MWDATCamera", "TestHilfen"], swiftSettings: nachbau),
        .target(name: "SwiftUI", swiftSettings: nachbau),
        .target(name: "UIKit", dependencies: ["TestHilfen"], swiftSettings: nachbau),
        .target(name: "Photos", dependencies: ["TestHilfen"], swiftSettings: nachbau),
        .target(name: "AVFoundation", dependencies: ["TestHilfen"], swiftSettings: nachbau),
        .executableTarget(
            name: "LernbrilleTests",
            dependencies: ["MWDATCore", "MWDATCamera", "MWDATMockDevice", "SwiftUI", "UIKit", "Photos", "AVFoundation", "TestHilfen"],
            swiftSettings: app),
    ]
)
