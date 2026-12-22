import PhotoEngine
import SwiftUI

/// Google Foto → cloud: come preparare Takeout, dove arrivano gli archivi, destinazione e copia automatica.
struct GooglePhotosView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var google = GooglePhotos.shared
    @State private var remotes: [String] = []
    @State private var chooseArchives: RemoteRoot?
    @State private var chooseRoot: RemoteRoot?
    @State private var pick = false

    var body: some View {
        List {
            Section("1. Chiedi a Google le tue foto") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Google non permette più alle app di leggere tutta la fototeca. Può però salvarla da sola su un cloud, con Google Takeout: la prima volta tutta, poi ogni due mesi solo le novità.")
                    Text("• Seleziona solo Google Foto\n• Destinazione: Drive, Dropbox, OneDrive o Box\n• Frequenza: ogni 2 mesi per un anno\n• Tipo di file: .zip (la dimensione che vuoi)")
                    Text("Google può impiegare ore o giorni. Gli archivi occupano spazio su quel cloud: dopo la copia puoi eliminarli.").font(.footnote).foregroundStyle(.secondary)
                }.font(.subheadline).padding(.vertical, 4)
                Button("Apri Google Takeout") { openURL(URL(string: "https://takeout.google.com/settings/takeout/custom/photo")!) }
            }.cardRow()
            Section("2. Dove arrivano gli archivi") {
                if google.archives.isEmpty { Text("La cartella con i file takeout-….zip (di solito «Takeout»).").foregroundStyle(.secondary) } else { Label("Scelta: \(google.archivesName)", systemImage: "checkmark").foregroundStyle(.tint) }
                ForEach(remotes, id: \.self) { r in
                    Button { chooseArchives = RemoteRoot(name: r) } label: { HStack(spacing: 12) { CloudIcon(name: r); Text(RemoteRoot.label(r)).foregroundStyle(Color.primary) } }.accessibilityLabel("Archivi su \(RemoteRoot.label(r))")
                }
                NavigationLink(value: Route.addCloud) { row("Collega un cloud…", "Google Drive, Dropbox, OneDrive o Box: poi torna qui", "cloud") }
                Button { pick = true } label: { row("Una cartella dell'iPhone…", "Se hai scaricato gli archivi qui", "folder") }
            }.cardRow()
            Section {
                if google.root.isEmpty { Text("Nessuna cartella scelta").foregroundStyle(.secondary) } else { Label(RemoteRoot.label(google.root), systemImage: "checkmark").foregroundStyle(.tint) }
                ForEach(remotes, id: \.self) { r in
                    Button { chooseRoot = RemoteRoot(name: r) } label: { HStack(spacing: 12) { CloudIcon(name: r); Text(RemoteRoot.label(r)).foregroundStyle(Color.primary) } }.accessibilityLabel("Destinazione su \(RemoteRoot.label(r))")
                }
                if remotes.isEmpty { NavigationLink(value: Route.addCloud) { row("Collega un cloud…", "Accedi al servizio e scegli la cartella: poi torna qui", "cloud") } }
            } header: { Text("3. Destinazione") } footer: {
                Text("Una cartella di un cloud già collegato all'app: le foto vengono scritte lì, senza restare sull'iPhone, e compaiono nella libreria man mano. I file già presenti nella cartella (stesso nome e dimensione) non vengono copiati di nuovo.")
            }.cardRow()
            if !google.root.isEmpty { LayoutPicker(label: RemoteRoot.label(google.root).replacingOccurrences(of: " › ", with: "/"), keys: "google").disabled(google.running) }
            copy
        }
        .page().navigationTitle("Google Foto").navigationBarTitleDisplayMode(.inline)
        .task(id: model.version) { remotes = (try? await Cloud.run { try Cloud.remotes() }) ?? [] }
        .onAppear { google.refresh() }
        .sheet(item: $chooseArchives) { r in SheetPage(title: "Archivi di Takeout") { RemoteBrowser(root: r.name + ":", action: "Usa questa cartella", archives: true) { google.chooseArchives($0); chooseArchives = nil } } }
        .sheet(item: $chooseRoot) { r in SheetPage(title: "Dove copiare") { RemoteBrowser(root: r.name + ":", action: "Copia qui") { google.chooseDestination($0); chooseRoot = nil } } }
        .fileImporter(isPresented: $pick, allowedContentTypes: [.folder]) { r in
            guard case .success(let u) = r else { return }
            do { try google.chooseArchives(folder: u) } catch { model.say("Questa cartella non è leggibile: scegline un'altra") }
        }
    }

    private func row(_ title: String, _ sub: String, _ symbol: String) -> some View {
        Label { VStack(alignment: .leading) { Text(title).foregroundStyle(Color.primary); Text(sub).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: symbol) }
    }

    private var copy: some View {
        Section {
            Toggle(isOn: $google.enabled) { VStack(alignment: .leading) { Text("Copia automatica"); Text("Copia le foto degli archivi e poi quelle dei prossimi, appena arrivano.").font(.caption).foregroundStyle(.secondary) } }.disabled(!google.configured && !google.enabled)
            if !google.configured { Text("Scegli prima la cartella degli archivi e la destinazione.").font(.footnote).foregroundStyle(.red) }
            if google.running {
                let p = google.progress
                if p.total > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(p.checked), total: Double(p.total))
                        Text("\(p.current.isEmpty ? "Google Foto" : "Copia di \(p.current)") · \(Fmt.thousands(p.checked))/\(Fmt.thousands(p.total))").font(.footnote).monospacedDigit().lineLimit(1)
                    }.accessibilityElement(children: .combine)
                } else { ProgressView().frame(maxWidth: .infinity) }
            }
            if !google.status.isEmpty { Text(google.status).font(.footnote).accessibilityIdentifier("stato-google") }
            LabeledContent("Foto di Google già copiate", value: Fmt.thousands(google.copied)).font(.subheadline)
            if google.running { Button("Ferma") { google.stop() } } else if google.enabled && google.configured { Button("Controlla ora") { google.check(force: true) } }
        } header: { Text("4. Copia") } footer: {
            Text("Tieni aperta l'app: iOS sospende le copie poco dopo che esci. Riprendono quando la riapri e, se iOS lo permette, di notte con l'iPhone in carica. Si fa una copia alla volta tra iCloud Foto e Google Foto.")
        }.cardRow()
    }
}
