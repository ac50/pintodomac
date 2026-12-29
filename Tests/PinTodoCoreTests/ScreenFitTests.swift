import XCTest
import PinTodoCore

final class ScreenFitTests: XCTestCase {
    private let a = CGRect(x: 0, y: 0, width: 1440, height: 875)
    private let b = CGRect(x: 1440, y: 0, width: 1920, height: 1055)

    func testHomeIsTheAreaWithTheMostOverlap() {
        XCTAssertEqual(ScreenFit.home(of: CGRect(x: 1400, y: 100, width: 260, height: 320), among: [a, b]), 1)
    }

    func testHomeIsTheFirstAreaWhenNothingOverlaps() {
        XCTAssertEqual(ScreenFit.home(of: CGRect(x: 5000, y: 5000, width: 6, height: 64), among: [b, a]), 0)
    }

    func testHomeIsNilWithoutScreens() {
        XCTAssertNil(ScreenFit.home(of: .zero, among: []))
    }

    func testUndockedPanelOnAScreenStays() {
        let r = CGRect(x: 100, y: 100, width: 260, height: 320)
        XCTAssertEqual(ScreenFit.undocked(r, among: [a, b]), r)
    }

    func testUndockedPanelShowingFortyPointsStays() {
        let r = CGRect(x: 1400, y: 835, width: 260, height: 320)
        XCTAssertEqual(ScreenFit.undocked(r, among: [a]), r)
    }

    func testUndockedPanelOnAVanishedScreenMovesInside() {
        let moved = ScreenFit.undocked(CGRect(x: 5000, y: 300, width: 260, height: 320), among: [a])
        XCTAssertEqual(moved.size, CGSize(width: 260, height: 320))
        XCTAssertTrue(a.contains(moved))
    }

    func testUndockedPanelLargerThanTheAreaShrinks() {
        XCTAssertEqual(ScreenFit.undocked(CGRect(x: 5000, y: 0, width: 2000, height: 1200), among: [a]), a)
    }

    func testUndockedPanelWithoutScreensStays() {
        let r = CGRect(x: 5000, y: 300, width: 260, height: 320)
        XCTAssertEqual(ScreenFit.undocked(r, among: []), r)
    }
}
