import AVFoundation
import PhotoEngine
import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Visore a schermo intero: si sfoglia, si ingrandisce, si chiude trascinando verso il basso.
struct ViewerView: View {
    let request: ViewerRequest
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var ids: [Int64]
    @State private var index: Int
    @State private var item: Item?
    @State private var chrome = true
    @State private var player = PlayerModel()
    @State private var drag: CGFloat = 0
    @State private var slideshow = false

    init(request: ViewerRequest) {
        self.request = request
        _ids = State(initialValue: request.ids)
        _index = State(initialValue: request.index)
    }

    private var deleted: Bool { request.view == "deleted" }

    var body: some View {
        ZStack {
            (chrome ? palette.background : .black).ignoresSafeArea().opacity(1 - min(0.9, Double(drag) / 400))
            Pager(ids: ids, index: $index, player: player, onTap: { withAnimation(.easeOut(duration: 0.2)) { chrome.toggle() } },
                  onDrag: { drag = $0 }, onClose: close)
                .ignoresSafeArea()
            if chrome && drag == 0 { controls.transition(.opacity) }
        }
        .statusBarHidden(!chrome)
        .persistentSystemOverlays(chrome ? .automatic : .hidden)
        .animation(.easeOut(duration: 0.2), value: chrome)
        .task(id: Key(id: ids.indices.contains(index) ? ids[index] : 0, version: model.version)) {
            guard ids.indices.contains(index) else { return }
            let id = ids[index]
            let i = await model.read { $0.item(id) }
            // la foto è sparita da questa vista (eliminata, nascosta, recuperata): si passa alla successiva
            if let i, (i.deleted != nil) == deleted, i.hidden == (request.view == "hidden") || request.view.hasPrefix("ids:") || deleted { item = i } else { remove(id) }
        }
        .fullScreenCover(isPresented: $slideshow) { SlideshowView(ids: ids, start: index) }
        .onDisappear { player.stop() }
        .accessibilityAction(.escape, close)
    }

    private struct Key: Hashable { let id: Int64, version: Int }

    private func remove(_ id: Int64) {
        guard let n = ids.firstIndex(of: id) else { return }
        if ids.count == 1 { close(); return }
        ids.remove(at: n)
        index = min(n, ids.count - 1)
    }

    private func close() {
        player.stop()
        withAnimation(.easeOut(duration: 0.2)) { model.viewer = nil }
    }

    // MARK: comandi

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                RoundButton("Chiudi", "chevron.left", close)
                Spacer(minLength: 0)
                if let i = item {
                    VStack(spacing: 1) {
                        Text(i.place?.nonEmptyText?.beforeComma ?? Fmt.relativeDay(i.taken)).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(i.place?.nonEmptyText == nil ? Fmt.time(i.taken) : "\(Fmt.relativeDay(i.taken)) \(Fmt.time(i.taken))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule())
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
                menu
            }
            .padding(.horizontal, 14).padding(.top, 6)
            Spacer()
            if item?.isVideo == true, player.ready { VideoControls(player: player).padding(.horizontal, 14).padding(.bottom, 10) }
            if let i = item { bottom(i) }
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder private func bottom(_ i: Item) -> some View {
        if deleted {
            HStack {
                Button("Recupera") { model.restore([i.id]) }
                Spacer()
                Button("Elimina definitivamente", role: .destructive) { model.purge([i.id]) }
            }
            .font(.body.weight(.medium)).padding(.horizontal, 20).padding(.vertical, 13).background(.ultraThinMaterial, in: Capsule()).padding(.horizontal, 14).padding(.bottom, 8)
        } else {
            HStack(spacing: 0) {
                BarButton("Condividi", "square.and.arrow.up") { model.share([i.id]) }
                BarButton(i.favorite ? "Togli dai preferiti" : "Preferito", i.favorite ? "heart.fill" : "heart", tint: i.favorite ? .pink : nil) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(); model.toggleFavorite([i.id])
                }
                BarButton("Informazioni", "info.circle") { model.sheet = .info(i.id) }
                BarButton("Modifica", "slider.horizontal.3") { player.pause(); model.sheet = .edit(i.id) }
                BarButton("Elimina", "trash") { model.trash([i.id]) }
            }
            .padding(.horizontal, 6).frame(maxWidth: 440).background(.ultraThinMaterial, in: Capsule()).padding(.horizontal, 14).padding(.bottom, 8)
        }
    }

    private var menu: some View {
        Menu {
            if let i = item {
                Button("Presentazione", systemImage: "play.rectangle") { player.pause(); slideshow = true }
                Button("Aggiungi a un album…", systemImage: "rectangle.stack.badge.plus") { model.sheet = .addToAlbum([i.id]) }
                Button("Modifica data e ora…", systemImage: "calendar") { model.sheet = .dateEdit([i.id]) }
                Button("Modifica luogo…", systemImage: "mappin.and.ellipse") { model.sheet = .placeEdit([i.id]) }
                Button(i.hidden ? "Mostra nella libreria" : "Nascondi", systemImage: i.hidden ? "eye" : "eye.slash") { model.hide([i.id], !i.hidden) }
                if i.edits != nil {
                    Divider()
                    Button("Condividi l'originale", systemImage: "square.and.arrow.up.on.square") { model.share([i.id], original: true) }
                    Button("Torna all'originale", systemImage: "arrow.uturn.backward") { model.write { $0.setEdits(i.id, nil) } }
                }
                if i.edits != nil || !i.path.hasPrefix("ph://") { Button("Salva una copia in Foto", systemImage: "square.and.arrow.down") { model.saveToPhotos([i.id]) } }
            }
        } label: { RoundButton.face("ellipsis") }
        .accessibilityLabel("Altro")
    }
}

struct RoundButton: View {
    let label: String, symbol: String, action: () -> Void
    init(_ l: String, _ s: String, _ a: @escaping () -> Void) { label = l; symbol = s; action = a }
    var body: some View { Button(action: action) { Self.face(symbol) }.accessibilityLabel(label) }
    static func face(_ s: String) -> some View { Image(systemName: s).font(.body.weight(.semibold)).frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle()).contentShape(Circle()) }
}

