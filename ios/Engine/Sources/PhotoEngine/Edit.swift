import Foundation

/// Modifiche non distruttive: la foto originale non viene mai toccata. Una modifica è una *ricetta*
/// JSON salvata nel database e applicata al volo (anteprime, miniature, esportazione), compatibile con
/// quella dell'app Android e di ArchPhotos:
///
///     {"rotate": 90, "flip_h": false, "flip_v": false, "straighten": -2.5,
///      "crop": [x, y, w, h],                 // relativi (0..1), dopo rotazione e raddrizzamento
///      "adjust": {"exposure": 0.2, ...},     // valori da -1 a 1
///      "filter": "vivid", "filter_amount": 1.0,
///      "trim": [inizio, fine], "mute": false} // solo video
public struct Recipe: Equatable, Sendable {
    public var rotate = 0
    public var flipH = false
    public var flipV = false
    public var straighten = 0.0
    public var crop: [Double]?
    public var adjust: [String: Double] = [:]
    public var filter: String?
    public var filterAmount = 1.0
    public var trim: [Double]?
    public var mute = false

    public init() {}

    public init(json: String?) {
        guard let m = JSON.parse(json) as? [String: Any] else { return }
        func num(_ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
        func bool(_ k: String) -> Bool { (m[k] as? NSNumber)?.boolValue ?? false }
        func list(_ k: String, _ n: Int) -> [Double]? { (m[k] as? [NSNumber]).flatMap { $0.count == n ? $0.map(\.doubleValue) : nil } }
        rotate = Int(num("rotate") ?? 0)
        flipH = bool("flip_h"); flipV = bool("flip_v"); mute = bool("mute")
        straighten = num("straighten") ?? 0
        crop = list("crop", 4); trim = list("trim", 2)
        adjust = (m["adjust"] as? [String: NSNumber] ?? [:]).mapValues(\.doubleValue)
        filter = m["filter"] as? String
        filterAmount = num("filter_amount") ?? 1
    }

    public var json: String {
        var p: [String] = []
        if rotate != 0 { p.append("\"rotate\":\(rotate)") }
        if flipH { p.append("\"flip_h\":true") }
        if flipV { p.append("\"flip_v\":true") }
        if straighten != 0 { p.append("\"straighten\":\(straighten)") }
        if let crop { p.append("\"crop\":[\(crop.map { "\($0)" }.joined(separator: ","))]") }
        if !adjust.isEmpty { p.append("\"adjust\":{\(adjust.sorted { $0.key < $1.key }.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ","))}") }
        if let filter { p.append("\"filter\":\(JSON.string(filter))") }
        if filterAmount != 1 { p.append("\"filter_amount\":\(filterAmount)") }
        if let trim { p.append("\"trim\":[\(trim[0]),\(trim[1])]") }
        if mute { p.append("\"mute\":true") }
        return "{\(p.joined(separator: ","))}"
    }

    static func isFull(_ c: [Double]?) -> Bool { c.map { abs($0[0]) < 1e-4 && abs($0[1]) < 1e-4 && abs($0[2] - 1) < 1e-4 && abs($0[3] - 1) < 1e-4 } ?? true }

    /// Ricetta senza valori neutri; nil se non resta nessuna modifica.
    public var cleaned: Recipe? {
        var c = self
        c.adjust = adjust.filter { abs($0.value) > 1e-3 }.mapValues { ($0 * 1000).rounded() / 1000 }
        c.filter = filter?.nonEmpty
        if c.filter == nil { c.filterAmount = 1 }
        c.rotate = ((rotate % 360) + 360) % 360
        if abs(straighten) < 0.05 { c.straighten = 0 }
        if Self.isFull(crop) { c.crop = nil }
        return c == Recipe() ? nil : c
    }

    /// Ruota di 90° (o -90°): il riquadro di ritaglio segue la foto.
    public mutating func turn(_ degrees: Int) {
        rotate = (rotate + degrees + 360) % 360
        // la foto si rifletteva prima della rotazione: scambiando gli assi si scambiano anche i riflessi
        if let c = crop { crop = degrees == 90 ? [1 - c[1] - c[3], c[0], c[3], c[2]] : [c[1], 1 - c[0] - c[2], c[3], c[2]] }
        if flipH != flipV { swap(&flipH, &flipV) }
    }

    public mutating func mirror() {
        flipH.toggle()
        straighten = -straighten
        if let c = crop { crop = [1 - c[0] - c[2], c[1], c[2], c[3]] }
    }

    /// Regolazioni manuali + filtro (pesato per l'intensità).
    public var combinedAdjust: [String: Double] {
        var adj = adjust
        for (k, v) in Edit.filters.first(where: { $0.key == filter && !$0.key.isEmpty })?.adjust ?? [:] {
            adj[k] = min(1, max(-1, (adj[k] ?? 0) + v * filterAmount))
        }
        return adj.filter { abs($0.value) > 1e-3 }
    }

    /// Riassunto leggibile delle modifiche («Ritagliata, Vivido, Esposizione +0,20»).
    public var summary: String {
        var parts: [String] = []
        if crop != nil || straighten != 0 || rotate != 0 || flipH || flipV { parts.append("Ritagliata") }
        if let f = Edit.filters.first(where: { $0.key == filter && !$0.key.isEmpty }) { parts.append(f.label) }
        for a in Edit.adjustments { if let v = adjust[a.key] { parts.append("\(a.label) \(v < 0 ? "-" : "+")\(Fmt.f(abs(v), 2).replacingOccurrences(of: ".", with: ","))") } }
        if trim != nil { parts.append("Video tagliato") }
        if mute { parts.append("Senza audio") }
        return parts.joined(separator: ", ")
    }
}

public enum Edit {
    public struct Adjustment: Identifiable, Hashable, Sendable { public let key: String, label: String, group: String, symbol: String; public var id: String { key } }

