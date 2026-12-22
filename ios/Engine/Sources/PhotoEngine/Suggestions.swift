import Foundation

/// Pagina «Suggerimenti» e fogli «Modifica data e luogo»: testi e riepiloghi.
public enum Suggestions {
    public static let emptyDates = "Le date delle foto sono coerenti con le cartelle che le contengono (es. 2024/05 → maggio 2024)."
    public static let emptyPlaces = "Nessuna foto senza posizione ha un luogo nel nome della cartella o del file."
    public static let datesText = "Queste foto si trovano in cartelle che indicano una data diversa. Applicando il suggerimento la data diventa "
        + "coerente con la cartella; giorno e ora restano quelli originali, oppure si usa la data nel nome del file se corrisponde."
    public static let placesText = "Queste foto non hanno una posizione, ma il nome della cartella o del file cita un luogo "
        + "(es. «Vacanze Parigi»). Applicando il suggerimento vengono collocate al centro della località."
    static let levelNote = ["zona": "posizione approssimativa (centro della zona)", "regione": "posizione approssimativa (centro della regione)",
                            "paese": "posizione approssimativa (centro del paese)"]

    /// «marzo 2026» o «3 date diverse» per un gruppo di foto.
    private static func dates(_ values: [Double], _ level: String) -> String {
        let set = Set(values.map { level == "giorno" ? Fmt.day($0) : level == "mese" ? Fmt.month($0).lowercased() : String(Fmt.dt($0).year) })
        return set.count == 1 ? set.first! : "\(set.count) date diverse"
    }

    /// (titolo, sottotitolo) di un gruppo di date.
    public static func dateCard(_ g: Dates.SuggestionGroup) -> (title: String, subtitle: String) {
        let level = g.items[0].level
        return (g.folder.nonEmpty ?? g.dir, "\(Fmt.count(g.items.count, "foto", "foto")) · ora \(dates(g.items.map(\.item.taken), level)) → "
            + "suggerita \(dates(g.items.map(\.suggested), level))")
    }

    /// (titolo, sottotitolo) di un gruppo di luoghi.
    public static func placeCard(_ g: PlaceNames.PlaceGroup) -> (title: String, subtitle: String) {
        let fromName = g.evidence == PlaceNames.fromFileName
        var sub = "\(Fmt.count(g.items.count, "foto", "foto")) · " + (fromName ? "dal nome del file · \(basename(g.dir))" : "dalla \(g.evidence)")
        if let n = levelNote[g.level] { sub += " · \(n)" }
        return (g.place, sub)
    }

    public static func dateDescription(_ items: [Item]) -> String {
        guard let first = items.map(\.taken).min(), let last = items.map(\.taken).max() else { return "" }
        return items.count == 1 ? "Attuale: \(Fmt.datetime(first))"
            : "\(Fmt.count(items.count, "elemento", "elementi")), dal \(Fmt.datetime(first)) al \(Fmt.datetime(last))"
    }

    public static func placeDescription(_ items: [Item]) -> String {
        let places = Set(items.compactMap { i in i.place?.nonEmpty ?? (i.lat == nil ? nil : Fmt.coords(i.lat, i.lon)) })
        if places.isEmpty { return "Attuale: nessuno" }
        if places.count > 1 { return "Attuale: \(places.count) luoghi diversi" }
        return "Attuale: \(places.first!)" + (items.allSatisfy { $0.lat != nil } ? "" : " (solo per alcuni elementi)")
    }
}
