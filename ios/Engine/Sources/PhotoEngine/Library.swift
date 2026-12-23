import Foundation

/// La fototeca: viste, album, duplicati, scansione (stesso modello di ArchPhotos e dell'app Android).
public final class Library: @unchecked Sendable {
    public let db: Database

    /// campi modificati dall'utente (non sovrascritti dalla scansione)
    static let userColumns: Set<String> = ["taken", "taken_guess", "lat", "lon", "alt", "caption", "title", "keywords", "rating"]
    static let listColumns = "id, source_id, path, name, relpath, kind, mtime, taken, added, width, height, duration, flags, "
        + "favorite, hidden, deleted, edits, live_video, motion_offset, filesize, orientation, lat, lon, place"
    static let base = "deleted IS NULL AND hidden = 0 AND paired = 0"
    static let enabled = "source_id IN (SELECT id FROM sources WHERE enabled = 1)"

    public struct ViewDef: Sendable { public let key: String, label: String, cond: String, order: String }

    private static func flag(_ key: String, _ label: String, _ flag: String) -> ViewDef {
        ViewDef(key: key, label: label, cond: "\(base) AND instr(flags, '\(flag)') > 0", order: "taken")
    }

    public static let views: [ViewDef] = [
        ViewDef(key: "library", label: "Libreria", cond: base, order: "taken"),
        ViewDef(key: "favorites", label: "Preferiti", cond: "\(base) AND favorite = 1", order: "taken"),
        ViewDef(key: "recents", label: "Aggiunti di recente", cond: base, order: "added DESC, taken DESC"),
        ViewDef(key: "videos", label: "Video", cond: "\(base) AND kind = 'video'", order: "taken"),
        flag("selfies", "Selfie", "selfie"),
        ViewDef(key: "live", label: "Live Photo", cond: "\(base) AND (live_video IS NOT NULL OR instr(flags, 'live') > 0)", order: "taken"),
        flag("portrait", "Ritratti", "portrait"), flag("panorama", "Panoramiche", "panorama"), flag("slomo", "Rallentatore", "slomo"),
        flag("burst", "Raffiche", "burst"), flag("animated", "Animate", "animated"), flag("screenshots", "Istantanee schermo", "screenshot"),
        flag("screenrec", "Registrazioni schermo", "screenrec"), flag("raw", "RAW", "raw"),
        ViewDef(key: "hidden", label: "Nascosti", cond: "deleted IS NULL AND hidden = 1 AND paired = 0", order: "taken"),
        ViewDef(key: "deleted", label: "Eliminati di recente", cond: "deleted IS NOT NULL AND paired = 0", order: "deleted DESC"),
        ViewDef(key: "edited", label: "Modificate", cond: "\(base) AND edits IS NOT NULL", order: "taken"),
        ViewDef(key: "geotagged", label: "Con posizione", cond: "\(base) AND lat IS NOT NULL", order: "taken"),
    ]
    public static let mediaTypes = ["videos", "selfies", "live", "portrait", "panorama", "slomo", "burst", "animated", "screenshots", "screenrec", "raw"]
    /// ricerca equivalente a ogni tipo di media
    public static let mediaTypeQuery = ["videos": "is:video", "selfies": "is:selfie", "live": "is:live", "portrait": "is:portrait",
        "panorama": "is:panorama", "slomo": "is:slomo", "burst": "is:burst", "animated": "is:animated",
        "screenshots": "is:screenshot", "screenrec": "is:screenrec", "raw": "is:raw"]
    public static let deletedKeepDays = 30

    public static func view(_ key: String) -> ViewDef { views.first { $0.key == key } ?? views[0] }

    static let foldedColumns = ["f_name", "f_path", "f_caption", "f_title", "f_keywords", "f_place", "f_camera", "f_lens", "f_software"]
    static let foldedSet = foldedColumns.map { "\($0)=?" }.joined(separator: ", ")

    static func folded(name: String?, relpath: String?, caption: String?, title: String?, keywords: String?, place: String?,
                       make: String?, model: String?, lens: String?, software: String?) -> [SQLArg] {
        [fold(name), fold(relpath), fold(caption), fold(title), fold(keywords), fold(place),
         fold("\(make ?? "") \(model ?? "")".trimmed), fold(lens), fold(software)]
    }

    public init(_ db: Database) {
        self.db = db
        Schema.create(db)
    }

    // MARK: sorgenti

    private func toSource(_ r: Row) -> Source {
        Source(id: r.int64("id") ?? 0, kind: r.str("kind") ?? "", provider: r.str("provider") ?? "", name: r.str("name") ?? "",
               path: r.str("path") ?? "", enabled: r.bool("enabled"), lastScan: r.double("last_scan"), pendingGone: r.int("pending_gone") ?? 0)
    }

    public func sources() -> [Source] { db.query("SELECT * FROM sources ORDER BY kind = 'device' DESC, kind, name").map(toSource) }
    public func source(_ id: Int64) -> Source? { db.one("SELECT * FROM sources WHERE id=?", [id]).map(toSource) }

    @discardableResult
    public func addSource(kind: String, name: String, path: String, provider: String = "") -> Int64 {
        db.insert("INSERT INTO sources(kind, provider, name, fname, path) VALUES (?,?,?,?,?)", [kind, provider, name, fold(name), path])
    }

    public func removeSource(_ id: Int64) {
        db.transaction {
            db.exec("DELETE FROM media WHERE source_id=?", [id])
            db.exec("DELETE FROM sources WHERE id=?", [id])
        }
    }

    public func setSourceEnabled(_ id: Int64, _ on: Bool) { db.exec("UPDATE sources SET enabled=? WHERE id=?", [on, id]) }
    public func renameSource(_ id: Int64, _ name: String) { db.exec("UPDATE sources SET name=?, fname=? WHERE id=?", [name, fold(name), id]) }
    public func setSourcePath(_ id: Int64, _ path: String) { db.exec("UPDATE sources SET path=? WHERE id=?", [path, id]) }