    public static let adjustments = [
        Adjustment(key: "exposure", label: "Esposizione", group: "Luce", symbol: "plusminus.circle"),
        Adjustment(key: "brilliance", label: "Brillantezza", group: "Luce", symbol: "circle.lefthalf.filled"),
        Adjustment(key: "highlights", label: "Luci", group: "Luce", symbol: "sun.max"),
        Adjustment(key: "shadows", label: "Ombre", group: "Luce", symbol: "moon"),
        Adjustment(key: "contrast", label: "Contrasto", group: "Luce", symbol: "circle.righthalf.filled"),
        Adjustment(key: "brightness", label: "Luminosità", group: "Luce", symbol: "sun.min"),
        Adjustment(key: "blackpoint", label: "Punto di nero", group: "Luce", symbol: "circle.fill"),
        Adjustment(key: "saturation", label: "Saturazione", group: "Colore", symbol: "drop.fill"),
        Adjustment(key: "vibrance", label: "Vividezza", group: "Colore", symbol: "drop.halffull"),
        Adjustment(key: "warmth", label: "Calore", group: "Colore", symbol: "thermometer.medium"),
        Adjustment(key: "tint", label: "Tinta", group: "Colore", symbol: "paintpalette"),
        Adjustment(key: "bw", label: "Bianco e nero", group: "Bianco e nero", symbol: "circle.dotted"),
        Adjustment(key: "sharpness", label: "Nitidezza", group: "Dettagli", symbol: "triangle"),
        Adjustment(key: "definition", label: "Definizione", group: "Dettagli", symbol: "square.stack.3d.up"),
        Adjustment(key: "noise", label: "Riduzione rumore", group: "Dettagli", symbol: "circle.grid.3x3"),
        Adjustment(key: "vignette", label: "Vignettatura", group: "Vignettatura", symbol: "viewfinder.circle"),
    ]
    /// cursori da 0 a 1
    public static let positiveOnly: Set<String> = ["bw", "noise"]

    public struct Filter: Identifiable, Hashable, Sendable { public let key: String, label: String, adjust: [String: Double]; public var id: String { key } }

