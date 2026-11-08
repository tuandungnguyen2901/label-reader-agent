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
    /// Product name the user can edit. Starts as the `ProductTitle` chain's title, never the result headline.
    var name: String
    /// Where `name` came from (`TitleSource` raw value). Nil for items saved before titles were tracked.
    /// Optional so older stores open without a migration.
    var nameSourceRaw: String?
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
        nameSource: TitleSource? = nil,
        labelText: String,
        analysis: LabelAnalysis,
        scannedAt: Date = .now,
        isPinned: Bool = false
    ) throws {
        self.id = id
        self.name = name
        self.nameSourceRaw = nameSource?.rawValue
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

    /// Where the name came from. Nil for older items.
    var nameSource: TitleSource? {
        get { nameSourceRaw.flatMap(TitleSource.init(rawValue:)) }
        set { nameSourceRaw = newValue?.rawValue }
    }

    /// True when the name was typed by the user and must never be replaced automatically.
    /// Older items count as typed unless their name is the old default (the headline), to be safe.
    var hasUserName: Bool {
        if let nameSource { return nameSource == .user }
        return !hasOldDefaultName
    }

    /// True for items saved before titles existed, whose name is exactly the stored headline.
    var hasOldDefaultName: Bool {
        guard nameSource == nil, let analysis else { return false }
        return name == analysis.headline
    }

    /// Takes `title` when the current name is automatic and the new title is at least as good
    /// (a front-photo name isn't replaced by a brand fallback). Returns true if the name changed.
    @discardableResult
    func adoptTitle(_ title: ProductTitle) -> Bool {
        guard !hasUserName, title.source != .user, !title.name.isEmpty else { return false }
        let currentRank = hasOldDefaultName ? -1 : (nameSource?.rank ?? 0)
        let better = title.source.rank > currentRank
            || (title.source.rank == currentRank && title.source != .unnamed)
        guard better, title.name != name || title.source != nameSource else { return false }
        name = title.name
        nameSource = title.source
        return true
    }

    /// Retitles an item saved with the old default (its headline) once, from its stored label text and result.
    /// Names the user typed are never touched. Returns true if the name changed.
    @discardableResult
    func retitleIfOldDefault() -> Bool {
        guard nameSource == nil, let analysis else { return false }
        if !hasOldDefaultName {
            // An older name that isn't the headline: usually read from a front photo before the quality check
            // existed ("Oriracha sauce 1 L8 25 02)5/)g", "Dorit&s"). Clean names stay; debris gets a real title.
            let cleaned = ProductTitle.usableName(name, headline: analysis.headline, labelText: labelText, trimNoise: true)
            if let cleaned {
                guard cleaned != name else { return false }
                name = cleaned
                nameSource = .front
                return true
            }
        }
        let title = ProductTitle.make(frontName: nil, analysis: analysis, labelText: labelText, date: scannedAt)
        name = title.name
        nameSource = title.source
        return true
    }

    /// Default product name for a result, from the `ProductTitle` chain. Never the headline.
    static func defaultName(for analysis: LabelAnalysis, labelText: String = "", frontName: String? = nil) -> String {
        ProductTitle.make(frontName: frontName, analysis: analysis, labelText: labelText).name
    }
}
