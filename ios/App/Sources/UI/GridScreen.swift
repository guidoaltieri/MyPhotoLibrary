import PhotoEngine
import SwiftUI

/// Menu delle azioni su una foto (pressione prolungata).
@MainActor
func photoMenu(_ i: Item, view: String) -> UIMenu {
    let m = AppModel.shared
    func action(_ t: String, _ s: String, _ destructive: Bool = false, _ f: @escaping () -> Void) -> UIAction { UIAction(title: t, image: UIImage(systemName: s), attributes: destructive ? .destructive : []) { _ in f() } }
    if view == "deleted" {
        return UIMenu(children: [action("Recupera", "arrow.uturn.backward") { m.restore([i.id]) }, action("Elimina definitivamente", "trash", true) { m.purge([i.id]) }])
    }
    var list = [action(i.favorite ? "Togli dai preferiti" : "Preferito", i.favorite ? "heart.slash" : "heart") { m.toggleFavorite([i.id]) },
                action("Condividi…", "square.and.arrow.up") { m.share([i.id]) },
                action("Aggiungi a un album…", "rectangle.stack.badge.plus") { m.sheet = .addToAlbum([i.id]) },
                action("Informazioni", "info.circle") { m.sheet = .info(i.id) },
                action(i.hidden ? "Mostra nella libreria" : "Nascondi", i.hidden ? "eye" : "eye.slash") { m.hide([i.id], !i.hidden) }]
    if view.hasPrefix("album:"), let id = Int64(view.dropFirst(6)) {
        list.insert(action("Usa come copertina", "photo.artframe") { m.write { $0.setAlbumCover(id, i.id) } }, at: 3)
        list.insert(action("Rimuovi dall'album", "rectangle.stack.badge.minus") { m.write { $0.removeFromAlbum(id, [i.id]) } }, at: 4)
    }
    list.append(action("Elimina", "trash", true) { m.trash([i.id]) })
    return UIMenu(children: list)
}

/// Pulsanti per le foto selezionate, in fondo allo schermo.
struct SelectionBar: ToolbarContent {
    let view: String
    @Binding var selection: Set<Int64>
    @Binding var selecting: Bool
    @Environment(AppModel.self) private var model

    private var ids: [Int64] { Array(selection) }
    private func end() { selection = []; selecting = false }

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            if view == "deleted" {
                Button("Recupera") { model.restore(ids); end() }.disabled(selection.isEmpty)
                Spacer()
                Text(count).font(.footnote)
                Spacer()
                Button("Elimina", role: .destructive) { model.purge(ids); end() }.disabled(selection.isEmpty)
            } else {
                Button("Condividi", systemImage: "square.and.arrow.up") { model.share(ids); end() }.disabled(selection.isEmpty)
                Spacer()
                Button("Preferito", systemImage: "heart") { model.toggleFavorite(ids); end() }.disabled(selection.isEmpty)
                Spacer()
                Text(count).font(.footnote).fixedSize()
                Spacer()
                Button("Elimina", systemImage: "trash") { model.trash(ids); end() }.disabled(selection.isEmpty)
                Spacer()
                Menu("Altro", systemImage: "ellipsis.circle") {
                    Button("Aggiungi a un album…", systemImage: "rectangle.stack.badge.plus") { model.sheet = .addToAlbum(ids); end() }
                    if view.hasPrefix("album:"), let a = Int64(view.dropFirst(6)) { Button("Rimuovi dall'album", systemImage: "rectangle.stack.badge.minus") { let s = ids; model.write { $0.removeFromAlbum(a, s) }; end() } }
                    Button("Modifica data e ora…", systemImage: "calendar") { model.sheet = .dateEdit(ids); end() }
                    Button("Modifica luogo…", systemImage: "mappin.and.ellipse") { model.sheet = .placeEdit(ids); end() }
                    Button("Parole chiave…", systemImage: "tag") { model.sheet = .keywords(ids); end() }
                    if view == "hidden" { Button("Mostra nella libreria", systemImage: "eye") { model.hide(ids, false); end() } } else { Button("Nascondi", systemImage: "eye.slash") { model.hide(ids); end() } }
                }.disabled(selection.isEmpty)
            }
        }
    }

    private var count: String { selection.isEmpty ? "Seleziona" : Fmt.count(selection.count, "elemento", "elementi") }
}

/// Griglia di una vista qualsiasi: preferiti, video, un album, un giorno, una ricerca.
struct GridScreen: View {
    let view: String, title: String
    var subtitle = ""
    var query: String?
    @Environment(AppModel.self) private var model
    @AppStorage("columns") private var columns = 3
    @State private var items: [Item]?
    @State private var selection = Set<Int64>()
    @State private var selecting = false
    @State private var askPurge = false

    private struct Key: Hashable { let view: String, query: String?, version: Int }

    var body: some View {
        ZStack {
            if let items {
                if items.isEmpty { empty } else {
                    PhotoGrid(items: items, selection: $selection, selecting: selecting, columns: $columns, startAtEnd: !(view.contains(":") || view == "recents" || view == "deleted"),
                              onOpen: { model.open(items.map(\.id), at: $0, view: view) }, menu: { photoMenu($0, view: view) })
                        .ignoresSafeArea(edges: [.horizontal, .bottom])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .page()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let items, !items.isEmpty {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(title).font(.headline).lineLimit(1)
                        Text(subtitle.isEmpty ? Fmt.items(items.lazy.filter { !$0.isVideo }.count, items.lazy.filter(\.isVideo).count) : subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if view == "deleted" && !selecting { Button("Svuota") { askPurge = true } }
                    Button(selecting ? "Fine" : "Seleziona") { withAnimation { selecting.toggle(); selection = [] } }
                }
            }
            if selecting { SelectionBar(view: view, selection: $selection, selecting: $selecting) }
        }
        .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
        .confirmationDialog("I file verranno eliminati definitivamente dalla libreria Foto, dalle cartelle e dai cloud in cui si trovano.", isPresented: $askPurge, titleVisibility: .visible) {
            Button("Elimina \(Fmt.count(items?.count ?? 0, "elemento", "elementi"))", role: .destructive) { model.purge(items?.map(\.id) ?? []) }
        }
        .task(id: Key(view: view, query: query, version: model.version)) {
            let (v, q) = (view, query)
            let r = await model.read { $0.media(v, q.flatMap { try? Search.compile($0) }) }
            if !Task.isCancelled { items = r }
        }
    }

    @ViewBuilder private var empty: some View {
        switch view {
        case "favorites": EmptyState(title: "Nessun preferito", text: "Tocca il cuore in una foto per ritrovarla qui.", symbol: "heart")
        case "deleted": EmptyState(title: "Nessun elemento eliminato", text: "Le foto eliminate restano qui 30 giorni prima che ti venga proposto di rimuoverle.", symbol: "trash")
        case "hidden": EmptyState(title: "Nessun elemento nascosto", text: "Le foto nascoste non compaiono nella libreria, nei ricordi e nelle ricerche.", symbol: "eye.slash")
        case let v where v.hasPrefix("album:"): EmptyState(title: "Album vuoto", text: "Seleziona delle foto nella libreria e scegli «Aggiungi a un album».", symbol: "photo.stack")
        default: EmptyState(title: "Nessuna foto", text: "Qui non c'è ancora niente.", symbol: "photo")
        }
    }
}
