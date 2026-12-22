import Foundation

/// Percorsi nella forma di rclone: «nome:cartella/file».
public enum Remote {
    public static func join(_ root: String, _ rel: String) -> String { rel.isEmpty ? root : root.hasSuffix(":") ? root + rel : "\(root)/\(rel)" }
    /// «kdrive:Foto/2024» → («kdrive:», «Foto/2024»)
    public static func split(_ full: String) -> (fs: String, path: String) {
        guard let i = full.firstIndex(of: ":") else { return (full, "") }
        return (String(full[...i]), String(full[full.index(after: i)...]))
    }
}

/// Un cloud collegabile: i nomi delle opzioni sono quelli di rclone.
public struct CloudProvider: Identifiable, Hashable, Sendable {
    public struct Choice: Hashable, Sendable { public let value: String, label: String }
    public struct Field: Identifiable, Hashable, Sendable {
        public let key: String, label: String, hint: String
        public var secure = false, required = true, advanced = false
        public var choices: [Choice] = []
        public var id: String { key }
    }
    public let id: String        // chiave nell'app
    public let type: String      // backend di rclone
    public let name: String, symbol: String, color: UInt32
    public var fields: [Field] = []
    public var fixed: [String: String] = [:]
    /// si accede dalla pagina web del servizio
    public var web = false
    public var note: String?
}

public enum Clouds {
    private typealias F = CloudProvider.Field
    private static func c(_ v: String, _ l: String) -> CloudProvider.Choice { .init(value: v, label: l) }
    private static let user = F(key: "user", label: "Nome utente", hint: "nome")
    private static let email = F(key: "user", label: "Email", hint: "nome@esempio.it")
    private static let pass = F(key: "pass", label: "Password", hint: "", secure: true)
    private static let otp = F(key: "2fa", label: "Codice di verifica", hint: "Solo con la verifica in due passaggi", required: false)
    private static func own(_ note: String = "Facoltativo") -> [CloudProvider.Field] {
        [F(key: "client_id", label: "Client ID", hint: note, required: false, advanced: true),
         F(key: "client_secret", label: "Client secret", hint: note, secure: true, required: false, advanced: true)]
    }

