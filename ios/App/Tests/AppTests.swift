import CoreImage
import PhotoEngine
import Photos
import XCTest
@testable import MyPhotoLibrary

/// Prove dentro l'app: rclone incorporato, Portachiavi, libreria Foto e Core Image.
final class AppTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    // MARK: rclone

    func testEmbeddedRclone() async throws {
        let name = "prova\(Int.random(in: 1000...9999))", dir = tmp.appendingPathComponent("disco"), full = "\(name):\(dir.path)"
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = tmp.appendingPathComponent("a b#è.jpg"), bytes = Data((0..<200_000).map { UInt8($0 % 251) })
        try bytes.write(to: file)
        try await Cloud.run {
            _ = try Cloud.call("config/create", ["name": name, "type": "local", "parameters": [String: String](), "opt": ["nonInteractive": true]])
            try Cloud.upload(file, to: full, "2024/07 - Luglio/a b#è.jpg")
        }
        let list = try await Cloud.run { try Cloud.list(full, "2024/07 - Luglio") }
        XCTAssertEqual(list.map(\.size), [200_000])
        let remote = Remote.join(full, "2024/07 - Luglio/a b#è.jpg")
        let head = try await Cloud.head(remote, bytes: 1000)
        XCTAssertEqual(head, bytes.prefix(1000))
        let back = tmp.appendingPathComponent("ritorno.jpg")
        try await Cloud.download(remote, to: back)
        XCTAssertEqual(try Data(contentsOf: back), bytes)
        // la configurazione su disco è cifrata e fuori dai backup
        let conf = AppModel.support.appendingPathComponent("rclone/rclone.conf")
        XCTAssertTrue(try String(contentsOf: conf, encoding: .utf8).contains("RCLONE_ENCRYPT_V0"))
        XCTAssertFalse(try String(contentsOf: conf, encoding: .utf8).contains(name))
        XCTAssertEqual(try conf.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try await Cloud.run { _ = try Cloud.call("config/delete", ["name": name]) }
        let left = try await Cloud.run { try Cloud.remotes() }
        XCTAssertFalse(left.contains(name))
    }

    /// Senza accesso il servizio non dà file: il segreto fa parte dell'indirizzo.
    func testFileServerNeedsSecret() async throws {
        let u = try await Cloud.run { try Cloud.url("x:prova.jpg") }
        XCTAssertEqual(u.host, "127.0.0.1")
        var c = URLComponents(url: u, resolvingAgainstBaseURL: false)!
        c.path = "/x/prova.jpg"
        let (_, r) = try await Cloud.session.data(from: c.url!)
        XCTAssertEqual((r as? HTTPURLResponse)?.statusCode, 404)
    }

    // MARK: libreria Foto

    @MainActor func testDeviceLibrary() async throws {
        try XCTSkipIf(PHPhotoLibrary.authorizationStatus(for: .readWrite) != .authorized, "senza permesso alle foto")
        await AppModel.shared.start()
        await Scanner.shared.scanDevice()
        let n = PHAsset.fetchAssets(with: nil).count
        let c = await AppModel.shared.read { l in (l.viewCounts(), l.media()) }
        XCTAssertGreaterThan(n, 0)
        let device = c.1.filter { $0.path.hasPrefix("ph://") }
        XCTAssertEqual(device.count + (c.0["hidden"] ?? 0) + (c.0["deleted"] ?? 0), n)
        // i dati di scatto si leggono poco a poco
        for _ in 0..<60 {
            if await AppModel.shared.read({ $0.media().allSatisfy { !$0.name.isEmpty } }) { break }
            try await Task.sleep(for: .seconds(1))
        }
        let places = await AppModel.shared.read { $0.placesSummary().map(\.place) }
        XCTAssertTrue(places.contains { $0.contains("Cefal") }, "\(places)")
        for _ in 0..<60 { if await AppModel.shared.read({ l in l.sources().filter { $0.kind == "device" }.allSatisfy { l.toEnrich(source: $0.id, limit: 1).isEmpty } }) { break }; try await Task.sleep(for: .seconds(1)) }
        let phones = await AppModel.shared.read { l in (try? Search.compile("camera:\"iPhone 15 Pro\"")).map { l.media("library", $0).count } ?? 0 }
        XCTAssertGreaterThan(phones, 50)
        let shots = await AppModel.shared.read { $0.media("screenshots").count }
        print("istantanee riconosciute: \(shots)")
        let source = PhotoSource(videos: true)
        XCTAssertEqual(source.ids.count, n)
        let a = try await source.asset(source.ids[0])
        XCTAssertGreaterThan(try XCTUnwrap(a).size, 0)
    }

    // MARK: modifiche

    /// Metà sinistra rossa, metà destra blu, 200×100.
    private func sample() -> CIImage {
        CIImage(color: CIColor(red: 0.8, green: 0.1, blue: 0.1)).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))
            .composited(over: CIImage(color: CIColor(red: 0.1, green: 0.1, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 100)))
    }

    private func pixel(_ i: CIImage, _ x: Double, _ y: Double) throws -> [Int] {
        let cg = try XCTUnwrap(Renderer.context.createCGImage(i, from: i.extent)), w = cg.width, h = cg.height
        let p = Renderer.pixels(cg, w, h), o = (Int(y * Double(h - 1)) * w + Int(x * Double(w - 1))) * 4
        return p[o..<(o + 3)].map { Int($0) }
    }

    func testRecipes() throws {
        let s = sample()
        XCTAssertEqual(Renderer.apply(Recipe(), s).extent.size, CGSize(width: 200, height: 100))
        var r = Recipe()
        r.turn(90)
        let turned = Renderer.apply(r, s)
        XCTAssertEqual(turned.extent.size, CGSize(width: 100, height: 200))
        // girata in senso orario la metà sinistra finisce in alto
        XCTAssertGreaterThan(try pixel(turned, 0.5, 0.2)[0], 150)
        XCTAssertGreaterThan(try pixel(turned, 0.5, 0.8)[2], 150)
        r = Recipe(); r.mirror()
        XCTAssertGreaterThan(try pixel(Renderer.apply(r, s), 0.2, 0.5)[2], 150)
        r = Recipe(); r.crop = [0.5, 0, 0.5, 1]
        let cut = Renderer.apply(r, s)
        XCTAssertEqual(cut.extent.size, CGSize(width: 100, height: 100))
        XCTAssertGreaterThan(try pixel(cut, 0.5, 0.5)[2], 150)
        r = Recipe(); r.adjust["exposure"] = 0.6
        XCTAssertGreaterThan(try pixel(Renderer.apply(r, s), 0.2, 0.5)[0], try pixel(s, 0.2, 0.5)[0])
        r = Recipe(); r.filter = "mono"
        let g = try pixel(Renderer.apply(r, s), 0.2, 0.5)
        XCTAssertLessThan(g.max()! - g.min()!, 12)
        // tutti i filtri e tutte le regolazioni danno un'immagine valida
        for f in Edit.filters { r = Recipe(); r.filter = f.key.isEmpty ? nil : f.key; XCTAssertNotNil(Renderer.image(Renderer.apply(r, s)), f.key) }
        for a in Edit.adjustments { r = Recipe(); r.adjust[a.key] = 0.5; XCTAssertEqual(Renderer.apply(r, s).extent.size, s.extent.size, a.key); XCTAssertNotNil(Renderer.image(Renderer.apply(r, s))) }
    }

    func testExportKeepsMetadata() throws {
        let cg = try XCTUnwrap(Renderer.context.createCGImage(sample(), from: sample().extent)), file = tmp.appendingPathComponent("foto.jpg")
        let d = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(d, cg, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:07:12 10:30:00"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(d))
        var r = Recipe(); r.crop = [0, 0, 0.5, 1]
        let out = try Renderer.export(file, r.json, name: "foto.jpg")
        let p = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil) as? [CFString: Any])
        XCTAssertEqual(p[kCGImagePropertyPixelWidth] as? Int, 100)
        XCTAssertEqual((p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String, "2024:07:12 10:30:00")
    }
}
