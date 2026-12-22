import PhotoEngine
import SwiftUI

/// Per te: i ricordi creati automaticamente.
struct MemoriesView: View {
    @Environment(AppModel.self) private var model
    @State private var play: Memory?

    var body: some View {
        Loaded({ l -> [(Memory, Item?)] in Memories.generate(l).map { ($0, $0.cover) } }) { list in
            if list.isEmpty {
                EmptyState(title: "Ancora nessun ricordo", text: "Viaggi, giornate speciali e «un giorno come oggi» compaiono qui quando la libreria contiene abbastanza foto.", symbol: "heart.text.square")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 16)], spacing: 16) {
                        ForEach(list, id: \.0.key) { m, _ in
                            NavigationLink(value: Route.memory(m)) { MemoryCard(memory: m) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button("Riproduci", systemImage: "play.fill") { play = m }
                                    Button(m.favorite ? "Togli dai preferiti" : "Preferito", systemImage: m.favorite ? "heart.slash" : "heart") { model.write { $0.setMemoryState(m.key, favorite: !m.favorite) } }
                                    Button("Nascondi questo ricordo", systemImage: "eye.slash", role: .destructive) { model.write { $0.setMemoryState(m.key, hidden: true) } }
                                }
                        }
                    }.padding(16)
                }
            }
        }
        .page().navigationTitle("Per te")
        .fullScreenCover(item: $play) { SlideshowView(ids: $0.ids, start: 0, title: $0.title, subtitle: $0.subtitle) }
    }
}

private struct MemoryCard: View {
    let memory: Memory
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Thumb(item: memory.cover, size: .medium)
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(memory.title).font(.title.bold()).lineLimit(2)
                Text(memory.subtitle).font(.subheadline.weight(.medium)).opacity(0.9)
            }.foregroundStyle(.white).padding(18)
        }
        .aspectRatio(1.18, contentMode: .fit)
        .overlay(alignment: .topTrailing) { if memory.favorite { Image(systemName: "heart.fill").foregroundStyle(.white).shadow(radius: 3).padding(16) } }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore).accessibilityLabel("Ricordo: \(memory.title), \(memory.subtitle), \(Fmt.count(memory.count, "elemento", "elementi"))").accessibilityAddTraits(.isButton)
    }
}

struct MemoryView: View {
    let memory: Memory
    @Environment(AppModel.self) private var model
    @AppStorage("columns") private var columns = 3
    @State private var playing = false
    @State private var renaming = false
    @State private var all = false
    @State private var title: String?
    @State private var favorite: Bool?

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ZStack(alignment: .bottomLeading) {
                    Thumb(item: memory.cover, size: .medium)
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title ?? memory.title).font(.largeTitle.bold())
                            Text("\(memory.subtitle) · \(Fmt.count(memory.count, "elemento", "elementi"))").font(.subheadline.weight(.medium))
                        }
                        Spacer()
                        Button { playing = true } label: { Image(systemName: "play.fill").font(.title2).frame(width: 56, height: 56).background(.ultraThinMaterial, in: Circle()) }.accessibilityLabel("Riproduci il ricordo")
                    }.foregroundStyle(.white).padding(18)
                }
                .frame(height: 380).clipped()
                Loaded(all, { $0.items(all ? memory.allIds : memory.ids).filter { $0.deleted == nil && !$0.hidden } }) { items in
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 2)], spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                            Button { model.open(items.map(\.id), at: n) } label: { Thumb(item: i).aspectRatio(1, contentMode: .fit) }.buttonStyle(.plain)
                        }
                    }
                }
                if !all && memory.allIds.count > memory.ids.count { Button("Mostra tutte (\(Fmt.thousands(memory.allIds.count)))") { all = true }.padding(20) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .page()
        .navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            Menu("Altro", systemImage: "ellipsis.circle.fill") {
                Button(favorite ?? memory.favorite ? "Togli dai preferiti" : "Preferito", systemImage: "heart") { let on = !(favorite ?? memory.favorite); favorite = on; model.write { $0.setMemoryState(memory.key, favorite: on) } }
                Button("Rinomina…", systemImage: "pencil") { renaming = true }
                Button("Crea un album", systemImage: "rectangle.stack.badge.plus") {
                    let t = title ?? memory.title
                    model.write { l in l.addToAlbum(l.createAlbum(t), memory.allIds) }
                    model.say("Album «\(t)» creato")
                }
            }
        }
        .askName("Nome del ricordo", $renaming, initial: title ?? memory.title) { n in title = n; model.write { $0.setMemoryState(memory.key, title: n) } }
        .fullScreenCover(isPresented: $playing) { SlideshowView(ids: memory.ids, start: 0, title: title ?? memory.title, subtitle: memory.subtitle) }
    }
}

