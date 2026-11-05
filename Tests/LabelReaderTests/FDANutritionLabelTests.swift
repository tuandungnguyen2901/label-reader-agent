import UIKit
import XCTest
@testable import LabelReader

/// Real-image tests with the FDA's sample Nutrition Facts labels (Fixtures/FDA, see SOURCE.md there).
///
/// All four images show the same label in four styles. Assertions allow for OCR spacing and case
/// ("160mg" / "160 mg"), never for wrong numbers.
@MainActor
final class FDANutritionLabelTests: XCTestCase {

    enum Style: String, CaseIterable {
        case plain, color, annotated, explained
        var fileName: String { "fda-nutrition-label-\(rawValue)" }
    }

    /// Vision is slow-ish, so each image is read once per test run.
    private static var linesCache: [Style: [String]] = [:]

    private func image(_ style: Style) throws -> UIImage {
        let bundle = Bundle(for: FDANutritionLabelTests.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: style.fileName, withExtension: "png")
                ?? bundle.url(forResource: style.fileName, withExtension: "png", subdirectory: "Fixtures/FDA"),
            "\(style.fileName).png is missing from the test bundle")
        return try XCTUnwrap(UIImage(contentsOfFile: url.path))
    }

    private func lines(_ style: Style) async throws -> [String] {
        if let cached = Self.linesCache[style] { return cached }
        let image = try image(style)
        let cgImage = try XCTUnwrap(image.cgImage)
        let lines = try await VisionTextRecognizer().recognizeLines(in: cgImage, orientation: .up)
        Self.linesCache[style] = lines
        return lines
    }

    /// Known OCR misses stay visible, but a newer Vision that reads them right won't fail the test.
    private static var nonStrict: XCTExpectedFailure.Options {
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        return options
    }

    /// Lowercased, with all whitespace runs turned into one space.
    private func flat(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "160mg", "160 mg", "160 MG" all count.
    private func containsAmount(_ text: String, _ number: String, _ unit: String) -> Bool {
        flat(text).replacingOccurrences(of: " ", with: "").contains(number + unit)
    }

    // MARK: - OCR

    func testVisionReadsKeyLinesInEveryStyle() async throws {
        for style in Style.allCases {
            let lines = try await lines(style)
            print("FDA OCR [\(style.rawValue)]: \(lines)")
            let text = flat(lines.joined(separator: " "))
            for expected in ["nutrition facts", "sodium", "160", "added sugars"] {
                XCTAssertTrue(text.contains(expected), "\(style): missing \"\(expected)\" in \(text)")
            }
            XCTAssertTrue(text.contains("servings per container"), "\(style): \(text)")
        }
    }

    // MARK: - Cleaner

    func testCleanerFindsNoIngredientsAndKeepsTheNutritionBlock() async throws {
        for style in Style.allCases {
            let cleaned = OCRTextCleaner.clean(lines: try await lines(style))
            XCTAssertEqual(cleaned.ingredientText, "", "\(style): brand or caption text isn't ingredients")
            XCTAssertTrue(cleaned.isNutritionOnly, "\(style)")
            let block = cleaned.nutritionText
            for nutrient in ["total fat", "saturated fat", "sodium", "total sugars", "added sugars", "calcium", "potassium"] {
                XCTAssertTrue(flat(block).contains(nutrient), "\(style): missing \(nutrient) in \(block)")
            }
            if style == .explained {
                // With the paragraphs beside it, Vision (iOS 26.3 simulator) skips the "Protein 3g" and
                // "Vitamin D 2mcg" lines of this style. Kept visible here; not a cleaner bug.
                XCTExpectFailure("Vision drops Protein on the explained style", options: Self.nonStrict) {
                    XCTAssertTrue(flat(block).contains("protein"), "\(style): \(block)")
                }
            } else {
                XCTAssertTrue(flat(block).contains("protein"), "\(style): missing protein in \(block)")
            }
            XCTAssertTrue(containsAmount(block, "160", "mg"), "\(style): \(block)")
            XCTAssertFalse(flat(block).contains("u.s. food & drug"), "\(style): the header above the panel stays out")
            if style == .explained {
                XCTAssertFalse(flat(block).contains("percent daily value"), "captions left of the panel stay out")
            }
        }
    }

    // MARK: - Mock nutrition

    func testMockNutritionReadsThePrintedNumbers() async throws {
        for style in Style.allCases {
            let block = OCRTextCleaner.clean(lines: try await lines(style)).nutritionText
            let facts = try XCTUnwrap(MockNutrition.extract(from: block), "\(style): \(block)")
            XCTAssertEqual(facts.sodiumMg, 160, "\(style)")
            XCTAssertEqual(facts.saturatedFatG, 1, "\(style)")
            XCTAssertEqual(facts.addedSugarG, 10, "\(style): Includes 10g Added Sugars, not Total Sugars 12g")
            XCTAssertNil(facts.caffeineMg, "\(style): no caffeine is printed")
            XCTAssertTrue(facts.statedAdditives.isEmpty, "\(style)")
            if style == .plain {
                // Vision (iOS 26.3 simulator) reads the thin "8" of this style as "3" ("3 servings per
                // container"); upscaling, no language correction and revision 3 don't help. The mock reports
                // what OCR printed, and the user can fix servings in Purchased. Kept visible, not faked.
                XCTExpectFailure("Vision reads 8 servings as 3 on the plain style", options: Self.nonStrict) {
                    XCTAssertEqual(facts.servingsPerPack, 8, "\(style): \(block)")
                }
            } else {
                XCTAssertEqual(facts.servingsPerPack, 8, "\(style): \(block)")
            }
            let size = flat(facts.servingSize ?? "")
            XCTAssertTrue(size.contains("2/3 cup"), "\(style): \(size)")
            XCTAssertTrue(size.replacingOccurrences(of: " ", with: "").contains("55g"), "\(style): \(size)")
        }
    }

    // MARK: - Recognizer and Scan

    func testNutritionOnlyPhotoThrowsSpecificError() async throws {
        for style in Style.allCases {
            do {
                _ = try await VisionTextRecognizer().readLabel(from: try image(style))
                XCTFail("\(style): expected nutritionOnly")
            } catch let OCRError.nutritionOnly(nutritionText) {
                XCTAssertTrue(containsAmount(nutritionText, "160", "mg"), "\(style): \(nutritionText)")
            }
        }
        XCTAssertEqual(OCRError.nutritionOnly(nutritionText: "").errorDescription,
                       "This looks like the Nutrition Facts panel. Take a photo of the ingredient list too.")
    }

    func testIngredientsPlusPanelReachTheExplainerAndPurchasedNumbers() async throws {
        let visionLines = try await lines(.color)
        let panel = Array(visionLines.drop { !$0.lowercased().contains("nutrition facts") })
        XCTAssertFalse(panel.isEmpty)
        let recognizer = StubTextRecognizer(
            lines: ["INGREDIENTS: Whole grain oats, sugar,", "salt.", "Contains: wheat."] + panel)
        let explainer = RecordingExplainer()
        let suite = "FDANutritionLabelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = ScanViewModel(explainer: explainer, recognizer: recognizer, defaults: defaults)

        let data = try XCTUnwrap(try image(.color).pngData())
        await vm.readPhoto { data }.value

        XCTAssertFalse(vm.labelText.lowercased().contains("sodium"), "The editor keeps only the ingredient text")
        let requests = await explainer.requests
        let sent = try XCTUnwrap(requests.last?.labelText)
        let sections = sent.components(separatedBy: "\n\nNutrition Facts:\n")
        XCTAssertEqual(sections.count, 2, sent)
        XCTAssertTrue(sections[0].hasPrefix("Ingredients: Whole grain oats, sugar, salt."), sent)
        XCTAssertTrue(sections[0].contains("Contains: wheat."), sent)
        XCTAssertTrue(containsAmount(sections[1], "160", "mg"), sent)
        XCTAssertTrue(flat(sections[1]).contains("includes 10g added sugars"), sent)

        let analysis = try XCTUnwrap(vm.analysis)
        XCTAssertEqual(analysis.ingredients.map(\.name.localizedLowercase), ["whole grain oats", "sugar", "salt"],
                       "The Nutrition Facts section isn't read as ingredients")
        let n = try XCTUnwrap(analysis.nutrition)
        XCTAssertEqual(n.servingsPerPack, 8)
        XCTAssertEqual(n.addedSugarG, 10)
        XCTAssertEqual(n.sodiumMg, 160)
        XCTAssertEqual(n.saturatedFatG, 1)
        XCTAssertNil(n.caffeineMg)
    }

    func testPanelPhotoThenIngredientPhotoKeepsTheNumbers() async throws {
        let recognizer = SequenceRecognizer(answers: [
            try await lines(.explained),
            ["Ingredients: oats, honey, salt."],
        ])
        let suite = "FDANutritionLabelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = ScanViewModel(explainer: MockExplainer(), recognizer: recognizer, defaults: defaults)
        let data = try XCTUnwrap(try image(.explained).pngData())

        await vm.readPhoto { data }.value
        XCTAssertEqual(vm.errorMessage, OCRError.nutritionOnly(nutritionText: "").errorDescription)
        XCTAssertNotNil(vm.photoNutritionText, "The panel is kept for the ingredient photo")
        XCTAssertNil(vm.analysis)

        await vm.readPhoto { data }.value
        XCTAssertEqual(vm.analysis?.ingredients.map(\.name.localizedLowercase), ["oats", "honey", "salt"])
        XCTAssertEqual(vm.analysis?.nutrition?.sodiumMg, 160)
        XCTAssertEqual(vm.analysis?.nutrition?.addedSugarG, 10)

        vm.reset()
        XCTAssertNil(vm.photoNutritionText)
    }
}

/// Wraps MockExplainer and records what was sent.
private actor RecordingExplainer: LabelExplainer {
    private(set) var requests: [ExplainRequest] = []

    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        requests.append(request)
        return try await MockExplainer().explain(request)
    }
}

/// Returns a different set of lines on each call.
private final class SequenceRecognizer: TextRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [[String]]

    init(answers: [[String]]) { self.answers = answers }

    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        lock.withLock { answers.isEmpty ? [] : answers.removeFirst() }
    }
}
