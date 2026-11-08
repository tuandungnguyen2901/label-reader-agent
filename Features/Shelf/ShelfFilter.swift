import Foundation

/// What a Shelf row shows besides the name, read once from the stored result.
struct ShelfRowSummary: Equatable, Sendable {
    /// Nil when the stored result can't be read.
    var verdict: Verdict?
    /// Ingredients flagged "watch" or "note".
    var flaggedCount: Int
    /// Ingredient cards flagged "watch". Avoid-list matches are stored this way.
    var watchNames: [String]
    /// Watch cards whose note speaks to the user's avoid list ("You said you're avoiding this.").
    var personalWatchNames: [String]

    init(verdict: Verdict?, flaggedCount: Int, watchNames: [String] = [], personalWatchNames: [String] = []) {
        self.verdict = verdict
        self.flaggedCount = flaggedCount
        self.watchNames = watchNames
        self.personalWatchNames = personalWatchNames
    }

    init(analysis: LabelAnalysis?) {
        guard let analysis else {
            self.init(verdict: nil, flaggedCount: 0)
            return
        }
        let watch = analysis.ingredients.filter { $0.flag == .watch }
        self.init(
            verdict: analysis.verdict,
            flaggedCount: analysis.ingredients.filter { $0.flag.isWorthKnowing }.count,
            watchNames: watch.map(\.name),
            personalWatchNames: watch.filter { Self.isPersonal($0.flagNote) }.map(\.name)
        )
    }

    init(_ item: SavedScan) {
        self.init(analysis: item.analysis)
    }

    /// "No flagged ingredients", "1 flagged ingredient", "3 flagged ingredients".
    var flaggedText: String {
        switch flaggedCount {
        case 0: "No flagged ingredients"
        case 1: "1 flagged ingredient"
        default: "\(flaggedCount) flagged ingredients"
        }
    }

    /// The explainer writes avoid-list notes in the second person ("You said you're avoiding this.").
    static func isPersonal(_ note: String?) -> Bool {
        guard let note = note?.lowercased() else { return false }
        return note.contains("you said") || note.contains("you're avoiding") || note.contains("you avoid")
            || note.contains("you are avoiding")
    }
}

/// The All / Pinned / Caution / Avoid list filter on My Shelf.
enum ShelfFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case pinned
    case caution
    case avoiding

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .pinned: "Pinned"
        case .caution: "Caution only"
        case .avoiding: "Matches my avoid list"
        }
    }

    var symbolName: String {
        switch self {
        case .all: "square.grid.2x2"
        case .pinned: "pin.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .avoiding: "hand.raised.fill"
        }
    }

    /// Shown when the filter leaves nothing.
    var emptyText: String {
        switch self {
        case .all: "Nothing saved yet."
        case .pinned: "Nothing pinned. Swipe right on an item to pin it as a staple."
        case .caution: "Nothing marked Caution."
        case .avoiding: "Nothing matches what you avoid."
        }
    }

    /// True if the item belongs under this filter.
    func includes(pinned: Bool, allergens: [String], summary: ShelfRowSummary, avoiding: [String]) -> Bool {
        switch self {
        case .all: true
        case .pinned: pinned
        case .caution: summary.verdict == .caution
        case .avoiding: Self.matchesAvoidList(allergens: allergens, summary: summary, avoiding: avoiding)
        }
    }

    /// An item matches the avoid list when one of its allergens matches it, or when an ingredient card flagged
    /// "watch" names something on it or says the user is avoiding it. Nothing matches an empty list.
    static func matchesAvoidList(allergens: [String], summary: ShelfRowSummary, avoiding: [String]) -> Bool {
        guard !avoiding.isEmpty else { return false }
        if !AvoidMatcher.matchedAllergens(allergens, avoiding: avoiding).isEmpty { return true }
        if !summary.personalWatchNames.isEmpty { return true }
        return summary.watchNames.contains { AvoidMatcher.matches($0, avoiding: avoiding) }
    }
}

/// Decoding every stored result on each redraw would be wasteful, so summaries are kept per item and scan date.
@MainActor
final class ShelfSummaryCache {
    private var entries: [UUID: (scannedAt: Date, summary: ShelfRowSummary)] = [:]

    func summary(for item: SavedScan) -> ShelfRowSummary {
        guard item.isAlive else { return ShelfRowSummary(verdict: nil, flaggedCount: 0) }
        if let hit = entries[item.id], hit.scannedAt == item.scannedAt { return hit.summary }
        let summary = ShelfRowSummary(item)
        entries[item.id] = (item.scannedAt, summary)
        return summary
    }
}
