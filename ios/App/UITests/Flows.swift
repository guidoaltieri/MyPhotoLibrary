import XCTest

final class Flows: UICase {
    func test1FirstLaunchReadsLibrary() {
        launch(reset: true)
        need(app.collectionViews["griglia"], 40)
        need(cells.firstMatch, 40)
        need(app.segmentedControls.firstMatch)
    }

    func test2ViewerFavoriteAndInfo() {
        launch()
        openPhoto()
        app.swipeLeft(); app.swipeRight()
        need(app.buttons["Preferito"]).tap()
        need(app.buttons["Togli dai preferiti"]).tap()
        need(app.buttons["Preferito"]).tap()
        app.buttons["Informazioni"].tap()
        need(app.navigationBars["Informazioni"])
        reveal(text("iPhone"), 3)
        need(text("iPhone"), 45)
        shot("informazioni")
        need(app.navigationBars["Informazioni"].buttons.firstMatch).tap()
        need(app.buttons["Chiudi"]).tap()
        need(app.collectionViews["griglia"])
    }

    func test3LevelsKeepThePeriod() throws {
        try XCTSkipIf(pad)
        launch(level: "years")
        let year = String(Calendar.current.component(.year, from: Date()) - 2)
        let card = button("\(year), ")
        for _ in 0..<6 where !(card.exists && card.isHittable) { app.swipeDown(velocity: .slow) }
        need(card).tap()
        // si aprono i mesi di quell'anno
        need(app.navigationBars.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", year)).firstMatch)
        Thread.sleep(forTimeInterval: 1)
        app.segmentedControls.buttons["Tutte"].tap()
        need(cells.firstMatch)
        Thread.sleep(forTimeInterval: 1)
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(bar.debugDescription.contains(year), "la griglia non è rimasta sul \(year)")
        app.segmentedControls.buttons["Giorni"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(bar.debugDescription.contains(year), "i giorni non sono rimasti sul \(year)")
    }

    func test4PinchChangesColumns() {
        launch()
        need(cells.firstMatch)
        let before = photo().frame.width
        photo().pinch(withScale: 0.4, velocity: -2)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(photo().frame.width, before)
        photo().pinch(withScale: 3, velocity: 3)
        Thread.sleep(forTimeInterval: 1)
        openPhoto()
    }

    func test5Search() throws {
        try XCTSkipIf(pad)
        launch(tab: "search")
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText("cefalù agosto")
        need(cells.firstMatch)
        need(text(" foto"))
        need(app.buttons["Salva come album smart"])
        shot("cerca-risultati")
        f.buttons.firstMatch.tap()
        f.typeText("iso:tanto")
        need(text("Ricerca non valida"))
        // i dati di scatto si leggono dai file, un po' alla volta
        f.buttons.firstMatch.tap()
        f.typeText("camera:15")
        need(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[67][0-9] foto.*'")).firstMatch, 60)
    }

    func test6SelectAndCreateAlbum() throws {
        try XCTSkipIf(pad)
        launch()
        need(app.buttons["Seleziona"]).tap()
        let c = cells.allElementsBoundByIndex.filter(\.isHittable)
        c[4].tap(); c[5].tap(); c[7].tap()
        shot("selezione")
        need(app.buttons["Altro"]).tap()
        need(app.buttons["Aggiungi a un album…"]).tap()
        need(button("Vacanze")).tap()
        app.terminate()
        launch(tab: "collections")
        need(button("Vacanze")).tap()
        need(cells.firstMatch)
        XCTAssertEqual(cells.count, 3)
    }

    func test7EditIsNonDestructive() {
        launch()
        openPhoto()
        need(app.buttons["Modifica"]).tap()
        let s = need(app.sliders["Esposizione"], 20)
        need(app.buttons["Migliora"]).tap()
        s.adjust(toNormalizedSliderPosition: 0.8)
        app.buttons["Filtri"].tap()
        need(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Filtro '")).element(boundBy: 2)).tap()
        app.buttons["Ritaglia"].tap()
        need(app.buttons["Ruota di 90 gradi"]).tap()
        app.buttons["Fine"].tap()
        need(app.buttons["Altro"]).tap()
        need(app.buttons["Torna all'originale"]).tap()
        need(app.buttons["Altro"]).tap()
        need(app.buttons["Presentazione"])
        XCTAssertFalse(app.buttons["Torna all'originale"].exists)
    }

    // MARK: cloud (servono i server avviati da scripts/test_servers.sh)

    private var servers: Bool { ProcessInfo.processInfo.environment["SERVER"] != nil }

    private func openSources() {
        need(app.buttons["menu-principale"]).tap()
        need(app.buttons["Sorgenti e cloud"]).tap()
        need(app.navigationBars["Sorgenti"])
    }

    private func pickProvider(_ name: String) {
        need(button("Collega un cloud")).tap()
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText(name)
        need(button(name)).tap()
    }

    private func type(_ key: String, _ value: String) {
        let f = app.descendants(matching: .any)["campo-\(key)"].firstMatch
        need(f); f.tap(); f.typeText(value)
    }

    func test8WebDAVSourceAndCopy() throws {
        try XCTSkipIf(!servers || pad)
        launch()
        openSources()
        pickProvider("WebDAV")
        type("url", "http://127.0.0.1:18080"); type("user", "prova"); type("pass", "sbagliata")
        app.swipeUp()
        need(app.buttons["Collega"]).tap()
        need(app.staticTexts["errore-cloud"], 30)
        shot("cloud-password-sbagliata")
        type("pass", String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "segreta")
        need(app.buttons["Collega"]).tap()
        need(button("Archivio"), 30)
        dismissSavePassword()
        shot("cloud-cartelle")
        if !button("Archivio").isHittable { dumpTree() }
        button("Archivio").tap()
        need(text("in questa cartella"), 20)
        need(app.buttons["Aggiungi alla fototeca"]).tap()
        need(text("Cartella aggiunta"))
        app.terminate()

        // le foto del cloud entrano nella fototeca, con nomi dei luoghi letti dai primi KB
        launch(tab: "search")
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText("file:dal-cloud")
        need(cells.firstMatch, 60)
        Thread.sleep(forTimeInterval: 4)
        app.typeText("\n")
        cells.firstMatch.tap()
        need(app.buttons["Chiudi"])
        shot("cloud-foto-aperta", wait: 3)
        app.terminate()

        // copia della libreria Foto sullo stesso cloud
        launch()
        need(app.buttons["menu-principale"]).tap()
        need(app.buttons["Copia su un cloud"]).tap()
        need(button("Scegli su WebDAV"), 20).tap()
        need(button("Copie"), 20).tap()
        need(text("Nessuna sottocartella"), 20)
        need(app.buttons["Copia qui"]).tap()
        let start = button("Inizia la copia")
        reveal(start)
        need(start).tap()
        shot("copia-in-corso", wait: 1.5)
        need(text("elementi copiati"), 180)
        shot("copia-finita")
        reveal(button("Copia le nuove foto"))
        need(button("Copia le nuove foto")).tap()
        need(text("Tutte le foto sono già copiate"), 60)
    }

    /// Archivio di Takeout sul cloud → cartella dello stesso cloud (il cloud è quello collegato da test8WebDAV…).
    func test8xGooglePhotos() throws {
        try XCTSkipIf(!servers || pad)
        launch()
        need(app.buttons["menu-principale"]).tap()
        need(app.buttons["Google Foto"]).tap()
        need(app.buttons["Apri Google Takeout"])
        let from = button("Archivi su WebDAV")
        reveal(from); need(from).tap()
        need(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Takeout'")).firstMatch, 20).tap()
        need(text("1 archivio .zip qui"), 20)
        need(app.buttons["Usa questa cartella"]).tap()
        let to = button("Destinazione su WebDAV")
        reveal(to); need(to).tap()
        need(button("Da Google"), 20).tap()
        need(text("Nessuna sottocartella"), 20)
        need(app.buttons["Copia qui"]).tap()
        reveal(app.staticTexts["stato-google"])
        need(text("Copiate 7 foto"), 90)
        shot("google-foto")
        reveal(app.buttons["Controlla ora"])
        app.buttons["Controlla ora"].tap()
        need(text("Nessuna foto nuova negli archivi"), 60)
        app.terminate()
        launch(tab: "search")
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText("didascalia:parco luogo:parigi")
        need(cells.firstMatch, 30)
        XCTAssertEqual(cells.count, 1)
        XCTAssertTrue(cells.firstMatch.label.contains("preferita"), cells.firstMatch.label)
    }

    func test9OAuthRoundTrip() throws {
        try XCTSkipIf(!servers || pad)
        launch(extra: ["-fakeOAuth", "http://127.0.0.1:18081"])
        openSources()
        pickProvider("Yandex")
        need(app.buttons["Accedi"]).tap()
        let ok = need(app.webViews.links["Consenti"], 40)
        shot("accesso-finto")
        ok.tap()
        need(app.buttons["Aggiungi alla fototeca"], 40)
        shot("accesso-riuscito")
    }

    /// La vera pagina di accesso di Google si apre dentro l'app (senza accedere).
    func test9RealSignInPage() throws {
        try XCTSkipIf(!servers || pad)
        launch()
        openSources()
        pickProvider("Google Drive")
        need(app.buttons["Accedi"]).tap()
        need(app.webViews.firstMatch, 40)
        shot("accesso-google", wait: 9)
    }
}
