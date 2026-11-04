import Foundation
import Observation

/// What the user typed for one product's price. Nothing is ever guessed.
struct PriceInput: Equatable, Sendable {
    var priceText = ""
    var sizeText = ""
    var unit: PriceUnit = .g

    /// Nil until both numbers are valid. Accepts "3.50" or "3,50".
    var price: ProductPrice? {
        guard let price = Self.number(priceText), let size = Self.number(sizeText) else { return nil }
        let value = ProductPrice(price: price, size: size, unit: unit)
        return value.unitPrice == nil ? nil : value
    }

    var isEmpty: Bool { priceText.trimmed.isEmpty && sizeText.trimmed.isEmpty }

    static func number(_ text: String) -> Double? {
        let cleaned = text.trimmed
            .replacingOccurrences(of: ",", with: ".")
            .filter { $0.isNumber || $0 == "." || $0 == "-" }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}

/// Drives the Compare screen: the first product comes from a result, the second is scanned, picked, or pasted.
///
/// The second product reuses `ScanViewModel`, so camera, photo, paste, loading, and errors behave like the Scan tab.
@MainActor
@Observable
final class CompareViewModel {
    let first: LabelAnalysis
    let avoiding: [String]
    /// Reads and explains the second product.
    let second: ScanViewModel

    var firstName = ""
    var secondName = ""
    var firstPrice = PriceInput()
    var secondPrice = PriceInput()

    /// Separate defaults so the second product's avoid field never overwrites the Scan tab's saved list.
    static let defaultsSuite = "LabelReader.compare"

    init(first: LabelAnalysis, avoiding: [String], second: ScanViewModel) {
        self.first = first
        self.avoiding = avoiding
        self.second = second
        second.avoidingText = avoiding.joined(separator: ", ")
    }

    convenience init(first: LabelAnalysis, avoiding: [String], explainer: any LabelExplainer) {
        let defaults = UserDefaults(suiteName: Self.defaultsSuite) ?? .standard
        self.init(first: first, avoiding: avoiding, second: ScanViewModel(explainer: explainer, defaults: defaults))
    }

    /// Starts with both products already explained (for example from My Shelf).
    convenience init(first: LabelAnalysis, secondAnalysis: LabelAnalysis, avoiding: [String], explainer: any LabelExplainer) {
        self.init(first: first, avoiding: avoiding, explainer: explainer)
        self.secondAnalysis = secondAnalysis
    }

    /// Set when the second product was given up front rather than read here.
    private var secondAnalysis: LabelAnalysis?

    /// The second product's analysis, once there is one.
    var secondResult: LabelAnalysis? { second.analysis ?? secondAnalysis }

    var hasSecond: Bool { secondResult != nil }

    /// Nil until the second product is explained.
    var result: CompareResult? {
        guard let other = secondResult else { return nil }
        return CompareEngine.compare(
            CompareProduct(name: firstName, analysis: first, price: firstPrice.price),
            CompareProduct(name: secondName, analysis: other, price: secondPrice.price),
            avoiding: avoiding
        )
    }

    func analysis(for side: CompareSide) -> LabelAnalysis? {
        side == .first ? first : secondResult
    }

    func priceInput(for side: CompareSide) -> PriceInput {
        side == .first ? firstPrice : secondPrice
    }

    /// The Shelf item the first product came from, so the Shelf picker can leave it out.
    var firstShelfID: UUID?
    /// The Shelf item picked as the second product, if any.
    private(set) var secondShelfID: UUID?

    /// The first product came from My Shelf: its saved name names it here.
    func useFirstFromShelf(id: UUID, name: String) {
        firstShelfID = id
        firstName = name
    }

    /// Uses a stored result as the second product. Offline, no explainer call. The saved name names it.
    func pickSecond(_ analysis: LabelAnalysis, name: String, shelfID: UUID? = nil) {
        second.dismissResult()
        secondAnalysis = analysis
        secondName = name
        secondShelfID = shelfID
    }

    /// Uses a saved Shelf item as the second product. False if its stored result can't be read.
    @discardableResult
    func pickSecond(from item: SavedScan) -> Bool {
        guard let analysis = item.analysis else { return false }
        pickSecond(analysis, name: item.name, shelfID: item.id)
        return true
    }

    /// Goes back to choosing the second product. The text stays so it can be edited.
    func changeSecond() {
        if secondShelfID != nil {
            // The name came with the picked product, so it goes with it.
            secondName = ""
            secondShelfID = nil
        }
        secondAnalysis = nil
        second.dismissResult()
    }
}
