import AVFoundation
import CoreImage
import Foundation
import ImageIO
import PhotoEngine
import Photos
import UIKit

/// Dove sta davvero un elemento: libreria Foto, cartella scelta con File, cloud.
enum Location {
    case device(String), file(URL, scope: URL?), cloud(String)
}

/// Cartelle scelte con File: l'accesso si conserva con un segnalibro.
enum Folders {
    private static func key(_ id: Int64) -> String { "bookmark.\(id)" }
    private static var open: [Int64: URL] = [:]
    private static let lock = NSLock()

    static func save(_ url: URL, for id: Int64) throws { UserDefaults.standard.set(try url.bookmarkData(), forKey: key(id)); lock.lock(); open[id] = nil; lock.unlock() }

    static func forget(_ id: Int64) {
        lock.lock(); defer { lock.unlock() }
        open[id]?.stopAccessingSecurityScopedResource()
        open[id] = nil
        UserDefaults.standard.removeObject(forKey: key(id))
    }

    /// Cartella di una sorgente, con l'accesso già aperto (resta aperto finché l'app vive).
    static func url(_ id: Int64) -> URL? {
        lock.lock(); defer { lock.unlock() }
        if let u = open[id] { return u }
        guard let d = UserDefaults.standard.data(forKey: key(id)) else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale) else { return nil }
        _ = u.startAccessingSecurityScopedResource()
        if stale, let n = try? u.bookmarkData() { UserDefaults.standard.set(n, forKey: key(id)) }
        open[id] = u
        return u
    }
}

enum Files {
    static func location(_ i: Item) -> Location? { location(path: i.path, source: i.sourceId, relpath: i.relpath) }

    static func location(path: String, source: Int64, relpath: String) -> Location? {
        if path.hasPrefix("ph://") { return .device(String(path.dropFirst(5))) }
        if path.hasPrefix("file://") { return Folders.url(source).map { .file($0.appendingPathComponent(relpath), scope: $0) } }
        guard let s = AppModel.shared.lib.source(source) else { return nil }
        return .cloud(Remote.join(s.path, relpath))
    }

    static func asset(_ id: String) -> PHAsset? { PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject }

    /// La risorsa originale di una foto (non la versione modificata in Foto), e il video della Live Photo.
    static func resources(_ a: PHAsset) -> (main: PHAssetResource?, live: PHAssetResource?) {
        let all = PHAssetResource.assetResources(for: a)
        let main = all.first { $0.type == (a.mediaType == .video ? .video : .photo) } ?? all.first { $0.type == .fullSizePhoto || $0.type == .fullSizeVideo } ?? all.first
        return (main, all.first { $0.type == .pairedVideo })
    }

