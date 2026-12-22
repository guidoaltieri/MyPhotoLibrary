import PhotoEngine
import SafariServices
import SwiftUI
import UniformTypeIdentifiers

/// Da dove arrivano le foto: libreria Foto, cartelle, cloud.
struct SourcesView: View {
    @Environment(AppModel.self) private var model
    @State private var pick = false
    @State private var remove: Source?
    @State private var asking = false
    @State private var remotes: [String] = []
    @State private var remotesError: String?
    @State private var choose: RemoteRoot?

    var body: some View {
        Loaded({ ($0.sources(), $0.sourceCounts()) }) { sources, counts in
            List {
                Section {
                    if !sources.contains(where: { $0.kind == "device" }) || model.photoAccess == .denied {
                        HStack { Label("Libreria Foto", systemImage: "photo.on.rectangle"); Spacer(); Button("Consenti") { model.requestAccess() } }
                    }
                    ForEach(sources) { s in row(s, counts[s.id] ?? 0) }
                } footer: { Text("La libreria Foto comprende già iCloud Foto. Gli originali restano dove sono: MyPhotoLibrary legge solo le miniature e i dati di scatto.") }.cardRow()
                Section("Aggiungi") {
                    Button { pick = true } label: { Label("Cartella dell'iPhone o di File…", systemImage: "folder.badge.plus") }
                    NavigationLink(value: Route.addCloud) { Label("Collega un cloud…", systemImage: "cloud") }
                    NavigationLink(value: Route.google) { Label("Google Foto", systemImage: "g.circle") }
                }.cardRow()
                if !remotes.isEmpty || remotesError != nil {
                    Section {
                        ForEach(remotes, id: \.self) { r in
                            Menu {
                                Button("Aggiungi una cartella alla fototeca…", systemImage: "folder.badge.plus") { choose = RemoteRoot(name: r) }
                                Button("Scollega", systemImage: "trash", role: .destructive) { disconnect(r) }
                            } label: { HStack { CloudIcon(name: r); Text(RemoteRoot.label(r)).foregroundStyle(.primary); Spacer(); Image(systemName: "ellipsis").foregroundStyle(.secondary) } }
                        }
                        if let remotesError { Text(remotesError).font(.footnote).foregroundStyle(.red) }
                    } header: { Text("Cloud collegati") } footer: { Text("Le credenziali restano sull'iPhone, in un file cifrato la cui chiave è nel Portachiavi.") }.cardRow()
                }
            }
        }
        .page().navigationTitle("Sorgenti").navigationBarTitleDisplayMode(.inline)
        .task(id: model.version) { await loadRemotes() }
        .fileImporter(isPresented: $pick, allowedContentTypes: [.folder]) { r in
            guard case .success(let u) = r else { return }
            Task {
                _ = u.startAccessingSecurityScopedResource()
                let id = await model.read { $0.addSource(kind: "folder", name: u.lastPathComponent, path: u.path) }
                do { try Folders.save(u, for: id) } catch { await model.read { $0.removeSource(id) }; model.say("La cartella non si può collegare."); return }
                u.stopAccessingSecurityScopedResource()
                model.changed(now: true)
                if let s = await model.read({ $0.source(id) }) { Scanner.shared.scan(s) }
            }
        }
        .confirmationDialog("Togliere «\(remove?.name ?? "")» dalla fototeca? I file non vengono eliminati; si perdono però le modifiche fatte qui alle sue foto.", isPresented: $asking, titleVisibility: .visible) {
            Button("Togli", role: .destructive) { if let s = remove { Scanner.shared.stop(s.id); Folders.forget(s.id); if s.kind == "cloud" { GooglePhotos.shared.forget { $0 == s.path || $0.hasPrefix(s.path.hasSuffix(":") ? s.path : s.path + "/") } }; model.write { $0.removeSource(s.id) } } }
        }
        .sheet(item: $choose) { r in SheetPage(title: "Scegli la cartella") { RemoteBrowser(root: r.name + ":", action: "Usa questa cartella") { full in choose = nil; addCloudSource(full) } } }
    }

