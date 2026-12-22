import LocalAuthentication
import PhotoEngine
import SwiftUI

/// Raccolte: album, preferiti, luoghi, tipi di media, utilità.
struct CollectionsView: View {
    @Environment(AppModel.self) private var model
    static let symbols = ["videos": "video", "selfies": "person.crop.square", "live": "livephoto", "portrait": "cube", "panorama": "pano", "slomo": "slowmo", "burst": "square.stack.3d.down.right",
                          "animated": "square.stack.3d.forward.dottedline", "screenshots": "camera.viewfinder", "screenrec": "record.circle", "raw": "r.square", "edited": "slider.horizontal.3"]

    private struct Data { let counts: [String: Int], albums: [Album], covers: [String: Item], places: Int }

    private static func load(_ l: Library) -> Data {
        var c: [String: Item] = [:]
        for v in ["favorites", "recents", "geotagged"] { c[v] = l.media(v, order: v == "recents" ? nil : "taken DESC", limit: 1).first }
        return Data(counts: l.viewCounts(), albums: l.albums(), covers: c, places: l.placesSummary().count)
    }

    var body: some View {
        Loaded(0, Self.load) { d in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 12)], spacing: 12) {
                        Tile(title: "Preferiti", count: d.counts["favorites"] ?? 0, item: d.covers["favorites"], symbol: "heart.fill", route: .grid(view: "favorites", title: "Preferiti"))
                        Tile(title: "Aggiunti di recente", count: nil, item: d.covers["recents"], symbol: "clock.fill", route: .grid(view: "recents", title: "Aggiunti di recente"))
                        Tile(title: "Luoghi", count: d.places, item: d.covers["geotagged"], symbol: "map.fill", route: .places)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Album", destination: Route.albums(nil, "Album"))
                        if d.albums.isEmpty { NewAlbumButton() } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 12) { ForEach(d.albums) { AlbumTile(album: $0).frame(width: 150) } }
                            }.scrollClipDisabled()
                        }
                    }
                    let types = (Library.mediaTypes + ["edited"]).filter { (d.counts[$0] ?? 0) > 0 }
                    if !types.isEmpty {
                        group("Tipi di media") {
                            ForEach(types, id: \.self) { t in
                                Line(title: Library.view(t).label, symbol: Self.symbols[t] ?? "photo", count: d.counts[t], route: .grid(view: t, title: Library.view(t).label), last: t == types.last)
                            }
                        }
                    }
                    group("Utilità") {
                        Line(title: "Duplicati", symbol: "square.on.square", route: .duplicates)
                        Line(title: "Suggerimenti", symbol: "wand.and.stars", route: .suggestions)
                        Line(title: "Importazioni", symbol: "square.and.arrow.down", route: .imports)
                        Line(title: "Sorgenti e cloud", symbol: "externaldrive", route: .sources)
                        Line(title: "Copia su un cloud", symbol: "icloud.and.arrow.up", route: .copy)
                        Line(title: "Google Foto", symbol: "g.circle", route: .google)
                        Line(title: "Nascosti", symbol: "eye.slash", route: .grid(view: "hidden", title: "Nascosti"))
                        Line(title: "Eliminati di recente", symbol: "trash", count: d.counts["deleted"], route: .grid(view: "deleted", title: "Eliminati di recente"), last: true)
                    }
                }
                .padding(16).frame(maxWidth: 900).frame(maxWidth: .infinity)
            }
        }
        .page().navigationTitle("Raccolte")
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { SectionTitle<Route>(title: title); Card { VStack(spacing: 0) { content() } } }
    }
}

struct Card<C: View>: View {
    @Environment(\.palette) private var palette
    @ViewBuilder let content: C
    var body: some View { content.background(palette.card, in: RoundedRectangle(cornerRadius: corner, style: .continuous)) }
}

