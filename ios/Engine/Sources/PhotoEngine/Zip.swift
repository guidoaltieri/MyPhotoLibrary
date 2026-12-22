import CSupport
import Foundation

/// Un file .zip sull'iPhone o su un cloud: si leggono solo i pezzi richiesti.
public protocol TakeoutArchive: Sendable {
    var name: String { get }
    var size: Int64 { get }
    /// Esattamente `length` byte da `offset` (meno solo se il file finisce prima).
    func read(_ offset: Int64, _ length: Int) async throws -> Data
}

/// Un archivio incompleto o rovinato: riprovare subito non serve.
public struct ZipError: Error, CustomStringConvertible {
    public let description: String
    init(_ d: String) { description = d }
}

/// Lettura di numeri little-endian con controllo dei limiti (gli archivi arrivano da fuori).
private struct Bytes {
    let b: [UInt8]
    init(_ d: Data) { b = [UInt8](d) }
    func u16(_ p: Int) throws -> Int { try check(p, 2); return Int(b[p]) | Int(b[p + 1]) << 8 }
    func u32(_ p: Int) throws -> Int64 { try check(p, 4); return (0..<4).reduce(Int64(0)) { $0 | Int64(b[p + $1]) << Int64(8 * $1) } }
    func i64(_ p: Int) throws -> Int64 {
        try check(p, 8)
        let v = Int64(bitPattern: (0..<8).reduce(UInt64(0)) { $0 | UInt64(b[p + $1]) << UInt64(8 * $1) })
        if v < 0 { throw ZipIndex.bad }
        return v
    }
    private func check(_ p: Int, _ n: Int) throws { if p < 0 || p > b.count - n { throw ZipIndex.bad } }
}

/// L'indice di uno zip (anche oltre 4 GB) letto dal fondo, e i suoi file letti uno alla volta.
enum ZipIndex {
    static let bad = ZipError("archivio incompleto")

    struct Entry: Sendable {
        let archive: TakeoutArchive
        let name: String, size: Int64, crc: UInt32, packed: Int64, method: Int, offset: Int64

