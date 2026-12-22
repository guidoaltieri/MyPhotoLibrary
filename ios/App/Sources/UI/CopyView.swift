import PhotoEngine
import SwiftUI

/// Schema delle cartelle per copie e importazioni.
struct LayoutPicker: View {
    let label: String
    @AppStorage private var layout: String
    @AppStorage private var existing: Bool
    @State private var custom = false
    @State private var text = ""

    /// `keys`: le importazioni e la copia di iCloud usano lo stesso schema, Google Foto il suo.
    init(label: String, keys: String = "import") {
        self.label = label
        _layout = AppStorage(wrappedValue: Layouts.standard, "\(keys)_layout")
        _existing = AppStorage(wrappedValue: true, "\(keys)_use_existing")
    }

    var body: some View {
        Section {
            Picker("Cartelle", selection: Binding(get: { Layouts.all.contains { $0.pattern == layout } ? layout : "*" }, set: { if $0 == "*" { text = layout; custom = true } else { layout = $0 } })) {
                ForEach(Layouts.all, id: \.self) { Text($0.label).tag($0.pattern) }
                Text("Personalizzato…").tag("*")
            }.pickerStyle(.navigationLink)
            Toggle("Usa le cartelle che esistono già", isOn: $existing)
        } header: { Text("Organizzazione") } footer: {
            Text("Esempio: \(Layouts.preview(layout, label: label))\(existing ? "\nSe esiste già una cartella per quel periodo («05 - Maggio», «Maggio 2024»…) si usa quella." : "")")
        }
        .cardRow()
        .alert("Schema personalizzato", isPresented: $custom) {
            TextField("{anno}/{mese}", text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Annulla", role: .cancel) {}
            Button("OK") { if let e = Layouts.validate(text) { AppModel.shared.say(e) } else { layout = text } }
        } message: { Text("Segnaposto: \(Layouts.tokens)") }
    }
}

/// Copia della libreria Foto (iCloud compreso) su un cloud.
struct CopyView: View {
    @Environment(AppModel.self) private var model
    @State private var copier = Copier.shared
    @AppStorage("copy_videos") private var videos = true
    @AppStorage("cloud_cellular") private var cellular = false
    @State private var remotes: [String]?
    @State private var choose: RemoteRoot?