private struct Line: View {
    let title: String, symbol: String
    var count: Int?
    let route: Route
    var last = false
    var body: some View {
        NavigationLink(value: route) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: symbol).font(.body).foregroundStyle(.tint).frame(width: 26)
                    Text(title)
                    Spacer()
                    if let count { Text(Fmt.thousands(count)).foregroundStyle(.secondary).monospacedDigit() }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }.padding(.horizontal, 14).padding(.vertical, 12)
                if !last { Divider().padding(.leading, 54) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

/// Riquadro con una foto e il titolo sopra.
private struct Tile: View {
    let title: String, count: Int?, item: Item?, symbol: String, route: Route
    @Environment(\.palette) private var palette
    var body: some View {
        NavigationLink(value: route) {
            ZStack(alignment: .bottomLeading) {
                if let item { Thumb(item: item, size: .medium); LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom) } else {
                    palette.card
                    Image(systemName: symbol).font(.largeTitle).foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    if let count { Text(Fmt.thousands(count)).font(.subheadline).opacity(0.85) }
                }.foregroundStyle(item == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white)).padding(12)
            }
            .aspectRatio(1.25, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityLabel(title + (count.map { ", \($0)" } ?? ""))
    }
}

struct AlbumTile: View {
    let album: Album
    @Environment(\.palette) private var palette
    var body: some View {
        NavigationLink(value: album.kind == "folder" ? Route.albums(album.id, album.name) : .album(album.id)) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    if let c = album.cover { Thumb(item: c, size: .small) } else { palette.card; Image(systemName: album.kind == "folder" ? "folder" : "photo.stack").font(.title).foregroundStyle(.tertiary) }
                }
                .aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if album.kind != "album" { Image(systemName: album.kind == "smart" ? "gearshape.fill" : "folder.fill").font(.caption2).foregroundStyle(.white).padding(5).background(.black.opacity(0.35), in: Circle()).padding(7) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(album.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(album.kind == "folder" ? Fmt.count(album.count, "album", "album") : Fmt.thousands(album.count)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore)
        .accessibilityLabel("\(album.kind == "smart" ? "Album smart" : album.kind == "folder" ? "Cartella" : "Album") \(album.name), \(album.count)").accessibilityAddTraits(.isButton)
    }
}

/// Richiesta di un nome (nuovo album, cartella, rinomina).
struct NameAlert: ViewModifier {
    let title: String
    @Binding var shown: Bool
    @State private var text = ""
    let initial: String, done: (String) -> Void
    func body(content: Content) -> some View {
        content.alert(title, isPresented: $shown) {
            TextField("Nome", text: $text)
            Button("Annulla", role: .cancel) {}
            Button("OK") { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { done(t) } }
        }
        .onChange(of: shown) { if shown { text = initial } }
    }
}
extension View {
    func askName(_ title: String, _ shown: Binding<Bool>, initial: String = "", _ done: @escaping (String) -> Void) -> some View { modifier(NameAlert(title: title, shown: shown, initial: initial, done: done)) }
}

private struct NewAlbumButton: View {
    @Environment(AppModel.self) private var model
    @State private var ask = false
    var body: some View {
        Button { ask = true } label: { Card { Label("Crea il primo album", systemImage: "plus").padding(14).frame(maxWidth: .infinity) } }
            .askName("Nuovo album", $ask) { n in model.write { $0.createAlbum(n) } }
    }
}

struct AlbumsView: View {
    let parent: Int64?, title: String
    @Environment(AppModel.self) private var model
    @State private var newAlbum = false
    @State private var newFolder = false
    @State private var target: Album?
    @State private var renaming = false
    @State private var deleting = false

    var body: some View {
        Loaded(parent, { l in (l.albums(parent: parent), l.albums(allLevels: true).filter { $0.kind == "folder" }) }) { albums, folders in
            if albums.isEmpty { EmptyState(title: "Nessun album", text: "Crea un album con +, oppure un album smart che si riempie da solo.", symbol: "rectangle.stack") } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)], spacing: 18) {
                        ForEach(albums) { a in
                            AlbumTile(album: a).contextMenu {
                                Button("Rinomina…", systemImage: "pencil") { target = a; renaming = true }
                                if a.kind == "smart" { Button("Modifica i criteri…", systemImage: "gearshape") { model.sheet = .smartAlbum(a.id, a.query) } }
                                Menu("Sposta in", systemImage: "folder") {
                                    if a.parentId != nil { Button("Livello principale") { model.write { $0.moveAlbum(a.id, to: nil) } } }
                                    ForEach(folders.filter { $0.id != a.id && $0.id != a.parentId && a.kind != "folder" }) { f in Button(f.name) { model.write { $0.moveAlbum(a.id, to: f.id) } } }
                                }.disabled(a.parentId == nil && (folders.isEmpty || a.kind == "folder"))
                                Button("Elimina…", systemImage: "trash", role: .destructive) { target = a; deleting = true }
                            }
                        }
                    }.padding(16)
                }
            }
        }
        .page().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Nuovo", systemImage: "plus") {
                Button("Nuovo album…", systemImage: "rectangle.stack.badge.plus") { newAlbum = true }
                Button("Nuovo album smart…", systemImage: "gearshape") { model.sheet = .smartAlbum(nil, "") }
                if parent == nil { Button("Nuova cartella…", systemImage: "folder.badge.plus") { newFolder = true } }
            }
        }
        .askName("Nuovo album", $newAlbum) { n in model.write { $0.createAlbum(n, parent: parent) } }
        .askName("Nuova cartella", $newFolder) { n in model.write { $0.createAlbum(n, kind: "folder", parent: parent) } }
        .askName("Rinomina", $renaming, initial: target?.name ?? "") { n in if let t = target { model.write { $0.renameAlbum(t.id, n) } } }
        .confirmationDialog(target?.kind == "folder" ? "Eliminare la cartella e gli album che contiene? Le foto restano nella libreria." : "Eliminare l'album? Le foto restano nella libreria.", isPresented: $deleting, titleVisibility: .visible) {
            Button("Elimina «\(target?.name ?? "")»", role: .destructive) { if let t = target { model.write { $0.deleteAlbum(t.id) } } }
        }
    }
}

