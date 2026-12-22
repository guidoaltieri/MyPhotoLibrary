import Foundation

/// Archivi di Google Takeout: le foto di Google Foto con i loro dati (data, luogo, didascalia, preferita).
///
/// Google non permette più alle app di leggere tutta la fototeca (dal 31 marzo 2025): l'unica copia completa è
/// quella di Takeout, che può ripetersi da sola ogni due mesi e finire su Drive, Dropbox, OneDrive o Box. Gli
/// archivi .zip si leggono dove sono, chiedendo solo i pezzi che servono: niente viene scaricato per intero.
public struct Takeout {
    public static let prefix = "google:"

    /// Una foto o un video dell'esportazione.
    public struct Item: Sendable {
        public let folder: String, name: String, size: Int64
        let entry: ZipIndex.Entry, sidecar: ZipIndex.Entry?
        /// Il contenuto, non il nome: la stessa foto torna in ogni esportazione completa e negli album.
        public var id: String { Takeout.prefix + String(format: "%08x", entry.crc) + ":\(size)" }
    }

    /// I dati di Google di una foto.
    struct Details { var title = "", taken: Double?, lat: Double?, lon: Double?, caption: String?, favorite = false, trashed = false }

    /// Archivi non leggibili (.tgz, o ancora in caricamento).
    public private(set) var problems: [String] = []
    /// Foto e video, una volta sola anche se sono in più album.
    public private(set) var items: [Item] = []

    public init(_ archives: [TakeoutArchive]) async throws {
        var media: [(String, String, ZipIndex.Entry)] = [], sidecars: [String: [String: ZipIndex.Entry]] = [:]
        for a in archives.sorted(by: { $0.name < $1.name }) {
            let low = a.name.lowercased()
            if low.contains("takeout"), low.hasSuffix(".tgz") || low.hasSuffix(".tar.gz") { problems.append("\(a.name): scegli il formato .zip in Takeout") }
            guard low.hasSuffix(".zip") else { continue }
            let entries: [ZipIndex.Entry]
            do { entries = try await ZipIndex.read(a) } catch is ZipError { problems.append("\(a.name): archivio incompleto"); continue }
            for e in entries {
                let folder = dirname(e.name), name = basename(e.name)
                if name.lowercased().hasSuffix(".json") { sidecars[folder, default: [:]][String(name.dropLast(5))] = e } else if MediaInfo.isMedia(name) { media.append((folder, name, e)) }
            }
        }
        var index: [String: Int] = [:]
        for (folder, name, e) in media {
            let side = Self.findSidecar(name, sidecars[folder] ?? [:])
            // il resto dell'esportazione (Drive, Chat…) non c'entra: vale solo ciò che ha i dati di Google Foto
            if side == nil, !folder.split(separator: "/").contains(where: { $0.lowercased().hasPrefix("google ") }) { continue }
            let i = Item(folder: folder, name: name, size: e.size, entry: e, sidecar: side)
            if let n = index[i.id] { if items[n].sidecar == nil, side != nil { items[n] = i } } else { index[i.id] = items.count; items.append(i) }
        }
    }

    // MARK: regole di Takeout

    private static let suffix = ".supplemental-metadata"      // Takeout accorcia i nomi lunghi: «….jpg.supplemental-me.json»
    private static let edited = "-(edited|modificat[oa]|bearbeitet|modifié|editad[oa]|bewerkt|edytowane)$"

    /// Il .json di `name` tra quelli della stessa cartella (nome senza «.json» → valore).
    static func findSidecar<T>(_ name: String, _ sidecars: [String: T]) -> T? {
        var st = stem(name)
        let ext = String(name.dropFirst(st.count))
        var copy = ""                                         // «IMG(1).jpg» → «IMG.jpg(1).json»
        if let r = st.range(of: "\\(\\d+\\)$", options: .regularExpression) { copy = String(st[r]); st.removeSubrange(r) }
        let plain = st.replacingOccurrences(of: edited, with: "", options: [.regularExpression, .caseInsensitive])
        for s in plain == st ? [st] : [st, plain] {
            let full = s + ext + suffix
            for n in stride(from: full.count, through: min(s.count + ext.count, 40), by: -1) { if let v = sidecars[full.prefix(n) + copy] { return v } }
        }
        if [".mp4", ".mov"].contains(ext.lowercased()) {      // il video di una Live Photo usa i dati della foto
            for e in [".HEIC", ".heic", ".JPG", ".jpg", ".JPEG", ".jpeg"] { for full in [st + e + suffix + copy, st + e + copy] { if let v = sidecars[full] { return v } } }
        }
        return nil
    }

