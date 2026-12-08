import Foundation

/// Einfacher, threadsicherer Behälter für die Nachbauten.
public final class TestLock<Wert>: @unchecked Sendable {
    private let schloss = NSRecursiveLock()
    private var wert: Wert
    public init(_ wert: Wert) { self.wert = wert }
    @discardableResult
    public func mit<R>(_ arbeit: (inout Wert) throws -> R) rethrows -> R {
        schloss.lock()
        defer { schloss.unlock() }
        return try arbeit(&wert)
    }
    public var aktuell: Wert { mit { $0 } }
}

/// Führt `arbeit` nach `sekunden` auf einem Hintergrund-Thread aus (wie Rückrufe des echten SDK).
public func testNach(_ sekunden: Double, _ arbeit: @escaping @Sendable () -> Void) {
    DispatchQueue.global().asyncAfter(deadline: .now() + sekunden, execute: arbeit)
}
