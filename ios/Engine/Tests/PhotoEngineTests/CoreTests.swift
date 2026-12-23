import XCTest
@testable import PhotoEngine

/// Gli stessi controlli del motore dell'app per Android (core/src/test/…/CoreTest.kt).
final class CoreTests: XCTestCase {
    override class func setUp() {
        let root = URL(fileURLWithPath: #filePath).pathComponents.dropLast(5).joined(separator: "/").replacingOccurrences(of: "//", with: "/")
        PlaceNames.loadGazetteer = { try? Data(contentsOf: URL(fileURLWithPath: root + "/core/src/main/resources/gazetteer.tsv.gz")) }
    }

    private var token = "t1"
    private func ts(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0) -> Double { Fmt.ts(LocalDateTime(y, m, d, h, mi)) }
    private func newLibrary() -> Library { Library(try! Database(path: ":memory:")) }

    private func meta(_ taken: Double, _ lat: Double? = nil, _ lon: Double? = nil, size: Int64 = 1000, kind: String = "photo", duration: Double? = nil) -> MediaMeta {
        var m = MediaMeta(kind: kind, taken: taken)
        m.lat = lat; m.lon = lon
        m.make = "Apple"; m.model = "iPhone 15 Pro"; m.lens = "iPhone 15 Pro back camera 6.86mm f/1.78"
        m.iso = 64; m.fnumber = 1.8; m.exposure = 1 / 250; m.width = 640; m.height = 480; m.duration = duration
        m.finish(name: "x.jpg", size: size, mtime: taken)
        return m
    }

    @discardableResult
    private func add(_ lib: Library, _ sid: Int64, _ rel: String, _ m: MediaMeta) -> Int64 {
        lib.upsert(source: sid, path: "file://test/\(rel)", name: basename(rel), relpath: rel, m, token: token)
    }

    /// 12 foto a Roma nel 2022, un duplicato esatto e una Live Photo.
    private func libraryWithPhotos() -> (Library, Int64) {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "folder", name: "Foto", path: "x")
        for i in 0..<12 {
            add(lib, sid, String(format: "2022/IMG_%04d.JPG", i), meta(ts(2022, 7, 1 + i / 4, 10 + i), 41.9 + Double(i) * 0.001, 12.5, size: 1000 + Int64(i)))
        }
        add(lib, sid, "copia/IMG_0000.JPG", meta(ts(2022, 7, 1, 10), 41.9, 12.5, size: 1000))
        add(lib, sid, "live/IMG_9000.JPG", meta(ts(2023, 1, 1), size: 5000))
        add(lib, sid, "live/IMG_9000.MOV", meta(ts(2023, 1, 1), size: 9000, kind: "video", duration: 2))
        lib.finishScan(sid, token: token, totalKnown: 0, remote: false)
        return (lib, sid)
    }

    func testScanAndViews() {
        let (lib, sid) = libraryWithPhotos()
        let items = lib.media()
        XCTAssertEqual(items.count, 14)   // il video della Live Photo non compare da solo
        let live = items.filter { $0.liveVideo != nil }
        XCTAssertEqual(live.count, 1)
        XCTAssertTrue(live[0].liveVideo!.hasSuffix("IMG_9000.MOV"))
        XCTAssertEqual(lib.count("live").photos, 1)
        XCTAssertEqual(Library.groups(.year, of: items).map(\.key), ["2022", "2023"])
        XCTAssertEqual(Library.groups(.month, of: items).map(\.key), ["2022-07", "2023-01"])
        XCTAssertEqual(Library.groups(.day, of: items)[0].count, 5)   // 4 + il duplicato
        let ids = items.prefix(3).map(\.id)
        lib.setFavorite(Array(ids.prefix(2)), true)
        XCTAssertEqual(lib.count("favorites").photos, 2)
        lib.setHidden([ids[2]], true)
        XCTAssertEqual(lib.count("hidden").photos, 1)
        XCTAssertEqual(lib.count().photos, 13)
        lib.delete([ids[0]])
        XCTAssertEqual(lib.count("deleted").photos, 1)
        lib.restore([ids[0]])
        XCTAssertEqual(lib.count("deleted").photos, 0)
        // una riscansione non perde le modifiche dell'utente
        lib.setCaption(ids[0], "Al mare")
        token = "t2"
        let i = lib.item(ids[0])!
        lib.upsert(source: sid, path: i.path, name: i.name, relpath: i.relpath, meta(i.taken), token: token)
        XCTAssertEqual(lib.detail(ids[0])!.s("caption"), "Al mare")
        let counts = lib.viewCounts()
        XCTAssertEqual(counts["library"], 13)
        XCTAssertEqual(counts["hidden"], 1)
        // una sorgente spenta non si vede più
        lib.setSourceEnabled(sid, false)
        XCTAssertEqual(lib.media().count, 0)
    }

