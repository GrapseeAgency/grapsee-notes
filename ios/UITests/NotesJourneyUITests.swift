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
    private func reveal(_ app:XCUIApplication,_ target:XCUIElement) {
        // Swipe inside the actual scroll viewport. A full-screen swipe can
        // start on the keyboard or sticky Save, never scrolling the form.
        for _ in 0..<5 where !target.isHittable {
            let candidates=app.scrollViews.allElementsBoundByIndex.filter{$0.isHittable && $0.frame.height>48}
            let enclosing=candidates.first { scroll in
                !target.identifier.isEmpty &&
                    scroll.descendants(matching:.any).matching(identifier:target.identifier).firstMatch.exists
            }
            guard let scroll=enclosing ?? candidates.first else {break}
            let down=target.frame.midY<scroll.frame.midY
            let from=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.23:0.77))
            let to=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.77:0.23))
            from.press(forDuration:0.03,thenDragTo:to)
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String) {
        let target=element(app,id)
        XCTAssertTrue(target.waitForExistence(timeout:15),"Missing native control "+id)
        reveal(app,target)
        XCTAssertTrue(target.isHittable,"Unreachable native control "+id)
        target.tap()
    }
    private func type(_ app:XCUIApplication,_ id:String,_ value:String) {
        let target=element(app,id)
        XCTAssertTrue(target.waitForExistence(timeout:10))
        reveal(app,target)
        XCTAssertTrue(target.isHittable)
        target.tap();target.typeText(value)
    }
    private func tapRow(_ app:XCUIApplication,_ value:String) {
        let row=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",value)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:10),"Missing row called "+value)
        reveal(app,row)
        XCTAssertTrue(row.isHittable);row.tap()
    }
    private func expandedCapture(_ app:XCUIApplication,_ route:String,_ terms:[String],prefix:String="notes-expanded") {
        let heading=element(app,"expanded-"+route)
        XCTAssertTrue(heading.waitForExistence(timeout:15))
        XCTAssertTrue(heading.isHittable)
        let frame=heading.frame
        // Compare stable template geometry on the actual iPhone; dynamic note
        // content and system status chrome are never fabricated to match art.
        let width=app.frame.width
        XCTAssertGreaterThan(width,0)
        XCTAssertLessThanOrEqual(frame.maxX,app.frame.maxX+1)
        XCTAssertLessThan((frame.minY-app.frame.minY)/width*934,290)
        if route=="create-folder" {
            let save=element(app,"save-folder")
            XCTAssertTrue(save.waitForExistence(timeout:10))
            XCTAssertTrue(save.isHittable,"Save Folder must be directly reachable before scrolling")
            XCTAssertLessThanOrEqual(save.frame.maxY,app.frame.maxY-5)
        } else {
            for id in ["tab-notes","tab-folders","tab-tags","tab-more"] {
                XCTAssertTrue(element(app,id).isHittable,"Unreachable rail control "+id)
            }
        }
        if route=="search" {
            for id in ["all","notes","folders","tags","collections"] {
                XCTAssertTrue(element(app,"search-filter-"+id).isHittable,"Clipped search filter "+id)
            }
        }
        let description=app.debugDescription
        for term in terms {XCTAssertTrue(description.localizedCaseInsensitiveContains(term),"Missing "+term+" on "+route)}
        let info=XCTAttachment(string:"route="+route+"\n"+description)
        info.name=prefix+"-"+route+"-hierarchy";info.lifetime = .keepAlways;add(info)
        capture(app,name:prefix+"-"+route)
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
    private func fillNewEditor(_ app:XCUIApplication,_ title:String,_ body:String) {
        let titleField=app.textFields["note-title"]
        XCTAssertTrue(titleField.waitForExistence(timeout:15))
        titleField.tap();titleField.typeText(title)
        let text=app.textViews["note-body"]
        XCTAssertTrue(text.waitForExistence(timeout:10))
        text.tap();text.typeText(body)
        tap(app,"editor-save")
    }
    func testSixExpandedReferenceRoutes() throws {
        let app=XCUIApplication();app.launch()
        let title="Translation Engine Research"
        let rich=[
            "## Overview","A detailed study of rule-based translation approaches, open resources and evaluation methods.",
            "## Key Focus","- Analyse existing rule-based and hybrid translation systems.",
            "- Curate high-quality bilingual resources and dictionaries.","- Design an efficient, offline-first translation pipeline.",
            "- Define evaluation metrics and test sets for accuracy and coverage.",
            "## Current Progress","- [x] Resource collection and initial cleaning.","- [x] Bilingual dictionary integration.",
            "- [ ] Translation pipeline refinement.","- [ ] Evaluation on representative test sets.",
            "> Next: run a controlled evaluation and compare results."
        ].joined(separator:"\n")
        create(app,title:title,body:rich)
        create(app,title:"Translation Resources",body:"Collected bilingual dictionaries and reference material.")
        create(app,title:"Translation Evaluation",body:"Draft evaluation plan and test notes.")
        tap(app,"folders-tab")
        XCTAssertTrue(app.buttons["Create folder"].waitForExistence(timeout:10))
        app.buttons["Create folder"].tap()
        expandedCapture(app,"create-folder",["Create Folder","Folder Name","Folder Colour"])
        type(app,"create-folder-name","Archive research")
        tap(app,"folder-color-3")
        let keyboardGone=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[keyboardGone],timeout:5),.completed,"Folder selection must dismiss the name keyboard")
        tap(app,"folder-icon-2");tap(app,"folder-cover-1")
        type(app,"create-folder-description","A real research folder")
        tap(app,"save-folder")
        XCTAssertTrue(app.buttons["Folder Archive research, 0 notes"].waitForExistence(timeout:10))
        app.buttons["Notes"].tap()
        tap(app,"search-notes");type(app,"search-input","Translation");tap(app,"search-submit")
        tap(app,"search-filter-folders")
        XCTAssertTrue(app.staticTexts["No matching results."].waitForExistence(timeout:10))
        tap(app,"search-filter-notes")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch.exists)
        tap(app,"search-filter-all")
        expandedCapture(app,"search",["Search","Results",title])
        tapRow(app,title)
        tap(app,"detail-favorite");tap(app,"detail-more");tap(app,"detail-pin")
        expandedCapture(app,"detail",[title,"Attachments"])
        tap(app,"detail-check-10")
        XCTAssertEqual(element(app,"detail-check-10").label,"Mark incomplete")
        tap(app,"detail-check-10")
        XCTAssertEqual(element(app,"detail-check-10").label,"Mark complete")
        tap(app,"tab-tags")
        for (index,name) in ["Work","Study","Project","Idea","Research","Meeting","Personal"].enumerated() {
            tap(app,"add-tag");type(app,"tag-name",name);tap(app,"tag-color-"+String(index));tap(app,"save-tag")
        }
        expandedCapture(app,"tags",["Tags & Smart Collections","Research","Today","Favorites"])
        tap(app,"tab-notes");tap(app,"search-notes")
        let search=element(app,"search-input")
        XCTAssertTrue(search.waitForExistence(timeout:10))
        search.tap()
        let existing=search.value as? String ?? ""
        if existing != "Search your notes…" {search.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:existing.count))}
        search.typeText("Translation");tap(app,"search-submit")
        tapRow(app,title)
        tap(app,"detail-tags");tap(app,"note-tag-Research");tap(app,"note-tag-Study");tap(app,"save-note-tags")
        tap(app,"tab-tags");tap(app,"add-collection");type(app,"collection-name","Research Desk")
        tap(app,"collection-tag-Research");tap(app,"collection-tag-Study")
        tap(app,"collection-rules");tap(app,"save-collection")
        tapRow(app,"Research Desk")
        expandedCapture(app,"collection",["Research Desk","Notes in this Collection",title])
        tap(app,"collection-grid");tap(app,"collection-grid")
        tap(app,"collection-add-note")
        fillNewEditor(app,"Collection memo","A saved note created inside its collection.")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "Collection memo")).firstMatch.waitForExistence(timeout:15))
        tap(app,"tab-tags");tap(app,"collection-favorites")
        expandedCapture(app,"favorites",["Pinned & Favorite Notes",title])
        tap(app,"favorites-filter-favorites")
        tap(app,"favorite-add")
        fillNewEditor(app,"Favorite memo","A real note made in Favorites.")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "Favorite memo")).firstMatch.waitForExistence(timeout:15))
        tap(app,"tab-tags");tap(app,"manage-tags");tap(app,"tag-edit-Study")
        let name=element(app,"tag-name")
        XCTAssertTrue(name.waitForExistence(timeout:10))
        name.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.5)).tap()
        name.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:5)+"Study plan")
        tap(app,"save-tag")
        tap(app,"manage-tags");tap(app,"tag-delete-Study plan")
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout:10))
        app.buttons["Delete"].tap()
    }
    private func entryHome(_ app:XCUIApplication) {
        app.launch()
        if !app.buttons["new-note"].waitForExistence(timeout:10) {
            tap(app,"tab-notes")
            XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        }
    }
    func testEntry01Search() {
        let app=XCUIApplication();entryHome(app)
        create(app,title:"Reference search entry",body:"A real searchable note.")
        tap(app,"search-notes");type(app,"search-input","Reference search");tap(app,"search-submit")
        expandedCapture(app,"search",["Search","Results","Reference search entry"],prefix:"notes-entry")
        let field=element(app,"search-input")
        field.tap()
        let previous=field.value as? String ?? ""
        field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:previous.count))
        field.typeText("Personal");tap(app,"search-submit")
        tap(app,"search-filter-folders");tap(app,"search-folder-personal")
        XCTAssertTrue(app.staticTexts["Personal"].waitForExistence(timeout:10))
        app.buttons["Back"].tap()
        XCTAssertTrue(element(app,"expanded-search").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"search-input").value as? String,"Personal")
    }
    func testEntry02Tags() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"tags-tab")
        tap(app,"add-tag");type(app,"tag-name","Entry Research");tap(app,"save-tag")
        expandedCapture(app,"tags",["Tags & Smart Collections","Today","Favorites"],prefix:"notes-entry")
    }
    func testEntry03Collection() {
        let app=XCUIApplication();entryHome(app)
        create(app,title:"Reference collection entry",body:"A real updated note included in Today.")
        tap(app,"tags-tab");tap(app,"collection-today")
        expandedCapture(app,"collection",["Today","Matching Rules","Notes in this Collection"],prefix:"notes-entry")
    }
    func testEntry04Favorites() {
        let app=XCUIApplication();entryHome(app)
        create(app,title:"Reference favorite entry",body:"Actual favorite content.")
        tapRow(app,"Reference favorite entry")
        tap(app,"detail-favorite");tap(app,"detail-more");tap(app,"detail-pin")
        tap(app,"tab-more");tap(app,"more-favorites")
        expandedCapture(app,"favorites",["Pinned & Favorite Notes","Reference favorite entry"],prefix:"notes-entry")
    }
    func testEntry05Detail() {
        let app=XCUIApplication();entryHome(app)
        create(app,title:"Reference detail entry",body:"## Overview\nReal note text.\n## Current Progress\n- [x] First step\n- [ ] Next step\n> Review these results.")
        tapRow(app,"Reference detail entry")
        expandedCapture(app,"detail",["Reference detail entry","Attachments","Current Progress"],prefix:"notes-entry")
    }
    func testEntry06CreateFolder() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"folders-tab")
        XCTAssertTrue(app.buttons["Create folder"].waitForExistence(timeout:10))
        app.buttons["Create folder"].tap()
        expandedCapture(app,"create-folder",["Create Folder","Folder Name","Cover Artwork"],prefix:"notes-entry")
    }
    func testEntry07More() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"more-tab")
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["tab-more"].isSelected)
        tap(app,"tab-more")
        expandedCapture(app,"more",["More","Pinned & Favorite"],prefix:"notes-entry")
        tap(app,"more-favorites")
        XCTAssertTrue(element(app,"expanded-favorites").waitForExistence(timeout:10))
        tap(app,"expanded-back")
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        tap(app,"more-search")
        XCTAssertTrue(element(app,"expanded-search").waitForExistence(timeout:10))
        tap(app,"expanded-back")
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        tap(app,"more-new-note")
        fillNewEditor(app,"More route note","The real editor must return to More.")
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        tap(app,"tab-notes")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tap(app,"home-checklist")
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout:10))
        XCTAssertTrue((app.textViews["note-body"].value as? String ?? "").contains("- [ ]"))
        tap(app,"editor-cancel")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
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
