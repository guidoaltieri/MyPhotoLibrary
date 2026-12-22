import PhotoEngine
import SwiftUI

/// Cerca: testo libero come in Foto («mare luglio 2023») o la lingua di ricerca completa.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var query = ""
    @State private var rules = false
    @AppStorage("recent_searches") private var recentRaw = ""

    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }

    private struct Ideas { let years: [String], places: [(String, Item?)], keywords: [String], counts: [String: Int] }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .page().navigationTitle("Cerca").navigationBarTitleDisplayMode(query.isEmpty ? .automatic : .inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Luoghi, date, fotocamere, parole…")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .onSubmit(of: .search) { remember(text) }
            .task(id: text) { if !text.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }; if !Task.isCancelled { query = text.trimmingCharacters(in: .whitespaces) } }
    }

    @ViewBuilder private var content: some View {
        if query.isEmpty { ideas } else {
            switch Result(catching: { try Search.compile(query) }) {
            case .failure(let e): EmptyState(title: "Ricerca non valida", text: "\(e)", symbol: "exclamationmark.magnifyingglass")
            case .success: SearchResults(query: query, onOpen: { remember(query) })
            }
        }
    }

    private func remember(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard t.count > 1 else { return }
        recentRaw = ([t] + recent.filter { $0 != t }).prefix(8).joined(separator: "\n")
    }

    private var ideas: some View {
        Loaded({ l in Ideas(years: l.years(), places: l.placesSummary().prefix(10).map { ($0.place, l.item($0.coverId)) }, keywords: l.allKeywords(), counts: l.viewCounts()) }) { d in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if !recent.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { Text("Ricerche recenti").font(.title3.bold()); Spacer(); Button("Cancella") { recentRaw = "" }.font(.subheadline) }
                            chips(recent.map { ($0, $0, "clock") })
                        }
                    }
                    if !d.places.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Luoghi").font(.title3.bold())
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(d.places, id: \.0) { p, i in
                                        Button { text = "luogo:\"\(p)\"" } label: {
                                            VStack(spacing: 6) { Thumb(item: i).frame(width: 78, height: 78).clipShape(Circle()); Text(p.beforeComma).font(.caption).lineLimit(1).frame(width: 84) }
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }.scrollClipDisabled()
                        }
                    }
                    let types = Library.mediaTypes.filter { (d.counts[$0] ?? 0) > 0 }
                    if !types.isEmpty { VStack(alignment: .leading, spacing: 10) { Text("Tipi di media").font(.title3.bold()); chips(types.map { (Library.view($0).label, Library.mediaTypeQuery[$0] ?? "", CollectionsView.symbols[$0] ?? "photo") }) } }
                    if !d.years.isEmpty { VStack(alignment: .leading, spacing: 10) { Text("Anni").font(.title3.bold()); chips(d.years.map { ($0, $0, "calendar") }) } }
                    if !d.keywords.isEmpty { VStack(alignment: .leading, spacing: 10) { Text("Parole chiave").font(.title3.bold()); chips(d.keywords.prefix(24).map { ($0, "parola:\"\($0)\"", "tag") }) } }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Suggerimenti").font(.title3.bold())
                        Text("Prova «mare luglio 2023», «roma OR milano», «iso:>1600», «camera:iphone -is:screenshot», «durata:>1:00» o «data:2024-07-01..2024-07-15».").font(.subheadline).foregroundStyle(.secondary)
                        Button("Ricerca per criteri…") { rules = true }.font(.subheadline)
                    }
                }.padding(16).frame(maxWidth: 900).frame(maxWidth: .infinity, alignment: .leading)
            }.scrollDismissesKeyboard(.immediately)
        }
        .sheet(isPresented: $rules) { RulesView(title: "Ricerca per criteri", action: "Cerca") { text = $0; rules = false } }
    }

    private func chips(_ list: [(String, String, String)]) -> some View {
        FlowLayout(spacing: 8) { ForEach(list, id: \.1) { l, q, s in Button { text = q } label: { Label(l, systemImage: s).font(.subheadline).lineLimit(1) }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.primary) } }
    }
}

private struct SearchResults: View {
    let query: String, onOpen: () -> Void
    @Environment(AppModel.self) private var model
    @AppStorage("columns") private var columns = 3
    @State private var none = Set<Int64>()
    var body: some View {
        Loaded(query, { l in (try? Search.compile(query)).map { l.media("library", $0) } ?? [] }) { items in
            if items.isEmpty { ContentUnavailableView.search(text: query) } else {
                PhotoGrid(items: items, selection: $none, columns: $columns, onOpen: { onOpen(); model.open(items.map(\.id), at: $0) }, menu: { photoMenu($0, view: "library") })
                    .ignoresSafeArea(edges: [.horizontal, .bottom])
                    .safeAreaInset(edge: .top, spacing: 0) {
                        // qui e non nella barra: mentre si cerca iOS nasconde i pulsanti in alto
                        HStack {
                            Text(Fmt.items(items.lazy.filter { !$0.isVideo }.count, items.lazy.filter(\.isVideo).count)).foregroundStyle(.secondary)
                            Spacer()
                            Button("Salva come album smart", systemImage: "rectangle.stack.badge.plus") { model.sheet = .smartAlbum(nil, query) }
                        }.font(.footnote).padding(.horizontal, 16).padding(.vertical, 7).background(.bar)
                    }
            }
        }
    }
}

