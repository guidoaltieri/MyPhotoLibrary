import Foundation

/// Data e ora «sull'orologio», senza fuso (come LocalDateTime di Java).
public struct LocalDateTime: Hashable, Comparable, Sendable {
    public var year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int
    var nanos: Int = 0

    public init(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) {
        (year, month, day, hour, minute, second) = (y, mo, d, h, mi, s)
    }

    /// nil se la data non esiste (30 febbraio, mese 13…).
    static func valid(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> LocalDateTime? {
        guard (1...12).contains(mo), d >= 1, d <= Cal.daysInMonth(y, mo), (0..<24).contains(h), (0..<60).contains(mi), (0..<60).contains(s) else { return nil }
        return LocalDateTime(y, mo, d, h, mi, s)
    }

    /// Giorni dal 1° gennaio 1970.
    public var epochDay: Int { Cal.days(year, month, day) }
    /// 1 = lunedì … 7 = domenica
    public var weekday: Int { ((epochDay + 3) % 7 + 7) % 7 + 1 }
    /// Secondi dal 1970 come se fosse un'ora UTC.
    var utcSeconds: Double { Double(epochDay) * 86400 + Double(hour * 3600 + minute * 60 + second) + Double(nanos) / 1e9 }
    public var dateKey: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (a: Self, b: Self) -> Bool { a.utcSeconds < b.utcSeconds }

    init(utcSeconds t: Double) {
        let whole = t.rounded(.down)
        let secs = Int(whole)
        let day = Int((Double(secs) / 86400).rounded(.down))
        let r = secs - day * 86400
        let (y, m, d) = Cal.civil(day)
        self.init(y, m, d, r / 3600, r % 3600 / 60, r % 60)
        nanos = Int((t - whole) * 1e9)
    }
}

/// Calendario gregoriano senza passare da Calendar (molto più veloce su decine di migliaia di foto).
enum Cal {
    static func isLeap(_ y: Int) -> Bool { y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) }
    static func daysInMonth(_ y: Int, _ m: Int) -> Int { m == 2 ? (isLeap(y) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31 }

    static func days(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    }

    static func civil(_ z0: Int) -> (Int, Int, Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }
}

/// Formattazione di date, dimensioni e dati di scatto in italiano.
public enum Fmt {
    public static let months = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto",
                                "settembre", "ottobre", "novembre", "dicembre"]
    public static let weekdays = ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"]

    public static var zone: TimeZone { TimeZone.current }

    public static func now() -> Double { Date().timeIntervalSince1970 }

