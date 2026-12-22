import Foundation
import PhotoEngine
import Photos

/// Una cartella in cui scrivere: di un cloud o scelta con File.
protocol WritableTarget: ImportTarget {
    var root: String { get }
    func putFile(_ file: URL, _ rel: String) throws
}

final class CloudTarget: WritableTarget {
    let root: String
    init(_ root: String) { self.root = root }

    func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) {
        do {
            let all = try Cloud.list(root, rel)
            return (all.filter(\.isDir).map(\.name), Dictionary(all.filter { !$0.isDir }.map { ($0.name, $0.size) }) { a, _ in a })
        } catch let e as CloudError {
            // una cartella che non esiste ancora è vuota
            if e.raw.contains("directory not found") { return ([], [:]) }
            throw DestinationError(e.localizedDescription)
        }
    }

    func putFile(_ file: URL, _ rel: String) throws {
        do { try Cloud.upload(file, to: root, rel) } catch let e as CloudError {
            let r = e.raw.lowercased()
            if ["quota", "insufficient storage", "no space", "507", "invalid_grant", "401"].contains(where: r.contains) { throw DestinationError(e.localizedDescription) }
            throw e
        }
    }
}

final class FolderTarget: WritableTarget {
    let root: String
    private let url: URL
    init(_ url: URL) { self.url = url; root = url.path }

    func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) {
        let d = rel.isEmpty ? url : url.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: d.path) else { return ([], [:]) }
        var dirs: [String] = [], files: [String: Int64] = [:]
        for u in try FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey]) {
            let v = try u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if v.isDirectory == true { dirs.append(u.lastPathComponent) } else { files[u.lastPathComponent] = Int64(v.fileSize ?? 0) }
        }
        return (dirs, files)
    }

    func putFile(_ file: URL, _ rel: String) throws {
        let to = url.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: to)
    }
}

/// Le foto della libreria, dalla più recente, lette una alla volta.
final class PhotoSource: CopySource {
    let ids: [String]

    init(videos: Bool) {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if !videos { o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue) }
        var out: [String] = []
        PHAsset.fetchAssets(with: o).enumerateObjects { a, _, _ in if a.mediaType == .image || a.mediaType == .video { out.append(a.localIdentifier) } }
        ids = out
    }

    func asset(_ id: String) async throws -> CopyAsset? {
        guard let a = Files.asset(id) else { return nil }
        let (main, live) = Files.resources(a)
        guard let main else { return nil }
        return CopyAsset(id: id, filename: main.originalFilename, size: Files.size(main), taken: (a.creationDate ?? a.modificationDate ?? Date()).timeIntervalSince1970,
                         live: live.map { .init(filename: $0.originalFilename, size: Files.size($0)) })
    }
}

/// Scarica l'originale (da iCloud, se serve) in un file temporaneo e lo carica nella destinazione.
final class PhotoDestination: CopyDestination {
    private let target: WritableTarget
    init(_ t: WritableTarget) { target = t }
    func list(_ rel: String) throws -> (dirs: [String], files: [String: Int64]) { try target.list(rel) }

    func put(_ rel: String, _ asset: CopyAsset, live: Bool) async throws {
        guard let a = Files.asset(asset.id) else { throw CloudError(raw: "La foto non è più nella libreria.") }
        let r = Files.resources(a)
        guard let res = live ? r.live : r.main else { throw CloudError(raw: "L'originale non è disponibile.") }
        let tmp = Files.temporary(basename(rel))
        defer { Files.discard(tmp) }
        try await Files.export(res, to: tmp)
        // la data del file è quella dello scatto
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: asset.taken), .creationDate: Date(timeIntervalSince1970: asset.taken)], ofItemAtPath: tmp.path)
        try await Cloud.run { [target] in try target.putFile(tmp, rel) }
    }
}