    public func sourceCounts() -> [Int64: Int] {
        Dictionary(uniqueKeysWithValues: db.query("SELECT source_id, COUNT(*) n FROM media WHERE deleted IS NULL AND paired != 1 GROUP BY source_id")
            .map { ($0.int64("source_id") ?? 0, $0.int("n") ?? 0) })
    }

    // MARK: interrogazioni

    struct ViewSQL { var sql: String, params: [SQLArg], order: String }

    /// (WHERE, parametri, ORDER BY) di una vista: una di `views`, «album:3», «source:1», «import:2», «ids:1,2,3».
    func viewSQL(_ view: String, _ c: Compiled? = nil) -> ViewSQL {
        var params: [SQLArg] = []
        var clauses: [String] = []
        var order = "taken"
        let parts = view.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        let num = Int64(arg) ?? 0
        switch parts[0] {
        case "album":
            clauses.append(Self.base)
            if let a = db.one("SELECT kind, query FROM albums WHERE id=?", [num]), a.str("kind") == "smart" {
                let sc = (try? Search.compile(a.str("query"))) ?? Compiled(sql: "0", params: [])
                if !sc.isEmpty { clauses.append("(\(sc.sql))"); params += sc.params }
            } else {
                clauses.append("id IN (SELECT media_id FROM album_items WHERE album_id = ?)")
                params.append(num)
                order = "(SELECT pos FROM album_items WHERE album_id = \(num) AND media_id = media.id), taken"
            }
        case "source": clauses += ["deleted IS NULL AND paired != 1", "source_id = ?"]; params.append(num)
        case "import": clauses += [Self.base, "import_id = ?"]; params.append(num)
        case "ids": clauses += ["deleted IS NULL AND paired = 0", "id IN \(idList(arg.split(separator: ",").compactMap { Int64($0) }))"]
        default: let v = Self.view(view); clauses.append(v.cond); order = v.order
        }
        if parts[0] != "source" { clauses.append(Self.enabled) }
        if let c, !c.isEmpty { clauses.append("(\(c.sql))"); params += c.params }
        return ViewSQL(sql: " WHERE " + clauses.joined(separator: " AND "), params: params, order: order)
    }

    public func media(_ view: String = "library", _ c: Compiled? = nil, order: String? = nil, limit: Int? = nil) -> [Item] {
        let v = viewSQL(view, c)
        return db.query("SELECT \(Self.listColumns) FROM media\(v.sql) ORDER BY \(order ?? v.order), id\(limit.map { " LIMIT \($0)" } ?? "")", v.params).map(Item.init)
    }

    public func count(_ view: String = "library", _ c: Compiled? = nil) -> (photos: Int, videos: Int) {
        let v = viewSQL(view, c)
        let r = db.one("SELECT SUM(kind='photo') p, SUM(kind='video') v FROM media\(v.sql)", v.params)
        return (r?.int("p") ?? 0, r?.int("v") ?? 0)
    }

    /// Conteggi di tutte le viste in una sola lettura della tabella.
    public func viewCounts() -> [String: Int] {
        let sums = Self.views.enumerated().map { "SUM(CASE WHEN \($1.cond) THEN 1 ELSE 0 END) c\($0)" }.joined(separator: ", ")
        guard let row = db.one("SELECT \(sums) FROM media WHERE \(Self.enabled)") else { return [:] }
        return Dictionary(uniqueKeysWithValues: Self.views.enumerated().map { ($1.key, row.int("c\($0)") ?? 0) })
    }

    public func item(_ id: Int64) -> Item? { db.one("SELECT \(Self.listColumns) FROM media WHERE id=?", [id]).map(Item.init) }
    public func item(path: String) -> Item? { db.one("SELECT \(Self.listColumns) FROM media WHERE path=?", [path]).map(Item.init) }

    /// Più elementi in una sola lettura, nell'ordine degli id (eliminati e nascosti compresi).
    public func items(_ ids: [Int64]) -> [Item] {
        var byId: [Int64: Item] = [:]
        for chunk in ids.chunked(5000) {
            for r in db.query("SELECT \(Self.listColumns) FROM media WHERE id IN \(idList(chunk))") { let i = Item(r); byId[i.id] = i }
        }
        return ids.compactMap { byId[$0] }
    }

    /// Anni presenti nella libreria, dal più recente.
    public func years() -> [String] {
        let v = viewSQL("library")
        return db.query("SELECT DISTINCT strftime('%Y', taken, 'unixepoch', 'localtime') y FROM media\(v.sql) ORDER BY y DESC", v.params).compactMap { $0.str("y") }
    }

    public func detail(_ id: Int64) -> ItemDetail? {
        guard let r = db.one("SELECT * FROM media WHERE id=?", [id]) else { return nil }
        let src = r.int64("source_id").flatMap { source($0) }
        let exif = (JSON.parse(r.str("exif")) as? [String: Any] ?? [:]).map { (key: $0.key, value: "\($0.value)") }.sorted { $0.key < $1.key }
        return ItemDetail(item: Item(r), row: r, exif: exif, keywords: JSON.strings(r.str("keywords")), sourceName: src?.name ?? "", sourceKind: src?.kind ?? "",
            albums: db.query("SELECT a.id, a.name FROM albums a JOIN album_items ai ON ai.album_id = a.id WHERE ai.media_id = ? ORDER BY a.fname", [id])
                .map { ($0.int64("id") ?? 0, $0.str("name") ?? "") })
    }

    // MARK: Anni / Mesi / Giorni

