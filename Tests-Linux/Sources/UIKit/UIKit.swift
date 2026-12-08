// Nachbau der UIKit-Teile, die LernbrilleModell, TeilenFenster und Testmodus benutzen.
// Bilder sind gefälscht: echte JPEG/PNG-Startbytes plus „W:…;H:…;“ für die Größe.
import Foundation
import TestHilfen

public enum TestBild {
    public static func jpeg(breite: Int, hoehe: Int) -> Data {
        Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data("W:\(breite);H:\(hoehe);".utf8) + Data(repeating: 0x42, count: 32)
    }
    public static func png(breite: Int, hoehe: Int) -> Data {
        Data([0x89, 0x50, 0x4E, 0x47]) + Data("W:\(breite);H:\(hoehe);".utf8)
    }
    static func groesse(von daten: Data) -> CGSize? {
        guard daten.starts(with: [0xFF, 0xD8, 0xFF]) || daten.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        let text = String(decoding: daten.prefix(64), as: UTF8.self)
        func zahl(_ marke: String) -> Int? {
            guard let bereich = text.range(of: marke) else { return nil }
            return Int(text[bereich.upperBound...].prefix { $0.isNumber })
        }
        return CGSize(width: zahl("W:") ?? 4032, height: zahl("H:") ?? 3024)
    }
}

open class UIImage: @unchecked Sendable {
    public let size: CGSize
    public init?(data: Data) {
        guard let groesse = TestBild.groesse(von: data) else { return nil }
        size = groesse
    }
    public convenience init?(contentsOfFile path: String) {
        guard let daten = FileManager.default.contents(atPath: path) else { return nil }
        self.init(data: daten)
    }
    init(groesse: CGSize) { size = groesse }
    open func jpegData(compressionQuality: CGFloat) -> Data? {
        TestBild.jpeg(breite: Int(size.width), hoehe: Int(size.height))
    }
    open func preparingThumbnail(of groesse: CGSize) -> UIImage? { UIImage(groesse: groesse) }
}

// MARK: - App, Szenen, Bildschirme

@MainActor
open class UIApplication {
    public static let shared = UIApplication()
    public static let openSettingsURLString = "app-settings:"
    public struct OpenExternalURLOptionsKey: Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }
    open var connectedScenes: Set<UIScene> = []
    public internal(set) var testGeoeffnet: [URL] = []
    public init() {}
    open func open(_ url: URL, options: [OpenExternalURLOptionsKey: Any] = [:],
                   completionHandler: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        testGeoeffnet.append(url)
        completionHandler?(true)
    }
}

@MainActor
open class UIScene: Hashable {
    public enum ActivationState: Int, Sendable {
        case unattached = -1, foregroundActive, foregroundInactive, background
    }
    open var activationState: ActivationState = .foregroundActive
    public init() {}
    nonisolated public static func == (links: UIScene, rechts: UIScene) -> Bool { links === rechts }
    nonisolated public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

@MainActor
open class UIWindowScene: UIScene {
    open var windows: [UIWindow] = []
}

@MainActor
open class UIView {
    open var bounds = CGRect(x: 0, y: 0, width: 390, height: 844)
    public init() {}
}

@MainActor
open class UIWindow: UIView {
    open var isKeyWindow = false
    open var rootViewController: UIViewController?
}

@MainActor
open class UIViewController {
    public init() {}
    open var view: UIView! = UIView()
    public internal(set) var presentedViewController: UIViewController?
    open var isBeingDismissed: Bool { false }
    open var popoverPresentationController: UIPopoverPresentationController? { nil }
    open func present(_ viewControllerToPresent: UIViewController, animated flag: Bool,
                      completion: (@MainActor () -> Void)? = nil) {
        presentedViewController = viewControllerToPresent
        TestUI.praesentiert.append(viewControllerToPresent)
        completion?()
    }
}

@MainActor
open class UIPopoverPresentationController {
    open var sourceView: UIView?
    open var sourceRect: CGRect = .zero
    open var permittedArrowDirections: UIPopoverArrowDirection = .any
    public init() {}
}

public struct UIPopoverArrowDirection: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let up = UIPopoverArrowDirection(rawValue: 1)
    public static let any = UIPopoverArrowDirection(rawValue: 15)
}

@MainActor
open class UIActivity {
    public init() {}
}

@MainActor
open class UIActivityViewController: UIViewController {
    public let testInhalte: [Any]
    public init(activityItems: [Any], applicationActivities: [UIActivity]?) {
        testInhalte = activityItems
        super.init()
    }
}

/// Steuerung für die Tests: ein Fenster mit Bildschirm, aufgezeichnete Teilen-Fenster.
@MainActor
public enum TestUI {
    public static var praesentiert: [UIViewController] = []
    private static var wurzel = UIViewController()

    public static func zuruecksetzen() {
        praesentiert = []
        wurzel = UIViewController()
        let fenster = UIWindow()
        fenster.isKeyWindow = true
        fenster.rootViewController = wurzel
        let szene = UIWindowScene()
        szene.windows = [fenster]
        UIApplication.shared.connectedScenes = [szene]
        UIApplication.shared.testGeoeffnet = []
    }

    /// Du schließt das Teilen-Fenster.
    public static func schliessen() { wurzel.presentedViewController = nil }
}

// MARK: - Zeichnen (für das Test-Übungsblatt)

open class UIGraphicsImageRendererFormat {
    open var scale: CGFloat = 1
    public init() {}
}

open class UIGraphicsImageRendererContext {
    open func fill(_ rect: CGRect) {}
}

open class UIGraphicsImageRenderer {
    public let testGroesse: CGSize
    public init(size: CGSize, format: UIGraphicsImageRendererFormat) { testGroesse = size }
    open func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        actions(UIGraphicsImageRendererContext())
        return UIImage(groesse: testGroesse)
    }
}

open class UIColor: @unchecked Sendable {
    public static let white = UIColor(), black = UIColor(), darkGray = UIColor()
    public init() {}
    open func setFill() {}
}

open class UIFont: @unchecked Sendable {
    public let pointSize: CGFloat
    init(groesse: CGFloat) { pointSize = groesse }
    open class func boldSystemFont(ofSize fontSize: CGFloat) -> UIFont { UIFont(groesse: fontSize) }
    open class func italicSystemFont(ofSize fontSize: CGFloat) -> UIFont { UIFont(groesse: fontSize) }
    open class func systemFont(ofSize fontSize: CGFloat) -> UIFont { UIFont(groesse: fontSize) }
}

extension NSAttributedString.Key {
    public static let font = NSAttributedString.Key("NSFont")
    public static let foregroundColor = NSAttributedString.Key("NSColor")
}

extension NSAttributedString {
    public func draw(at point: CGPoint) {}
}

// Auf dem iPhone kommt das aus Foundation (ab iOS 16); Foundation unter Linux hat es nicht.
extension URL {
    public static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }
}
