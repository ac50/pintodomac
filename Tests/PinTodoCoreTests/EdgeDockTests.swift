import XCTest
import PinTodoCore

final class EdgeDockTests: XCTestCase {
    /// A screen area that does not start at zero: x 100...1100, y 50...850.
    private let area = CGRect(x: 100, y: 50, width: 1000, height: 800)

    private func dock(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 260, _ height: CGFloat = 320) -> EdgeDock {
        EdgeDock(panel: CGRect(x: x, y: y, width: width, height: height), in: area)
    }

    func testDocksLeftWhenThePanelIsInTheLeftHalf() {
        let d = dock(200, 300)
        XCTAssertEqual(d.side, .left)
        XCTAssertEqual(d.panel, CGRect(x: 100, y: 300, width: 260, height: 320))
        XCTAssertEqual(d.strip, CGRect(x: 100, y: 556, width: 6, height: 64))
    }

    func testDocksRightWhenThePanelIsInTheRightHalf() {
        let d = dock(700, 300)
        XCTAssertEqual(d.side, .right)
        XCTAssertEqual(d.panel, CGRect(x: 840, y: 300, width: 260, height: 320))
        XCTAssertEqual(d.strip, CGRect(x: 1094, y: 556, width: 6, height: 64))
    }

    func testPanelCentredOnTheAreaDocksRight() {
        XCTAssertEqual(dock(470, 300).side, .right)
    }

    func testPanelOutsideTheAreaIsBroughtInside() {
        XCTAssertEqual(dock(-500, 2000).panel, CGRect(x: 100, y: 530, width: 260, height: 320))
        XCTAssertEqual(dock(-500, 2000).strip, CGRect(x: 100, y: 786, width: 6, height: 64))
        XCTAssertEqual(dock(2000, -900).panel, CGRect(x: 840, y: 50, width: 260, height: 320))
    }

    func testPanelLargerThanTheAreaIsShrunkToFit() {
        let d = dock(0, 0, 1500, 1200)
        XCTAssertEqual(d.panel, CGRect(x: 100, y: 50, width: 1000, height: 800))
        XCTAssertEqual(d.strip, CGRect(x: 1094, y: 786, width: 6, height: 64))
    }

    func testDockingADockedPanelChangesNothing() {
        for d in [dock(200, 300), dock(700, 300)] {
            XCTAssertEqual(EdgeDock(panel: d.panel, in: area), d)
        }
    }
}

final class EdgeStayTests: XCTestCase {
    /// Offsets are multiples of a quarter second, which a Date holds exactly.
    private func t(_ seconds: TimeInterval) -> Date { at("2026-12-10 09:00:00").addingTimeInterval(seconds) }

    func testStaysOpenWhileThePointerIsInside() {
        var stay = EdgeStay(armed: true)
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(60)))
    }

    func testClosesHalfASecondAfterThePointerLeaves() {
        var stay = EdgeStay(armed: true)
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0.25)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(0.5)))
    }

    func testComingBackInsideStartsTheDelayAgain() {
        var stay = EdgeStay(armed: true)
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(0.25)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0.5)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0.75)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(1)))
    }

    func testBusyKeepsItOpenAndStartsTheDelayAgain() {
        var stay = EdgeStay(armed: true)
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: true, at: t(1)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(2)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(2.25)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(2.5)))
    }

    func testOpenedByAnAlertWaitsForThePointerToComeIn() {
        var stay = EdgeStay(armed: false)
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(60)))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(61)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(62)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(62.5)))
    }

    func testOpenedOnItsOwnClosesAtItsLimit() {
        var stay = EdgeStay(armed: false, until: t(10))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(9.75)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(10)))
    }

    func testThePointerComingInLiftsTheLimit() {
        var stay = EdgeStay(armed: false, until: t(10))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(5)))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(12)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(12.25)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(12.75)))
    }

    func testBusyHoldsItPastTheLimit() {
        var stay = EdgeStay(armed: false, until: t(10))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(0)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: true, at: t(10)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(11)))
    }

    func testAMenuGivesThePointerTimeToComeBack() {
        var stay = EdgeStay(armed: true)
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(0)))
        stay.menuClosed(at: t(5))
        // A copy for the second half: the menu opened the settings, which keep the panel busy for a while.
        var settings = stay

        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(5.25)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(7.75)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(8)))

        for quarter in 0...19 {
            XCTAssertFalse(settings.shouldClose(inside: false, busy: true, at: t(5.25 + Double(quarter) / 4)))
        }
        XCTAssertFalse(settings.shouldClose(inside: false, busy: false, at: t(10.25)))
        XCTAssertFalse(settings.shouldClose(inside: false, busy: false, at: t(10.5)))
        XCTAssertTrue(settings.shouldClose(inside: false, busy: false, at: t(10.75)))
    }

    func testComingBackEndsTheTimeAMenuGives() {
        var stay = EdgeStay(armed: true)
        stay.menuClosed(at: t(5))
        XCTAssertFalse(stay.shouldClose(inside: true, busy: false, at: t(5.25)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(5.5)))
        XCTAssertTrue(stay.shouldClose(inside: false, busy: false, at: t(6)))
    }

    func testAMenuDoesNotCutAnAlertShort() {
        var stay = EdgeStay(armed: false)
        stay.menuClosed(at: t(1))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(1.25)))
        XCTAssertFalse(stay.shouldClose(inside: false, busy: false, at: t(60)))
    }
}
