import XCTest
@testable import LabelReader

final class OnboardingGateTests: XCTestCase {
    private let noEnv: [String: String] = [:]

    func testShowsOnFirstLaunchOnly() {
        XCTAssertTrue(OnboardingGate.shouldShow(seen: false, arguments: ["/app"], environment: noEnv))
        XCTAssertFalse(OnboardingGate.shouldShow(seen: true, arguments: ["/app"], environment: noEnv))
    }

    func testTestLaunchesNeverShowIt() {
        for arg in ["-SkipOnboarding", "-UseMockExplainer", "-InMemoryShelf", "-AskAIFakeOpener",
                    "-UITestSilentSpeech", "-UITestSomethingNew"] {
            XCTAssertFalse(OnboardingGate.shouldShow(seen: false, arguments: ["/app", arg], environment: noEnv), arg)
        }
        XCTAssertFalse(OnboardingGate.shouldShow(seen: false, arguments: ["/app"],
                                                 environment: ["XCTestConfigurationFilePath": "/x"]))
    }

    func testShowArgumentWins() {
        XCTAssertTrue(OnboardingGate.shouldShow(seen: true, arguments: ["/app", "-UseMockExplainer", "-ShowOnboarding"],
                                                environment: noEnv))
    }
}

@MainActor
final class AvoidListTextTests: XCTestCase {
    func testToggleAddsAndRemovesInSameFormatScanReads() {
        var text = ""
        text = AvoidListText.toggling("Peanuts", in: text)
        text = AvoidListText.toggling("Low sugar", in: text)
        XCTAssertEqual(text, "Peanuts, Low sugar")
        XCTAssertEqual(ScanViewModel.parseAvoiding(text), ["Peanuts", "Low sugar"])
        text = AvoidListText.toggling("peanuts", in: text)
        XCTAssertEqual(text, "Low sugar")
    }

    func testKeepsWhatWasTypedOnScan() {
        let typed = "vegan; kiwi\nmilk"
        XCTAssertTrue(AvoidListText.contains(typed, "Milk"))
        XCTAssertEqual(AvoidListText.toggling("Soy", in: typed), "vegan, kiwi, milk, Soy")
        XCTAssertEqual(AvoidListText.customItems(typed), ["kiwi"])
    }

    func testFreeTextAddsSeveralWithoutDuplicates() {
        XCTAssertEqual(AvoidListText.adding("mustard, Peanuts and kiwi", to: "peanuts"), "peanuts, mustard, kiwi")
        XCTAssertEqual(AvoidListText.adding("   ", to: "milk"), "milk")
    }
}
