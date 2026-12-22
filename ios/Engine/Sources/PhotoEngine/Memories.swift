import Foundation

/// Ricordi: raccolte create automaticamente, come in Foto.
///
/// - «Un giorno come oggi»: le foto di questi giorni negli anni passati
/// - Viaggi: giorni consecutivi lontano da casa (casa = luogo più fotografato)
/// - Giornate speciali: un giorno con molte foto
/// - Il meglio dell'anno, dell'estate, del mese; luoghi ricorrenti
///
/// Ogni ricordo ha una chiave stabile: preferiti e ricordi nascosti si conservano tra un calcolo e
/// l'altro (tabella memory_state).
public struct Memory: Identifiable, Hashable, Sendable {
    public let kind: String, key: String, title: String, subtitle: String
    public let ids: [Int64], allIds: [Int64], cover: Item?
    public let start: Double, end: Double, favorite: Bool
    public var id: String { key }
    public var count: Int { allIds.count }
}

public enum Memories {
    static let maxItems = 60

    private static func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    private static func topPlace(_ items: [Item]) -> String? { items.ranked { $0.place?.nonEmpty }.first?.key }

    private static func far(_ home: (Double, Double)?, _ i: Item, _ limit: Double) -> Bool? {
        guard let home, let la = i.lat, let lo = i.lon else { return nil }
        return PlaceNames.km(home, (la, lo)) > limit
    }

    public static func generate(_ lib: Library, today: LocalDateTime = Fmt.dt(Fmt.now())) -> [Memory] {
        let state = lib.memoryState()
        let items = lib.db.query("SELECT \(Library.listColumns) FROM media WHERE \(Library.base) AND \(Library.enabled) AND taken_guess = 0 ORDER BY taken").map(Item.init)
        guard !items.isEmpty else { return [] }
        var out: [Memory] = []

        func add(_ kind: String, _ key: String, _ title: String, _ subtitle: String, _ its: [Item]) {
            let st = state[key]
            if st?.hidden == true { return }
            let clean = its.filter { !$0.flags.contains("screenshot") }
            let top = best(clean.isEmpty ? its : clean, maxItems)
            let cover = top.first { $0.favorite && !$0.isVideo } ?? top.filter { !$0.isVideo }.dropFirst(top.count / 2).first ?? top.first
            out.append(Memory(kind: kind, key: key, title: st?.title?.nonEmpty ?? title, subtitle: subtitle, ids: top.map(\.id), allIds: its.map(\.id),
                              cover: cover, start: its[0].taken, end: its[its.count - 1].taken, favorite: st?.favorite == true))
        }
        func counts(_ its: [Item]) -> String { let v = its.filter(\.isVideo).count; return Fmt.items(its.count - v, v) }

        struct Day { let date: LocalDateTime, items: [Item] }
        let days = items.map { (Fmt.dt($0.taken), $0) }.grouped { $0.0.epochDay }.map { Day(date: $0.items[0].0, items: $0.items.map(\.1)) }

        // --- un giorno come oggi (±3 giorni negli anni passati)
        let otd = days.filter { d in
            d.date.year < today.year && abs(Cal.days(d.date.year, today.month, min(today.day, Cal.daysInMonth(d.date.year, today.month))) - d.date.epochDay) <= 3
        }
        let otdItems = otd.flatMap(\.items)
        if otdItems.count >= 6 {
            let a = otd[0].date.year, b = otd[otd.count - 1].date.year
            add("onthisday", String(format: "otd-%02d-%02d", today.month, today.day), "Un giorno come oggi", a == b ? "\(a)" : "\(a)–\(b)", otdItems)
        }

        // --- viaggi: sequenze di giorni (buchi ≤ 1 giorno) lontano da casa
        struct Spot: Hashable { let lat: Double, lon: Double }
        let home = items.ranked { i in i.lat.map { Spot(lat: r1($0), lon: r1(i.lon ?? 0)) } }.first.map { ($0.key.lat, $0.key.lon) }
        var trips: [[Day]] = []
        for d in days where d.items.contains(where: { far(home, $0, 100) == true }) {
            if let last = trips.last?.last, d.date.epochDay - last.date.epochDay <= 2 { trips[trips.count - 1].append(d) } else { trips.append([d]) }
        }
        var tripDays = Set<Int>()
        for t in trips {
            let its = t.flatMap(\.items)
            guard its.count >= 15 else { continue }
            tripDays.formUnion(t.map(\.date.epochDay))
            add("trip", "trip-\(t[0].date.dateKey)", topPlace(its.filter { far(home, $0, 100) == true }).map { "Viaggio a \($0.beforeComma)" } ?? "Viaggio",
                Fmt.dateRange(its[0].taken, its[its.count - 1].taken), its)
        }

        // --- giornate speciali
        for d in days where d.items.count >= 30 && !tripDays.contains(d.date.epochDay) {
            add("day", "day-\(d.date.dateKey)", Fmt.day(d.items[0].taken), topPlace(d.items)?.beforeComma ?? Fmt.weekdays[d.date.weekday - 1].capitalizedFirst, d.items)
        }

        // --- il meglio dell'anno / dell'estate / del mese
        for g in days.grouped(by: \.date.year) {
            let y = g.key, its = g.items.flatMap(\.items)
            if its.count >= 50 && (y < today.year || today.month == 12) { add("year", "year-\(y)", "Il meglio del \(y)", counts(its), its) }
            let summer = g.items.filter { (6...8).contains($0.date.month) }.flatMap(\.items)
            if summer.count >= 40 && (y < today.year || today.month > 8) { add("season", "summer-\(y)", "Estate \(y)", "Giugno – agosto", summer) }
        }
        let cut = (today.year - 2) * 12 + today.month
        for g in days.grouped(by: { $0.date.year * 12 + $0.date.month }) {
            let d = g.items[0].date, its = g.items.flatMap(\.items)
            if its.count >= 40 && g.key >= cut && g.key != today.year * 12 + today.month {
                add("month", String(format: "month-%d-%02d", d.year, d.month), Fmt.month(its[0].taken), counts(its), its)
            }
        }

        // --- luoghi ricorrenti (almeno tre visite)
        for g in items.filter({ $0.place?.nonEmpty != nil }).grouped(by: { $0.place! }) where g.items.count >= 30 {
            if Set(g.items.map { Fmt.dt($0.taken).epochDay }).count >= 3 && far(home, g.items[0], 30) != false {
                add("place", "place-\(g.key)", g.key.beforeComma, Fmt.dateRange(g.items[0].taken, g.items[g.items.count - 1].taken), g.items)
            }
        }

        let rank = ["onthisday": 0, "trip": 1, "day": 2, "month": 3, "season": 4, "year": 5, "place": 7]
        let recent = Fmt.now() - 120 * 86400
        func order(_ m: Memory) -> [Double] {
            [m.favorite ? 0 : 1, m.kind == "onthisday" ? 0 : 1, m.end > recent ? 0 : 1, ["trip", "day", "month"].contains(m.kind) ? -m.end : 0, Double(rank[m.kind] ?? 9), -m.end]
        }
        return out.map { (order($0), $0) }.sorted { $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
    }
}
