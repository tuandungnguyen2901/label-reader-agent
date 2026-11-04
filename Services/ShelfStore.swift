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
        return try ModelContainer(for: SavedScan.self, configurations: config)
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
        let items = try context.fetch(FetchDescriptor<SavedScan>(sortBy: [SortDescriptor(\.scannedAt, order: .reverse)]))
        return items.filter(\.isPinned) + items.filter { !$0.isPinned }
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
        try context.delete(model: SavedScan.self)
        try context.save()
    }

    func count() throws -> Int {
        try context.fetchCount(FetchDescriptor<SavedScan>())
    }
}
