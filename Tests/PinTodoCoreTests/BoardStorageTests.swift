import XCTest
import PinTodoCore

final class BoardStorageTests: XCTestCase {
    private var directory: URL!
    private var storage: Storage!

    private let todoId = UUID()

    private func makeBoard() -> Board {
        var todo = Todo(id: todoId, title: "运动", remindAt: nil)
        todo.stamps[.title] = 1797036000123
        todo.pending = [.title]
        todo.rejected = true
        let late = DayResult(todoId: todoId, day: "2025-12-31", title: "运动", isDaily: true, urgency: 2,
                             importance: 2, remindAt: nil, dueAt: nil, completedAt: at("2025-12-31 20:00"))
        let early = DayResult(todoId: todoId, day: "2026-01-01", title: "运动", isDaily: true, urgency: 2,
                              importance: 2, remindAt: at("2026-01-01 20:00"), dueAt: nil, completedAt: nil)
        let state = DeviceState(deviceId: "D1", epoch: "e1", lastSeq: 12, clock: 1797036000123,
                                lastClosedDay: "2025-12-31")
        return Board(todos: [todo], results: [late, early], state: state)
    }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PinTodoTests-\(UUID().uuidString)")
        storage = Storage(directory: directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    private func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    private func write(_ text: String, to name: String) throws {
        try Data(text.utf8).write(to: url(name))
    }

    private func readText(_ name: String) throws -> String {
        try String(contentsOf: url(name), encoding: .utf8)
    }

    private func readJSON(_ name: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url(name)))
        return try XCTUnwrap(object as? [String: Any])
    }

    func testLoadBoardIsEmptyWithoutFiles() {
        XCTAssertEqual(storage.loadBoard(), Board())
        XCTAssertEqual(files(), [])
    }

    func testSaveThenLoadRoundTrips() throws {
        let board = makeBoard()
        try storage.save(board, over: nil)
        XCTAssertEqual(files(), ["results-2025.json", "results-2026.json", "state.json", "todos.json"])
        XCTAssertEqual(storage.loadBoard(), board)
    }

    func testFilesAreVersionTwoWithExplicitNulls() throws {
        try storage.save(makeBoard(), over: nil)
        let file = try readJSON("todos.json")
        XCTAssertEqual(file["version"] as? Int, 2)
        let first = try XCTUnwrap((file["todos"] as? [[String: Any]])?.first)
        XCTAssertTrue(first["remindAt"] is NSNull)
        XCTAssertNotNil(first["pending"])
    }

    func testSaveWritesOnlyChangedFiles() throws {
        let board = makeBoard()
        try storage.save(board, over: nil)
        try FileManager.default.removeItem(at: url("results-2025.json"))
        var changed = board
        changed.results[1].title = "跑步"
        changed.state.lastSeq = 13
        try storage.save(changed, over: board)

        XCTAssertEqual(files(), ["results-2026.json", "state.json", "todos.json"])
        XCTAssertTrue(try readText("results-2026.json").contains("跑步"))
        XCTAssertEqual(try readJSON("state.json")["lastSeq"] as? Int, 13)
    }

    func testSaveWritesTodosFileWhenItIsMissing() throws {
        let board = makeBoard()
        try storage.save(board, over: nil)
        try FileManager.default.removeItem(at: url("todos.json"))
        try storage.save(board, over: board)
        XCTAssertTrue(files().contains("todos.json"))
    }

    func testV1FilesAreRenamed() throws {
        try write("{\"day\":\"2026-12-09\",\"todos\":[]}", to: "todos.json")
        try write("x", to: "history.csv")
        XCTAssertEqual(storage.loadBoard().todos, [])
        XCTAssertEqual(files(), ["history.v1.csv", "todos.v1.json"])
    }

    func testCorruptTodosFileIsMovedAsideAndSyncStartsOver() throws {
        try write("{\"deviceId\":\"D1\",\"epoch\":\"e1\",\"lastSeq\":12,\"clock\":0,\"lastClosedDay\":\"2026-12-10\"}",
                  to: "state.json")
        try write("not json", to: "todos.json")
        let board = storage.loadBoard()
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertNil(board.state.epoch)
        XCTAssertEqual(board.state.lastClosedDay, "2026-12-10")
        XCTAssertEqual(board.state.deviceId, "D1")
        let corrupt = files().filter { $0.hasPrefix("todos.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertEqual(corrupt.count, 1)
        XCTAssertEqual(try readText(corrupt[0]), "not json")
        XCTAssertFalse(files().contains("todos.json"))
    }

    func testMissingTodosFileStartsSyncOver() throws {
        try write("{\"deviceId\":\"D1\",\"epoch\":\"e1\",\"lastSeq\":12,\"clock\":0,\"lastClosedDay\":null}",
                  to: "state.json")
        let board = storage.loadBoard()
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertNil(board.state.epoch)
    }

    func testCorruptResultsFileIsMovedAsideAndSyncStartsOver() throws {
        var board = makeBoard()
        try storage.save(board, over: nil)
        try write("not json", to: "results-2026.json")
        board = storage.loadBoard()
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertEqual(board.results.count, 1)
        XCTAssertEqual(files().filter { $0.hasPrefix("results-2026.corrupt-") }.count, 1)
    }

    // The app may quit before anything else is saved; the next load no longer sees the moved-aside file.
    func testStartingOverIsKeptForTheNextLoad() throws {
        try storage.save(makeBoard(), over: nil)
        try write("not json", to: "results-2026.json")
        _ = storage.loadBoard()
        let state = try readJSON("state.json")
        XCTAssertEqual(state["lastSeq"] as? Int, 0)
        XCTAssertTrue(state["epoch"] is NSNull)

        let board = storage.loadBoard()
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertNil(board.state.epoch)
        XCTAssertEqual(board.state.deviceId, "D1")
        XCTAssertEqual(board.state.lastClosedDay, "2025-12-31")
        XCTAssertEqual(board.results.count, 1)
    }

    func testLoadLeavesStateFileAloneWhenNothingStartsOver() throws {
        try storage.save(makeBoard(), over: nil)
        let text = "{\"deviceId\":\"D1\",\"epoch\":\"e1\",\"lastSeq\":12,\"clock\":0,\"lastClosedDay\":null}"
        try write(text, to: "state.json")
        XCTAssertEqual(storage.loadBoard().state.lastSeq, 12)
        XCTAssertEqual(try readText("state.json"), text)
    }

    func testClockIsRaisedToTheLargestStamp() throws {
        var board = makeBoard()
        board.state.clock = 5
        try storage.save(board, over: nil)
        XCTAssertEqual(storage.loadBoard().state.clock, 1797036000123)
    }

    func testWriteHistoryReplacesTheFile() throws {
        try storage.writeHistory("a")
        try storage.writeHistory("b")
        XCTAssertEqual(try readText("history.csv"), "b")
    }
}