    private func row(_ s: Source, _ n: Int) -> some View {
        HStack(spacing: 12) {
            if s.kind == "cloud" { CloudIcon(name: Remote.split(s.path).fs.dropLast().description) } else { Image(systemName: s.kind == "device" ? "photo.on.rectangle" : "folder").foregroundStyle(.tint).frame(width: 30) }
            VStack(alignment: .leading, spacing: 1) {
                Text(s.name)
                if let e = Scanner.shared.problems[s.id] { Text(e).font(.caption).foregroundStyle(.red) } else {
                    Text(Scanner.shared.isScanning(s.id) ? "Lettura in corso…" : "\(Fmt.count(n, "elemento", "elementi"))\(s.kind == "cloud" ? " · \(RemoteRoot.label(s.path))" : "")").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Mostra \(s.name)", isOn: Binding(get: { s.enabled }, set: { on in model.write { $0.setSourceEnabled(s.id, on) } })).labelsHidden()
        }
        .swipeActions { if s.kind != "device" { Button("Togli", role: .destructive) { remove = s; asking = true }; Button("Aggiorna") { Scanner.shared.scan(s); model.changed() }.tint(.blue) } }
        .contextMenu {
            Button("Aggiorna ora", systemImage: "arrow.clockwise") { if s.kind == "device" { Task { await Scanner.shared.scanDevice() } } else { Scanner.shared.scan(s); model.changed() } }
            if s.kind != "device" { Button("Togli dalla fototeca…", systemImage: "trash", role: .destructive) { remove = s; asking = true } }
        }
    }

    private func loadRemotes() async {
        do { remotes = try await Cloud.run { try Cloud.remotes() }; remotesError = nil } catch { remotesError = error.localizedDescription }
    }

    private func addCloudSource(_ full: String) { Self.addCloudSource(full, model) }

    static func addCloudSource(_ full: String, _ model: AppModel) {
        Task {
            let (fs, path) = Remote.split(full)
            let name = path.isEmpty ? RemoteRoot.label(String(fs.dropLast())) : basename(path)
            if await model.read({ $0.sources().contains { $0.path == full } }) { model.say("Questa cartella è già nella fototeca."); return }
            let id = await model.read { $0.addSource(kind: "cloud", name: name, path: full, provider: String(fs.dropLast())) }
            model.changed(now: true)
            if let s = await model.read({ $0.source(id) }) { Scanner.shared.scan(s) }
        }
    }

    private func disconnect(_ r: String) {
        Task {
            for s in await model.read({ $0.sources() }) where s.path.hasPrefix(r + ":") { Scanner.shared.stop(s.id); await model.read { $0.removeSource(s.id) } }
            do { try await Cloud.run { _ = try Cloud.call("config/delete", ["name": r]) } } catch { model.say(error.localizedDescription) }
            GooglePhotos.shared.forget { $0.hasPrefix(r + ":") }
            if Copier.shared.root.hasPrefix(r + ":") { Copier.shared.pause(); Copier.shared.root = "" }
            model.changed(now: true)
        }
    }
}

struct RemoteRoot: Identifiable {
    let name: String
    var id: String { name }

    static func provider(_ name: String) -> CloudProvider? { Clouds.provider(name.trimmingCharacters(in: .decimalDigits)) ?? Clouds.provider(name) }

    /// «kdrive2:Foto/2024» → «kDrive 2 › Foto › 2024»
    static func label(_ full: String) -> String {
        let (fs, path) = Remote.split(full), name = fs.hasSuffix(":") ? String(fs.dropLast()) : fs
        let n = name.drop { !$0.isNumber }
        let title = name == "s3" ? "S3" : [provider(name)?.name ?? name, String(n)].filter { !$0.isEmpty }.joined(separator: " ")
        return ([title] + path.split(separator: "/").map(String.init)).joined(separator: " › ")
    }
}

struct CloudIcon: View {
    let provider: CloudProvider?
    init(name: String) { provider = RemoteRoot.provider(name) }
    init(_ p: CloudProvider) { provider = p }
    var body: some View {
        Image(systemName: provider?.symbol ?? "cloud.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30)
            .background(Color(hex: provider?.color ?? 0x607D8B).gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).accessibilityHidden(true)
    }
}

struct AddCloudView: View {
    @State private var text = ""
    var body: some View {
        List(Clouds.all.filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }) { p in
            NavigationLink { ConnectView(provider: p) } label: { HStack(spacing: 12) { CloudIcon(p); Text(p.name) } }.cardRow()
        }
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca un servizio")
        .page().navigationTitle("Collega un cloud").navigationBarTitleDisplayMode(.inline)
    }
}

struct WebPage: Identifiable { let id = UUID(); let url: URL }

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { let v = SFSafariViewController(url: url); v.dismissButtonStyle = .cancel; return v }
    func updateUIViewController(_ v: SFSafariViewController, context: Context) {}
}

/// Collegamento di un servizio: modulo, accesso dal web ed eventuali domande di rclone.
struct ConnectView: View {
    let provider: CloudProvider
    @Environment(AppModel.self) private var model
    @State private var values: [String: String] = [:]
    @State private var question: RemoteWizard.Question?
    @State private var answer = ""
    @State private var wizard: RemoteWizard?
    @State private var busy = false
    @State private var error: String?
    @State private var web: WebPage?
    @State private var connected: String?
    @State private var poll: Task<Void, Never>?