private struct BarButton: View {
    let label: String, symbol: String, tint: Color?, action: () -> Void
    init(_ l: String, _ s: String, tint: Color? = nil, _ a: @escaping () -> Void) { label = l; symbol = s; self.tint = tint; action = a }
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(tint ?? .primary).frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle()) }
            .accessibilityLabel(label)
    }
}

// MARK: pagine

struct Pager: UIViewControllerRepresentable {
    let ids: [Int64]
    @Binding var index: Int
    let player: PlayerModel
    let onTap: () -> Void, onDrag: (CGFloat) -> Void, onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let v = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
        v.dataSource = context.coordinator
        v.delegate = context.coordinator
        v.view.backgroundColor = .clear
        if let p = context.coordinator.page(index) { v.setViewControllers([p], direction: .forward, animated: false); context.coordinator.shown(p) }
        return v
    }

    func updateUIViewController(_ v: UIPageViewController, context: Context) {
        let c = context.coordinator, same = c.parent.ids == ids
        c.parent = self
        let now = v.viewControllers?.first as? PhotoPage
        let want = ids.indices.contains(index) ? ids[index] : nil
        if now?.id != want, let p = c.page(index) { v.setViewControllers([p], direction: .forward, animated: false); c.shown(p) }
        else if !same, let now { v.setViewControllers([now], direction: .forward, animated: false) }   // le pagine vicine sono cambiate
        now?.refresh()
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: Pager
        init(_ p: Pager) { parent = p }

        func page(_ n: Int) -> PhotoPage? {
            guard parent.ids.indices.contains(n) else { return nil }
            return PhotoPage(parent.ids[n], player: parent.player, onTap: { [weak self] in self?.parent.onTap() }, onDrag: { [weak self] in self?.parent.onDrag($0) }, onClose: { [weak self] in self?.parent.onClose() })
        }

        func shown(_ p: PhotoPage) { p.activate() }

        private func neighbour(_ v: UIViewController, _ d: Int) -> UIViewController? {
            guard let p = v as? PhotoPage else { return nil }
            // di solito è vicino all'indice attuale: niente ricerca in decine di migliaia di id
            let near = parent.index
            let n = (max(0, near - 3)...(near + 3)).first { parent.ids.indices.contains($0) && parent.ids[$0] == p.id } ?? parent.ids.firstIndex(of: p.id)
            return n.flatMap { page($0 + d) }
        }

        func pageViewController(_ p: UIPageViewController, viewControllerBefore v: UIViewController) -> UIViewController? { neighbour(v, -1) }
        func pageViewController(_ p: UIPageViewController, viewControllerAfter v: UIViewController) -> UIViewController? { neighbour(v, 1) }

        func pageViewController(_ v: UIPageViewController, didFinishAnimating: Bool, previousViewControllers old: [UIViewController], transitionCompleted ok: Bool) {
            guard ok, let p = v.viewControllers?.first as? PhotoPage, let n = parent.ids.firstIndex(of: p.id) else { return }
            old.forEach { ($0 as? PhotoPage)?.deactivate() }
            parent.index = n
            shown(p)
        }
    }
}

