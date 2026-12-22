import MapKit
import PhotoEngine
import SwiftUI

/// Luoghi: le foto sulla mappa, raggruppate secondo l'ingrandimento, o l'elenco delle località.
struct PlacesView: View {
    @Environment(AppModel.self) private var model
    @State private var list = false
    @State private var items: [Item] = []
    @State private var clusters: [MapCluster] = []
    @State private var region: MKCoordinateRegion?
    @State private var camera = MapCameraPosition.automatic
    @State private var loaded = false

    var body: some View {
        Group { if loaded && items.isEmpty { EmptyState(title: "Nessun luogo", text: "Qui compaiono le foto con una posizione. Puoi aggiungerla con «Modifica luogo».", symbol: "map") } else if list { placeList } else { map } }
            .page().navigationTitle("Luoghi").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Picker("Vista", selection: $list) { Image(systemName: "map").accessibilityLabel("Mappa").tag(false); Image(systemName: "list.bullet").accessibilityLabel("Elenco").tag(true) }.pickerStyle(.segmented).frame(width: 100) } }
            .task(id: model.version) {
                items = await model.read { $0.media("geotagged") }
                if !loaded, let r = Self.enclosing(items) { camera = .region(r); region = r }
                loaded = true
                await cluster()
            }
    }

    private var map: some View {
        Map(position: $camera) {
            ForEach(clusters) { c in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon)) {
                    NavigationLink(value: Route.day(ids: c.ids, title: c.cover.place?.nonEmptyText?.beforeComma ?? "Luogo", subtitle: Fmt.count(c.count, "elemento", "elementi"))) { Pin(cluster: c) }.buttonStyle(.plain)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapScaleView() }
        .onMapCameraChange { c in region = c.region; Task { await cluster() } }
    }

    private var placeList: some View {
        Loaded({ l in l.placesSummary().map { ($0, l.item($0.coverId)) } }) { places in
            List(places, id: \.0.id) { p, cover in
                NavigationLink(value: Route.day(ids: p.ids, title: p.place.beforeComma, subtitle: Fmt.count(p.count, "elemento", "elementi"))) {
                    HStack(spacing: 12) {
                        Thumb(item: cover).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading) { Text(p.place); Text(Fmt.count(p.count, "elemento", "elementi")).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }.cardRow()
            }
        }
    }

    private func cluster() async {
        let span = region?.span.latitudeDelta ?? 60, all = items
        let r = await Task.detached { MapCluster.make(all, span: span) }.value
        if r != clusters { clusters = r }
    }

    static func enclosing(_ items: [Item]) -> MKCoordinateRegion? {
        let la = items.compactMap(\.lat), lo = items.compactMap(\.lon)
        guard let a = la.min(), let b = la.max(), let c = lo.min(), let d = lo.max() else { return nil }
        return MKCoordinateRegion(center: .init(latitude: (a + b) / 2, longitude: (c + d) / 2), span: .init(latitudeDelta: min(150, max(0.05, (b - a) * 1.4)), longitudeDelta: min(340, max(0.05, (d - c) * 1.4))))
    }
}

private struct Pin: View {
    let cluster: MapCluster
    var body: some View {
        Thumb(item: cluster.cover, size: .tiny).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white, lineWidth: 2.5)).shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .overlay(alignment: .topTrailing) {
                if cluster.count > 1 { Text(Fmt.thousands(cluster.count)).font(.caption2.bold()).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(.blue, in: Capsule()).offset(x: 9, y: -8) }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(cluster.cover.place ?? "Luogo"), \(Fmt.count(cluster.count, "elemento", "elementi"))").accessibilityAddTraits(.isButton)
    }
}