    var body: some View {
        if let connected {
            RemoteBrowser(root: connected + ":", action: "Aggiungi alla fototeca", hint: "\(provider.name) è collegato. Scegli la cartella con le foto: puoi aggiungerne altre in seguito da Sorgenti.") { full in SourcesView.addCloudSource(full, model); self.connected = nil; finished = true }
                .navigationTitle(provider.name).navigationBarTitleDisplayMode(.inline)
        } else if finished {
            ContentUnavailableView { Label("Cartella aggiunta", systemImage: "checkmark.circle") } description: { Text("Le foto compaiono in Libreria man mano che vengono lette.") }.page().navigationTitle(provider.name).navigationBarBackButtonHidden(false)
        } else { form }
    }
    @State private var finished = false

    private var form: some View {
        Form {
            Section { HStack(spacing: 14) { CloudIcon(provider).scaleEffect(1.3).padding(6); VStack(alignment: .leading) { Text(provider.name).font(.headline); Text(provider.web ? "Si accede dalla pagina del servizio" : "Si accede con le credenziali").font(.subheadline).foregroundStyle(.secondary) } } } footer: { if let n = provider.note { Text(n) } }.cardRow()
            if let q = question { ask(q) } else {
                let basic = provider.fields.filter { !$0.advanced }, advanced = provider.fields.filter(\.advanced)
                if !basic.isEmpty { Section { ForEach(basic) { field($0) } }.cardRow() }
                if !advanced.isEmpty { Section { DisclosureGroup("Avanzate") { ForEach(advanced) { field($0) } } }.cardRow() }
            }
            if let error { Section { Text(error).foregroundStyle(.red).font(.subheadline).accessibilityIdentifier("errore-cloud") }.cardRow() }
            Section {
                Button(action: question == nil ? connect : reply) {
                    HStack { Spacer(); if busy { ProgressView().padding(.trailing, 6) }; Text(busy ? "Collegamento in corso…" : question == nil ? provider.web ? "Accedi" : "Collega" : "Continua").bold(); Spacer() }
                }.disabled(busy)
                if busy && provider.web { Button("Annulla", role: .cancel) { stop() }.frame(maxWidth: .infinity) }
            }.cardRow()
        }
        .page().navigationTitle(provider.name).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $web, onDismiss: { if busy { stop() } }) { SafariView(url: $0.url).ignoresSafeArea() }
        .onDisappear { if busy { stop() } else if question != nil { let w = wizard; Task { try? await Cloud.run { w?.cancel() } } } }
    }

