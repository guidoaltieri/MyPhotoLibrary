import XCTest

/// Base delle prove dell'interfaccia: avvio con impostazioni note e schermate salvate.
class UICase: XCTestCase {
    let app = XCUIApplication()
    var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() { continueAfterFailure = false }

    func launch(_ theme: String = "light", tab: String = "library", level: String = "all", reset: Bool = false, extra: [String] = []) {
        app.launchArguments = ["-uitest", "-AppleLanguages", "(it)", "-AppleLocale", "it_IT", "-theme", theme, "-tab", tab, "-library_level", level, "-columns", pad ? "5" : "3"] + (reset ? ["-reset"] : []) + extra
        app.launch()
        allowPhotos()
    }

    /// Al primo avvio iOS chiede il permesso alle foto: si concede come farebbe una persona.
    private func allowPhotos() {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"), alert = board.alerts.firstMatch
        guard alert.waitForExistence(timeout: 3) else { return }
        print("AVVISO \(alert.label): \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        shot("permesso-foto", wait: 0.3)
        let full = alert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'completo' OR label CONTAINS[c] 'full' OR label CONTAINS[c] 'tutte'")).firstMatch
        if full.exists { full.tap() }
    }

    /// L'albero degli elementi nel registro della compilazione, per capire cosa c'era sullo schermo.
    func dumpTree() {
        for l in app.debugDescription.split(separator: "\n").prefix(110) where !l.contains("foto-") && !l.contains("scorrimento") && l.contains("label:") || l.contains("identifier:") || l.contains("Alert") {
            print("ALBERO " + l.replacingOccurrences(of: #"0x[0-9a-f]+, "#, with: "", options: .regularExpression).prefix(190))
        }
    }

    /// Salva la schermata nella cartella del Mac indicata dal workflow e tra gli allegati della prova.
    func shot(_ name: String, wait: Double = 1.2) {
        Thread.sleep(forTimeInterval: wait)
        let s = XCUIScreen.main.screenshot(), full = (pad ? "ipad-" : "iphone-") + name
        if let d = ProcessInfo.processInfo.environment["SCHERMATE"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: d).appendingPathComponent(full + ".png")) }
        let a = XCTAttachment(screenshot: s)
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    @discardableResult func need(_ e: XCUIElement, _ t: Double = 12, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !e.waitForExistence(timeout: t) { shot("errore-\(name.filter(\.isLetter))"); dumpTree(); XCTFail("manca \(e)", file: file, line: line) }
        return e
    }

    func text(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch }
    func button(_ s: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch }

    /// Le foto della griglia (non le righe degli elenchi).
    var cells: XCUIElementQuery { app.images.matching(NSPredicate(format: "identifier BEGINSWITH 'foto-' AND identifier != 'foto-aperta'")) }

    /// La prima foto che si può toccare.
    func photo() -> XCUIElement {
        need(cells.firstMatch)
        let c = cells.allElementsBoundByIndex.filter(\.isHittable)
        return c[c.count / 2]
    }

    func reveal(_ e: XCUIElement, _ times: Int = 8) { for _ in 0..<times where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) } }
}
