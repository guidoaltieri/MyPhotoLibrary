import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import PhotoEngine
import UIKit
import UniformTypeIdentifiers

/// Applica le ricette di modifica con Core Image: anteprime, miniature, esportazione e video.
enum Renderer {
    /// Si lavora sui valori sRGB, come nell'app per Android: la stessa ricetta dà lo stesso risultato.
    static let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedSRGB)!, .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false])
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    // MARK: ricetta

    /// Rotazione, riflessi e raddrizzamento, senza il ritaglio (l'editor lo mostra a parte).
    static func geometry(_ r: Recipe, _ image: CIImage) -> CIImage {
        var i = image
        switch r.rotate { case 90: i = i.oriented(.right); case 180: i = i.oriented(.down); case 270: i = i.oriented(.left); default: break }
        if r.flipH { i = i.oriented(.upMirrored) }
        if r.flipV { i = i.oriented(.downMirrored) }
        i = origin(i)
        if r.straighten != 0 {
            let e = i.extent, k = 1 / Edit.inscribedScale(e.width, e.height, r.straighten)
            i = i.clampedToExtent().transformed(by: CGAffineTransform(translationX: e.midX, y: e.midY).rotated(by: -r.straighten * .pi / 180).scaledBy(x: k, y: k)
                .translatedBy(x: -e.midX, y: -e.midY)).cropped(to: e)
        }
        return i
    }

    static func crop(_ r: Recipe, _ i: CIImage) -> CIImage {
        guard let c = r.crop else { return i }
        let e = i.extent
        // il ritaglio parte dall'alto, Core Image dal basso
        let rect = CGRect(x: e.minX + c[0] * e.width, y: e.minY + (1 - c[1] - c[3]) * e.height, width: c[2] * e.width, height: c[3] * e.height).integral.intersection(e)
        return rect.width < 1 || rect.height < 1 ? i : origin(i.cropped(to: rect))
    }

    static func color(_ r: Recipe, _ image: CIImage, cube n: Int = 64) -> CIImage {
        let a = r.combinedAdjust
        guard !a.isEmpty else { return image }
        var i = image
        let e = i.extent, long = max(e.width, e.height)
        func v(_ k: String) -> Double { a[k] ?? 0 }
        func blurred(_ radius: Double) -> CIImage { i.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: e) }
        func mix(_ top: CIImage, _ amount: Double) -> CIImage {
            let f = CIFilter.dissolveTransition()
            f.inputImage = i; f.targetImage = top; f.time = Float(min(1, amount))
            return f.outputImage?.cropped(to: e) ?? i
        }
        func unsharp(_ radius: Double, _ amount: Double) -> CIImage {
            let f = CIFilter.unsharpMask()
            f.inputImage = i.clampedToExtent(); f.radius = Float(radius); f.intensity = Float(amount)
            return f.outputImage?.cropped(to: e) ?? i
        }
        let unit = max(1, long / 1600)   // i dettagli hanno lo stesso aspetto a ogni risoluzione
        if v("sharpness") > 0 { i = unsharp(1.6 * unit, 1.8 * v("sharpness")) } else if v("sharpness") < 0 { i = mix(blurred(1.5 * unit), -v("sharpness")) }
        let wide = max(4, long / 60)
        if v("definition") > 0 { i = unsharp(wide, 0.6 * v("definition")) } else if v("definition") < 0 { i = mix(blurred(wide / 3), -v("definition") * 0.6) }
        if v("noise") > 0 {
            let f = CIFilter.median()
            f.inputImage = i.clampedToExtent()
            let m = (f.outputImage ?? i).applyingGaussianBlur(sigma: 0.8 * unit).cropped(to: e)
            i = mix(m, v("noise"))
        }
        if let d = Edit.colorCube(a, size: n) {
            let f = CIFilter.colorCubeWithColorSpace()
            f.inputImage = i; f.cubeDimension = Float(n); f.cubeData = d; f.colorSpace = sRGB
            i = f.outputImage?.cropped(to: e) ?? i
        }
        if abs(v("vignette")) > 1e-3 { i = vignette(v("vignette"), e).composited(over: i).cropped(to: e) }
        return i
    }

    private static func vignette(_ amount: Double, _ e: CGRect) -> CIImage {
        let n = 256, white: UInt8 = amount < 0 ? 255 : 0
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for (k, m) in Edit.vignetteMask(amount, size: n).enumerated() {   // colore premoltiplicato per l'opacità
            let c = white == 0 ? 0 : m
            px[k * 4] = c; px[k * 4 + 1] = c; px[k * 4 + 2] = c; px[k * 4 + 3] = m
        }
        return CIImage(bitmapData: Data(px), bytesPerRow: n * 4, size: CGSize(width: n, height: n), format: .RGBA8, colorSpace: sRGB)
            .clampedToExtent().transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY).scaledBy(x: e.width / Double(n), y: e.height / Double(n))).cropped(to: e)
    }

    private static func origin(_ i: CIImage) -> CIImage { i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)) }

    static func apply(_ r: Recipe, _ i: CIImage, cube: Int = 64) -> CIImage { color(r, crop(r, geometry(r, i)), cube: cube) }

    static func image(_ i: CIImage) -> UIImage? { context.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!).map { UIImage(cgImage: $0) } }

    static func apply(_ json: String?, to u: UIImage) -> UIImage {
        guard let json, let r = Recipe(json: json).cleaned, let c = ci(u) else { return u }
        return image(apply(r, c, cube: 32)) ?? u
    }

    static func ci(_ u: UIImage) -> CIImage? {
        guard let cg = u.cgImage else { return u.ciImage }
        let o: [UIImage.Orientation: CGImagePropertyOrientation] = [.up: .up, .down: .down, .left: .left, .right: .right, .upMirrored: .upMirrored, .downMirrored: .downMirrored, .leftMirrored: .leftMirrored, .rightMirrored: .rightMirrored]
        return origin(CIImage(cgImage: cg).oriented(o[u.imageOrientation] ?? .up))
    }

    // MARK: pixel

    /// Pixel RGBA ridotti a w×h.
    static func pixels(_ cg: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { p in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return px
    }

    static func dhash(_ u: UIImage) -> Int64? {
        guard let cg = ci(u).flatMap({ context.createCGImage($0, from: $0.extent) }) else { return nil }
        let p = pixels(cg, 9, 8)
        var gray: [UInt8] = []
        for n in 0..<72 {
            let k: Int = n * 4
            let r: Int = 299 * Int(p[k])
            let g: Int = 587 * Int(p[k + 1])
            let b: Int = 114 * Int(p[k + 2])
            gray.append(UInt8((r + g + b) / 1000))
        }
        return Edit.dhash(gray9x8: gray)
    }

    /// Miniatura di un file immagine, già raddrizzata.
    static func downsample(_ s: CGImageSource?, _ side: CGFloat) -> UIImage? {
        guard let s else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }

    static func downsample(_ u: URL, _ side: CGFloat) -> UIImage? { downsample(CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), side) }

    // MARK: esportazione

    /// Applica le modifiche a un file e scrive un JPEG con gli stessi metadati.
    static func export(_ file: URL, _ json: String, name: String) throws -> URL {
        guard let r = Recipe(json: json).cleaned, let src = CGImageSourceCreateWithURL(file as CFURL, nil), let img = CIImage(contentsOf: file, options: [.applyOrientationProperty: true]) else { return file }
        let out = Files.temporary(name)
        guard let cg = context.createCGImage(apply(r, img), from: apply(r, img).extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!),
              let dst = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CloudError(raw: "Impossibile applicare le modifiche.") }
        var p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        p[kCGImagePropertyOrientation] = 1
        p[kCGImageDestinationLossyCompressionQuality] = 0.93
        for k in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyColorModel, kCGImagePropertyProfileName] { p[k] = nil }
        if var t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { t[kCGImagePropertyTIFFOrientation] = 1; p[kCGImagePropertyTIFFDictionary] = t }
        if var e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] { e[kCGImagePropertyExifPixelXDimension] = cg.width; e[kCGImagePropertyExifPixelYDimension] = cg.height; p[kCGImagePropertyExifDictionary] = e }
        CGImageDestinationAddImage(dst, cg, p as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw CloudError(raw: "Impossibile salvare la foto modificata.") }
        return out
    }

    /// Le modifiche applicate a un video mentre si guarda o si esporta.
    static func composition(_ r: Recipe, _ asset: AVAsset) async -> AVVideoComposition? {
        var only = r; only.trim = nil; only.mute = false
        guard let r = only.cleaned, let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, t) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(t), frame = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: abs(shown.width), height: abs(shown.height)))
        let out = crop(r, geometry(r, frame)).extent
        let c = try? await AVMutableVideoComposition.videoComposition(with: asset, applyingCIFiltersWithHandler: { q in q.finish(with: apply(r, q.sourceImage, cube: 32), context: context) })
        // i codec vogliono dimensioni pari
        c?.renderSize = CGSize(width: max(2, floor(out.width / 2) * 2), height: max(2, floor(out.height / 2) * 2))
        return c
    }

    static func exportVideo(_ asset: AVAsset, _ json: String, name: String) async throws -> URL {
        let r = Recipe(json: json), out = Files.temporary(name)
        guard let s = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CloudError(raw: "Impossibile esportare il video.") }
        if let t = r.trim { s.timeRange = CMTimeRange(start: CMTime(seconds: t[0], preferredTimescale: 600), end: CMTime(seconds: t[1], preferredTimescale: 600)) }
        s.videoComposition = await composition(r, asset)
        if r.mute {
            let mix = AVMutableAudioMix()
            mix.inputParameters = ((try? await asset.loadTracks(withMediaType: .audio)) ?? []).map { t in let p = AVMutableAudioMixInputParameters(track: t); p.setVolume(0, at: .zero); return p }
            s.audioMix = mix
        }
        s.outputURL = out
        s.outputFileType = .mov
        await s.export()
        if let e = s.error { throw e }
        return out
    }
}
