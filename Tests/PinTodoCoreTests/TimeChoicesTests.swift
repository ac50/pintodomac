import XCTest
@testable import PinTodoCore

final class TimeChoicesTests: XCTestCase {
    func testHoursAreZeroToTwentyThree() {
        XCTAssertEqual(TimeChoices.hours, Array(0...23))
    }

    // The day calendar. The Mac's graphical date picker turns its page by moving its date to the same day of the
    // next or previous month; that must not pick the day.

    func testTurningToTheNextMonthThenPickingADay() {
        let value = at("2026-12-19 18:07")
        var page = TimeChoices.CalendarPage(showing: value)
        XCTAssertNil(page.select(at("2027-01-19 18:07"), calendar: cal))
        XCTAssertEqual(page.shown, at("2027-01-19 18:07"))
        let day = page.select(at("2027-01-05 18:07"), calendar: cal)
        XCTAssertEqual(day, at("2027-01-05 18:07"))
        XCTAssertEqual(TimeChoices.setting(day: day!, of: value, calendar: cal), at("2027-01-05 18:07"))
    }

    func testTurningBackAMonth() {
        var page = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertNil(page.select(at("2026-11-19 18:07"), calendar: cal))
        XCTAssertEqual(page.shown, at("2026-11-19 18:07"))
    }

    func testTurningToAShorterMonthLandsOnItsLastDay() {
        var page = TimeChoices.CalendarPage(showing: at("2027-01-31 09:00"))
        XCTAssertNil(page.select(at("2027-02-28 09:00"), calendar: cal))
        XCTAssertNil(page.select(at("2027-03-28 09:00"), calendar: cal))
        XCTAssertEqual(page.shown, at("2027-03-28 09:00"))
    }

    func testADayOfTheShownMonthIsPicked() {
        var page = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(page.select(at("2026-12-05 18:07"), calendar: cal), at("2026-12-05 18:07"))
        var again = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(again.select(at("2026-12-19 18:07"), calendar: cal), at("2026-12-19 18:07"))
    }

    func testAnotherDayOfAnotherMonthIsPicked() {
        // An arrow key past the end of the month, or a picker that turns its page without moving its date.
        var page = TimeChoices.CalendarPage(showing: at("2026-12-31 18:07"))
        XCTAssertEqual(page.select(at("2027-01-01 18:07"), calendar: cal), at("2027-01-01 18:07"))
        var other = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(other.select(at("2027-01-05 18:07"), calendar: cal), at("2027-01-05 18:07"))
    }
}
