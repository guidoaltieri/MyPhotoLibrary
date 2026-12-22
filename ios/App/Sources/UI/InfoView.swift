import MapKit
import PhotoEngine
import SwiftUI

/// Informazioni di una foto: didascalia, data, luogo, scatto, file, album.
struct InfoView: View {
    let id: Int64
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var caption = ""
    @State private var captionLoaded = false
    @State private var sub: Sheet?

    var body: some View {
        SheetPage(title: "Informazioni") {
            Loaded(id, { $0.detail(id) }) { d in if let d { details(d) } }.page()
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $sub) { SheetContent(sheet: $0) }
    }

    private func details(_ d: ItemDetail) -> some View {
        let i = d.item
        return List {
            Section {
                TextField("Aggiungi una didascalia", text: $caption, axis: .vertical).submitLabel(.done)
                    .onAppear { if !captionLoaded { caption = d.s("caption") ?? ""; captionLoaded = true } }
                    .onChange(of: caption) { _, t in if t.hasSuffix("\n") { caption = String(t.dropLast()); UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                    .onDisappear { let c = caption.trimmingCharacters(in: .whitespacesAndNewlines); if c != (d.s("caption") ?? "") { model.write { $0.setCaption(id, c) } } }
            }.cardRow()
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.dayLong(i.taken).capitalizedFirst)
                        Text(Fmt.time(i.taken) + (d.row.bool("taken_guess") ? " · data stimata" : "")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Modifica") { sub = .dateEdit([id]) }
                }
            }.cardRow()
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text([d.s("make"), d.s("model")].compactMap { $0 }.joined(separator: " ").nonEmptyText ?? (i.isVideo ? "Video" : "Fotocamera non indicata")).font(.headline)
                        Spacer()
                        Text(fileExtension(i.name).uppercased()).font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(palette.raised, in: RoundedRectangle(cornerRadius: 5))
                    }
                    if let l = d.s("lens") { Text(l).font(.subheadline).foregroundStyle(.secondary) }
                    Text([Fmt.megapixels(i.width, i.height).nonEmptyText, "\(i.width) × \(i.height)", i.filesize > 0 ? Fmt.size(i.filesize) : nil, i.isVideo ? Fmt.duration(i.duration) : nil].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                    let shot = [d.i("iso").map { "ISO \($0)" }, Fmt.focal(d.d("focal35") ?? d.d("focal")).nonEmptyText, Fmt.aperture(d.d("fnumber")).nonEmptyText, Fmt.exposure(d.d("exposure")).nonEmptyText].compactMap { $0 }
                    if !shot.isEmpty { Divider(); HStack { ForEach(shot, id: \.self) { Text($0).font(.footnote.weight(.medium)).monospacedDigit().frame(maxWidth: .infinity) } } }
                }.padding(.vertical, 2)
            }.cardRow()
            Section {
                if let la = i.lat, let lo = i.lon {
                    Map(initialPosition: .region(.init(center: .init(latitude: la, longitude: lo), latitudinalMeters: 3000, longitudinalMeters: 3000)), interactionModes: []) { Marker("", coordinate: .init(latitude: la, longitude: lo)) }
                        .frame(height: 160).listRowInsets(EdgeInsets()).accessibilityHidden(true)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.place?.nonEmptyText ?? (i.lat == nil ? "Nessun luogo" : "Luogo senza nome"))
                        if i.lat != nil { Text(Fmt.coords(i.lat, i.lon)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                    }
                    Spacer()
                    Button(i.lat == nil ? "Aggiungi" : "Modifica") { sub = .placeEdit([id]) }
                }
            }.cardRow()
            Section {
                Button { sub = .keywords([id]) } label: { LabeledContent("Parole chiave", value: d.keywords.isEmpty ? "Aggiungi" : d.keywords.joined(separator: ", ")) }.foregroundStyle(.primary)
                LabeledContent("Album", value: d.albums.isEmpty ? "Nessuno" : d.albums.map(\.name).joined(separator: ", "))
                if let e = i.edits { LabeledContent("Modifiche", value: Recipe(json: e).summary) }
            }.cardRow()
            Section("File") {
                LabeledContent("Nome", value: i.name.isEmpty ? "In lettura…" : i.name)
                LabeledContent("Sorgente", value: d.sourceName)
                if d.sourceKind != "device" { LabeledContent("Cartella", value: dirname(i.relpath).nonEmptyText ?? "/") }
                if let a = i.added { LabeledContent("Aggiunta", value: Fmt.shortDate(a)) }
            }.cardRow()
            let extra = d.exif.filter { $0.key != "Nome file" }
            if !extra.isEmpty { Section { DisclosureGroup("Tutti i dati di scatto") { ForEach(extra, id: \.key) { LabeledContent($0.key, value: $0.value).font(.subheadline) } } }.cardRow() }
        }
        .listSectionSpacing(14)
    }
}

/// Data e ora: la stessa per tutte, oppure uno spostamento che conserva le distanze.
struct DateEditView: View {
    let ids: [Int64]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var first = 0.0
    @State private var text = ""
    @State private var shift = true

