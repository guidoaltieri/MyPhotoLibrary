import Foundation

/// Riconoscimento dei file multimediali e interpretazione dei metadati:
/// estensioni, date nei nomi dei file, date EXIF, tipo di scatto (selfie, panoramica…).
public enum MediaInfo {
    static let photoExt: Set<String> = ["jpg", "jpeg", "jpe", "png", "heic", "heif", "hif", "avif", "webp", "tif", "tiff", "gif", "bmp", "jxl"]
    static let rawExt: Set<String> = ["dng", "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2", "orf", "rw2", "raf",
                                      "pef", "srw", "x3f", "3fr", "erf", "kdc", "mrw", "raw", "rwl", "iiq"]
    static let videoExt: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "webm", "3gp", "3g2", "mts", "m2ts", "wmv", "mpg", "mpeg", "ogv"]
    static let mime = ["jpg": "image/jpeg", "jpeg": "image/jpeg", "jpe": "image/jpeg", "png": "image/png",
        "heic": "image/heic", "heif": "image/heif", "hif": "image/heif", "avif": "image/avif",
        "webp": "image/webp", "tif": "image/tiff", "tiff": "image/tiff", "gif": "image/gif",
        "bmp": "image/bmp", "jxl": "image/jxl", "mov": "video/quicktime", "mp4": "video/mp4",
        "m4v": "video/x-m4v", "avi": "video/x-msvideo", "mkv": "video/x-matroska", "webm": "video/webm",
        "3gp": "video/3gpp", "mts": "video/mp2t", "m2ts": "video/mp2t", "wmv": "video/x-ms-wmv",
        "mpg": "video/mpeg", "mpeg": "video/mpeg", "ogv": "video/ogg", "dng": "image/x-adobe-dng"]

    public static func isMedia(_ name: String) -> Bool {
        guard !name.hasPrefix(".") else { return false }
        let e = fileExtension(name)
        return photoExt.contains(e) || rawExt.contains(e) || videoExt.contains(e)
    }
    public static func isVideo(_ name: String) -> Bool { videoExt.contains(fileExtension(name)) }
    public static func isRaw(_ name: String) -> Bool { rawExt.contains(fileExtension(name)) }
    public static func mimeType(_ name: String) -> String {
        let e = fileExtension(name)
        return mime[e] ?? (rawExt.contains(e) ? "image/x-raw" : "application/octet-stream")
    }

    // MARK: date

    private static let exifDate = Rx("(\\d{4})[:\\-](\\d{2})[:\\-](\\d{2})[ T](\\d{2}):(\\d{2}):(\\d{2})")
    private static let nameDates = [
        // IMG_20230712_153012, PXL_20230712_153012345, VID_20230712_153012, Screenshot_20230712-153012
        Rx("(?<!\\d)(20\\d{2}|19\\d{2})(\\d{2})(\\d{2})[_\\-T ]?(\\d{2})(\\d{2})(\\d{2})"),
        // 2023-07-12 15.30.12 (Dropbox/Takeout), Schermata 2023-07-12 alle 15.30.12
        Rx("(?<!\\d)(20\\d{2}|19\\d{2})-(\\d{2})-(\\d{2})[ _\\-T]+(?:alle |at )?(\\d{2})[.\\-:](\\d{2})[.\\-:](\\d{2})"),
        // WhatsApp: IMG-20230712-WA0001 (solo giorno)
        Rx("(?<!\\d)(20\\d{2})(\\d{2})(\\d{2})-WA\\d+"),
    ]
    private static let offsetRx = Rx("([+-])(\\d{2}):?(\\d{2})")

    static func ts(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0, _ s: Int = 0, offset: String? = nil) -> Double? {
        guard (1970...2100).contains(y), let t = LocalDateTime.valid(y, mo, d, h, mi, s) else { return nil }
        if let offset, let m = offsetRx.first(offset) {
            return t.utcSeconds - Double((m[1] == "+" ? 1 : -1) * (m.int(2) * 3600 + m.int(3) * 60))
        }
        return Fmt.ts(t)
    }

    /// Data EXIF/XMP → timestamp. Senza `offset` conta l'ora «sull'orologio» del momento dello scatto: la
    /// data mostrata è quella vista da chi ha scattato.
    public static func parseExifDate(_ value: String?, offset: String? = nil) -> Double? {
        guard let value, let m = exifDate.first(value) else { return nil }
        return ts(m.int(1), m.int(2), m.int(3), m.int(4), m.int(5), m.int(6), offset: offset)
    }

    static func dateFromName(_ name: String) -> Double? {
        let base = basename(name)
        for rx in nameDates {
            guard let m = rx.first(base) else { continue }
            return m.groups.count > 6 ? ts(m.int(1), m.int(2), m.int(3), m.int(4), m.int(5), m.int(6)) : ts(m.int(1), m.int(2), m.int(3))
        }
        return nil
    }

    static func cleanCaption(_ c: String?) -> String? {
        guard let v = c?.trimmed.nonEmpty else { return nil }
        return ["default", "olympus digital camera", "sony dsc", "image"].contains(v.lowercased()) ? nil : v
    }

    private static let screenshotName = Rx("screenshot|screen shot|schermata|bildschirmfoto|capture d.écran|captura de pantalla")
    private static let screenrecName = Rx("screen.?record|registrazione schermo|screenrecorder|rpreplay")
    private static let portraitXMP = Rx("GDepth:|PortraitMode|DepthMap|apdi:")

    /// Tipo di scatto di una foto.
    public static func photoFlags(name: String, lens: String = "", comment: String = "", xmp: String = "", width: Int = 0, height: Int = 0,
                                  frames: Int = 1, relPath: String = "") -> Set<String> {
        var flags = Set<String>()
        let rel = relPath.lowercased(), l = lens.lowercased()
        if isRaw(name) { flags.insert("raw") }
        if frames > 1 && ["gif", "webp", "png"].contains(fileExtension(name)) { flags.insert("animated") }
        if l.contains("front") || l.contains("frontale") { flags.insert("selfie") }
        if lens.isEmpty, screenshotName.test(name.lowercased()) || comment.lowercased() == "screenshot" || rel.contains("/screenshots/") || rel.hasPrefix("screenshots/") {
            flags.insert("screenshot")
        }
        let long = max(width, height), short = min(width, height)
        if xmp.contains("GPano:ProjectionType") || xmp.contains("UsePanoramaViewer")
            || (short >= 600 && Double(long) / Double(short) >= 2 && !flags.contains("screenshot")) { flags.insert("panorama") }
        if portraitXMP.test(xmp) { flags.insert("portrait") }
        if xmp.contains("MotionPhoto") || xmp.contains("MicroVideo") { flags.insert("live") }
        if xmp.contains("BurstUUID") { flags.insert("burst") }
        return flags
    }

    public static func videoFlags(name: String, fps: Double?, relPath: String = "") -> Set<String> {
        var flags = Set<String>()
        if (fps ?? 0) >= 100 { flags.insert("slomo") }
        if screenrecName.test(name.lowercased()) || relPath.lowercased().contains("screen recordings/") { flags.insert("screenrec") }
        return flags
    }

    private static let isoRx = Rx("([+-]\\d+(?:\\.\\d+)?)([+-]\\d+(?:\\.\\d+)?)([+-]\\d+(?:\\.\\d+)?)?")

    /// Coordinate ISO 6709 dei video: «+45.4642+009.1900+120.0/».
    public static func iso6709(_ s: String?) -> (lat: Double, lon: Double, alt: Double?)? {
        guard let s, let m = isoRx.first(s), let lat = Double(m[1]), let lon = Double(m[2]), validCoords(lat, lon) else { return nil }
        return (lat, lon, Double(m[3]))
    }

    static func validCoords(_ lat: Double?, _ lon: Double?) -> Bool {
        guard let lat, let lon else { return false }
        return abs(lat) <= 90 && abs(lon) <= 180 && !(lat == 0 && lon == 0)
    }

    /// «45.46, 9.19» → (45.46, 9.19); nil se il testo non sono coordinate valide.
    public static func parseCoords(_ text: String) -> (lat: Double, lon: Double)? {
        let p = text.replacingOccurrences(of: ";", with: ",").components(separatedBy: ",").map(\.trimmed)
        guard p.count == 2, let lat = Double(p[0]), let lon = Double(p[1]), abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        return (lat, lon)
    }
}
