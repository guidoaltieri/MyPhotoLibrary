import AVFoundation
import Foundation
import PhotoEngine
import Photos

/// Tiene la fototeca aggiornata: libreria Foto (con le novità in tempo reale), cartelle e cloud.
/// Prima passata veloce con i soli dati dell'elenco; poi, con calma, fotocamera, scatto e luogo di ogni file.
@MainActor
final class Scanner: NSObject, PHPhotoLibraryChangeObserver {
    static let shared = Scanner()
    private var model: AppModel { .shared }
    private var lib: Library { model.lib }
    private var scanningDevice = false, deviceAgain = false, observing = false
    private var enriching: Task<Void, Never>?, enrichAgain = false
    private var running: [Int64: Task<Void, Never>] = [:]
    private(set) var problems: [Int64: String] = [:]

    // MARK: avvio

    func start() async {
        await scanDevice()
        let sources = await model.read { $0.sources() }
        for s in sources where s.kind != "device" && s.enabled {
            // i cloud si rileggono al massimo ogni sei ore; le cartelle a ogni avvio
            if s.kind == "folder" || Date().timeIntervalSince1970 - (s.lastScan ?? 0) > 6 * 3600 { scan(s) }
        }
        enrich()
    }

    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in try? await Task.sleep(for: .seconds(1)); ImageStore.shared.forgetAssets(); await self.scanDevice() }
    }

    func isScanning(_ id: Int64) -> Bool { running[id] != nil }

    // MARK: libreria Foto

    private nonisolated static func token() -> String { String(format: "%.0f", Fmt.now()) }

    nonisolated static func meta(_ a: PHAsset) -> MediaMeta {
        var m = MediaMeta(kind: a.mediaType == .video ? "video" : "photo", taken: a.creationDate?.timeIntervalSince1970)
        m.width = a.pixelWidth; m.height = a.pixelHeight
        if a.mediaType == .video { m.duration = a.duration }
        if let l = a.location { m.lat = l.coordinate.latitude; m.lon = l.coordinate.longitude; m.alt = l.verticalAccuracy >= 0 ? l.altitude : nil }
        let s = a.mediaSubtypes
        for (t, f) in [(PHAssetMediaSubtype.photoLive, "live"), (.photoPanorama, "panorama"), (.photoScreenshot, "screenshot"), (.photoDepthEffect, "portrait"), (.videoHighFrameRate, "slomo")] where s.contains(t) { m.flags.insert(f) }
        if a.burstIdentifier != nil { m.flags.insert("burst") }
        if a.playbackStyle == .imageAnimated { m.flags.insert("animated") }
        m.finish(name: "", size: 0, mtime: (a.modificationDate ?? a.creationDate)?.timeIntervalSince1970 ?? 0)
        m.mime = nil
        return m
    }

    func scanDevice() async {
        guard model.photoAccess == .authorized || model.photoAccess == .limited else { return }
        if scanningDevice { deviceAgain = true; return }
        scanningDevice = true
        defer { scanningDevice = false }
        if !observing { observing = true; PHPhotoLibrary.shared().register(self) }
        repeat {
            deviceAgain = false
            let limited = model.photoAccess == .limited
            let changed = await Task.detached(priority: .userInitiated) { [lib] in Self.readDevice(lib, limited: limited) }.value
            model.task = nil
            if changed { model.changed(now: true) }
        } while deviceAgain
        enrich()
    }

    /// true se è cambiato qualcosa.
    private nonisolated static func readDevice(_ lib: Library, limited: Bool) -> Bool {
        let sid = lib.sources().first { $0.kind == "device" }?.id ?? lib.addSource(kind: "device", name: "Foto", path: "")
        let known = lib.known(sid), token = token(), o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let all = PHAsset.fetchAssets(with: o)
        var changed = false, i = 0
        while i < all.count {
            let end = min(i + 300, all.count)
            var seen: [String] = []
            autoreleasepool {
                lib.db.transaction {
                    for k in i..<end {
                        let a = all.object(at: k)
                        guard a.mediaType == .image || a.mediaType == .video else { continue }
                        let path = "ph://\(a.localIdentifier)", mtime = (a.modificationDate ?? a.creationDate)?.timeIntervalSince1970 ?? 0
                        if let old = known[path] {
                            if old.favorite != a.isFavorite, let it = lib.item(path: path) { lib.setFavorite([it.id], a.isFavorite); changed = true }
                            if abs((old.mtime ?? 0) - mtime) < 1 { seen.append(path); continue }
                        }
                        let old = lib.item(path: path)
                        var m = meta(a)
                        // cambiata in Foto (basta un preferito): fotocamera e scatto, già letti dal file, restano
                        if let old { m.filesize = old.filesize; if old.flags.contains("raw") { m.flags.insert("raw") } }
                        let id = lib.upsert(source: sid, path: path, name: old?.name ?? "", relpath: old?.relpath ?? "", m, token: token, merge: old != nil)
                        if old?.lat != nil, m.lat == nil { lib.locationRemoved(id) }
                        if a.isFavorite { lib.setFavorite([id], true) }
                        changed = true
                    }
                    lib.markSeen(seen, token: token)
                }
            }
            i = end
            if changed && all.count > 600 {
                let done = i, total = all.count
                Task { @MainActor in AppModel.shared.task = TaskStatus(label: "Lettura della libreria", done: done, total: total); AppModel.shared.changed() }
            }
        }
        // con l'accesso limitato (o revocato) un elenco vuoto è normale: le foto non più condivise spariscono
        if all.count == 0 && limited { for p in known.keys { if let it = lib.item(path: p) { lib.forget([it.id]) } }; return !known.isEmpty }
        let r = lib.finishScan(sid, token: token, totalKnown: known.count, remote: false)
        lib.hideCopies()
        return changed || r.removed > 0
    }

    // MARK: cartelle e cloud

    func scan(_ s: Source) {
        guard running[s.id] == nil else { return }
        problems[s.id] = nil
        running[s.id] = Task {
            let message = await Task.detached(priority: .utility) { [lib] in
                let m = s.kind == "cloud" ? await Self.readCloud(lib, s) : await Self.readFolder(lib, s)
                Dates.fixGuesses(lib)     // il file non aveva una data: vale la cartella
                return m
            }.value
            running[s.id] = nil
            problems[s.id] = message
            if model.task?.label.hasPrefix(s.name) == true { model.task = nil }
            model.changed(now: true)
            enrich()
        }
    }

    func stop(_ id: Int64) { running[id]?.cancel(); running[id] = nil }

    private nonisolated static func progress(_ s: Source, _ n: Int) {
        Task { @MainActor in AppModel.shared.task = TaskStatus(label: "\(s.name): \(Fmt.count(n, "elemento", "elementi"))"); AppModel.shared.changed() }
    }

    private nonisolated static func readFolder(_ lib: Library, _ s: Source) async -> String? {
        guard let root = Folders.url(s.id) else { return "La cartella non è più accessibile: scollegala e aggiungila di nuovo." }
        let known = lib.known(s.id), token = token(), base = root.standardizedFileURL.path + "/"
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return "La cartella non si può leggere." }
        var n = 0, seen: [String] = []
        while let u = e.nextObject() as? URL {
            guard MediaInfo.isMedia(u.lastPathComponent), let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let full = u.standardizedFileURL.path
            guard full.hasPrefix(base) else { continue }
            let rel = String(full.dropFirst(base.count)), path = "file://\(s.id)/\(rel)", size = Int64(v.fileSize ?? 0), mtime = v.contentModificationDate?.timeIntervalSince1970 ?? 0
            n += 1
            if let k = known[path], k.size == size, abs((k.mtime ?? 0) - mtime) < 2 { seen.append(path); continue }
            let m = await Self.fileMeta(u, rel, size: size, mtime: mtime)
            lib.upsert(source: s.id, path: path, name: u.lastPathComponent, relpath: rel, m, token: token)
            if n % 40 == 0 { progress(s, n) }
        }
        lib.markSeen(seen, token: token)
        return lib.finishScan(s.id, token: token, totalKnown: known.count, remote: true).message
    }

    /// Metadati di un file locale.
    nonisolated static func fileMeta(_ u: URL, _ rel: String, size: Int64, mtime: Double) async -> MediaMeta {
        let name = u.lastPathComponent
        var m: MediaMeta
        if MediaInfo.isVideo(name) { m = await videoMeta(AVURLAsset(url: u), name, rel) } else {
            let h = try? FileHandle(forReadingFrom: u)
            defer { try? h?.close() }
            m = (try? h?.read(upToCount: Exif.headerSize)).flatMap { Exif.read($0 ?? Data(), name: name, relPath: rel) } ?? MediaMeta()
            if m.width == nil, let p = CGImageSourceCreateWithURL(u as CFURL, nil).flatMap({ CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }) {
                m.width = p[kCGImagePropertyPixelWidth] as? Int; m.height = p[kCGImagePropertyPixelHeight] as? Int
            }
        }
        m.finish(name: name, size: size, mtime: mtime)
        m.exif["Nome file"] = name   // segna che i dati del file sono stati letti
        return m
    }

    nonisolated static func videoMeta(_ a: AVAsset, _ name: String, _ rel: String) async -> MediaMeta {
        var m = MediaMeta(kind: "video")
        m.duration = (try? await a.load(.duration)).map { $0.seconds.isFinite ? $0.seconds : 0 }
        if let t = try? await a.loadTracks(withMediaType: .video).first, let (size, tr, fps) = try? await t.load(.naturalSize, .preferredTransform, .nominalFrameRate) {
            let r = size.applying(tr)
            m.width = Int(abs(r.width)); m.height = Int(abs(r.height)); m.fps = Double(fps)
        }
        if let d = try? await a.load(.creationDate), let v = try? await d.load(.dateValue) { m.taken = v.timeIntervalSince1970 }
        for i in (try? await a.load(.metadata)) ?? [] {
            guard let v = try? await i.load(.stringValue) else { continue }
            switch i.identifier {
            case .quickTimeMetadataLocationISO6709?, .quickTimeUserDataLocationISO6709?, .identifier3GPUserDataLocation?:
                if let c = MediaInfo.iso6709(v) { m.lat = c.lat; m.lon = c.lon; m.alt = c.alt }
            case .quickTimeMetadataModel?: m.model = v; m.exif["Modello"] = v
            case .quickTimeMetadataMake?: m.make = v; m.exif["Produttore"] = v
            case .quickTimeMetadataSoftware?: m.software = v; m.exif["Software"] = v
            case .quickTimeMetadataCreationDate?: if let t = MediaInfo.parseExifDate(v) { m.taken = t }
            default: break
            }
        }
        m.flags = MediaInfo.videoFlags(name: name, fps: m.fps, relPath: rel)
        return m
    }

    private nonisolated static func readCloud(_ lib: Library, _ s: Source) async -> String? {
        let known = lib.known(s.id), token = token()
        var queue = [""], n = 0, failed = 0, firstError: String?
        // quattro cartelle alla volta
        await withTaskGroup(of: (String, Result<[RemoteEntry], Error>).self) { g in
            var active = 0
            func fill() { while active < 4, let d = queue.popLast() { active += 1; g.addTask { (d, await Result.from { try await Cloud.run { try Cloud.list(s.path, d) } }) } } }
            fill()
            while let (_, r) = await g.next() {
                active -= 1
                if Task.isCancelled { failed += 1; g.cancelAll(); break }
                switch r {
                case .failure(let e): failed += 1; firstError = firstError ?? e.localizedDescription
                case .success(let list):
                    queue += list.filter { $0.isDir && !$0.name.hasPrefix(".") }.map(\.path)
                    var seen: [String] = []
                    lib.db.transaction {
                        for f in list where !f.isDir && MediaInfo.isMedia(f.name) {
                            let path = "cloud://\(s.id)/\(f.path)"
                            n += 1
                            if let k = known[path] {
                                // stesso file con un'altra data: alcuni cloud la cambiano da soli
                                if k.size == f.size { if abs((k.mtime ?? 0) - f.modified) < 2 { seen.append(path) } else { lib.touchFile(path, size: f.size, mtime: f.modified, token: token) }; continue }
                            }
                            var m = MediaMeta(kind: MediaInfo.isVideo(f.name) ? "video" : "photo")
                            m.finish(name: f.name, size: f.size, mtime: f.modified)
                            lib.upsert(source: s.id, path: path, name: f.name, relpath: f.path, m, token: token)
                        }
                        lib.markSeen(seen, token: token)
                    }
                    progress(s, n)
                }
                fill()
            }
        }
        let r = lib.finishScan(s.id, token: token, totalKnown: known.count, remote: true, complete: failed == 0)
        lib.hideCopies()
        if failed > 0 { return firstError.map { "\(Fmt.count(failed, "cartella non letta", "cartelle non lette")): \($0)" } }
        return r.message
    }

    // MARK: dati dei file

    /// Completa nome, fotocamera, scatto e luogo, dal più recente; sui cloud legge solo l'inizio di ogni file.
    func enrich() {
        // chiesto mentre finisce il giro di prima (es. un preferito appena messo): se ne fa un altro
        guard enriching == nil else { enrichAgain = true; return }
        enrichAgain = false
        enriching = Task {
            let sources = await model.read { $0.sources().filter(\.enabled) }
            for s in sources {
                var skip = Set<Int64>(), rounds = 0   // file che non rispondono: si riprovano poco dopo, poi al prossimo avvio
                while !Task.isCancelled {
                    if s.kind == "cloud" && !NetworkState.shared.allowsBulk { break }
                    let batch = await model.read { $0.toEnrich(source: s.id, limit: 60 + skip.count) }.filter { !skip.contains($0.id) }
                    if batch.isEmpty {
                        if skip.isEmpty || rounds == 3 { break }
                        rounds += 1; skip = []
                        try? await Task.sleep(for: .seconds(6))
                        continue
                    }
                    let failed = await Task.detached(priority: .utility) { [lib] in await Self.enrich(lib, batch, s) }.value
                    skip.formUnion(failed)
                    if skip.count > 200 { break }
                    model.changed()
                }
            }
            if Settings.placeNames, await model.read({ lib in lib.namePlaces { PlaceNames.nearest(lat: $0, lon: $1)?.name } }) > 0 { model.changed(now: true) }
            await hash()
            enriching = nil
            if enrichAgain { enrich() }
        }
    }

    /// Restituisce gli elementi che non si sono potuti leggere.
    private nonisolated static func enrich(_ lib: Library, _ items: [Item], _ s: Source) async -> Set<Int64> {
        var failed = Set<Int64>(), out: [(Int64, String, MediaMeta)] = []
        await withTaskGroup(of: (Item, String, MediaMeta?).self) { g in
            var it = items.makeIterator()
            func add() { if let i = it.next() { g.addTask(priority: .utility) { let (n, m) = await details(i, s); return (i, n, m) } } }
            for _ in 0..<4 { add() }
            while let (i, n, m) = await g.next() {
                if let m { out.append((i.id, n, m)) } else {
                    failed.insert(i.id)
                    // il nome si sa comunque; il resto si rilegge più avanti
                    if i.name.isEmpty, !n.isEmpty { out.append((i.id, n, MediaMeta(kind: i.kind))) }
                }
                add()
            }
        }
        lib.db.transaction { for (id, n, m) in out { lib.enrich(id, name: s.kind == "device" ? n : nil, relpath: s.kind == "device" ? n : nil, m) } }
        if s.kind == "cloud" { lib.pairLivePhotos(s.id) }
        return failed
    }

    private nonisolated static func details(_ i: Item, _ s: Source) async -> (String, MediaMeta?) {
        switch Files.location(i) {
        case .device(let id):
            guard let a = ImageStore.shared.phAsset(id), let r = Files.resources(a).main else { return (i.name, nil) }
            let name = r.originalFilename
            var m = MediaMeta(kind: i.kind)
            if !i.isVideo {
                guard let d = await Files.head(r, bytes: Exif.headerSize) else { return (name, nil) }
                m = Exif.read(d, name: name) ?? m
            }
            m.filesize = Files.size(r)
            m.mime = MediaInfo.mimeType(name)
            // data, dimensioni e posizione sono quelle della libreria Foto
            m.taken = nil; m.width = nil; m.height = nil; m.orientation = nil
            m.flags.formUnion(MediaInfo.isRaw(name) ? ["raw"] : [])
            m.flags.remove("panorama")
            m.exif["Nome file"] = name
            return (name, m)
        case .cloud(let full):
            var m: MediaMeta
            if i.isVideo {
                guard let u = try? await Cloud.run({ try Cloud.url(full) }) else { return (i.name, nil) }
                m = await videoMeta(AVURLAsset(url: u), i.name, i.relpath)
                if m.duration == nil { return (i.name, nil) }
            } else {
                guard let d = try? await Cloud.head(full, bytes: 128 * 1024) else { return (i.name, nil) }
                m = Exif.read(d, name: i.name, relPath: i.relpath) ?? MediaMeta()
            }
            m.exif["Nome file"] = i.name
            return (i.name, m)
        case .file(let u, _):
            return (i.name, await fileMeta(u, i.relpath, size: i.filesize, mtime: i.mtime ?? 0))
        case nil: return (i.name, nil)
        }
    }

    /// Impronte delle foto della libreria per trovare i duplicati (non per i cloud: andrebbero scaricate).
    private func hash() async {
        var tried = Set<Int64>()
        while !Task.isCancelled {
            let batch = await model.read { $0.missingHashes(limit: 80 + tried.count) }.filter { !tried.contains($0.id) && !$0.path.hasPrefix("cloud://") }
            guard !batch.isEmpty, tried.count < 100_000 else { return }
            for i in batch {
                tried.insert(i.id)
                guard let u = await ImageStore.shared.image(i, .tiny) else { continue }
                let id = i.id
                await Task.detached(priority: .background) { [lib] in if let h = Renderer.dhash(u) { lib.setDhash(id, h) } }.value
            }
        }
    }
}

extension Result where Failure == Error {
    static func from(_ f: () async throws -> Success) async -> Self { do { return .success(try await f()) } catch { return .failure(error) } }
}
