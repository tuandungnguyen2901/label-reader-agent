import Foundation
import SwiftData

/// One past result on My Shelf. Stored on device only (SwiftData). Nothing is uploaded.
///
/// The full result is kept as JSON (`resultJSON`) so it can be re-opened offline exactly as it was shown.
/// `ingredientNames` and `allergens` are copies taken from that JSON, so search and the avoid-list re-check don't
/// need to decode every item.
@Model
final class SavedScan {
    @Attribute(.unique) var id: UUID
    /// Product name the user can edit. Starts as the result headline.
    var name: String
    /// The label text that was explained.
    var labelText: String
    /// `LabelAnalysis` encoded with `LabelAnalysisDecoder.encode`.
    var resultJSON: Data
    /// When the label was scanned (or last rescanned).
    var scannedAt: Date
    /// Pinned "staples" show first on the Shelf.
    var isPinned: Bool
    /// Ingredient names in label order.
    var ingredientNames: [String]
    var allergens: [String]

    init(
        id: UUID = UUID(),
        name: String,
        labelText: String,
        analysis: LabelAnalysis,
        scannedAt: Date = .now,
        isPinned: Bool = false
    ) throws {
        self.id = id
        self.name = name
        self.labelText = labelText
        self.resultJSON = try LabelAnalysisDecoder.encode(analysis)
        self.scannedAt = scannedAt
        self.isPinned = isPinned
        self.ingredientNames = analysis.ingredients.map(\.name)
        self.allergens = analysis.allergens
    }

    /// The stored result, decoded. Nil only if the stored JSON is somehow unreadable.
    var analysis: LabelAnalysis? {
        try? JSONDecoder().decode(LabelAnalysis.self, from: resultJSON)
    }

    /// Replaces the stored result (after a rescan). Keeps the id, name, and pin.
    func replaceResult(labelText: String, analysis: LabelAnalysis, scannedAt: Date = .now) throws {
        self.resultJSON = try LabelAnalysisDecoder.encode(analysis)
        self.labelText = labelText
        self.scannedAt = scannedAt
        self.ingredientNames = analysis.ingredients.map(\.name)
        self.allergens = analysis.allergens
    }

    /// Items older than this ask the user to rescan, since recipes change.
    static let staleAfter: TimeInterval = 30 * 24 * 60 * 60

    /// True when the scan is more than 30 days old.
    func isStale(now: Date = .now) -> Bool {
        now.timeIntervalSince(scannedAt) > Self.staleAfter
    }

    /// Default product name for a new result.
    static func defaultName(for analysis: LabelAnalysis) -> String {
        let headline = analysis.headline.trimmed
        if !headline.isEmpty { return headline }
        if let first = analysis.ingredients.first?.name, !first.isEmpty { return first }
        return "Untitled scan"
    }
}