    static func parseDetails(_ json: Data) throws -> Details {
        guard let d = try JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw ZipError("dati di Google non validi") }
        func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }
        func flag(_ v: Any?) -> Bool { (v as? Bool) ?? (v as? String == "true") }
        var r = Details()
        r.title = d["title"] as? String ?? ""
        r.taken = number((d["photoTakenTime"] as? [String: Any])?["timestamp"])
        // il luogo corretto a mano su Google viene prima; 0,0 = nessun luogo
        for k in ["geoData", "geoDataExif"] where r.lat == nil {
            let g = d[k] as? [String: Any], la = number(g?["latitude"]) ?? 0, lo = number(g?["longitude"]) ?? 0
            if la != 0 || lo != 0 { r.lat = la; r.lon = lo }
        }
        r.caption = (d["description"] as? String)?.trimmed.nonEmpty
        r.favorite = flag(d["favorited"])
        r.trashed = flag(d["trashed"])
        return r
    }

    /// (data, stimata). Google dà l'istante senza il fuso: se il file ha la stessa data con l'ora del luogo dello
    /// scatto, vale quella (come per le altre foto). Se sono diverse, è stata corretta su Google.
    static func bestDate(folder: String, name: String, google: Double?, exif: Double?) -> (Double, Bool) {
        if let google {
            guard let exif else { return (google, false) }
            let diff = abs(exif - google), rest = diff.truncatingRemainder(dividingBy: 900)
            return (diff <= 14 * 3600 + 60 && min(rest, 900 - rest) <= 2 ? exif : google, false)
        }
        if let exif { return (exif, false) }
        if let t = MediaInfo.dateFromName(name) { return (t, true) }
        if let r = folder.range(of: "\\b(19|20)\\d\\d$", options: .regularExpression), let y = Int(folder[r]), let t = MediaInfo.ts(y, 1, 1) { return (t, true) }
        return (Fmt.now(), true)
    }
}

/// Dove GoogleSync scrive le foto.
public protocol FileDestination: ImportTarget {
    func put(_ file: URL, _ rel: String) async throws
}

/// Copia di Google Foto in una cartella che è anche una sorgente della fototeca: cartelle per data, foto subito in
/// libreria con i dati di Google. Una foto alla volta passa da un file temporaneo; gli archivi restano dove sono.
public final class GoogleSync {
    private let lib: Library, source: Source, base: String, takeout: Takeout, dest: FileDestination, planner: Planner, exifDate: (URL) -> Double?

    /// `base`: la cartella scelta, dentro la sorgente («» se è la sorgente stessa). `exifDate` legge la data di scatto di una foto.
    public init(_ lib: Library, source: Source, base: String = "", takeout: Takeout, destination: FileDestination, layout: String, useExisting: Bool,
                exifDate: @escaping (URL) -> Double?) {
        (self.lib, self.source, self.base, self.takeout, dest, self.exifDate) = (lib, source, base, takeout, destination, exifDate)
        planner = Planner(destination, layout: layout, useExisting: useExisting)
    }