    public static let all: [CloudProvider] = [
        CloudProvider(id: "drive", type: "drive", name: "Google Drive", symbol: "triangle", color: 0x1FA463, fields: own(), fixed: ["scope": "drive"], web: true,
            note: "L'accesso condiviso di rclone a Google Drive è in dismissione nel 2026: se Google rifiuta l'accesso, crea un tuo Client ID su console.cloud.google.com e scrivilo in «Avanzate»."),
        CloudProvider(id: "onedrive", type: "onedrive", name: "OneDrive", symbol: "cloud.fill", color: 0x0A6ED1, fields: own(), web: true),
        CloudProvider(id: "dropbox", type: "dropbox", name: "Dropbox", symbol: "shippingbox.fill", color: 0x0061FF, fields: own(), web: true),
        CloudProvider(id: "kdrive", type: "kdrive", name: "kDrive", symbol: "k.circle.fill", color: 0x0098FF, web: true),
        CloudProvider(id: "box", type: "box", name: "Box", symbol: "archivebox.fill", color: 0x0B5CD5, web: true),
        CloudProvider(id: "pcloud", type: "pcloud", name: "pCloud", symbol: "p.circle.fill", color: 0x17BED0, web: true),
        CloudProvider(id: "mega", type: "mega", name: "MEGA", symbol: "m.circle.fill", color: 0xD9272E, fields: [email, pass, otp]),
        CloudProvider(id: "protondrive", type: "protondrive", name: "Proton Drive", symbol: "lock.shield.fill", color: 0x6D4AFF,
            fields: [F(key: "username", label: "Email o nome utente", hint: "nome@proton.me"), F(key: "password", label: "Password", hint: "", secure: true), otp]),
        CloudProvider(id: "internxt", type: "internxt", name: "Internxt", symbol: "i.circle.fill", color: 0x0066FF,
            fields: [F(key: "email", label: "Email", hint: "nome@esempio.it"), pass]),
        CloudProvider(id: "filen", type: "filen", name: "Filen", symbol: "f.circle.fill", color: 0x2B7BB9,
            fields: [F(key: "email", label: "Email", hint: "nome@esempio.it"), F(key: "password", label: "Password", hint: "", secure: true),
                     F(key: "api_key", label: "Chiave API", hint: "Dal comando «filen export-api-key»", secure: true)]),
        CloudProvider(id: "koofr", type: "koofr", name: "Koofr", symbol: "leaf.fill", color: 0x35A853,
            fields: [email, F(key: "password", label: "Password per app", hint: "Preferenze › Password", secure: true)], fixed: ["provider": "koofr"]),
        CloudProvider(id: "jottacloud", type: "jottacloud", name: "Jottacloud", symbol: "j.circle.fill", color: 0x5B3EE4,
            note: "Serve un token personale: su jottacloud.com apri Impostazioni › Sicurezza e crea un «token di accesso personale»."),
        CloudProvider(id: "yandex", type: "yandex", name: "Yandex Disk", symbol: "y.circle.fill", color: 0xE8420C, web: true),
        CloudProvider(id: "hidrive", type: "hidrive", name: "HiDrive", symbol: "h.circle.fill", color: 0xF28C00, fixed: ["scope_access": "rw"], web: true),
        CloudProvider(id: "zoho", type: "zoho", name: "Zoho WorkDrive", symbol: "z.circle.fill", color: 0xE42527,
            fields: [F(key: "region", label: "Regione", hint: "", choices: [c("eu", "Europa"), c("com", "Stati Uniti"), c("in", "India"), c("jp", "Giappone"), c("com.au", "Australia")])], web: true),
        CloudProvider(id: "nextcloud", type: "webdav", name: "Nextcloud", symbol: "circle.hexagongrid.fill", color: 0x0082C9,
            fields: [F(key: "url", label: "Indirizzo", hint: "https://cloud.esempio.it/remote.php/dav/files/nome"), user,
                     F(key: "pass", label: "Password per app", hint: "Impostazioni › Sicurezza", secure: true)], fixed: ["vendor": "nextcloud"]),
        CloudProvider(id: "webdav", type: "webdav", name: "WebDAV", symbol: "globe", color: 0x607D8B,
            fields: [F(key: "url", label: "Indirizzo", hint: "https://esempio.it/dav"), F(key: "user", label: "Nome utente", hint: "", required: false),
                     F(key: "pass", label: "Password", hint: "", secure: true, required: false)], fixed: ["vendor": "other"]),
        CloudProvider(id: "s3", type: "s3", name: "S3 e compatibili", symbol: "cylinder.split.1x2.fill", color: 0xE07B00,
            fields: [F(key: "provider", label: "Servizio", hint: "", choices: [c("AWS", "Amazon S3"), c("Cloudflare", "Cloudflare R2"), c("Wasabi", "Wasabi"), c("IDrive", "IDrive e2"), c("Minio", "MinIO"), c("Other", "Altro")]),
                     F(key: "access_key_id", label: "Access key", hint: ""), F(key: "secret_access_key", label: "Secret key", hint: "", secure: true),
                     F(key: "region", label: "Regione", hint: "eu-south-1", required: false), F(key: "endpoint", label: "Endpoint", hint: "https://…", required: false)]),
        CloudProvider(id: "sftp", type: "sftp", name: "SFTP", symbol: "terminal.fill", color: 0x455A64,
            fields: [F(key: "host", label: "Server", hint: "nas.esempio.it"), user, pass, F(key: "port", label: "Porta", hint: "22", required: false)]),
        CloudProvider(id: "smb", type: "smb", name: "NAS (SMB)", symbol: "externaldrive.connected.to.line.below.fill", color: 0x546E7A,
            fields: [F(key: "host", label: "Server", hint: "192.168.1.10"), user, pass, F(key: "port", label: "Porta", hint: "445", required: false)]),
        CloudProvider(id: "ftp", type: "ftp", name: "FTP", symbol: "arrow.up.arrow.down.circle.fill", color: 0x78909C,
            fields: [F(key: "host", label: "Server", hint: "ftp.esempio.it"), user, pass, F(key: "port", label: "Porta", hint: "21", required: false)]),
    ]

