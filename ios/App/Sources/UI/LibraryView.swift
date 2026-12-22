import PhotoEngine
import SwiftUI

/// Libreria per Anni, Mesi, Giorni e Tutte, come in Foto. Passando da un livello all'altro si resta
/// nello stesso periodo.
struct LibraryView: View {
    enum Level: String, CaseIterable, Identifiable {
        case years, months, days, all
        var id: String { rawValue }
        var label: String { ["years": "Anni", "months": "Mesi", "days": "Giorni", "all": "Tutte"][rawValue]! }
        var group: PhotoEngine.Level? { self == .years ? .year : self == .months ? .month : self == .days ? .day : nil }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @AppStorage("library_level") private var level = Level.all
    @AppStorage("columns") private var columns = 3
    @State private var items: [Item]?
    @State private var groups: [Level: [Period]] = [:]
    @State private var expired: [Int64] = []
    @State private var selection = Set<Int64>()
    @State private var selecting = false
    @State private var period = ""                      // ciò che si vede ora: «12–14 luglio 2024»
    @State private var date: Double?                    // data al centro, per cambiare livello
    @State private var focus: (index: Int, token: Int)?
    @State private var position: String?

    var body: some View {
        // uno sfondo sempre presente: i modificatori di una vista vuota (e la lettura della libreria) non partirebbero
        ZStack { Color.clear; content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .page()
            .navigationTitle("Libreria").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top, spacing: 0) { banners }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Libreria").font(.headline)
                        if !period.isEmpty { Text(period).font(.caption).foregroundStyle(.secondary).lineLimit(1).contentTransition(.opacity) }
                    }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                }
                if !selecting { ToolbarItem(placement: .topBarLeading) { mainMenu } }
                if level == .all, items?.isEmpty == false {
                    ToolbarItem(placement: .topBarTrailing) { Button(selecting ? "Fine" : "Seleziona") { withAnimation { selecting.toggle(); selection = [] } } }
                }
                if selecting { SelectionBar(view: "library", selection: $selection, selecting: $selecting) }
            }
            .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
            .overlay(alignment: .bottom) { if !selecting, items?.isEmpty == false { bottomControls } }
            .task(id: model.version) { await reload() }
            .onChange(of: position) { if level != .all { describe() } }
    }

    @ViewBuilder private var content: some View {
        if let items {
            if items.isEmpty { emptyLibrary } else if level == .all {
                PhotoGrid(items: items, selection: $selection, selecting: selecting, columns: $columns, startAtEnd: true, focus: focus, bottomInset: selecting ? 0 : 52,
                          onOpen: { model.open(items.map(\.id), at: $0) }, onVisible: visible, menu: { photoMenu($0, view: "library") })
                    .ignoresSafeArea(edges: [.horizontal, .bottom])
            } else {
                GroupList(level: level, groups: groups[level] ?? [], position: $position) { g in go(level == .years ? .months : .days, to: g) }
            }
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 8) {
            if let t = model.task { TaskBar(task: t).transition(.opacity) }
            Picker("Periodo", selection: Binding(get: { level }, set: { go($0) })) { ForEach(Level.allCases) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented).frame(maxWidth: 420).padding(4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
        .animation(.easeOut(duration: 0.2), value: model.task == nil)
    }

    private var mainMenu: some View {
        Menu("Menu", systemImage: "line.3.horizontal") {
            Button("Importa…", systemImage: "square.and.arrow.down") { model.sheet = .importFiles }
            NavigationLink(value: Route.sources) { Label("Sorgenti e cloud", systemImage: "externaldrive") }
            NavigationLink(value: Route.copy) { Label("Copia su un cloud", systemImage: "icloud.and.arrow.up") }
            NavigationLink(value: Route.google) { Label("Google Foto", systemImage: "g.circle") }
            Divider()
            Button("Impostazioni", systemImage: "gearshape") { model.sheet = .settings }
        }
        .accessibilityIdentifier("menu-principale")
    }

    @ViewBuilder private var banners: some View {
        if model.photoAccess == .limited || !expired.isEmpty {
            VStack(spacing: 0) {
                if model.photoAccess == .limited { banner("MyPhotoLibrary vede solo le foto che hai scelto.", "Gestisci") { model.requestAccess() } }
                if !expired.isEmpty { banner("\(Fmt.count(expired.count, "elemento eliminato", "elementi eliminati")) da più di 30 giorni.", "Rimuovi") { model.purge(expired) } }
            }
        }
    }

    private func banner(_ text: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack { Text(text).font(.footnote); Spacer(); Button(button, action: action).font(.footnote.bold()) }.padding(.horizontal, 16).padding(.vertical, 9).background(palette.card)
    }

    @ViewBuilder private var emptyLibrary: some View {
        if model.photoAccess == .denied || model.photoAccess == .restricted || model.photoAccess == .notDetermined {
            ContentUnavailableView {
                Label("Accesso alle foto", systemImage: "photo.on.rectangle.angled")
            } description: { Text("Per mostrare le foto e i video dell'iPhone (iCloud compreso) serve il permesso di accesso. Puoi anche collegare solo cartelle e cloud.") } actions: {
                Button("Consenti l'accesso") { model.requestAccess() }.buttonStyle(.borderedProminent)
                NavigationLink("Sorgenti e cloud", value: Route.sources)
            }
        } else if model.task != nil || !model.ready {
            VStack(spacing: 12) { ProgressView(); Text(model.task?.label ?? "Lettura della libreria").foregroundStyle(.secondary) }
        } else {
            EmptyState(title: "Nessuna foto", text: "Le foto dell'iPhone, delle cartelle e dei cloud collegati compaiono qui.", symbol: "photo.on.rectangle")
        }
    }

    // MARK: dati e posizione

    private func reload() async {
        let r = await model.read { l -> ([Item], [Level: [Period]], [Int64]) in
            let items = l.media()
            var g: [Level: [Period]] = [:]
            for v in Level.allCases { if let k = v.group { g[v] = Library.groups(k, of: items, perGroup: v == .days ? 9 : 6) } }
            return (items, g, l.expiredDeleted())
        }
        guard !Task.isCancelled else { return }
        if position == nil, let g = r.1[level] { position = g.last?.key }
        (items, groups, expired) = r
        if level != .all { describe() }
    }

    private func visible(_ first: Int, _ last: Int) {
        guard let items, level == .all, first < items.count, last < items.count else { return }
        date = items[(first + last) / 2].taken
        period = Fmt.dateRange(items[first].taken, items[last].taken)
    }

    private func describe() {
        guard level != .all, let g = groups[level]?.first(where: { $0.key == position }) ?? groups[level]?.last else { return }
        period = level == .years ? "" : level == .months ? String(Fmt.dt(g.start).year) : Fmt.month(g.start)
    }

    /// Cambia livello restando sul periodo in vista (o su quello toccato).
    private func go(_ new: Level, to tapped: Period? = nil) {
        guard new != level else { return }
        if let tapped { date = tapped.start } else if let g = groups[level]?.first(where: { $0.key == position }), date.map({ $0 < g.start || $0 > g.end }) ?? true { date = g.end }
        if new == .all {
            if let d = date, let items, let i = items.lastIndex(where: { $0.taken <= d }) ?? items.indices.first { focus = (i, (focus?.token ?? 0) + 1) }
        } else {
            let list = groups[new] ?? []
            position = (date.flatMap { d in list.last { $0.start <= d } } ?? (date == nil ? list.last : list.first))?.key
        }
        level = new
        describe()
    }
}

private struct GroupList: View {
    let level: LibraryView.Level, groups: [Period]
    @Binding var position: String?
    let onOpen: (Period) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: level == .days ? 26 : 14) {
                ForEach(groups) { g in
                    // i margini stanno nelle schede: con lo scorrimento agganciato, attorno alla colonna la sposterebbero di lato
                    Group { if level == .days { DayCard(group: g) } else { GroupCard(group: g, big: level == .years) { onOpen(g) }.padding(.horizontal, 14) } }
                        .frame(maxWidth: 820).frame(maxWidth: .infinity)
                }
            }
            .scrollTargetLayout()
            .padding(.top, 10)
        }
        .scrollPosition(id: $position, anchor: .top)
        .contentMargins(.bottom, 64, for: .scrollContent)
        .id(level)
    }
}

