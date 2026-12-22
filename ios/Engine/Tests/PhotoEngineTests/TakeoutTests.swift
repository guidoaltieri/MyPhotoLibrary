import CSupport
import XCTest
@testable import PhotoEngine

/// Google Foto → cloud: archivi di Takeout, dati e ripresa (gli stessi casi dell'app per Android).
final class TakeoutTests: XCTestCase {
    private let root = "Takeout/Google Foto/Foto da 2023"
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("takeout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func utc(_ s: String) -> Double { ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }
    private func details(_ at: String, _ extra: String = "", title: String = "x.jpg") -> Data {
        Data(#"{"title":"\#(title)","photoTakenTime":{"timestamp":"\#(Int(utc(at)))"},"geoData":{"latitude":0.0,"longitude":0.0}\#(extra)}"#.utf8)
    }
    private func photo(_ seed: UInt64, _ size: Int = 3000) -> Data {
        var x = seed &* 0x9E3779B97F4A7C15 | 1
        return Data((0..<size).map { _ in x ^= x << 13; x ^= x >> 7; x ^= x << 17; return UInt8(truncatingIfNeeded: x) })
    }

    // MARK: uno zip minimo

    private func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 < 8 ? v >> (8 * $0) : 0) }) }
    private func deflated(_ d: Data) -> Data {
        var z = z_stream(), input = [UInt8](d), out = [UInt8](repeating: 0, count: d.count + d.count / 100 + 100)
        XCTAssertEqual(mpl_deflate_init(&z), Z_OK)
        defer { deflateEnd(&z) }
        return input.withUnsafeMutableBufferPointer { p in out.withUnsafeMutableBufferPointer { o in
            z.next_in = p.baseAddress; z.avail_in = UInt32(p.count); z.next_out = o.baseAddress; z.avail_out = UInt32(o.count)
            XCTAssertEqual(deflate(&z, Z_FINISH), Z_STREAM_END)
            return Data(o[..<Int(z.total_out)])
        } }
    }
    /// (valore, byte) uno dopo l'altro
    private func pack(_ v: (Int, Int)...) -> Data { v.reduce(into: Data()) { $0.append(le($1.0, $1.1)) } }

    private func zip(_ files: [(String, Data)], stored: Bool = false, zip64: Bool = false) -> Data {
        var body = Data(), index = Data()
        let method = stored ? 0 : 8
        for (n, b) in files {
            let packed = stored ? b : deflated(b), name = Data(n.utf8), at = body.count
            let crc = Int(b.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) })
            body.append(pack((0x04034b50, 4), (20, 2), (0x800, 2), (method, 2), (0, 4), (crc, 4), (packed.count, 4), (b.count, 4), (name.count, 2), (3, 2)))
            body.append(name); body.append(Data([9, 9, 9])); body.append(packed)
            let extra = zip64 ? pack((1, 2), (24, 2), (b.count, 8), (packed.count, 8), (at, 8)) : Data()
            index.append(pack((0x02014b50, 4), (20, 2), (20, 2), (0x800, 2), (method, 2), (0, 4), (crc, 4), (zip64 ? -1 : packed.count, 4), (zip64 ? -1 : b.count, 4)))
            index.append(pack((name.count, 2), (extra.count, 2), (0, 10), (zip64 ? -1 : at, 4)))
            index.append(name); index.append(extra)
        }
        let start = body.count, n = min(files.count, 0xffff)
        var out = body
        out.append(index)
        if zip64 {
            let at = out.count
            out.append(pack((0x06064b50, 4), (44, 8), (45, 2), (45, 2), (0, 8), (files.count, 8), (files.count, 8), (index.count, 8), (start, 8)))
            out.append(pack((0x07064b50, 4), (0, 4), (at, 8), (1, 4)))
        }
        out.append(pack((0x06054b50, 4), (0, 4), (n, 2), (n, 2), (zip64 ? -1 : index.count, 4), (zip64 ? -1 : start, 4), (0, 2)))
        return out
    }

    private final class Archive: TakeoutArchive, @unchecked Sendable {
        let name: String
        var d: Data, bytes = 0, requests = 0, offline = false
        init(_ name: String, _ d: Data) { self.name = name; self.d = d }
        var size: Int64 { Int64(d.count) }
        func read(_ offset: Int64, _ length: Int) async throws -> Data {
            if offline { throw QueryError("rete") }
            requests += 1; bytes += length
            return Data(d[Int(offset)..<min(d.count, Int(offset) + length)])
        }
    }

    private final class Dest: FileDestination {
        var files: [String: Data] = [:]
        func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) {
            var dirs = Set<String>(), here: [String: Int64] = [:]
            for (p, d) in files where rel.isEmpty || p.hasPrefix(rel + "/") {
                let rest = rel.isEmpty ? p : String(p.dropFirst(rel.count + 1))
                if let s = rest.firstIndex(of: "/") { dirs.insert(String(rest[..<s])) } else { here[rest] = Int64(d.count) }
            }
            return (dirs.sorted(), here)
        }
        func put(_ file: URL, _ rel: String) async throws { XCTAssertNil(files[rel]); files[rel] = try Data(contentsOf: file) }
    }

    private let long = "Vacanze_al_mare_con_tutta_la_famiglia_a_Rimini_2023.jpg"

    private func first() -> Archive {
        let short = long.prefix(47) + ".jpg"
        return Archive("takeout-20260601T000000Z-1-001.zip", zip([
            ("\(root)/PXL_1.jpg", photo(1)),
            ("\(root)/PXL_1.jpg.supplemental-metadata.json", details("2023-07-01T14:00:00Z", #","description":"Al parco","favorited":true,"geoDataExif":{"latitude":40.7,"longitude":-74.0}"#)),
            ("\(root)/\(short)", photo(2)),
            ("\(root)/\((short + ".supplemental-metadata").prefix(46)).json", details("2023-08-05T12:00:00Z", title: long)),
            ("\(root)/cestino.jpg", photo(3)),
            ("\(root)/cestino.jpg.json", details("2023-09-06T12:00:00Z", #","trashed":true"#)),
            ("Takeout/Google Foto/Mare/PXL_1.jpg", photo(1)),              // la stessa, in un album
            ("Takeout/Drive/scansione.jpg", photo(4)),
            ("\(root)/senza-dati.jpg", photo(5)),
            ("\(root)/video.mp4", photo(6, 1_500_000)),
            ("\(root)/video.mp4.supplemental-metadata.json", details("2023-10-05T12:00:00Z")),
        ]))
    }
    private func second() -> Archive {
        Archive("takeout-20260601T000000Z-1-002.zip", zip([
            ("\(root)/senza-dati.jpg.supplemental-metadata.json", details("2023-03-05T12:00:00Z")),
            ("\(root)/nuova.jpg", photo(7)), ("\(root)/nuova.jpg.supplemental-metadata.json", details("2023-11-05T12:00:00Z")),
        ], stored: true))
    }

    // MARK: prove

    func testSidecarNames() {
        func hit(_ n: String, _ s: String...) -> String? { Takeout.findSidecar(n, Dictionary(uniqueKeysWithValues: s.map { ($0, $0) })) }
        XCTAssertEqual(hit("a.jpg", "a.jpg"), "a.jpg")
        XCTAssertEqual(hit("a.jpg", "a.jpg.supplem"), "a.jpg.supplem")
        XCTAssertEqual(hit("a(2).jpg", "a.jpg", "a.jpg(2)"), "a.jpg(2)")
        XCTAssertEqual(hit("a(2).jpg", "a.jpg.supplemental-metadata(2)"), "a.jpg.supplemental-metadata(2)")
        XCTAssertEqual(hit("a-modificato.jpg", "a.jpg.supplemental-metadata"), "a.jpg.supplemental-metadata")
        XCTAssertEqual(hit("a.MP4", "a.HEIC.supplemental-metadata"), "a.HEIC.supplemental-metadata")
        XCTAssertNil(hit("ab.jpg", "a.jpg")); XCTAssertNil(hit("a.jpg", "a.jpgx", "ab.jpg"))
    }

    func testCopyResumeAndLateDetails() async throws {
        let lib = Library(try Database(path: ":memory:")), dest = Dest()
        let src = lib.source(lib.addSource(kind: "cloud", name: "kDrive", path: "kdrive:Foto"))!
        var archives = [first()]
        func row(_ n: String) -> Row { lib.db.one("SELECT * FROM media WHERE name=?", [n])! }
        // PXL_1: scattata a New York alle 10; Google dà l'istante UTC, il file l'ora sull'orologio
        let ny = photo(1), clock = Fmt.ts(LocalDateTime(2023, 7, 1, 10))
        // i fusi delle macchine di prova: la differenza resta entro le 14 ore
        func go(_ cancel: @escaping () -> Bool = { false }) async throws -> CopyResult {
            try await GoogleSync(lib, source: src, takeout: Takeout(archives), destination: dest, layout: "{anno}/{mese}", useExisting: true,
                                 exifDate: { (try? Data(contentsOf: $0)) == ny ? clock : nil }).run(importId: nil, cancelled: cancel)
        }
        let stopped = try await go { dest.files.count >= 2 }
        XCTAssertFalse(stopped.complete); XCTAssertEqual(stopped.progress.copied, 2)
        let r = try await go()
        XCTAssertEqual(r.progress.copied, 2); XCTAssertEqual(r.progress.errors, 0, "\(r.messages)"); XCTAssertTrue(r.complete)
        XCTAssertEqual(Set(dest.files.keys.filter { !$0.contains("senza") }), ["2023/07/PXL_1.jpg", "2023/08/\(long)", "2023/10/video.mp4"])
        XCTAssertEqual(dest.files["2023/07/PXL_1.jpg"], photo(1)); XCTAssertEqual(dest.files["2023/10/video.mp4"], photo(6, 1_500_000))
        let p = row("PXL_1.jpg")
        XCTAssertEqual(p.double("taken"), clock); XCTAssertEqual(p.double("lat"), 40.7); XCTAssertEqual(p.str("caption"), "Al parco")
        XCTAssertEqual(lib.count("favorites").photos, 1)
        XCTAssertTrue(row("senza-dati.jpg").bool("taken_guess"))
        // iCloud e Google hanno conti separati
        XCTAssertEqual(lib.copiedCount("kdrive:Foto|"), 0); XCTAssertEqual(lib.copiedCount(Takeout.prefix), 4)
        lib.markCopied("kdrive:Foto|A1", path: "x"); lib.forgetCopied("kdrive:Foto|"); lib.hideCopies()
        XCTAssertEqual(lib.media().count, 4)
        let none = try await go()
        XCTAssertEqual(none.progress.copied, 0)
        // arriva la seconda parte: i dati che mancavano e una foto nuova; la terza è ancora in caricamento
        archives += [second(), Archive("takeout-20260601T000000Z-1-003.zip", Data("PK in caricamento".utf8)), Archive("takeout-x.tgz", Data())]
        let t = try await Takeout(archives)
        XCTAssertEqual(t.problems.count, 2)
        let late = try await go()
        XCTAssertEqual(late.progress.copied, 1)
        let s = row("senza-dati.jpg")
        XCTAssertFalse(s.bool("taken_guess")); XCTAssertEqual(s.double("taken"), utc("2023-03-05T12:00:00Z"))
        XCTAssertEqual(dest.files.count, 5)
        // registro perso: i file già presenti non si copiano di nuovo, tranne quello finito sotto una data stimata
        lib.forgetCopied(Takeout.prefix)
        let again = try await go()
        XCTAssertEqual(again.progress.copied, 1); XCTAssertEqual(again.progress.skipped, 4); XCTAssertNotNil(dest.files["2023/03/senza-dati.jpg"])
        // una nuova lettura della cartella non cancella i dati di Google
        var m = MediaMeta(kind: "photo", taken: 1_000_000_000)
        m.finish(name: "PXL_1.jpg", size: 3000, mtime: 5)
        lib.upsert(source: src.id, path: "cloud://\(src.id)/2023/07/PXL_1.jpg", name: "PXL_1.jpg", relpath: "2023/07/PXL_1.jpg", m, token: "t")
        XCTAssertEqual(row("PXL_1.jpg").double("taken"), clock); XCTAssertEqual(row("PXL_1.jpg").str("caption"), "Al parco")
    }

    /// Da un archivio grande si chiedono solo l'indice e le foto da copiare.
    func testReadsOnlyThePieces() async throws {
        let a = Archive("takeout-1.zip", zip([("Takeout/Drive/film.bin", photo(20, 3_000_000)), ("\(root)/a.jpg", photo(21)), ("\(root)/a.jpg.json", details("2023-01-02T12:00:00Z")),
                                              ("Takeout/Drive/altro.bin", photo(22, 3_000_000))], stored: true))
        let lib = Library(try Database(path: ":memory:")), dest = Dest(), src = lib.source(lib.addSource(kind: "cloud", name: "k", path: "k:"))!
        let r = try await GoogleSync(lib, source: src, base: "Google", takeout: Takeout([a]), destination: dest, layout: "", useExisting: true, exifDate: { _ in nil }).run(importId: nil)
        XCTAssertEqual(r.progress.copied, 1)
        XCTAssertEqual(lib.media().map(\.relpath), ["Google/a.jpg"])
        XCTAssertLessThan(a.bytes, 80_000); XCTAssertEqual(a.requests, 3)
    }

    func testHugeAndBrokenArchives() async throws {
        // più di 65.535 file: indice zip64
        let many = Archive("t.zip", zip((0..<66_000).map { ("Takeout/Google Foto/a/\($0).jpg", le($0, 3)) }, stored: true, zip64: true))
        let n = try await ZipIndex.read(many).count
        XCTAssertEqual(n, 66_000)
        let last = try await Takeout([many]).items.last!.entry.data()
        XCTAssertEqual(last, le(65_999, 3))
        // un byte cambiato: la foto non passa per buona, e le altre si copiano
        let bad = Archive("t.zip", zip([("\(root)/1.jpg", photo(9)), ("\(root)/2.jpg", photo(10))], stored: true))
        bad.d[1000] ^= 1
        let lib = Library(try Database(path: ":memory:")), dest = Dest(), src = lib.source(lib.addSource(kind: "cloud", name: "k", path: "k:"))!
        func sync() async throws -> CopyResult { try await GoogleSync(lib, source: src, takeout: Takeout([bad]), destination: dest, layout: "", useExisting: true, exifDate: { _ in nil }).run(importId: nil) }
        let r = try await sync()
        XCTAssertEqual(r.progress.errors, 1); XCTAssertEqual(Array(dest.files.keys), ["2.jpg"]); XCTAssertEqual(lib.copiedCount(Takeout.prefix), 1)
        bad.d[1000] ^= 1
        let fixed = try await sync()
        XCTAssertEqual(fixed.progress.copied, 1); XCTAssertEqual(dest.files.count, 2)
        // archivi tagliati o con numeri assurdi: errore, mai un arresto
        let good = first().d
        for cut in stride(from: 0, to: good.count, by: 9973) { _ = try? await Takeout([Archive("takeout.zip", good.prefix(cut))]) }
        let tail = good.count - 22
        for p in tail..<good.count { for v in [UInt8(0x7f)] { var d = good; d[p] = v; if let t = try? await Takeout([Archive("takeout.zip", d)]) { for i in t.items { _ = try? await i.entry.data() } } } }
        var seed: UInt64 = 7
        for _ in 0..<60 { var d = good; for _ in 0..<4 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; d[good.count - 1 - Int(seed >> 33) % 1200] = UInt8(truncatingIfNeeded: seed >> 20) }
            if let t = try? await Takeout([Archive("takeout.zip", d)]) { for i in t.items { _ = try? await i.entry.data() } } }
    }

    /// Foto diverse con lo stesso nome, anche da Google Foto: nessuna copia in più ai giri successivi.
    func testSameNameIsNotCopiedAgain() async throws {
        let a = Archive("t.zip", zip((1...3).flatMap { i in [("Takeout/Google Foto/Album \(i)/Outlook.png", photo(UInt64(i) + 60, i * 100)),
                                                             ("Takeout/Google Foto/Album \(i)/Outlook.png.json", details("2020-01-05T12:00:00Z"))] })), dest = Dest()
        func sync(_ lib: Library) async throws -> Int {
            let src = lib.sources().first { $0.kind == "cloud" } ?? lib.source(lib.addSource(kind: "cloud", name: "k", path: "k:"))!
            return try await GoogleSync(lib, source: src, takeout: Takeout([a]), destination: dest, layout: "{anno}/{mese}", useExisting: true, exifDate: { _ in nil }).run(importId: nil).progress.copied
        }
        let lib = Library(try Database(path: ":memory:"))
        var n = try await sync(lib)
        XCTAssertEqual(n, 3); XCTAssertEqual(Set(dest.files.keys), ["2020/01/Outlook.png", "2020/01/Outlook (1).png", "2020/01/Outlook (2).png"])
        n = try await sync(lib)
        XCTAssertEqual(n, 0)
        lib.forgetCopied(Takeout.prefix)
        n = try await sync(lib)
        XCTAssertEqual(n, 0)
        n = try await sync(Library(try Database(path: ":memory:")))
        XCTAssertEqual(n, 0); XCTAssertEqual(dest.files.count, 3)
    }

    func testOfflineStops() async throws {
        let a = Archive("t.zip", zip((0..<12).map { ("\(root)/\($0).jpg", photo(UInt64($0) + 40)) })), lib = Library(try Database(path: ":memory:"))
        let src = lib.source(lib.addSource(kind: "cloud", name: "k", path: "k:"))!, t = try await Takeout([a])
        a.offline = true
        do { _ = try await GoogleSync(lib, source: src, takeout: t, destination: Dest(), layout: "", useExisting: true, exifDate: { _ in nil }).run(importId: nil); XCTFail("doveva fermarsi") } catch { XCTAssertTrue(error is DestinationError) }
        XCTAssertEqual(lib.copiedCount(Takeout.prefix), 0)
    }

    func testDates() {
        func d(_ g: Double?, _ e: Double?, name: String = "x.jpg", folder: String = "Foto da 2019") -> (Double, Bool) { Takeout.bestDate(folder: folder, name: name, google: g, exif: e) }
        XCTAssertEqual(d(100_000, 100_000 - 4 * 3600).0, 100_000 - 4 * 3600)       // stesso scatto, altro fuso
        XCTAssertEqual(d(100_000, 100_000 - 4 * 3600 - 400).0, 100_000)            // data corretta su Google
        XCTAssertEqual(d(1_000_000, 0).0, 1_000_000)
        XCTAssertTrue(d(nil, nil).1); XCTAssertEqual(Fmt.dt(d(nil, nil).0).year, 2019)
        XCTAssertEqual(Fmt.dt(d(nil, nil, name: "IMG_20210304_101112.jpg").0).month, 3)
    }
}
