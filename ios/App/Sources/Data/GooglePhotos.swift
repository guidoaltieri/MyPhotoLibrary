import Observation
import PhotoEngine
import UIKit

/// Un archivio di Takeout su un cloud: si chiedono solo i pezzi che servono.
private struct CloudArchive: TakeoutArchive {
    let full: String, name: String, size: Int64

    func read(_ offset: Int64, _ length: Int) async throws -> Data {
        var q = URLRequest(url: try await Cloud.run { try Cloud.url(full) })
        q.setValue("bytes=\(offset)-\(offset + Int64(length) - 1)", forHTTPHeaderField: "Range")
        for attempt in 0... {
            do {
                let (d, r) = try await Cloud.session.data(for: q)
                let s = (r as? HTTPURLResponse)?.statusCode ?? 0
                // 200 = il file intero: non deve succedere, gli archivi non si scaricano
                guard s == 206 else { throw CloudError(raw: s == 200 ? "questo cloud non permette di leggere gli archivi a pezzi" : String(decoding: d.prefix(200), as: UTF8.self)) }
                guard d.count == length else { throw URLError(.networkConnectionLost) }
                return d
            } catch let e as URLError where attempt < 2 && e.code != .cancelled { try await Task.sleep(for: .seconds(2)) }
        }
        throw URLError(.unknown)
    }
}

/// Un archivio in una cartella dell'iPhone.
private struct FolderArchive: TakeoutArchive {
    let url: URL, name: String, size: Int64
    func read(_ offset: Int64, _ length: Int) async throws -> Data {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        try h.seek(toOffset: UInt64(offset))
        return try h.read(upToCount: length) ?? Data()
    }
}

private struct GoogleDestination: FileDestination {
    let target: CloudTarget
    func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) { try target.list(rel) }
    func put(_ file: URL, _ rel: String) async throws { try await Cloud.run { try target.putFile(file, rel) } }
}

/// Google Foto → cartella: gli archivi che Google Takeout salva su un cloud (o sull'iPhone) si leggono dove sono e le foto
/// passano alla destinazione, con data, luogo e didascalia. Google non offre alle app un altro accesso alla fototeca intera.
@MainActor @Observable
final class GooglePhotos {
    static let shared = GooglePhotos()
    /// segnalibro della cartella dell'iPhone con gli archivi
    nonisolated private static let folder: Int64 = -1

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    @ObservationIgnored private var flag = Copier.Flag()
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    /// in attesa che finisca la copia di iCloud Foto: una copia alla volta
    @ObservationIgnored private var pending = false

    private(set) var running = false
    private(set) var progress = CopyProgress()
    private(set) var copied = 0
    private(set) var status: String { didSet { d.set(status, forKey: "google_status") } }
    /// la cartella con gli archivi di Takeout: «drive:Takeout», oppure «file:nome» per una cartella dell'iPhone
    private(set) var archives: String { didSet { d.set(archives, forKey: "google_archives") } }
    /// destinazione nella forma di rclone («kdrive:Foto»)
    private(set) var root: String { didSet { d.set(root, forKey: "google_root") } }
    var enabled: Bool { didSet { d.set(enabled, forKey: "google_enabled"); if enabled { check(force: true) } else { stop() } } }

    private init() {
        status = d.string(forKey: "google_status") ?? ""
        archives = d.string(forKey: "google_archives") ?? ""
        root = d.string(forKey: "google_root") ?? ""
        enabled = d.bool(forKey: "google_enabled")
        refresh()
    }

    var configured: Bool { !archives.isEmpty && !root.isEmpty }
    var archivesName: String { archives.isEmpty ? "" : archives.hasPrefix("file:") ? String(archives.dropFirst(5)) : RemoteRoot.label(archives) }

    func refresh() { Task { copied = await AppModel.shared.read { $0.copiedCount(Takeout.prefix) } } }

    func chooseArchives(_ full: String) { archives = full; status = ""; restart() }

    func chooseArchives(folder u: URL) throws {
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        try Folders.save(u, for: Self.folder)
        chooseArchives("file:" + u.lastPathComponent)
    }

    /// Scelta la cartella, la copia parte subito (si può sempre fermare con l'interruttore).
    func chooseDestination(_ full: String) {
        let changed = full != root
        Task {
            // nuova destinazione: le foto vanno copiate anche lì
            if changed { await AppModel.shared.read { $0.forgetCopied(Takeout.prefix) } }
            root = full
            refresh()
            let id = await AppModel.shared.read { Self.source($0, full).0.id }
            AppModel.shared.changed(now: true)
            if changed, let s = await AppModel.shared.read({ $0.source(id) }) { Scanner.shared.scan(s) }
            if !enabled { enabled = true } else if changed { restart() } else { check(force: true) }
        }
    }

    /// La sorgente o il cloud scelto non c'è più.
    func forget(where gone: (String) -> Bool) {
        if gone(root) { stop(); root = "" }
        if gone(archives) { stop(); archives = "" }
    }

    /// La sorgente della fototeca che contiene `root` (creata se manca) e la cartella al suo interno.
    nonisolated static func source(_ lib: Library, _ root: String) -> (Source, String) {
        for s in lib.sources() where s.kind == "cloud" {
            if s.path == root { return (s, "") }
            let p = s.path.hasSuffix(":") ? s.path : s.path + "/"
            if root.hasPrefix(p) { return (s, String(root.dropFirst(p.count))) }
        }
        let (fs, path) = Remote.split(root), name = path.isEmpty ? RemoteRoot.label(String(fs.dropLast())) : basename(path)
        return (lib.source(lib.addSource(kind: "cloud", name: name, path: root, provider: String(fs.dropLast())))!, "")
    }