    /// Gruppi con conteggi e foto rappresentative: queste privilegiano preferite e modificate, poi la
    /// distribuzione nel periodo. `items` è una vista già letta, in ordine di data.
    public static func groups(_ level: Level, of items: [Item], perGroup: Int = 9) -> [Period] {
        var out: [Period] = []
        var run: [Item] = []
        var key = ""
        func close() {
            guard let a = run.first, let b = run.last else { return }
            let videos = run.lazy.filter(\.isVideo).count
            out.append(Period(key: key, start: a.taken, end: b.taken, photos: run.count - videos, videos: videos, ids: run.map(\.id),
                             places: run.ranked { $0.place?.nonEmpty }.prefix(3).map(\.key), best: best(run, perGroup)))
        }
        for i in items {
            let k = String(Fmt.dt(i.taken).dateKey.prefix(level == .year ? 4 : level == .month ? 7 : 10))
            if k != key { close(); run = []; key = k }
            run.append(i)
        }
        close()
        return out
    }

    // MARK: azioni sugli elementi

    public func setFavorite(_ ids: [Int64], _ on: Bool) { db.exec("UPDATE media SET favorite=? WHERE id IN \(idList(ids))", [on]) }

    @discardableResult
    public func toggleFavorite(_ ids: [Int64]) -> Bool {
        let on = !db.query("SELECT favorite FROM media WHERE id IN \(idList(ids))").allSatisfy { $0.bool("favorite") }
        setFavorite(ids, on)
        return on
    }

    public func setHidden(_ ids: [Int64], _ on: Bool) { db.exec("UPDATE media SET hidden=? WHERE id IN \(idList(ids))", [on]) }

    /// Sposta in «Eliminati di recente» (i file non vengono toccati).
    public func delete(_ ids: [Int64]) { db.exec("UPDATE media SET deleted=? WHERE id IN \(idList(ids))", [Fmt.now()]) }
    public func restore(_ ids: [Int64]) { db.exec("UPDATE media SET deleted=NULL WHERE id IN \(idList(ids))") }

    /// I file sono stati eliminati davvero: le righe spariscono (con il video della Live Photo).
    public func forget(_ ids: [Int64]) {
        db.transaction {
            let q = idList(ids)
            db.exec("DELETE FROM media WHERE paired = 1 AND path IN (SELECT live_video FROM media WHERE id IN \(q) AND live_video IS NOT NULL)")
            for t in ["album_items", "faces"] { db.exec("DELETE FROM \(t) WHERE media_id IN \(q)") }
            db.exec("DELETE FROM media WHERE id IN \(q)")
        }
    }

    public func expiredDeleted(days: Int = Library.deletedKeepDays) -> [Int64] {
        db.query("SELECT id FROM media WHERE deleted IS NOT NULL AND deleted < ? AND paired = 0", [Fmt.now() - Double(days) * 86400]).compactMap { $0.int64("id") }
    }

    private func userMark(_ ids: [Int64], _ cols: String...) {
        for c in cols { db.exec("UPDATE media SET user = user || ? || ',' WHERE id IN \(idList(ids)) AND instr(user, ?) = 0", [c, ",\(c),"]) }
    }

    /// Ricalcola le colonne normalizzate per la ricerca.
    func refold(_ ids: [Int64]) {
        for chunk in ids.chunked(500) {
            for r in db.query("SELECT id, name, relpath, caption, title, keywords, place, make, model, lens, software FROM media WHERE id IN \(idList(chunk))") {
                db.exec("UPDATE media SET \(Self.foldedSet) WHERE id=?", Self.folded(name: r.str("name"), relpath: r.str("relpath"), caption: r.str("caption"),
                    title: r.str("title"), keywords: r.str("keywords"), place: r.str("place"), make: r.str("make"), model: r.str("model"),
                    lens: r.str("lens"), software: r.str("software")) + [r.int64("id")])
            }
        }
    }

    public func setCaption(_ id: Int64, _ caption: String) {
        db.transaction { db.exec("UPDATE media SET caption=? WHERE id=?", [caption, id]); userMark([id], "caption"); refold([id]) }
    }

    public func setKeywords(_ ids: [Int64], _ keywords: [String]) {
        db.transaction {
            db.exec("UPDATE media SET keywords=? WHERE id IN \(idList(ids))", [JSON.array(keywords)])
            userMark(ids, "keywords"); refold(ids)
        }
    }

    public func keywords(_ id: Int64) -> [String] { JSON.strings(db.one("SELECT keywords FROM media WHERE id=?", [id])?.str("keywords")) }

    public func allKeywords() -> [String] {
        Set(db.query("SELECT DISTINCT keywords FROM media WHERE keywords != '[]'").flatMap { JSON.strings($0.str("keywords")) })
            .sorted { fold($0) < fold($1) }
    }

    /// Modifica data e ora: la stessa per tutte le foto…
    public func setTaken(_ ids: [Int64], to ts: Double) {
        db.transaction { db.exec("UPDATE media SET taken = ?, taken_guess = 0 WHERE id IN \(idList(ids))", [ts]); userMark(ids, "taken", "taken_guess") }
    }

    /// …oppure uno spostamento in secondi.
    public func shiftTaken(_ ids: [Int64], by seconds: Double) {
        db.transaction { db.exec("UPDATE media SET taken = taken + ?, taken_guess = 0 WHERE id IN \(idList(ids))", [seconds]); userMark(ids, "taken", "taken_guess") }
    }

    /// Date diverse per più elementi (suggerimenti accettati).
    public func setTakenMany(_ values: [(id: Int64, ts: Double)]) {
        db.transaction {
            for v in values { db.exec("UPDATE media SET taken = ?, taken_guess = 0, suggest_ignored = 0 WHERE id = ?", [v.ts, v.id]) }
            userMark(values.map(\.id), "taken", "taken_guess")
        }
    }

    public func ignoreSuggestions(_ ids: [Int64], _ on: Bool = true) { db.exec("UPDATE media SET suggest_ignored = ? WHERE id IN \(idList(ids))", [on]) }
    public func ignorePlaceSuggestions(_ ids: [Int64], _ on: Bool = true) { db.exec("UPDATE media SET place_suggest_ignored = ? WHERE id IN \(idList(ids))", [on]) }

