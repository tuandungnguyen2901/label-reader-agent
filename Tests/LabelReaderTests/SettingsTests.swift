import SwiftUI
import XCTest
@testable import LabelReader

final class TextSizeTests: XCTestCase {
    func testZeroStepFollowsSystem() {
        XCTAssertEqual(TextSize.adjusted(.large, step: 0), .large)
        XCTAssertEqual(TextSize.adjusted(.accessibility2, step: 0), .accessibility2)
    }

    func testStepsMoveUpAndDown() {
        XCTAssertEqual(TextSize.adjusted(.large, step: 1), .xLarge)
        XCTAssertEqual(TextSize.adjusted(.large, step: 2), .xxLarge)
        XCTAssertEqual(TextSize.adjusted(.large, step: -1), .medium)
        XCTAssertEqual(TextSize.adjusted(.xxxLarge, step: 1), .accessibility1)
    }

    func testClampsAtSmallestAndLargestSize() {
        XCTAssertEqual(TextSize.adjusted(.xSmall, step: -3), .xSmall)
        XCTAssertEqual(TextSize.adjusted(.accessibility5, step: 5), .accessibility5)
        XCTAssertEqual(TextSize.adjusted(.accessibility4, step: 5), .accessibility5)
    }

    func testStepIsClampedToRange() {
        XCTAssertEqual(TextSize.clamp(99), TextSize.stepRange.upperBound)
        XCTAssertEqual(TextSize.clamp(-99), TextSize.stepRange.lowerBound)
        XCTAssertEqual(TextSize.adjusted(.xSmall, step: 99), TextSize.adjusted(.xSmall, step: 5))
    }

    func testCanShrinkAndGrow() {
        XCTAssertTrue(TextSize.canShrink(.large, step: 0))
        XCTAssertTrue(TextSize.canGrow(.large, step: 0))
        XCTAssertFalse(TextSize.canShrink(.large, step: TextSize.stepRange.lowerBound))
        XCTAssertFalse(TextSize.canGrow(.large, step: TextSize.stepRange.upperBound))
        XCTAssertFalse(TextSize.canShrink(.xSmall, step: 0), "Already the smallest size")
        XCTAssertFalse(TextSize.canGrow(.accessibility5, step: 0), "Already the largest size")
    }

    func testDescribe() {
        XCTAssertEqual(TextSize.describe(step: 0), "Standard")
        XCTAssertEqual(TextSize.describe(step: 1), "1 step larger")
        XCTAssertEqual(TextSize.describe(step: 3), "3 steps larger")
        XCTAssertEqual(TextSize.describe(step: -1), "1 step smaller")
        XCTAssertEqual(TextSize.describe(step: -2), "2 steps smaller")
    }
}

@MainActor
final class ExplainerSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "ExplainerSettingsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func make(onChange: @escaping @MainActor (ExplainerConfig) -> Void = { _ in }) -> ExplainerSettings {
        ExplainerSettings(defaults: defaults, infoDictionary: [:], arguments: [], onChange: onChange)
    }

    func testDefaultsToSampleAnswersWithoutURL() {
        let settings = make()
        XCTAssertTrue(settings.config.useMock)
        XCTAssertEqual(settings.status, "Using sample answers (offline)")
    }

    func testSavingValidURLSwitchesToProxy() {
        var applied: [ExplainerConfig] = []
        let settings = make { applied.append($0) }
        settings.proxyURLText = "  https://proxy.example.com  "
        settings.saveProxyURL()
        XCTAssertEqual(settings.message, "Saved.")
        XCTAssertEqual(defaults.string(forKey: ExplainerConfig.proxyURLDefaultsKey), "https://proxy.example.com")
        XCTAssertEqual(applied.last?.useMock, false)
        XCTAssertEqual(applied.last?.proxyURL?.host, "proxy.example.com")
        XCTAssertEqual(settings.status, "Using your proxy: proxy.example.com")
    }

    func testInvalidURLIsNotSaved() {
        var applied = 0
        let settings = make { _ in applied += 1 }
        settings.proxyURLText = "http://proxy.example.com"
        settings.saveProxyURL()
        XCTAssertEqual(settings.message, "Use an https:// address.")
        XCTAssertNil(defaults.string(forKey: ExplainerConfig.proxyURLDefaultsKey))
        XCTAssertEqual(applied, 0)
        XCTAssertTrue(settings.config.useMock)
    }

    func testEmptyURLClears() {
        defaults.set("https://proxy.example.com", forKey: ExplainerConfig.proxyURLDefaultsKey)
        let settings = make()
        XCTAssertEqual(settings.proxyURLText, "https://proxy.example.com")
        settings.proxyURLText = "   "
        settings.saveProxyURL()
        XCTAssertEqual(settings.message, "Cleared.")
        XCTAssertNil(defaults.string(forKey: ExplainerConfig.proxyURLDefaultsKey))
        XCTAssertTrue(settings.config.useMock)
    }

    func testDemoModeForcesMockAndPersists() {
        defaults.set("https://proxy.example.com", forKey: ExplainerConfig.proxyURLDefaultsKey)
        var applied: [ExplainerConfig] = []
        let settings = make { applied.append($0) }
        XCTAssertFalse(settings.config.useMock)
        settings.demoMode = true
        XCTAssertTrue(defaults.bool(forKey: ExplainerConfig.demoModeDefaultsKey))
        XCTAssertEqual(applied.last?.useMock, true)
        XCTAssertEqual(make().demoMode, true, "Persists across launches")
    }

    func testScanModelUsesSwappedExplainer() async throws {
        let model = ScanViewModel(explainer: MockExplainer(failure: .offline), defaults: defaults)
        let settings = make { model.explainer = $0.makeExplainer() }
        settings.demoMode = true
        model.labelText = "Ingredients: water, sugar"
        model.analyze()
        for _ in 0..<100 where model.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(model.analysis, "The new mock answers instead of the failing one")
    }
}