        /// Passa il contenuto a pezzi e alla fine controlla dimensione e impronta: un file letto male non si segna come copiato.
        func stream(chunk: Int = 8 << 20, cancelled: () -> Bool = { false }, _ out: (Data) throws -> Void) async throws {
            // un pezzo di margine per l'intestazione: i file piccoli arrivano con una sola richiesta
            let first = Int(min(Int64(chunk), packed + 30 + Int64(name.utf8.count) + 256, archive.size - offset))
            guard first >= 30 else { throw ZipIndex.bad }
            var d = try await archive.read(offset, first)
            let h = Bytes(d.prefix(30))
            guard try h.u32(0) == 0x04034b50 else { throw ZipError("«\(name)»: archivio rovinato") }
            var skip = 30 + (try h.u16(26)) + (try h.u16(28))
            guard method == 0 || method == 8 else { throw ZipError("«\(name)»: compressione non supportata") }
            var at = offset + Int64(d.count), left = packed, sum = crc32(0, nil, 0), n: Int64 = 0
            let z = method == 8 ? try Inflater() : nil
            func emit(_ p: Data) throws {
                if p.isEmpty { return }
                n += Int64(p.count)
                if n > size { throw ZipError("«\(name)»: letto male dall'archivio") }
                sum = p.withUnsafeBytes { crc32(sum, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
                try out(p)
            }
            while true {
                if skip > 0 { let k = min(skip, d.count); d = d.dropFirst(k); skip -= k }
                let part = Data(d.prefix(Int(min(Int64(d.count), left))))
                left -= Int64(part.count)
                if let z { try z.feed(part, name, emit) } else { try emit(part) }
                if left <= 0 { break }
                if cancelled() { throw CancellationError() }
                let want = Int(min(Int64(chunk), left + Int64(skip), archive.size - at))
                guard want > 0 else { throw ZipError("archivio interrotto") }
                d = try await archive.read(at, want)
                guard !d.isEmpty else { throw ZipError("archivio interrotto") }
                at += Int64(d.count)
            }
            guard n == size, UInt32(truncatingIfNeeded: sum) == crc else { throw ZipError("«\(name)»: letto male dall'archivio") }
        }

        /// I file piccoli (i .json di Google).
        func data(limit: Int64 = 4 << 20) async throws -> Data {
            guard size <= limit else { throw ZipError("«\(name)»: file troppo grande") }
            var all = Data()
            try await stream { all.append($0) }
            return all
        }
    }

    private final class Inflater {
        private var z = z_stream(), done = false
        private var buffer = [UInt8](repeating: 0, count: 1 << 18)
        init() throws { if mpl_inflate_init(&z) != Z_OK { throw ZipError("memoria esaurita") } }
        deinit { inflateEnd(&z) }

        func feed(_ d: Data, _ name: String, _ out: (Data) throws -> Void) throws {
            if d.isEmpty || done { return }
            var input = [UInt8](d)
            try input.withUnsafeMutableBufferPointer { p in
                z.next_in = p.baseAddress
                z.avail_in = UInt32(p.count)
                repeat {
                    let (r, made): (Int32, Int) = buffer.withUnsafeMutableBufferPointer { b in
                        z.next_out = b.baseAddress
                        z.avail_out = UInt32(b.count)
                        let r = inflate(&z, Z_NO_FLUSH)
                        return (r, b.count - Int(z.avail_out))
                    }
                    guard r == Z_OK || r == Z_STREAM_END || r == Z_BUF_ERROR else { throw ZipError("«\(name)»: letto male dall'archivio") }
                    try out(Data(buffer[..<made]))
                    if r == Z_STREAM_END { done = true; break }
                    if r == Z_BUF_ERROR { break }
                } while z.avail_in > 0 || z.avail_out == 0
            }
        }
    }

    static func read(_ a: TakeoutArchive) async throws -> [Entry] {
        guard a.size >= 22 else { throw bad }
        let n = Int(min(a.size, 65557)), base = a.size - Int64(n)
        let tail = Bytes(try await exact(a, base, n))
        guard let end = try stride(from: n - 22, through: 0, by: -1).first(where: { try tail.u32($0) == 0x06054b50 && $0 + 22 + tail.u16($0 + 20) == n }) else { throw bad }
        var count = Int64(try tail.u16(end + 10)), length = try tail.u32(end + 12), start = try tail.u32(end + 16)
        if end >= 20, try tail.u32(end - 20) == 0x07064b50 {      // zip64
            let z = Bytes(try await exact(a, try tail.i64(end - 12), 56))
            guard try z.u32(0) == 0x06064b50 else { throw bad }
            count = try z.i64(32); length = try z.i64(40); start = try z.i64(48)
        }
        guard length <= a.size, start <= a.size - length, length <= Int64(Int32.max) else { throw bad }
        let d = start >= base ? Bytes(Data(tail.b[Int(start - base)..<Int(start - base + length)])) : Bytes(try await exact(a, start, Int(length)))
        var out: [Entry] = [], p = 0, i: Int64 = 0
        while i < count {
            guard try d.u32(p) == 0x02014b50 else { throw bad }
            let nameLen = try d.u16(p + 28), extraLen = try d.u16(p + 30), method = try d.u16(p + 10), crc = UInt32(try d.u32(p + 16))
            var packed = try d.u32(p + 20), size = try d.u32(p + 24), offset = try d.u32(p + 42)
            var x = p + 46 + nameLen
            let xEnd = x + extraLen
            guard xEnd <= d.b.count else { throw bad }
            let name = String(decoding: d.b[(p + 46)..<x], as: UTF8.self)
            while x + 4 <= xEnd {
                if try d.u16(x) == 1 {                              // valori a 64 bit, solo quelli che servono
                    var at = x + 4
                    func next() throws -> Int64 { defer { at += 8 }; return try d.i64(at) }
                    if size == 0xffffffff { size = try next() }
                    if packed == 0xffffffff { packed = try next() }
                    if offset == 0xffffffff { offset = try next() }
                }
                x += 4 + (try d.u16(x + 2))
            }
            guard packed <= a.size, offset <= a.size else { throw bad }
            if !name.hasSuffix("/") { out.append(Entry(archive: a, name: name, size: size, crc: crc, packed: packed, method: method, offset: offset)) }
            p = xEnd + (try d.u16(p + 32))
            i += 1
        }
        return out.sorted { $0.offset < $1.offset }
    }

    private static func exact(_ a: TakeoutArchive, _ offset: Int64, _ n: Int) async throws -> Data {
        guard offset >= 0, offset <= a.size - Int64(n) else { throw bad }
        let d = n == 0 ? Data() : try await a.read(offset, n)
        guard d.count == n else { throw bad }
        return d
    }
}