    public static let filters = [
        Filter(key: "", label: "Originale", adjust: [:]),
        Filter(key: "vivid", label: "Vivido", adjust: ["saturation": 0.35, "contrast": 0.15, "vibrance": 0.2]),
        Filter(key: "vivid_warm", label: "Vivido caldo", adjust: ["saturation": 0.3, "contrast": 0.15, "warmth": 0.35]),
        Filter(key: "vivid_cool", label: "Vivido freddo", adjust: ["saturation": 0.3, "contrast": 0.15, "warmth": -0.35]),
        Filter(key: "dramatic", label: "Drammatico", adjust: ["contrast": 0.4, "saturation": -0.25, "shadows": -0.2, "highlights": -0.3]),
        Filter(key: "dramatic_warm", label: "Drammatico caldo", adjust: ["contrast": 0.4, "saturation": -0.2, "shadows": -0.2, "warmth": 0.35]),
        Filter(key: "dramatic_cool", label: "Drammatico freddo", adjust: ["contrast": 0.4, "saturation": -0.2, "shadows": -0.2, "warmth": -0.35]),
        Filter(key: "mono", label: "Mono", adjust: ["bw": 1]),
        Filter(key: "silvertone", label: "Argento", adjust: ["bw": 1, "brightness": 0.15, "contrast": 0.1, "warmth": -0.05]),
        Filter(key: "noir", label: "Noir", adjust: ["bw": 1, "contrast": 0.6, "blackpoint": 0.3, "vignette": 0.3]),
    ]

    public struct Aspect: Hashable, Sendable { public let key: String, label: String, ratio: Double? }
    /// proporzioni del ritaglio (nil = libero, 0 = originale)
    public static let aspects = [Aspect(key: "free", label: "Libero", ratio: nil), Aspect(key: "original", label: "Originale", ratio: 0),
        Aspect(key: "square", label: "Quadrato", ratio: 1), Aspect(key: "16:9", label: "16:9", ratio: 16 / 9), Aspect(key: "4:3", label: "4:3", ratio: 4 / 3),
        Aspect(key: "3:2", label: "3:2", ratio: 3 / 2), Aspect(key: "9:16", label: "9:16", ratio: 9 / 16), Aspect(key: "3:4", label: "3:4", ratio: 3 / 4),
        Aspect(key: "2:3", label: "2:3", ratio: 2 / 3)]

    /// Ingrandimento necessario perché una foto raddrizzata non mostri angoli vuoti.
    public static func inscribedScale(_ w: Double, _ h: Double, _ degrees: Double) -> Double {
        let a = abs(degrees) * .pi / 180
        return a < 1e-6 ? 1 : 1 / (cos(a) + max(w, h) / min(w, h) * sin(a))
    }

    /// Ritaglio più grande con proporzioni `ratio` (in pixel) centrato nel ritaglio attuale; `w`×`h` = immagine.
    public static func fit(_ crop: [Double]?, ratio: Double, _ w: Double, _ h: Double) -> [Double] {
        let c = crop ?? [0, 0, 1, 1]
        let pw = c[2] * w, ph = c[3] * h
        let (nw, nh) = pw / ph > ratio ? (ph * ratio, ph) : (pw, pw / ratio)
        return [c[0] + (c[2] - nw / w) / 2, c[1] + (c[3] - nh / h) / 2, nw / w, nh / h]
    }

    public enum Handle: Sendable { case move, topLeft, topRight, bottomLeft, bottomRight }

    /// Riquadro dopo il trascinamento di una maniglia di (dx, dy), relativi all'immagine. Con `ratio` (in pixel,
    /// per un'immagine `w`×`h`) le proporzioni restano quelle e il riquadro non esce mai dalla foto.
    public static func drag(_ c: [Double], _ handle: Handle, dx: Double, dy: Double, ratio: Double?, _ w: Double, _ h: Double) -> [Double] {
        let minSide = 0.05
        if handle == .move { return [min(max(0, c[0] + dx), 1 - c[2]), min(max(0, c[1] + dy), 1 - c[3]), c[2], c[3]] }
        let left = handle == .topLeft || handle == .bottomLeft, top = handle == .topLeft || handle == .topRight
        // l'angolo opposto resta fermo
        let ax = left ? c[0] + c[2] : c[0], ay = top ? c[1] + c[3] : c[1]
        let roomX = left ? ax : 1 - ax, roomY = top ? ay : 1 - ay
        var nw = min(roomX, max(minSide, c[2] + (left ? -dx : dx))), nh = min(roomY, max(minSide, c[3] + (top ? -dy : dy)))
        if let ratio {
            let k = ratio * h / w   // larghezza relativa per unità di altezza relativa
            nw = min(max(nw, nh * k), roomX, roomY * k)
            nh = nw / k
        }
        return [left ? ax - nw : ax, top ? ay - nh : ay, nw, nh]
    }