    // MARK: copia

    private func restart() {
        guard enabled, configured else { return }
        if task == nil { check(force: true) } else { flag.on = true; pending = true }
    }

    func stop() {
        pending = false
        flag.on = true
        if running { status = "Copia fermata: riprenderà da dove era arrivata" }
    }

    /// All'apertura dell'app (al massimo una volta all'ora) e di notte: se ci sono archivi nuovi le foto si copiano. `force` = subito.
    func check(force: Bool = false) {
        guard enabled, configured, task == nil else { return }
        if !force, d.bool(forKey: "google_complete"), Fmt.now() - d.double(forKey: "google_last") < 3600 { return }
        if Copier.shared.busy { pending = true; status = "In attesa che finisca la copia di iCloud Foto…"; return }
        guard NetworkState.shared.online || archives.hasPrefix("file:") else { status = "In attesa della connessione"; return }
        guard NetworkState.shared.allowsBulk else { status = "In attesa del Wi-Fi"; return }
        pending = false
        run()
    }

    /// Finita la copia di iCloud tocca a questa, se aspettava.
    func turn() { if pending { check(force: true) } }

    private func run() {
        running = true
        progress = CopyProgress()
        status = "Lettura degli archivi…"
        let flag = Copier.Flag()
        self.flag = flag
        UIApplication.shared.isIdleTimerDisabled = true
        let (archives, root, lib) = (archives, root, AppModel.shared.lib)
        let layout = d.string(forKey: "google_layout") ?? Layouts.standard, existing = d.object(forKey: "google_use_existing") as? Bool ?? true
        task = Task {
            let r = await Task.detached(priority: .utility) { () -> Result<(CopyResult?, [String]), Error> in
                await Result.from {
                    let takeout = try await Takeout(try await Self.files(archives))
                    if takeout.items.isEmpty { return (nil, takeout.problems) }
                    let (source, base) = Self.source(lib, root)
                    let s = GoogleSync(lib, source: source, base: base, takeout: takeout, destination: GoogleDestination(target: CloudTarget(root)), layout: layout, useExisting: existing, exifDate: Self.exifDate)
                    let import_ = lib.newImport("Google Foto")
                    let r = try await s.run(importId: import_, cancelled: { flag.on || !NetworkState.shared.allowsBulk }) { p in
                        Task { @MainActor in if GooglePhotos.shared.running { GooglePhotos.shared.progress = p }; if p.checked % 5 == 0 { AppModel.shared.changed() } }
                    }
                    return (r, takeout.problems)
                }
            }.value
            task = nil
            running = false
            UIApplication.shared.isIdleTimerDisabled = false
            refresh()
            AppModel.shared.changed(now: true)
            Scanner.shared.enrich()
            finish(r, stopped: flag.on)
            if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
            Copier.shared.turn()
            turn()
        }
    }

    private func finish(_ r: Result<(CopyResult?, [String]), Error>, stopped: Bool) {
        d.set(false, forKey: "google_complete")
        switch r {
        case .failure(let e):
            if stopped { return }
            let text = (e as? DestinationError)?.description ?? (e as? ZipError)?.description ?? e.localizedDescription
            status = "Copia interrotta: \(text)\(text.hasSuffix(".") ? "" : ".") Riprenderà da qui."
        case .success((nil, let problems)):
            d.set(true, forKey: "google_complete"); d.set(Fmt.now(), forKey: "google_last")
            status = problems.first ?? "Nessun archivio di Google Takeout in questa cartella, per ora: controllo di nuovo più tardi"
        case .success((let c?, let problems)):
            let p = c.progress, now = Fmt.now()
            if stopped { return }
            d.set(c.complete && p.errors == 0, forKey: "google_complete"); d.set(now, forKey: "google_last")
            var parts = [p.copied == 0 ? "Nessuna foto nuova negli archivi" : "Copiate \(Fmt.count(p.copied, "foto", "foto"))"]
            if p.skipped > 0 { parts.append("\(p.skipped) già presenti") }
            if p.errors > 0 { parts.append("\(p.errors) errori, si riprova al prossimo giro (\(c.messages.first ?? ""))") }
            if let first = problems.first { parts.append(first) }
            status = (c.complete ? "" : "Interrotta: riprenderà da qui. ") + parts.joined(separator: " · ") + " · \(Fmt.relativeDay(now).lowercased()) alle \(Fmt.time(now))"
        }
    }

    private nonisolated static func files(_ archives: String) async throws -> [TakeoutArchive] {
        if archives.hasPrefix("file:") {
            guard let dir = Folders.url(folder) else { throw CloudError(raw: "La cartella degli archivi non è più accessibile: sceglila di nuovo") }
            return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]).map {
                FolderArchive(url: $0, name: $0.lastPathComponent, size: Int64((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            }
        }
        return try await Cloud.run { try Cloud.list(archives) }.filter { !$0.isDir }.map { CloudArchive(full: Remote.join(archives, $0.path), name: $0.name, size: $0.size) }
    }

    /// Data di scatto dall'inizio del file (ora sull'orologio, come per le altre foto).
    private nonisolated static func exifDate(_ u: URL) -> Double? {
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        return (try? h.read(upToCount: 1 << 19)).flatMap { Exif.read($0, name: u.lastPathComponent)?.taken }
    }

    // MARK: background

    func enterBackground() {
        guard task != nil else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "google") { [weak self] in
            guard let self else { return }
            suspend()
            if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
        }
    }

    /// Il tempo in background è finito: ci si ferma, e si riprende alla riapertura.
    func suspend() { flag.on = true; status = "Interrotta: riprenderà da qui." }
}
