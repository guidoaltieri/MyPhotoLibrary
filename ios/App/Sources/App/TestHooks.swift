import Foundation
import PhotoEngine

/// Agganci per i test automatici dell'interfaccia: esistono solo nelle versioni di sviluppo.
enum TestHooks {
    @MainActor static func prepare(_ m: AppModel) {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        guard a.contains("-uitest") else { return }
        // un ricordo e qualche album pronti per le schermate
        if a.contains("-reset") {
            for t in ["album_items", "albums", "media", "sources", "memory_state", "icloud_assets"] { m.lib.db.exec("DELETE FROM \(t)") }
            m.lib.createAlbum("Vacanze")
            m.lib.createAlbum("Tramonti in montagna")
            m.lib.createAlbum("Foto del 2024", kind: "smart", query: "year:2024")
        }
        #endif
    }

    /// Servizio di accesso finto, per provare il giro completo OAuth nel simulatore.
    static var fakeOAuth: [String: String] {
        #if DEBUG
        if let u = UserDefaults.standard.string(forKey: "fakeOAuth") { return ["auth_url": u + "/auth", "token_url": u + "/token"] }
        #endif
        return [:]
    }
}
