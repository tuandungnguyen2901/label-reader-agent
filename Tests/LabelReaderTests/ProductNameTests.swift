import UIKit
import XCTest
@testable import LabelReader

final class ProductNamePickerTests: XCTestCase {
    private func line(_ text: String, _ height: Double, _ top: Double) -> SizedTextLine {
        SizedTextLine(text: text, height: height, top: top)
    }

    func testPicksBiggestPrintTopToBottom() {
        let lines = [
            line("Whole grain goodness", 0.03, 0.70),
            line("OAT", 0.12, 0.20),
            line("CRUNCH", 0.11, 0.33),
            line("NET WT 12 OZ (340g)", 0.04, 0.90),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Oat Crunch")
    }

    func testSkipsWeightsCaloriesAndTrademarks() {
        let lines = [
            line("250 Calories", 0.2, 0.1),
            line("Choco Bites®", 0.1, 0.3),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Choco Bites")
    }

    func testKeepsMixedCaseAndCapsLength() {
        let lines = [
            line("Nature's Best", 0.1, 0.1),
            line("Super Extra Long Product Name That Goes On", 0.1, 0.2),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Nature's Best")
    }

    func testNoNameLikeText() {
        XCTAssertNil(ProductNamePicker.pick([]))
        XCTAssertNil(ProductNamePicker.pick([line("12 oz", 0.1, 0.1), line("®", 0.2, 0.2)]))
    }
}

@MainActor
final class ScanViewModelNameTests: XCTestCase {
    private func makeModel(name: String?) -> ScanViewModel {
        let defaults = UserDefaults(suiteName: "ProductNameTests-\(UUID().uuidString)")!
        return ScanViewModel(explainer: MockExplainer(), nameReader: StubProductNameReader(name: name), defaults: defaults)
    }

    func testFrontPhotoNamesTheResultAndRenamesShelfItem() async {
        let model = makeModel(name: "Oat Crunch")
        var renamed: [(String, String)] = []
        model.onProductName = { renamed.append(($0, $1)) }
        model.labelText = "Ingredients: oats, sugar"
        await model.analyze().value
        XCTAssertNotNil(model.analysis)

        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Oat Crunch")
        XCTAssertFalse(model.isReadingName)
        XCTAssertEqual(renamed.first?.0, "Ingredients: oats, sugar")
        XCTAssertEqual(renamed.first?.1, "Oat Crunch")
    }

    func testNoNameShowsNoticeAndKeepsOldName() async {
        let model = makeModel(name: nil)
        model.applyName("Typed Name")
        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Typed Name")
        XCTAssertNotNil(model.nameNotice)
    }

    func testResetForgetsName() {
        let model = makeModel(name: nil)
        model.applyName("Something")
        model.reset()
        XCTAssertNil(model.productName)
    }
}
