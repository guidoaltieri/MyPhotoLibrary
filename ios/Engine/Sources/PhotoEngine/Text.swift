import Foundation

/// Minuscolo e senza accenti, per ricerche tolleranti (Cefalu = Cefalù).
public func fold(_ s: String?) -> String {
    guard let s, !s.isEmpty else { return "" }
    let low = s.lowercased()
    if low.utf8.allSatisfy({ $0 < 0x80 }) { return low }
    var out = String.UnicodeScalarView()
    for u in low.decomposedStringWithCompatibilityMapping.unicodeScalars where u.properties.generalCategory != .nonspacingMark {
        out.append(u)
    }
    return String(out).replacingOccurrences(of: "ß", with: "ss")
}

public func likeEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
}

private func trimSlash(_ p: String) -> Substring {
    var s = p[...]
    while s.hasSuffix("/") { s.removeLast() }
    return s
}

public func basename(_ path: String) -> String {
    let s = trimSlash(path)
    guard let i = s.lastIndex(of: "/") else { return String(s) }
    return String(s[s.index(after: i)...])
}

public func dirname(_ path: String) -> String {
    let s = trimSlash(path)
    guard let i = s.lastIndex(of: "/") else { return "" }
    return String(s[..<i])
}

public func stem(_ name: String) -> String {
    let b = basename(name)
    guard let i = b.lastIndex(of: "."), i > b.startIndex else { return b }
    return String(b[..<i])
}

public func fileExtension(_ name: String) -> String {
    let b = basename(name)
    guard let i = b.lastIndex(of: "."), i > b.startIndex else { return "" }
    return b[b.index(after: i)...].lowercased()
}

public func joinPath(_ a: String, _ b: String) -> String { a.isEmpty ? b : b.isEmpty ? a : "\(a)/\(b)" }

extension String {
    public var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Testo prima della prima virgola: «Parigi, Francia» → «Parigi».
    public var beforeComma: String { firstIndex(of: ",").map { String(self[..<$0]) } ?? self }
    var isDigits: Bool { !isEmpty && utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Espressione regolare compilata una volta sola.
final class Rx: @unchecked Sendable {
    struct Match {
        let groups: [String?]
        let range: NSRange
        subscript(i: Int) -> String { groups[i] ?? "" }
        func int(_ i: Int) -> Int { Int(self[i]) ?? 0 }
    }
    private let re: NSRegularExpression

    init(_ pattern: String, dotAll: Bool = false) {
        re = try! NSRegularExpression(pattern: pattern, options: dotAll ? [.dotMatchesLineSeparators] : [])
    }

    private func make(_ r: NSTextCheckingResult, _ ns: NSString) -> Match {
        Match(groups: (0..<r.numberOfRanges).map { r.range(at: $0).location == NSNotFound ? nil : ns.substring(with: r.range(at: $0)) }, range: r.range)
    }

    func first(_ s: String, from: Int = 0, anchored: Bool = false) -> Match? {
        let ns = s as NSString
        return re.firstMatch(in: s, options: anchored ? [.anchored] : [], range: NSRange(location: from, length: ns.length - from)).map { make($0, ns) }
    }

    func full(_ s: String) -> Match? {
        guard let m = first(s, anchored: true), m.range.length == (s as NSString).length else { return nil }
        return m
    }

    func all(_ s: String) -> [Match] {
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { make($0, ns) }
    }

    func test(_ s: String) -> Bool { first(s) != nil }

    func replace(_ s: String, _ with: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with)
    }
}

extension Sequence {
    /// Conteggi nell'ordine della prima comparsa, dal più frequente (a parità, il primo incontrato).
    func ranked<K: Hashable>(by key: (Element) -> K?) -> [(key: K, count: Int)] {
        var idx: [K: Int] = [:]
        var out: [(key: K, count: Int)] = []
        for e in self {
            guard let k = key(e) else { continue }
            if let i = idx[k] { out[i].count += 1 } else { idx[k] = out.count; out.append((k, 1)) }
        }
        return out.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element)
    }

    /// Gruppi nell'ordine della prima comparsa.
    func grouped<K: Hashable>(by key: (Element) -> K) -> [(key: K, items: [Element])] {
        var idx: [K: Int] = [:]
        var out: [(key: K, items: [Element])] = []
        for e in self {
            let k = key(e)
            if let i = idx[k] { out[i].items.append(e) } else { idx[k] = out.count; out.append((k, [e])) }
        }
        return out
    }
}

extension Array {
    func chunked(_ n: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: n).map { self[$0..<Swift.min($0 + n, count)] }
    }
}
