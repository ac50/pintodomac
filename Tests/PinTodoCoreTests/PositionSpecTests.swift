import XCTest
import PinTodoCore

final class PositionSpecTests: XCTestCase {
    func testPositions() {
        runCases("positions.json") { c in
            switch try c.value("kind") as? String {
            case "between":
                let key = Position.between(try c.value("a") as? String, try c.value("b") as? String)
                XCTAssertEqual(key, try c.value("key") as? String, c.label)
                XCTAssertTrue(Position.isValid(key), c.label)
            case "compareIds":
                guard let a = UUID(uuidString: try c.value("a") as? String ?? ""),
                      let b = UUID(uuidString: try c.value("b") as? String ?? "") else {
                    throw SpecError(description: "a or b is not an id")
                }
                XCTAssertEqual(Position.idLess(a, b), try c.value("less") as? Bool, c.label)
            case let kind:
                throw SpecError(description: "unknown kind \(kind ?? "nil")")
            }
        }
    }

    func testKeysCompareByBytes() {
        XCTAssertTrue(Position.less("Z", "a"))
        XCTAssertTrue(Position.less("V", "VV"))
        XCTAssertFalse(Position.less("a", "a"))
    }

    func testValidKeys() {
        XCTAssertTrue(Position.isValid("a0V"))
        XCTAssertFalse(Position.isValid(""))
        XCTAssertFalse(Position.isValid("a0"))
        XCTAssertFalse(Position.isValid("a-b"))
    }
}
