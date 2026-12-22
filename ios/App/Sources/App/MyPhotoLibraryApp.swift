import PhotoEngine
import SwiftUI

@main
struct MyPhotoLibraryApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    init() { TestHooks.settings(); Copier.registerBackgroundTask() }

    var body: some Scene {
        WindowGroup {
            RootView().environment(model).themed()
                .task { await model.start() }
                .onChange(of: phase) { _, p in
                    if p == .active { model.becameActive() }
                    if p == .background { model.wentToBackground() }
                }
        }
    }
}