    public func run(importId: Int64?, cancelled: () -> Bool = { false }, progress: (CopyProgress) -> Void = { _ in }) async throws -> CopyResult {
        lib.pruneGoogle(source: source.id)
        var p = CopyProgress(), messages: [String] = [], failed = 0
        // copiate quando i dati di Google non c'erano ancora (archivio arrivato dopo): si aggiungono, senza ricopiarle
        for i in takeout.items {
            guard let s = i.sidecar, lib.isCopied(i.id), lib.needsRemoteMeta(source: source.id, i.id) else { continue }
            if cancelled() { break }
            if let d = try? Takeout.parseDetails(await s.data()), let t = d.taken {
                lib.applyRemoteMeta(source: source.id, i.id, taken: t, lat: d.lat, lon: d.lon, caption: d.caption, favorite: d.favorite)
            }
        }
        let todo = takeout.items.filter { !lib.isCopied($0.id) }, token = "google-\(Int(Fmt.now()))"
        p.total = todo.count
        defer { lib.pairLivePhotos(source.id) }
        for i in todo {
            if cancelled() { return CopyResult(progress: p, messages: messages, complete: false) }
            p.checked += 1
            p.current = i.name
            progress(p)
            do {
                switch try await copy(i, token, importId, cancelled) {
                case true?: p.copied += 1; p.bytes += i.size
                case false?: p.skipped += 1
                case nil: break
                }
                failed = 0
            } catch let e as DestinationError { throw e } catch {
                if cancelled() || error is CancellationError { return CopyResult(progress: p, messages: messages, complete: false) }
                // gli elementi che non si sono potuti leggere sono errori: si ritentano al giro successivo
                p.errors += 1
                if messages.count < 20 { messages.append("\(i.name): \(String("\(error)".prefix(200)))") }
                if !(error is ZipError) { failed += 1 }
                if failed >= CopyEngine.stopAfterErrors { throw DestinationError("Copia interrotta dopo \(failed) errori di seguito. Ultimo errore: \(String("\(error)".prefix(200)))") }
            }
        }
        p.current = ""
        progress(p)
        return CopyResult(progress: p, messages: messages, complete: true)
    }

    /// true copiata, false già presente nella destinazione, nil da saltare.
    private func copy(_ i: Takeout.Item, _ token: String, _ importId: Int64?, _ cancelled: () -> Bool) async throws -> Bool? {
        var d = Takeout.Details()
        if let s = i.sidecar { d = try Takeout.parseDetails(await s.data()) }
        if d.trashed { return nil }                            // nel cestino di Google
        let video = MediaInfo.isVideo(i.name), fm = FileManager.default
        let st = stem(i.name), title = stem(d.title), name = st.count >= 40 && title.count > st.count && title.hasPrefix(st) ? title + i.name.dropFirst(st.count) : i.name
        let dir = fm.temporaryDirectory.appendingPathComponent("google-\(UUID().uuidString)", isDirectory: true), file = dir.appendingPathComponent("originale." + fileExtension(i.name))
        defer { try? fm.removeItem(at: dir) }
        func extract() async throws {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            guard fm.createFile(atPath: file.path, contents: nil) else { throw DestinationError("Spazio insufficiente sull'iPhone") }
            let h = try FileHandle(forWritingTo: file)
            defer { try? h.close() }
            try await i.entry.stream(cancelled: cancelled) { try h.write(contentsOf: $0) }
        }
        var exif: Double?
        // la data delle foto si legge anche dal file; un video già presente invece non si scarica
        if !video { try await extract(); exif = exifDate(file) }
        let (taken, guess) = Takeout.bestDate(folder: i.folder, name: i.name, google: d.taken, exif: exif)
        let (rel, exists) = try planner.destination(name, size: i.size, taken: Fmt.dt(taken))
        if !exists {
            do {
                if video { try await extract() }
                try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: taken)], ofItemAtPath: file.path)
                try await dest.put(file, rel)
            } catch { planner.release(rel); throw error }
        }
        // già presente (copiata prima, o da un'altra copia): entra comunque in libreria
        let full = joinPath(base, rel)
        var m = MediaMeta(kind: video ? "video" : "photo", taken: taken)
        (m.lat, m.lon, m.caption) = (d.lat, d.lon, d.caption)
        m.finish(name: basename(rel), size: i.size, mtime: taken)
        m.takenGuess = guess
        lib.db.transaction {
            let id = lib.upsert(source: source.id, path: "cloud://\(source.id)/\(full)", name: basename(rel), relpath: full, m, token: token, importId: importId, merge: true)
            if !guess { lib.keepRemoteMeta(id, location: d.lat != nil, caption: d.caption != nil) }
            if d.favorite { lib.setFavorite([id], true) }
            lib.markCopied(i.id, path: full)
        }
        return !exists
    }
}
