import PhotoEngine
import SwiftUI

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var askAll = false
    var body: some View {
        Loaded({ $0.duplicates() }) { groups in
            if groups.isEmpty { EmptyState(title: "Nessun duplicato", text: "Le foto uguali vengono cercate con calma dopo ogni aggiornamento della libreria. Quelle sui cloud si confrontano per dimensione e data.", symbol: "square.on.square") } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        Text("Unendole resta la versione migliore, con preferiti, album e parole chiave di tutte. Le altre vanno in «Eliminati di recente».").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 16)
                        ForEach(groups, id: \.[0].id) { g in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    VStack(alignment: .leading) { Text(Fmt.day(g[0].taken)).font(.headline); Text("\(g.count) versioni").font(.caption).foregroundStyle(.secondary) }
                                    Spacer()
                                    Button("Unisci") { merge([g]) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }.padding(.horizontal, 16)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(Array(g.enumerated()), id: \.element.id) { n, i in
                                            Button { model.open(g.map(\.id), at: n) } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Thumb(item: i).frame(width: 150, height: 150).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                        .overlay(alignment: .topLeading) { if n == 0 { Text("Migliore").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(.green, in: Capsule()).padding(6) } }
                                                    Text("\(i.width) × \(i.height)\(i.filesize > 0 ? " · \(Fmt.size(i.filesize))" : "")").font(.caption2).foregroundStyle(.secondary)
                                                }
                                            }.buttonStyle(.plain)
                                        }
                                    }.padding(.horizontal, 16)
                                }
                            }
                        }
                    }.padding(.vertical, 14)
                }
                .toolbar { Button("Unisci tutti") { askAll = true } }
                .confirmationDialog("Unire \(Fmt.count(groups.count, "gruppo", "gruppi")) di duplicati?", isPresented: $askAll, titleVisibility: .visible) { Button("Unisci tutti") { merge(groups) } }
            }
        }
        .page().navigationTitle("Duplicati").navigationBarTitleDisplayMode(.inline)
    }

    private func merge(_ groups: [[Item]]) {
        Task {
            let n = await model.read { l in groups.reduce(0) { $0 + l.mergeDuplicates($1.map(\.id)) } }
            model.changed(now: true)
            model.say("\(Fmt.count(n, "elemento spostato", "elementi spostati")) in «Eliminati di recente»")
        }
    }
}

struct ImportsView: View {
    var body: some View {
        Loaded({ $0.imports() }) { list in
            if list.isEmpty { EmptyState(title: "Nessuna importazione", text: "Qui trovi le foto importate con «Importa…», divise per importazione.", symbol: "square.and.arrow.down") } else {
                List(list) { i in
                    NavigationLink(value: Route.grid(view: "import:\(i.id)", title: Fmt.day(i.started))) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Fmt.shortDate(i.started)).font(.headline)
                            Text("\(i.origin) · \(Fmt.count(i.count, "elemento", "elementi"))").font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 3) { ForEach(i.items.prefix(5)) { Thumb(item: $0, size: .tiny).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 6)) } }
                        }
                    }.cardRow()
                }
            }
        }
        .page().navigationTitle("Importazioni").navigationBarTitleDisplayMode(.inline)
    }
}

