import XCTest

// Run on a fresh disposable simulator. All note content is created through the
// real editor; no launch argument, fixture flag, fake account or production seed.
final class NotesJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func create(_ app: XCUIApplication, title: String, body: String) {
        let add = app.buttons["new-note"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let titleField = app.textFields["note-title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText(title)
        let bodyField = app.textViews["note-body"]
        XCTAssertTrue(bodyField.exists)
        bodyField.tap()
        bodyField.typeText(body)
        app.buttons["editor-save"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHomeReferenceLayout() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout: 10))
        // A new simulator is required so the empty capture can never imply a
        // user notebook was altered or populated as part of the production UI.
        XCTAssertTrue(app.staticTexts["No notes yet"].exists)
        capture(app, name: "notes-home-empty")
        let quickAccess = app.staticTexts["Quick Access"]
        XCTAssertTrue(quickAccess.exists)
        let emptyQuickTop = quickAccess.frame.minY
        create(app, title: "Ideas & Experiments", body: "A space for raw ideas and early concepts.")
        create(app, title: "Meeting Notes", body: "Key takeaways and action items.")
        create(app, title: "Product Roadmap", body: "Next milestones, priorities and key tasks.")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-")).count == 3)
        XCTAssertTrue(quickAccess.exists)
        XCTAssertEqual(quickAccess.frame.minY, emptyQuickTop, accuracy: 2,
                       "Quick Access must stay registered with the same illustration on a fitting handset")
        capture(app, name: "notes-home-populated")
    }

    func testSearchAndDirtyEditorReturn() throws {
        let app = XCUIApplication()
        app.launch()
        let marker = "filter-" + String(UUID().uuidString.prefix(8))
        create(app, title: "Duplicate title", body: String(marker))
        create(app, title: "Duplicate title", body: "Other distinct note")
        app.buttons["search-notes"].tap()
        let field = app.searchFields.firstMatch
        if !field.isHittable { app.swipeDown() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(marker))
        let matchingRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "list-note-"))
        XCTAssertTrue(matchingRows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(matchingRows.count, 1)
        let identity = matchingRows.firstMatch.identifier
        matchingRows.firstMatch.tap()
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout: 5))
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.buttons[identity].waitForExistence(timeout: 5))
        app.buttons[identity].tap()
        let body = app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.08)).tap()
        body.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: marker.count))
        body.typeText("Edited distinct body")
        app.buttons["editor-cancel"].tap()
        XCTAssertTrue(app.buttons["Keep editing"].waitForExistence(timeout: 5))
        app.buttons["Keep editing"].tap()
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        app.buttons["editor-save"].tap()
        XCTAssertTrue(app.staticTexts["No matching notes."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[identity].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["view-all-notes"].waitForExistence(timeout: 5))
        app.buttons["view-all-notes"].tap()
        XCTAssertTrue(app.buttons[identity].waitForExistence(timeout: 5))
        app.buttons[identity].tap()
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-body"].value as? String, "Edited distinct body")
    }
    func testFoldersReferenceAndPersistence() throws {
        let app = XCUIApplication()
        app.launch()
        func recordHierarchy(_ name:String) {
            let info=XCTAttachment(string:app.debugDescription);info.name=name
            info.lifetime = .keepAlways;add(info)
        }
        let home=app.buttons["new-note"]
        guard home.waitForExistence(timeout:15) else {
            recordHierarchy("failed-to-load-home");capture(app,name:"failed-to-load-home")
            XCTFail("The real Home page did not load");return
        }
        let tab=app.buttons["folders-tab"]
        guard tab.waitForExistence(timeout:10),tab.isHittable else {
            recordHierarchy("missing-home-folders-button");capture(app,name:"missing-home-folders-button")
            XCTFail("Home did not expose a hittable Folders navigation button");return
        }
        tab.tap()
        let heading=app.staticTexts["folder-page-title"]
        XCTAssertTrue(heading.waitForExistence(timeout:10))
        XCTAssertEqual(heading.label,"Folders")
        XCTAssertFalse(home.exists)
        let labels=["Personal","Work","Study","Projects","Ideas","Reading"].map {"Folder "+$0+", 0 notes"}
        let rows=labels.map {app.buttons[$0]}
        for row in rows { XCTAssertTrue(row.exists && row.isHittable) }
        let frames=rows.map { $0.frame }
        capture(app,name:"notes-folders-reference")
        XCTAssertEqual(frames,rows.map { $0.frame })
        XCTAssertFalse(app.staticTexts["Quick Access"].exists)
        recordHierarchy("verified-folders-window")
        let personal=rows[0]
        personal.tap()
        app.buttons["Create note"].tap()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Synthetic folder note")
        app.buttons["editor-save"].tap()
        XCTAssertTrue(app.staticTexts["Synthetic folder note"].waitForExistence(timeout: 10))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Folder Personal, 1 note"].waitForExistence(timeout: 5))
    }

}
