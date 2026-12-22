import PhotoEngine
import SwiftUI
import UIKit

/// Griglia quadrata calcolata senza scorrere gli elementi: resta veloce con decine di migliaia di foto.
final class SquareLayout: UICollectionViewLayout {
    let columns: Int, gap: CGFloat = 1.5
    /// elemento che deve restare dov'è quando cambia il numero di colonne: (indice, distanza dal bordo alto)
    var anchor: (index: Int, y: CGFloat)?
    private var side: CGFloat = 0, count = 0, width: CGFloat = 0

    init(columns: Int) { self.columns = max(1, columns); super.init() }
    required init?(coder: NSCoder) { nil }

    override func prepare() {
        guard let v = collectionView else { return }
        width = v.bounds.width
        count = v.numberOfSections > 0 ? v.numberOfItems(inSection: 0) : 0
        side = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
    }

    override var collectionViewContentSize: CGSize {
        let rows = (count + columns - 1) / columns
        return CGSize(width: width, height: max(0, CGFloat(rows) * (side + gap) - gap))
    }

    func frame(_ i: Int) -> CGRect { CGRect(x: CGFloat(i % columns) * (side + gap), y: CGFloat(i / columns) * (side + gap), width: side, height: side) }

    override func layoutAttributesForItem(at p: IndexPath) -> UICollectionViewLayoutAttributes? {
        let a = UICollectionViewLayoutAttributes(forCellWith: p)
        a.frame = frame(p.item)
        return a
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard side > 0, count > 0 else { return [] }
        let first = max(0, Int(rect.minY / (side + gap))) * columns, last = min(count, (max(0, Int(rect.maxY / (side + gap))) + 1) * columns)
        return first < last ? (first..<last).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) } : []
    }

    override func shouldInvalidateLayout(forBoundsChange b: CGRect) -> Bool { b.width != width }

    func offset(for index: Int, y: CGFloat) -> CGFloat {
        guard let v = collectionView else { return 0 }
        let top = -v.adjustedContentInset.top, bottom = max(top, collectionViewContentSize.height - v.bounds.height + v.adjustedContentInset.bottom)
        return min(max(frame(index).minY - y, top), bottom)
    }

    override func targetContentOffset(forProposedContentOffset p: CGPoint) -> CGPoint {
        guard let a = anchor, a.index < count else { return p }
        return CGPoint(x: 0, y: offset(for: a.index, y: a.y))
    }
}