/// Elementi in fila che vanno a capo.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    private func place(_ width: CGFloat, _ subs: Subviews) -> ([CGPoint], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, out: [CGPoint] = [], w: CGFloat = 0
        for s in subs {
            let z = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + z.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += z.width + spacing; row = max(row, z.height); w = max(w, x - spacing)
        }
        return (out, CGSize(width: w, height: y + row))
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(p.width ?? .infinity, subviews).1 }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, o) in zip(subviews, place(b.width, subviews).0) { s.place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
}

/// Criteri di ricerca: campo, operatore, valore.
struct RulesEditor: View {
    @Binding var rules: [Search.Rule]
    @Binding var all: Bool

    var body: some View {
        Section { Picker("Deve corrispondere a", selection: $all) { Text("Tutti i criteri").tag(true); Text("Almeno uno").tag(false) } }.cardRow()
        ForEach(rules.indices, id: \.self) { n in
            Section { row(n) }.cardRow()
        }
        Button("Aggiungi un criterio", systemImage: "plus") { rules.append(.init(field: "place", op: "contains", value: "")) }.cardRow()
    }

    @ViewBuilder private func row(_ n: Int) -> some View {
        let r = rules[n], choices = Search.choices(for: r.field)
        Picker("Campo", selection: Binding(get: { r.field }, set: { f in rules[n] = .init(field: f, op: Search.ops(for: f)[0].key, value: Search.choices(for: f).first?.key ?? "") })) {
            ForEach(Search.fields.filter { !["person", "make"].contains($0.name) }, id: \.name) { Text($0.label).tag($0.name) }
        }
        Picker("Condizione", selection: $rules[n].op) { ForEach(Search.ops(for: r.field), id: \.key) { Text($0.label).tag($0.key) } }
        if choices.isEmpty {
            TextField(r.field == "date" || r.field == "added" ? "AAAA-MM-GG" : "Valore", text: $rules[n].value)
            if r.op == "between" { TextField("e", text: $rules[n].value2) }
        } else { Picker("Valore", selection: $rules[n].value) { ForEach(choices, id: \.key) { Text($0.label).tag($0.key) } } }
        if rules.count > 1 { Button("Togli questo criterio", role: .destructive) { rules.remove(at: n) } }
    }
}

struct RulesView: View {
    let title: String, action: String, done: (String) -> Void
    @State private var rules = [Search.Rule(field: "place", op: "contains", value: "")]
    @State private var all = true
    @State private var error: String?

    var body: some View {
        SheetPage(title: title) {
            Form {
                RulesEditor(rules: $rules, all: $all)
                if let error { Text(error).foregroundStyle(.red).font(.footnote).cardRow() }
            }
            .page()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(action) {
                let q = Search.rulesToQuery(rules, matchAll: all)
                do { _ = try Search.compile(q); if q.isEmpty { error = "Scrivi almeno un valore." } else { done(q) } } catch { self.error = "\(error)" }
            } } }
        }
    }
}

/// Album smart: nome e ricerca che lo riempie.
struct SmartAlbumView: View {
    let id: Int64?
    @State var query: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var rules = [Search.Rule(field: "place", op: "contains", value: "")]
    @State private var all = true
    @State private var byRules = false
    @State private var count: Int?
    @State private var error: String?

    init(id: Int64?, query: String) { self.id = id; _query = State(initialValue: query); _byRules = State(initialValue: id == nil && query.isEmpty) }

    private var q: String { byRules ? Search.rulesToQuery(rules, matchAll: all) : query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        SheetPage(title: id == nil ? "Nuovo album smart" : "Album smart") {
            Form {
                Section { TextField("Nome", text: $name) } footer: { Text("Un album smart si riempie da solo con le foto che corrispondono alla ricerca.") }.cardRow()
                if byRules { RulesEditor(rules: $rules, all: $all) } else {
                    Section("Ricerca") { TextField("es. luogo:roma anno:2023", text: $query, axis: .vertical).autocorrectionDisabled().textInputAutocapitalization(.never) }.cardRow()
                }
                Section {
                    Button(byRules ? "Scrivi la ricerca a mano" : "Usa i criteri") { if byRules { query = q }; byRules.toggle() }
                    if let error { Text(error).foregroundStyle(.red).font(.footnote) } else if let count { Text(Fmt.count(count, "elemento corrisponde", "elementi corrispondono")).foregroundStyle(.secondary) }
                }.cardRow()
            }
            .page()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Salva", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || q.isEmpty || error != nil) } }
        }
        .task { if let id, let a = await model.read({ $0.album(id) }) { name = a.name } }
        .task(id: q) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do { let c = try Search.compile(q); error = nil; let n = await model.read { $0.count("library", c) }; count = q.isEmpty ? nil : n.photos + n.videos } catch { self.error = "\(error)"; count = nil }
        }
    }

    private func save() {
        let (n, s) = (name.trimmingCharacters(in: .whitespaces), q)
        model.write { l in if let id { l.renameAlbum(id, n); l.updateSmartAlbum(id, query: s) } else { l.createAlbum(n, kind: "smart", query: s) } }
        model.say(id == nil ? "Album smart «\(n)» creato" : "Album smart aggiornato")
        dismiss()
    }
}
