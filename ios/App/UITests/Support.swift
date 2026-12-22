import XCTest

/// Base delle prove dell'interfaccia: avvio con impostazioni note e schermate salvate.
class UICase: XCTestCase {
    let app = XCUIApplication()
    var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() { continueAfterFailure = false }

    func launch(_ theme: String = "light", tab: String = "library", level: String = "all", reset: Bool = false, extra: [String] = []) {
        app.launchArguments = ["-uitest", "-AppleLanguages", "(it)", "-AppleLocale", "it_IT", "-prova.theme", theme, "-prova.tab", tab, "-prova.library_level", level, "-prova.columns", pad ? "5" : "3"] + (reset ? ["-reset"] : []) + extra
        app.launch()
        allowPhotos(3)
        // se iOS non ha ancora chiesto il permesso, l'app lo spiega e lo chiede con un pulsante
        let ask = app.buttons["Consenti l'accesso"]
        if ask.waitForExistence(timeout: 2) { shot("primo-avvio"); ask.tap(); allowPhotos(15) }
    }

    /// Al primo avvio iOS chiede il permesso alle foto: si concede come farebbe una persona.
    private func allowPhotos(_ t: Double) {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"), alert = board.alerts.firstMatch
        guard alert.waitForExistence(timeout: t) else { return }
        print("AVVISO \(alert.label): \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        shot("permesso-foto", wait: 0.3)
        let full = alert.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'completo' OR label CONTAINS[c] 'full' OR label CONTAINS[c] 'tutte'")).firstMatch
        if full.exists { full.tap() }
    }

    /// L'albero degli elementi nel registro della compilazione, per capire cosa c'era sullo schermo.
    func dumpTree() {
        let all = app.debugDescription.split(separator: "\n").filter { !$0.contains("foto-") && !$0.contains("scorrimento") && !$0.contains("Dimming") && !$0.contains("Image,") && ($0.contains("label:") || $0.contains("identifier:")) }
        for l in all.count > 110 ? Array(all.prefix(35) + all.suffix(75)) : all {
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

    /// Apre una foto (la griglia può muoversi mentre arrivano altre foto: si riprova).
    func openPhoto() {
        for _ in 0..<3 { photo().tap(); if app.buttons["Chiudi"].waitForExistence(timeout: 6) { return } }
        need(app.buttons["Chiudi"], 1)
    }

    /// iOS propone di salvare la password appena usata: il pannello copre l'app.
    func dismissSavePassword() {
        let p = NSPredicate(format: "label IN {'Non ora', 'Not Now', 'Non adesso', 'Mai per questa app'}")
        for x in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let b = x.buttons.matching(p).firstMatch
            if b.waitForExistence(timeout: 3) { b.tap(); return }
        }
    }

    func reveal(_ e: XCUIElement, _ times: Int = 8) { for _ in 0..<times where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) } }
}