struct AlbumView: View {
    let id: Int64
    @Environment(AppModel.self) private var model
    @State private var show = false
    @State private var ids: [Int64] = []
    var body: some View {
        Loaded(id, { $0.album(id) }) { a in
            if let a {
                GridScreen(view: "album:\(a.id)", title: a.name).toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Album", systemImage: "ellipsis") {
                            Button("Presentazione", systemImage: "play.rectangle") { Task { ids = await model.read { $0.media("album:\(id)").map(\.id) }; show = !ids.isEmpty } }
                            if a.kind == "smart" { Button("Modifica i criteri…", systemImage: "gearshape") { model.sheet = .smartAlbum(a.id, a.query) } }
                        }
                    }
                }
            } else { EmptyState(title: "Album eliminato", text: "Questo album non esiste più.", symbol: "rectangle.stack") }
        }
        .page()
        .fullScreenCover(isPresented: $show) { SlideshowView(ids: ids, start: 0) }
    }
}

struct AddToAlbumView: View {
    let ids: [Int64]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var ask = false
    var body: some View {
        SheetPage(title: "Aggiungi a un album") {
            Loaded({ $0.albums(allLevels: true).filter { $0.kind == "album" } }) { albums in
                List {
                    Button { ask = true } label: { Label("Nuovo album…", systemImage: "plus") }.cardRow()
                    Section {
                        ForEach(albums) { a in
                            Button { add(a.id, a.name) } label: {
                                HStack(spacing: 12) {
                                    Thumb(item: a.cover).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading) { Text(a.name); Text(Fmt.thousands(a.count)).font(.caption).foregroundStyle(.secondary) }
                                }
                            }.foregroundStyle(.primary)
                        }
                    }.cardRow()
                }.page()
            }
        }
        .askName("Nuovo album", $ask) { n in Task { let id = await model.read { $0.createAlbum(n) }; add(id, n) } }
        .presentationDetents([.medium, .large])
    }

    private func add(_ id: Int64, _ name: String) {
        Task { let n = await model.read { $0.addToAlbum(id, ids) }; model.changed(now: true); model.say(n == 0 ? "Già in «\(name)»" : "\(Fmt.count(n, "elemento aggiunto", "elementi aggiunti")) a «\(name)»"); dismiss() }
    }
}

/// Nascosti: si aprono con Face ID, Touch ID o il codice, se l'iPhone ne ha uno.
struct HiddenView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.hiddenUnlocked { GridScreen(view: "hidden", title: "Nascosti") } else {
            ContentUnavailableView { Label("Nascosti", systemImage: "lock") } description: { Text("Gli elementi nascosti sono protetti.") } actions: { Button("Mostra", action: unlock).buttonStyle(.borderedProminent) }
                .page().navigationTitle("Nascosti").navigationBarTitleDisplayMode(.inline).onAppear(perform: unlock)
        }
    }

    private func unlock() {
        let c = LAContext()
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { model.hiddenUnlocked = true; return }
        Task { if (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Mostrare gli elementi nascosti")) == true { model.hiddenUnlocked = true } }
    }
}
