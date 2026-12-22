import Foundation

/// Errore in una ricerca, già in italiano.
public struct QueryError: Error, Equatable, CustomStringConvertible {
    public let message: String
    init(_ m: String) { message = m }
    public var description: String { message }
}

public struct Compiled {
    public let sql: String
    public let params: [SQLArg]
    public var isEmpty: Bool { sql.isEmpty }
}

/// Ricerca: linguaggio di query → SQL (lo stesso dell'app per Android e di ArchPhotos).
///
/// Testo libero come in Foto di Apple: «mare luglio 2023», «roma Marco», «selfie».
/// Le parole riconosciute diventano filtri: anni (2023), mesi (luglio/july), tipi di media
/// (video, selfie, panoramiche, screenshot…), preferiti; il resto si cerca in nome del file,
/// didascalia, titolo, parole chiave, luogo, persone, album e fotocamera.
///
///     camera:iphone  lens:"24-70"           il campo contiene il valore
///     year:2023  year:2019..2021            numeri, intervalli, confronti (> < >= <= != =)
///     date:2024-07  date:2024-07-01..2024-07-15
///     iso:>=1600  f:<2.8  focal:>85  mp:>20  size:>10 (MB)  duration:>1:00
///     is:favorite is:video is:selfie is:live …   has:location has:caption has:keywords
///     place:roma  album:vacanze  keyword:mare  caption:compleanno  file:IMG_12
///     orientation:landscape|portrait|square    added:<30d
///     -is:screenshot   roma OR milano
public enum Search {
    static let monthsEN = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                           "october", "november", "december"]
    static let personsSQL = "(SELECT GROUP_CONCAT(p.fname, ' ') FROM faces f JOIN persons p ON p.id = f.person_id WHERE f.media_id = media.id)"
    static let albumsSQL = "(SELECT GROUP_CONCAT(a.fname, ' ') FROM album_items ai JOIN albums a ON a.id = ai.album_id WHERE ai.media_id = media.id)"
    static let cameraSQL = "COALESCE(f_camera,'')"

    public enum Kind: Sendable { case text, int, float, size, time, date, flag, has, orient }
    public struct Field: Sendable {
        public let name: String, expr: String, kind: Kind, label: String
    }

    private static func part(_ p: String) -> String { "CAST(strftime('%\(p)', taken, 'unixepoch', 'localtime') AS INTEGER)" }

    /// Campi nell'ordine in cui si mostrano. Le espressioni di testo sono già normalizzate.
    public static let fields: [Field] = [
        Field(name: "camera", expr: cameraSQL, kind: .text, label: "Fotocamera"),
        Field(name: "make", expr: cameraSQL, kind: .text, label: "Produttore"),
        Field(name: "model", expr: cameraSQL, kind: .text, label: "Modello"),
        Field(name: "lens", expr: "COALESCE(f_lens,'')", kind: .text, label: "Obiettivo"),
        Field(name: "place", expr: "COALESCE(f_place,'')", kind: .text, label: "Luogo"),
        Field(name: "person", expr: "COALESCE(\(personsSQL),'')", kind: .text, label: "Persona"),
        Field(name: "album", expr: "COALESCE(\(albumsSQL),'')", kind: .text, label: "Album"),
        Field(name: "keyword", expr: "COALESCE(f_keywords,'')", kind: .text, label: "Parola chiave"),
        Field(name: "caption", expr: "COALESCE(f_caption,'')", kind: .text, label: "Didascalia"),
        Field(name: "title", expr: "COALESCE(f_title,'')", kind: .text, label: "Titolo"),
        Field(name: "file", expr: "COALESCE(f_name,'')", kind: .text, label: "Nome file"),
        Field(name: "path", expr: "COALESCE(f_path,'')", kind: .text, label: "Percorso"),
        Field(name: "ext", expr: "COALESCE(ext,'')", kind: .text, label: "Estensione"),
        Field(name: "software", expr: "COALESCE(f_software,'')", kind: .text, label: "Software"),
        Field(name: "source", expr: "COALESCE((SELECT fname FROM sources s WHERE s.id = media.source_id),'')", kind: .text, label: "Sorgente"),
        Field(name: "year", expr: part("Y"), kind: .int, label: "Anno"),
        Field(name: "month", expr: part("m"), kind: .int, label: "Mese (1-12)"),
        Field(name: "day", expr: part("d"), kind: .int, label: "Giorno del mese"),
        Field(name: "hour", expr: part("H"), kind: .int, label: "Ora"),
        Field(name: "date", expr: "taken", kind: .date, label: "Data dello scatto"),
        Field(name: "added", expr: "added", kind: .date, label: "Data di aggiunta"),
        Field(name: "iso", expr: "iso", kind: .int, label: "ISO"),
        Field(name: "f", expr: "fnumber", kind: .float, label: "Apertura (ƒ)"),
        Field(name: "focal", expr: "COALESCE(focal35, focal)", kind: .float, label: "Lunghezza focale (mm)"),
        Field(name: "exposure", expr: "exposure", kind: .float, label: "Esposizione (s)"),
        Field(name: "width", expr: "width", kind: .int, label: "Larghezza (px)"),
        Field(name: "height", expr: "height", kind: .int, label: "Altezza (px)"),
        Field(name: "mp", expr: "(width * height / 1000000.0)", kind: .float, label: "Megapixel"),
        Field(name: "size", expr: "filesize", kind: .size, label: "Dimensione (MB)"),
        Field(name: "duration", expr: "duration", kind: .time, label: "Durata"),
        Field(name: "rating", expr: "rating", kind: .int, label: "Valutazione (0-5)"),
        Field(name: "is", expr: "", kind: .flag, label: "Tipo"),
        Field(name: "has", expr: "", kind: .has, label: "Contiene"),
        Field(name: "orientation", expr: "", kind: .orient, label: "Orientamento"),
    ]
    private static let byName = Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0) })

    static let aliases: [String: String] = [
        "fotocamera": "camera", "macchina": "camera", "produttore": "make", "modello": "model",
        "obiettivo": "lens", "luogo": "place", "posto": "place", "città": "place", "citta": "place",
        "persona": "person", "chi": "person", "people": "person", "parola": "keyword", "tag": "keyword",
        "parolachiave": "keyword", "didascalia": "caption", "descrizione": "caption", "titolo": "title",
        "nome": "file", "filename": "file", "name": "file", "percorso": "path", "estensione": "ext",
        "sorgente": "source", "anno": "year", "mese": "month", "giorno": "day", "ora": "hour", "data": "date",
        "aggiunta": "added", "aggiunto": "added", "apertura": "f", "aperture": "f", "focale": "focal",
        "esposizione": "exposure", "larghezza": "width", "altezza": "height", "megapixel": "mp",
        "dimensione": "size", "durata": "duration", "valutazione": "rating", "stelle": "rating",
        "tipo": "is", "type": "is", "è": "is", "e": "is", "ha": "has", "con": "has", "orientamento": "orientation",
    ]

    /// valori di is: → condizione SQL
    static let flagSQL: [String: String] = {
        var m = ["favorite": "favorite = 1", "video": "kind = 'video'", "photo": "kind = 'photo'",
                 "edited": "edits IS NOT NULL", "hidden": "hidden = 1", "geotagged": "lat IS NOT NULL",
                 "live": "(live_video IS NOT NULL OR instr(flags, 'live') > 0)"]
        for f in ["selfie", "panorama", "portrait", "screenshot", "raw", "animated", "slomo", "burst", "screenrec"] {
            m[f] = "instr(flags, '\(f)') > 0"
        }
        return m
    }()
    static let flagAliases: [String: String] = [
        "preferito": "favorite", "preferita": "favorite", "preferiti": "favorite", "preferite": "favorite",
        "fav": "favorite", "favorites": "favorite", "videos": "video", "filmato": "video", "filmati": "video",
        "foto": "photo", "photos": "photo", "modificata": "edited", "modificate": "edited", "modificato": "edited",
        "nascosta": "hidden", "nascoste": "hidden", "selfies": "selfie", "panoramica": "panorama",
        "panoramiche": "panorama", "panoramas": "panorama", "ritratto": "portrait", "ritratti": "portrait",
        "screenshots": "screenshot", "schermata": "screenshot", "schermate": "screenshot", "livephoto": "live",
        "animata": "animated", "animate": "animated", "gif": "animated", "rallentatore": "slomo", "slowmo": "slomo",
        "raffica": "burst", "registrazione": "screenrec", "geolocalizzata": "geotagged", "posizione": "geotagged",
    ]
    static let hasSQL: [String: String] = [
        "location": "lat IS NOT NULL", "caption": "COALESCE(caption,'') != ''", "title": "COALESCE(title,'') != ''",
        "keywords": "COALESCE(keywords,'[]') != '[]'", "faces": "EXISTS (SELECT 1 FROM faces f WHERE f.media_id = media.id)",
        "people": "EXISTS (SELECT 1 FROM faces f WHERE f.media_id = media.id AND f.person_id IS NOT NULL)",
        "edits": "edits IS NOT NULL",
    ]
    static let hasAliases: [String: String] = [
        "posizione": "location", "luogo": "location", "gps": "location", "didascalia": "caption",
        "titolo": "title", "parole": "keywords", "tag": "keywords", "volti": "faces", "persone": "people", "modifiche": "edits",
    ]
    static let orientSQL = ["landscape": "width > height", "portrait": "height > width", "square": "width = height"]
    static let orientAliases = ["orizzontale": "landscape", "verticale": "portrait", "quadrata": "square", "quadrato": "square"]

    /// parole del testo libero che diventano filtri
    private static let freeWords: [String: String] = {
        var m: [String: String] = [:]
        for (w, v) in flagAliases { m[w] = flagSQL[v] }
        for w in ["video", "selfie", "panorama", "portrait", "screenshot", "raw", "live"] { m[w] = flagSQL[w] }
        for w in ["foto", "posizione", "registrazione"] { m[w] = nil }
        return m
    }()

    static let freeTextSQL = "(COALESCE(f_name,'') || ' ' || COALESCE(f_caption,'') || ' ' || COALESCE(f_title,'') || ' ' "
        + "|| COALESCE(f_keywords,'') || ' ' || COALESCE(f_place,'') || ' ' || \(cameraSQL) || ' ' "
        + "|| COALESCE(f_lens,'') || ' ' || COALESCE(\(personsSQL),'') || ' ' || COALESCE(\(albumsSQL),''))"

    public struct Op: Hashable, Sendable { public let key: String, label: String }
    static let textOps = [Op(key: "contains", label: "contiene"), Op(key: "not_contains", label: "non contiene"), Op(key: "is", label: "è"),
                          Op(key: "is_not", label: "non è"), Op(key: "starts", label: "inizia con"), Op(key: "ends", label: "finisce con")]
    static let numOps = [Op(key: "eq", label: "="), Op(key: "ne", label: "≠"), Op(key: "gt", label: ">"), Op(key: "lt", label: "<"),
                         Op(key: "ge", label: "≥"), Op(key: "le", label: "≤"), Op(key: "between", label: "tra")]

    static func field(_ name: String) throws -> Field {
        let n = name.lowercased()
        guard let f = byName[aliases[n] ?? n] else { throw QueryError("Campo sconosciuto: \(name)") }
        return f
    }

    static func monthNumber(_ value: String) -> Int? {
        let v = fold(value)
        for names in [Fmt.months, monthsEN] {
            for (i, m) in names.enumerated() where m == v || (v.count >= 3 && v != "mar" && m.hasPrefix(v)) { return i + 1 }
        }
        return nil
    }

    private static let relativeRx = Rx("\\d+d")
    private static let dateRxs = [Rx("(\\d{4})"), Rx("(\\d{4})-(\\d{1,2})"), Rx("(\\d{4})-(\\d{1,2})-(\\d{1,2})"), Rx("(\\d{1,2})/(\\d{1,2})/(\\d{4})")]

    /// «2024», «2024-07», «2024-07-12», «12/07/2024», «30d» → intervallo [inizio, fine) in secondi.
    static func parseDate(_ value: String, now: Double = Fmt.now()) throws -> (Double, Double) {
        let v = value.trimmed
        if relativeRx.full(v) != nil, let n = Double(v.dropLast()) { return (now - n * 86400, now - n * 86400) }
        var from: LocalDateTime?, to: LocalDateTime?
        if let m = dateRxs[0].full(v) {
            from = LocalDateTime.valid(m.int(1), 1, 1); to = LocalDateTime(m.int(1) + 1, 1, 1)
        } else if let m = dateRxs[1].full(v) {
            from = LocalDateTime.valid(m.int(1), m.int(2), 1)
            to = m.int(2) == 12 ? LocalDateTime(m.int(1) + 1, 1, 1) : LocalDateTime(m.int(1), m.int(2) + 1, 1)
        } else {
            if let m = dateRxs[2].full(v) { from = LocalDateTime.valid(m.int(1), m.int(2), m.int(3)) }
            else if let m = dateRxs[3].full(v) { from = LocalDateTime.valid(m.int(3), m.int(2), m.int(1)) }
            to = from.map { LocalDateTime(utcSeconds: $0.utcSeconds + 86400) }
        }
        guard let from, let to else { throw QueryError("Data non valida: '\(value)' (usa AAAA, AAAA-MM o AAAA-MM-GG)") }
        return (Fmt.ts(from), Fmt.ts(to))
    }

    private static func scalar(_ kind: Kind, _ value: String) throws -> Double {
        let v = value.trimmed
        let dotted = v.replacingOccurrences(of: ",", with: ".")
        let out: Double?
        switch kind {
        case .int: out = (v.isDigits ? nil : monthNumber(v).map(Double.init)) ?? Double(v).map { $0.rounded(.towardZero) }
        case .float: out = Double(String(dotted.drop { "ƒf/".contains($0) }))
        case .size: out = Double(dotted).map { ($0 * 1024 * 1024).rounded(.towardZero) }
        case .time: out = v.components(separatedBy: ":").reduce(0.0) { acc, p in acc.flatMap { a in Double(p).map { a * 60 + $0 } } }
        default: out = nil
        }
        guard let out, out.isFinite else { throw QueryError("Valore non valido: '\(value)'") }
        return out
    }

    /// Condizione SQL per un singolo criterio (usata anche dai criteri degli album smart).
    public static func condition(_ fieldName: String, _ op: String, _ value: String, _ value2: String? = nil) throws -> Compiled {
        let fd = try field(fieldName)
        let expr = fd.expr
        func table(_ t: [String: String], _ a: [String: String]) throws -> Compiled {
            let v = fold(value)
            guard let sql = t[a[v] ?? v] else {
                throw QueryError("Valore sconosciuto per \(fd.name): \(value) (possibili: \(t.keys.sorted().joined(separator: ", ")))")
            }
            return Compiled(sql: ["is_not", "ne", "not_contains"].contains(op) ? "NOT (\(sql))" : "(\(sql))", params: [])
        }
        func second() throws -> String {
            guard let value2 else { throw QueryError("Serve un secondo valore per «tra»") }
            return value2
        }
        switch fd.kind {
        case .flag: return try table(flagSQL, flagAliases)
        case .has: return try table(hasSQL, hasAliases)
        case .orient: return try table(orientSQL, orientAliases)
        case .text:
            let v = fold(value), like = likeEscape(v)
            switch op {
            case "contains": return Compiled(sql: "\(expr) LIKE ? ESCAPE '\\'", params: ["%\(like)%"])
            case "not_contains": return Compiled(sql: "\(expr) NOT LIKE ? ESCAPE '\\'", params: ["%\(like)%"])
            case "is": return Compiled(sql: "\(expr) = ?", params: [v])
            case "is_not": return Compiled(sql: "\(expr) != ?", params: [v])
            case "starts": return Compiled(sql: "\(expr) LIKE ? ESCAPE '\\'", params: ["\(like)%"])
            case "ends": return Compiled(sql: "\(expr) LIKE ? ESCAPE '\\'", params: ["%\(like)"])
            default: throw QueryError("Operatore non valido per testo: \(op)")
            }
        case .date:
            let (a0, a1) = try parseDate(value)
            if op == "between" {
                let (b0, b1) = try parseDate(try second())
                return Compiled(sql: "\(expr) >= ? AND \(expr) < ?", params: [min(a0, b0), max(a1, b1)])
            }
            if relativeRx.full(value.trimmed) != nil {   // added:<30d = negli ultimi 30 giorni
                guard let sym = ["lt": ">", "le": ">=", "gt": "<", "ge": "<=", "eq": ">=", "ne": "<"][op] else { break }
                return Compiled(sql: "\(expr) \(sym) ?", params: [a0])
            }
            switch op {
            case "eq": return Compiled(sql: "(\(expr) >= ? AND \(expr) < ?)", params: [a0, a1])
            case "ne": return Compiled(sql: "NOT (\(expr) >= ? AND \(expr) < ?)", params: [a0, a1])
            case "gt": return Compiled(sql: "\(expr) >= ?", params: [a1])
            case "ge": return Compiled(sql: "\(expr) >= ?", params: [a0])
            case "lt": return Compiled(sql: "\(expr) < ?", params: [a0])
            case "le": return Compiled(sql: "\(expr) < ?", params: [a1])
            default: break
            }
            throw QueryError("Operatore non valido per date: \(op)")
        case .int, .float, .size, .time:
            let a = try scalar(fd.kind, value)
            if fd.kind == .time && op == "eq" { return Compiled(sql: "CAST(\(expr) AS INTEGER) = ?", params: [Int64(a)]) }
            if fd.kind == .float && op == "eq" { return Compiled(sql: "ABS(\(expr) - ?) < 0.05", params: [a]) }
            if op == "between" {
                let b = try scalar(fd.kind, try second())
                return Compiled(sql: "\(expr) BETWEEN ? AND ?", params: [min(a, b), max(a, b)])
            }
            guard let sym = ["eq": "=", "ne": "!=", "gt": ">", "lt": "<", "ge": ">=", "le": "<="][op] else { break }
            return Compiled(sql: "\(expr) \(sym) ?", params: [a])
        }
        throw QueryError("Operatore non valido: \(op)")
    }

    private static let token = Rx("\\s*(-)?(?:([A-Za-z_àèéìòù]+):(>=|<=|!=|=|\\^|>|<)?)?(?:\"([^\"]*)\"|(\\S+))")
    private static let yearRx = Rx("(19|20)\\d{2}")
    private static let rangeRx = Rx("(.+?)\\.\\.(.+)")

    private static func freeText(_ w: String) -> Compiled { Compiled(sql: "\(freeTextSQL) LIKE ? ESCAPE '\\'", params: ["%\(likeEscape(fold(w)))%"]) }

    private static func freeTerm(_ raw: String) throws -> Compiled {
        let w = fold(raw)
        if let sql = freeWords[w] { return Compiled(sql: "(\(sql))", params: []) }
        if yearRx.full(w) != nil { return try condition("year", "eq", w) }
        if w.count >= 4, !w.isDigits, let m = monthNumber(w) {
            let t = freeText(raw)
            return Compiled(sql: "(\(part("m")) = ? OR \(t.sql))", params: [Int64(m)] + t.params)
        }
        return freeText(raw)
    }

    private static func term(_ name: String?, _ raw: String, quoted: Bool) throws -> Compiled {
        guard let name else { return quoted ? freeText(raw) : try freeTerm(raw) }
        let kind = try field(name).kind
        let endsWith = raw.hasSuffix("$") && raw.count > 1
        switch kind {
        case .flag, .has, .orient: return try condition(name, "is", raw)
        case .text:
            if quoted { return endsWith ? try condition(name, "ends", String(raw.dropLast())) : try condition(name, "contains", raw) }
            if raw.hasPrefix("!=") { return try condition(name, "is_not", String(raw.dropFirst(2))) }
            if raw.hasPrefix("=") { return try condition(name, "is", String(raw.dropFirst())) }
            if raw.hasPrefix("^") { return try condition(name, "starts", String(raw.dropFirst())) }
            return endsWith ? try condition(name, "ends", String(raw.dropLast())) : try condition(name, "contains", raw)
        default:
            if let m = rangeRx.full(raw) { return try condition(name, "between", m[1], m[2]) }
            for (prefix, op) in [(">=", "ge"), ("<=", "le"), ("!=", "ne"), (">", "gt"), ("<", "lt"), ("=", "eq")] where raw.hasPrefix(prefix) {
                return try condition(name, op, String(raw.dropFirst(prefix.count)))
            }
            return try condition(name, "eq", raw)
        }
    }

    /// Converte una query testuale in (clausola WHERE, parametri).
    public static func compile(_ query: String?) throws -> Compiled {
        let q = (query ?? "").trimmed
        if q.isEmpty { return Compiled(sql: "", params: []) }
        let len = (q as NSString).length
        var groups: [[Compiled]] = [[]]
        var pos = 0
        while pos < len, let m = token.first(q, from: pos, anchored: true), m.range.length > 0 {
            pos = m.range.location + m.range.length
            var name = m.groups[2]
            var quoted = m.groups[4] != nil
            guard var raw = m.groups[4] ?? m.groups[5] else { continue }
            if let prefix = m.groups[3] { raw = prefix + raw; quoted = false }
            if name == nil && !quoted && ["OR", "|", "o", "oppure"].contains(raw) { groups.append([]); continue }
            if let n = name, byName[n.lowercased()] == nil, aliases[n.lowercased()] == nil {
                raw = "\(n):\(raw)"   // non è un campo: «xxx:yyy» è testo libero
                name = nil
            }
            if raw.isEmpty && !quoted { continue }
            let t = try term(name, raw, quoted: quoted)
            groups[groups.count - 1].append(m.groups[1] != nil ? Compiled(sql: "NOT (\(t.sql))", params: t.params) : t)
        }
        let used = groups.filter { !$0.isEmpty }
        return Compiled(sql: used.map { "(" + $0.map(\.sql).joined(separator: " AND ") + ")" }.joined(separator: " OR "),
                        params: used.flatMap { $0.flatMap(\.params) })
    }

    // MARK: criteri (ricerca avanzata / album smart) → query testuale

    public struct Rule: Hashable, Sendable {
        public var field: String, op: String, value: String, value2: String
        public init(field: String, op: String, value: String, value2: String = "") {
            (self.field, self.op, self.value, self.value2) = (field, op, value, value2)
        }
    }

    private static let needsQuotes = Rx("[\\s\"]")
    private static func quote(_ v: String) -> String { v.isEmpty || needsQuotes.test(v) ? "\"\(v)\"" : v }

    static func ruleToQuery(_ r: Rule) -> String {
        guard let kind = byName[r.field]?.kind else { return "" }
        switch kind {
        case .flag, .has, .orient: return "\(r.op == "is_not" || r.op == "ne" ? "-" : "")\(r.field):\(r.value)"
        case .text:
            switch r.op {
            case "contains": return "\(r.field):\(quote(r.value))"
            case "not_contains": return "-\(r.field):\(quote(r.value))"
            case "is": return "\(r.field):=\(quote(r.value))"
            case "is_not": return "\(r.field):!=\(quote(r.value))"
            case "starts": return "\(r.field):^\(quote(r.value))"
            default: return needsQuotes.test(r.value) ? "\(r.field):\"\(r.value)$\"" : "\(r.field):\(r.value)$"
            }
        default:
            if r.op == "between" { return "\(r.field):\(r.value)..\(r.value2)" }
            let sym = ["ne": "!=", "gt": ">", "lt": "<", "ge": ">=", "le": "<="]
            return "\(r.field):\(sym[r.op] ?? "")\(r.value)"
        }
    }

    public static func rulesToQuery(_ rules: [Rule], matchAll: Bool = true) -> String {
        rules.filter { !$0.value.isEmpty }.map(ruleToQuery).joined(separator: matchAll ? " " : " OR ")
    }

    public static func ops(for name: String) -> [Op] {
        switch byName[name]?.kind {
        case .flag, .has, .orient: return [Op(key: "is", label: "è"), Op(key: "is_not", label: "non è")]
        case .text: return textOps
        default: return numOps
        }
    }

    /// Valori possibili di un campo a scelta (chiave, etichetta); vuoto per i campi liberi.
    public static func choices(for name: String) -> [(key: String, label: String)] {
        switch byName[name]?.kind {
        case .flag: return [("favorite", "Preferita"), ("photo", "Foto"), ("video", "Video"), ("live", "Live Photo"), ("selfie", "Selfie"),
                            ("portrait", "Ritratto"), ("panorama", "Panoramica"), ("screenshot", "Istantanea schermo"), ("screenrec", "Registrazione schermo"),
                            ("slomo", "Rallentatore"), ("burst", "Raffica"), ("animated", "Animata"), ("raw", "RAW"), ("edited", "Modificata"),
                            ("geotagged", "Con posizione")]
        case .has: return [("location", "Posizione"), ("caption", "Didascalia"), ("keywords", "Parole chiave"), ("edits", "Modifiche")]
        case .orient: return [("landscape", "Orizzontale"), ("portrait", "Verticale"), ("square", "Quadrato")]
        default: return []
        }
    }
}