/// Scheda di un anno o di un mese: le foto migliori con il titolo sopra.
private struct GroupCard: View {
    let group: Period, big: Bool
    let action: () -> Void

    private var title: String { big ? group.key : Fmt.month(group.start) }
    private var subtitle: String { (big ? [] : [group.places.prefix(2).map(\.beforeComma).joined(separator: ", ")]).filter { !$0.isEmpty }.joined() }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                mosaic
                LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0)], startPoint: .top, endPoint: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(big ? .largeTitle.bold() : .title2.bold())
                    Text([subtitle, Fmt.items(group.photos, group.videos)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline.weight(.medium)).opacity(0.92)
                }
                .foregroundStyle(.white).padding(16).shadow(color: .black.opacity(0.3), radius: 3)
            }
            .aspectRatio(big ? 1.25 : 1.5, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(Fmt.items(group.photos, group.videos))")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var mosaic: some View {
        let b = group.best
        if b.count >= 3 && !big {
            GeometryReader { g in
                HStack(spacing: 2) {
                    Thumb(item: b[b.count / 2], size: .medium).frame(width: g.size.width * 0.66)
                    VStack(spacing: 2) { Thumb(item: b[0]); Thumb(item: b[b.count - 1]) }
                }
            }
        } else { Thumb(item: b.isEmpty ? nil : b[b.count / 2], size: .medium) }
    }
}

/// Un giorno: data, luoghi e le foto migliori.
private struct DayCard: View {
    let group: Period
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: Route.day(ids: group.ids, title: Fmt.relativeDay(group.start), subtitle: Fmt.dayLong(group.start))) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Fmt.relativeDay(group.start)).font(.title3.bold())
                        if !group.places.isEmpty { Text(group.places.map(\.beforeComma).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    if group.count > group.best.count { Text("Mostra tutte (\(Fmt.thousands(group.count)))").font(.subheadline).foregroundStyle(.tint) }
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain).padding(.horizontal, 16)
            mosaic
        }
    }

    /// La prima foto in grande, poi file da tre.
    private var mosaic: some View {
        let b = group.best, hero = b.count % 3 == 1 || b.count == 2 ? 1 : 0
        return VStack(spacing: 2) {
            if hero == 1 { cell(0).aspectRatio(1.6, contentMode: .fit) }
            ForEach(Array(stride(from: hero, to: b.count, by: 3)), id: \.self) { s in
                let row = Array(s..<min(s + 3, b.count))
                HStack(spacing: 2) { ForEach(row, id: \.self) { cell($0).aspectRatio(row.count == 1 ? 1.6 : row.count == 2 ? 1.2 : 1, contentMode: .fit) } }
            }
        }
    }

    private func cell(_ n: Int) -> some View {
        let i = group.best[n]
        return Button { model.open(group.best.map(\.id), at: n) } label: {
            Thumb(item: i, size: group.best.count < 3 ? .medium : .small).overlay(alignment: .bottomTrailing) {
                if i.isVideo { Text(Fmt.duration(i.duration)).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.white).shadow(radius: 2).padding(6) }
            }
        }.buttonStyle(.plain)
    }
}
