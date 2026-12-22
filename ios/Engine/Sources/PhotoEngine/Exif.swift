import Foundation

/// Lettura dell'EXIF dai primi KB di un file (JPEG, HEIC, TIFF/DNG…), senza scaricarlo tutto: serve per le
/// foto sui cloud e per gli originali della libreria Foto. Cerca il blocco TIFF e ne legge IFD0, EXIF e GPS.
public enum Exif {
    /// Quanti byte iniziali bastano di solito.
    public static let headerSize = 256 * 1024

    private struct Reader {
        let d: [UInt8]
        let start: Int
        let little: Bool

        func u16(_ o: Int) -> Int? {
            let i = start + o
            guard o >= 0, i + 1 < d.count else { return nil }
            return little ? Int(d[i]) | Int(d[i + 1]) << 8 : Int(d[i]) << 8 | Int(d[i + 1])
        }
        func u32(_ o: Int) -> Int? {
            guard let a = u16(o), let b = u16(o + 2) else { return nil }
            return little ? a | b << 16 : a << 16 | b
        }

        enum Value { case text(String), numbers([Double]) }

        /// Voci di una directory: etichetta → valore.
        func ifd(_ off: Int) -> [Int: Value] {
            guard off > 0, let n = u16(off), n < 500 else { return [:] }
            var out: [Int: Value] = [:]
            for k in 0..<n {
                let e = off + 2 + k * 12
                guard let tag = u16(e), let type = u16(e + 2), let count = u32(e + 4), count > 0, count < 100_000 else { continue }
                let size = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1, 9: 4, 10: 8][type] ?? 0
                guard size > 0, let at = size * count <= 4 ? e + 8 : u32(e + 8), start + at + size * count <= d.count else { continue }
                if type == 2 || (type == 7 && tag != 0x9286) {
                    let bytes = d[(start + at)..<(start + at + count)].prefix { $0 != 0 }
                    out[tag] = .text(String(decoding: bytes, as: UTF8.self).trimmed)
                    continue
                }
                if type == 7 {   // UserComment: 8 byte di codifica, poi il testo
                    let bytes = d[(start + at)..<(start + at + count)].dropFirst(8).filter { $0 != 0 }
                    out[tag] = .text(String(decoding: bytes, as: UTF8.self).trimmed)
                    continue
                }
                let nums: [Double] = (0..<min(count, 16)).compactMap { i in
                    let p = at + i * size
                    switch type {
                    case 1: return Double(d[start + p])
                    case 3: return u16(p).map(Double.init)
                    case 4: return u32(p).map(Double.init)
                    case 9: return u32(p).map { Double(Int32(truncatingIfNeeded: $0)) }
                    default:
                        guard let a = u32(p), let b = u32(p + 4), b != 0 else { return nil }
                        return type == 10 ? Double(Int32(truncatingIfNeeded: a)) / Double(Int32(truncatingIfNeeded: b)) : Double(a) / Double(b)
                    }
                }
                if !nums.isEmpty { out[tag] = .numbers(nums) }
            }
            return out
        }
    }

    /// Inizio del blocco TIFF: dopo «Exif\0\0», oppure all'inizio del file (TIFF, DNG e altri RAW).
    private static func find(_ d: [UInt8]) -> Reader? {
        func reader(_ i: Int) -> Reader? {
            guard i + 8 <= d.count else { return nil }
            if d[i] == 0x49, d[i + 1] == 0x49, d[i + 2] == 0x2A || d[i + 2] == 0x55, d[i + 3] == 0 { return Reader(d: d, start: i, little: true) }
            if d[i] == 0x4D, d[i + 1] == 0x4D, d[i + 2] == 0, d[i + 3] == 0x2A { return Reader(d: d, start: i, little: false) }
            return nil
        }
        if let r = reader(0) { return r }
        guard d.count > 16 else { return nil }
        for i in 0..<(d.count - 14) where d[i] == 0x45 && d[i + 1] == 0x78 && d[i + 2] == 0x69 && d[i + 3] == 0x66 && d[i + 4] == 0 && d[i + 5] == 0 {
            if let r = reader(i + 6) { return r }
        }
        return nil
    }

    /// Dimensioni scritte nell'intestazione di un JPEG o di un PNG.
    static func imageSize(_ d: [UInt8]) -> (Int, Int)? {
        if d.count > 24, d[0] == 0x89, d[1] == 0x50 {
            let v = { (o: Int) in Int(d[o]) << 24 | Int(d[o + 1]) << 16 | Int(d[o + 2]) << 8 | Int(d[o + 3]) }
            return (v(16), v(20))
        }
        guard d.count > 4, d[0] == 0xFF, d[1] == 0xD8 else { return nil }
        var i = 2
        while i + 9 < d.count, d[i] == 0xFF {
            let m = d[i + 1]
            if (0xC0...0xCF).contains(m), m != 0xC4, m != 0xC8, m != 0xCC { return (Int(d[i + 7]) << 8 | Int(d[i + 8]), Int(d[i + 5]) << 8 | Int(d[i + 6])) }
            i += 2 + (Int(d[i + 2]) << 8 | Int(d[i + 3]))
        }
        return nil
    }

    static let exposurePrograms = ["Non definito", "Manuale", "Normale", "Priorità di apertura", "Priorità di tempi", "Creativo", "Azione", "Ritratto", "Paesaggio"]
    static let meterings = ["Sconosciuta", "Media", "Media ponderata al centro", "Spot", "Multi-spot", "Matrice", "Parziale"]

    /// Metadati di una foto dai suoi primi byte. nil se non c'è niente di leggibile.
    public static func read(_ data: Data, name: String, relPath: String = "") -> MediaMeta? {
        let d = [UInt8](data)
        var m = MediaMeta()
        if let (w, h) = imageSize(d) { m.width = w; m.height = h }
        guard let r = find(d), let first = r.u32(4) else {
            guard m.width != nil else { return nil }
            m.flags = MediaInfo.photoFlags(name: name, width: m.width ?? 0, height: m.height ?? 0, relPath: relPath)
            return m
        }
        let zero = r.ifd(first)
        func text(_ t: [Int: Reader.Value], _ k: Int) -> String? { if case .text(let s)? = t[k] { return s.nonEmpty }; return nil }
        func nums(_ t: [Int: Reader.Value], _ k: Int) -> [Double] { if case .numbers(let v)? = t[k] { return v }; return [] }
        func num(_ t: [Int: Reader.Value], _ k: Int) -> Double? { nums(t, k).first }
        let exif = num(zero, 0x8769).map { r.ifd(Int($0)) } ?? [:]
        let gps = num(zero, 0x8825).map { r.ifd(Int($0)) } ?? [:]

        m.model = text(zero, 0x0110)
        // «Canon» + «Canon EOS R6»: il modello basta
        let make = text(zero, 0x010F)
        if let make, let brand = make.lowercased().split(separator: " ").first, !(m.model ?? "").lowercased().hasPrefix(brand) { m.make = make }
        m.software = text(zero, 0x0131)
        m.caption = MediaInfo.cleanCaption(text(zero, 0x010E))
        m.orientation = num(zero, 0x0112).map { Int($0) }
        m.lens = text(exif, 0xA434)
        m.iso = num(exif, 0x8827).map { Int($0) }
        m.exposure = num(exif, 0x829A)
        m.fnumber = num(exif, 0x829D)
        m.focal = num(exif, 0x920A)
        m.focal35 = num(exif, 0xA405)
        m.flash = num(exif, 0x9209).map { Int($0) }
        if m.width == nil {
            m.width = (num(exif, 0xA002) ?? num(zero, 0x0100)).map { Int($0) }
            m.height = (num(exif, 0xA003) ?? num(zero, 0x0101)).map { Int($0) }
        }
        // orientamento 5-8: la foto è ruotata di 90°, contano le dimensioni come si vede
        if let o = m.orientation, (5...8).contains(o) { swap(&m.width, &m.height) }
        m.taken = MediaInfo.parseExifDate(text(exif, 0x9003)) ?? MediaInfo.parseExifDate(text(exif, 0x9004))
        m.modifyDate = MediaInfo.parseExifDate(text(zero, 0x0132))
        func angle(_ k: Int, _ ref: Int, _ negative: String) -> Double? {
            let v = nums(gps, k)
            guard v.count >= 2 else { return nil }
            let a = v[0] + v[1] / 60 + (v.count > 2 ? v[2] : 0) / 3600
            return text(gps, ref)?.uppercased() == negative ? -a : a
        }
        if let la = angle(2, 1, "S"), let lo = angle(4, 3, "W"), MediaInfo.validCoords(la, lo) {
            m.lat = la; m.lon = lo
            m.alt = num(gps, 6).map { num(gps, 5) == 1 ? -$0 : $0 }
        }
        m.flags = MediaInfo.photoFlags(name: name, lens: m.lens ?? "", comment: text(exif, 0x9286) ?? "", width: m.width ?? 0, height: m.height ?? 0, relPath: relPath)

        var e: [String: String] = [:]
        e["Produttore"] = make
        e["Modello"] = m.model
        e["Obiettivo"] = m.lens
        e["Software"] = m.software
        e["Data originale"] = text(exif, 0x9003)
        e["Fuso orario"] = text(exif, 0x9011)
        e["Data di modifica"] = text(zero, 0x0132)
        e["Autore"] = text(zero, 0x013B)
        e["Copyright"] = text(zero, 0x8298)
        e["Tempo di esposizione"] = Fmt.exposure(m.exposure).nonEmpty
        e["Apertura"] = Fmt.aperture(m.fnumber).nonEmpty
        e["ISO"] = m.iso.map(String.init)
        e["Lunghezza focale"] = Fmt.focal(m.focal).nonEmpty
        e["Lunghezza focale (35 mm)"] = Fmt.focal(m.focal35).nonEmpty
        e["Compensazione esposizione"] = num(exif, 0x9204).map { "\(Fmt.f($0, 1)) EV" }
        e["Programma"] = num(exif, 0x8822).flatMap { exposurePrograms.indices.contains(Int($0)) ? exposurePrograms[Int($0)] : nil }
        e["Misurazione"] = num(exif, 0x9207).flatMap { meterings.indices.contains(Int($0)) ? meterings[Int($0)] : nil }
        e["Bilanciamento del bianco"] = num(exif, 0xA403).map { $0 == 0 ? "Automatico" : "Manuale" }
        e["Flash"] = m.flash.map { $0 & 1 == 1 ? "Scattato" : "Non scattato" }
        e["Altitudine"] = m.alt.map { "\(Fmt.f($0, 0)) m" }
        m.exif = e
        return m
    }
}
