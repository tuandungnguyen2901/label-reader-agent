import Foundation
import SwiftData

/// Reads and writes Purchased: bought packages and "I ate some" servings. All data stays on device.
@MainActor
struct PurchaseTracker {
    let context: ModelContext
    var limits: ReferenceLimits = .bundled

    /// UserDefaults key for the optional body weight (kg). Stored on device only. 0 or missing = not set.
    static let bodyWeightDefaultsKey = "purchased.bodyWeightKg"
    static let bodyWeightUnitDefaultsKey = "purchased.bodyWeightUnit"

    // MARK: Buying

    /// "I bought this". Buying a product that's already listed (same Shelf item, or same name) adds a package.
    @discardableResult
    func buy(name: String, analysis: LabelAnalysis, shelfItemID: UUID? = nil, date: Date = .now) throws -> PurchasedItem {
        let clean = name.trimmed.isEmpty ? SavedScan.defaultName(for: analysis) : name.trimmed
        if let existing = try existingItem(name: clean, shelfItemID: shelfItemID) {
            existing.packages += 1
            try context.save()
            return existing
        }
        // Printed additive names ("E951") are matched to reference ids ("aspartame") so totals can find them.
        var nutrition = analysis.nutrition
        let stated = nutrition?.statedAdditives ?? []
        nutrition?.statedAdditives = stated.map { stated in
            StatedAdditiveAmount(additiveID: limits.additiveID(forName: stated.additiveID) ?? stated.additiveID,
                                 mgPerServing: stated.mgPerServing)
        }
        let item = PurchasedItem(
            name: clean,
            addedAt: date,
            nutrition: nutrition,
            additiveIDs: limits.additiveIDs(in: analysis.ingredients.map(\.name)),
            shelfItemID: shelfItemID
        )
        context.insert(item)
        try context.save()
        return item
    }

    /// Undo for `buy`: takes back one package, or removes the item if it was the only one and nothing was logged.
    func undoBuy(_ item: PurchasedItem) throws {
        if item.packages > 1 {
            item.packages -= 1
        } else if item.logs.isEmpty {
            context.delete(item)
        }
        try context.save()
    }

    func setPackages(_ item: PurchasedItem, _ packages: Int) throws {
        item.packages = max(1, packages)
        try context.save()
    }

    func updateNutrition(_ item: PurchasedItem, _ facts: NutritionFacts?) throws {
        item.nutrition = facts
        try context.save()
    }

    func rename(_ item: PurchasedItem, to name: String) throws {
        let clean = name.trimmed
        guard !clean.isEmpty else { return }
        item.name = clean
        try context.save()
    }

    func remove(_ item: PurchasedItem) throws {
        context.delete(item)
        try context.save()
    }

    /// Puts a removed item back (Undo), with its servings log.
    @discardableResult
    func restore(_ snapshot: PurchasedSnapshot) throws -> PurchasedItem {
        let item = PurchasedItem(
            id: snapshot.id,
            name: snapshot.name,
            packages: snapshot.packages,
            addedAt: snapshot.addedAt,
            nutrition: snapshot.nutrition,
            additiveIDs: snapshot.additiveIDs,
            shelfItemID: snapshot.shelfItemID
        )
        context.insert(item)
        for entry in snapshot.logs {
            let log = ServingLog(id: entry.id, date: entry.date, servings: entry.servings)
            context.insert(log)
            log.item = item
        }
        try context.save()
        return item
    }

    // MARK: Servings

    /// "I ate some". Servings must be more than 0.
    @discardableResult
    func logServings(_ item: PurchasedItem, servings: Double = 1, date: Date = .now) throws -> ServingLog? {
        guard servings > 0, servings.isFinite else { return nil }
        let log = ServingLog(date: date, servings: servings)
        context.insert(log)
        log.item = item
        try context.save()
        return log
    }

    /// Changes a logged amount. 0 or less removes the entry.
    func setServings(_ log: ServingLog, _ servings: Double) throws {
        if servings > 0, servings.isFinite {
            log.servings = servings
        } else {
            context.delete(log)
        }
        try context.save()
    }

    func deleteLog(_ log: ServingLog) throws {
        context.delete(log)
        try context.save()
    }

    /// "Delete all" in Settings: every bought package and every serving logged.
    func deleteAll() throws {
        // One by one, so open lists (@Query) update right away.
        for log in try context.fetch(FetchDescriptor<ServingLog>()) { context.delete(log) }
        for item in try context.fetch(FetchDescriptor<PurchasedItem>()) { context.delete(item) }
        try context.save()
    }

    // MARK: Reading

    func items() throws -> [PurchasedItem] {
        try context.fetch(FetchDescriptor<PurchasedItem>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)]))
    }

    func entries() throws -> [ServingEntry] {
        try context.fetch(FetchDescriptor<ServingLog>()).compactMap(Self.entry)
    }

    static func entry(_ log: ServingLog) -> ServingEntry? {
        guard let item = log.item else { return nil }
        return ServingEntry(date: log.date, servings: log.servings, nutrition: item.nutrition, additiveIDs: item.additiveIDs)
    }

    static func entries(for items: [PurchasedItem]) -> [ServingEntry] {
        items.flatMap { item in
            let nutrition = item.nutrition
            return item.logs.map {
                ServingEntry(date: $0.date, servings: $0.servings, nutrition: nutrition, additiveIDs: item.additiveIDs)
            }
        }
    }

    private func existingItem(name: String, shelfItemID: UUID?) throws -> PurchasedItem? {
        let all = try context.fetch(FetchDescriptor<PurchasedItem>())
        if let shelfItemID, let match = all.first(where: { $0.shelfItemID == shelfItemID }) { return match }
        return all.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
}

/// A copy of a removed item, kept for Undo.
struct PurchasedSnapshot: Equatable {
    struct Log: Equatable {
        var id: UUID
        var date: Date
        var servings: Double
    }

    var id: UUID
    var name: String
    var packages: Int
    var addedAt: Date
    var nutrition: NutritionFacts?
    var additiveIDs: [String]
    var shelfItemID: UUID?
    var logs: [Log]

    @MainActor
    init(_ item: PurchasedItem) {
        id = item.id
        name = item.name
        packages = item.packages
        addedAt = item.addedAt
        nutrition = item.nutrition
        additiveIDs = item.additiveIDs
        shelfItemID = item.shelfItemID
        logs = item.logs.map { Log(id: $0.id, date: $0.date, servings: $0.servings) }
    }
}