    public static func provider(_ id: String) -> CloudProvider? { all.first { $0.id == id } }

    /// Nome libero per un nuovo collegamento: «drive», «drive2»…
    public static func freeName(_ provider: CloudProvider, taken: [String]) -> String {
        var n = 1, name = provider.id
        while taken.contains(name) { n += 1; name = "\(provider.id)\(n)" }
        return name
    }

    /// Controllo del modulo prima di collegarsi: messaggio d'errore o nil.
    public static func validate(_ p: CloudProvider, _ values: [String: String]) -> String? {
        for f in p.fields where f.required && f.choices.isEmpty && (values[f.key] ?? "").trimmed.isEmpty { return "Compila il campo «\(f.label)»." }
        if let url = values["url"]?.trimmed.lowercased(), !url.hasPrefix("https://"), !url.hasPrefix("http://") { return "L'indirizzo deve iniziare con https://" }
        return nil
    }

    static func parameters(_ p: CloudProvider, _ values: [String: String]) -> [String: String] {
        var out = p.fixed
        for f in p.fields {
            if let v = (f.secure ? values[f.key] : values[f.key]?.trimmed)?.nonEmpty { out[f.key] = v }
            else if let first = f.choices.first { out[f.key] = first.value }
        }
        return out
    }

    /// Errori di rclone in parole semplici.
    public static func explain(_ error: String) -> String {
        let e = error.lowercased()
        func has(_ s: String...) -> Bool { s.contains { e.contains($0) } }
        if has("no such host", "network is unreachable", "no route to host", "i/o timeout", "connection refused", "deadline exceeded", "network is down") {
            return "Il server non risponde: controlla la connessione e l'indirizzo." }
        if has("x509", "certificate") { return "Il certificato del server non è valido." }
        if has("oauth", "stopped", "context canceled") && has("cancel", "stopped", "access_denied") { return "Accesso annullato." }
        if has("invalid_grant", "token expired", "couldn't fetch token", "empty token") { return "L'accesso è scaduto: collega di nuovo il cloud." }
        if has("401", "403", "unauthorized", "access denied", "authentication failed", "unable to authenticate", "wrong password", "invalid credentials", "logon failure", "login incorrect") {
            return "Accesso rifiutato: controlla nome utente e password." }
        if has("2fa", "two-factor", "multi-factor") { return "Serve il codice della verifica in due passaggi." }
        if has("quota", "insufficient storage", "no space", "507") { return "Lo spazio sul cloud è finito." }
        if has("rate limit", "too many requests", "429") { return "Troppe richieste: riprova tra qualche minuto." }
        if has("directory not found", "404") { return "La cartella non esiste più." }
        return error.trimmed.prefix(300).description
    }
}

/// Domande che rclone fa per collegare un cloud (config/create senza terminale): quelle con una risposta
/// ovvia si danno da sole, le altre si mostrano all'utente.
public final class RemoteWizard {
    public typealias RPC = (_ method: String, _ input: [String: Any]) throws -> [String: Any]

    public struct Question: Identifiable, Hashable, Sendable {
        public let id: String, title: String, help: String, secure: Bool, value: String, choices: [CloudProvider.Choice], exclusive: Bool, error: String?
    }
    public enum Step: Hashable, Sendable { case ask(Question), done }

    public let name: String
    private let provider: CloudProvider, rpc: RPC, template: String
    private var state = ""

