import CryptoKit
import XCTest

final class SpecFilesTests: XCTestCase {
    /// The lines of SHA256SUMS as (hex, file name).
    private func sums() throws -> [(String, String)] {
        let text = try String(contentsOf: specDirectory.appendingPathComponent("SHA256SUMS"), encoding: .utf8)
        return text.split(separator: "\n").map { line in
            let parts = line.split(separator: " ", maxSplits: 1)
            return (String(parts[0]), parts[1].trimmingCharacters(in: .whitespaces))
        }
    }

    func testCopyMatchesSHA256SUMS() throws {
        let listed = try sums()
        for (hex, name) in listed {
            let data = try Data(contentsOf: specDirectory.appendingPathComponent(name))
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(actual, hex, name)
        }
        let names = Set(listed.map { $0.1 })
        for file in clientSpecFiles { XCTAssertTrue(names.contains(file), "\(file) is not in SHA256SUMS") }
        let present = try FileManager.default.contentsOfDirectory(atPath: specDirectory.path)
            .filter { $0.hasSuffix(".json") }
        XCTAssertEqual(Set(present), names)
    }

    func testEveryListedFileHasNamedCases() throws {
        for (_, file) in try sums() {
            let cases = try specCases(file)
            XCTAssertFalse(cases.isEmpty, file)
            let names = cases.map { $0["name"] as? String ?? "" }
            XCTAssertFalse(names.contains(""), "\(file): a case has no name")
            XCTAssertEqual(Set(names).count, names.count, "\(file): case names repeat")
        }
    }

    func testVersionIsAnInteger() throws {
        let text = try String(contentsOf: specDirectory.appendingPathComponent("VERSION"), encoding: .utf8)
        XCTAssertNotNil(Int(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
