import AVFoundation

/// Speaks text out loud. A protocol so Read aloud can be tested without audio.
@MainActor
protocol SpeechSynthesizing: AnyObject {
    /// Starts speaking. `onFinish` runs once, on the main actor, when speech ends or is stopped.
    func speak(_ text: String, onFinish: @escaping @MainActor () -> Void)
    /// Stops right away.
    func stop()
}

/// The real speaker, backed by `AVSpeechSynthesizer`.
/// It uses the system voice and rate, and follows the user's Spoken Content / VoiceOver settings when set.
@MainActor
final class SystemSpeechSynthesizer: NSObject, SpeechSynthesizing, AVSpeechSynthesizerDelegate {
    /// Created on first use, so building the result screen doesn't spin up the speech engine.
    private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    /// Keeps each utterance alive until it ends, so its ObjectIdentifier can't be reused by a newer one
    /// and a late callback can never run the newer utterance's `onFinish`.
    private var pending: [ObjectIdentifier: (utterance: AVSpeechUtterance, onFinish: @MainActor () -> Void)] = [:]

    func speak(_ text: String, onFinish: @escaping @MainActor () -> Void) {
        let utterance = AVSpeechUtterance(string: text)
        // No voice or rate set: the system defaults apply. This also honors assistive-technology settings.
        utterance.prefersAssistiveTechnologySettings = true
        pending[ObjectIdentifier(utterance)] = (utterance, onFinish)

        // Speak even with the silent switch on, and lower other audio while talking.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func finished(_ id: ObjectIdentifier) {
        pending.removeValue(forKey: id)?.onFinish()
        if pending.isEmpty {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }
}

/// Makes no sound and keeps "speaking" until stopped. Used by UI tests (`-UITestSilentSpeech`),
/// so the Read aloud / Stop state doesn't depend on simulator audio timing.
@MainActor
final class SilentSpeechSynthesizer: SpeechSynthesizing {
    static let launchArgument = "-UITestSilentSpeech"
    private var onFinish: (@MainActor () -> Void)?

    func speak(_ text: String, onFinish: @escaping @MainActor () -> Void) {
        self.onFinish = onFinish
    }

    func stop() {
        let finish = onFinish
        onFinish = nil
        finish?()
    }
}

enum SpeechSynthesizerFactory {
    @MainActor
    static func make(arguments: [String] = ProcessInfo.processInfo.arguments) -> SpeechSynthesizing {
        arguments.contains(SilentSpeechSynthesizer.launchArgument) ? SilentSpeechSynthesizer() : SystemSpeechSynthesizer()
    }
}
