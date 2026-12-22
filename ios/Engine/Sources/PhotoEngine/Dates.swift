import Foundation

/// Date nei nomi delle cartelle e suggerimenti di correzione.
///
/// Se la data di una foto non corrisponde alla cartella in cui si trova (es. cartella 2024/05
/// ma data 2026, tipico di file copiati o scaricati di nuovo) si propone la data coerente con la
/// cartella, mantenendo giorno e ora quando possibile.
public enum Dates {
    struct Component: Equatable { var y: Int?, m: Int?, d: Int? }
    struct FolderDate { let y: Int, m: Int?, d: Int?, folder: String }

    private static let monthWords: [String: Int] = {
        var w = ["sett": 9]
        for i in 0..<12 { for m in [Fmt.months[i], Search.monthsEN[i]] { w[m] = i + 1; w[String(m.prefix(3))] = i + 1 } }
        return w
    }()
    private static let year = "(19[5-9]\\d|20\\d\\d)"
    private static let word = Rx("[a-zà-ù]+"), digit = Rx("\\d"), notLetters = Rx("[^a-zà-ù]")
    private static let ymd = Rx("^\(year)[-_. ]?(0[1-9]|1[0-2])[-_. ]?(0[1-9]|[12]\\d|3[01])(?!\\d)")
    private static let ym = Rx("^\(year)[-_. ](0?[1-9]|1[0-2])(?!\\d)")
    private static let dmy = Rx("^(0[1-9]|[12]\\d|3[01])[-_. ](0[1-9]|1[0-2])[-_. ]\(year)(?!\\d)")
    private static let my = Rx("^(0?[1-9]|1[0-2])[-_. ]\(year)(?!\\d)")
    private static let anyYear = Rx("(?<!\\d)\(year)(?!\\d)"), fiveDigits = Rx("^\\d{5,}")
    private static let monthOnly = Rx("^(0?[1-9]|1[0-2])(?:\\s*[-_. ]\\s*\\D.*)?$")
    private static let dayStart = Rx("^(0?[1-9]|[12]\\d|3[01])(?!\\d)")

    private static func monthWord(_ low: String) -> Int? {
        for m in word.all(low) {
            let w = m[0]
            if let n = monthWords[w], w.count > 3 || low.count <= 4 || digit.test(low) { return n }
        }
        return nil
    }

    /// Data contenuta nel nome di UNA cartella.
    static func parseComponent(_ name: String) -> Component {
        let s = name.trimmed, low = s.lowercased()
        if let m = ymd.first(s) { return Component(y: m.int(1), m: m.int(2), d: m.int(3)) }
        if let m = ym.first(s) { return Component(y: m.int(1), m: m.int(2)) }
        if let m = dmy.first(s) { return Component(y: m.int(3), m: m.int(2), d: m.int(1)) }   // 12-05-2024
        if let m = my.first(s) { return Component(y: m.int(2), m: m.int(1)) }                  // 05-2024
        let y = anyYear.first(s), month = monthWord(low)
        if let y, let month { return Component(y: y.int(1), m: month) }                       // «Maggio 2024»
        if let y, y.range.location == 0, !fiveDigits.test(s) { return Component(y: y.int(1)) } // «2024», «2024 Vacanze»
        if let m = monthOnly.first(s) { return Component(m: m.int(1)) }                       // «05», «05 - Maggio»
        if let month, notLetters.replace(low, "").count <= 10 { return Component(m: month) }   // «Maggio»
        return Component()
    }

    static func dayNumber(_ name: String) -> Int? { dayStart.first(name.trimmed)?.int(1) }

    /// Data indicata dalle cartelle che contengono il file (al massimo 4 livelli sopra).
    /// `relPath` parte dalla cartella radice della sorgente («Foto/2024/05/a.jpg»).
    static func parseFolderDate(_ relPath: String) -> FolderDate? {
        let parts = dirname(relPath).split(separator: "/").suffix(4).map(String.init)
        var y: Int?, mo: Int?, day: Int?, depth = 0
        for (i, p) in parts.enumerated() {
            let c = parseComponent(p)
            if let cy = c.y {
                y = cy; mo = c.m; day = c.d; depth = i + 1
            } else if y != nil, mo == nil, let cm = c.m {
                mo = cm; depth = i + 1
            } else if y != nil, mo != nil, day == nil, let d = dayNumber(p) {   // «2024/05/12»
                day = d; depth = i + 1
            }
        }
        guard let y else { return nil }
        if let m = mo { if let d = day, d > Cal.daysInMonth(y, m) { day = nil } } else { day = nil }
        return FolderDate(y: y, m: mo, d: day, folder: parts.prefix(depth).joined(separator: "/"))
    }

    struct Suggestion { let ts: Double, level: String, folder: String, fromName: Bool }

