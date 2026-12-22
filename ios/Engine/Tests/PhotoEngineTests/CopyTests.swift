import XCTest
@testable import PhotoEngine

/// Copia della libreria Foto su un cloud, e domande di collegamento.
final class CopyTests: XCTestCase {
    private final class Source: CopySource {
        var ids: [String] = []
        var assets: [String: CopyAsset] = [:]
        var asked = 0
        init(_ n: Int) { for i in 0..<n { add(i) } }
        func add(_ i: Int, live: Bool = false) {
            ids.insert("A\(i)", at: 0)
            assets["A\(i)"] = CopyAsset(id: "A\(i)", filename: "IMG_\(i % 5).JPG", size: Int64(100 + i), taken: Fmt.ts(LocalDateTime(2024, 1 + i % 3, 5, 10)),
                                        live: live ? .init(filename: "IMG_\(i % 5).MOV", size: 7) : nil)
        }
        func asset(_ id: String) async throws -> CopyAsset? { asked += 1; return assets[id] }
    }

    private final class Dest: CopyDestination {
        var files: [String: Int64] = [:]
        var fail = Set<String>(), dead = false
        func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) {
            var dirs: [String] = [], here: [String: Int64] = [:]
            for (p, s) in files {
                guard rel.isEmpty || p.hasPrefix(rel + "/") else { continue }
                let rest = rel.isEmpty ? p : String(p.dropFirst(rel.count + 1)), parts = rest.split(separator: "/")
                if parts.count == 1 { here[rest] = s } else if !dirs.contains(String(parts[0])) { dirs.append(String(parts[0])) }
            }
            return (dirs, here)
        }
        func put(_ rel: String, _ a: CopyAsset, live: Bool) async throws {
            if dead { throw DestinationError("spazio finito") }
            if fail.contains(a.id) { throw QueryError("rete") }
            XCTAssertNil(files[rel], "\(rel) sovrascritto")
            files[rel] = live ? a.live!.size : a.size
        }
    }

    private func engine(_ lib: Library, _ s: Source, _ d: Dest) -> CopyEngine { CopyEngine(lib, source: s, destination: d, root: "kdrive:Foto", layout: Layouts.standard) }

    func testCopyResumeNoDuplicates() async throws {
        let lib = Library(try Database(path: ":memory:")), s = Source(12), d = Dest()
        d.fail = ["A3"]
        // interrotta a metà
        var n = 0
        var r = try await engine(lib, s, d).run(full: true, cancelled: { n += 1; return n > 6 })
        XCTAssertFalse(r.complete); XCTAssertEqual(d.files.count, 6)
        // ripresa: copia solo le mancanti, un errore non ferma le altre
        r = try await engine(lib, s, d).run(full: true)
        XCTAssertTrue(r.complete); XCTAssertEqual(r.progress.errors, 1); XCTAssertEqual(r.progress.copied, 5); XCTAssertEqual(d.files.count, 11)
        d.fail = []
        r = try await engine(lib, s, d).run(full: true)
        XCTAssertEqual(r.progress.copied, 1); XCTAssertEqual(d.files.count, 12)
        XCTAssertEqual(lib.copiedCount(CopyEngine.recordPrefix("kdrive:Foto")), 12)
        XCTAssertTrue(d.files.keys.allSatisfy { $0.hasPrefix("2024/0") })
        // niente di nuovo: nessuna foto viene nemmeno letta
        s.asked = 0
        r = try await engine(lib, s, d).run(full: false)
        XCTAssertEqual(r.progress.copied, 0); XCTAssertEqual(s.asked, 0)
        // registro perso: i file già presenti si riconoscono e non si duplicano
        lib.forgetCopied(CopyEngine.recordPrefix("kdrive:Foto"))
        r = try await engine(lib, s, d).run(full: true)
        XCTAssertEqual(r.progress.copied, 0); XCTAssertEqual(r.progress.skipped, 12); XCTAssertEqual(d.files.count, 12)
        // una foto nuova con la Live Photo
        s.add(12, live: true)
        r = try await engine(lib, s, d).run(full: false)
        XCTAssertEqual(r.progress.copied, 1); XCTAssertEqual(d.files.count, 14)
    }

    /// Foto diverse con lo stesso nome (allegati di Outlook): i giri successivi non ne creano altre copie.
    func testSameNameIsNotCopiedAgain() async throws {
        let s = Source(0), d = Dest(), lib = Library(try Database(path: ":memory:"))
        for i in 1...3 { s.ids.append("O\(i)"); s.assets["O\(i)"] = CopyAsset(id: "O\(i)", filename: "Outlook.png", size: Int64(i * 100), taken: Fmt.ts(LocalDateTime(2024, 1, 5, 10))) }
        func copied(_ l: Library) async throws -> Int { try await engine(l, s, d).run(full: true).progress.copied }
        var n = try await copied(lib)
        XCTAssertEqual(n, 3); XCTAssertEqual(d.files.count, 3)
        // registro perso, o app reinstallata
        lib.forgetCopied("kdrive:Foto|")
        n = try await copied(lib)
        XCTAssertEqual(n, 0)
        n = try await copied(Library(try Database(path: ":memory:")))
        XCTAssertEqual(n, 0)
        // data scritta nel file (pesa di più): resta lo stesso file
        d.files[d.files.keys.first { $0.contains("(2)") }!] = 350
        n = try await copied(lib)
        XCTAssertEqual(n, 0); XCTAssertEqual(d.files.count, 3)
    }

    /// iCloud che non risponde: ci si ferma dopo pochi errori, niente si segna come copiato, e alla ripresa c'è tutto.
    func testICloudOfflineThenResume() async throws {
        let lib = Library(try Database(path: ":memory:")), s = Source(30), d = Dest()
        for i in 0..<20 { d.fail.insert("A\(i)") }
        do { _ = try await engine(lib, s, d).run(full: true); XCTFail("doveva fermarsi") } catch { XCTAssertTrue("\(error)".contains("8 errori di seguito"), "\(error)") }
        XCTAssertEqual(d.files.count, 10); XCTAssertEqual(lib.copiedCount("kdrive:Foto|"), 10)
        d.fail = []
        // una foto eliminata nel frattempo non blocca le altre
        s.assets["A7"] = nil
        let r = try await engine(lib, s, d).run(full: true)
        XCTAssertTrue(r.complete); XCTAssertEqual(r.progress.copied, 19); XCTAssertEqual(d.files.count, 29)
    }

    func testDestinationErrorStops() async throws {
        let lib = Library(try Database(path: ":memory:")), s = Source(5), d = Dest()
        d.dead = true
        do { _ = try await engine(lib, s, d).run(full: true); XCTFail("doveva fermarsi") } catch { XCTAssertTrue(error is DestinationError) }
        XCTAssertEqual(lib.copiedCount("kdrive:Foto|"), 0)
    }

    func testCopiesStayHidden() {
        let lib = Library(try! Database(path: ":memory:"))
        let dev = lib.addSource(kind: "device", name: "Foto", path: ""), cloud = lib.addSource(kind: "cloud", name: "kDrive", path: "kdrive:Foto")
        var m = MediaMeta(kind: "photo", taken: 1_700_000_000)
        m.finish(name: "a.jpg", size: 10, mtime: 1_700_000_000)
        let original = lib.upsert(source: dev, path: "ph://X/L0/001", name: "a.jpg", relpath: "a.jpg", m, token: "t")
        lib.upsert(source: cloud, path: "cloud://2/2023/11/a.jpg", name: "a.jpg", relpath: "2023/11/a.jpg", m, token: "t")
        lib.upsert(source: cloud, path: "cloud://2/altro.jpg", name: "altro.jpg", relpath: "altro.jpg", m, token: "t")
        lib.markCopied("kdrive:Foto|X/L0/001", path: "kdrive:Foto/2023/11/a.jpg")
        lib.hideCopies()
        XCTAssertEqual(lib.media().count, 2)
        lib.forget([original])   // liberato spazio sul telefono: la copia ricompare
        lib.hideCopies()
        XCTAssertEqual(lib.media().map(\.relpath).sorted(), ["2023/11/a.jpg", "altro.jpg"])
    }

    // MARK: collegamento dei cloud

    func testWizard() throws {
        var calls: [(String, [String: Any])] = []
        let questions: [[String: Any]] = [
            ["State": "*oauth,,,", "Option": ["Name": "config_is_local", "Default": true]],
            ["State": "team", "Option": ["Name": "config_change_team_drive", "Default": false]],
            ["State": "drv", "Option": ["Name": "config_driveid", "Default": "b", "Exclusive": true, "Examples": [["Value": "a", "Help": "Uno (personal)"], ["Value": "b", "Help": "Due"]]]],
            ["State": ""],
        ]
        var i = -1
        let w = RemoteWizard(Clouds.provider("onedrive")!, name: "onedrive", template: "<p>") { m, input in calls.append((m, input)); i += 1; return questions[i] }
        guard case .ask(let q) = try w.start(["client_id": " x "]) else { return XCTFail() }
        XCTAssertEqual(q.title, "Drive"); XCTAssertEqual(q.choices.map(\.label), ["Uno (personal)", "Due"]); XCTAssertEqual(q.value, "b")
        let p = calls[0].1["parameters"] as! [String: Any]
        XCTAssertEqual(p["client_id"] as? String, "x"); XCTAssertEqual(p["config_template"] as? String, "<p>"); XCTAssertNil(p["client_secret"])
        XCTAssertEqual((calls[1].1["opt"] as! [String: Any])["result"] as? String, "true")
        XCTAssertEqual((calls[2].1["opt"] as! [String: Any])["result"] as? String, "false")
        XCTAssertEqual(try w.answer("a"), .done)
        XCTAssertEqual((calls[3].1["opt"] as! [String: Any])["state"] as? String, "drv")
    }

    func testCatalog() {
        XCTAssertEqual(Set(Clouds.all.map(\.id)).count, Clouds.all.count)
        XCTAssertEqual(Clouds.freeName(Clouds.provider("drive")!, taken: ["drive", "drive2"]), "drive3")
        let nc = Clouds.provider("nextcloud")!
        XCTAssertNotNil(Clouds.validate(nc, ["url": "cloud.it", "user": "a", "pass": "b"]))
        XCTAssertNotNil(Clouds.validate(nc, ["url": "https://cloud.it"]))
        XCTAssertNil(Clouds.validate(nc, ["url": "https://cloud.it", "user": "a", "pass": "b"]))
        XCTAssertEqual(Clouds.parameters(nc, ["url": " https://c.it ", "pass": " spazi "]), ["vendor": "nextcloud", "url": "https://c.it", "pass": " spazi "])
        XCTAssertEqual(Clouds.parameters(Clouds.provider("zoho")!, [:])["region"], "eu")
        XCTAssertEqual(Remote.join("kdrive:", "a/b"), "kdrive:a/b"); XCTAssertEqual(Remote.join("kdrive:Foto", "a"), "kdrive:Foto/a")
        XCTAssertEqual(Remote.split("kdrive:Foto/x").path, "Foto/x")
        XCTAssertEqual(Clouds.explain("dial tcp: lookup x: no such host"), "Il server non risponde: controlla la connessione e l'indirizzo.")
    }
}