    public static func dt(_ ts: Double) -> LocalDateTime {
        LocalDateTime(utcSeconds: ts + Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: ts))))
    }

    public static func ts(_ d: LocalDateTime) -> Double {
        let utc = d.utcSeconds
        let first = utc - Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: utc)))
        return utc - Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: first)))
    }

    static func f(_ v: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", v) }
    static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// «12 luglio 2024»
    public static func day(_ ts: Double?) -> String {
        guard let ts, ts != 0 else { return "" }
        let d = dt(ts)
        return "\(d.day) \(months[d.month - 1]) \(d.year)"
    }

    /// «venerdì 12 luglio 2024»
    public static func dayLong(_ ts: Double?) -> String {
        guard let ts, ts != 0 else { return "" }
        return "\(weekdays[dt(ts).weekday - 1]) \(day(ts))"
    }

    /// «Luglio 2024»
    public static func month(_ ts: Double?) -> String {
        guard let ts, ts != 0 else { return "" }
        let d = dt(ts)
        return "\(months[d.month - 1].capitalizedFirst) \(d.year)"
    }

    public static func time(_ ts: Double?) -> String {
        guard let ts, ts != 0 else { return "" }
        let d = dt(ts)
        return "\(two(d.hour)):\(two(d.minute))"
    }

    public static func datetime(_ ts: Double?) -> String { ts == nil || ts == 0 ? "" : "\(dayLong(ts)), \(time(ts))" }

    public static func shortDate(_ ts: Double?) -> String {
        guard let ts, ts != 0 else { return "" }
        let d = dt(ts)
        return "\(two(d.day))/\(two(d.month))/\(d.year) \(time(ts))"
    }

    /// «Oggi», «Ieri», nome del giorno nell'ultima settimana, altrimenti la data.
    public static func relativeDay(_ ts: Double?, today: LocalDateTime? = nil) -> String {
        guard let ts, ts != 0 else { return "" }
        let d = dt(ts), t = today ?? dt(now())
        switch t.epochDay - d.epochDay {
        case 0: return "Oggi"
        case 1: return "Ieri"
        case 2...6: return weekdays[d.weekday - 1].capitalizedFirst
        default: return d.year != t.year ? day(ts) : "\(d.day) \(months[d.month - 1])"
        }
    }

    /// «3–9 luglio 2024», «28 giugno – 2 luglio 2024».
    public static func dateRange(_ a: Double?, _ b: Double?) -> String {
        guard let a, a != 0 else { return "" }
        let da = dt(a), db = dt(b ?? a)
        if da.epochDay == db.epochDay { return day(a) }
        if da.year == db.year && da.month == db.month { return "\(da.day)–\(db.day) \(months[da.month - 1]) \(da.year)" }
        if da.year == db.year { return "\(da.day) \(months[da.month - 1]) – \(db.day) \(months[db.month - 1]) \(da.year)" }
        return "\(day(a)) – \(day(b))"
    }

    public static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "" }
        let s = Int(seconds.rounded())
        return s >= 3600 ? "\(s / 3600):\(two(s % 3600 / 60)):\(two(s % 60))" : "\(s / 60):\(two(s % 60))"
    }

    public static func size(_ n: Int64?) -> String {
        var v = Double(n ?? 0)
        for unit in ["B", "KB", "MB", "GB", "TB"] {
            if v < 1024 || unit == "TB" { return unit == "B" ? "\(Int(v)) B" : "\(f(v, 1).replacingOccurrences(of: ".", with: ",")) \(unit)" }
            v /= 1024
        }
        return ""
    }

    public static func thousands(_ n: Int) -> String {
        var out = "", i = 0
        for c in String(abs(n)).reversed() {
            if i > 0 && i % 3 == 0 { out.append(".") }
            out.append(c); i += 1
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }

    public static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(thousands(n)) \(n == 1 ? one : many)" }

    /// «1.204 foto, 37 video»
    public static func items(_ photos: Int, _ videos: Int) -> String {
        var parts: [String] = []
        if photos > 0 { parts.append("\(thousands(photos)) foto") }
        if videos > 0 { parts.append("\(thousands(videos)) video") }
        return parts.isEmpty ? "Nessun elemento" : parts.joined(separator: ", ")
    }

    public static func megapixels(_ w: Int, _ h: Int) -> String {
        guard w > 0, h > 0 else { return "" }
        let mp = Double(w) * Double(h) / 1_000_000
        return mp >= 10 ? "\(f(mp, 0)) MP" : "\(f(mp, 1).replacingOccurrences(of: ".", with: ",")) MP"
    }

    /// Tempo di esposizione: 1/250 s, 2 s.
    public static func exposure(_ sec: Double?) -> String {
        guard let sec, sec > 0 else { return "" }
        return sec >= 1 ? "\(trimNum(sec)) s" : "1/\(Int((1 / sec).rounded())) s"
    }

    public static func aperture(_ v: Double?) -> String {
        guard let v, v > 0 else { return "" }
        return "ƒ/" + f(v, 1).replacingOccurrences(of: ".0", with: "")
    }

    public static func focal(_ mm: Double?) -> String { mm.map { $0 > 0 ? "\(trimNum($0)) mm" : "" } ?? "" }

    public static func coords(_ lat: Double?, _ lon: Double?) -> String {
        guard let lat, let lon else { return "" }
        return "\(f(abs(lat), 5))° \(lat >= 0 ? "N" : "S"), \(f(abs(lon), 5))° \(lon >= 0 ? "E" : "O")"
    }

    static func trimNum(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1e15 { return String(Int(v)) }
        return String(format: "%.4g", v)
    }
}