    public func setLocation(_ ids: [Int64], lat: Double?, lon: Double?, place: String?) {
        db.transaction {
            db.exec("UPDATE media SET lat=?, lon=?, alt=NULL, place=?, place_suggest_ignored=0 WHERE id IN \(idList(ids))", [lat, lon, place])
            userMark(ids, "lat", "lon", "alt"); refold(ids)
        }
    }

    public func setEdits(_ id: Int64, _ recipe: String?) {
        db.exec("UPDATE media SET edits=?, edited=? WHERE id=?", [recipe, recipe == nil ? nil : Fmt.now(), id])
    }

    public func setDhash(_ id: Int64, _ h: Int64) { db.exec("UPDATE media SET dhash=? WHERE id=?", [h, id]) }

    public func missingHashes(limit: Int) -> [Item] {
        let v = viewSQL("library")
        return db.query("SELECT \(Self.listColumns) FROM media\(v.sql) AND dhash IS NULL ORDER BY taken DESC LIMIT \(limit)", v.params).map(Item.init)
    }

    // MARK: album

    /// Album di un livello (nil = principale) o tutti: prima le cartelle, poi in ordine alfabetico.
    public func albums(parent: Int64? = nil, allLevels: Bool = false) -> [Album] {
        let order = "ORDER BY kind = 'folder' DESC, fname"
        let rows = allLevels ? db.query("SELECT * FROM albums \(order)")
            : parent == nil ? db.query("SELECT * FROM albums WHERE parent_id IS NULL \(order)")
            : db.query("SELECT * FROM albums WHERE parent_id = ? \(order)", [parent])
        return rows.map { a in
            let id = a.int64("id") ?? 0
            if a.str("kind") == "folder" {
                // la copertina di una cartella è quella del primo album che ne ha una
                let first = db.query("SELECT id FROM albums WHERE parent_id=? AND kind != 'folder' \(order)", [id]).lazy.compactMap { self.cover("album:\($0.int64("id") ?? 0)") }.first
                return toAlbum(a, db.scalar("SELECT COUNT(*) FROM albums WHERE parent_id=?", [id]), first)
            }
            let v = viewSQL("album:\(id)")
            let chosen = a.int64("cover_id").flatMap { item($0) }.flatMap { $0.deleted == nil ? $0 : nil }
            return toAlbum(a, db.scalar("SELECT COUNT(*) FROM media\(v.sql)", v.params), chosen ?? cover("album:\(id)"))
        }
    }

    private func cover(_ view: String) -> Item? {
        let v = viewSQL(view)
        return db.one("SELECT \(Self.listColumns) FROM media\(v.sql) ORDER BY taken DESC LIMIT 1", v.params).map(Item.init)
    }

    private func toAlbum(_ a: Row, _ count: Int, _ cover: Item?) -> Album {
        Album(id: a.int64("id") ?? 0, name: a.str("name") ?? "", kind: a.str("kind") ?? "album", query: a.str("query") ?? "",
              parentId: a.int64("parent_id"), coverId: a.int64("cover_id"), count: count, cover: cover)
    }

    public func album(_ id: Int64) -> Album? { db.one("SELECT * FROM albums WHERE id=?", [id]).map { toAlbum($0, 0, nil) } }

    @discardableResult
    public func createAlbum(_ name: String, kind: String = "album", query: String = "", parent: Int64? = nil) -> Int64 {
        db.insert("INSERT INTO albums(name, fname, kind, query, parent_id, created) VALUES (?,?,?,?,?,?)", [name, fold(name), kind, query, parent, Fmt.now()])
    }

    public func renameAlbum(_ id: Int64, _ name: String) { db.exec("UPDATE albums SET name=?, fname=? WHERE id=?", [name, fold(name), id]) }
    public func updateSmartAlbum(_ id: Int64, query: String) { db.exec("UPDATE albums SET query=? WHERE id=?", [query, id]) }
    public func moveAlbum(_ id: Int64, to parent: Int64?) { db.exec("UPDATE albums SET parent_id=? WHERE id=?", [parent, id]) }
    public func setAlbumCover(_ id: Int64, _ media: Int64) { db.exec("UPDATE albums SET cover_id=? WHERE id=?", [media, id]) }

    public func deleteAlbum(_ id: Int64) {
        db.transaction {
            for child in db.query("SELECT id FROM albums WHERE parent_id=?", [id]) { deleteAlbum(child.int64("id") ?? 0) }
            db.exec("DELETE FROM album_items WHERE album_id=?", [id])
            db.exec("DELETE FROM albums WHERE id=?", [id])
        }
    }

    @discardableResult
    public func addToAlbum(_ id: Int64, _ ids: [Int64]) -> Int {
        db.transaction {
            let top = db.one("SELECT COALESCE(MAX(pos), 0) m FROM album_items WHERE album_id=?", [id])?.double("m") ?? 0
            return ids.enumerated().reduce(0) { n, e in
                n + db.exec("INSERT OR IGNORE INTO album_items(album_id, media_id, pos) VALUES (?,?,?)", [id, e.element, top + Double(e.offset + 1)])
            }
        }
    }

    public func removeFromAlbum(_ id: Int64, _ ids: [Int64]) { db.exec("DELETE FROM album_items WHERE album_id=? AND media_id IN \(idList(ids))", [id]) }

    // MARK: importazioni, duplicati

    public func imports() -> [ImportInfo] {
        db.query("SELECT * FROM imports ORDER BY started DESC").compactMap { r in
            let id = r.int64("id") ?? 0
            let (p, v) = count("import:\(id)")
            return p + v == 0 ? nil : ImportInfo(id: id, started: r.double("started") ?? 0, origin: r.str("origin") ?? "", count: p + v, items: media("import:\(id)", limit: 12))
        }
    }

    public func newImport(_ origin: String) -> Int64 { db.insert("INSERT INTO imports(started, origin) VALUES (?, ?)", [Fmt.now(), origin]) }

