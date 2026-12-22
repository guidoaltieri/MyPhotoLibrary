import Foundation

/// Elemento della fototeca come compare nelle griglie.
public struct Item: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let sourceId: Int64
    public let path: String
    public let name: String
    public let relpath: String
    public let kind: String
    public let mtime: Double?
    public let taken: Double
    public let added: Double?
    public let width: Int
    public let height: Int
    public let duration: Double?
    public let flags: String
    public let favorite: Bool
    public let hidden: Bool
    public let deleted: Double?
    public let edits: String?
    public let liveVideo: String?
    public let motionOffset: Int64?
    public let filesize: Int64
    public let orientation: Int?
    public let lat: Double?
    public let lon: Double?
    public let place: String?

    public var isVideo: Bool { kind == "video" }
    public var isLive: Bool { liveVideo != nil || has("live") }
    public func has(_ flag: String) -> Bool { !flags.isEmpty && flags.split(separator: ",").contains { $0 == flag } }

    init(_ r: Row) {
        id = r.int64("id") ?? 0
        sourceId = r.int64("source_id") ?? 0
        path = r.str("path") ?? ""
        relpath = r.str("relpath") ?? ""
        name = r.str("name") ?? ""
        kind = r.str("kind") ?? "photo"
        mtime = r.double("mtime")
        taken = r.double("taken") ?? 0
        added = r.double("added")
        width = r.int("width") ?? 0
        height = r.int("height") ?? 0
        duration = r.double("duration")
        flags = r.str("flags") ?? ""
        favorite = r.bool("favorite")
        hidden = r.bool("hidden")
        deleted = r.double("deleted")
        edits = r.str("edits")
        liveVideo = r.str("live_video")
        motionOffset = r.int64("motion_offset")
        filesize = r.int64("filesize") ?? 0
        orientation = r.int("orientation")
        lat = r.double("lat")
        lon = r.double("lon")
        place = r.str("place")
    }
}

/// Tutti i dati di un elemento (scheda Informazioni).
public struct ItemDetail: Sendable {
    public let item: Item
    public let row: Row
    public let exif: [(key: String, value: String)]
    public let keywords: [String]
    public let sourceName: String
    public let sourceKind: String
    public let albums: [(id: Int64, name: String)]
    public func s(_ k: String) -> String? { row.str(k)?.nonEmpty }
    public func d(_ k: String) -> Double? { row.double(k) }
    public func i(_ k: String) -> Int? { row.int(k) }
}

public struct Source: Identifiable, Hashable, Sendable {
    public let id: Int64, kind: String, provider: String, name: String, path: String
    public let enabled: Bool, lastScan: Double?, pendingGone: Int
}

public struct Album: Identifiable, Hashable, Sendable {
    public let id: Int64, name: String, kind: String, query: String
    public let parentId: Int64?, coverId: Int64?
    public let count: Int, cover: Item?
}

/// Un anno, un mese o un giorno della libreria.
public struct Period: Identifiable, Hashable, Sendable {
    public let key: String, start: Double, end: Double, photos: Int, videos: Int
    public let ids: [Int64], places: [String], best: [Item]
    public var id: String { key }
    public var count: Int { ids.count }
}

public struct PlaceSummary: Identifiable, Hashable, Sendable {
    public let place: String, count: Int, lat: Double, lon: Double, coverId: Int64, ids: [Int64]
    public var id: String { place }
}

public struct ImportInfo: Identifiable, Hashable, Sendable {
    public let id: Int64, started: Double, origin: String, count: Int, items: [Item]
}

public struct MemoryState: Sendable { let favorite: Bool, hidden: Bool, title: String? }

public enum Level: String, CaseIterable, Sendable { case year, month, day }

/// Metadati letti da un file, pronti per il database.
public struct MediaMeta: Sendable {
    public var kind = "photo"
    public var mime: String?
    public var filesize: Int64?
    public var mtime: Double?
    public var width: Int?
    public var height: Int?
    public var orientation: Int?
    public var taken: Double?
    public var takenGuess = false
    public var make: String?
    public var model: String?
    public var lens: String?
    public var software: String?
    public var iso: Int?
    public var exposure: Double?
    public var fnumber: Double?
    public var focal: Double?
    public var focal35: Double?
    public var flash: Int?
    public var lat: Double?
    public var lon: Double?
    public var alt: Double?
    public var duration: Double?
    public var fps: Double?
    public var codec: String?
    public var flags: Set<String> = []
    public var caption: String?
    public var title: String?
    public var keywords: [String] = []
    public var rating = 0
    public var motionOffset: Int64?
    public var exif: [String: String] = [:]
    /// data di modifica EXIF: solo una stima della data di scatto
    public var modifyDate: Double?

    public init(kind: String = "photo", taken: Double? = nil) { self.kind = kind; self.taken = taken }

    /// Data assente: stime, nell'ordine, data nel nome del file, data di modifica EXIF, data del
    /// file (sulle cartelle cloud spesso è quella di caricamento).
    public mutating func finish(name: String, size: Int64, mtime: Double) {
        filesize = size
        self.mtime = mtime
        if mime == nil { mime = MediaInfo.mimeType(name) }
        if MediaInfo.isRaw(name) { flags.insert("raw") }
        if (taken ?? 0) == 0 {
            taken = MediaInfo.dateFromName(name) ?? modifyDate ?? mtime
            takenGuess = true
        }
        if !MediaInfo.validCoords(lat, lon) { lat = nil; lon = nil }
    }

    /// Valori delle colonne lette dalla scansione.
    var columns: [(String, SQLValue)] {
        [("kind", kind.sql), ("mime", mime.sql), ("filesize", filesize.sql), ("mtime", mtime.sql), ("width", width.sql), ("height", height.sql),
         ("orientation", orientation.sql), ("taken", taken.sql), ("taken_guess", takenGuess.sql), ("make", make.sql), ("model", model.sql),
         ("lens", lens.sql), ("software", software.sql), ("iso", iso.sql), ("exposure", exposure.sql), ("fnumber", fnumber.sql),
         ("focal", focal.sql), ("focal35", focal35.sql), ("flash", flash.sql), ("lat", lat.sql), ("lon", lon.sql), ("alt", alt.sql),
         ("duration", duration.sql), ("fps", fps.sql), ("codec", codec.sql), ("flags", flags.sorted().joined(separator: ",").sql),
         ("caption", caption.sql), ("title", title.sql), ("keywords", JSON.array(keywords).sql), ("rating", rating.sql),
         ("motion_offset", motionOffset.sql), ("exif", JSON.object(exif).sql)]
    }
}

/// JSON minimo per le colonne del database (chiavi ordinate, così le ricette si confrontano come testo).
enum JSON {
    static func string(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "\t": o += "\\t"
            default: if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
            }
        }
        return o + "\""
    }
    static func array(_ k: [String]) -> String {
        "[" + Set(k.map(\.trimmed).filter { !$0.isEmpty }).sorted().map(string).joined(separator: ",") + "]"
    }
    static func object(_ m: [String: String]) -> String {
        "{" + m.sorted { $0.key < $1.key }.map { "\(string($0.key)):\(string($0.value))" }.joined(separator: ",") + "}"
    }
    static func parse(_ s: String?) -> Any? {
        s.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
    }
    static func strings(_ s: String?) -> [String] { s == nil || s == "[]" ? [] : (parse(s) as? [Any] ?? []).map { "\($0)" } }
}
