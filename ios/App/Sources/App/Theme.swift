import SwiftUI

/// Tema come nell'app per Android: come il sistema, chiaro, scuro e nero puro (per OLED e per guardare le foto).
enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark, black
    var id: String { rawValue }
    var label: String { ["system": "Come il sistema", "light": "Chiaro", "dark": "Scuro", "black": "Nero puro"][rawValue]! }
    var style: UIUserInterfaceStyle { self == .system ? .unspecified : self == .light ? .light : .dark }

    /// Lo stile vale per tutta la finestra: anche fogli, menu e griglie UIKit.
    @MainActor static func apply(_ theme: AppTheme) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for w in scene.windows { w.overrideUserInterfaceStyle = theme.style } }
    }
}

/// I pochi colori dell'app: il resto lo fanno le foto.
struct Palette: Equatable {
    var background: Color, card: Color, raised: Color, accent: Color, isDark: Bool

    static let light = Palette(background: Color(hex: 0xFFFFFF), card: Color(hex: 0xF2F2F7), raised: Color(hex: 0xE5E5EA), accent: Color(hex: 0x007AFF), isDark: false)
    static let dark = Palette(background: Color(hex: 0x1C1C1E), card: Color(hex: 0x2C2C2E), raised: Color(hex: 0x3A3A3C), accent: Color(hex: 0x0A84FF), isDark: true)
    static let black = Palette(background: .black, card: Color(hex: 0x141416), raised: Color(hex: 0x232326), accent: Color(hex: 0x0A84FF), isDark: true)

    static func of(_ theme: AppTheme, _ scheme: ColorScheme) -> Palette {
        switch theme {
        case .system: return scheme == .dark ? .dark : .light
        case .light: return .light
        case .dark: return .dark
        case .black: return .black
        }
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.light }
extension EnvironmentValues { var palette: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } } }

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// Applica tema e colori a un contenuto (radice dell'app, fogli).
struct Themed: ViewModifier {
    @AppStorage("theme") private var theme = AppTheme.system
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let p = Palette.of(theme, scheme)
        content.environment(\.palette, p).tint(p.accent)
            .onAppear { AppTheme.apply(theme) }
            .onChange(of: theme) { AppTheme.apply(theme) }
    }
}

/// Sfondo delle pagine e delle liste.
struct PageBackground: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.scrollContentBackground(.hidden).background(palette.background.ignoresSafeArea()) }
}

struct CardRow: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.listRowBackground(palette.card) }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
    func page() -> some View { modifier(PageBackground()) }
    func cardRow() -> some View { modifier(CardRow()) }
}

let corner: CGFloat = 14