    private static func sameShot(_ a: Item, _ b: Item) -> Bool {
        let ra = Double(max(a.width, 1)) / Double(max(a.height, 1)), rb = Double(max(b.width, 1)) / Double(max(b.height, 1))
        if abs(ra - rb) > 0.02 * max(ra, rb) { return false }
        return a.filesize == b.filesize || abs(a.taken - b.taken) < 2 * 86400
    }

    /// Gruppi di duplicati: stessa immagine (hash percettivo) o stesso file (dimensione + data).
    public func duplicates() -> [[Item]] {
        let v = viewSQL("library")
        let rows = db.query("SELECT \(Self.listColumns), dhash, taken_guess FROM media\(v.sql) ORDER BY taken", v.params).map { r in
            // 0 e -1: immagini uniformi (nere/bianche), non sono duplicati
            Shot(item: Item(r), hash: r.int64("dhash").flatMap { $0 != 0 && $0 != -1 ? $0 : nil }, guess: r.bool("taken_guess"))
        }
        var root = Array(rows.indices)
        func find(_ i: Int) -> Int { var x = i; while root[x] != x { root[x] = root[root[x]]; x = root[x] }; return x }
        func join(_ a: Int, _ b: Int) { root[find(b)] = find(a) }
        struct HashKey: Hashable { let hash: Int64, kind: String }
        struct FileKey: Hashable { let size: Int64, taken: Int64, kind: String }
        struct NameKey: Hashable { let name: String, kind: String, w: Int, h: Int }
        // stesso hash percettivo: duplicati solo se anche proporzioni e data dello scatto coincidono
        for g0 in Dictionary(grouping: rows.indices.filter { rows[$0].hash != nil }, by: { HashKey(hash: rows[$0].hash!, kind: rows[$0].item.kind) }).values where g0.count > 1 {
            var g = g0
            while g.count > 1 {
                let first = g.removeFirst()
                g = g.filter { if Self.sameShot(rows[first].item, rows[$0].item) { join(first, $0); return false }; return true }
            }
        }
        // stesso file; una dimensione ancora sconosciuta (0) non dice niente
        for g in Dictionary(grouping: rows.indices.filter { rows[$0].item.filesize > 0 }, by: { FileKey(size: rows[$0].item.filesize, taken: Int64(rows[$0].item.taken), kind: rows[$0].item.kind) }).values {
            for k in g.dropFirst() { join(g[0], k) }
        }
        // copie numerate («IMG (1).jpg»), anche se in una intanto sono state scritte data e luogo
        for g in Dictionary(grouping: rows.indices.filter { !rows[$0].item.name.isEmpty }, by: { NameKey(name: copyName(rows[$0].item.name), kind: rows[$0].item.kind, w: rows[$0].item.width, h: rows[$0].item.height) }).values where g.count > 1 {
            for k in g.indices { for l in g.indices where l > k && find(g[k]) != find(g[l]) && Self.sameCopy(rows[g[k]], rows[g[l]]) { join(g[k], g[l]) } }
        }
        return Dictionary(grouping: rows.indices, by: find).values.filter { $0.count > 1 }
            .map { $0.map { rows[$0] }.sorted(by: Shot.better).map(\.item) }
            .sorted { $0[0].taken > $1[0].taken }
    }

    struct Shot {
        let item: Item, hash: Int64?, guess: Bool
        /// Prima la risoluzione, poi la data vera (non stimata), poi il file più grande.
        static func better(_ a: Shot, _ b: Shot) -> Bool {
            (b.item.width * b.item.height, a.guess ? 1 : 0, b.item.filesize, a.item.id) < (a.item.width * a.item.height, b.guess ? 1 : 0, a.item.filesize, b.item.id)
        }
    }

    /// Due foto con lo stesso nome (a parte il numero) e le stesse misure sono la stessa? La data conta solo se è
    /// vera in entrambe: in una può essere stata scritta dopo, e l'altra avere quella stimata.
    private static func sameCopy(_ a: Shot, _ b: Shot) -> Bool {
        if a.item.filesize > 0 && a.item.filesize == b.item.filesize { return true }
        guard let x = a.hash, let y = b.hash else { return false }
        return (a.guess || b.guess || abs(a.item.taken - b.item.taken) < 2 * 86400) && (x ^ y).nonzeroBitCount <= 4
    }

    /// Tiene la versione migliore (risoluzione maggiore, data vera, file più grande), sposta le altre negli
    /// eliminati e ne riporta preferito, album e parole chiave sulla versione tenuta.
    @discardableResult
    public func mergeDuplicates(_ ids: [Int64]) -> Int {
        let guessed = Set(db.query("SELECT id FROM media WHERE taken_guess = 1 AND id IN \(idList(ids))").compactMap { $0.int64("id") })
        let sorted = items(ids).map { Shot(item: $0, hash: nil, guess: guessed.contains($0.id)) }.sorted(by: Shot.better).map(\.item)
        guard sorted.count > 1 else { return 0 }
        let keep = sorted[0], others = sorted.dropFirst(), oid = others.map(\.id)
        db.transaction {
            if others.contains(where: \.favorite) { setFavorite([keep.id], true) }
            for a in db.query("SELECT DISTINCT album_id FROM album_items WHERE media_id IN \(idList(oid))") { addToAlbum(a.int64("album_id") ?? 0, [keep.id]) }
            let all = Set(sorted.flatMap { keywords($0.id) })
            if !all.isEmpty { setKeywords([keep.id], Array(all)) }
            delete(oid)
        }
        return oid.count
    }

    // MARK: luoghi

