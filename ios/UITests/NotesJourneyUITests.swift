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

    private func element(_ app:XCUIApplication,_ id:String)->XCUIElement {
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func tap(_ app:XCUIApplication,_ id:String) {
        let target=element(app,id)
        XCTAssertTrue(target.waitForExistence(timeout:15),"Missing native control "+id)
        for _ in 0..<3 where !target.isHittable {app.swipeUp()}
        XCTAssertTrue(target.isHittable,"Unreachable native control "+id)
        target.tap()
    }
    private func type(_ app:XCUIApplication,_ id:String,_ value:String) {
        let target=element(app,id)
        XCTAssertTrue(target.waitForExistence(timeout:10))
        for _ in 0..<3 where !target.isHittable {app.swipeUp()}
        target.tap();target.typeText(value)
    }
    private func tapRow(_ app:XCUIApplication,_ value:String) {
        let row=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",value)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:10),"Missing row called "+value)
        for _ in 0..<3 where !row.isHittable {app.swipeUp()}
        XCTAssertTrue(row.isHittable);row.tap()
    }
    private func expandedCapture(_ app:XCUIApplication,_ route:String,_ terms:[String]) {
        let heading=element(app,"expanded-"+route)
        XCTAssertTrue(heading.waitForExistence(timeout:15))
        XCTAssertTrue(heading.isHittable)
        let frame=heading.frame
        let description=app.debugDescription
        for term in terms {XCTAssertTrue(description.localizedCaseInsensitiveContains(term),"Missing "+term+" on "+route)}
        let info=XCTAttachment(string:"route="+route+"\n"+description)
        info.name="notes-expanded-"+route+"-hierarchy";info.lifetime = .keepAlways;add(info)
        capture(app,name:"notes-expanded-"+route)
        XCTAssertEqual(frame,heading.frame)
    }
    func testSearchAndDirtyEditorReturn() throws {
        let app=XCUIApplication();app.launch()
        let marker="filter-"+String(UUID().uuidString.prefix(8))
        create(app,title:"Duplicate title",body:marker)
        create(app,title:"Duplicate title",body:"Other distinct note")
        tap(app,"search-notes")
        type(app,"search-input",marker)
        tap(app,"search-submit")
        let matching=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "expanded-note-"))
        XCTAssertTrue(matching.firstMatch.waitForExistence(timeout:10))
        XCTAssertEqual(matching.count,1)
        let identity=matching.firstMatch.identifier
        tap(app,identity);tap(app,"detail-edit")
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout:10))
        tap(app,"editor-cancel")
        tap(app,"expanded-back")
        tap(app,identity);tap(app,"detail-edit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10))
        body.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.08)).tap()
        body.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:marker.count))
        body.typeText("Edited distinct body")
        tap(app,"editor-cancel")
        XCTAssertTrue(app.buttons["Keep editing"].waitForExistence(timeout:10))
        app.buttons["Keep editing"].tap()
        XCTAssertTrue(body.waitForExistence(timeout:5))
        tap(app,"editor-save");tap(app,"expanded-back")
        XCTAssertTrue(app.staticTexts["No matching results."].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons[identity].exists)
        app.terminate();app.launch()
        tap(app,"view-all-notes")
        let field=element(app,"search-input")
        XCTAssertTrue(field.waitForExistence(timeout:10))
        field.tap()
        let current=field.value as? String ?? ""
        if current != "Search your notes…" {field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:current.count))}
        field.typeText("Edited distinct body");tap(app,"search-submit")
        tap(app,identity);tap(app,"detail-edit")
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout:10))
        XCTAssertEqual(app.textViews["note-body"].value as? String,"Edited distinct body")
    }
    func testSixExpandedReferenceRoutes() throws {
        let app=XCUIApplication();app.launch()
        let title="Translation Engine Research"
        create(app,title:title,body:"## Overview\nA test note about translation.\n## Key Focus\n- Inspect resources\n## Current Progress\n- [x] Prepare sample\n- [ ] Verify output\n> Next: review the results.")
        create(app,title:"Reading List",body:"Books to read this year")
        tap(app,"folders-tab")
        XCTAssertTrue(app.buttons["Create folder"].waitForExistence(timeout:10))
        app.buttons["Create folder"].tap()
        expandedCapture(app,"create-folder",["Create Folder","Folder Name","Folder Colour"])
        type(app,"create-folder-name","Archive research")
        tap(app,"save-folder")
        XCTAssertTrue(app.buttons["Folder Archive research, 0 notes"].waitForExistence(timeout:10))
        app.buttons["Notes"].tap()
        tap(app,"search-notes");type(app,"search-input","Translation");tap(app,"search-submit")
        expandedCapture(app,"search",["Search","Results",title])
        tapRow(app,title)
        tap(app,"detail-favorite");tap(app,"detail-pin")
        expandedCapture(app,"detail",[title,"Attachments"])
        tap(app,"tab-tags");tap(app,"add-tag");type(app,"tag-name","Research");tap(app,"save-tag")
        expandedCapture(app,"tags",["Tags & Smart Collections","Research","Today","Favorites"])
        tap(app,"tab-notes");tap(app,"search-notes")
        let search=element(app,"search-input")
        XCTAssertTrue(search.waitForExistence(timeout:10))
        search.tap()
        let existing=search.value as? String ?? ""
        if existing != "Search your notes…" {search.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:existing.count))}
        search.typeText("Translation");tap(app,"search-submit")
        tapRow(app,title)
        tap(app,"detail-tags");tap(app,"note-tag-Research");tap(app,"save-note-tags")
        tap(app,"tab-tags");tap(app,"add-collection");type(app,"collection-name","Research Desk")
        tap(app,"collection-tag-Research");tap(app,"save-collection")
        tapRow(app,"Research Desk")
        expandedCapture(app,"collection",["Research Desk","Notes in this Collection",title])
        tap(app,"tab-tags");tap(app,"collection-favorites")
        expandedCapture(app,"favorites",["Pinned & Favorite Notes",title])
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
