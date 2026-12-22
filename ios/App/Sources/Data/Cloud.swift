import Foundation
import Network
import PhotoEngine
import Rclone
import Security

struct CloudError: LocalizedError {
    let raw: String
    var errorDescription: String? { Clouds.explain(raw) }
}

struct RemoteEntry: Identifiable, Hashable {
    let name: String, path: String, isDir: Bool, size: Int64, modified: Double
    var id: String { path }
}

/// I cloud: rclone dentro l'app. Le credenziali stanno in un file cifrato, la cui password è nel Portachiavi.
enum Cloud {
    private static let queue = DispatchQueue(label: "rclone", qos: .userInitiated, attributes: .concurrent)
    private static let lock = NSLock()
    private static var running = false
    private static var baseURL = ""
    private static let dir = AppModel.support.appendingPathComponent("rclone", isDirectory: true)

    // MARK: avvio

    private static func ensureStarted() throws {
        lock.lock(); defer { lock.unlock() }
        if running { return }
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // il file è leggibile solo dopo il primo sblocco dell'iPhone (serve alle copie in background) e non va nei backup
        try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dir.path)
        var u = dir, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try u.setResourceValues(v)
        let file = dir.appendingPathComponent("rclone.conf")
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("rclone", isDirectory: true)
        try fm.createDirectory(at: caches, withIntermediateDirectories: true)
        var error: NSError?
        if !RclonekitStart(file.path, caches.path, fm.temporaryDirectory.path, try password(), &error) {
            // password persa (app reinstallata, iPhone ripristinato): la vecchia configurazione non si può più leggere
            guard fm.fileExists(atPath: file.path) else { throw CloudError(raw: error?.localizedDescription ?? "rclone non parte") }
            try? fm.removeItem(at: dir.appendingPathComponent("rclone-illeggibile.conf"))
            try fm.moveItem(at: file, to: dir.appendingPathComponent("rclone-illeggibile.conf"))
            error = nil
            guard RclonekitStart(file.path, caches.path, fm.temporaryDirectory.path, try password(), &error) else { throw CloudError(raw: error?.localizedDescription ?? "rclone non parte") }
        }
        running = true
    }

    private static func password() throws -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "rclone", kSecAttrAccount as String: "configurazione"]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q.merging([kSecReturnData as String: true]) { a, _ in a } as CFDictionary, &out)
        if status == errSecSuccess, let d = out as? Data { return String(decoding: d, as: UTF8.self) }
        guard status == errSecItemNotFound else { throw CloudError(raw: "Portachiavi non disponibile (\(status))") }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CloudError(raw: "Portachiavi non disponibile") }
        let pw = Data(bytes).base64EncodedString()
        let add = q.merging([kSecValueData as String: Data(pw.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { a, _ in a }
        let s = SecItemAdd(add as CFDictionary, nil)
        guard s == errSecSuccess else { throw CloudError(raw: "Portachiavi non disponibile (\(s))") }
        return pw
    }

    // MARK: chiamate

    /// Chiamata RC di rclone, sul thread attuale (mai quello principale).
    static func call(_ method: String, _ input: [String: Any] = [:]) throws -> [String: Any] {
        try ensureStarted()
        let body = String(decoding: try JSONSerialization.data(withJSONObject: input), as: UTF8.self)
        guard let r = RclonekitRPC(method, body) else { throw CloudError(raw: "Nessuna risposta da \(method)") }
        let out = (try? JSONSerialization.jsonObject(with: Data(r.output.utf8))) as? [String: Any] ?? [:]
        guard r.status == 200 else { throw CloudError(raw: out["error"] as? String ?? r.output) }
        return out
    }

    static func run<T>(_ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try f() }) } }
    }

    static func remotes() throws -> [String] { (try call("config/listremotes")["remotes"] as? [String] ?? []).sorted() }

    /// Contenuto di una cartella («kdrive:Foto», «2024/05»).
    static func list(_ root: String, _ rel: String = "", dirsOnly: Bool = false) throws -> [RemoteEntry] {
        let out = try call("operations/list", ["fs": root, "remote": rel, "opt": ["noMimeType": true, "dirsOnly": dirsOnly]])
        let iso = ISO8601DateFormatter(), frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (out["list"] as? [[String: Any]] ?? []).compactMap { e in
            guard let name = e["Name"] as? String, let path = e["Path"] as? String else { return nil }
            let t = e["ModTime"] as? String ?? ""
            return RemoteEntry(name: name, path: path, isDir: e["IsDir"] as? Bool ?? false, size: (e["Size"] as? NSNumber)?.int64Value ?? 0,
                               modified: (iso.date(from: t) ?? frac.date(from: t))?.timeIntervalSince1970 ?? 0)
        }
    }

    static func upload(_ file: URL, to root: String, _ rel: String) throws {
        _ = try call("operations/copyfile", ["srcFs": file.deletingLastPathComponent().path, "srcRemote": file.lastPathComponent, "dstFs": root, "dstRemote": rel])
    }

    static func delete(_ root: String, _ rel: String) throws { _ = try call("operations/deletefile", ["fs": root, "remote": rel]) }

    /// Indirizzo locale di un file, con le richieste Range (miniature, video in streaming).
    static func url(_ full: String) throws -> URL {
        try ensureStarted()
        var error: NSError?
        let base = RclonekitServe(&error)
        if let error { throw CloudError(raw: error.localizedDescription) }
        let (fs, path) = Remote.split(full)
        var ok = CharacterSet.urlPathAllowed
        ok.remove(charactersIn: "?#%;")
        guard let u = URL(string: base + fs.dropLast() + "/" + (path.addingPercentEncoding(withAllowedCharacters: ok) ?? path)) else { throw CloudError(raw: "Percorso non valido") }
        return u
    }

    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.httpMaximumConnectionsPerHost = 6
        c.connectionProxyDictionary = [:]
        return URLSession(configuration: c)
    }()

    /// I primi byte di un file (metadati).
    static func head(_ full: String, bytes: Int) async throws -> Data {
        var q = URLRequest(url: try await run { try url(full) })
        q.setValue("bytes=0-\(bytes - 1)", forHTTPHeaderField: "Range")
        let (d, r) = try await session.data(for: q)
        guard let s = (r as? HTTPURLResponse)?.statusCode, s == 206 || s == 200 else { throw CloudError(raw: String(decoding: d.prefix(200), as: UTF8.self)) }
        return d
    }

    static func download(_ full: String, to file: URL) async throws {
        let (tmp, r) = try await session.download(from: try await run { try url(full) })
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw CloudError(raw: "HTTP \((r as? HTTPURLResponse)?.statusCode ?? 0)") }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: tmp, to: file)
    }

    // MARK: accesso dal web

    /// La pagina «Accesso riuscito» mostrata alla fine.
    static var loginPage: String { RclonekitLoginPage() }
    static var version: String { RclonekitVersion() }

    /// Indirizzo della pagina di accesso del servizio, quando rclone la sta aspettando.
    static func signInPage() async -> URL? {
        guard let r = try? await run({ try call("config/oauthstatus") }), r["status"] as? String == "running", let s = r["authUrl"] as? String, let u = URL(string: s) else { return nil }
        // si apre direttamente la pagina https del servizio, senza passare dall'indirizzo locale
        return await Redirect.location(u) ?? u
    }

    static func stopSignIn() { queue.async { _ = try? call("config/oauthstop") } }

    private final class Redirect: NSObject, URLSessionTaskDelegate {
        static func location(_ u: URL) async -> URL? {
            guard let (_, r) = try? await session.data(from: u, delegate: Redirect()), let h = r as? HTTPURLResponse, let l = h.value(forHTTPHeaderField: "Location") else { return nil }
            return URL(string: l, relativeTo: u)?.absoluteURL
        }
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }
}

/// Stato della rete: i cloud usano i dati cellulari solo se l'utente lo permette.
final class NetworkState {
    static let shared = NetworkState()
    private let monitor = NWPathMonitor()
    private(set) var expensive = false
    private(set) var online = true
    private init() {
        monitor.pathUpdateHandler = { [weak self] p in self?.expensive = p.isExpensive || p.isConstrained; self?.online = p.status == .satisfied }
        monitor.start(queue: .global(qos: .utility))
    }
    var allowsBulk: Bool { online && (!expensive || Settings.cloudOnCellular) }
}
