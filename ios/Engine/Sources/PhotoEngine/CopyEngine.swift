import Foundation

/// Copia della libreria Foto (iCloud compreso) in una cartella di un cloud, organizzata per data come le
/// importazioni. Le foto già copiate non si copiano di nuovo; nelle copie successive la lettura si ferma
/// appena trova solo foto già copiate. Si può interrompere in ogni momento: riparte da dove era.
public struct CopyAsset: Sendable {
    public struct Live: Sendable { public let filename: String, size: Int64; public init(filename: String, size: Int64) { self.filename = filename; self.size = size } }
    public let id: String, filename: String, size: Int64, taken: Double
    public let live: Live?
    public init(id: String, filename: String, size: Int64, taken: Double, live: Live? = nil) {
        (self.id, self.filename, self.size, self.taken, self.live) = (id, filename, size, taken, live)
    }
}

/// L'elenco delle foto, dalla più recente.
public protocol CopySource {
    var ids: [String] { get }
    /// Nome, dimensione e data di una foto (si chiede solo per quelle da copiare); nil se non c'è più.
    func asset(_ id: String) async throws -> CopyAsset?
}

/// Dove si scrivono i file.
public protocol CopyDestination: ImportTarget {
    /// Carica l'originale (o il video della Live Photo) in `rel`.
    func put(_ rel: String, _ asset: CopyAsset, live: Bool) async throws
}

/// La destinazione non si può leggere o scrivere: inutile provare con le foto successive.
public struct DestinationError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

public struct CopyProgress: Sendable, Equatable {
    public var total = 0, checked = 0, copied = 0, skipped = 0, errors = 0, current = "", bytes: Int64 = 0
    public init() {}
}

public struct CopyResult: Sendable { public let progress: CopyProgress, messages: [String], complete: Bool }

public final class CopyEngine {
    /// foto già copiate consecutive dopo le quali una copia successiva si ferma
    static let stopAfterKnown = 50
    /// errori consecutivi dopo i quali è inutile insistere (rete assente, spazio finito…)
    static let stopAfterErrors = 8

    private let lib: Library, source: CopySource, dest: CopyDestination, planner: Planner, root: String

    /// `root` = destinazione nella forma di rclone («kdrive:Foto»).
    public init(_ lib: Library, source: CopySource, destination: CopyDestination, root: String, layout: String, useExisting: Bool = true) {
        self.lib = lib; self.source = source; self.root = root
        dest = destination
        planner = Planner(destination, layout: layout, useExisting: useExisting)
    }

    public static func recordPrefix(_ root: String) -> String { "\(root)|" }

    /// `full`: controlla tutta la libreria (prima volta, o completamento di una copia interrotta).
    public func run(full: Bool, cancelled: () -> Bool = { false }, progress: (CopyProgress) -> Void = { _ in }) async throws -> CopyResult {
        var p = CopyProgress(), known = 0, failed = 0
        var messages: [String] = []
        let prefix = Self.recordPrefix(root), ids = source.ids
        p.total = ids.count
        for id in ids {
            if cancelled() { return CopyResult(progress: p, messages: messages, complete: false) }
            p.checked += 1
            if lib.isCopied(prefix + id) {
                known += 1
                if !full && known >= Self.stopAfterKnown { break }
                if p.checked % 200 == 0 { progress(p) }
                continue
            }
            known = 0
            do {
                guard let a = try await source.asset(id) else { continue }
                p.current = a.filename
                progress(p)
                if try await copy(a, prefix) { p.copied += 1; p.bytes += a.size + (a.live?.size ?? 0) } else { p.skipped += 1 }
                failed = 0
            } catch let e as DestinationError {
                throw e
            } catch {
                if cancelled() || error is CancellationError { return CopyResult(progress: p, messages: messages, complete: false) }
                p.errors += 1
                failed += 1
                if messages.count < 20 { messages.append("\(p.current.nonEmpty ?? id): \(String("\(error)".prefix(200)))") }
                if failed >= Self.stopAfterErrors { throw DestinationError("Copia interrotta dopo \(failed) errori di seguito. Ultimo errore: \(String("\(error)".prefix(200)))") }
            }
            progress(p)
        }
        p.current = ""
        progress(p)
        return CopyResult(progress: p, messages: messages, complete: true)
    }

    private func put(_ rel: String, _ a: CopyAsset, live: Bool) async throws {
        do { try await dest.put(rel, a, live: live) } catch { planner.release(rel); throw error }
    }

    /// Copia una foto (e il video della Live Photo). false se c'era già nella destinazione.
    private func copy(_ a: CopyAsset, _ prefix: String) async throws -> Bool {
        let t = Fmt.dt(a.taken)
        let (rel, exists) = try planner.destination(a.filename, size: a.size, taken: t)
        if !exists { try await put(rel, a, live: false) }
        if let l = a.live {
            let (liveRel, liveExists) = try planner.destination(l.filename, size: l.size, taken: t)
            if !liveExists { try await put(liveRel, a, live: true) }
            lib.markCopied(prefix + a.id + "#live", path: Remote.join(root, liveRel))
        }
        // si segna solo alla fine: una copia interrotta a metà si riprende
        lib.markCopied(prefix + a.id, path: Remote.join(root, rel))
        return !exists
    }
}
