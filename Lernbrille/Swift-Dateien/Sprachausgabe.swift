//
//  Sprachausgabe.swift
//  Lernbrille
//
//  Liest kurze Meldungen vor – mit der deutschen Stimme von iOS, ohne Internet.
//  Ist die Brille als Bluetooth-Kopfhörer verbunden, hörst du sie in der Brille.
//

import AVFoundation

@MainActor
final class Sprachausgabe: NSObject, AVSpeechSynthesizerDelegate {
    /// Wird über den Schalter „Sprachausgabe“ gesetzt.
    var eingeschaltet = true

    private let synthesizer = AVSpeechSynthesizer()

    func sagen(_ text: String) {
        guard eingeschaltet else { return }
        synthesizer.delegate = self

        // Andere Audio-Apps (z. B. Musik) werden kurz leiser.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audio.setActive(true)

        let satz = AVSpeechUtterance(string: text)
        satz.voice = AVSpeechSynthesisVoice(language: "de-DE")
        synthesizer.speak(satz)
    }

    // Wenn nichts mehr gesprochen wird: andere Audio-Apps wieder laut machen.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.audioFreigeben() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.audioFreigeben() }
    }

    private func audioFreigeben() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
