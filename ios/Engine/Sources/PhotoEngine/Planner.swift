import Foundation

/// Schemi delle cartelle per importazioni e copie: anno/mese (predefinito), anno/mese/giorno, solo anno…
/// o uno schema personalizzato con {anno} {mese} {giorno} {nome_mese}.
public enum Layouts {
    public struct Layout: Hashable, Sendable { public let pattern: String, label: String }
    public static let all = [
        Layout(pattern: "{anno}/{mese}", label: "Anno/Mese (2024/05)"),
        Layout(pattern: "{anno}/{mese}/{giorno}", label: "Anno/Mese/Giorno (2024/05/12)"),
        Layout(pattern: "{anno}", label: "Anno (2024)"),
        Layout(pattern: "{anno}/{anno}-{mese}", label: "Anno/Anno-Mese (2024/2024-05)"),
        Layout(pattern: "{anno}-{mese}", label: "Anno-Mese (2024-05)"),
        Layout(pattern: "{anno}/{mese} - {nome_mese}", label: "Anno/Mese con nome (2024/05 - Maggio)"),
        Layout(pattern: "{anno}/{anno}-{mese}-{giorno}", label: "Anno/Data (2024/2024-05-12)"),
        Layout(pattern: "", label: "Nessuna: tutto nella cartella scelta"),
    ]
    public static let standard = all[0].pattern
    public static let tokens = "{anno} {mese} {giorno} {nome_mese}"

    static func format(_ part: String, _ t: LocalDateTime) -> String {
        let y = String(format: "%04d", t.year), m = Fmt.two(t.month), d = Fmt.two(t.day)
        return [("{anno}", y), ("{mese}", m), ("{giorno}", d), ("{nome_mese}", Fmt.months[t.month - 1].capitalizedFirst), ("{Y}", y), ("{M}", m), ("{D}", d)]
            .reduce(part) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// Messaggio d'errore o nil se lo schema è valido.
    public static func validate(_ layout: String) -> String? {
        if layout.contains("..") || layout.hasPrefix("/") { return "Lo schema non può contenere «..» né iniziare con «/»." }
        let left = format(layout, LocalDateTime(2024, 5, 12))
        return left.contains("{") || left.contains("}") ? "Segnaposto sconosciuto. Usa: \(tokens)" : nil
    }

    static func granularity(_ part: String) -> Character? {
        if part.contains("{giorno}") || part.contains("{D}") { return "d" }
        if part.contains("{mese}") || part.contains("{nome_mese}") || part.contains("{M}") { return "m" }
        return part.contains("{anno}") || part.contains("{Y}") ? "y" : nil
    }

    static func parts(_ layout: String) -> [String] { layout.split(separator: "/").map(String.init) }

    /// Esempio di destinazione: «kDrive/Foto/2024/05/IMG_0001.HEIC».
    public static func preview(_ layout: String, label: String) -> String {
        let rel = parts(layout).map { format($0, LocalDateTime(2024, 5, 12, 10, 30)) }.joined(separator: "/")
        return joinPath(joinPath(label, rel), "IMG_0001.HEIC")
    }
}

/// Destinazione di un'importazione o di una copia: elenca cartelle e file (nome → dimensione).
public protocol ImportTarget {
    func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64])
}

/// In quale cartella va ogni foto. Con «cartelle esistenti» una foto di maggio 2024 finisce nella cartella
/// che già rappresenta maggio 2024 anche se ha un nome diverso («05 - Maggio», «Maggio», «2024-05»…).
/// I file già presenti (stesso nome e stessa dimensione) si saltano; con lo stesso nome ma contenuto diverso
/// diventano «nome (1).jpg».
public final class Planner {
    private let target: ImportTarget
    private let parts: [String]
    private let useExisting: Bool
    private var cache: [String: (dirs: [String], files: [String: Int64])] = [:]

    public init(_ target: ImportTarget, layout: String = Layouts.standard, useExisting: Bool = true) {
        self.target = target
        self.useExisting = useExisting
        parts = Layouts.parts(layout)
    }

    private func load(_ rel: String) throws {
        if cache[rel] == nil { cache[rel] = try target.list(rel) }
    }

    /// La cartella `name` rappresenta già l'anno/mese/giorno di `t`?
    static func matches(_ name: String, _ gran: Character, _ t: LocalDateTime) -> Bool {
        let c = Dates.parseComponent(name)
        switch gran {
        case "y": return c.y == t.year && c.m == nil
        case "m": return c.m == t.month && (c.y ?? t.year) == t.year && c.d == nil
        default:
            if let d = c.d { return d == t.day && c.m == t.month && c.y == t.year }
            return c.y == nil && Dates.dayNumber(name) == t.day   // «12» dentro la cartella del mese
        }
    }

    func folder(for t: LocalDateTime) throws -> String {
        var rel = ""
        for part in parts {
            var chosen = Layouts.format(part, t)
            if useExisting, let gran = Layouts.granularity(part) {
                try load(rel)
                if !cache[rel]!.dirs.contains(chosen) {
                    if let match = cache[rel]!.dirs.first(where: { Self.matches($0, gran, t) }) { chosen = match }
                    else {   // la creeremo: vale anche per i file successivi
                        cache[rel]!.dirs.append(chosen)
                        cache[joinPath(rel, chosen)] = ([], [:])
                    }
                }
            }
            rel = joinPath(rel, chosen)
        }
        return rel
    }

    /// (percorso relativo del file, già presente). Il posto si prenota: `release` lo libera se la copia fallisce.
    public func destination(_ source: String, size: Int64, taken t: LocalDateTime) throws -> (rel: String, exists: Bool) {
        let dir = try folder(for: t)
        try load(dir)
        var name = basename(source).replacingOccurrences(of: ":", with: "-")
        if name.isEmpty { name = "Senza nome" }
        let st = stem(name), ext = name.dropFirst(st.count)
        var n = 0
        while let there = cache[dir]!.files[name] {
            // anche «IMG_1 (1).jpg» può essere la copia già fatta di questo file
            if there == size { return (joinPath(dir, name), true) }
            n += 1
            name = "\(st) (\(n))\(ext)"
        }
        cache[dir]!.files[name] = size
        return (joinPath(dir, name), false)
    }

    public func release(_ rel: String) { cache[dirname(rel)]?.files[basename(rel)] = nil }
}