/// Presentazione a schermo intero con dissolvenze e un lento movimento.
struct SlideshowView: View {
    let ids: [Int64]
    @State var start: Int
    var title = "", subtitle = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(AppModel.self) private var model
    @AppStorage("slide_seconds") private var seconds = 4.0
    @State private var image: UIImage?
    @State private var step = 0
    @State private var paused = false
    @State private var chrome = true
    @State private var moving = false
    @State private var intro = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                GeometryReader { g in
                    ZStack {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).blur(radius: 40).opacity(0.5).clipped()
                        Image(uiImage: image).resizable().scaledToFit().frame(width: g.size.width, height: g.size.height)
                            .scaleEffect(moving && !still ? (step % 2 == 0 ? 1.07 : 1) : (step % 2 == 0 || still ? 1 : 1.07))
                    }
                }
                .id(step).transition(.opacity).ignoresSafeArea()
            }
            if intro && !title.isEmpty {
                VStack(spacing: 6) { Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center); Text(subtitle).font(.title3.weight(.medium)) }
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 10).padding(30).transition(.opacity)
            }
            if chrome {
                VStack {
                    HStack { RoundButton("Chiudi", "xmark") { dismiss() }; Spacer() }
                    Spacer()
                    HStack(spacing: 26) {
                        RoundButton("Indietro", "backward.fill") { move(-1) }
                        RoundButton(paused ? "Riprendi" : "Pausa", paused ? "play.fill" : "pause.fill") { paused.toggle() }
                        RoundButton("Avanti", "forward.fill") { move(1) }
                    }
                }.padding(16).transition(.opacity).environment(\.colorScheme, .dark)
            }
        }
        .contentShape(Rectangle()).onTapGesture { withAnimation { chrome.toggle() } }
        .accessibilityAction(.escape) { dismiss() }
        .statusBarHidden()
        .task(id: Key(n: start, paused: paused)) {
            await show()
            guard !paused else { return }
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { move(1) }
        }
        .task { try? await Task.sleep(for: .seconds(3)); withAnimation(.easeOut(duration: 0.8)) { intro = false } }
        // i comandi spariscono dopo un po', ma non con VoiceOver o in pausa
        .task(id: Key(n: chrome ? 1 : 0, paused: paused)) {
            guard chrome, !paused, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.8)) { chrome = false } }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private struct Key: Hashable { let n: Int, paused: Bool }
    private func move(_ d: Int) { if !ids.isEmpty { start = (start + d + ids.count) % ids.count } }

    private func show() async {
        guard ids.indices.contains(start) else { return }
        let id = ids[start]
        guard let i = await model.read({ $0.item(id) }) else { return }
        // dei video si mostra un fotogramma
        let u = i.isVideo ? await ImageStore.shared.image(i, .medium) : await ImageStore.shared.full(i, side: 2400)
        guard let u, !Task.isCancelled else { return }
        moving = false
        withAnimation(.easeInOut(duration: 0.9)) { step += 1; image = u }
        withAnimation(.linear(duration: seconds + 1)) { moving = true }
    }
}
