import UIKit
import XCTest
@testable import LabelReader

/// Returns the next set of lines on each call, in order. One call per photo.
private final class SequenceRecognizer: TextRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [[String]]

    init(_ pages: [[String]]) { self.pages = pages }

    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return pages.isEmpty ? [] : pages.removeFirst()
    }
}

@MainActor
final class ScanMultiPhotoTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "ScanMultiPhotoTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private static let image: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
        UIColor.white.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    }

    private func model(_ pages: [[String]], name: String? = nil) -> ScanViewModel {
        ScanViewModel(explainer: MockExplainer(), recognizer: SequenceRecognizer(pages),
                      nameReader: StubProductNameReader(name: name), defaults: defaults)
    }

    func testTwoPhotosAreMergedDedupedAndExplainedOnce() async {
        let vm = model([
            ["Ingredients: oats, sugar,", "salt,"],
            ["salt,", "honey."],
        ])
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertEqual(vm.pages.count, 2)
        XCTAssertEqual(vm.labelText, "Ingredients: oats, sugar, salt,\n\nhoney.")
        XCTAssertEqual(vm.analysis?.ingredients.map(\.name.localizedLowercase), ["oats", "sugar", "salt", "honey"])
        XCTAssertEqual(vm.scanSuccessCount, 1)
        XCTAssertNil(vm.reviewNotice)
    }

    func testPoorTextOpensEditorInsteadOfExplaining() async {
        let vm = model([["oats, sugar, salt, honey, cinnamon"]])
        await vm.readCapturedImages([Self.image]).value
        XCTAssertNil(vm.analysis, "Not explained yet")
        XCTAssertTrue(vm.showsTextEditor)
        XCTAssertNotNil(vm.reviewNotice)
        XCTAssertEqual(vm.labelText, "oats, sugar, salt, honey, cinnamon")
        await vm.analyze().value
        XCTAssertNotNil(vm.analysis)
        XCTAssertNil(vm.reviewNotice)
    }

    func testSinglePhotoForCompareStillExplainsPoorText() async {
        let vm = model([["oats, sugar"]])
        await vm.readCapturedImage(Self.image).value
        XCTAssertNotNil(vm.analysis)
        XCTAssertFalse(vm.showsTextEditor)
    }

    func testFrontPhotoGivesTheNameAndIsLeftOutOfTheText() async {
        let vm = model([
            ["CRUNCHY", "Honey Oat Clusters", "NET WT 12 OZ"],
            ["Ingredients: oats, honey, salt."],
        ], name: "Honey Oat Clusters")
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertEqual(vm.productName, "Honey Oat Clusters")
        XCTAssertEqual(vm.pages.map(\.isFront), [true, false])
        XCTAssertEqual(vm.labelText, "Ingredients: oats, honey, salt.")
    }

    func testFrontLookingPhotoStaysAsTextWhenNoNameIsRead() async {
        let vm = model([
            ["CRUNCHY", "Honey Oat Clusters"],
            ["Ingredients: oats, honey, salt."],
        ], name: nil)
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertNil(vm.productName)
        XCTAssertEqual(vm.pages.map(\.isFront), [false, false])
    }

    func testRemovingAPageRebuildsTheText() async {
        let vm = model([
            ["Ingredients: oats, sugar."],
            ["Contains: milk."],
        ])
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertTrue(vm.labelText.contains("milk"))
        vm.removePage(vm.pages[1].id)
        XCTAssertEqual(vm.labelText, "Ingredients: oats, sugar.")
        vm.removePage(vm.pages[0].id)
        XCTAssertEqual(vm.labelText, "")
        XCTAssertTrue(vm.pages.isEmpty)
    }

    func testOneUnreadablePhotoDoesNotSpoilTheOthers() async {
        let vm = model([["|||"], ["Ingredients: rice, water."]])
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertEqual(vm.pages.count, 1)
        XCTAssertEqual(vm.labelText, "Ingredients: rice, water.")
        XCTAssertNotNil(vm.analysis)
    }

    func testAllUnreadableShowsFriendlyError() async {
        let vm = model([["|||"], ["12"]])
        vm.labelText = "typed"
        await vm.readCapturedImages([Self.image, Self.image]).value
        XCTAssertEqual(vm.errorMessage, OCRError.noText.errorDescription)
        XCTAssertEqual(vm.labelText, "typed")
        XCTAssertEqual(vm.scanSuccessCount, 0)
    }

    func testResetClearsPagesAndFoldsEditor() async {
        let vm = model([["Ingredients: oats, sugar."]])
        await vm.readCapturedImages([Self.image]).value
        vm.openTextEditor()
        vm.reset()
        XCTAssertTrue(vm.pages.isEmpty)
        XCTAssertFalse(vm.showsTextEditor)
    }

    // MARK: - Avoid list

    func testAvoidChipsKeepTheSameStoredText() {
        let vm = model([])
        vm.avoidingText = "vegan, peanuts"
        vm.addAvoid("Milk")
        vm.addAvoid("PEANUTS")
        XCTAssertEqual(defaults.string(forKey: ScanViewModel.avoidingDefaultsKey), "vegan, peanuts, Milk")
        vm.removeAvoid("vegan")
        XCTAssertEqual(vm.avoidingText, "peanuts, Milk")
        vm.toggleAvoid("milk")
        XCTAssertEqual(vm.avoiding, ["peanuts"])
        vm.toggleAvoid("tree nuts")
        XCTAssertTrue(vm.isAvoiding("Tree nuts"))
        vm.addAvoid("sesame, soy")
        XCTAssertEqual(vm.avoiding, ["peanuts", "tree nuts", "sesame", "soy"])
    }

    func testReloadPicksUpAvoidListSavedElsewhere() {
        let vm = model([])
        defaults.set("gluten, eggs", forKey: ScanViewModel.avoidingDefaultsKey)
        vm.reloadAvoiding()
        XCTAssertEqual(vm.avoiding, ["gluten", "eggs"])
    }
}