    /// Luoghi con il numero di elementi; le foto senza un nome si raggruppano per zona di ~10 km.
    public func placesSummary() -> [PlaceSummary] {
        media("geotagged").grouped { i in
            i.place?.nonEmpty ?? "\(Fmt.f(abs(i.lat ?? 0), 1))° \((i.lat ?? 0) >= 0 ? "N" : "S") \(Fmt.f(abs(i.lon ?? 0), 1))° \((i.lon ?? 0) >= 0 ? "E" : "O")"
        }.map { g in
            let n = Double(g.items.count)
            return PlaceSummary(place: g.key, count: g.items.count, lat: g.items.reduce(0) { $0 + ($1.lat ?? 0) } / n, lon: g.items.reduce(0) { $0 + ($1.lon ?? 0) } / n,
                                coverId: (g.items.last { $0.favorite } ?? g.items[g.items.count - 1]).id, ids: g.items.map(\.id))
        }.sorted { ($1.count, $0.place) < ($0.count, $1.place) }
    }

    /// Dà un nome ai luoghi che non l'hanno; restituisce quante zone sono state nominate.
    @discardableResult
    public func namePlaces(_ name: (Double, Double) -> String?) -> Int {
        let keys = db.query("SELECT DISTINCT round(lat, 2) la, round(lon, 2) lo FROM media WHERE lat IS NOT NULL AND place IS NULL")
        db.transaction {
            for k in keys {
                guard let la = k.double("la"), let lo = k.double("lo") else { continue }
                let n = name(la, lo) ?? ""
                db.exec("UPDATE media SET place=?, f_place=? WHERE lat IS NOT NULL AND place IS NULL AND round(lat, 2) = ? AND round(lon, 2) = ?", [n, fold(n), la, lo])
            }
        }
        return keys.count
    }

    public func clearPlaceNames() { db.exec("UPDATE media SET place=NULL, f_place='' WHERE instr(user, ',lat,') = 0") }

    // MARK: ricordi

    func memoryState() -> [String: MemoryState] {
        Dictionary(uniqueKeysWithValues: db.query("SELECT * FROM memory_state").map {
            ($0.str("key") ?? "", MemoryState(favorite: $0.bool("favorite"), hidden: $0.bool("hidden"), title: $0.str("title")))
        })
    }

    public func setMemoryState(_ key: String, favorite: Bool? = nil, hidden: Bool? = nil, title: String? = nil) {
        db.transaction {
            db.exec("INSERT OR IGNORE INTO memory_state(key) VALUES (?)", [key])
            if let favorite { db.exec("UPDATE memory_state SET favorite=? WHERE key=?", [favorite, key]) }
            if let hidden { db.exec("UPDATE memory_state SET hidden=? WHERE key=?", [hidden, key]) }
            if let title { db.exec("UPDATE memory_state SET title=? WHERE key=?", [title, key]) }
        }
    }

    // MARK: scansione

    public struct Known: Sendable { public let mtime: Double?, size: Int64?, favorite: Bool }

    /// Percorsi già noti di una sorgente.
    public func known(_ sourceId: Int64) -> [String: Known] {
        Dictionary(uniqueKeysWithValues: db.query("SELECT path, mtime, filesize, favorite FROM media WHERE source_id=?", [sourceId])
            .map { ($0.str("path") ?? "", Known(mtime: $0.double("mtime"), size: $0.int64("filesize"), favorite: $0.bool("favorite"))) })
    }

    /// Inserisce o aggiorna un file letto dalla scansione. I campi modificati dall'utente
    /// (data, posizione, didascalia…) non vengono sovrascritti. `merge`: i dati che `m` non ha restano quelli già in libreria.
    @discardableResult
    public func upsert(source: Int64, path: String, name: String, relpath: String, _ m: MediaMeta, token: String, importId: Int64? = nil, merge: Bool = false) -> Int64 {
        let cols = m.columns
        let ext = fileExtension(name)
        let keywords = JSON.array(m.keywords)
        guard let existing = db.one("SELECT id, user, place FROM media WHERE path=?", [path]) else {
            let names = ["source_id", "path", "name", "relpath", "ext"] + cols.map(\.0) + ["added", "import_id", "scan_seen"] + Self.foldedColumns
            var args: [SQLArg] = [source, path, name, relpath, ext]
            args += cols.map(\.1) as [SQLArg]
            args += [Fmt.now(), importId, token] as [SQLArg]
            args += Self.folded(name: name, relpath: relpath, caption: m.caption, title: m.title, keywords: keywords, place: nil,
                                make: m.make, model: m.model, lens: m.lens, software: m.software)
            return db.insert("INSERT INTO media(\(names.joined(separator: ", "))) VALUES (\(names.map { _ in "?" }.joined(separator: ",")))", args)
        }
        let id = existing.int64("id") ?? 0
        let user = existing.str("user") ?? ","
        var sets = ["source_id=?", "name=?", "relpath=?", "ext=?", "scan_seen=?", "dhash=NULL", "faces_done=0"]
        var args: [SQLArg] = [source, name, relpath, ext, token]
        for (c, v) in cols where !(Self.userColumns.contains(c) && user.contains(",\(c),")) {
            if merge, v == .null || v == .text("") || v == .text("[]") || v == .text("{}") { continue }
            sets.append("\(c)=?"); args.append(v)
        }
        // un luogo letto dal file che cambia posizione perde il vecchio nome
        if !user.contains(",lat,"), !merge || m.lat != nil { sets.append("place = CASE WHEN lat IS ? AND lon IS ? THEN place ELSE NULL END"); args += [m.lat, m.lon] as [SQLArg] }
        args.append(id)
        db.exec("UPDATE media SET \(sets.joined(separator: ", ")) WHERE id=?", args)
        refold([id])
        return id
    }

    /// Il luogo è stato tolto nell'app Foto (se qui era stato scelto a mano, resta).
    public func locationRemoved(_ id: Int64) {
        db.exec("UPDATE media SET lat=NULL, lon=NULL, alt=NULL, place=NULL, f_place='' WHERE id=? AND instr(COALESCE(user, ','), ',lat,') = 0", [id])
    }

