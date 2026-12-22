import AVFoundation
import PhotoEngine
import Photos
import UIKit

/// Miniature e immagini a schermo intero di ogni sorgente, con le modifiche già applicate.
/// In memoria restano le ultime; quelle di cartelle e cloud si conservano anche su disco.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    enum Size: CGFloat { case tiny = 160, small = 360, medium = 900
        static func fitting(_ px: CGFloat) -> Size { px <= 180 ? .tiny : px <= 420 ? .small : .medium } }

    final class Request {
        fileprivate var ph: PHImageRequestID?
        fileprivate var task: Task<Void, Never>?
        fileprivate(set) var cancelled = false
        func cancel() { cancelled = true; if let ph { PHImageManager.default().cancelImageRequest(ph) }; task?.cancel() }
    }

    private let memory = NSCache<NSString, UIImage>()
    private let assets = NSCache<NSString, PHAsset>()
    private let manager = PHCachingImageManager()
    private let dir: URL
    private let gate = Gate(4)
    private let editing = DispatchQueue(label: "modifiche", qos: .userInitiated)

    private init() {
        memory.totalCostLimit = 180 * 1024 * 1024
        assets.countLimit = 5000
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("miniature", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func key(_ i: Item, _ s: Size) -> NSString { "\(i.id)/\(Int(i.mtime ?? 0))/\(Int(s.rawValue))/\(i.edits?.hashValue ?? 0)" as NSString }

    func cached(_ i: Item, _ s: Size) -> UIImage? { memory.object(forKey: key(i, s)) }

    private func remember(_ u: UIImage, _ k: NSString) { memory.setObject(u, forKey: k, cost: Int(u.size.width * u.size.height * u.scale * u.scale * 4)) }

    func phAsset(_ id: String) -> PHAsset? {
        if let a = assets.object(forKey: id as NSString) { return a }
        guard let a = Files.asset(id) else { return nil }
        assets.setObject(a, forKey: id as NSString)
        return a
    }

    /// Le foto cambiate nella libreria si rileggono.
    func forgetAssets() { assets.removeAllObjects() }
    func clearMemory() { memory.removeAllObjects() }

    func clearDisk() {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    static func diskUsage() -> Int64 {
        let c = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return ["miniature", "originali"].reduce(0) { t, n in
            let e = FileManager.default.enumerator(at: c.appendingPathComponent(n), includingPropertiesForKeys: [.fileSizeKey])
            var s: Int64 = 0
            while let u = e?.nextObject() as? URL { s += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            return t + s
        }
    }

    /// Carica una miniatura; `deliver` può arrivare due volte (prima una versione veloce).
    @discardableResult
    func load(_ i: Item, _ s: Size, _ deliver: @escaping (UIImage?) -> Void) -> Request {
        let r = Request(), k = key(i, s)
        func done(_ u: UIImage?, final: Bool) {
            guard let u else { DispatchQueue.main.async { if !r.cancelled { deliver(nil) } }; return }
            guard i.edits != nil else {
                if final { remember(u, k) }
                if Thread.isMainThread { if !r.cancelled { deliver(u) } } else { DispatchQueue.main.async { if !r.cancelled { deliver(u) } } }
                return
            }
            if !final { return }
            editing.async { let e = Renderer.apply(i.edits, to: u); self.remember(e, k); DispatchQueue.main.async { if !r.cancelled { deliver(e) } } }
        }
        if i.path.hasPrefix("ph://") {
            guard let a = phAsset(String(i.path.dropFirst(5))) else { done(nil, final: true); return r }
            let o = PHImageRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .opportunistic
            o.resizeMode = .fast
            // aspectFill sul lato corto, così la miniatura quadrata è nitida
            r.ph = manager.requestImage(for: a, targetSize: CGSize(width: s.rawValue, height: s.rawValue), contentMode: .aspectFill, options: o) { u, info in
                if (info?[PHImageCancelledKey] as? Bool) == true { return }
                done(u, final: (info?[PHImageResultIsDegradedKey] as? Bool) != true)
            }
            return r
        }
        r.task = Task.detached(priority: .userInitiated) { [self] in
            let u = await fileThumb(i, s)
            if !Task.isCancelled { done(u, final: true) }
        }
        return r
    }

    func image(_ i: Item, _ s: Size) async -> UIImage? {
        if let u = cached(i, s) { return u }
        return await withCheckedContinuation { c in
            var last: UIImage?, resumed = false
            let isPhoto = i.path.hasPrefix("ph://")
            load(i, s) { u in
                last = u ?? last
                guard !resumed, u == nil || !isPhoto || self.cached(i, s) != nil else { return }
                resumed = true
                c.resume(returning: last)
            }
        }
    }

    // MARK: cartelle e cloud

    private func diskFile(_ i: Item, _ s: Size) -> URL { dir.appendingPathComponent("\(i.id)-\(Int(i.mtime ?? 0))-\(Int(s.rawValue)).jpg") }

    private func fileThumb(_ i: Item, _ s: Size) async -> UIImage? {
        let f = diskFile(i, s)
        if let u = UIImage(contentsOfFile: f.path) { return u.preparingForDisplay() ?? u }
        return await gate.run {
            if Task.isCancelled { return nil }
            guard let big = await self.produce(i, .medium) else { return nil }
            // un solo scaricamento per tutte le misure
            for size in [Size.small, .medium] {
                let side = size.rawValue * 1.4, scale = min(1, side / max(big.size.width, big.size.height))
                let u = scale < 1 ? big.preparingThumbnail(of: CGSize(width: big.size.width * scale, height: big.size.height * scale)) ?? big : big
                try? u.jpegData(compressionQuality: 0.82)?.write(to: self.diskFile(i, size))
            }
            if s == .tiny, let t = UIImage(contentsOfFile: self.diskFile(i, .small).path) { return t }
            return UIImage(contentsOfFile: f.path) ?? big
        }
    }

    private func produce(_ i: Item, _ s: Size) async -> UIImage? {
        let side = s.rawValue * 1.4
        if i.isVideo {
            guard let a = try? await Files.video(i) else { return nil }
            let g = AVAssetImageGenerator(asset: a)
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: side, height: side)
            return (try? await g.image(at: CMTime(seconds: min(1, (i.duration ?? 2) / 2), preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
        }
        switch Files.location(i) {
        case .file(let u, _): return Renderer.downsample(u, side)
        case .cloud(let full):
            guard let u = try? await OriginalCache.shared.file(i, full) else { return nil }
            return Renderer.downsample(u, side)
        default: return nil
        }
    }

    // MARK: schermo intero

    /// Immagine per il visore: `side` = lato lungo in pixel. `edited: false` per l'editor (parte dall'originale).
    func full(_ i: Item, side: CGFloat, edited: Bool = true) async -> UIImage? {
        var u: UIImage?
        switch Files.location(i) {
        case .device(let id):
            guard let a = phAsset(id) else { return nil }
            let o = PHImageRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .highQualityFormat
            o.resizeMode = .exact
            u = await withCheckedContinuation { c in
                var done = false
                PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: o) { u, _ in
                    if !done { done = true; c.resume(returning: u) }
                }
            }
        case .file(let f, _): u = await Task.detached { Renderer.downsample(f, side) }.value
        case .cloud(let full):
            guard let f = try? await OriginalCache.shared.file(i, full) else { return nil }
            u = await Task.detached { Renderer.downsample(f, side) }.value
        case nil: return nil
        }
        guard edited, i.edits != nil, let base = u else { return u }
        return await withCheckedContinuation { c in editing.async { c.resume(returning: Renderer.apply(i.edits, to: base)) } }
    }
}

/// Limita quante operazioni pesanti corrono insieme.
actor Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }
    private func enter() async { if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } } }
    // chi arriva per ultimo passa per primo: di solito è ciò che si sta guardando
    private func leave() { if let w = waiting.popLast() { w.resume() } else { free += 1 } }
    nonisolated func run<T>(_ f: () async -> T) async -> T { await enter(); let r = await f(); await leave(); return r }
}