    // MARK: colori

    static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    /// Regolazioni che dipendono solo dal colore del pixel: le stesse formule di ArchPhotos.
    struct Tone {
        let evMul, bp, shadows, highlights, brPow, contrast, k, warmth, tint, sat, vib, bw: Double

        init(_ a: [String: Double]) {
            func v(_ n: String) -> Double { a[n] ?? 0 }
            let brilliance = v("brilliance")
            shadows = v("shadows") + brilliance * 0.6
            highlights = v("highlights") - brilliance * 0.45
            contrast = v("contrast") + brilliance * 0.1
            evMul = pow(2, v("exposure") * 2)
            bp = v("blackpoint") * 0.12
            brPow = pow(2, -v("brightness") * 0.8)
            k = 1 + contrast * (contrast > 0 ? 0.9 : 0.7)
            warmth = v("warmth"); tint = v("tint"); sat = v("saturation"); vib = v("vibrance"); bw = v("bw")
        }

        func apply(_ r0: Double, _ g0: Double, _ b0: Double) -> (Double, Double, Double) {
            var r = r0 * evMul, g = g0 * evMul, b = b0 * evMul
            func each(_ f: (Double) -> Double) { r = f(r); g = f(g); b = f(b) }
            if bp > 0 { each { ($0 - bp) / (1 - bp) } } else if bp < 0 { each { $0 * (1 + bp) - bp } }
            if shadows != 0 || highlights != 0 {
                let l = min(1, max(0, r * 0.2126 + g * 0.7152 + b * 0.0722))
                if shadows != 0 {
                    let m = 1 - Edit.smoothstep(0, 0.55, l)
                    if shadows > 0 { let d = shadows * 0.35 * m * (1 - l); each { $0 + d } } else { let f = 1 + shadows * 0.5 * m; each { $0 * f } }
                }
                if highlights != 0 {
                    let d = highlights * 0.3 * Edit.smoothstep(0.45, 1, l) * (highlights < 0 ? l : 1 - l)
                    each { $0 + d }
                }
            }
            if brPow != 1 { each { pow(max(0, $0), brPow) } }
            if contrast != 0 { each { ($0 - 0.5) * k + 0.5 } }
            r *= 1 + warmth * 0.12; b *= 1 - warmth * 0.12
            g *= 1 - tint * 0.08
            if sat != 0 || vib != 0 || bw != 0 {
                let l = r * 0.2126 + g * 0.7152 + b * 0.0722
                var f = (1 + sat) * (1 - bw)
                if vib != 0 { f *= 1 + vib * (1 - min(1, max(0, max(r, g, b) - min(r, g, b)))) * 1.2 }
                each { l + ($0 - l) * f }
            }
            return (r, g, b)
        }
    }

    static let toneKeys: Set<String> = ["exposure", "brilliance", "highlights", "shadows", "contrast", "brightness", "blackpoint", "saturation", "vibrance", "warmth", "tint", "bw"]