    /// Completa un elemento con i dati letti dal file (nome, fotocamera, scatto…): si scrivono solo i valori
    /// trovati, e la data solo se finora era una stima.
    public func enrich(_ id: Int64, name: String? = nil, relpath: String? = nil, _ m: MediaMeta) {
        guard let r = db.one("SELECT user, taken_guess, lat, flags FROM media WHERE id=?", [id]) else { return }
        let user = r.str("user") ?? ","
        var sets: [String] = [], args: [SQLArg] = []
        func set(_ c: String, _ v: SQLArg) { sets.append("\(c)=?"); args.append(v) }
        if let name { set("name", name); set("ext", fileExtension(name)) }
        if let relpath { set("relpath", relpath) }
        let skip: Set<String> = ["kind", "mtime", "flags", "taken", "taken_guess", "lat", "lon", "alt", "keywords", "rating", "exif"]
        for (c, v) in m.columns where !skip.contains(c) && v != .null && v != .text("") && !user.contains(",\(c),") { set(c, v) }
        if r.bool("taken_guess"), !user.contains(",taken,"), let t = m.taken, !m.takenGuess { set("taken", t); set("taken_guess", 0) }
        if r.double("lat") == nil, !user.contains(",lat,"), m.lat != nil { set("lat", m.lat); set("lon", m.lon); set("alt", m.alt); sets.append("place=NULL") }
        if !m.keywords.isEmpty, !user.contains(",keywords,") { set("keywords", JSON.array(m.keywords)) }
        if m.rating > 0, !user.contains(",rating,") { set("rating", m.rating) }
        set("flags", m.flags.union((r.str("flags") ?? "").split(separator: ",").map(String.init)).sorted().joined(separator: ","))
        set("exif", JSON.object(m.exif))
        args.append(id)
        db.exec("UPDATE media SET \(sets.joined(separator: ", ")) WHERE id=?", args)
        refold([id])
    }

    /// Elementi di cui si conoscono solo i dati dell'elenco (exif ancora vuoto), dal più recente.
    public func toEnrich(source: Int64, limit: Int) -> [Item] {
        db.query("SELECT \(Self.listColumns) FROM media WHERE source_id=? AND exif = '{}' AND paired != 2 ORDER BY taken DESC LIMIT \(limit)", [source]).map(Item.init)
    }

    public func markSeen(_ paths: [String], token: String) {
        db.transaction { for p in paths { db.exec("UPDATE media SET scan_seen=? WHERE path=?", [token, p]) } }
    }

    /// Il file è cambiato solo per dimensione o data (es. il cloud che lo ricarica): i dati restano.
    public func touchFile(_ path: String, size: Int64, mtime: Double, token: String) {
        db.exec("UPDATE media SET filesize=?, mtime=?, scan_seen=? WHERE path=?", [size, mtime, token, path])
    }

    /// Prefisso di scan_seen per i file scritti dalle copie: una scansione iniziata prima non li ha visti.
    static let copyToken = "icloud-"

    /// Scansione completa: rimuove i file spariti, con le stesse protezioni di ArchPhotos
    /// (cartella vuota ma fototeca piena; metà dei file spariti in una volta sola).
    @discardableResult
    public func finishScan(_ sourceId: Int64, token: String, totalKnown: Int, remote: Bool, complete: Bool = true) -> (removed: Int, message: String?) {
        db.transaction {
            let src = source(sourceId)
            let started = Double(token) ?? .greatestFiniteMagnitude
            let gone = db.query("SELECT path FROM media WHERE source_id=? AND COALESCE(scan_seen, '') != ? AND NOT "
                + "(COALESCE(scan_seen, '') LIKE '\(Self.copyToken)%' AND CAST(substr(scan_seen, 8) AS REAL) >= ?)", [sourceId, token, started]).compactMap { $0.str("path") }
            let seenNow = db.scalar("SELECT COUNT(*) FROM media WHERE source_id=? AND scan_seen=?", [sourceId, token])
            var msg: String?
            var remove = gone
            if !complete {
                remove = []   // alcune cartelle non hanno risposto: i loro file non sono spariti, solo non letti
            } else if seenNow == 0 && totalKnown > 0 {
                msg = "\(src?.name ?? ""): nessun file trovato, la fototeca non viene modificata"
                remove = []
            } else if remote && Double(gone.count) > max(50, Double(totalKnown) * 0.5) && src?.pendingGone != gone.count {
                msg = "\(src?.name ?? ""): risultano mancanti \(gone.count) file su \(totalKnown); per sicurezza non vengono rimossi (ripeti la scansione per confermare)"
                db.exec("UPDATE sources SET pending_gone=? WHERE id=?", [gone.count, sourceId])
                remove = []
            } else {
                db.exec("UPDATE sources SET pending_gone=0 WHERE id=?", [sourceId])
            }
            for p in remove { db.exec("DELETE FROM media WHERE path=?", [p]) }
            pairLivePhotos(sourceId)
            db.exec("UPDATE sources SET last_scan=?, scan_token=NULL WHERE id=?", [Fmt.now(), sourceId])
            return (remove.count, msg)
        }
    }

    /// Associa le Live Photo di iPhone (IMG_1234.HEIC + IMG_1234.MOV di pochi secondi): il video
    /// diventa parte della foto e non compare da solo. Se la durata non è ancora nota (cloud) non si associa.
    public func pairLivePhotos(_ sourceId: Int64) {
        struct Key: Hashable { let dir: String, stem: String }
        let rows = db.query("SELECT id, path, relpath, name, kind, duration, live_video, paired FROM media WHERE source_id=? AND paired != 2", [sourceId])
        for g in rows.grouped(by: { r -> Key in
            var st = stem(r.str("name") ?? "").lowercased()
            if st.hasSuffix("_3") { st.removeLast(2) }   // IMG_1234_3.MOV (export di alcune app)
            return Key(dir: dirname(r.str("relpath") ?? ""), stem: st)
        }) where g.items.count > 1 && !g.key.stem.isEmpty {
            let photos = g.items.filter { $0.str("kind") == "photo" }, videos = g.items.filter { $0.str("kind") == "video" }
            guard !photos.isEmpty, videos.count == 1, let d = videos[0].double("duration"), d <= 6.5 else { continue }
            let video = videos[0].str("path")
            for p in photos where p.str("live_video") != video { db.exec("UPDATE media SET live_video=? WHERE id=?", [video, p.int64("id")]) }
            if !videos[0].bool("paired") { db.exec("UPDATE media SET paired=1 WHERE id=?", [videos[0].int64("id")]) }
        }
    }

