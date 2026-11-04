import XCTest
@testable import LabelReader

final class ScaffoldTests: XCTestCase {
    func testAppModuleLoads() {
        // Confirms the test bundle links against the app module.
        _ = RootView()
        XCTAssertTrue(true)
    }
}