final class PlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var layerPlayer: AVPlayer? { get { (layer as! AVPlayerLayer).player } set { (layer as! AVPlayerLayer).player = newValue } }
}

/// Una foto o un video a schermo intero.
final class PhotoPage: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate, PHLivePhotoViewDelegate {
    let id: Int64
    private let player: PlayerModel, onTap: () -> Void, onDrag: (CGFloat) -> Void, onClose: () -> Void
    private let scroll = UIScrollView(), image = UIImageView(), video = PlayerView(), spinner = UIActivityIndicatorView(style: .large), message = UILabel()
    private var live: PHLivePhotoView?, livePlayer: AVPlayer?, badge: UIButton?
    private var item: Item?, loaded: (String?, Double?) = (nil, nil), sharp = false, active = false
    private var work: Task<Void, Never>?

    init(_ id: Int64, player: PlayerModel, onTap: @escaping () -> Void, onDrag: @escaping (CGFloat) -> Void, onClose: @escaping () -> Void) {
        self.id = id; self.player = player; self.onTap = onTap; self.onDrag = onDrag; self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.delegate = self
        scroll.maximumZoomScale = 8
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.decelerationRate = .fast
        view.addSubview(scroll)
        image.contentMode = .scaleAspectFit
        image.isUserInteractionEnabled = true
        image.isAccessibilityElement = true
        image.accessibilityIdentifier = "foto-aperta"
        image.accessibilityTraits = .image
        scroll.addSubview(image)
        video.isHidden = true
        (video.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        image.addSubview(video)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        message.numberOfLines = 0
        message.textAlignment = .center
        message.textColor = .secondaryLabel
        message.font = .preferredFont(forTextStyle: .subheadline)
        view.addSubview(message)

        let twice = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap))
        once.require(toFail: twice)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
        pan.delegate = self
        [twice, once, pan].forEach(view.addGestureRecognizer)
        refresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        spinner.center = CGPoint(x: b.midX, y: b.midY)
        message.frame = b.insetBy(dx: 40, dy: 200)
        guard scroll.frame.size != b.size else { return }
        scroll.zoomScale = 1
        scroll.frame = b
        layoutImage()
    }

    /// L'immagine occupa esattamente il suo spazio: lo zoom non mostra bande vuote.
    private func layoutImage() {
        guard scroll.zoomScale == 1 else { return }
        let b = scroll.bounds.size
        let s = image.image?.size ?? CGSize(width: CGFloat(max(1, item?.width ?? 1)), height: CGFloat(max(1, item?.height ?? 1)))
        guard b.width > 0, s.width > 0, s.height > 0 else { return }
        let k = min(b.width / s.width, b.height / s.height)
        image.frame = CGRect(x: 0, y: 0, width: s.width * k, height: s.height * k)
        video.frame = image.bounds
        live?.frame = image.bounds
        scroll.contentSize = image.frame.size
        center()
        if let badge { badge.frame.origin = CGPoint(x: max(14, scroll.contentInset.left + 10), y: max(view.safeAreaInsets.top + 60, scroll.contentInset.top + 10)) }
    }

    private func center() {
        let b = scroll.bounds.size, c = image.frame.size
        scroll.contentInset = UIEdgeInsets(top: max(0, (b.height - c.height) / 2), left: max(0, (b.width - c.width) / 2), bottom: 0, right: 0)
    }

    func viewForZooming(in s: UIScrollView) -> UIView? { item?.isVideo == true ? nil : image }
    func scrollViewDidZoom(_ s: UIScrollView) { center(); badge?.isHidden = s.zoomScale > 1.01 }
    func scrollViewWillBeginZooming(_ s: UIScrollView, with v: UIView?) { loadSharp() }

    // MARK: contenuto

    func refresh() {
        Task { @MainActor in
            guard let i = await AppModel.shared.read({ [id] in $0.item(id) }) else { return }
            let changed = item == nil || loaded.0 != i.edits || loaded.1 != i.mtime
            item = i
            image.accessibilityLabel = PhotoCell.describe(i)
            guard changed else { return }
            loaded = (i.edits, i.mtime)
            sharp = false
            if let u = ImageStore.shared.cached(i, .medium) ?? ImageStore.shared.cached(i, .small) ?? ImageStore.shared.cached(i, .tiny) { image.image = u }
            layoutImage()
            work?.cancel()
            work = Task { await load(i) }
            if active { activate() }
        }
    }

    private func load(_ i: Item) async {
        if image.image == nil { spinner.startAnimating() }
        let side = max(view.bounds.width, view.bounds.height, 400) * traitCollection.displayScale
        let u = i.isVideo ? await ImageStore.shared.image(i, .medium) : await ImageStore.shared.full(i, side: side)
        guard !Task.isCancelled else { return }
        spinner.stopAnimating()
        if let u { let z = scroll.zoomScale; image.image = u; if z == 1 { layoutImage() } }
        else if image.image == nil { message.text = i.path.hasPrefix("cloud") ? "Il cloud non risponde.\nControlla la connessione e riprova." : "La foto non si può aprire." }
        if !i.isVideo && i.isLive && i.edits == nil { await prepareLive(i) }
    }

    /// Ingrandendo si passa alla piena risoluzione.
    private func loadSharp() {
        guard let i = item, !i.isVideo, !sharp else { return }
        sharp = true
        Task { if let u = await ImageStore.shared.full(i, side: min(CGFloat(max(i.width, i.height, 4000)), 8000)), item?.id == i.id { image.image = u } }
    }

    // MARK: video e Live Photo

    func activate() {
        active = true
        guard let i = item, i.isVideo else { if item != nil { player.stop() }; return }
        video.isHidden = false
        player.open(i) { [weak self] p in self?.video.layerPlayer = p }
    }

    func deactivate() {
        active = false
        video.layerPlayer = nil
        video.isHidden = true
        livePlayer?.pause()
        live?.stopPlayback()
        if scroll.zoomScale != 1 { scroll.setZoomScale(1, animated: false) }
    }

    private func prepareLive(_ i: Item) async {
        if case .device(let ph)? = Files.location(i), let a = ImageStore.shared.phAsset(ph), a.mediaSubtypes.contains(.photoLive) {
            let o = PHLivePhotoRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .highQualityFormat
            let side = max(view.bounds.width, view.bounds.height) * traitCollection.displayScale
            let photo: PHLivePhoto? = await withCheckedContinuation { c in
                var done = false
                PHImageManager.default().requestLivePhoto(for: a, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: o) { p, _ in if !done { done = true; c.resume(returning: p) } }
            }
            guard let photo, live == nil else { return }
            let v = PHLivePhotoView(frame: image.bounds)
            v.livePhoto = photo
            v.contentMode = .scaleAspectFit
            v.delegate = self
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            image.addSubview(v)
            live = v
            addBadge { [weak v] in v?.startPlayback(with: .full) }
        } else if let a = await Files.liveVideo(i) {
            addBadge { [weak self] in self?.playLive(a) }
        }
    }

    private func addBadge(_ play: @escaping () -> Void) {
        guard badge == nil else { return }
        var c = UIButton.Configuration.gray()
        c.image = UIImage(systemName: "livephoto", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        c.title = "LIVE"
        c.imagePadding = 4
        c.cornerStyle = .capsule
        c.background.visualEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        c.background.backgroundColor = .clear
        c.contentInsets = .init(top: 5, leading: 9, bottom: 5, trailing: 10)
        c.titleTextAttributesTransformer = .init { var a = $0; a.font = .systemFont(ofSize: 11, weight: .semibold); return a }
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in play() })
        b.tintColor = .label
        b.accessibilityLabel = "Riproduci la Live Photo"
        b.sizeToFit()
        view.addSubview(b)
        badge = b
        layoutImage()
    }

    private func playLive(_ a: AVAsset) {
        let p = AVPlayer(playerItem: AVPlayerItem(asset: a))
        livePlayer = p
        video.layerPlayer = p
        video.isHidden = false
        p.play()
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self] _ in self?.video.isHidden = true; self?.video.layerPlayer = nil }
    }

    // MARK: gesti

    @objc private func tap() { onTap() }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        guard item?.isVideo != true else { return }
        if scroll.zoomScale > 1.01 { scroll.setZoomScale(1, animated: true); return }
        loadSharp()
        let p = g.location(in: image), z: CGFloat = 2.8, s = CGSize(width: scroll.bounds.width / z, height: scroll.bounds.height / z)
        scroll.zoom(to: CGRect(x: p.x - s.width / 2, y: p.y - s.height / 2, width: s.width, height: s.height), animated: true)
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer else { return true }
        let v = p.velocity(in: view)
        return scroll.zoomScale <= 1.01 && v.y > abs(v.x) * 1.3 && v.y > 0
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool { o === scroll.panGestureRecognizer }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: view), y = max(0, t.y)
        switch g.state {
        case .changed:
            let k = max(0.6, 1 - y / 900)
            scroll.transform = CGAffineTransform(translationX: t.x, y: y).scaledBy(x: k, y: k)
            onDrag(y)
        case .ended where y > 110 || g.velocity(in: view).y > 900: onClose()
        case .ended, .cancelled, .failed:
            UIView.animate(withDuration: 0.25) { self.scroll.transform = .identity }
            onDrag(0)
        default: break
        }
    }
}

