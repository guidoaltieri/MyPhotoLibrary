import CSupport
import Foundation

/// Luoghi senza rete, con l'elenco GeoNames (gazetteer.tsv.gz, licenza CC BY 4.0) più regioni, zone
/// note e paesi: nome di una posizione, ricerca, e posizione suggerita dai nomi di cartelle e file.
public struct Place: Hashable, Sendable {
    public let name: String, lat: Double, lon: Double, cc: String, level: String
    let score: Double
    var evidence = ""
}

public enum PlaceNames {
    /// livello di precisione, dal più preciso
    static let levels = ["città", "zona", "regione", "paese"]
    static let fromFileName = "nome del file"

    /// Da dove si legge l'elenco (lo imposta l'app: è lo stesso file dell'app per Android).
    public static var loadGazetteer: () -> Data? = { nil }

    private static let particles: Set<String> = ["di", "da", "del", "della", "delle", "dei", "degli", "dello", "e", "ed", "a", "al", "alla", "in",
        "con", "per", "su", "tra", "fra", "il", "lo", "la", "le", "i", "gli", "un", "una", "and", "the", "of",
        "at", "to", "with", "en", "de", "du", "des", "et", "y", "el", "los", "las"]
    private static let openers = particles.subtracting(["la", "le", "los", "las", "el", "il", "lo"])

    /// Abitanti minimi per accettare un nome di una sola parola: le città lontane devono essere
    /// grandi, nel nome di un file anche quelle vicine.
    private static func minPopulation(_ cc: String, strict: Bool) -> Int {
        if cc == "IT" { return strict ? 5000 : 0 }
        if cc == "SM" || cc == "VA" || cc == "MC" { return strict ? 50000 : 0 }
        if ["CH", "FR", "AT", "SI", "HR", "MT", "ES", "PT", "DE", "GR"].contains(cc) { return strict ? 50000 : 15000 }
        return 200_000
    }

    private static let plainChars = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZàèéìòùÀÈÉÌÒÙ '.-")
    private static let spaces = Rx("[\\s\\-]+"), letterDigit = Rx("(?<=[a-z])(?=\\d)|(?<=\\d)(?=[a-z])")

    /// Normalizzazione dei nomi uguale a quella usata per generare l'elenco.
    static func foldName(_ s: String) -> String {
        spaces.replace(fold(s).replacingOccurrences(of: "'", with: " ").replacingOccurrences(of: "’", with: " "), " ").trimmed
    }

    /// Parole di un nome di cartella o file, senza numeri, date ed estensione.
    static func tokens(_ text: String) -> [String] {
        letterDigit.replace(foldName(text), " ").split { !($0.isASCII && $0.isLetter) }.map(String.init)
    }

    private static func isPlain(_ s: String) -> Bool { s.allSatisfy(plainChars.contains) }
    private static func isLower(_ s: String) -> Bool { let l = s.filter(\.isLetter); return !l.isEmpty && l.allSatisfy(\.isLowercase) }
    private static func titleCase(_ s: String) -> String {
        var prev = false
        return String(s.map { c -> Character in defer { prev = c.isLetter }; return prev ? c : Character(c.uppercased()) })
    }

    // MARK: elenco

    struct Entry { let key: String, disp: String, lat: Double, lon: Double, pop: Int, cc: String }

    /// L'elenco resta com'è, in memoria: le righe sono ordinate per nome, quindi si cerca per bisezione
    /// senza creare centomila stringhe.
    private final class Gazetteer: @unchecked Sendable {
        let bytes: [UInt8]
        private(set) var lines: [Int32] = []
        private var cells: [Int32: [Int32]]?
        private let lock = NSLock()

        init(_ gz: Data?) {
            var n = 0
            if let gz, let p = gz.withUnsafeBytes({ mpl_gunzip($0.bindMemory(to: UInt8.self).baseAddress, $0.count, &n) }) {
                bytes = Array(UnsafeBufferPointer(start: p, count: n))
                free(p)
            } else { bytes = [] }
            var start = 0
            bytes.withUnsafeBufferPointer { b in
                for i in 0..<b.count where b[i] == 10 {
                    if b[start] != 35 { lines.append(Int32(start)) }
                    start = i + 1
                }
            }
        }

        private func compare(_ line: Int, _ key: [UInt8], prefix: Bool) -> Int {
            var i = Int(lines[line]), k = 0
            while k < key.count {
                let c = bytes[i] == 9 ? 0 : bytes[i]
                if c != key[k] { return c < key[k] ? -1 : 1 }
                i += 1; k += 1
            }
            return prefix || bytes[i] == 9 ? 0 : 1
        }

