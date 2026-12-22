import PhotoEngine
import SwiftUI

/// Miniatura di una foto in SwiftUI.
struct Thumb: View {
    let item: Item?
    var size = ImageStore.Size.small
    @State private var image: UIImage?
    @State private var request: ImageStore.Request?

    var body: some View {
        // il rettangolo prende lo spazio dato, l'immagine lo riempie senza allargarlo
        Rectangle().fill(.quaternary)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .clipped()
            .contentShape(Rectangle())
            .onAppear(perform: load)
            .onDisappear { request?.cancel(); request = nil }
            .onChange(of: item) { load() }
            .accessibilityElement()
            .accessibilityLabel(item.map(PhotoCell.describe) ?? "")
    }

    private func load() {
        request?.cancel()
        guard let item else { image = nil; return }
        if let c = ImageStore.shared.cached(item, size) { image = c; return }
        request = ImageStore.shared.load(item, size) { u in if let u { withAnimation(image == nil ? .easeOut(duration: 0.15) : nil) { image = u } } }
    }
}

/// Schermata senza contenuto.
struct EmptyState: View {
    let title: String, text: String, symbol: String
    var body: some View {
        ContentUnavailableView { Label(title, systemImage: symbol) } description: { Text(text) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Avanzamento in fondo allo schermo.
struct TaskBar: View {
    let task: TaskStatus
    var body: some View {
        HStack(spacing: 10) {
            if task.total > 0 { ProgressView(value: Double(task.done), total: Double(max(task.total, 1))).progressViewStyle(.linear).frame(width: 70) } else { ProgressView().controlSize(.small) }
            Text(task.total > 0 ? "\(task.label) · \(Fmt.thousands(task.done)) di \(Fmt.thousands(task.total))" : task.label).font(.footnote.weight(.medium)).lineLimit(1).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .accessibilityElement(children: .combine)
    }
}

/// Titolo di una sezione con «Vedi tutto».
struct SectionTitle<Destination: Hashable>: View {
    let title: String
    var destination: Destination?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            if let destination { NavigationLink("Vedi tutto", value: destination).font(.subheadline) }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let files: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: files, applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
    static func dismantleUIViewController(_ v: UIActivityViewController, coordinator: ()) { }
}

/// Barra di un foglio: titolo e pulsante di chiusura.
struct SheetPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
                .routes()
        }
        .themed()
    }
}

/// Carica qualcosa dalla fototeca e la ricarica quando cambia.
struct Loaded<T, Content: View>: View {
    let key: AnyHashable
    let load: (Library) -> T
    @ViewBuilder let content: (T) -> Content
    @Environment(AppModel.self) private var model
    @State private var value: T?

    init(_ key: AnyHashable, _ load: @escaping (Library) -> T, @ViewBuilder content: @escaping (T) -> Content) { self.key = key; self.load = load; self.content = content }
    init(_ load: @escaping (Library) -> T, @ViewBuilder content: @escaping (T) -> Content) { self.init(0, load, content: content) }

    private struct Key: Hashable { let key: AnyHashable, version: Int }

    var body: some View {
        ZStack { if let value { content(value) } else { Color.clear } }
            .task(id: Key(key: key, version: model.version)) {
                let v = await model.read(load)
                if !Task.isCancelled { value = v }
            }
    }
}
