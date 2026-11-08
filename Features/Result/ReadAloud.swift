import SwiftUI

/// The words Read aloud speaks: headline, summary, verdict, allergens, then each card briefly.
enum ReadAloudScript {
    static func text(for analysis: LabelAnalysis, isSample: Bool = false, level: SimpleLevel = .default) -> String {
        var lines: [String] = []
        if isSample { lines.append(sampleNotice) }
        lines.append(sentence(analysis.headline))
        lines.append(sentence(analysis.summary))
        lines.append("Verdict: \(analysis.verdict.title).")
        if !analysis.allergens.isEmpty {
            lines.append("Allergens: \(analysis.allergens.joined(separator: ", ")).")
        }
        let ingredients = analysis.ingredients.sorted { $0.position < $1.position }
        if !ingredients.isEmpty {
            lines.append(ingredients.count == 1 ? "1 ingredient." : "\(ingredients.count) ingredients.")
        }
        for ingredient in ingredients {
            lines.append(card(ingredient, level: level))
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Spoken first for a built-in sample answer, so it's never mistaken for a real check.
    static let sampleNotice = "Sample answer, not from the label checker."

    /// Brief: name, the card's plain line (what it is, why it's there), Need it? when No, and the flag note.
    static func card(_ ingredient: Ingredient, level: SimpleLevel = .default) -> String {
        var parts = [sentence(ingredient.name), sentence(ingredient.plainLine(at: level) ?? "")]
        if !ingredient.needIt { parts.append("Need it? No.") }
        if ingredient.flag != .ok {
            let note = ingredient.flagNote.map { " \(sentence($0))" } ?? ""
            parts.append("\(ingredient.flag.title).\(note)")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Trims and ends with punctuation so the voice pauses between parts.
    static func sentence(_ text: String) -> String {
        let text = text.trimmed
        guard let last = text.last else { return "" }
        return ".!?".contains(last) ? text : text + "."
    }
}

/// Start/stop state for Read aloud.
@MainActor
@Observable
final class ReadAloudModel {
    private(set) var isSpeaking = false
    private let synthesizer: SpeechSynthesizing
    /// Bumped on every start and stop, so a late "finished" from an older utterance is ignored.
    private var generation = 0

    init(synthesizer: SpeechSynthesizing) {
        self.synthesizer = synthesizer
    }

    /// Tap once to read, tap again to stop.
    func toggle(_ analysis: LabelAnalysis, isSample: Bool = false) {
        if isSpeaking { stop() } else { start(analysis, isSample: isSample) }
    }

    func start(_ analysis: LabelAnalysis, isSample: Bool = false) {
        let text = ReadAloudScript.text(for: analysis, isSample: isSample, level: SimpleLevel.current())
        guard !text.isEmpty else { return }
        // Bump first, so a "finished" the stop below delivers (now or later) belongs to an old generation.
        generation += 1
        let current = generation
        if isSpeaking { synthesizer.stop() }
        isSpeaking = true
        synthesizer.speak(text) { [weak self] in
            guard let self, self.generation == current else { return }
            self.isSpeaking = false
        }
    }

    func stop() {
        guard isSpeaking else { return }
        generation += 1
        isSpeaking = false
        synthesizer.stop()
    }
}

/// "Read aloud" / "Stop" button for the result screen's action bar. Stops when the screen goes away.
struct ReadAloudButton: View {
    let analysis: LabelAnalysis
    var isSample: Bool = false
    /// Icon over a short word (the pinned bar) or icon beside the word (stacked at accessibility sizes).
    var stacked: Bool = false
    @State private var model = ReadAloudModel(synthesizer: SpeechSynthesizerFactory.make())

    var body: some View {
        Button {
            model.toggle(analysis, isSample: isSample)
        } label: {
            ResultActionLabel(title: model.isSpeaking ? "Stop" : "Read aloud",
                              systemImage: model.isSpeaking ? "stop.fill" : "speaker.wave.2.fill",
                              stacked: stacked, isActive: model.isSpeaking)
        }
        .buttonStyle(.plain)
        // No animation on the swap, so it's calm with or without Reduce Motion.
        .transaction { $0.animation = nil }
        .accessibilityLabel(model.isSpeaking ? "Stop reading aloud" : "Read aloud")
        .accessibilityHint(model.isSpeaking ? "" : "Reads this result out loud")
        .accessibilityIdentifier("result.readAloud")
        .onDisappear { model.stop() }
    }
}