        /// Righe con questo nome (o che iniziano così).
        func find(_ key: String, prefix: Bool = false) -> [Entry] {
            let k = Array(key.utf8)
            var lo = 0, hi = lines.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if compare(mid, k, prefix: prefix) < 0 { lo = mid + 1 } else { hi = mid }
            }
            var out: [Entry] = []
            while lo < lines.count, compare(lo, k, prefix: prefix) == 0 { out.append(entry(lo)); lo += 1 }
            return out
        }

        func entry(_ line: Int) -> Entry {
            var i = Int(lines[line]), f: [String] = []
            for _ in 0..<6 {
                var j = i
                while bytes[j] != 9 && bytes[j] != 10 { j += 1 }
                f.append(String(decoding: bytes[i..<j], as: UTF8.self))
                i = j + 1
            }
            var disp = f[1]
            if PlaceNames.isLower(disp) || !PlaceNames.isPlain(disp) {
                // accenti stranieri (spesso nomi in altre lingue): si usa la grafia cercata
                disp = !f[0].contains(" ") || PlaceNames.isLower(disp) ? PlaceNames.titleCase(f[0])
                    : String(disp.map { PlaceNames.plainChars.contains($0) ? $0 : (fold(String($0)).first ?? $0) })
            }
            return Entry(key: f[0], disp: disp, lat: Double(f[2]) ?? 0, lon: Double(f[3]) ?? 0, pop: Int(f[4]) ?? 0, cc: f[5])
        }

        static func cell(_ lat: Double, _ lon: Double) -> Int32 { Int32((lat + 90).rounded(.down)) * 400 + Int32((lon + 180).rounded(.down)) }