    static func size(_ r: PHAssetResource) -> Int64 {
        r.responds(to: NSSelectorFromString("fileSize")) ? (r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0 : 0
    }

    /// Scrive una risorsa di Foto in un file (scaricandola da iCloud se serve).
    static func export(_ r: PHAssetResource, to file: URL) async throws {
        let o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        try? FileManager.default.removeItem(at: file)
        try await PHAssetResourceManager.default().writeData(for: r, toFile: file, options: o)
    }

    /// I primi byte di una risorsa, solo se è già sul dispositivo (vuoto se è rimasta su iCloud). nil: lettura fallita, da ritentare.
    static func head(_ r: PHAssetResource, bytes: Int) async -> Data? {
        await withCheckedContinuation { c in
            let o = PHAssetResourceRequestOptions(), m = PHAssetResourceManager.default(), lock = NSLock()
            o.isNetworkAccessAllowed = false
            var data = Data(), done = false, id: PHAssetResourceDataRequestID?
            func finish(_ e: Error? = nil) {
                lock.lock(); let first = !done; done = true; let d = data; lock.unlock()
                guard first else { return }
                let away = (e as? PHPhotosError)?.code == .networkAccessRequired
                c.resume(returning: away ? Data() : e != nil || d.isEmpty ? nil : d)
            }
            id = m.requestData(for: r, options: o) { chunk in
                lock.lock(); if !done { data.append(chunk) }; let full = data.count >= bytes; lock.unlock()
                if full { finish(); if let id { m.cancelDataRequest(id) } }
            } completionHandler: { finish($0) }
        }
    }

    static func temporary(_ name: String) -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "-")
        return d.appendingPathComponent(safe.isEmpty ? "foto" : safe)
    }

    static func discard(_ u: URL) {
        let d = u.deletingLastPathComponent()
        if d.path.hasPrefix(FileManager.default.temporaryDirectory.path) { try? FileManager.default.removeItem(at: d) }
    }

    /// Copia locale dell'originale (temporanea, tranne gli originali dei cloud che restano nella cache).
    static func original(_ i: Item) async throws -> URL {
        switch location(i) {
        case .device(let id):
            guard let a = asset(id), let r = resources(a).main else { throw CloudError(raw: "La foto non è più nella libreria.") }
            let u = temporary(r.originalFilename)
            try await export(r, to: u)
            return u
        case .file(let u, _):
            let t = temporary(i.name)
            try FileManager.default.copyItem(at: u, to: t)
            return t
        case .cloud(let full): return try await OriginalCache.shared.file(i, full)
        case nil: throw CloudError(raw: "Il file non è raggiungibile.")
        }
    }

    /// Video da riprodurre: gli originali sui cloud si guardano in streaming.
    static func video(_ i: Item) async throws -> AVAsset {
        switch location(i) {
        case .device(let id):
            guard let a = asset(id) else { throw CloudError(raw: "Il video non è più nella libreria.") }
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .automatic
            return try await withCheckedThrowingContinuation { c in
                PHImageManager.default().requestAVAsset(forVideo: a, options: o) { v, _, info in
                    if let v { c.resume(returning: v) } else { c.resume(throwing: info?[PHImageErrorKey] as? Error ?? CloudError(raw: "Il video non è disponibile.")) }
                }
            }
        case .file(let u, _): return AVURLAsset(url: u)
        case .cloud(let full): return AVURLAsset(url: try await Cloud.run { try Cloud.url(full) })
        case nil: throw CloudError(raw: "Il file non è raggiungibile.")
        }
    }

    /// Video della Live Photo di un file (cartelle e cloud).
    static func liveVideo(_ i: Item) async -> AVAsset? {
        guard let p = i.liveVideo, let v = await AppModel.shared.read({ $0.item(path: p) }) else { return nil }
        return try? await video(v)
    }
}

/// Originali scaricati dai cloud: restano finché c'è posto (500 MB), i meno usati si tolgono per primi.
actor OriginalCache {
    static let shared = OriginalCache()
    private let dir: URL
    private let limit = 500 * 1024 * 1024
    private var running: [String: Task<URL, Error>] = [:]

    init() {
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("originali", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func file(_ i: Item, _ full: String) async throws -> URL {
        let folder = dir.appendingPathComponent("\(i.id)-\(Int(i.mtime ?? 0))", isDirectory: true), u = folder.appendingPathComponent(i.name)
        if FileManager.default.fileExists(atPath: u.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
            return u
        }
        if let t = running[u.path] { return try await t.value }
        let t = Task { () throws -> URL in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do { try await Cloud.download(full, to: u) } catch { try? FileManager.default.removeItem(at: folder); throw error }
            return u
        }
        running[u.path] = t
        defer { running[u.path] = nil }
        let r = try await t.value
        trim(keep: folder)
        return r
    }

    private func trim(keep: URL) {
        let fm = FileManager.default
        var all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))?.map { u -> (URL, Date, Int) in
            let size = (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey]))?.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) } ?? 0
            return (u, (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast, size)
        }.sorted { $0.1 < $1.1 } ?? []
        var total = all.reduce(0) { $0 + $1.2 }
        while total > limit, let first = all.first, first.0.lastPathComponent != keep.lastPathComponent { try? fm.removeItem(at: first.0); total -= first.2; all.removeFirst() }
    }

    func clear() { try? FileManager.default.removeItem(at: dir); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
}
