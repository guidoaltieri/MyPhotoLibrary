import Observation
import PhotoEngine
import Photos
import SwiftUI

/// Avanzamento di un'operazione (scansione, importazione…).
struct TaskStatus: Equatable { var label: String, done = 0, total = 0 }

struct ViewerRequest: Identifiable {
    let id = UUID()
    let ids: [Int64], index: Int, view: String
}

enum Sheet: Identifiable, Hashable {
    case settings, importFiles, info(Int64), edit(Int64), dateEdit([Int64]), placeEdit([Int64]), addToAlbum([Int64]), keywords([Int64]), smartAlbum(Int64?, String)
    var id: Self { self }
}

/// Lo stato dell'app: la fototeca, le operazioni in corso, il visore e i fogli aperti.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    @ObservationIgnored nonisolated let lib: Library
    /// cresce a ogni modifica della fototeca: le schermate si ricaricano
    private(set) var version = 0
    var task: TaskStatus?
    var toast: String?
    var viewer: ViewerRequest?
    var sheet: Sheet?
    var share: ShareRequest?
    var photoAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var hiddenUnlocked = false
    private(set) var ready = false

    @ObservationIgnored private let queue = DispatchQueue(label: "fototeca", qos: .userInitiated)
    @ObservationIgnored private var bump: Task<Void, Never>?
    @ObservationIgnored private var started = false

    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    private init() {
        PlaceNames.loadGazetteer = { Bundle.main.url(forResource: "gazetteer.tsv", withExtension: "gz").flatMap { try? Data(contentsOf: $0) } }
        let file = Self.support.appendingPathComponent("fototeca.db").path
        // se il database non si apre (spazio finito, file rovinato) l'app funziona comunque, con una fototeca in memoria
        lib = Library((try? Database(path: file)) ?? (try! Database()))
    }

    // MARK: letture e scritture

    nonisolated func read<T>(_ f: @escaping (Library) -> T) async -> T {
        await withCheckedContinuation { c in queue.async { [lib] in c.resume(returning: f(lib)) } }
    }

    /// Modifica la fototeca e aggiorna le schermate.
    func write(_ f: @escaping (Library) -> Void) {
        Task { await read(f); changed(now: true) }
    }

    /// Le schermate si aggiornano al massimo una volta al secondo durante le scansioni.
    func changed(now: Bool = false) {
        if now { bump?.cancel(); bump = nil; version += 1; return }
        guard bump == nil else { return }
        bump = Task { try? await Task.sleep(for: .seconds(1)); guard !Task.isCancelled else { return }; bump = nil; version += 1 }
    }

    func say(_ text: String) {
        toast = text
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { try? await Task.sleep(for: .seconds(3)); if toast == text { withAnimation { toast = nil } } }
    }

    // MARK: ciclo di vita

    func start() async {
        guard !started else { return }
        started = true
        TestHooks.prepare(self)
        if photoAccess == .notDetermined { photoAccess = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        ready = true
        await Scanner.shared.start()
        Copier.shared.resumeIfNeeded()
        GooglePhotos.shared.check()
    }

    func becameActive() {
        guard ready else { return }
        photoAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        Task { await Scanner.shared.scanDevice(); Copier.shared.resumeIfNeeded(); GooglePhotos.shared.check() }
    }

    func wentToBackground() {
        hiddenUnlocked = false
        Copier.shared.enterBackground()
        GooglePhotos.shared.enterBackground()
    }

    func requestAccess() {
        if photoAccess == .notDetermined {
            Task { photoAccess = await PHPhotoLibrary.requestAuthorization(for: .readWrite); await Scanner.shared.scanDevice() }
        } else if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    func open(_ ids: [Int64], at index: Int, view: String = "library") {
        guard ids.indices.contains(index) else { return }
        withAnimation(.easeOut(duration: 0.22)) { viewer = ViewerRequest(ids: ids, index: index, view: view) }
    }
}

/// Impostazioni lette anche fuori dalle schermate (stesse chiavi dell'app per Android).
enum Settings {
    static var importLayout: String { UserDefaults.standard.string(forKey: "import_layout") ?? Layouts.standard }
    static var useExisting: Bool { UserDefaults.standard.object(forKey: "import_use_existing") as? Bool ?? true }
    static var placeNames: Bool { UserDefaults.standard.object(forKey: "place_names") as? Bool ?? true }
    static var cloudOnCellular: Bool { UserDefaults.standard.bool(forKey: "cloud_cellular") }
}