        /// Righe nelle nove caselle di un grado intorno a un punto.
        func near(_ lat: Double, _ lon: Double) -> [Entry] {
            lock.lock()
            if cells == nil {
                var c: [Int32: [Int32]] = [:]
                bytes.withUnsafeBufferPointer { b in
                    for (n, s) in lines.enumerated() {
                        // solo latitudine e longitudine, senza creare stringhe
                        var i = Int(s)
                        for _ in 0..<2 { while b[i] != 9 { i += 1 }; i += 1 }
                        var v = [0.0, 0.0]
                        for k in 0..<2 {
                            var neg = false, x = 0.0, scale = 0.0
                            while b[i] != 9 {
                                if b[i] == 45 { neg = true } else if b[i] == 46 { scale = 1 } else { x = x * 10 + Double(b[i] - 48); scale *= 10 }
                                i += 1
                            }
                            i += 1
                            v[k] = (neg ? -x : x) / (scale == 0 ? 1 : scale)
                        }
                        c[Self.cell(v[0], v[1]), default: []].append(Int32(n))
                    }
                }
                cells = c
            }
            let c = cells!
            lock.unlock()
            var near: [Int32] = []
            for dy in [-1.0, 0, 1] { for dx in [-1.0, 0, 1] { near += c[Self.cell(lat + dy, lon + dx)] ?? [] } }
            return near.map { entry(Int($0)) }
        }
    }

    private static let gaz = Gazetteer(loadGazetteer())

    private static func place(_ disp: String, _ lat: Double, _ lon: Double, _ cc: String, _ level: String, _ score: Double) -> Place {
        let country = PlaceData.countryByCode[cc]?.name ?? ""
        let plain = cc == "IT" || cc.isEmpty || level == "paese" || country.isEmpty || disp == country
        return Place(name: plain ? disp : "\(disp), \(country)", lat: lat, lon: lon, cc: cc, level: level, score: score)
    }

    private static func weight(_ e: Entry) -> Double { Double(e.pop) * (e.cc == "IT" ? 3 : 1) }

    // MARK: nome di una posizione

    static func km(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let r = Double.pi / 180
        let h = pow(sin((b.0 - a.0) * r / 2), 2) + cos(a.0 * r) * cos(b.0 * r) * pow(sin((b.1 - a.1) * r / 2), 2)
        return 6371 * 2 * asin(min(1, sqrt(h)))
    }

    /// Nome della località di una posizione, senza rete: la più vicina, tenendo conto che le città grandi si
    /// estendono per chilometri intorno al loro centro. nil in mare aperto o lontano da tutto.
    public static func nearest(lat: Double, lon: Double) -> Place? {
        var found: [(Entry, Double)] = []
        for e in gaz.near(lat, lon) {
            let radius = min(18, sqrt(Double(e.pop) / (3000 * Double.pi)))
            let d = km((lat, lon), (e.lat, e.lon)) - radius
            if d < 25 { found.append((e, d)) }
        }
        guard let top = found.min(by: { $0.1 < $1.1 })?.0 else { return nil }
        // la stessa città ha molte grafie (Roma, Rome, Rom…): si sceglie quella italiana
        let same = found.map(\.0).filter { abs($0.lat - top.lat) < 0.01 && abs($0.lon - top.lon) < 0.01 && $0.pop == top.pop }
        let e = same.min { nameRank($0.disp) < nameRank($1.disp) } ?? top
        return place(e.disp, e.lat, e.lon, e.cc, "città", Double(e.pop))
    }

    /// Prima i nomi italiani, poi quelli senza accenti stranieri, poi i più corti.
    private static func nameRank(_ name: String) -> (Int, Int, Int, String) {
        let n = name.beforeComma
        return (PlaceData.italianNames.contains(n) ? 0 : 1, isPlain(n) ? 0 : 1, n.count, n)
    }

    // MARK: luoghi nei nomi di cartelle e file

    /// Località citate in una sequenza di parole: le più lunghe prima (4 → 1 parole).
    private static func candidates(_ words: [String], strict: Bool) -> [Place] {
        var found: [Place] = []
        var used = [Bool](repeating: false, count: words.count)
        for n in stride(from: min(4, words.count), to: 0, by: -1) {
            for i in 0...(words.count - n) where !used[i..<(i + n)].contains(true) {
                let chunk = words[i..<(i + n)]
                if n > 1 && (openers.contains(chunk.first!) || particles.contains(chunk.last!)) { continue }
                let key = chunk.joined(separator: " ")
                var hits: [Place] = []
                if let a = PlaceData.areaByKey[key] {
                    hits = [place(a.name, a.lat, a.lon, a.cc, a.level, 1e7)]
                } else if let c = PlaceData.countryByAlias[key] {
                    hits = [place(c.name, c.lat, c.lon, c.cc, "paese", 1e7)]
                } else {
                    if n == 1 && (key.count < 4 || PlaceData.common.contains(key) || particles.contains(key)) { continue }
                    for e in gaz.find(key) where n > 1 || e.pop >= minPopulation(e.cc, strict: strict) {
                        hits.append(place(e.disp, e.lat, e.lon, e.cc, "città", weight(e)))
                    }
                }
                guard !hits.isEmpty else { continue }
                found += hits
                for k in i..<(i + n) { used[k] = true }
            }
        }
        return found
    }

    /// Località suggerita dal nome del file o delle cartelle che lo contengono, oppure nil.
    static func guess(_ relPath: String) -> Place? {
        // fonti dalla più vicina alla foto: nome del file, poi le cartelle risalendo
        var sources = [(evidence: fromFileName, words: tokens(stem(relPath)), strict: true)]
        for p in dirname(relPath).split(separator: "/").suffix(4).reversed() { sources.append(("cartella «\(p)»", tokens(String(p)), false)) }
        var found: [(dist: Int, place: Place)] = []
        for (dist, s) in sources.enumerated() {
            for var c in candidates(s.words, strict: s.strict) { c.evidence = s.evidence; found.append((dist, c)) }
        }
        // il paese (o la regione) citato in un'altra cartella scioglie le omonimie: «Spagna/Valencia»
        let context = Set(found.filter { $0.place.level != "città" && !$0.place.cc.isEmpty }.map(\.place.cc))
        func rank(_ f: (dist: Int, place: Place)) -> (Int, Int, Int, Double) {
            let coherent = context.isEmpty || context.contains(f.place.cc) || f.place.level != "città"
            return (levels.firstIndex(of: f.place.level) ?? 9, coherent ? 0 : 1, f.dist, -f.place.score)
        }
        return found.min { rank($0) < rank($1) }?.place
    }

    public struct PlaceGroup: Identifiable, Hashable, Sendable {
        public let place: String, lat: Double, lon: Double, level: String, evidence: String, dir: String, sourceId: Int64, items: [Item]
        public var id: String { "\(sourceId):\(dir):\(place):\(evidence)" }
    }

    /// Foto senza posizione con un luogo nel nome, raggruppate per cartella e luogo.
    public static func suggestions(_ lib: Library) -> [PlaceGroup] {
        let roots = Dates.sourceRoots(lib)
        let rows = lib.db.query("SELECT \(Library.listColumns) FROM media WHERE \(Library.base) AND \(Library.enabled) AND lat IS NULL "
            + "AND COALESCE(place_suggest_ignored, 0) = 0 ORDER BY relpath").map(Item.init)
        struct Key: Hashable { let source: Int64, dir: String, name: String, fromFile: Bool }
        var found: [(Key, Place, Item)] = []
        for i in rows {
            let rel = Dates.rootedPath(roots[i.sourceId] ?? nil, i.relpath.nonEmpty ?? i.name)
            guard let g = guess(rel) else { continue }
            found.append((Key(source: i.sourceId, dir: dirname(rel), name: g.name, fromFile: g.evidence == fromFileName), g, i))
        }
        return found.grouped(by: \.0).map { g in
            let p = g.items[0].1
            return PlaceGroup(place: p.name, lat: p.lat, lon: p.lon, level: p.level, evidence: p.evidence, dir: g.key.dir, sourceId: g.key.source, items: g.items.map(\.2))
        }.sorted { ($0.dir, $0.place) < ($1.dir, $1.place) }
    }

    /// Località che iniziano con `query` (senza rete): zone e paesi, poi città dalla più grande.
    public static func search(_ query: String, limit: Int = 8) -> [Place] {
        let q = foldName(query)
        guard q.count >= 2 else { return [] }
        struct Hit { let weight: Double, exact: Bool, curated: Bool, place: Place }
        struct Spot: Hashable { let lat: Int, lon: Int }
        var found: [Hit] = []
        for a in PlaceData.areas where a.key.hasPrefix(q) {
            found.append(Hit(weight: 3e6, exact: a.key == q, curated: true, place: place(a.name, a.lat, a.lon, a.cc, a.level, 0)))
        }
        for c in PlaceData.countries { for alias in c.aliases where alias.hasPrefix(q) {
            found.append(Hit(weight: 3e6, exact: alias == q, curated: true, place: place(c.name, c.lat, c.lon, c.cc, "paese", 0)))
        } }
        for e in gaz.find(q, prefix: true) {
            found.append(Hit(weight: weight(e), exact: e.key == q, curated: false, place: place(e.disp, e.lat, e.lon, e.cc, "città", Double(e.pop))))
        }
        // la stessa località ha molti nomi (Parigi, Parigge…): si raggruppa per posizione e se ne mostra uno
        let groups = found.grouped { Spot(lat: Int(($0.place.lat * 10).rounded()), lon: Int(($0.place.lon * 10).rounded())) }
        return groups.map { g -> (Double, Place) in
            let top = g.items.min { a, b in
                if a.curated != b.curated { return a.curated }
                return nameRank(a.place.name) < nameRank(b.place.name)
            }!
            return (g.items.map(\.weight).max()! * (g.items.contains(where: \.exact) ? 20 : 1), top.place)
        }.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }
}

