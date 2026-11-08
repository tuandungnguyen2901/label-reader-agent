import XCTest
@testable import LabelReader

final class TextWrapTests: XCTestCase {
    private let nb = TextWrap.noBreakSpace

    func testNumberStaysWithTheWordAfterIt() {
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("5 ingredients, listed from most to least. 2 worth knowing about."),
                       "5\(nb)ingredients, listed from most to least. 2\(nb)worth knowing about.")
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("400 of 2,300 mg"), "400\(nb)of 2,300\(nb)mg")
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("1.5 servings"), "1.5\(nb)servings")
    }

    func testFluidOuncesStayTogether() {
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("Serving: 8 fl oz (240 mL)"), "Serving: 8\(nb)fl\(nb)oz (240\(nb)mL)")
    }

    func testTextWithoutNumbersIsUnchanged() {
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("Cocoa processed with alkali"), "Cocoa processed with alkali")
        XCTAssertEqual(TextWrap.keepingNumbersWithUnits("Red 40, salt"), "Red 40, salt")
    }

    func testLastTwoWordsStayTogether() {
        XCTAssertEqual(TextWrap.withoutOrphan("You can change this later on the Scan tab."),
                       "You can change this later on the Scan\(nb)tab.")
        XCTAssertEqual(TextWrap.withoutOrphan("Short text"), "Short text", "Short texts are left alone")
        XCTAssertEqual(TextWrap.withoutOrphan("A long sentence that ends with incomprehensibilities"),
                       "A long sentence that ends with incomprehensibilities", "Long last words can wrap alone")
    }

    func testTagStaysWithAShortLastWord() {
        XCTAssertEqual(TextWrap.tagged("sugar", "avoiding"), "sugar\(nb)·\(nb)avoiding")
        XCTAssertEqual(TextWrap.tagged("Enzyme modified egg yolks (egg yolks, salt, phospholipase)", "avoiding"),
                       "Enzyme modified egg yolks (egg yolks, salt, phospholipase) ·\(nb)avoiding")
    }
}
