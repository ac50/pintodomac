import XCTest
import PinTodoCore

final class StorageTests: XCTestCase {
    private var directory: URL!
    private var storage: Storage!

    private let sample = TodoList(day: "2026-12-09", todos: [
        Todo(title: "运动", isDaily: true, remindAt: at("2026-12-09 20:00"),
             dueAt: at("2026-12-09 21:00"), completedAt: at("2026-12-09 20:41")),
        Todo(title: "提交报销单"),
    ])

    override func setUp() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PinTodoTests-\(UUID().uuidString)")
        storage = Storage(directory: directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private var stateFile: URL { directory.appendingPathComponent("todos.json") }
    private var historyFile: URL { directory.appendingPathComponent("history.csv") }

    private func files() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    func testLoadReturnsNilWhenNoFile() {
        XCTAssertNil(storage.load())
        XCTAssertEqual(files(), [])
    }

    func testSaveThenLoadRoundTrips() throws {
        try storage.save(sample)
        XCTAssertEqual(storage.load(), sample)
    }

    func testSavedDayIsPlainString() throws {
        try storage.save(sample)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: stateFile)) as? [String: Any]
        XCTAssertEqual(json?["day"] as? String, "2026-12-09")
    }

    func testLoadMovesCorruptFileAside() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: stateFile)

        XCTAssertNil(storage.load())

        XCTAssertFalse(FileManager.default.fileExists(atPath: stateFile.path))
        let kept = files()
        XCTAssertEqual(kept.count, 1)
        XCTAssertTrue(kept.first?.hasPrefix("todos.corrupt-") ?? false)
        let bytes = try Data(contentsOf: directory.appendingPathComponent(kept.first ?? "missing"))
        XCTAssertEqual(bytes, Data("not json".utf8))
    }

    func testAppendHistoryCreatesFileWithBomAndHeader() throws {
        try storage.appendHistory(["a,b"])
        let expected = Data([0xEF, 0xBB, 0xBF]) + Data("日期,事项,类型,最晚完成,完成时间\na,b\n".utf8)
        XCTAssertEqual(try Data(contentsOf: historyFile), expected)
    }

    func testAppendHistoryDoesNotRepeatHeader() throws {
        try storage.appendHistory(["a,b"])
        try storage.appendHistory(["c"])
        let text = String(decoding: try Data(contentsOf: historyFile), as: UTF8.self)
        XCTAssertTrue(text.hasSuffix("a,b\nc\n"))
        XCTAssertEqual(text.components(separatedBy: "日期,事项").count, 2)
    }

    func testAppendHistoryIgnoresEmpty() throws {
        try storage.appendHistory([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: historyFile.path))
    }
}