    @ViewBuilder private func field(_ f: CloudProvider.Field) -> some View {
        let b = Binding(get: { values[f.key] ?? f.choices.first?.value ?? "" }, set: { values[f.key] = $0 })
        if !f.choices.isEmpty { Picker(f.label, selection: b) { ForEach(f.choices, id: \.value) { Text($0.label).tag($0.value) } } } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.label + (f.required ? "" : " (facoltativo)")).font(.caption).foregroundStyle(.secondary)
                Group { if f.secure { SecureField(f.hint, text: b) } else { TextField(f.hint, text: b) } }
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(f.key == "url" ? .URL : f.key == "port" ? .numberPad : ["email", "user", "username"].contains(f.key) ? .emailAddress : .default)
                    .textContentType(f.secure ? .password : ["email", "user", "username"].contains(f.key) ? .username : nil)
                    .accessibilityLabel(f.label).accessibilityIdentifier("campo-\(f.key)")
            }
        }
    }

    @ViewBuilder private func ask(_ q: RemoteWizard.Question) -> some View {
        Section { if q.choices.isEmpty { if q.secure { SecureField(q.title, text: $answer) } else { TextField(q.title, text: $answer).textInputAutocapitalization(.never).autocorrectionDisabled() } } else {
            Picker(q.title, selection: $answer) { ForEach(q.choices, id: \.value) { Text($0.label).tag($0.value) } }.pickerStyle(.inline).labelsHidden() }
        } header: { Text(q.title) } footer: { VStack(alignment: .leading) { Text(q.help); if let e = q.error { Text(e).foregroundStyle(.red) } } }.cardRow()
    }

    // MARK: passi

    private func connect() {
        if let e = Clouds.validate(provider, values) { error = e; return }
        run { v in
            let name = Clouds.freeName(provider, taken: try Cloud.remotes())
            let w = RemoteWizard(provider, name: name, template: Cloud.loginPage) { try Cloud.call($0, $1) }
            DispatchQueue.main.sync { wizard = w }
            return try w.start(v, extra: provider.web ? TestHooks.fakeOAuth : [:])
        }
    }

    private func reply() { let (a, w) = (answer, wizard); run { _ in try w?.answer(a) ?? .done } }

    private func run(_ f: @escaping ([String: String]) throws -> RemoteWizard.Step) {
        busy = true; error = nil
        let v = values
        if provider.web { watch() }
        Task {
            do {
                let step = try await Cloud.run { try f(v) }
                poll?.cancel()
                switch step {
                case .ask(let q): question = q; answer = q.choices.isEmpty || q.choices.contains { $0.value == q.value } ? q.value : q.choices[0].value; busy = false; web = nil
                case .done:
                    // prova subito a leggere: una password sbagliata si scopre qui
                    guard let w = wizard else { return }
                    if !TestHooks.fakeOAuth.isEmpty, provider.web {} else { _ = try await Cloud.run { try Cloud.list(w.name + ":", dirsOnly: true) } }
                    busy = false; web = nil; question = nil; connected = w.name
                }
            } catch {
                poll?.cancel()
                let w = wizard
                try? await Cloud.run { w?.cancel() }
                if busy { self.error = error.localizedDescription }
                busy = false; web = nil; question = nil
            }
        }
    }

    /// Aspetta che rclone sia pronto e apre la pagina di accesso dentro l'app.
    private func watch() {
        poll?.cancel()
        poll = Task {
            for _ in 0..<120 {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled || !busy { return }
                if let u = await Cloud.signInPage() { if !Task.isCancelled, busy { web = WebPage(url: u) }; return }
            }
        }
    }

    private func stop() {
        busy = false
        poll?.cancel()
        web = nil
        Cloud.stopSignIn()
    }
}

/// Cartelle di un cloud.
struct RemoteBrowser: View {
    let root: String, action: String
    var hint: String?
    /// si sceglie la cartella degli archivi di Takeout
    var archives = false
    let done: (String) -> Void
    @State private var path = ""
    @State private var dirs: [RemoteEntry]?
    @State private var photos = 0
    @State private var zips = 0
    @State private var error: String?
    @State private var ask = false
    @State private var reload = 0

    var body: some View {
        List {
            if let hint { Section { Text(hint).font(.subheadline) }.cardRow() }
            Section {
                if !path.isEmpty { Button { path = dirname(path) } label: { Label("Torna su", systemImage: "arrow.up") } }
                if let error { Text(error).foregroundStyle(.red); Button("Riprova") { reload += 1 } } else if let dirs {
                    ForEach(dirs) { d in Button { path = d.path } label: { HStack { Label(d.name, systemImage: "folder"); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) } }.foregroundStyle(.primary) }
                    if dirs.isEmpty { Text("Nessuna sottocartella").foregroundStyle(.secondary) }
                } else { ProgressView().frame(maxWidth: .infinity) }
            } header: { Text(RemoteRoot.label(Remote.join(root, path))).textCase(nil) } footer: { if archives { Text(zips > 0 ? "\(Fmt.count(zips, "archivio", "archivi")) .zip qui" : "Nessun archivio .zip qui (puoi sceglierla anche prima che arrivino)") } else if photos > 0 { Text("\(Fmt.count(photos, "foto o video", "foto e video")) in questa cartella, più quelli delle sottocartelle.") } }.cardRow()
        }
        .page()
        .safeAreaInset(edge: .bottom) { Button { done(Remote.join(root, path)) } label: { Text(action).bold().frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.borderedProminent).padding(14).background(.bar) }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Nuova cartella", systemImage: "folder.badge.plus") { ask = true } } }
        .askName("Nuova cartella", $ask) { n in
            let p = joinPath(path, n.replacingOccurrences(of: "/", with: "-"))
            Task { do { try await Cloud.run { _ = try Cloud.call("operations/mkdir", ["fs": root, "remote": p]) }; path = p; reload += 1 } catch { self.error = error.localizedDescription } }
        }
        .task(id: "\(path)#\(reload)") {
            dirs = nil; error = nil
            let p = path
            do {
                let l = try await Cloud.run { try Cloud.list(root, p) }
                guard !Task.isCancelled else { return }
                photos = l.filter { !$0.isDir && MediaInfo.isMedia($0.name) }.count
                zips = l.filter { !$0.isDir && $0.name.lowercased().hasSuffix(".zip") }.count
                dirs = l.filter(\.isDir).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