// MARK: video

@MainActor @Observable
final class PlayerModel {
    private(set) var ready = false
    private(set) var playing = false
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var failed = false
    var muted = false { didSet { player?.isMuted = muted } }
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var end: NSObjectProtocol?
    @ObservationIgnored private var current: Int64?
    @ObservationIgnored private var recipe: String?
    @ObservationIgnored private var wasPlaying = false
    @ObservationIgnored private var start = 0.0

    func open(_ i: Item, _ deliver: @escaping (AVPlayer) -> Void) {
        if current == i.id, recipe == i.edits, let player { deliver(player); return }
        stop()
        current = i.id
        recipe = i.edits
        Task {
            guard let a = try? await Files.video(i), current == i.id else { if current == i.id { failed = true; AppModel.shared.say("Il video non è disponibile.") }; return }
            let r = Recipe(json: i.edits), it = AVPlayerItem(asset: a)
            it.videoComposition = await Renderer.composition(r, a)
            let full = (try? await a.load(.duration))?.seconds ?? i.duration ?? 0
            guard current == i.id else { return }
            start = r.trim?[0] ?? 0
            length = (r.trim?[1] ?? full) - start
            if let t = r.trim { it.forwardPlaybackEndTime = CMTime(seconds: t[1], preferredTimescale: 600) }
            let p = AVPlayer(playerItem: it)
            p.isMuted = muted || r.mute
            player = p
            if start > 0 { await p.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
            observer = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
                MainActor.assumeIsolated { guard let self else { return }; self.time = max(0, t.seconds - self.start); self.playing = self.player?.timeControlStatus != .paused }
            }
            end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: it, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.seek(0); self?.pause() } }
            // il suono parte solo quando si guarda un video, senza togliere il volume agli altri prima
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            deliver(p)
            ready = true
            play()
        }
    }

    func play() { player?.play(); playing = true }
    func pause() { player?.pause(); playing = false }
    func toggle() { playing ? pause() : play() }

    func scrub(_ t: Double, done: Bool) {
        if !done && playing { wasPlaying = true; pause() }
        seek(t)
        if done && wasPlaying { wasPlaying = false; play() }
    }

    private func seek(_ t: Double) {
        time = t
        player?.seek(to: CMTime(seconds: start + t, preferredTimescale: 600), toleranceBefore: .init(value: 1, timescale: 20), toleranceAfter: .init(value: 1, timescale: 20))
    }

    func stop() {
        if let observer { player?.removeTimeObserver(observer) }
        if let end { NotificationCenter.default.removeObserver(end) }
        player?.pause()
        player = nil; observer = nil; end = nil; current = nil
        ready = false; playing = false; failed = false; time = 0; length = 0
    }
}

struct VideoControls: View {
    @Bindable var player: PlayerModel
    var body: some View {
        HStack(spacing: 12) {
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 34, height: 34).contentTransition(.symbolEffect(.replace)) }
                .accessibilityLabel(player.playing ? "Pausa" : "Riproduci")
            Slider(value: Binding(get: { min(player.time, player.length) }, set: { player.scrub($0, done: false) }), in: 0...max(player.length, 0.1)) { editing in if !editing { player.scrub(player.time, done: true) } }
                .accessibilityLabel("Posizione").accessibilityValue(Fmt.duration(max(1, player.time)))
            Text("\(player.time < 0.5 ? "0:00" : Fmt.duration(player.time)) / \(Fmt.duration(player.length))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Button { player.muted.toggle() } label: { Image(systemName: player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 30, height: 34) }.accessibilityLabel(player.muted ? "Attiva l'audio" : "Togli l'audio")
        }
        .padding(.horizontal, 14).padding(.vertical, 5).background(.ultraThinMaterial, in: Capsule()).frame(maxWidth: 560)
    }
}
