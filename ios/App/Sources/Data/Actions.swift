import PhotoEngine
import Photos
import SwiftUI
import UIKit

struct ShareRequest: Identifiable { let id = UUID(); let files: [URL] }

/// Azioni sulle foto che escono dalla fototeca: preferiti, eliminazione, condivisione, importazione.
extension AppModel {
    private func assets(_ items: [Item]) -> [PHAsset] {
        let ids = items.filter { $0.path.hasPrefix("ph://") }.map { String($0.path.dropFirst(5)) }
        guard !ids.isEmpty else { return [] }
        var out: [PHAsset] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in out.append(a) }
        return out
    }

    /// Il preferito vale anche nell'app Foto.
    func toggleFavorite(_ ids: [Int64]) {
        Task {
            let on = await read { $0.toggleFavorite(ids) }
            changed(now: true)
            let list = assets(await read { $0.items(ids) })
            if !list.isEmpty { try? await PHPhotoLibrary.shared().performChanges { for a in list { PHAssetChangeRequest(for: a).isFavorite = on } } }
        }
    }

    func hide(_ ids: [Int64], _ on: Bool = true) {
        write { $0.setHidden(ids, on) }
        say(on ? (ids.count == 1 ? "Nascosta: la trovi in Raccolte › Nascosti" : "Nascoste: le trovi in Raccolte › Nascosti") : "Di nuovo nella libreria")
    }

    func trash(_ ids: [Int64]) {
        write { $0.delete(ids) }
        say("\(Fmt.count(ids.count, "elemento spostato", "elementi spostati")) in «Eliminati di recente»")
    }

    func restore(_ ids: [Int64]) { write { $0.restore(ids) } }

    /// Elimina davvero i file. Per la libreria Foto la conferma è quella di iOS.
    func purge(_ ids: [Int64]) {
        Task {
            var all = await read { $0.items(ids) }
            let live = all.compactMap(\.liveVideo)
            all += await read { l in live.compactMap { l.item(path: $0) } }
            var done: [Int64] = [], failed: String?
            let device = all.filter { $0.path.hasPrefix("ph://") }, list = assets(device)
            if list.isEmpty { done += device.map(\.id) } else {
                do { try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(list as NSArray) }; done += device.map(\.id) }
                catch { failed = (error as? PHPhotosError)?.code == .userCancelled ? nil : error.localizedDescription }
            }
            let others = all.filter { !$0.path.hasPrefix("ph://") }
            for i in others {
                do {
                    switch Files.location(i) {
                    case .file(let u, _): if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
                    case .cloud(let full): let (fs, p) = Remote.split(full); try await Cloud.run { try Cloud.delete(fs, p) }
                    default: throw CloudError(raw: "Il file non è raggiungibile.")
                    }
                    done.append(i.id)
                } catch { failed = error.localizedDescription }
            }
            let gone = done
            await read { $0.forget(gone); $0.hideCopies() }
            changed(now: true)
            if let failed { say("Non eliminati: \(failed)") }
        }
    }

    // MARK: condivisione

    /// File da condividere o salvare: con le modifiche applicate, oppure gli originali.
    func export(_ items: [Item], original: Bool) async throws -> [URL] {
        var out: [URL] = []
        for (n, i) in items.enumerated() {
            if items.count > 1 || i.path.hasPrefix("cloud") { task = TaskStatus(label: "Preparazione", done: n, total: items.count) }
            let edited = !original && i.edits != nil
            if edited, let json = i.edits {
                let name = stem(i.name.isEmpty ? "foto" : i.name) + (i.isVideo ? ".mov" : ".jpg")
                if i.isVideo { out.append(try await Renderer.exportVideo(try await Files.video(i), json, name: name)) } else {
                    let f = try await Files.original(i)
                    out.append(try await Task.detached { try Renderer.export(f, json, name: name) }.value)
                }
            } else { out.append(try await Files.original(i)) }
        }
        task = nil
        return out
    }

    func share(_ ids: [Int64], original: Bool = false) {
        Task {
            do { share = ShareRequest(files: try await export(await read { $0.items(ids) }, original: original)) } catch { task = nil; say(error.localizedDescription) }
        }
    }

    /// Salva una copia nella libreria Foto (con le modifiche).
    func saveToPhotos(_ ids: [Int64]) {
        Task {
            do {
                let items = await read { $0.items(ids) }, files = try await export(items, original: false)
                try await PHPhotoLibrary.shared().performChanges {
                    for (i, f) in zip(items, files) {
                        let r = PHAssetCreationRequest.forAsset()
                        r.addResource(with: i.isVideo ? .video : .photo, fileURL: f, options: nil)
                        r.creationDate = Date(timeIntervalSince1970: i.taken)
                        if let la = i.lat, let lo = i.lon { r.location = CLLocation(latitude: la, longitude: lo) }
                    }
                }
                say(ids.count == 1 ? "Salvata nella libreria Foto" : "\(ids.count) elementi salvati nella libreria Foto")
            } catch { task = nil; say(error.localizedDescription) }
        }
    }

    // MARK: importazione

    enum ImportDestination: Hashable { case photos, source(Int64) }

    /// Importa file (o cartelle intere) scelti con File. I file già presenti si saltano.
    func importFiles(_ urls: [URL], to dest: ImportDestination, layout: String, useExisting: Bool) async -> String {
        let id = await read { $0.newImport(urls.count == 1 ? urls[0].lastPathComponent : "File") }
        var files: [(URL, URL)] = []   // (file, elemento scelto che ne dà l'accesso)
        for u in urls {
            _ = u.startAccessingSecurityScopedResource()
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                while let f = e?.nextObject() as? URL { if MediaInfo.isMedia(f.lastPathComponent) { files.append((f, u)) } }
            } else if MediaInfo.isMedia(u.lastPathComponent) { files.append((u, u)) }
        }
        defer { urls.forEach { $0.stopAccessingSecurityScopedResource() }; task = nil }
        guard !files.isEmpty else { return "Nessuna foto e nessun video tra i file scelti." }
        var done = 0, skipped = 0, errors: [String] = []
        var planner: Planner?, target: WritableTarget?, source: Source?
        if case .source(let sid) = dest, let s = await read({ $0.source(sid) }) {
            source = s
            target = s.kind == "cloud" ? CloudTarget(s.path) : Folders.url(sid).map(FolderTarget.init)
            guard let t = target else { return "La cartella di destinazione non è accessibile." }
            planner = Planner(t, layout: layout, useExisting: useExisting)
        }
        let present = await read { l in Set(l.db.query("SELECT name, filesize FROM media WHERE deleted IS NULL AND filesize > 0").map { "\($0.str("name") ?? "")|\($0.int64("filesize") ?? 0)" }) }
        for (n, f) in files.enumerated() {
            task = TaskStatus(label: "Importazione", done: n, total: files.count)
            let (u, name) = (f.0, f.0.lastPathComponent)
            do {
                let v = try u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), size = Int64(v.fileSize ?? 0)
                let m = await Scanner.fileMeta(u, name, size: size, mtime: v.contentModificationDate?.timeIntervalSince1970 ?? Fmt.now())
                let taken = m.taken ?? Fmt.now()
                if let planner, let target, let source {
                    let (rel, exists) = try await Cloud.run { try planner.destination(name, size: size, taken: Fmt.dt(taken)) }
                    if exists { skipped += 1; continue }
                    do { try await Cloud.run { try target.putFile(u, rel) } } catch { planner.release(rel); throw error }
                    let path = "\(source.kind == "cloud" ? "cloud" : "file")://\(source.id)/\(rel)", token = String(format: "icloud-%.0f", Fmt.now())
                    await read { $0.upsert(source: source.id, path: path, name: basename(rel), relpath: rel, m, token: token, importId: id) }
                } else {
                    if present.contains("\(name)|\(size)") { skipped += 1; continue }
                    var local: String?
                    try await PHPhotoLibrary.shared().performChanges {
                        let r = PHAssetCreationRequest.forAsset()
                        r.addResource(with: m.kind == "video" ? .video : .photo, fileURL: u, options: nil)
                        r.creationDate = Date(timeIntervalSince1970: taken)
                        if let la = m.lat, let lo = m.lon { r.location = CLLocation(latitude: la, longitude: lo) }
                        local = r.placeholderForCreatedAsset?.localIdentifier
                    }
                    if let local {
                        await read { l in
                            let sid = l.sources().first { $0.kind == "device" }?.id ?? l.addSource(kind: "device", name: "Foto", path: "")
                            l.upsert(source: sid, path: "ph://\(local)", name: name, relpath: name, m, token: "", importId: id)
                        }
                    }
                }
                done += 1
                changed()
            } catch { if errors.count < 5 { errors.append("\(name): \((error as? DestinationError)?.description ?? error.localizedDescription)") } }
        }
        changed(now: true)
        Task { await Scanner.shared.scanDevice() }
        var s = Fmt.count(done, "elemento importato", "elementi importati")
        if skipped > 0 { s += ", \(Fmt.count(skipped, "già presente", "già presenti"))" }
        if !errors.isEmpty { s += ".\nErrori: " + errors.joined(separator: "\n") }
        return s
    }
}