    /// Data suggerita per una foto la cui data non corrisponde alla cartella, oppure nil.
    static func suggest(_ relPath: String, taken: Double) -> Suggestion? {
        guard taken != 0, let fd = parseFolderDate(relPath) else { return nil }
        let t = Fmt.dt(taken)
        let level: String
        if let d = fd.d, let m = fd.m {
            if t.year == fd.y && t.month == m && t.day == d { return nil }
            level = "giorno"
        } else if let m = fd.m {
            if t.year == fd.y && t.month == m { return nil }
            level = "mese"
        } else {
            if t.year == fd.y { return nil }
            level = "anno"
        }
        // la data nel nome del file, se coerente con la cartella, è la più precisa
        if let fn = MediaInfo.dateFromName(relPath) {
            let f = Fmt.dt(fn)
            if f.year == fd.y && (fd.m == nil || f.month == fd.m) && (fd.d == nil || f.day == fd.d) {
                return Suggestion(ts: fn, level: level, folder: fd.folder, fromName: true)
            }
        }
        var n = t
        n.year = fd.y
        n.month = fd.m ?? t.month
        n.day = fd.d ?? min(t.day, Cal.daysInMonth(n.year, n.month))
        return Suggestion(ts: Fmt.ts(n), level: level, folder: fd.folder, fromName: false)
    }

    public struct SuggestedItem: Hashable, Sendable { public let item: Item, suggested: Double, level: String, fromName: Bool }
    public struct SuggestionGroup: Identifiable, Hashable, Sendable {
        public let folder: String, dir: String, sourceId: Int64, items: [SuggestedItem]
        public var id: String { "\(sourceId):\(dir)" }
    }

    /// Foto senza una data propria (la data è quella del file, sul cloud quella di caricamento): se stanno in una
    /// cartella anno/mese vale quella. Resta una stima; date corrette a mano, di Google o nel nome non si toccano.
    @discardableResult
    public static func fixGuesses(_ lib: Library) -> Int {
        let roots = sourceRoots(lib)
        let todo = lib.db.query("SELECT id, name, relpath, source_id, taken FROM media WHERE \(Library.base) AND taken_guess = 1 "
            + "AND instr(COALESCE(user, ','), ',taken,') = 0 AND COALESCE(suggest_ignored, 0) = 0").compactMap { r -> (Int64, Double)? in
            guard let id = r.int64("id"), let sid = r.int64("source_id"), MediaInfo.dateFromName(r.str("name") ?? "") == nil,
                  let s = suggest(rootedPath(roots[sid] ?? nil, r.str("relpath") ?? ""), taken: r.double("taken") ?? 0) else { return nil }
            return (id, s.ts)
        }
        if !todo.isEmpty { lib.db.transaction { for (id, ts) in todo { lib.db.exec("UPDATE media SET taken=? WHERE id=?", [ts, id]) } } }
        return todo.count
    }

    /// Suggerimenti per tutta la fototeca, raggruppati per cartella.
    public static func suggestions(_ lib: Library) -> [SuggestionGroup] {
        let roots = sourceRoots(lib)
        let rows = lib.db.query("SELECT \(Library.listColumns) FROM media WHERE \(Library.base) AND \(Library.enabled) AND relpath LIKE '%/%' "
            + "AND COALESCE(suggest_ignored, 0) = 0 ORDER BY relpath").map(Item.init)
        struct Key: Hashable { let source: Int64, dir: String }
        var hasDate: [String: Bool] = [:]
        var found: [(Key, String, SuggestedItem)] = []
        for i in rows {
            let rel = rootedPath(roots[i.sourceId] ?? nil, i.relpath), dir = dirname(rel)
            if hasDate[dir] == nil { hasDate[dir] = parseFolderDate(rel) != nil }
            guard hasDate[dir] == true, let s = suggest(rel, taken: i.taken) else { continue }
            found.append((Key(source: i.sourceId, dir: dir), s.folder, SuggestedItem(item: i, suggested: s.ts, level: s.level, fromName: s.fromName)))
        }
        return found.grouped(by: \.0).map { SuggestionGroup(folder: $0.items[0].1, dir: $0.key.dir, sourceId: $0.key.source, items: $0.items.map(\.2)) }
            .sorted { $0.dir < $1.dir }
    }

    static func sourceRoots(_ lib: Library) -> [Int64: String?] {
        Dictionary(uniqueKeysWithValues: lib.sources().map { ($0.id, $0.kind == "device" ? nil : $0.name) })
    }

    /// Percorso con la cartella radice della sorgente (che conta per data e luogo).
    static func rootedPath(_ source: String?, _ relpath: String) -> String {
        guard let source, !source.isEmpty, !relpath.hasPrefix("\(source)/") else { return relpath }
        return "\(source)/\(relpath)"
    }
}
