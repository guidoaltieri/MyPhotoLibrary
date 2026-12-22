import AVFoundation
import AVKit
import PhotoEngine
import SwiftUI

/// Editor non distruttivo: l'originale non cambia, si salva solo la ricetta delle modifiche.
struct EditorView: View {
    enum Page: String, CaseIterable { case adjust = "Regola", filters = "Filtri", crop = "Ritaglia", video = "Video"
        var symbol: String { ["Regola": "slider.horizontal.3", "Filtri": "camera.filters", "Ritaglia": "crop.rotate", "Video": "film"][rawValue]! } }

    let id: Int64
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var item: Item?
    @State private var recipe = Recipe()
    @State private var saved = Recipe()
    @State private var base: UIImage?
    @State private var shown: UIImage?
    @State private var page = Page.adjust
    @State private var key = "exposure"
    @State private var comparing = false
    @State private var ratio: Double?
    @State private var aspect = "free"
    @State private var rendering = false
    @State private var again = false
    @State private var swatches: [String: UIImage] = [:]
    @State private var askDiscard = false
    @State private var length = 0.0
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            top
            preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            controls.frame(maxWidth: 640)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark).foregroundStyle(.white).tint(.yellow)
        .interactiveDismissDisabled()
        .task { await open() }
        .onChange(of: recipe) { render() }
        .onChange(of: page) { render() }
        .confirmationDialog("Scartare le modifiche?", isPresented: $askDiscard, titleVisibility: .visible) { Button("Scarta", role: .destructive) { dismiss() } }
    }

    private var top: some View {
        HStack {
            Button("Annulla") { if recipe.cleaned == saved.cleaned { dismiss() } else { askDiscard = true } }
            Spacer()
            if recipe.cleaned != nil { Button("Ripristina") { withAnimation { recipe = Recipe(); aspect = "free"; ratio = nil } }.foregroundStyle(.red) }
            Spacer()
            Button("Fine") {
                let json = recipe.cleaned?.json
                model.write { $0.setEdits(id, json) }
                dismiss()
            }.bold().disabled(recipe.cleaned == saved.cleaned)
        }.padding(.horizontal, 18).padding(.vertical, 14)
    }

    // MARK: anteprima

    @ViewBuilder private var preview: some View {
        if page == .video, let item { VideoPreview(item: item, recipe: recipe) } else if let u = comparing ? base : shown {
            GeometryReader { g in
                let k = min((g.size.width - 32) / u.size.width, (g.size.height - 16) / u.size.height), w = u.size.width * k, h = u.size.height * k
                Image(uiImage: u).resizable().frame(width: w, height: h)
                    .overlay { if page == .crop { CropOverlay(crop: Binding(get: { recipe.crop ?? [0, 0, 1, 1] }, set: { recipe.crop = $0 }), ratio: ratio, size: u.size) } }
                    .position(x: g.size.width / 2, y: g.size.height / 2)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Anteprima. \(recipe.summary.isEmpty ? "Nessuna modifica" : recipe.summary)")
            }
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 30) {} onPressingChanged: { p in if page != .crop { comparing = p } }
        } else if failed { Text("La foto non si può aprire.").foregroundStyle(.secondary).frame(maxHeight: .infinity) } else { ProgressView().frame(maxHeight: .infinity) }
    }

    private func open() async {
        guard let i = await model.read({ $0.item(id) }) else { failed = true; return }
        item = i
        recipe = Recipe(json: i.edits)
        saved = recipe
        if i.isVideo {
            guard let a = try? await Files.video(i) else { failed = true; return }
            length = (try? await a.load(.duration))?.seconds ?? i.duration ?? 0
            let g = AVAssetImageGenerator(asset: a)
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 1600, height: 1600)
            base = (try? await g.image(at: CMTime(seconds: min(1, length / 2), preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
        } else { base = await ImageStore.shared.full(i, side: 1600, edited: false) }
        guard let base else { failed = true; return }
        render()
        // anteprime dei filtri su una versione piccola
        let small = base.preparingThumbnail(of: CGSize(width: 150 * base.size.width / max(base.size.width, base.size.height), height: 150 * base.size.height / max(base.size.width, base.size.height))) ?? base
        swatches = await Task.detached {
            var out: [String: UIImage] = [:]
            for f in Edit.filters { var r = Recipe(); r.filter = f.key.isEmpty ? nil : f.key; out[f.key] = Renderer.apply(r.json, to: small) }
            return out
        }.value
    }

    /// Una sola anteprima alla volta: mentre si muove un cursore contano solo gli ultimi valori.
    private func render() {
        guard let base else { return }
        if rendering { again = true; return }
        rendering = true
        let r = recipe, cropping = page == .crop
        Task {
            shown = await Task.detached(priority: .userInitiated) {
                guard let c = Renderer.ci(base) else { return base }
                let g = Renderer.geometry(r, c)
                return Renderer.image(Renderer.color(r, cropping ? g : Renderer.crop(r, g), cube: 32)) ?? base
            }.value
            rendering = false
            if again { again = false; render() }
        }
    }

    // MARK: comandi

    private var controls: some View {
        VStack(spacing: 12) {
            Group {
                switch page {
                case .adjust: adjust
                case .filters: filters
                case .crop: crop
                case .video: video
                }
            }.frame(height: 128)
            HStack {
                ForEach(Page.allCases.filter { $0 != .video || item?.isVideo == true }, id: \.self) { p in
                    Button { withAnimation(.easeOut(duration: 0.15)) { page = p } } label: {
                        VStack(spacing: 3) { Image(systemName: p.symbol).font(.title3); Text(p.rawValue).font(.caption2.weight(.medium)) }.foregroundStyle(page == p ? .yellow : .white.opacity(0.7)).frame(maxWidth: .infinity)
                    }.accessibilityAddTraits(page == p ? .isSelected : [])
                }
            }.padding(.bottom, 8)
        }.padding(.top, 10)
    }

    private var adjust: some View {
        VStack(spacing: 10) {
            let a = Edit.adjustments.first { $0.key == key }!, value = recipe.adjust[key] ?? 0
            HStack { Text(a.label).font(.subheadline.weight(.semibold)); Spacer(); Text("\(Int((value * 100).rounded()))").font(.subheadline).monospacedDigit().foregroundStyle(value == 0 ? .white.opacity(0.6) : .yellow) }.padding(.horizontal, 22)
            Slider(value: Binding(get: { recipe.adjust[key] ?? 0 }, set: { v in let z = abs(v) < 0.02 ? 0 : v; recipe.adjust[key] = z == 0 ? nil : z }), in: Edit.positiveOnly.contains(key) ? 0...1 : -1...1).padding(.horizontal, 22)
                .accessibilityLabel(a.label)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    dial("Migliora", "wand.and.stars", false, false) { enhance() }
                    ForEach(Edit.adjustments) { a in dial(a.label, a.symbol, key == a.key, recipe.adjust[a.key] != nil) { key = a.key } }
                }.padding(.horizontal, 18)
            }
        }
    }

    private func dial(_ label: String, _ symbol: String, _ on: Bool, _ changed: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18)).frame(width: 46, height: 46).background(.white.opacity(on ? 0.22 : 0.08), in: Circle())
                .overlay(Circle().strokeBorder(changed ? .yellow : .white.opacity(on ? 0.6 : 0), lineWidth: 1.5)).foregroundStyle(changed ? .yellow : .white)
        }.accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func enhance() {
        guard let cg = base?.cgImage else { return }
        let k = 200 / Double(max(cg.width, cg.height))
        let a = Edit.autoEnhance(rgba: Renderer.pixels(cg, max(1, Int(Double(cg.width) * k)), max(1, Int(Double(cg.height) * k))))
        if a.isEmpty { model.say("La foto va già bene così") }
        for (k, v) in a { recipe.adjust[k] = v }
    }

    private var filters: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Edit.filters) { f in
                        let on = (recipe.filter ?? "") == f.key
                        Button { recipe.filter = f.key.isEmpty ? nil : f.key; recipe.filterAmount = 1 } label: {
                            VStack(spacing: 4) {
                                Color.white.opacity(0.1).frame(width: 60, height: 60).overlay { if let u = swatches[f.key] { Image(uiImage: u).resizable().scaledToFill() } }
                                    .clipShape(RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? .yellow : .clear, lineWidth: 2))
                                Text(f.label).font(.caption2).foregroundStyle(on ? .yellow : .white.opacity(0.8)).lineLimit(1).frame(width: 66)
                            }
                        }.accessibilityLabel("Filtro \(f.label)").accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(.horizontal, 18)
            }
            Slider(value: $recipe.filterAmount, in: 0...1).padding(.horizontal, 22).opacity(recipe.filter == nil ? 0 : 1).disabled(recipe.filter == nil).accessibilityHidden(recipe.filter == nil).accessibilityLabel("Intensità del filtro")
        }
    }

    private var crop: some View {
        VStack(spacing: 8) {
            HStack { Text("Raddrizza").font(.subheadline.weight(.semibold)); Spacer(); Text(String(format: "%.1f°", recipe.straighten).replacingOccurrences(of: ".", with: ",")).font(.subheadline).monospacedDigit() }.padding(.horizontal, 22)
            Slider(value: Binding(get: { recipe.straighten }, set: { recipe.straighten = abs($0) < 0.3 ? 0 : ($0 * 10).rounded() / 10 }), in: -20...20).padding(.horizontal, 22).accessibilityLabel("Raddrizza")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    dial("Ruota di 90 gradi", "rotate.left", false, false) { recipe.turn(-90); refit() }
                    dial("Rifletti", "arrow.left.and.right.righttriangle.left.righttriangle.right", false, false) { recipe.mirror() }
                    ForEach(Edit.aspects, id: \.key) { a in
                        Button(a.label) { aspect = a.key; refit(reset: true) }.font(.footnote.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.white.opacity(aspect == a.key ? 0.25 : 0.08), in: Capsule()).foregroundStyle(aspect == a.key ? .yellow : .white)
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    /// Adatta il riquadro alle proporzioni scelte.
    private func refit(reset: Bool = false) {
        guard let b = base else { return }
        let turned = recipe.rotate % 180 != 0, w = turned ? b.size.height : b.size.width, h = turned ? b.size.width : b.size.height
        let want = Edit.aspects.first { $0.key == aspect }?.ratio
        ratio = want == 0 ? w / h : want
        if let ratio { recipe.crop = Edit.fit(reset ? nil : recipe.crop, ratio: ratio, w, h) } else if reset { recipe.crop = nil }
    }

    private var video: some View {
        VStack(spacing: 10) {
            let t = recipe.trim ?? [0, length]
            HStack { Text("Inizio \(Fmt.duration(max(t[0], 0.01)).nonEmptyText ?? "0:00")"); Spacer(); Text("Fine \(Fmt.duration(t[1]))") }.font(.footnote).monospacedDigit().padding(.horizontal, 22)
            HStack(spacing: 14) {
                Slider(value: Binding(get: { t[0] }, set: { recipe.trim = trimmed($0, t[1]) }), in: 0...max(length - 0.5, 0.6)).accessibilityLabel("Inizio del video")
                Slider(value: Binding(get: { t[1] }, set: { recipe.trim = trimmed(t[0], $0) }), in: 0.5...max(length, 0.6)).accessibilityLabel("Fine del video")
            }.padding(.horizontal, 22)
            Toggle("Senza audio", isOn: $recipe.mute).padding(.horizontal, 22)
        }
    }

    private func trimmed(_ a: Double, _ b: Double) -> [Double]? {
        let s = min(a, length - 0.5), e = max(b, s + 0.5)
        return s < 0.05 && e > length - 0.05 ? nil : [s, min(e, length)]
    }
}

/// Riquadro di ritaglio con le maniglie agli angoli.
private struct CropOverlay: View {
    @Binding var crop: [Double]
    let ratio: Double?, size: CGSize
    @State private var start: [Double]?

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, r = CGRect(x: crop[0] * w, y: crop[1] * h, width: crop[2] * w, height: crop[3] * h)
            ZStack {
                Path { p in p.addRect(CGRect(origin: .zero, size: g.size)); p.addRect(r) }.fill(.black.opacity(0.6), style: FillStyle(eoFill: true))
                Path { p in
                    for k in 1...2 {
                        let x = r.minX + r.width * CGFloat(k) / 3, y = r.minY + r.height * CGFloat(k) / 3
                        p.move(to: .init(x: x, y: r.minY)); p.addLine(to: .init(x: x, y: r.maxY)); p.move(to: .init(x: r.minX, y: y)); p.addLine(to: .init(x: r.maxX, y: y))
                    }
                }.stroke(.white.opacity(0.45), lineWidth: 0.5)
                Rectangle().strokeBorder(.white, lineWidth: 1).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                Color.white.opacity(0.001).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY).gesture(drag(.move, g.size))
                corner(.topLeft, r.minX, r.minY, g.size); corner(.topRight, r.maxX, r.minY, g.size); corner(.bottomLeft, r.minX, r.maxY, g.size); corner(.bottomRight, r.maxX, r.maxY, g.size)
            }
        }
    }

    private func corner(_ h: Edit.Handle, _ x: CGFloat, _ y: CGFloat, _ s: CGSize) -> some View {
        Circle().fill(.white).frame(width: 15, height: 15).shadow(radius: 2).frame(width: 44, height: 44).contentShape(Rectangle()).position(x: x, y: y).gesture(drag(h, s))
    }

    private func drag(_ h: Edit.Handle, _ s: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { v in
            let from = start ?? crop
            if start == nil { start = crop }
            crop = Edit.drag(from, h, dx: v.translation.width / s.width, dy: v.translation.height / s.height, ratio: ratio, size.width, size.height)
        }.onEnded { _ in start = nil }
    }
}

/// Il video con le modifiche, mentre si regolano taglio e audio.
private struct VideoPreview: View {
    let item: Item, recipe: Recipe
    @State private var player: AVPlayer?
    var body: some View {
        ZStack { if let player { VideoPlayer(player: player) } else { ProgressView() } }
            .task(id: recipe) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let a = try? await Files.video(item) else { return }
                let i = AVPlayerItem(asset: a)
                i.videoComposition = await Renderer.composition(recipe, a)
                if let t = recipe.trim { i.forwardPlaybackEndTime = CMTime(seconds: t[1], preferredTimescale: 600) }
                guard !Task.isCancelled else { return }
                let p = player ?? AVPlayer()
                p.replaceCurrentItem(with: i)
                p.isMuted = recipe.mute
                await p.seek(to: CMTime(seconds: recipe.trim?[0] ?? 0, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                player = p
            }
            .onDisappear { player?.pause() }
    }
}
