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

    /// Saves a new result automatically.
    ///
    /// If the exact same label text is already on the Shelf, that item gets the new result and date instead of
    /// adding a duplicate (for example, explaining the same text twice, or with a new avoid list).
    @discardableResult
    func autoSave(labelText: String, analysis: LabelAnalysis, date: Date = .now) throws -> SavedScan {
        let text = labelText.trimmed
        if let existing = try item(withLabelText: text) {
            try existing.replaceResult(labelText: text, analysis: analysis, scannedAt: date)
            try context.save()
            return existing
        }
        let scan = try SavedScan(
            name: SavedScan.defaultName(for: analysis),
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

    /// Updates the item the user chose to rescan. Keeps its id, name, and pin.
    func replace(_ scan: SavedScan, labelText: String, analysis: LabelAnalysis, date: Date = .now) throws {
        try scan.replaceResult(labelText: labelText.trimmed, analysis: analysis, scannedAt: date)
        try context.save()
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

    /// Renames an item. A blank name is ignored, so an item always has a name.
    func rename(_ scan: SavedScan, to name: String) throws {
        let clean = name.trimmed
        guard !clean.isEmpty else { return }
        scan.name = clean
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