    var body: some View {
        SheetPage(title: "Data e ora") {
            Form {
                Section { Text(text).foregroundStyle(.secondary) }.cardRow()
                Section {
                    DatePicker("Nuova data", selection: $date).datePickerStyle(.graphical)
                    if ids.count > 1 { Picker("Le altre foto", selection: $shift) { Text("Mantengono le distanze").tag(true); Text("Prendono la stessa data").tag(false) } }
                } footer: { Text("Cambia la data solo in MyPhotoLibrary: il file originale non viene toccato.") }.cardRow()
            }.page()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Salva") {
                let t = date.timeIntervalSince1970, d = t - first
                let all = ids, s = shift && ids.count > 1
                model.write { s ? $0.shiftTaken(all, by: d) : $0.setTaken(all, to: t) }
                model.say("Data aggiornata"); dismiss()
            } } }
        }
        .task {
            let items = await model.read { $0.items(ids) }
            first = items.map(\.taken).min() ?? Fmt.now()
            date = Date(timeIntervalSince1970: first)
            text = Suggestions.dateDescription(items)
        }
    }
}

/// Luogo: ricerca di una località (senza rete) o coordinate, con la mappa.
struct PlaceEditView: View {
    let ids: [Int64]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var camera = MapCameraPosition.automatic
    @State private var point: CLLocationCoordinate2D?
    @State private var name = ""

    var body: some View {
        SheetPage(title: "Luogo") {
            VStack(spacing: 0) {
                MapReader { proxy in
                    Map(position: $camera) { if let point { Marker(name.isEmpty ? "Qui" : name, coordinate: point) } }
                        .onTapGesture { p in if let c = proxy.convert(p, from: .local) { choose(c, PlaceNames.nearest(lat: c.latitude, lon: c.longitude)?.name ?? "", move: false) } }
                }.frame(minHeight: 220)
                List {
                    Section { Text(name.isEmpty ? text : name).foregroundStyle(.secondary) } footer: { Text("Cerca una località, scrivi le coordinate o tocca la mappa.") }.cardRow()
                    ForEach(results, id: \.self) { p in Button { query = ""; choose(.init(latitude: p.lat, longitude: p.lon), p.name) } label: { Label(p.name, systemImage: "mappin") }.foregroundStyle(.primary) }.cardRow()
                    Button("Togli il luogo", role: .destructive) { let all = ids; model.write { $0.setLocation(all, lat: nil, lon: nil, place: nil) }; dismiss() }.cardRow()
                }.page()
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Città, zona o 45.46, 9.19")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Salva") {
                guard let p = point else { return }
                let (all, n) = (ids, name)
                model.write { $0.setLocation(all, lat: p.latitude, lon: p.longitude, place: n.isEmpty ? nil : n) }
                model.say("Luogo aggiornato"); dismiss()
            }.disabled(point == nil) } }
        }
        .task {
            let items = await model.read { $0.items(ids) }
            text = Suggestions.placeDescription(items)
            if let i = items.first(where: { $0.lat != nil }) { camera = .region(.init(center: .init(latitude: i.lat!, longitude: i.lon!), latitudinalMeters: 20000, longitudinalMeters: 20000)) }
        }
        .task(id: query) {
            if let c = MediaInfo.parseCoords(query) { results = []; choose(.init(latitude: c.lat, longitude: c.lon), PlaceNames.nearest(lat: c.lat, lon: c.lon)?.name ?? ""); return }
            let q = query
            results = await Task.detached { PlaceNames.search(q) }.value
        }
    }

    private func choose(_ c: CLLocationCoordinate2D, _ n: String, move: Bool = true) {
        point = c; name = n
        if move { withAnimation { camera = .region(.init(center: c, latitudinalMeters: 20000, longitudinalMeters: 20000)) } }
    }
}

struct KeywordsView: View {
    let ids: [Int64]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words: [String] = []
    @State private var known: [String] = []
    @State private var new = ""

    var body: some View {
        SheetPage(title: "Parole chiave") {
            List {
                Section { TextField("Nuova parola chiave", text: $new).onSubmit { add(new); new = "" } }.cardRow()
                Section { ForEach(words, id: \.self) { Text($0) }.onDelete { words.remove(atOffsets: $0) } } footer: { if !words.isEmpty { Text("Scorri verso sinistra per togliere una parola.") } }.cardRow()
                let others = known.filter { !words.contains($0) }
                if !others.isEmpty { Section("Già usate") { ForEach(others, id: \.self) { w in Button(w) { add(w) } } }.cardRow() }
            }.page()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Salva") { add(new); let (i, w) = (ids, words); model.write { $0.setKeywords(i, w) }; dismiss() } } }
        }
        .task { (words, known) = await model.read { l in (Array(Set(ids.flatMap { l.keywords($0) })).sorted(), l.allKeywords()) } }
        .presentationDetents([.medium, .large])
    }

    private func add(_ w: String) { let t = w.trimmingCharacters(in: .whitespaces); if !t.isEmpty, !words.contains(t) { words.append(t) } }
}
