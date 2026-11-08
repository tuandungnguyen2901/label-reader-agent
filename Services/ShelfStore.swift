import Foundation
import SwiftData

/// Reads and writes My Shelf. All data stays on device.
@MainActor
struct ShelfStore {
    let context: ModelContext

    /// Launch argument that keeps the Shelf in memory (UI tests start empty and leave nothing behind).
    static let inMemoryLaunchArgument = "-InMemoryShelf"

    /// The app's container. Falls back to memory if the on-disk store can't be opened, so the app never crashes
    /// over the Shelf.
    static func makeAppContainer(arguments: [String] = ProcessInfo.processInfo.arguments) -> ModelContainer {
        let inMemory = arguments.contains(inMemoryLaunchArgument)
        if !inMemory, let container = try? makeContainer(inMemory: false) { return container }
        // In-memory containers don't touch the disk, so this can't fail in practice.
        return try! makeContainer(inMemory: true)
    }

    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        // Purchased lives in the same on-device store.
        return try ModelContainer(for: SavedScan.self, PurchasedItem.self, ServingLog.self, configurations: config)
    }

    /// Saves a new result automatically, titled by the `ProductTitle` chain: front-photo name, the answer's
    /// product name, a maker's brand, else "Unnamed product". Never the headline or the ingredient text.
    ///
    /// If the exact same label text is already on the Shelf, that item gets the new result and date instead of
    /// adding a duplicate (for example, explaining the same text twice, or with a new avoid list). Its name only
    /// changes when it's automatic and the new title is at least as good; a typed name is never replaced.
    ///
    /// `otherText` is the rest of the readable package text (front of pack, company lines), when there is any.
    @discardableResult
    func autoSave(
        labelText: String,
        analysis: LabelAnalysis,
        date: Date = .now,
        frontName: String? = nil,
        otherText: String? = nil
    ) throws -> SavedScan {
        let text = labelText.trimmed
        let title = ProductTitle.make(
            frontName: frontName, analysis: analysis, labelText: text, otherText: otherText, date: date
        )
        if let existing = try item(withLabelText: text) {
            try existing.replaceResult(labelText: text, analysis: analysis, scannedAt: date)
            existing.adoptTitle(title)
            try context.save()
            return existing
        }
        let scan = try SavedScan(
            name: title.name,
            nameSource: title.source,
            labelText: text,
            analysis: analysis,
            scannedAt: date
        )
        context.insert(scan)
        try context.save()
        return scan
    }

    /// Every saved item: pinned staples first, then newest first.
    func all() throws -> [SavedScan] {
        Self.sorted(try context.fetch(FetchDescriptor<SavedScan>()))
    }

    /// Updates the item the user chose to rescan. Keeps its id, pin and typed name; an automatic name is only
    /// replaced by a title that's at least as good (for example "Unnamed product" by the answer's product name).
    func replace(_ scan: SavedScan, labelText: String, analysis: LabelAnalysis, date: Date = .now) throws {
        try scan.replaceResult(labelText: labelText.trimmed, analysis: analysis, scannedAt: date)
        scan.adoptTitle(ProductTitle.make(frontName: nil, analysis: analysis, labelText: scan.labelText, date: date))
        try context.save()
    }

    /// A name read from a front photo after the result was saved. Ignored when the user typed a name, or when the
    /// read name doesn't pass the quality check.
    func applyFrontName(_ scan: SavedScan, _ name: String) throws {
        let title = ProductTitle.make(frontName: name, analysis: scan.analysis, labelText: scan.labelText)
        guard title.source == .front || title.source == .answer else { return }
        if scan.adoptTitle(title) { try context.save() }
    }

    /// Once per launch: items saved with the old default name (exactly their headline) get a real title from
    /// their stored label text and result. Typed names are never touched. Returns how many were retitled.
    @discardableResult
    func retitleOldDefaults() throws -> Int {
        var changed = 0
        for scan in try context.fetch(FetchDescriptor<SavedScan>()) where scan.retitleIfOldDefault() { changed += 1 }
        if changed > 0 { try context.save() }
        return changed
    }

    // MARK: List helpers (pure)

    /// Pinned staples first, then newest first. Ties keep a stable order by name.
    static func sorted(_ items: [SavedScan]) -> [SavedScan] {
        items.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            if a.scannedAt != b.scannedAt { return a.scannedAt > b.scannedAt }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Search by product name or ingredient. Case and accents don't matter. Every word must match somewhere.
    static func matches(_ item: SavedScan, query: String) -> Bool {
        let words = query.trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let fields = [item.name] + item.ingredientNames
        return words.allSatisfy { word in fields.contains { $0.localizedStandardContains(word) } }
    }

    /// Sorted and filtered for the Shelf list.
    static func shown(_ items: [SavedScan], query: String) -> [SavedScan] {
        sorted(items).filter { matches($0, query: query) }
    }

    func item(id: UUID) throws -> SavedScan? {
        var descriptor = FetchDescriptor<SavedScan>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func item(withLabelText text: String) throws -> SavedScan? {
        var descriptor = FetchDescriptor<SavedScan>(predicate: #Predicate { $0.labelText == text })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Renames an item with a name the user typed. A blank name is ignored, so an item always has a name.
    /// A typed name always wins: rescans and later photos never replace it.
    func rename(_ scan: SavedScan, to name: String) throws {
        let clean = name.trimmed
        guard !clean.isEmpty else { return }
        scan.name = clean
        scan.nameSource = .user
        try context.save()
    }

    func setPinned(_ scan: SavedScan, _ pinned: Bool) throws {
        scan.isPinned = pinned
        try context.save()
    }

    func delete(_ scan: SavedScan) throws {
        context.delete(scan)
        try context.save()
    }

    /// "Delete all" in Settings.
    func deleteAll() throws {
        // One by one, so open lists (@Query) update right away.
        for scan in try context.fetch(FetchDescriptor<SavedScan>()) { context.delete(scan) }
        try context.save()
    }

    func count() throws -> Int {
        try context.fetchCount(FetchDescriptor<SavedScan>())
    }
}