    public init(_ provider: CloudProvider, name: String, template: String = "", rpc: @escaping RPC) {
        self.provider = provider; self.name = name; self.template = template; self.rpc = rpc
    }

    /// Avvia il collegamento. Con l'accesso dal web la chiamata resta in attesa finché l'utente non ha finito.
    public func start(_ values: [String: String], extra: [String: String] = [:]) throws -> Step {
        var p: [String: Any] = Clouds.parameters(provider, values).merging(extra) { _, b in b }
        p.merge(page) { a, _ in a }
        return try advance(try rpc("config/create", ["name": name, "type": provider.type, "parameters": p, "opt": ["nonInteractive": true, "obscure": true]]))
    }

    public func answer(_ value: String) throws -> Step { try advance(try reply(value)) }

    /// Elimina il collegamento lasciato a metà.
    public func cancel() { _ = try? rpc("config/delete", ["name": name]) }

    /// La pagina finale dell'accesso: rclone non la conserva, va ripetuta a ogni risposta.
    private var page: [String: String] { provider.web && !template.isEmpty ? ["config_template": template] : [:] }

    private func reply(_ value: String) throws -> [String: Any] {
        try rpc("config/update", ["name": name, "parameters": page, "opt": ["nonInteractive": true, "continue": true, "state": state, "result": value]])
    }

    private static let automatic = ["config_is_local": "true", "config_refresh_token": "true", "config_fs_advanced": "false", "config_change_team_drive": "false",
                                    "config_drive_ok": "true", "config_shared_client_id": "true", "config_advanced": "false"]
    private static let titles = ["config_login_token": ("Token di accesso", "Incolla il token personale creato sul sito di Jottacloud."),
        "config_2fa": ("Codice di verifica", "Il codice a sei cifre dell'app di autenticazione."), "2fa": ("Codice di verifica", "Il codice a sei cifre dell'app di autenticazione."),
        "config_driveid": ("Drive", "Scegli il drive da usare."), "config_drive_id": ("Drive", "Scegli il drive da usare."), "drive_id": ("Drive", "Scegli il drive da usare."),
        "config_team_drive": ("Drive condiviso", "Scegli il drive condiviso da usare."), "config_type": ("Tipo di accesso", "")]

    private func advance(_ first: [String: Any]) throws -> Step {
        var r = first
        for _ in 0..<40 {
            guard let st = r["State"] as? String, !st.isEmpty else { return .done }
            state = st
            let error = (r["Error"] as? String)?.nonEmpty
            guard let o = r["Option"] as? [String: Any], let key = o["Name"] as? String else { r = try reply(r["Result"] as? String ?? ""); continue }
            let choices = (o["Examples"] as? [[String: Any]] ?? []).map { e -> CloudProvider.Choice in
                let v = "\(e["Value"] ?? "")", h = (e["Help"] as? String ?? "").components(separatedBy: "\n")[0].trimmed
                return .init(value: v, label: h.nonEmpty ?? v)
            }
            let standard = (o["DefaultStr"] as? String) ?? (o["Default"].map { "\($0)" } ?? "")
            if error == nil {
                if let a = Self.automatic[key] { r = try reply(a); continue }
                if key == "config_type" {
                    let want = provider.id == "jottacloud" ? "standard" : standard
                    r = try reply(want); continue
                }
                if choices.count == 1, o["Exclusive"] as? Bool == true { r = try reply(choices[0].value); continue }
            }
            let known = Self.titles[key]
            return .ask(Question(id: st, title: known?.0 ?? key.replacingOccurrences(of: "config_", with: "").replacingOccurrences(of: "_", with: " ").capitalizedFirst,
                                 help: known?.1 ?? (o["Help"] as? String ?? "").trimmed, secure: o["IsPassword"] as? Bool ?? false, value: standard, choices: choices,
                                 exclusive: o["Exclusive"] as? Bool ?? false, error: error))
        }
        throw QueryError("Il collegamento non si è concluso.")
    }
}