/// Punti della mappa raggruppati per casella: pochi segnaposti anche con migliaia di foto.
public struct MapCluster: Identifiable, Hashable, Sendable {
    public let id: String, lat: Double, lon: Double, ids: [Int64], cover: Item
    public var count: Int { ids.count }

    /// `span` = gradi di latitudine visibili; `cells` = caselle in altezza.
    public static func make(_ items: [Item], span: Double, cells: Double = 7) -> [MapCluster] {
        // caselle a passi di potenze di due: spostando la mappa i gruppi non cambiano
        let size = pow(2, (log2(max(span, 0.0005) / cells)).rounded())
        struct Cell: Hashable { let y: Int, x: Int }
        return items.filter { $0.lat != nil && $0.lon != nil }.grouped { i -> Cell in
            let lat = i.lat!, shrink = max(0.1, cos(lat.rounded() * .pi / 180))
            return Cell(y: Int((lat / size).rounded(.down)), x: Int((i.lon! * shrink / size).rounded(.down)))
        }.map { g in
            let n = Double(g.items.count)
            return MapCluster(id: "\(size)/\(g.key.y)/\(g.key.x)", lat: g.items.reduce(0) { $0 + $1.lat! } / n, lon: g.items.reduce(0) { $0 + $1.lon! } / n,
                              ids: g.items.map(\.id), cover: g.items.last { $0.favorite } ?? g.items[g.items.count - 1])
        }
    }
}