final class PhotoCell: UICollectionViewCell {
    static let id = "foto"
    private let image = UIImageView(), shade = CAGradientLayer(), info = UILabel(), heart = UIImageView(image: UIImage(systemName: "heart.fill")), check = UIImageView(), live = UIImageView(image: UIImage(systemName: "livephoto"))
    private var request: ImageStore.Request?
    private var shown: (Int64, String?)?
    var selecting = false { didSet { refreshCheck() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        image.contentMode = .scaleAspectFill
        image.clipsToBounds = true
        contentView.addSubview(image)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.5).cgColor]
        contentView.layer.addSublayer(shade)
        info.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        info.textColor = .white
        info.textAlignment = .right
        for v in [heart, live] { v.tintColor = .white; v.contentMode = .scaleAspectFit; v.preferredSymbolConfiguration = .init(pointSize: 11, weight: .semibold) }
        for v in [info, heart, live, check] { contentView.addSubview(v) }
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        image.frame = b
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shade.frame = CGRect(x: 0, y: b.height - 26, width: b.width, height: 26)
        CATransaction.commit()
        info.frame = CGRect(x: 4, y: b.height - 19, width: b.width - 9, height: 15)
        heart.frame = CGRect(x: 5, y: b.height - 18, width: 14, height: 13)
        live.frame = CGRect(x: 5, y: 5, width: 14, height: 14)
        check.frame = CGRect(x: b.width - 27, y: b.height - 27, width: 23, height: 23)
    }

    func show(_ i: Item, side: CGFloat, position: Int) {
        let size = ImageStore.Size.fitting(side), dense = side < 120
        if shown?.0 != i.id || shown?.1 != i.edits || image.image == nil {
            request?.cancel()
            shown = (i.id, i.edits)
            image.image = ImageStore.shared.cached(i, size)
            contentView.backgroundColor = .secondarySystemFill
            if image.image == nil { request = ImageStore.shared.load(i, size) { [weak self] u in if let u { self?.image.image = u } else { self?.missing(i) } } }
        }
        info.text = i.isVideo && !dense ? Fmt.duration(i.duration) : nil
        heart.isHidden = !i.favorite || dense
        live.isHidden = !i.isLive || dense || i.isVideo
        shade.isHidden = info.text == nil && heart.isHidden
        accessibilityLabel = Self.describe(i)
        accessibilityIdentifier = "foto-\(position)"
        accessibilityTraits = isSelected ? [.image, .selected] : .image
    }

    private func missing(_ i: Item) {
        guard image.image == nil else { return }
        image.contentMode = .center
        image.tintColor = .tertiaryLabel
        image.image = UIImage(systemName: i.isVideo ? "video" : "photo")
    }

    static func describe(_ i: Item) -> String {
        [i.isVideo ? "Video, \(Fmt.duration(i.duration))" : i.isLive ? "Live Photo" : i.has("screenshot") ? "Istantanea schermo" : "Foto", Fmt.day(i.taken), i.place?.nonEmptyText, i.favorite ? "preferita" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    override var isSelected: Bool { didSet { refreshCheck() } }

    private func refreshCheck() {
        check.isHidden = !selecting
        image.alpha = selecting && isSelected ? 0.65 : 1
        guard selecting else { return }
        let c = UIImage.SymbolConfiguration(pointSize: 21).applying(UIImage.SymbolConfiguration(paletteColors: isSelected ? [.white, .tintColor] : [.white, .clear]))
        check.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle", withConfiguration: isSelected ? c : UIImage.SymbolConfiguration(pointSize: 21).applying(UIImage.SymbolConfiguration(hierarchicalColor: .white)))
        accessibilityTraits = isSelected ? [.image, .selected] : .image
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        request?.cancel(); request = nil
        shown = nil
        image.image = nil
        image.contentMode = .scaleAspectFill
    }
}

extension String { var nonEmptyText: String? { isEmpty ? nil : self } }

/// Vista che, quando cambia larghezza (rotazione, finestre su iPad), tiene ferma la foto al centro.
final class GridView: UICollectionView {
    var stickToEnd = false
    var pending: Int?
    var onFirstLayout: (() -> Void)?
    private var lastWidth: CGFloat = 0

    var square: SquareLayout { collectionViewLayout as! SquareLayout }

    func center() -> (index: Int, y: CGFloat)? {
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        guard let p = indexPathForItem(at: c) ?? indexPathsForVisibleItems.min(by: { a, b in abs(square.frame(a.item).midY - c.y) < abs(square.frame(b.item).midY - c.y) }) else { return nil }
        return (p.item, square.frame(p.item).minY - contentOffset.y)
    }

    override func layoutSubviews() {
        let keep = lastWidth > 0 && bounds.width != lastWidth && !stickToEnd ? center() : nil
        super.layoutSubviews()
        lastWidth = bounds.width
        guard bounds.height > 0, numberOfSections > 0, numberOfItems(inSection: 0) > 0, !isDragging, !isDecelerating else { return }
        if let p = pending {
            pending = nil
            contentOffset.y = square.offset(for: min(p, numberOfItems(inSection: 0) - 1), y: bounds.height * 0.35)
            onFirstLayout?()
        } else if stickToEnd {
            let end = square.offset(for: numberOfItems(inSection: 0) - 1, y: 0)
            if abs(contentOffset.y - end) > 0.5 { contentOffset.y = end; onFirstLayout?() }
        } else if let k = keep { contentOffset.y = square.offset(for: k.index, y: k.y) }
    }
}

struct PhotoGrid: UIViewRepresentable {
    var items: [Item]
    @Binding var selection: Set<Int64>
    var selecting = false
    @Binding var columns: Int
    var startAtEnd = false
    /// scorre a questo indice (cambia `token` per ripetere)
    var focus: (index: Int, token: Int)?
    var bottomInset: CGFloat = 0
    var onOpen: (Int) -> Void
    var onVisible: ((Int, Int) -> Void)?
    var menu: ((Item) -> UIMenu?)?

    static var steps: [Int] { UIDevice.current.userInterfaceIdiom == .pad ? [3, 5, 7, 10, 14] : [1, 3, 5, 7, 10] }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GridView {
        let v = GridView(frame: .zero, collectionViewLayout: SquareLayout(columns: columns))
        v.register(PhotoCell.self, forCellWithReuseIdentifier: PhotoCell.id)
        v.backgroundColor = .clear
        v.dataSource = context.coordinator
        v.delegate = context.coordinator
        v.prefetchDataSource = context.coordinator
        v.alwaysBounceVertical = true
        v.allowsMultipleSelectionDuringEditing = true
        v.accessibilityIdentifier = "griglia"
        v.stickToEnd = startAtEnd && focus == nil
        if let f = focus { v.pending = f.index; context.coordinator.focusToken = f.token }
        v.onFirstLayout = { [weak c = context.coordinator, weak v] in if let v { c?.reportVisible(v) } }
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch))
        v.addGestureRecognizer(pinch)
        return v
    }

    func updateUIView(_ v: GridView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if v.contentInset.bottom != bottomInset { v.contentInset.bottom = bottomInset; v.verticalScrollIndicatorInsets.bottom = bottomInset }
        c.apply(items, to: v)
        if v.isEditing != selecting {
            v.isEditing = selecting
            for case let cell as PhotoCell in v.visibleCells { cell.selecting = selecting }
        }
        c.syncSelection(v)
        if v.square.columns != columns { c.setColumns(columns, v, anchor: v.center()) }
        if let f = focus, f.token != c.focusToken { c.focusToken = f.token; v.stickToEnd = false; v.pending = f.index; v.setNeedsLayout() }
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching {
        var parent: PhotoGrid
        var items: [Item] = []
        var focusToken = -1
        private var lastVisible = (-1, -1)
        private var prefetching: [Int64: ImageStore.Request] = [:]

        init(_ p: PhotoGrid) { parent = p }

        /// Aggiorna le foto senza spostare ciò che si sta guardando.
        func apply(_ new: [Item], to v: GridView) {
            guard new != items else { return }
            let old = items
            items = new
            if old.map(\.id) == new.map(\.id) {
                for p in v.indexPathsForVisibleItems { (v.cellForItem(at: p) as? PhotoCell)?.show(new[p.item], side: side(v), position: p.item) }
                return
            }
            let anchor = old.isEmpty || v.stickToEnd || v.pending != nil ? nil : v.center()
            v.reloadData()
            v.collectionViewLayout.invalidateLayout()
            v.layoutIfNeeded()
            guard let a = anchor, a.index < old.count else { return }
            // se la foto non c'è più, la prima successiva che esiste ancora
            var index: [Int64: Int] = [:]
            for (n, i) in new.enumerated() { index[i.id] = n }
            if let n = old[a.index...].lazy.compactMap({ index[$0.id] }).first ?? old[..<a.index].reversed().lazy.compactMap({ index[$0.id] }).first {
                v.contentOffset.y = v.square.offset(for: n, y: a.y)
            }
        }

        private func side(_ v: UICollectionView) -> CGFloat { v.bounds.width / CGFloat(max(1, (v.collectionViewLayout as! SquareLayout).columns)) * v.traitCollection.displayScale }

        func syncSelection(_ v: GridView) {
            let have = Set((v.indexPathsForSelectedItems ?? []).compactMap { $0.item < items.count ? items[$0.item].id : nil }), want = parent.selecting ? parent.selection : []
            guard have != want else { return }
            for (n, i) in items.enumerated() where have.contains(i.id) != want.contains(i.id) {
                if want.contains(i.id) { v.selectItem(at: IndexPath(item: n, section: 0), animated: false, scrollPosition: []) } else { v.deselectItem(at: IndexPath(item: n, section: 0), animated: false) }
            }
        }

        // MARK: colonne

        func setColumns(_ n: Int, _ v: GridView, anchor: (index: Int, y: CGFloat)?) {
            let l = SquareLayout(columns: n)
            l.anchor = anchor
            v.setCollectionViewLayout(l, animated: !UIAccessibility.isReduceMotionEnabled && v.window != nil) { [weak self, weak v] _ in
                l.anchor = nil
                guard let self, let v else { return }
                for p in v.indexPathsForVisibleItems where p.item < self.items.count { (v.cellForItem(at: p) as? PhotoCell)?.show(self.items[p.item], side: self.side(v), position: p.item) }
                self.reportVisible(v)
            }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard let v = g.view as? GridView, g.state == .changed else { return }
            let steps = PhotoGrid.steps, now = v.square.columns
            let next = g.scale > 1.35 ? steps.last { $0 < now } : g.scale < 0.74 ? steps.first { $0 > now } : nil
            guard let next else { return }
            g.scale = 1
            v.stickToEnd = false
            let p = g.location(in: v)
            let a = v.indexPathForItem(at: p).map { (index: $0.item, y: v.square.frame($0.item).minY - v.contentOffset.y) } ?? v.center()
            setColumns(next, v, anchor: a)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            parent.columns = next
        }

        // MARK: dati e azioni

        func collectionView(_ v: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }

        func collectionView(_ v: UICollectionView, cellForItemAt p: IndexPath) -> UICollectionViewCell {
            let c = v.dequeueReusableCell(withReuseIdentifier: PhotoCell.id, for: p) as! PhotoCell
            c.selecting = parent.selecting
            c.show(items[p.item], side: side(v), position: p.item)
            return c
        }

        func collectionView(_ v: UICollectionView, prefetchItemsAt paths: [IndexPath]) {
            let s = ImageStore.Size.fitting(side(v))
            for p in paths where p.item < items.count {
                let i = items[p.item]
                if ImageStore.shared.cached(i, s) == nil { prefetching[i.id] = ImageStore.shared.load(i, s) { [weak self] _ in self?.prefetching[i.id] = nil } }
            }
        }

        func collectionView(_ v: UICollectionView, cancelPrefetchingForItemsAt paths: [IndexPath]) {
            for p in paths where p.item < items.count { prefetching.removeValue(forKey: items[p.item].id)?.cancel() }
        }

        func collectionView(_ v: UICollectionView, didSelectItemAt p: IndexPath) {
            if parent.selecting { parent.selection.insert(items[p.item].id) } else { v.deselectItem(at: p, animated: false); parent.onOpen(p.item) }
        }

        func collectionView(_ v: UICollectionView, didDeselectItemAt p: IndexPath) {
            if parent.selecting, p.item < items.count { parent.selection.remove(items[p.item].id) }
        }

        // trascinando il dito si selezionano più foto
        func collectionView(_ v: UICollectionView, shouldBeginMultipleSelectionInteractionAt p: IndexPath) -> Bool { parent.selecting }

        func collectionView(_ v: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
            guard !parent.selecting, let p = paths.first, p.item < items.count, let make = parent.menu else { return nil }
            let i = items[p.item]
            return UIContextMenuConfiguration(identifier: NSNumber(value: i.id), previewProvider: { PreviewController(i) }) { _ in make(i) }
        }

        func collectionView(_ v: UICollectionView, willPerformPreviewActionForMenuWith c: UIContextMenuConfiguration, animator: UIContextMenuInteractionCommitAnimating) {
            guard let id = (c.identifier as? NSNumber)?.int64Value, let n = items.firstIndex(where: { $0.id == id }) else { return }
            animator.addCompletion { self.parent.onOpen(n) }
        }

        func scrollViewWillBeginDragging(_ s: UIScrollView) { (s as? GridView)?.stickToEnd = false }
        func scrollViewDidScroll(_ s: UIScrollView) { if let v = s as? GridView { reportVisible(v) } }

        func reportVisible(_ v: GridView) {
            guard let f = parent.onVisible, !items.isEmpty, v.bounds.height > 0 else { return }
            let row = (v.bounds.width + v.square.gap) / CGFloat(v.square.columns), top = v.contentOffset.y + v.adjustedContentInset.top
            let first = min(items.count - 1, max(0, Int(top / row)) * v.square.columns)
            let last = min(items.count - 1, max(first, (Int((v.contentOffset.y + v.bounds.height - v.adjustedContentInset.bottom) / row) + 1) * v.square.columns - 1))
            guard lastVisible != (first, last) else { return }
            lastVisible = (first, last)
            DispatchQueue.main.async { f(first, last) }
        }
    }
}

/// Anteprima della pressione prolungata.
private final class PreviewController: UIViewController {
    private let item: Item
    init(_ i: Item) { item = i; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let v = UIImageView(image: ImageStore.shared.cached(item, .medium) ?? ImageStore.shared.cached(item, .small))
        v.contentMode = .scaleAspectFill
        view = v
        let w = CGFloat(max(1, item.width)), h = CGFloat(max(1, item.height)), k = min(360 / w, 480 / h)
        preferredContentSize = CGSize(width: w * k, height: h * k)
        ImageStore.shared.load(item, .medium) { u in if let u { v.image = u } }
    }
}
