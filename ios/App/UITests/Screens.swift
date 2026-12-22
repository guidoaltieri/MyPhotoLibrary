import XCTest

/// Le schermate principali nei tre temi.
final class Screens: UICase {
    func testLight() { tour("light") }
    func testDark() { tour("dark") }
    func testBlack() { tour("black") }

    private func tour(_ t: String) {
        if pad { padTour(t); return }
        launch(t)
        need(app.cells.firstMatch, 30)
        shot("\(t)-01-tutte", wait: 2.5)
        for (n, l) in [("02-giorni", "Giorni"), ("03-mesi", "Mesi"), ("04-anni", "Anni"), ("", "Tutte")] {
            app.segmentedControls.buttons[l].tap()
            if !n.isEmpty { shot("\(t)-\(n)", wait: 2) }
        }
        Thread.sleep(forTimeInterval: 1)
        photo().tap()
        need(app.buttons["Chiudi"])
        shot("\(t)-05-visore", wait: 2)
        app.buttons["Informazioni"].tap()
        need(app.navigationBars["Informazioni"])
        app.navigationBars["Informazioni"].swipeUp()
        shot("\(t)-06-info", wait: 2)
        app.navigationBars["Informazioni"].buttons.firstMatch.tap()
        need(app.buttons["Modifica"]).tap()
        need(app.sliders.firstMatch, 20)
        shot("\(t)-07-editor", wait: 2)
        if t == "dark" {
            app.buttons["Filtri"].tap(); shot("\(t)-07b-filtri")
            app.buttons["Ritaglia"].tap(); shot("\(t)-07c-ritaglia")
        }
        app.buttons["Annulla"].tap()
        need(app.buttons["Chiudi"]).tap()
        app.tabBars.buttons["Per te"].tap()
        let m = need(button("Ricordo: "), 20)
        shot("\(t)-08-per-te", wait: 2)
        m.tap()
        need(app.buttons["Riproduci il ricordo"])
        shot("\(t)-09-ricordo", wait: 2)
        if t == "light" {
            app.buttons["Riproduci il ricordo"].tap()
            shot("\(t)-09b-presentazione", wait: 1.8)
            if !app.buttons["Chiudi"].exists { app.tap() }
            need(app.buttons["Chiudi"]).tap()
        }
        app.tabBars.buttons["Raccolte"].tap()
        need(button("Preferiti"))
        shot("\(t)-10-raccolte", wait: 2)
        button("Luoghi").tap()
        shot("\(t)-11-luoghi", wait: 7)
        app.navigationBars.buttons.firstMatch.tap()
        let s = button("Suggerimenti")
        reveal(s)
        shot("\(t)-12-raccolte-sotto")
        app.tabBars.buttons["Cerca"].tap()
        need(app.searchFields.firstMatch)
        shot("\(t)-13-cerca", wait: 2)
        app.tabBars.buttons["Libreria"].tap()
        need(app.buttons["menu-principale"]).tap()
        need(app.buttons["Impostazioni"]).tap()
        need(app.navigationBars["Impostazioni"])
        shot("\(t)-14-impostazioni")
        need(button("Sorgenti e cloud")).tap()
        shot("\(t)-15-sorgenti")
        need(button("Collega un cloud")).tap()
        shot("\(t)-16-cloud")
        if t == "light" {
            app.terminate()
            launch(t, extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
            app.tabBars.buttons["Raccolte"].tap()
            shot("\(t)-17-testo-grande", wait: 2)
        }
    }

    private func padTour(_ t: String) {
        launch(t)
        need(app.cells.firstMatch, 40)
        shot("\(t)-01-libreria", wait: 3)
        photo().tap()
        need(app.buttons["Chiudi"])
        shot("\(t)-02-visore", wait: 2)
        app.buttons["Chiudi"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("\(t)-03-orizzontale", wait: 3)
        if t == "dark" {
            for (n, l) in [("04-per-te", "Per te"), ("05-luoghi", "Luoghi"), ("06-album", "Tutti gli album"), ("07-cerca", "Cerca")] {
                let b = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch
                if !b.isHittable { app.buttons["ToggleSidebar"].firstMatch.tap() }
                need(b).tap()
                shot("\(t)-\(n)", wait: 4)
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
