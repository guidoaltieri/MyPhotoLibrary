import BackgroundTasks
import Observation
import PhotoEngine
import Photos
import UIKit

/// Copia della libreria Foto (iCloud compreso) in una cartella di un cloud. Riparte da sola: quando si riapre
/// l'app e, se iOS lo permette, di notte con l'iPhone in carica.
@MainActor @Observable
final class Copier {
    static let shared = Copier()
    nonisolated static let taskID = "io.github.guidoaltieri.myphotolibrary.copia"

    enum State: Equatable { case idle, running, waiting(String), done(String), failed(String) }
    private(set) var state = State.idle
    private(set) var progress = CopyProgress()
    private(set) var messages: [String] = []
    private(set) var copied = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var cancel = Flag()

    final class Flag: @unchecked Sendable { var on = false }

    @ObservationIgnored private let d = UserDefaults.standard
    /// destinazione nella forma di rclone («kdrive:Foto»), vuota se non scelta
    var root: String { get { access(keyPath: \.root); return d.string(forKey: "copy_root") ?? "" } set { withMutation(keyPath: \.root) { d.set(newValue, forKey: "copy_root"); d.set(false, forKey: "copy_complete") }; refresh() } }
    /// la copia è stata chiesta: si riprende finché non è completa, e poi per le foto nuove
    private(set) var active: Bool { get { access(keyPath: \.active); return d.bool(forKey: "copy_active") } set { withMutation(keyPath: \.active) { d.set(newValue, forKey: "copy_active") } } }
    @ObservationIgnored private var complete: Bool { get { d.bool(forKey: "copy_complete") } set { d.set(newValue, forKey: "copy_complete") } }
    var lastDone: Double { d.double(forKey: "copy_last") }

    private init() { refresh() }

    func refresh() {
        let r = root
        guard !r.isEmpty else { copied = 0; return }
        Task { copied = await AppModel.shared.read { $0.copiedCount(CopyEngine.recordPrefix(r)) } }
    }

    func start() { active = true; run() }

    func pause() { active = false; pending = false; cancel.on = true; state = .idle }

    var busy: Bool { task != nil }
    @ObservationIgnored private var pending = false
    /// Finita la copia di Google Foto tocca a questa, se aspettava.
    func turn() { if pending { pending = false; resumeIfNeeded() } }

    func resumeIfNeeded() { if active, task == nil, !root.isEmpty { run() } }

    private func run() {
        guard task == nil, !root.isEmpty else { return }
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard access == .authorized || access == .limited else { state = .failed("Serve l'accesso alla libreria Foto."); return }
        guard NetworkState.shared.online else { state = .waiting("In attesa della connessione"); return }
        guard NetworkState.shared.allowsBulk else { state = .waiting("In attesa del Wi-Fi"); return }
        // una copia alla volta tra iCloud e Google
        guard !GooglePhotos.shared.running else { pending = true; state = .waiting("In attesa che finisca la copia di Google Foto"); return }
        pending = false
        state = .running
        messages = []
        progress = CopyProgress()
        let flag = Flag()
        cancel = flag
        UIApplication.shared.isIdleTimerDisabled = true
        let root = root, full = !complete, videos = d.object(forKey: "copy_videos") as? Bool ?? true, lib = AppModel.shared.lib
        let layout = Settings.importLayout, existing = Settings.useExisting
        task = Task {
            let r = await Task.detached(priority: .utility) { () -> Result<CopyResult, Error> in
                await Result.from {
                    let e = CopyEngine(lib, source: PhotoSource(videos: videos), destination: PhotoDestination(CloudTarget(root)), root: root, layout: layout, useExisting: existing)
                    return try await e.run(full: full, cancelled: { flag.on || !NetworkState.shared.allowsBulk }) { p in Task { @MainActor in Copier.shared.progress = p } }
                }
            }.value
            task = nil
            UIApplication.shared.isIdleTimerDisabled = false
            await AppModel.shared.read { $0.hideCopies() }
            refresh()
            switch r {
            case .success(let c):
                progress = c.progress
                messages = c.messages
                if !c.complete { if active { state = .waiting(NetworkState.shared.online ? "In attesa del Wi-Fi" : "In attesa della connessione") } else { state = .idle } } else {
                    complete = c.progress.errors == 0
                    d.set(Fmt.now(), forKey: "copy_last")
                    state = .done(c.progress.copied == 0 && c.progress.errors == 0 ? "Tutte le foto sono già copiate" : Self.summary(c.progress))
                }
            case .failure(let e): state = .failed((e as? DestinationError)?.description ?? e.localizedDescription)
            }
            endBackground()
            if case .done = state { Self.rescan(root) }
            // «Metti in pausa» e subito dopo «Copia»: si riparte appena si è fermata quella di prima
            else if flag.on, active, UIApplication.shared.applicationState == .active { run() }
            GooglePhotos.shared.turn()
        }
    }

    static func summary(_ p: CopyProgress) -> String {
        var s = "\(Fmt.count(p.copied, "elemento copiato", "elementi copiati"))"
        if p.bytes > 0 { s += " (\(Fmt.size(p.bytes)))" }
        if p.skipped > 0 { s += ", \(Fmt.count(p.skipped, "già presente", "già presenti"))" }
        if p.errors > 0 { s += ", \(Fmt.count(p.errors, "errore", "errori"))" }
        return s
    }

    /// Se la destinazione è anche una sorgente si rilegge.
    private static func rescan(_ root: String) {
        Task { for s in await AppModel.shared.read({ $0.sources() }) where s.kind == "cloud" && s.enabled && (root == s.path || root.hasPrefix(s.path.hasSuffix(":") ? s.path : s.path + "/")) { Scanner.shared.scan(s) } }
    }

    // MARK: background

    func enterBackground() {
        if active && !root.isEmpty || GooglePhotos.shared.enabled { Self.schedule() }
        guard task != nil else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "copia") { [weak self] in
            self?.cancel.on = true   // il tempo è finito: ci si ferma dopo il file in corso
            self?.endBackground()
        }
    }

    private func endBackground() {
        if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
    }

    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { t in
            t.expirationHandler = { Task { @MainActor in shared.cancel.on = true; GooglePhotos.shared.suspend() } }
            Task { @MainActor in
                shared.resumeIfNeeded()
                await shared.task?.value
                GooglePhotos.shared.check()
                await GooglePhotos.shared.task?.value
                schedule()
                t.setTaskCompleted(success: true)
            }
        }
    }

    private nonisolated static func schedule() {
        let r = BGProcessingTaskRequest(identifier: taskID)
        r.requiresNetworkConnectivity = true
        r.requiresExternalPower = true
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
}