    /// Tabella dei colori n×n×n (RGBA a 32 bit, il rosso varia più in fretta) per CIColorCube; nil se non serve.
    public static func colorCube(_ adjust: [String: Double], size n: Int) -> Data? {
        guard adjust.contains(where: { toneKeys.contains($0.key) && abs($0.value) > 1e-3 }) else { return nil }
        let t = Tone(adjust)
        var out = [Float](repeating: 1, count: n * n * n * 4)
        let s = Double(n - 1)
        out.withUnsafeMutableBufferPointer { p in
            var i = 0
            for b in 0..<n { for g in 0..<n { for r in 0..<n {
                let c = t.apply(Double(r) / s, Double(g) / s, Double(b) / s)
                p[i] = Float(min(1, max(0, c.0))); p[i + 1] = Float(min(1, max(0, c.1))); p[i + 2] = Float(min(1, max(0, c.2)))
                i += 4
            } } }
        }
        return out.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Maschera della vignettatura (n×n, 8 bit, da stirare sulla foto): opacità del nero (valori positivi) o
    /// del bianco (negativi) da sovrapporre.
    public static func vignetteMask(_ amount: Double, size n: Int = 256) -> [UInt8] {
        let c = Double(n) / 2, k = amount > 0 ? amount * 0.75 : -amount * 0.5
        return (0..<(n * n)).map { i in
            let x = (Double(i % n) + 0.5 - c) / c, y = (Double(i / n) + 0.5 - c) / c
            return UInt8((255 * k * smoothstep(0.35, 1, sqrt(x * x + y * y) / 2.0.squareRoot())).rounded())
        }
    }

    /// «Migliora»: regolazioni suggerite dall'istogramma di un'immagine RGBA a 8 bit.
    public static func autoEnhance(rgba: [UInt8]) -> [String: Double] {
        let n = rgba.count / 4
        guard n > 0 else { return [:] }
        var ls: [Double] = []
        ls.reserveCapacity(n)
        var satSum = 0.0, midR = 0.0, midB = 0.0, midN = 0.0
        for i in 0..<n {
            let r = Double(rgba[i * 4]) / 255, g = Double(rgba[i * 4 + 1]) / 255, b = Double(rgba[i * 4 + 2]) / 255
            let l = r * 0.2126 + g * 0.7152 + b * 0.0722
            ls.append(l)
            satSum += max(r, g, b) - min(r, g, b)
            if l > 0.25 && l < 0.8 { midR += r; midB += b; midN += 1 }
        }
        let sorted = ls.sorted()
        func pct(_ q: Double) -> Double {
            let pos = q / 100 * Double(n - 1), lo = Int(pos), hi = min(lo + 1, n - 1)
            return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
        }
        func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
        let p2 = pct(2), p50 = pct(50), p98 = pct(98), satNow = satSum / Double(n)
        var adj: [String: Double] = [:]
        if abs(p50 - 0.46) > 0.04 { adj["exposure"] = clamp(log2(0.46 / max(p50, 0.02)) / 2 * 0.8, -0.5, 0.5) }
        if p98 - p2 < 0.8 { adj["contrast"] = clamp((0.85 - (p98 - p2)) * 0.8, 0, 0.35) }
        if p2 > 0.06 { adj["blackpoint"] = clamp(p2 * 2.5, 0, 0.4) }
        let dark = Double(ls.filter { $0 < 0.15 }.count) / Double(n), bright = Double(ls.filter { $0 > 0.92 }.count) / Double(n)
        if dark > 0.15 { adj["shadows"] = clamp(dark * 0.9, 0, 0.45) }
        if bright > 0.05 { adj["highlights"] = -clamp(bright * 2.5, 0, 0.5) }
        if satNow < 0.25 { adj["vibrance"] = clamp((0.3 - satNow) * 1.2, 0, 0.3) }
        // dominante di colore: bilanciamento del bianco sui grigi medi
        if midN > 500, abs(midR - midB) / midN > 0.05 { adj["warmth"] = clamp(-(midR - midB) / midN * 1.5, -0.3, 0.3) }
        return adj.mapValues { ($0 * 1000).rounded() / 1000 }.filter { abs($0.value) > 0.01 }
    }

    /// Hash percettivo a 64 bit (difference hash) da un'immagine in scala di grigi 9×8.
    public static func dhash(gray9x8 g: [UInt8]) -> Int64 {
        var bits: UInt64 = 0
        for row in 0..<8 { for col in 0..<8 { bits = bits << 1 | (g[row * 9 + col] > g[row * 9 + col + 1] ? 1 : 0) } }
        return Int64(bitPattern: bits)
    }
}
