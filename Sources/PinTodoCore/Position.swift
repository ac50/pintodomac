import Foundation

/// Sort keys for the manual order: strings over 62 digits that compare by bytes.
public enum Position {
    /// The 62 key digits in ASCII order; a digit's value is its index.
    public static let digits = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

    private static let digitBytes = Array(digits.utf8)

    /// A key strictly between `a` and `b`; nil means "none". When both are given, a < b.
    public static func between(_ a: String?, _ b: String?) -> String {
        let bytes = mid(Array((a ?? "").utf8), b.map { Array($0.utf8) })
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Non-empty, only the 62 digits, and not ending in "0".
    public static func isValid(_ key: String) -> Bool {
        let bytes = Array(key.utf8)
        guard let last = bytes.last, last != UInt8(ascii: "0") else { return false }
        return bytes.allSatisfy { digitBytes.contains($0) }
    }

    /// Keys compare by their bytes.
    public static func less(_ a: String, _ b: String) -> Bool {
        return Array(a.utf8).lexicographicallyPrecedes(Array(b.utf8))
    }

    /// Ids compare as their 36-character uppercase strings, by bytes; never by UUID's own ordering.
    public static func idLess(_ a: UUID, _ b: UUID) -> Bool {
        return less(a.uuidString, b.uuidString)
    }

    private static func value(_ byte: UInt8) -> Int {
        return digitBytes.firstIndex(of: byte) ?? 0
    }

    /// Format document section 2: `a` may be empty, `b` is a key or nil.
    private static func mid(_ a: [UInt8], _ b: [UInt8]?) -> [UInt8] {
        // An empty `b` cannot be an upper bound; treat it as none.
        let upper = (b?.isEmpty ?? true) ? nil : b
        if let b = upper {
            var n = 0
            while n < b.count && (n < a.count ? a[n] : UInt8(ascii: "0")) == b[n] {
                n += 1
            }
            if n > 0 {
                let rest = a.count > n ? Array(a[n...]) : []
                return Array(b[0..<n]) + mid(rest, Array(b[n...]))
            }
        }
        let da = a.isEmpty ? 0 : value(a[0])
        let db = upper.map { value($0[0]) } ?? 62
        if db - da > 1 {
            return [digitBytes[(da + db) / 2]]
        }
        if let b = upper, b.count > 1 {
            return [b[0]]
        }
        let rest = a.count > 1 ? Array(a[1...]) : []
        return [digitBytes[da]] + mid(rest, nil)
    }
}