/// Date e luoghi suggeriti dai nomi di cartelle e file.
struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    @State private var places = false

    var body: some View {
        Loaded({ (Dates.suggestions($0), PlaceNames.suggestions($0)) }) { dates, spots in
            List {
                Section {
                    Picker("Suggerimenti", selection: $places) { Text("Date (\(dates.count))").tag(false); Text("Luoghi (\(spots.count))").tag(true) }.pickerStyle(.segmented)
                    Text(places ? (spots.isEmpty ? Suggestions.emptyPlaces : Suggestions.placesText) : dates.isEmpty ? Suggestions.emptyDates : Suggestions.datesText).font(.subheadline).foregroundStyle(.secondary)
                }.cardRow()
                if places {
                    ForEach(spots) { g in
                        let c = Suggestions.placeCard(g)
                        card(c.title, c.subtitle, g.items, apply: { model.write { $0.setLocation(g.items.map(\.id), lat: g.lat, lon: g.lon, place: g.place) }; model.say("Luogo applicato") }, ignore: { model.write { $0.ignorePlaceSuggestions(g.items.map(\.id)) } })
                    }
                } else {
                    ForEach(dates) { g in
                        let c = Suggestions.dateCard(g)
                        card(c.title, c.subtitle, g.items.map(\.item), apply: { model.write { $0.setTakenMany(g.items.map { ($0.item.id, $0.suggested) }) }; model.say("Date corrette") }, ignore: { model.write { $0.ignoreSuggestions(g.items.map(\.item.id)) } })
                    }
                }
            }
        }
        .page().navigationTitle("Suggerimenti").navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ title: String, _ sub: String, _ items: [Item], apply: @escaping () -> Void, ignore: @escaping () -> Void) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(sub).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 3) { ForEach(items.prefix(5)) { Thumb(item: $0, size: .tiny).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 6)) }; if items.count > 5 { Text("+\(items.count - 5)").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4) } }
                HStack { Button("Applica", action: apply).buttonStyle(.borderedProminent); Button("Ignora", action: ignore).buttonStyle(.bordered) }.padding(.top, 2)
            }.padding(.vertical, 4)
        }.cardRow()
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("theme") private var theme = AppTheme.system
    @AppStorage("slide_seconds") private var seconds = 4.0
    @AppStorage("place_names") private var names = true
    @AppStorage("cloud_cellular") private var cellular = false
    @State private var cache: Int64?

    var body: some View {
        SheetPage(title: "Impostazioni") {
            Form {
                Section("Aspetto") {
                    HStack(spacing: 10) { ForEach(AppTheme.allCases) { t in ThemeButton(theme: t, selected: theme == t) { theme = t } } }.padding(.vertical, 4)
                }.cardRow()
                Section {
                    NavigationLink("Sorgenti e cloud", value: Route.sources)
                    NavigationLink("Copia su un cloud", value: Route.copy)
                    Toggle("Cloud anche con i dati cellulari", isOn: $cellular)
                } header: { Text("Foto") } footer: { Text("Senza questa opzione, con i dati cellulari si scaricano solo le foto che apri.") }.cardRow()
                Section {
                    Toggle("Nomi dei luoghi", isOn: $names).onChange(of: names) { if names { Scanner.shared.enrich() } else { model.write { $0.clearPlaceNames() } } }
                } footer: { Text("I nomi si ricavano sull'iPhone, senza inviare le posizioni a nessuno.") }.cardRow()
                Section("Presentazione") { Stepper("Ogni foto resta \(Int(seconds)) secondi", value: $seconds, in: 2...15) }.cardRow()
                Section {
                    LabeledContent("Miniature e foto dei cloud", value: cache.map { Fmt.size($0) } ?? "…")
                    Button("Svuota la cache") { Task { await OriginalCache.shared.clear(); ImageStore.shared.clearDisk(); ImageStore.shared.clearMemory(); cache = await Task.detached { ImageStore.diskUsage() }.value } }
                } header: { Text("Spazio") }.cardRow()
                Section { NavigationLink("Informazioni su MyPhotoLibrary", value: Route.about) }.cardRow()
            }.page()
        }
        .task { cache = await Task.detached { ImageStore.diskUsage() }.value }
    }
}

private struct ThemeButton: View {
    let theme: AppTheme, selected: Bool, action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    if theme == .system { HStack(spacing: 0) { mini(.light); mini(.dark) } } else { mini(theme == .light ? .light : theme == .dark ? .dark : .black) }
                }
                .frame(height: 76).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(selected ? palette.accent : .gray.opacity(0.35), lineWidth: selected ? 2.5 : 1))
                Text(theme == .system ? "Sistema" : theme.label).font(.caption.weight(selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain).accessibilityLabel(theme.label).accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier("tema-\(theme.rawValue)")
    }

    private func mini(_ p: Palette) -> some View {
        ZStack {
            p.background
            VStack(spacing: 3) { ForEach(0..<3, id: \.self) { r in HStack(spacing: 3) { ForEach(0..<2, id: \.self) { c in RoundedRectangle(cornerRadius: 3).fill([Color.orange, .pink, .purple, .blue, .teal, .green][r * 2 + c].opacity(0.75)) } } } }.padding(8)
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Versione", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                LabeledContent("rclone", value: Cloud.version)
            } footer: { Text("Le tue foto restano tue: MyPhotoLibrary non ha server, account o statistiche.") }.cardRow()
            Section("Riconoscimenti") {
                Text("Nomi dei luoghi: GeoNames (geonames.org), licenza CC BY 4.0.")
                Text("Collegamento ai cloud: rclone (rclone.org), licenza MIT.")
            }.font(.subheadline).cardRow()
        }.page().navigationTitle("Informazioni").navigationBarTitleDisplayMode(.inline)
    }
}
