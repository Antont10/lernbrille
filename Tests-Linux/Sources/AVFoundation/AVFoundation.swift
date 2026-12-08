// Nachbau der Sprachausgabe-Teile von AVFoundation. Gesprochenes landet in TestSprache.gesagt.
@_exported import Foundation  // wie auf dem iPhone: AVFoundation bringt Foundation mit
import TestHilfen

public protocol AVSpeechSynthesizerDelegate: AnyObject {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance)
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance)
}

extension AVSpeechSynthesizerDelegate {
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {}
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}
}

open class AVSpeechSynthesisVoice: @unchecked Sendable {
    public let language: String
    public init?(language: String?) {
        guard let language else { return nil }
        self.language = language
    }
}

open class AVSpeechUtterance: @unchecked Sendable {
    public let speechString: String
    open var voice: AVSpeechSynthesisVoice?
    public init(string: String) { speechString = string }
}

open class AVSpeechSynthesizer: @unchecked Sendable {
    open weak var delegate: (any AVSpeechSynthesizerDelegate)?
    private let spricht = TestLock(false)
    public init() {}
    open var isSpeaking: Bool { spricht.aktuell }
    open func speak(_ utterance: AVSpeechUtterance) {
        TestSprache.gesagt.mit { $0.append(utterance.speechString) }
        if utterance.voice?.language != "de-DE" { TestSprache.falscheStimme.mit { $0 += 1 } }
        spricht.mit { $0 = true }
        testNach(0.01) { [weak self] in
            guard let self else { return }
            self.spricht.mit { $0 = false }
            self.delegate?.speechSynthesizer(self, didFinish: utterance)
        }
    }
}

open class AVAudioSession: @unchecked Sendable {
    private static let instanz = AVAudioSession()
    public class func sharedInstance() -> AVAudioSession { instanz }

    public struct Category: Hashable, Sendable {
        public let rawValue: String
        public static let playback = Category(rawValue: "playback")
    }
    public struct Mode: Hashable, Sendable {
        public let rawValue: String
        public static let spokenAudio = Mode(rawValue: "spokenAudio")
    }
    public struct CategoryOptions: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let duckOthers = CategoryOptions(rawValue: 2)
    }
    public struct SetActiveOptions: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let notifyOthersOnDeactivation = SetActiveOptions(rawValue: 1)
    }

    open func setCategory(_ category: Category, mode: Mode, options: CategoryOptions = []) throws {}
    open func setActive(_ active: Bool, options: SetActiveOptions = []) throws {
        TestSprache.audioAktiv.mit { $0 = active }
    }
}

public enum TestSprache {
    public static let gesagt = TestLock<[String]>([])
    public static let falscheStimme = TestLock(0)
    public static let audioAktiv = TestLock(false)
    public static func zuruecksetzen() {
        gesagt.mit { $0 = [] }
        falscheStimme.mit { $0 = 0 }
        audioAktiv.mit { $0 = false }
    }
}