    private var running: Bool { copier.state == .running }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Le foto di iCloud anche sul tuo cloud", systemImage: "icloud.and.arrow.up").font(.headline)
                    Text("Copia gli originali della libreria Foto, scaricandoli da iCloud se serve, in una cartella di un altro cloud, organizzati per data. Non elimina e non modifica nulla.").font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 4)
            }.cardRow()
            Section("Destinazione") {
                if copier.root.isEmpty { Text("Nessuna cartella scelta").foregroundStyle(.secondary) } else { HStack(spacing: 12) { CloudIcon(name: Remote.split(copier.root).fs.dropLast().description); Text(RemoteRoot.label(copier.root)) } }
                if let remotes {
                    if remotes.isEmpty { NavigationLink(value: Route.addCloud) { Label("Collega un cloud…", systemImage: "cloud") } } else {
                        // righe e non un menu: si chiuderebbe da solo quando la libreria si aggiorna
                        ForEach(remotes, id: \.self) { r in
                            Button { choose = RemoteRoot(name: r) } label: { HStack(spacing: 12) { CloudIcon(name: r); Text("Scegli su \(RemoteRoot.label(r))…") } }
                        }.disabled(running)
                    }
                }
            }.cardRow()
            if !copier.root.isEmpty {
                LayoutPicker(label: RemoteRoot.label(copier.root).replacingOccurrences(of: " › ", with: "/")).disabled(running)
                Section { Toggle("Copia anche i video", isOn: $videos).disabled(running); Toggle("Usa anche i dati cellulari", isOn: $cellular) }.cardRow()
                Section { status } footer: { Text("Tieni aperta l'app: iOS sospende le copie poco dopo che esci. Riprendono da sole quando la riapri e, se iOS lo permette, di notte con l'iPhone in carica. Le foto modificate nell'app Foto si copiano nella versione originale.") }.cardRow()
                if !copier.messages.isEmpty { Section("Errori") { ForEach(copier.messages, id: \.self) { Text($0).font(.footnote) } }.cardRow() }
            }
        }
        .page().navigationTitle("Copia su un cloud").navigationBarTitleDisplayMode(.inline)
        .task(id: model.version) { remotes = (try? await Cloud.run { try Cloud.remotes() }) ?? [] }
        .sheet(item: $choose) { r in SheetPage(title: "Dove copiare") { RemoteBrowser(root: r.name + ":", action: "Copia qui") { copier.root = $0; choose = nil } } }
    }

    @ViewBuilder private var status: some View {
        let p = copier.progress
        if running {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(p.checked), total: Double(max(p.total, 1)))
                Text("\(Fmt.thousands(p.checked)) di \(Fmt.thousands(p.total)) · \(Copier.summary(p))").font(.subheadline).monospacedDigit()
                if !p.current.isEmpty { Text(p.current).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }.accessibilityElement(children: .combine)
        } else {
            switch copier.state {
            case .waiting(let t): Label(t, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary)
            case .done(let t): Label(t, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed(let t): Label(t, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            default: EmptyView()
            }
            if copier.copied > 0 { LabeledContent("Già copiate", value: Fmt.thousands(copier.copied)) }
            if copier.lastDone > 0 { LabeledContent("Ultima copia completa", value: Fmt.shortDate(copier.lastDone)) }
        }
        Button(running || copier.active && copier.state != .idle && !isFinal ? "Metti in pausa" : copier.copied > 0 ? "Copia le nuove foto" : "Inizia la copia") { if running || !isFinal && copier.active && copier.state != .idle { copier.pause() } else { copier.start() } }.bold()
    }

    private var isFinal: Bool { switch copier.state { case .done, .failed: return true; default: return false } }
}

/// Importazione di file e cartelle.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @State private var pick = false
    @State private var destination = AppModel.ImportDestination.photos
    @State private var result: String?
    @State private var running = false

    var body: some View {
        SheetPage(title: "Importa") {
            Loaded({ $0.sources().filter { $0.kind != "device" && $0.enabled } }) { sources in
                List {
                    Section {
                        Picker("Destinazione", selection: $destination) {
                            Text("Libreria Foto").tag(AppModel.ImportDestination.photos)
                            ForEach(sources) { Text($0.kind == "cloud" ? RemoteRoot.label($0.path) : $0.name).tag(AppModel.ImportDestination.source($0.id)) }
                        }.pickerStyle(.inline).labelsHidden()
                    } header: { Text("Dove") } footer: { if sources.isEmpty { Text("Collega una cartella o un cloud in Sorgenti per importare anche lì.") } }.cardRow()
                    if case .source(let id) = destination, let s = sources.first(where: { $0.id == id }) { LayoutPicker(label: s.kind == "cloud" ? RemoteRoot.label(s.path).replacingOccurrences(of: " › ", with: "/") : s.name) }
                    Section {
                        Button { pick = true } label: { Label("Scegli file o cartelle…", systemImage: "folder") }.disabled(running)
                        if running { HStack { ProgressView(); Text(model.task.map { "\($0.label): \($0.done) di \($0.total)" } ?? "Lettura dei file…").monospacedDigit() } }
                        if let result { Text(result) }
                    } footer: { Text("Anche da schede SD, chiavette e dischi collegati all'iPhone. I file già presenti si saltano; gli originali non vengono spostati.") }.cardRow()
                }.page()
            }
        }
        .fileImporter(isPresented: $pick, allowedContentTypes: [.image, .movie, .folder], allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r, !urls.isEmpty else { return }
            running = true; result = nil
            Task { result = await model.importFiles(urls, to: destination, layout: Settings.importLayout, useExisting: Settings.useExisting); running = false }
        }
        .interactiveDismissDisabled(running)
    }
}
