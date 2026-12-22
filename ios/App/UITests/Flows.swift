import XCTest

final class Flows: UICase {
    func test1FirstLaunchReadsLibrary() {
        launch(reset: true)
        need(app.collectionViews["griglia"], 40)
        need(app.cells.firstMatch, 40)
        need(app.segmentedControls.firstMatch)
    }

    func test2ViewerFavoriteAndInfo() {
        launch()
        photo().tap()
        need(app.buttons["Chiudi"])
        app.swipeLeft(); app.swipeRight()
        need(app.buttons["Preferito"]).tap()
        need(app.buttons["Togli dai preferiti"]).tap()
        need(app.buttons["Preferito"]).tap()
        app.buttons["Informazioni"].tap()
        need(text("iPhone 15 Pro"), 20)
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
        app.segmentedControls.buttons["Tutte"].tap()
        need(app.cells.firstMatch)
        Thread.sleep(forTimeInterval: 1)
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(bar.debugDescription.contains(year), "la griglia non è rimasta sul \(year)")
        app.segmentedControls.buttons["Giorni"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(bar.debugDescription.contains(year), "i giorni non sono rimasti sul \(year)")
    }

    func test4PinchChangesColumns() {
        launch()
        let grid = need(app.collectionViews["griglia"])
        need(app.cells.firstMatch)
        let before = photo().frame.width
        grid.pinch(withScale: 0.4, velocity: -2)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(photo().frame.width, before)
        grid.pinch(withScale: 3, velocity: 3)
        Thread.sleep(forTimeInterval: 1)
        photo().tap()
        need(app.buttons["Chiudi"])
    }

    func test5Search() throws {
        try XCTSkipIf(pad)
        launch(tab: "search")
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText("cefalù agosto")
        need(app.cells.firstMatch)
        need(text(" foto"))
        need(app.buttons["Salva come album smart"])
        shot("cerca-risultati")
        f.buttons.firstMatch.tap()
        f.typeText("(aperta")
        need(text("Ricerca non valida"))
    }

    func test6SelectAndCreateAlbum() throws {
        try XCTSkipIf(pad)
        launch()
        need(app.buttons["Seleziona"]).tap()
        let c = app.cells.allElementsBoundByIndex.filter(\.isHittable)
        c[4].tap(); c[5].tap(); c[7].tap()
        shot("selezione")
        need(app.buttons["Altro"]).tap()
        need(app.buttons["Aggiungi a un album…"]).tap()
        need(button("Vacanze")).tap()
        app.terminate()
        launch(tab: "collections")
        need(button("Vacanze")).tap()
        need(app.cells.firstMatch)
        XCTAssertEqual(app.cells.count, 3)
    }

    func test7EditIsNonDestructive() {
        launch()
        photo().tap()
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
        shot("cloud-cartelle")
        button("Archivio").tap()
        need(text("in questa cartella"), 20)
        need(app.buttons["Aggiungi alla fototeca"]).tap()
        need(text("Cartella aggiunta"))
        app.terminate()

        // le foto del cloud entrano nella fototeca, con nomi dei luoghi letti dai primi KB
        launch(tab: "search")
        let f = need(app.searchFields.firstMatch)
        f.tap(); f.typeText("file:dal-cloud")
        need(app.cells.firstMatch, 60)
        Thread.sleep(forTimeInterval: 4)
        app.typeText("\n")
        app.cells.firstMatch.tap()
        need(app.buttons["Chiudi"])
        shot("cloud-foto-aperta", wait: 3)
        app.terminate()

        // copia della libreria Foto sullo stesso cloud
        launch()
        need(app.buttons["menu-principale"]).tap()
        need(app.buttons["Copia su un cloud"]).tap()
        need(button("Scegli…"), 20).tap()
        need(button("WebDAV")).tap()
        need(button("Copie"), 20).tap()
        need(text("Nessuna sottocartella"), 20)
        need(app.buttons["Copia qui"]).tap()
        let start = button("Inizia la copia")
        reveal(start)
        need(start).tap()
        shot("copia-in-corso", wait: 1.5)
        need(text("elementi copiati"), 180)
        shot("copia-finita")
        need(button("Copia le nuove foto")).tap()
        need(text("già copiate"), 60)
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
