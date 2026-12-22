import PhotoEngine
import Photos
import SwiftUI

enum Route: Hashable {
    case grid(view: String, title: String), day(ids: [Int64], title: String, subtitle: String), albums(Int64?, String), album(Int64), memory(Memory)
    case places, duplicates, imports, suggestions, sources, addCloud, copy, google, about
}

enum Tab: String, CaseIterable, Identifiable {
    case library, memories, collections, search
    var id: String { rawValue }
    var label: String { ["library": "Libreria", "memories": "Per te", "collections": "Raccolte", "search": "Cerca"][rawValue]! }
    var symbol: String { ["library": "photo.on.rectangle", "memories": "heart.text.square", "collections": "rectangle.stack", "search": "magnifyingglass"][rawValue]! }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.palette) private var palette
    @AppStorage("tab") private var tab = Tab.library

    var body: some View {
        @Bindable var model = model
        ZStack {
            palette.background.ignoresSafeArea()
            Group { if width == .regular { SidebarView() } else { tabs } }
                .accessibilityHidden(model.viewer != nil)
            if let v = model.viewer { ViewerView(request: v).id(v.id).transition(.opacity).zIndex(2) }
            overlays.zIndex(3)
        }
        .sheet(item: $model.sheet) { SheetContent(sheet: $0) }
        .sheet(item: $model.share, onDismiss: nil) { r in ShareSheet(files: r.files).presentationDetents([.medium, .large]).ignoresSafeArea() }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ForEach(Tab.allCases) { t in
                NavigationStack { TabContent(tab: t).routes() }.tabItem { Label(t.label, systemImage: t.symbol) }.tag(t)
            }
        }
    }

    private var overlays: some View {
        VStack {
            Spacer()
            if let t = model.toast {
                Text(t).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.thickMaterial, in: Capsule()).shadow(color: .black.opacity(0.15), radius: 10, y: 3).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 70).animation(.spring(duration: 0.3), value: model.toast).allowsHitTesting(false)
    }
}

struct TabContent: View {
    let tab: Tab
    var body: some View {
        switch tab {
        case .library: LibraryView()
        case .memories: MemoriesView()
        case .collections: CollectionsView()
        case .search: SearchView()
        }
    }
}

/// iPad: barra laterale con sezioni, tipi di media e album.
struct SidebarView: View {
    enum Place: Hashable { case tab(Tab), route(Route) }
    @Environment(AppModel.self) private var model
    @State private var place: Place? = .tab(.library)

    var body: some View {
        NavigationSplitView {
            Loaded({ l in (l.viewCounts(), l.albums()) }) { counts, albums in
                List(selection: $place) {
                    Section {
                        ForEach(Tab.allCases.filter { $0 != .collections }) { t in NavigationLink(value: Place.tab(t)) { Label(t.label, systemImage: t.symbol) } }
                        NavigationLink(value: Place.route(.places)) { Label("Luoghi", systemImage: "map") }
                        row("favorites", "Preferiti", "heart", counts)
                        row("recents", "Aggiunti di recente", "clock", counts)
                    }
                    Section("Album") {
                        NavigationLink(value: Place.route(.albums(nil, "Album"))) { Label("Tutti gli album", systemImage: "rectangle.stack") }
                        ForEach(albums) { a in
                            NavigationLink(value: Place.route(a.kind == "folder" ? .albums(a.id, a.name) : .album(a.id))) { Label(a.name, systemImage: a.kind == "folder" ? "folder" : a.kind == "smart" ? "gearshape" : "photo.stack") }
                        }
                    }
                    Section("Tipi di media") {
                        ForEach(Library.mediaTypes.filter { (counts[$0] ?? 0) > 0 }, id: \.self) { row($0, Library.view($0).label, CollectionsView.symbols[$0] ?? "photo", counts) }
                    }
                    Section("Utilità") {
                        NavigationLink(value: Place.route(.duplicates)) { Label("Duplicati", systemImage: "square.on.square") }
                        NavigationLink(value: Place.route(.suggestions)) { Label("Suggerimenti", systemImage: "wand.and.stars") }
                        NavigationLink(value: Place.route(.imports)) { Label("Importazioni", systemImage: "square.and.arrow.down") }
                        NavigationLink(value: Place.route(.sources)) { Label("Sorgenti", systemImage: "externaldrive") }
                        NavigationLink(value: Place.route(.copy)) { Label("Copia su un cloud", systemImage: "icloud.and.arrow.up") }
                        NavigationLink(value: Place.route(.google)) { Label("Google Foto", systemImage: "g.circle") }
                        row("hidden", "Nascosti", "eye.slash", counts)
                        row("deleted", "Eliminati di recente", "trash", counts)
                    }
                }
            }
            .page().navigationTitle("MyPhotoLibrary").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Impostazioni", systemImage: "gearshape") { model.sheet = .settings } } }
        } detail: {
            NavigationStack {
                Group {
                    switch place ?? .tab(.library) {
                    case .tab(let t): TabContent(tab: t)
                    case .route(let r): RouteView(route: r)
                    }
                }
                .routes()
            }
            .id(place)
        }
    }

    private func row(_ view: String, _ label: String, _ symbol: String, _ counts: [String: Int]) -> some View {
        NavigationLink(value: Place.route(.grid(view: view, title: label))) { Label(label, systemImage: symbol) }.badge(counts[view] ?? 0)
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .grid(let v, let t): if v == "hidden" { HiddenView() } else { GridScreen(view: v, title: t) }
        case .day(let ids, let t, let s): GridScreen(view: "ids:" + ids.map(String.init).joined(separator: ","), title: t, subtitle: s)
        case .albums(let p, let t): AlbumsView(parent: p, title: t)
        case .album(let id): AlbumView(id: id)
        case .memory(let m): MemoryView(memory: m)
        case .places: PlacesView()
        case .duplicates: DuplicatesView()
        case .imports: ImportsView()
        case .suggestions: SuggestionsView()
        case .sources: SourcesView()
        case .addCloud: AddCloudView()
        case .copy: CopyView()
        case .google: GooglePhotosView()
        case .about: AboutView()
        }
    }
}

extension View {
    func routes() -> some View { navigationDestination(for: Route.self) { RouteView(route: $0) } }
}

struct SheetContent: View {
    let sheet: Sheet
    var body: some View {
        switch sheet {
        case .settings: SettingsView()
        case .importFiles: ImportView()
        case .info(let id): InfoView(id: id)
        case .edit(let id): EditorView(id: id)
        case .dateEdit(let ids): DateEditView(ids: ids)
        case .placeEdit(let ids): PlaceEditView(ids: ids)
        case .addToAlbum(let ids): AddToAlbumView(ids: ids)
        case .keywords(let ids): KeywordsView(ids: ids)
        case .smartAlbum(let id, let q): SmartAlbumView(id: id, query: q)
        }
    }
}