    // MARK: foto già copiate su un cloud

    public func isCopied(_ record: String) -> Bool { db.one("SELECT 1 x FROM icloud_assets WHERE record=?", [record]) != nil }
    public func markCopied(_ record: String, path: String) {
        db.exec("INSERT OR REPLACE INTO icloud_assets(record, path, synced) VALUES (?,?,?)", [record, path, Fmt.now()])
    }
    /// Foto copiate verso la destinazione `prefix` (i video delle Live Photo non contano).
    public func copiedCount(_ prefix: String) -> Int {
        db.scalar("SELECT COUNT(*) FROM icloud_assets WHERE substr(record, 1, ?) = ? AND record NOT LIKE '%#live'", [prefix.count, prefix])
    }
    public func forgetCopied(_ prefix: String) { db.exec("DELETE FROM icloud_assets WHERE substr(record, 1, ?) = ?", [prefix.count, prefix]) }

    // MARK: Google Foto («google:» nella stessa tabella delle copie)

    /// La data (e il luogo e la didascalia, se ci sono) arrivano da Google: una nuova lettura del file non li sovrascrive.
    func keepRemoteMeta(_ id: Int64, location: Bool, caption: Bool) {
        userMark([id], "taken", "taken_guess")
        if location { userMark([id], "lat", "lon") }
        if caption { userMark([id], "caption") }
    }

    /// Già copiata, ma in libreria con una data solo stimata: i dati di Google vanno aggiunti.
    func needsRemoteMeta(source: Int64, _ record: String) -> Bool {
        db.one("SELECT 1 x FROM icloud_assets i JOIN media m ON m.relpath = i.path AND m.source_id = ? WHERE i.record = ? AND m.taken_guess = 1 AND instr(m.user, ',taken,') = 0", [source, record]) != nil
    }

    func applyRemoteMeta(source: Int64, _ record: String, taken: Double, lat: Double?, lon: Double?, caption: String?, favorite: Bool) {
        guard let id = db.one("SELECT m.id FROM icloud_assets i JOIN media m ON m.relpath = i.path AND m.source_id = ? WHERE i.record = ?", [source, record])?.int64("id") else { return }
        db.exec("UPDATE media SET taken=?, taken_guess=0, lat=COALESCE(?, lat), lon=COALESCE(?, lon), caption=COALESCE(?, caption) WHERE id=?", [taken, lat, lon, caption, id])
        keepRemoteMeta(id, location: lat != nil, caption: caption != nil)
        refold([id])
        if favorite { setFavorite([id], true) }
    }

    /// Dimentica le foto di Google segnate come copiate ma assenti dalla fototeca di `source`: la copia successiva le aggiunge.
    func pruneGoogle(source: Int64) {
        db.exec("DELETE FROM icloud_assets WHERE substr(record, 1, 7) = 'google:' AND (path IS NULL OR path NOT IN (SELECT relpath FROM media WHERE source_id=? AND deleted IS NULL))", [source])
    }

    /// Se la cartella delle copie è anche una sorgente, ogni foto si vedrebbe due volte: la copia resta nascosta
    /// (paired = 2) finché l'originale è nella libreria Foto, e ricompare se l'originale viene eliminato.
    public func hideCopies() {
        db.transaction {
            for s in sources() where s.kind == "cloud" {
                let prefix = s.path.hasSuffix(":") ? s.path : s.path + "/"
                let copy = "(? || relpath) IN (SELECT a.path FROM icloud_assets a JOIN media o ON o.path = 'ph://' || "
                    + "replace(substr(a.record, instr(a.record, '|') + 1), '#live', '') WHERE o.deleted IS NULL)"
                db.exec("UPDATE media SET paired = 2 WHERE source_id = ? AND paired = 0 AND \(copy)", [s.id, prefix])
                db.exec("UPDATE media SET paired = 0 WHERE source_id = ? AND paired = 2 AND NOT \(copy)", [s.id, prefix])
            }
        }
    }
}

/// Nome senza il numero delle copie: «IMG_1 (2).JPG» → «img_1.jpg».
func copyName(_ name: String) -> String {
    let st = stem(name)
    return (st.replacingOccurrences(of: "(\\s*\\(\\d+\\))+$", with: "", options: .regularExpression) + name.dropFirst(st.count)).lowercased()
}

/// Fino a `n` elementi rappresentativi, in ordine cronologico.
func best(_ items: [Item], _ n: Int) -> [Item] {
    if items.count <= n { return items }
    var chosen = Array(items.lazy.filter(\.favorite).prefix(n / 2))
    var taken = Set(chosen.map(\.id))
    chosen += items.lazy.filter { $0.edits != nil && !taken.contains($0.id) }.prefix(max(0, n / 3 - chosen.count))
    taken = Set(chosen.map(\.id))
    var rest = items.filter { !taken.contains($0.id) && !$0.flags.contains("screenshot") }
    if rest.isEmpty { rest = items.filter { !taken.contains($0.id) } }
    let need = n - chosen.count
    if need > 0, !rest.isEmpty {
        if rest.count <= need { chosen += rest } else {
            let step = Double(rest.count) / Double(need)
            chosen += (0..<need).map { rest[Int(Double($0) * step)] }
        }
    }
    return Array(chosen.sorted { ($0.taken, $0.id) < ($1.taken, $1.id) }.prefix(n))
}
