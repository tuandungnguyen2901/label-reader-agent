import XCTest
@testable import LabelReader

/// Explainer whose answer the test controls, to check ordering and stale results.
private actor GatedExplainer: LabelExplainer {
    private var continuations: [CheckedContinuation<LabelAnalysis, Error>] = []
    private(set) var requests: [ExplainRequest] = []

    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        requests.append(request)
        return try await withCheckedThrowingContinuation { continuations.append($0) }
    }

    var pending: Int { continuations.count }

    func resolve(_ index: Int, with result: Result<LabelAnalysis, Error>) {
        continuations[index].resume(with: result)
    }
}

private struct WeirdError: Error {}

@MainActor
final class ScanViewModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "ScanViewModelTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func sample(_ headline: String = "Sample") -> LabelAnalysis {
        LabelAnalysis(headline: headline, summary: "S.", verdict: .okay, allergens: [], ingredients: [])
    }

    private func waitForPending(_ explainer: GatedExplainer, _ count: Int) async {
        for _ in 0..<200 {
            if await explainer.pending >= count { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("explainer never got \(count) requests")
    }

    func testStartsIdle() {
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        XCTAssertEqual(vm.state, .idle)
        XCTAssertFalse(vm.canAnalyze)
        XCTAssertNil(vm.analysis)
        XCTAssertNil(vm.errorMessage)
    }

    func testEmptyTextShowsFriendlyErrorWithoutCallingExplainer() async {
        let explainer = GatedExplainer()
        let vm = ScanViewModel(explainer: explainer, defaults: defaults)
        vm.labelText = "   \n "
        XCTAssertFalse(vm.canAnalyze)
        await vm.analyze().value
        XCTAssertEqual(vm.errorMessage, ExplainerError.emptyLabel.errorDescription)
        let count = await explainer.requests.count
        XCTAssertEqual(count, 0)
    }

    func testSuccessGoesLoadingThenResult() async {
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        vm.labelText = "Ingredients: water, sugar, salt"
        XCTAssertTrue(vm.canAnalyze)
        let task = vm.analyze()
        XCTAssertEqual(vm.state, .loading)
        XCTAssertTrue(vm.isLoading)
        XCTAssertFalse(vm.canAnalyze)
        await task.value
        let analysis = try? XCTUnwrap(vm.analysis)
        XCTAssertEqual(analysis?.ingredients.map(\.name.localizedLowercase), ["water", "sugar", "salt"])
    }

    func testExplainerErrorShowsItsFriendlyMessage() async {
        let vm = ScanViewModel(explainer: MockExplainer(failure: .offline), defaults: defaults)
        vm.labelText = "sugar"
        await vm.analyze().value
        XCTAssertEqual(vm.state, .error(ExplainerError.offline.errorDescription!))
    }

    func testUnknownErrorShowsGenericMessage() async {
        let explainer = GatedExplainer()
        let vm = ScanViewModel(explainer: explainer, defaults: defaults)
        vm.labelText = "sugar"
        let task = vm.analyze()
        await waitForPending(explainer, 1)
        await explainer.resolve(0, with: .failure(WeirdError()))
        await task.value
        XCTAssertEqual(vm.errorMessage, ScanViewModel.genericError)
    }

    func testSendsTrimmedTextAndParsedAvoidList() async {
        let explainer = GatedExplainer()
        let vm = ScanViewModel(explainer: explainer, defaults: defaults)
        vm.labelText = "  sugar, peanuts  "
        vm.avoidingText = "Vegan, peanuts and low sugar; vegan"
        let task = vm.analyze()
        await waitForPending(explainer, 1)
        let request = await explainer.requests.first
        XCTAssertEqual(request, ExplainRequest(labelText: "sugar, peanuts", avoiding: ["Vegan", "peanuts", "low sugar"]))
        await explainer.resolve(0, with: .success(sample()))
        await task.value
    }

    func testParseAvoidingHandlesSeparatorsAndBlanks() {
        XCTAssertEqual(ScanViewModel.parseAvoiding(""), [])
        XCTAssertEqual(ScanViewModel.parseAvoiding(" , ;\n"), [])
        XCTAssertEqual(ScanViewModel.parseAvoiding("gluten\nDairy, dairy"), ["gluten", "Dairy"])
        XCTAssertEqual(ScanViewModel.parseAvoiding("peanuts AND soy"), ["peanuts", "soy"])
    }

    func testAvoidListPersists() {
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        vm.avoidingText = "peanuts"
        let again = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        XCTAssertEqual(again.avoidingText, "peanuts")
    }

    func testNewerRequestWinsOverStaleAnswer() async {
        let explainer = GatedExplainer()
        let vm = ScanViewModel(explainer: explainer, defaults: defaults)
        vm.labelText = "first"
        let first = vm.analyze()
        await waitForPending(explainer, 1)
        vm.labelText = "second"
        let second = vm.analyze()
        await waitForPending(explainer, 2)
        await explainer.resolve(1, with: .success(sample("Second")))
        await second.value
        await explainer.resolve(0, with: .success(sample("First")))
        await first.value
        XCTAssertEqual(vm.analysis?.headline, "Second")
    }

    func testCancelReturnsToIdleAndIgnoresLateAnswer() async {
        let explainer = GatedExplainer()
        let vm = ScanViewModel(explainer: explainer, defaults: defaults)
        vm.labelText = "sugar"
        let task = vm.analyze()
        await waitForPending(explainer, 1)
        vm.cancel()
        XCTAssertEqual(vm.state, .idle)
        await explainer.resolve(0, with: .success(sample()))
        await task.value
        XCTAssertEqual(vm.state, .idle)
    }

    func testCancelledErrorDoesNotShowAnError() async {
        let vm = ScanViewModel(explainer: MockExplainer(failure: .cancelled), defaults: defaults)
        vm.labelText = "sugar"
        await vm.analyze().value
        XCTAssertNotEqual(vm.errorMessage, ExplainerError.cancelled.errorDescription)
    }

    func testDismissKeepsTextAndResetClearsIt() async {
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        vm.labelText = "sugar"
        vm.avoidingText = "soy"
        await vm.analyze().value
        XCTAssertNotNil(vm.analysis)
        vm.dismissResult()
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.labelText, "sugar")
        vm.reset()
        XCTAssertEqual(vm.labelText, "")
        XCTAssertEqual(vm.avoidingText, "soy")
    }

    func testRetryAfterErrorCanSucceed() async {
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        await vm.analyze().value
        XCTAssertNotNil(vm.errorMessage)
        vm.labelText = "sugar"
        await vm.analyze().value
        XCTAssertNotNil(vm.analysis)
    }
}