    func testScanSafety() {
        let (lib, sid) = libraryWithPhotos()
        let known = lib.known(sid).count
        XCTAssertEqual(known, 15)
        // cartella improvvisamente vuota: non si cancella niente
        let r = lib.finishScan(sid, token: "t9", totalKnown: known, remote: true)
        XCTAssertEqual(r.removed, 0); XCTAssertNotNil(r.message)
        // un file solo rimasto: gli altri spariscono (sono pochi)
        lib.markSeen(["file://test/live/IMG_9000.JPG"], token: "t10")
        XCTAssertEqual(lib.finishScan(sid, token: "t10", totalKnown: known, remote: true).removed, 14)
        // elenco incompleto: niente viene rimosso
        XCTAssertEqual(lib.finishScan(sid, token: "t11", totalKnown: 1, remote: true, complete: false).removed, 0)
    }

    func testEnrichment() {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "device", name: "Foto", path: "")
        var quick = MediaMeta(kind: "photo")
        quick.finish(name: "", size: 0, mtime: ts(2024, 1, 1))
        let id = lib.upsert(source: sid, path: "ph://A", name: "", relpath: "", quick, token: "t")
        XCTAssertEqual(lib.toEnrich(source: sid, limit: 10).map(\.id), [id])
        var m = meta(ts(2024, 5, 6), 45.46, 9.19)
        m.exif = ["Modello": "iPhone 15 Pro"]
        lib.enrich(id, name: "IMG_0042.HEIC", m)
        XCTAssertTrue(lib.toEnrich(source: sid, limit: 10).isEmpty)
        XCTAssertEqual(lib.item(id)!.taken, ts(2024, 5, 6))   // la data del file era solo una stima
        XCTAssertEqual(lib.media("library", try! Search.compile("file:img_0042 camera:iphone has:location")).count, 1)
        XCTAssertEqual(lib.namePlaces { PlaceNames.nearest(lat: $0, lon: $1)?.name }, 1)
        XCTAssertEqual(lib.item(id)!.place, "Milano")
    }

    func testSearch() throws {
        let (lib, _) = libraryWithPhotos()
        func n(_ q: String) throws -> Int { lib.media("library", try Search.compile(q)).count }
        for (q, want) in [("2022", 13), ("luglio", 13), ("year:2023", 1), ("iso:<100 camera:iphone", 14), ("-year:2022", 1), ("is:live", 1), ("has:location", 13),
                          ("date:2022-07-01..2022-07-02", 9), ("file:IMG_0003", 1), ("2021 OR 2023", 1), ("f:1.8", 14), ("mp:<1", 14), ("anno:2022", 13), ("camera:^apple", 14),
                          ("ora:10..11", 3), ("orientation:verticale", 0), ("file:9000$", 0), ("file:.jpg$", 14), ("abc:def", 0)] {
            XCTAssertEqual(try n(q), want, q)
        }
        lib.setKeywords([lib.media()[0].id], ["spiaggia", "estate"])
        XCTAssertEqual(try n("spiaggia"), 1)
        lib.setLocation([lib.media()[1].id], lat: 37.9, lon: 14, place: "Cefalù, Italia")
        XCTAssertEqual(try n("cefalu"), 1)
        XCTAssertEqual(try n("place:CEFALÙ"), 1)
        XCTAssertEqual(try n("luogo:\"cefalu, italia\""), 1)
        XCTAssertEqual(Search.rulesToQuery([.init(field: "year", op: "between", value: "2019", value2: "2021"), .init(field: "is", op: "is_not", value: "screenshot")]),
                       "year:2019..2021 -is:screenshot")
        XCTAssertThrowsError(try Search.compile("iso:tanti"))
        XCTAssertThrowsError(try Search.compile("is:boh"))
        XCTAssertThrowsError(try Search.compile("date:2024-13"))
        // tutti i campi e gli operatori offerti dai criteri producono SQL valido
        for f in Search.fields {
            for op in Search.ops(for: f.name) {
                let v = Search.choices(for: f.name).first?.key ?? (f.kind == .date ? "2024-02" : f.kind == .text ? "a b" : "3")
                let q = Search.rulesToQuery([.init(field: f.name, op: op.key, value: v, value2: v)])
                _ = lib.media("library", try Search.compile(q))
            }
        }
        for q in Library.mediaTypeQuery.values { _ = try n(q) }
        XCTAssertNil(lib.db.lastError)
    }

    func testAlbumsAndSmart() throws {
        let (lib, _) = libraryWithPhotos()
        let ids = lib.media().map(\.id)
        let aid = lib.createAlbum("Vacanze")
        XCTAssertEqual(lib.addToAlbum(aid, Array(ids.prefix(5))), 5)
        XCTAssertEqual(lib.addToAlbum(aid, Array(ids.prefix(6))), 1)
        lib.removeFromAlbum(aid, [ids[5]])
        XCTAssertEqual(lib.media("album:\(aid)").count, 5)
        let smart = lib.createAlbum("Del 2023", kind: "smart", query: "year:2023")
        XCTAssertEqual(lib.media("album:\(smart)").count, 1)
        XCTAssertEqual(lib.albums().map(\.name), ["Del 2023", "Vacanze"])
        XCTAssertEqual(lib.albums().map(\.count), [1, 5])
        XCTAssertEqual(lib.media("library", try Search.compile("album:vacanze")).count, 5)
        let folder = lib.createAlbum("Viaggi", kind: "folder")
        lib.moveAlbum(aid, to: folder)
        XCTAssertEqual(lib.albums().map(\.name), ["Viaggi", "Del 2023"])
        XCTAssertNotNil(lib.albums()[0].cover)
        lib.deleteAlbum(folder)
        XCTAssertEqual(lib.albums(allLevels: true).map(\.name), ["Del 2023"])
    }

    func testDuplicates() {
        let (lib, _) = libraryWithPhotos()
        for (i, it) in lib.media().enumerated() { lib.setDhash(it.id, 1000 + Int64(it.relpath.hasSuffix("IMG_0000.JPG") ? 0 : i + 1)) }
        let groups = lib.duplicates()
        XCTAssertEqual(groups.map(\.count), [2])
        lib.setFavorite([groups[0][1].id], true)
        XCTAssertEqual(lib.mergeDuplicates(groups[0].map(\.id)), 1)
        XCTAssertEqual(lib.count("deleted").photos, 1)
        XCTAssertTrue(lib.item(groups[0][0].id)!.favorite)
    }

    /// Copie numerate, una con la data poi scritta nel file: peso e data non coincidono più, ma sono duplicati.
    func testNumberedCopiesAreDuplicates() {
        XCTAssertEqual(copyName("Outlook.J (6).png"), "outlook.j.png")
        let lib = newLibrary(), sid = lib.addSource(kind: "folder", name: "Copie", path: "x")
        func add(_ name: String, _ size: Int64, _ taken: Double, _ guess: Bool, _ hash: Int64) {
            var m = MediaMeta(taken: taken)
            m.width = 320; m.height = 240
            m.finish(name: name, size: size, mtime: taken)
            m.takenGuess = guess
            lib.setDhash(lib.upsert(source: sid, path: "x/\(name)", name: name, relpath: "2020/01/\(name)", m, token: "t"), hash)
        }
        add("Outlook.J.png", 9000, 1.793e9, true, 0b11110000)
        add("Outlook.J (1).png", 9000, 1.794e9, true, -1)               // mai aperta: vale il peso identico
        add("Outlook.J (2).png", 8999, 1.578e9, false, 0b11110001)      // data scritta nel file: vince anche se pesa meno
        add("Outlook.J (3).png", 8000, 1.793e9, true, 0x0F0F0F0F0F0F)   // stesso nome, altra foto
        let g = lib.duplicates()
        XCTAssertEqual(g.count, 1)
        XCTAssertEqual(Set(g[0].map(\.name)), ["Outlook.J (2).png", "Outlook.J (1).png", "Outlook.J.png"])
        XCTAssertEqual(g[0][0].name, "Outlook.J (2).png")
        XCTAssertEqual(lib.mergeDuplicates(g[0].map(\.id).reversed()), 2)
        XCTAssertEqual(Set(lib.media().map(\.name)), ["Outlook.J (2).png", "Outlook.J (3).png"])
    }

    /// Allegato di Outlook copiato in 2020/01: nel file nessuna data, caricato a novembre 2026.
    func testFolderBeatsTheUploadDate() {
        let lib = newLibrary(), sid = lib.addSource(kind: "folder", name: "Foto", path: "x"), late = ts(2026, 11, 13, 18)
        func guessed(_ rel: String, _ n: Int64) { var m = meta(late, size: n); m.takenGuess = true; add(lib, sid, rel, m) }
        guessed("2020/01/Outlook-IMG_3194.J (6).png", 1)
        guessed("Varie/x.png", 2)
        guessed("2020/01/corretta.png", 3)
        guessed("2020/01/IMG_20210304_101112.jpg", 5)                                   // la data nel nome vale di più
        add(lib, sid, "2020/01/vera.jpg", meta(ts(2026, 11, 1), size: 4))               // data vera: resta (la propone Suggerimenti)
        func row(_ n: String) -> Row { lib.db.one("SELECT * FROM media WHERE name=?", [n])! }
        lib.setTakenMany([(row("corretta.png").int64("id")!, ts(2019, 5, 6))])
        XCTAssertEqual(Dates.fixGuesses(lib), 1)
        XCTAssertEqual(row("Outlook-IMG_3194.J (6).png").double("taken"), ts(2020, 1, 13, 18))
        XCTAssertTrue(row("Outlook-IMG_3194.J (6).png").bool("taken_guess"))
        XCTAssertEqual(row("x.png").double("taken"), late)
        XCTAssertEqual(row("corretta.png").double("taken"), ts(2019, 5, 6))
        XCTAssertEqual(row("IMG_20210304_101112.jpg").double("taken"), late)
        XCTAssertEqual(row("vera.jpg").double("taken"), ts(2026, 11, 1))
        XCTAssertEqual(Dates.fixGuesses(lib), 0)
        // i dati letti dopo dal file: senza data non cambiano niente, con una data vera vale quella
        let id = row("Outlook-IMG_3194.J (6).png").int64("id")!
        var none = MediaMeta(); none.exif["Nome file"] = "x"; lib.enrich(id, none)
        XCTAssertEqual(lib.item(id)!.taken, ts(2020, 1, 13, 18))
        XCTAssertFalse(lib.toEnrich(source: sid, limit: 99).contains { $0.id == id })
        // il file viene riscritto dal computer: si rilegge, e la data scritta dentro vince
        guessed("2020/01/Outlook-IMG_3194.J (6).png", 99)
        XCTAssertTrue(lib.toEnrich(source: sid, limit: 99).contains { $0.id == id })
        lib.enrich(id, MediaMeta(taken: ts(2020, 1, 20)))
        XCTAssertEqual(Dates.fixGuesses(lib), 0); XCTAssertEqual(lib.item(id)!.taken, ts(2020, 1, 20))
    }

    /// Un preferito messo in Foto fa rileggere la foto: i dati di scatto già letti dal file restano.
    func testRereadKeepsCamera() {
        let lib = newLibrary(), sid = lib.addSource(kind: "device", name: "Foto", path: "")
        func seen(_ lat: Double?) -> MediaMeta { var m = MediaMeta(taken: ts(2024, 5, 1)); m.lat = lat; m.lon = lat; m.finish(name: "", size: 0, mtime: 9); return m }
        let id = lib.upsert(source: sid, path: "ph://1", name: "", relpath: "", seen(45), token: "t")
        var file = MediaMeta(); file.model = "iPhone 15 Pro"; file.exif["Nome file"] = "a"
        lib.enrich(id, name: "a.jpg", relpath: "a.jpg", file)
        lib.upsert(source: sid, path: "ph://1", name: "a.jpg", relpath: "a.jpg", seen(nil), token: "t", merge: true)
        XCTAssertEqual(lib.detail(id)?.s("model"), "iPhone 15 Pro")
        XCTAssertTrue(lib.toEnrich(source: sid, limit: 9).isEmpty)
        lib.locationRemoved(id)
        XCTAssertNil(lib.item(id)!.lat)
    }

    func testMemories() {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "folder", name: "Mem", path: "x")
        for i in 0..<8 { add(lib, sid, "otd_\(i).jpg", meta(ts(2023, 7, 3, 10 + i), size: Int64(i))) }
        for i in 0..<20 { add(lib, sid, "trip_\(i).jpg", meta(ts(2024, 5, 10 + i / 7, 9 + i % 7), 40.85, 14.27, size: 100 + Int64(i))) }
        for i in 0..<30 { add(lib, sid, "home_\(i).jpg", meta(ts(2024, 1, 1 + i % 20, 9), 45.46, 9.19, size: 200 + Int64(i))) }
        lib.db.exec("UPDATE media SET place='Napoli, Italia' WHERE lat < 41")
        let today = LocalDateTime(2025, 7, 3)
        let mem = Memories.generate(lib, today: today)
        XCTAssertEqual(mem[0].kind, "onthisday")
        let trip = mem.first { $0.kind == "trip" }!
        XCTAssertEqual(trip.title, "Viaggio a Napoli")
        XCTAssertEqual(trip.count, 20)
        lib.setMemoryState(trip.key, favorite: true, title: "Napoli!")
        XCTAssertEqual(Memories.generate(lib, today: today)[0].title, "Napoli!")
        lib.setMemoryState(trip.key, hidden: true)
        XCTAssertFalse(Memories.generate(lib, today: today).contains { $0.kind == "trip" })
    }

    func testDateSuggestions() {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "folder", name: "Arch", path: "x")
        add(lib, sid, "2024/05/a.jpg", meta(ts(2026, 2, 3, 14, 5), size: 1))            // anno e mese sbagliati
        add(lib, sid, "2024/05 - Maggio/b.jpg", meta(ts(2024, 5, 9, 9), size: 2))        // coerente
        add(lib, sid, "2023/Vacanze/c.jpg", meta(ts(2026, 8, 31), size: 3))              // solo anno
        add(lib, sid, "2024/05/IMG_20240517_101500.jpg", meta(ts(2026, 1, 1), size: 4))  // dal nome del file
        add(lib, sid, "Varie/d.jpg", meta(ts(2026, 1, 1), size: 5))                      // nessuna data nella cartella
        let groups = Dates.suggestions(lib)
        let by = Dictionary(uniqueKeysWithValues: groups.flatMap(\.items).map { ($0.item.name, $0) })
        XCTAssertEqual(Set(by.keys), ["a.jpg", "c.jpg", "IMG_20240517_101500.jpg"])
        XCTAssertEqual(by["a.jpg"]!.suggested, ts(2024, 5, 3, 14, 5))
        XCTAssertEqual(by["c.jpg"]!.suggested, ts(2023, 8, 31))
        XCTAssertEqual(by["IMG_20240517_101500.jpg"]!.suggested, ts(2024, 5, 17, 10, 15))
        XCTAssertTrue(Suggestions.dateCard(groups[0]).subtitle.contains("→"))
        lib.setTakenMany([(by["a.jpg"]!.item.id, by["a.jpg"]!.suggested)])
        lib.ignoreSuggestions([by["c.jpg"]!.item.id])
        XCTAssertEqual(Dates.suggestions(lib).flatMap(\.items).map(\.item.name), ["IMG_20240517_101500.jpg"])
        // una nuova scansione non annulla la data corretta
        token = "t2"
        add(lib, sid, "2024/05/a.jpg", meta(ts(2026, 2, 3, 14, 5), size: 1))
        XCTAssertEqual(Fmt.dt(lib.item(by["a.jpg"]!.item.id)!.taken).year, 2024)
        XCTAssertEqual(Dates.parseComponent("Maggio 2024"), .init(y: 2024, m: 5))
        XCTAssertEqual(Dates.parseComponent("05 - Maggio"), .init(m: 5))
        XCTAssertEqual(Dates.parseComponent("2024-05-12 Vacanze"), .init(y: 2024, m: 5, d: 12))
    }

    private struct FakeTarget: ImportTarget {
        let dirs: [String: [String]], files: [String: [String: Int64]]
        func list(_ rel: String) -> (dirs: [String], files: [String: Int64]) { (dirs[rel] ?? [], files[rel] ?? [:]) }
    }

    func testPlanner() throws {
        let target = FakeTarget(dirs: ["": ["2024", "Anno 2023"], "2024": ["05 - Maggio"]], files: ["2024/05 - Maggio": ["x.jpg": 5]])
        let p = Planner(target)
        XCTAssertEqual(try p.folder(for: LocalDateTime(2024, 5, 3)), "2024/05 - Maggio")
        XCTAssertEqual(try p.folder(for: LocalDateTime(2024, 6, 3)), "2024/06")
        XCTAssertEqual(try p.folder(for: LocalDateTime(2022, 1, 1)), "2022/01")
        var d = try p.destination("x.jpg", size: 5, taken: LocalDateTime(2024, 5, 1))
        XCTAssertEqual(d.rel, "2024/05 - Maggio/x.jpg"); XCTAssertTrue(d.exists)
        d = try p.destination("x.jpg", size: 9, taken: LocalDateTime(2024, 5, 1))
        XCTAssertEqual(d.rel, "2024/05 - Maggio/x (1).jpg"); XCTAssertFalse(d.exists)
        XCTAssertEqual(try Planner(target, useExisting: false).folder(for: LocalDateTime(2024, 5, 3)), "2024/05")
        XCTAssertEqual(try Planner(target, layout: "{anno}/{mese} - {nome_mese}/{giorno}").folder(for: LocalDateTime(2024, 5, 12)), "2024/05 - Maggio/12")
        XCTAssertNotNil(Layouts.validate("{anno}/{boh}")); XCTAssertNotNil(Layouts.validate("../x")); XCTAssertNil(Layouts.validate("{anno}-{mese}"))
        XCTAssertEqual(Layouts.preview("{anno}/{mese}", label: "kDrive/Foto"), "kDrive/Foto/2024/05/IMG_0001.HEIC")
    }

    func testPlaceGuess() {
        func g(_ p: String) -> String? { PlaceNames.guess(p).map { "\($0.name)|\($0.level)" } }
        for (path, want) in [("F/2023/Vacanze Parigi/IMG_1.jpg", "Parigi, Francia|città"), ("F/Toscana 2022/San Gimignano/a.jpg", "San Gimignano|città"),
            ("F/2021/Varie/Roma_Colosseo_014.jpg", "Roma|città"), ("F/Spagna/Valencia/a.jpg", "Valencia, Spagna|città"),
            ("F/2018/Gita a Cortina d'Ampezzo/a.jpg", "Cortina d'Ampezzo|città"), ("F/Sardegna 2017/b.jpg", "Sardegna|regione"),
            ("F/2015/Weekend Lago di Garda/d.jpg", "Lago di Garda|zona"), ("F/2020/Barcellona/x.jpg", "Barcellona, Spagna|città")] { XCTAssertEqual(g(path), want) }
        for none in ["F/2020/Matrimonio Marco e Giulia/DSC001.jpg", "F/2019/Natale a casa/IMG_3.jpg", "F/2024/05/IMG_20240512_101010.jpg",
                     "F/Camera Roll/PXL_20230101.jpg", "F/2020/Compleanno Nonna Rosa/x.jpg"] { XCTAssertNil(g(none), none) }
    }

    func testPlaceSuggestions() {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "folder", name: "Arch", path: "x")
        add(lib, sid, "2023/Vacanze Parigi/a.jpg", meta(ts(2023, 8, 1), size: 1))
        add(lib, sid, "2023/Vacanze Parigi/b.jpg", meta(ts(2023, 8, 2), size: 2))
        add(lib, sid, "2023/Vacanze Parigi/c.jpg", meta(ts(2023, 8, 2), 48.86, 2.35, size: 3))   // ha già il GPS
        add(lib, sid, "Varie/Napoli_042.jpg", meta(ts(2022, 1, 1), size: 4))
        add(lib, sid, "Varie/d.jpg", meta(ts(2022, 1, 1), size: 5))
        let by = Dictionary(uniqueKeysWithValues: PlaceNames.suggestions(lib).map { ($0.place, $0) })
        XCTAssertEqual(Set(by.keys), ["Parigi, Francia", "Napoli"])
        let par = by["Parigi, Francia"]!
        XCTAssertEqual(Set(par.items.map(\.name)), ["a.jpg", "b.jpg"])
        XCTAssertEqual(by["Napoli"]!.evidence, "nome del file")
        lib.setLocation(par.items.map(\.id), lat: par.lat, lon: par.lon, place: par.place)
        lib.ignorePlaceSuggestions(by["Napoli"]!.items.map(\.id))
        XCTAssertTrue(PlaceNames.suggestions(lib).isEmpty)
        XCTAssertEqual(lib.item(par.items[0].id)!.lat!, 48.85, accuracy: 0.1)
        XCTAssertEqual(lib.placesSummary().first { $0.place == "Parigi, Francia" }?.count, 2)
    }

    func testPlaceSearchAndNearest() {
        func names(_ q: String) -> [String] { PlaceNames.search(q, limit: 5).map(\.name) }
        XCTAssertEqual(names("parig").first, "Parigi, Francia")
        XCTAssertEqual(names("milan").first, "Milano")
        XCTAssertEqual(names("rom").first, "Roma")
        XCTAssertEqual(names("san gim"), ["San Gimignano"])
        XCTAssertEqual(names("x"), [])
        func near(_ la: Double, _ lo: Double) -> String? { PlaceNames.nearest(lat: la, lon: lo)?.name }
        XCTAssertEqual(near(41.8902, 12.4922), "Roma")
        XCTAssertEqual(near(48.8584, 2.2945), "Parigi, Francia")
        XCTAssertEqual(near(43.4677, 11.0430), "San Gimignano")
        XCTAssertEqual(near(38.0386, 14.0226), "Cefalù")
        XCTAssertNil(near(35, -40))   // in mezzo all'Atlantico
    }

    func testEditRecipes() {
        var r = Recipe()
        r.rotate = 90; r.crop = [0.1, 0.1, 0.5, 0.5]; r.straighten = 3; r.adjust = ["exposure": 0.3, "vignette": 0.5]; r.filter = "noir"
        XCTAssertEqual(Recipe(json: r.json), r)
        XCTAssertEqual(r.cleaned, r)
        XCTAssertTrue(r.summary.contains("Noir"))
        var neutral = Recipe(); neutral.adjust = ["exposure": 0]; neutral.crop = [0, 0, 1, 1]
        XCTAssertNil(neutral.cleaned)
        // compatibile con le ricette di ArchPhotos
        let py = Recipe(json: #"{"adjust": {"exposure": 0.2}, "filter": "vivid", "filter_amount": 0.5, "flip_h": true}"#)
        XCTAssertTrue(py.flipH)
        XCTAssertEqual(py.combinedAdjust["saturation"]!, 0.175, accuracy: 1e-9)
        // quattro giri tornano al punto di partenza, ritaglio compreso
        var t = Recipe(); t.crop = [0.1, 0.2, 0.3, 0.4]; t.flipH = true
        for _ in 0..<4 { t.turn(90) }
        XCTAssertEqual(t.rotate, 0); XCTAssertTrue(t.flipH && !t.flipV)
        for (a, b) in zip(t.crop!, [0.1, 0.2, 0.3, 0.4]) { XCTAssertEqual(a, b, accuracy: 1e-9) }
        t.turn(90); t.turn(-90)
        for (a, b) in zip(t.crop!, [0.1, 0.2, 0.3, 0.4]) { XCTAssertEqual(a, b, accuracy: 1e-9) }
        XCTAssertLessThan(Edit.inscribedScale(400, 300, 3), 1)
        XCTAssertNil(Edit.colorCube(["sharpness": 1], size: 8))
        let cube = Edit.colorCube(["exposure": 0.5], size: 8)!
        XCTAssertEqual(cube.count, 8 * 8 * 8 * 16)
        let grey = Edit.Tone(["exposure": 0.5]).apply(0.38, 0.38, 0.38)
        XCTAssertGreaterThan(grey.0, 0.38)
        let bw = Edit.Tone(["bw": 1]).apply(0.9, 0.1, 0.2)
        XCTAssertEqual(bw.0, bw.1, accuracy: 1e-9)
        XCTAssertNotNil(Edit.autoEnhance(rgba: [UInt8](repeating: 0x40, count: 4 * 1000))["exposure"])
        let mask = Edit.vignetteMask(1, size: 64)
        XCTAssertEqual(mask[32 * 64 + 32], 0); XCTAssertGreaterThan(mask[0], 150)
    }

    func testCropDrag() {
        let c = [0.2, 0.2, 0.4, 0.4]
        XCTAssertEqual(Edit.drag(c, .move, dx: 1, dy: -1, ratio: nil, 100, 100), [0.6, 0, 0.4, 0.4])
        for h in [Edit.Handle.topLeft, .topRight, .bottomLeft, .bottomRight] {
            for (dx, dy) in [(0.1, 0.05), (-0.9, 0.9), (0.9, -0.9), (0.9, 0.9), (-0.9, -0.9)] {
                let r = Edit.drag(c, h, dx: dx, dy: dy, ratio: 1.5, 400, 300)
                XCTAssertEqual(r[2] * 400 / (r[3] * 300), 1.5, accuracy: 1e-6)
                XCTAssertGreaterThanOrEqual(min(r[0], r[1]), -1e-9)
                XCTAssertLessThanOrEqual(max(r[0] + r[2], r[1] + r[3]), 1 + 1e-9)
            }
        }
        let f = Edit.fit(nil, ratio: 1, 400, 300)
        XCTAssertEqual(f[2] * 400, 300, accuracy: 1e-9); XCTAssertEqual(f[0], 0.125, accuracy: 1e-9)
    }

    func testMetadataHelpers() {
        XCTAssertNotNil(MediaInfo.dateFromName("PXL_20230712_153012345.jpg"))
        XCTAssertNotNil(MediaInfo.dateFromName("IMG-20230712-WA0001.jpg"))
        XCTAssertNotNil(MediaInfo.dateFromName("Schermata 2024-01-02 alle 10.11.12.png"))
        XCTAssertNil(MediaInfo.dateFromName("IMG_1234.jpg"))
        XCTAssertEqual(MediaInfo.parseExifDate("2023:07:12 15:30:00"), ts(2023, 7, 12, 15, 30))
        XCTAssertEqual(MediaInfo.parseExifDate("2023:07:12 15:30:00", offset: "+02:00"), 1_689_168_600)
        XCTAssertTrue(MediaInfo.photoFlags(name: "IMG_1.JPG", lens: "iPhone 15 Pro front camera 2.69mm f/1.9").contains("selfie"))
        XCTAssertTrue(MediaInfo.photoFlags(name: "Screenshot_20240101.png", width: 1080, height: 2400).contains("screenshot"))
        XCTAssertTrue(MediaInfo.photoFlags(name: "PANO.jpg", width: 8000, height: 2000).contains("panorama"))
        let c = MediaInfo.iso6709("+45.4642+009.1900+120.0/")!
        XCTAssertEqual([c.lat, c.lon, c.alt!], [45.4642, 9.19, 120])
        XCTAssertEqual(Fmt.exposure(1 / 250), "1/250 s")
        XCTAssertEqual(Fmt.aperture(1.8), "ƒ/1.8")
        XCTAssertEqual(Fmt.items(1204, 37), "1.204 foto, 37 video")
        XCTAssertEqual(Fmt.dateRange(ts(2024, 7, 3), ts(2024, 7, 9)), "3–9 luglio 2024")
        XCTAssertEqual(Fmt.dayLong(ts(2024, 7, 12)), "venerdì 12 luglio 2024")
        XCTAssertEqual(Fmt.size(3_456_789), "3,3 MB")
        XCTAssertEqual(Fmt.duration(3725), "1:02:05")
    }

    func testCalendar() {
        // confronto con Foundation su date sparse, cambi dell'ora compresi
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Fmt.zone
        for t in stride(from: -900_000_000.0, to: 2_100_000_000, by: 7_654_321) {
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: Date(timeIntervalSince1970: t)), d = Fmt.dt(t)
            XCTAssertEqual([d.year, d.month, d.day, d.hour, d.minute, d.second, d.weekday % 7 + 1], [c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!, c.weekday!])
            XCTAssertEqual(Fmt.ts(d), t, accuracy: 3600)
        }
    }

    func testExif() throws {
        // EXIF minimo (big endian): modello, orientamento, data originale, GPS
        var tiff: [UInt8] = [0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8]
        func b2(_ v: Int) -> [UInt8] { [UInt8(v >> 8 & 255), UInt8(v & 255)] }
        func b4(_ v: Int) -> [UInt8] { b2(v >> 16) + b2(v & 0xFFFF) }
        func entry(_ tag: Int, _ type: Int, _ n: Int, _ v: [UInt8]) -> [UInt8] { b2(tag) + b2(type) + b4(n) + v + [UInt8](repeating: 0, count: 4 - v.count) }
        // IFD0 a 8 (4 voci: 2+48+4=54 → 62), EXIF a 62 (2 voci: 30 → 92), GPS a 92 (4 voci: 54 → 146), dati da 146
        let model = Array("iPhone 15 Pro\0".utf8), date = Array("2023:07:12 15:30:00\0".utf8)
        tiff += b2(4) + entry(0x0110, 2, model.count, b4(146)) + entry(0x0112, 3, 1, b2(6)) + entry(0x8769, 4, 1, b4(62)) + entry(0x8825, 4, 1, b4(92)) + b4(0)
        tiff += b2(2) + entry(0x9003, 2, date.count, b4(160)) + entry(0x8827, 3, 1, b2(200)) + b4(0)
        tiff += b2(4) + entry(1, 2, 2, [0x53, 0]) + entry(2, 5, 3, b4(180)) + entry(3, 2, 2, [0x45, 0]) + entry(4, 5, 3, b4(204)) + b4(0)
        tiff += model + date + b4(33) + b4(1) + b4(30) + b4(1) + b4(0) + b4(1) + b4(151) + b4(1) + b4(0) + b4(1) + b4(0) + b4(1)
        let sof: [UInt8] = [0xFF, 0xC0, 0, 17, 8] + b2(3000) + b2(4000) + [3]
        let app1 = Array("Exif\0\0".utf8) + tiff
        let jpeg: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE1] + b2(app1.count + 2) + app1 + sof + [UInt8](repeating: 0, count: 20)
        let m = try XCTUnwrap(Exif.read(Data(jpeg), name: "a.jpg"))
        XCTAssertEqual(m.model, "iPhone 15 Pro")
        XCTAssertEqual([m.width, m.height], [3000, 4000])   // ruotata
        XCTAssertEqual(m.iso, 200)
        XCTAssertEqual(m.taken, ts(2023, 7, 12, 15, 30))
        XCTAssertEqual(m.lat, -33.5); XCTAssertEqual(m.lon, 151)
        XCTAssertNil(Exif.read(Data("ciao".utf8), name: "a.jpg"))
        // dati troncati o a caso: nessun arresto anomalo
        for n in stride(from: 0, to: jpeg.count, by: 3) { _ = Exif.read(Data(jpeg.prefix(n)), name: "a.jpg") }
        var g = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var x = jpeg
            for _ in 0..<12 { x[Int.random(in: 12..<x.count, using: &g)] = UInt8.random(in: 0...255, using: &g) }
            _ = Exif.read(Data(x), name: "a.jpg")
        }
    }

    func testMapClusters() {
        let (lib, _) = libraryWithPhotos()
        let geo = lib.media("geotagged")
        XCTAssertEqual(MapCluster.make(geo, span: 40).map(\.count).reduce(0, +), 13)
        XCTAssertEqual(MapCluster.make(geo, span: 40).count, 1)
        XCTAssertGreaterThan(MapCluster.make(geo, span: 0.005).count, 3)
    }

    /// Una fototeca grande resta veloce.
    func testLargeLibrary() {
        let lib = newLibrary()
        let sid = lib.addSource(kind: "device", name: "Foto", path: "")
        lib.db.transaction {
            for i in 0..<30_000 { add(lib, sid, "\(i).jpg", meta(ts(2015, 1, 1) + Double(i) * 9000, size: Int64(i))) }
        }
        let t = Date()
        let items = lib.media()
        let groups = Library.groups(.day, of: items)
        _ = lib.viewCounts()
        XCTAssertEqual(items.count, 30_000); XCTAssertGreaterThan(groups.count, 3000)
        XCTAssertLessThan(Date().timeIntervalSince(t), 8)
        print("30.000 foto in \(Date().timeIntervalSince(t)) s")
    }
}
