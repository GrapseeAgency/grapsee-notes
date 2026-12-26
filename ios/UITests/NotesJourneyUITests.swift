import XCTest
import UIKit

// Run on a fresh disposable simulator. All note content is created through the
// real editor; no launch argument, fixture flag, fake account or production seed.
final class NotesJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func create(_ app: XCUIApplication, title: String, body: String, art: Int? = nil) {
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
        if let art = art {chooseArt(app,art)}
        tap(app,"editor-save")
        XCTAssertTrue(add.waitForExistence(timeout: 5))
    }

    private func chooseArt(_ app: XCUIApplication,_ art:Int) {
        tap(app,"editor-more");tapRow(app,"Note artwork")
        let target=element(app,"editor-artwork-"+String(art))
        for _ in 0..<4 where !target.exists {
            let scrolls=app.scrollViews.allElementsBoundByIndex.filter{$0.isHittable}
            guard let scroll=scrolls.max(by:{$0.frame.height<$1.frame.height}) else{break}
            scroll.swipeUp()
        }
        tap(app,"editor-artwork-"+String(art))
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
        let heading=element(app,(route=="editor"||route=="checklist") ? "note-title" : "expanded-"+route)
        XCTAssertTrue(heading.waitForExistence(timeout:15))
        // Save genuine screenshot and hierarchy before layout assertions, so
        // a failed geometry check still has an inspectable device frame.
        let description=app.debugDescription
        let info=XCTAttachment(string:"route="+route+"\n"+description)
        info.name=prefix+"-"+route+"-hierarchy";info.lifetime = .keepAlways;add(info)
        capture(app,name:prefix+"-"+route)
        XCTAssertTrue(heading.isHittable)
        let frame=heading.frame
        // Compare stable template geometry on the actual iPhone; dynamic note
        // content and system status chrome are never fabricated to match art.
        let width=app.frame.width
        XCTAssertGreaterThan(width,0)
        XCTAssertLessThanOrEqual(frame.maxX,app.frame.maxX+1)
        XCTAssertLessThan((frame.minY-app.frame.minY)/width*934,(route=="editor"||route=="checklist") ? 340:290)
        let left=(frame.minX-app.frame.minX)/width*934
        if route=="editor"||route=="checklist" {
            XCTAssertTrue((30.0...150.0).contains(Double(left)))
            XCTAssertTrue(element(app,"editor-save").isHittable)
            XCTAssertTrue(element(app,"editor-commands").isHittable)
            XCTAssertFalse(element(app,"bold").exists,"Formatting must not occupy permanent writing space")
            if route=="editor" {
                XCTAssertTrue(element(app,"editor-save-draft").isHittable)
                XCTAssertFalse(element(app,"editor-attach").exists,"Media must be contextual")
            } else {XCTAssertTrue(element(app,"checklist-add").isHittable)}
            for term in terms {XCTAssertTrue(description.localizedCaseInsensitiveContains(term),"Missing "+term+" on "+route)}
            return
        }
        let expected:ClosedRange<CGFloat>
        switch route {
        case "create-folder": expected=115...180
        case "search": expected=68...128
        case "tags": expected=40...110
        case "collection": expected=115...190
        case "favorites": expected=85...155
        case "detail": expected=30...100
        default: expected=35...145
        }
        XCTAssertTrue(expected.contains(left),"Heading indent differs from reference: "+String(Double(left)))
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
        for term in terms {XCTAssertTrue(description.localizedCaseInsensitiveContains(term),"Missing "+term+" on "+route)}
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
    private func fillNewEditor(_ app:XCUIApplication,_ title:String,_ body:String,art:Int?=nil) {
        let titleField=app.textFields["note-title"]
        XCTAssertTrue(titleField.waitForExistence(timeout:15))
        titleField.tap();titleField.typeText(title)
        let text=app.textViews["note-body"]
        XCTAssertTrue(text.waitForExistence(timeout:10))
        text.tap();text.typeText(body)
        if let art=art{chooseArt(app,art)}
        tap(app,"editor-save")
    }
    func testSixExpandedReferenceRoutes() throws {
        let app=XCUIApplication();app.launch()
        let title="Translation Engine Research"
        createRichResearch(app,title:title)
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
        checkResearchDetail(app)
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
        tap(app,"collection-grid")
        XCTAssertTrue(element(app,"collection-grid").isSelected)
        tap(app,"collection-list")
        XCTAssertTrue(element(app,"collection-list").isSelected)
        tap(app,"collection-filter");type(app,"collection-filter-input","nonmatching")
        XCTAssertTrue(app.staticTexts["No notes match this collection yet."].waitForExistence(timeout:10))
        tap(app,"collection-filter")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch.waitForExistence(timeout:10))
        tap(app,"collection-sort");tapRow(app,"Title")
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
        create(app,title:"Ideas & Experiments",body:"A space for raw ideas and early concepts.",art:8)
        create(app,title:"Meeting Notes",body:"Key takeaways and action items.",art:1)
        create(app,title:"Product Roadmap",body:"Next milestones, priorities and key tasks.",art:0)
        tap(app,"search-notes")
        let field=element(app,"search-input")
        XCTAssertTrue(field.waitForExistence(timeout:10))
        // Four genuine searches populate the reference history row.
        for term in ["project","ideas","meeting","roadmap"] {
            field.tap()
            let current=field.value as? String ?? ""
            if current != "Search your notes…" && !current.isEmpty {
                field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:current.count))
            }
            field.typeText(term);tap(app,"search-submit")
        }
        field.tap();field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:7))
        tap(app,"search-submit")
        expandedCapture(app,"search",["Search","Results (3)","roadmap","meeting","ideas","project","Product Roadmap","Meeting Notes","Ideas & Experiments"],prefix:"notes-entry")
        field.tap();field.typeText("Personal");tap(app,"search-submit")
        tap(app,"search-filter-folders");tap(app,"search-folder-personal")
        XCTAssertTrue(app.staticTexts["Personal"].waitForExistence(timeout:10))
        app.buttons["Back"].tap()
        XCTAssertTrue(element(app,"expanded-search").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"search-input").value as? String,"Personal")
        XCTAssertTrue(element(app,"search-filter-folders").isSelected)
        tap(app,"search-clear-history")
        XCTAssertEqual(element(app,"search-input").value as? String,"Personal")
    }
    func testEntry02Tags() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"tags-tab")
        for (index,name) in ["Work","Study","Project","Idea","Research","Meeting","Personal"].enumerated() {
            tap(app,"add-tag");type(app,"tag-name",name);tap(app,"tag-color-"+String(index));tap(app,"save-tag")
        }
        expandedCapture(app,"tags",["Tags & Smart Collections","Research","Personal","Today","Favorites"],prefix:"notes-entry")
    }
    func testEntry03Collection() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"tags-tab")
        for name in ["Research","Reference"] {
            tap(app,"add-tag");type(app,"tag-name",name);tap(app,"save-tag")
        }
        tap(app,"add-collection");type(app,"collection-name","Research Desk")
        type(app,"collection-description","A focused collection for your research notes, references and materials.")
        tap(app,"collection-tag-Research");tap(app,"collection-tag-Reference");tap(app,"save-collection")
        tapRow(app,"Research Desk")
        for (name,body,art) in [
            ("Evaluation Plan","Metrics, test sets and comparison results.",3),
            ("Dataset & Sources","Curated list of datasets, dictionaries and open resources.",2),
            ("Bengali Morphology Notes","Morphological patterns, inflections and examples.",1),
            ("Translation Engine Research","Notes on rule-based approaches, resources and evaluation methods.",0)
        ] {
            tap(app,"collection-add-note");fillNewEditor(app,name,body,art:art)
            XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",name)).firstMatch.waitForExistence(timeout:15))
        }
        expandedCapture(app,"collection",["Research Desk","Matching Rules","Notes in this Collection","Translation Engine Research","Bengali Morphology Notes","Dataset & Sources","Evaluation Plan"],prefix:"notes-entry")
    }
    func testEntry04Favorites() {
        let app=XCUIApplication();entryHome(app)
        let marks:[(String,String,Bool)]=[
            ("Ideas & Experiments","A space for raw ideas and early concepts.",false),
            ("Reading List","Books I want to read this year.",false),
            ("Travel Ideas","Places to visit, routes and things to experience.",false),
            ("Learning Plan","Study goals, practice schedule and progress notes.",true),
            ("Research References","Collected sources, papers and key readings.",true),
            ("Product Roadmap","Next milestones, priorities and key tasks.",true)]
        let fixtureArt=[9,6,5,4,2,0]
        for (index,mark) in marks.enumerated() {
            let (name,body,pin)=mark
            create(app,title:name,body:body,art:fixtureArt[index]);tapRow(app,name)
            if pin {tap(app,"detail-more");tap(app,"detail-pin")} else {tap(app,"detail-favorite")}
            tap(app,"tab-notes")
        }
        tap(app,"more-tab");tap(app,"more-favorites")
        expandedCapture(app,"favorites",["Pinned & Favorite Notes","Pinned Notes","Favorite Notes","Product Roadmap","Research References","Learning Plan","Travel Ideas","Reading List","Ideas & Experiments"],prefix:"notes-entry")
        tap(app,"favorites-filter-pinned")
        XCTAssertTrue(element(app,"favorites-filter-pinned").isSelected)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Product Roadmap")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Travel Ideas")).firstMatch.exists)
        tap(app,"favorites-filter-favorites")
        XCTAssertTrue(element(app,"favorites-filter-favorites").isSelected)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Product Roadmap")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Travel Ideas")).firstMatch.exists)
        tap(app,"favorites-filter-all")
        XCTAssertTrue(element(app,"favorites-filter-all").isSelected)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Product Roadmap")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Travel Ideas")).firstMatch.exists)
    }
    func testEntry05Detail() {
        let app=XCUIApplication();entryHome(app)
        let title="Translation Engine Research"
        tap(app,"tags-tab")
        for name in ["Research","Translation"] {
            tap(app,"add-tag");type(app,"tag-name",name);tap(app,"save-tag")
        }
        tap(app,"tab-notes")
        createRichResearch(app,title:title)
        tapRow(app,title)
        tap(app,"detail-tags");tap(app,"note-tag-Research");tap(app,"note-tag-Translation");tap(app,"save-note-tags")
        tap(app,"detail-favorite")
        expandedCapture(app,"detail",[title,"Research","Translation","Overview","Key Focus","Current Progress"],prefix:"notes-entry")
        checkResearchDetail(app)
        // Native document picker must actually open and cancel safely, and
        // the next tap must create a fresh request instead of getting stuck.
        for _ in 0..<2 {
            tap(app,"detail-add-attachment")
            let cancel=app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout:15),"The real Files picker did not open")
            XCTAssertTrue(cancel.isHittable);cancel.tap()
            XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        }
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
        for (link,destination) in [("more-search","expanded-search"),("more-create-folder","expanded-create-folder"),("more-tags","expanded-tags"),("more-archive","expanded-collection")] {
            tap(app,link)
            XCTAssertTrue(element(app,destination).waitForExistence(timeout:10),"Incorrect route from "+link)
            tap(app,"expanded-back")
            XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        }
        tap(app,"more-folders")
        XCTAssertTrue(app.staticTexts["folder-page-title"].waitForExistence(timeout:10))
        XCTAssertEqual(app.staticTexts["folder-page-title"].label,"Folders")
        tapRow(app,"Folder Personal, 0 notes")
        XCTAssertEqual(app.staticTexts["folder-page-title"].label,"Personal")
        app.buttons["Back"].tap()
        XCTAssertEqual(app.staticTexts["folder-page-title"].label,"Folders")
        app.buttons["Back"].tap()
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        tap(app,"more-new-note")
        fillNewEditor(app,"More route note","The real editor must return to More.")
        XCTAssertTrue(element(app,"expanded-more").waitForExistence(timeout:10))
        tap(app,"tab-notes")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tap(app,"home-checklist")
        XCTAssertTrue(element(app,"checklist-task-input").waitForExistence(timeout:10))
        tap(app,"editor-cancel")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
    }

    func testDetailArchiveRestoreAndDelete() {
        let app=XCUIApplication();entryHome(app)
        let title="Detail lifecycle audit "+String(UUID().uuidString.prefix(6))
        create(app,title:title,body:"Created through the actual native editor.")
        tapRow(app,title)
        tap(app,"detail-more");tap(app,"detail-archive")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        tap(app,"tab-notes")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch.exists)
        tap(app,"more-tab");tap(app,"more-archive");tapRow(app,title)
        tap(app,"detail-more");tap(app,"detail-restore")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        tap(app,"expanded-back")
        XCTAssertTrue(element(app,"expanded-collection").waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch.exists)
        tap(app,"tab-notes");tapRow(app,title)
        tap(app,"detail-more");tap(app,"detail-delete")
        tap(app,"detail-delete-cancel")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        tap(app,"detail-more");tap(app,"detail-delete")
        tap(app,"detail-delete-confirm")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch.exists)
        app.terminate();app.launch()
        tap(app,"search-notes");type(app,"search-input",title);tap(app,"search-submit")
        XCTAssertTrue(app.staticTexts["No matching results."].waitForExistence(timeout:10))
    }

    func testEntry08Editor() {
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        expandedCapture(app,"editor",["Grapsee Notes","Note title","Save Draft","Insert or format"],prefix:"notes-entry")
        type(app,"note-title","Durable editor audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap();body.typeText("selected")
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        command(app,"Bold","bold")
        let formatted="selected"
        XCTAssertEqual(body.value as? String,formatted,"Formatting must not insert Markdown tokens")
        assertStyle(app,"Bold","bold",selected:true)
        command(app,"Undo","editor-undo")
        XCTAssertEqual(body.value as? String,formatted)
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Bold","bold",selected:false)
        command(app,"Redo","editor-redo")
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Bold","bold",selected:true)
        tap(app,"editor-favorite")
        // Open/cancel the actual native Files picker from the unsaved editor.
        command(app,"Attach file","editor-attach")
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout:15))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout:10))
        XCTAssertEqual(app.textViews["note-body"].value as? String,formatted)
        tap(app,"editor-save-draft")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Durable editor audit")).firstMatch.exists)
        app.terminate();app.launch()
        tap(app,"new-note")
        XCTAssertTrue(app.buttons["Resume draft"].waitForExistence(timeout:10))
        app.buttons["Resume draft"].tap()
        XCTAssertTrue(app.textFields["note-title"].waitForExistence(timeout:10))
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Durable editor audit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,formatted)
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Durable editor audit");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,formatted)
        app.textViews["note-body"].coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Bold","bold",selected:true)
        tap(app,"editor-cancel")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
    }
    private func command(_ app:XCUIApplication,_ query:String,_ id:String){
        tap(app,"editor-commands")
        type(app,"editor-command-search",query)
        tap(app,id)
    }
    private func assertStyle(_ app:XCUIApplication,_ query:String,_ id:String,selected:Bool){
        tap(app,"editor-commands")
        type(app,"editor-command-search",query)
        let style=element(app,id)
        XCTAssertTrue(style.waitForExistence(timeout:10))
        XCTAssertEqual(style.isSelected,selected,"Command selection must reflect actual persisted rich style")
        tap(app,"editor-commands")
    }
    func testSlashFormattingAndLiteralSyntax(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Slash formatting audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap();body.typeText("/italic")
        XCTAssertTrue(element(app,"italic").waitForExistence(timeout:10))
        tap(app,"italic")
        command(app,"Undo","editor-undo")
        XCTAssertEqual(body.value as? String,"/italic","One undo must restore the literal slash token and prior formatting state")
        command(app,"Redo","editor-redo")
        body.typeText("written")
        XCTAssertEqual(body.value as? String,"written")
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Italic","italic",selected:true)
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        create(app,title:"Literal punctuation audit",body:"**literal**")
        tapRow(app,"Literal punctuation audit");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,"**literal**")
        tap(app,"editor-cancel")
        tap(app,"tab-notes");tap(app,"new-note");type(app,"note-title","Slash path and caret audit")
        let literal=app.textViews["note-body"];literal.tap();literal.typeText("/usr/bin")
        XCTAssertEqual(literal.value as? String,"/usr/bin")
        XCTAssertFalse(element(app,"editor-command-search").exists,"A literal path must not trigger slash commands")
        literal.typeText(" /bold")
        XCTAssertTrue(element(app,"bold").waitForExistence(timeout:10))
        literal.coordinate(withNormalizedOffset:CGVector(dx:0.05,dy:0.025)).doubleTap()
        XCTAssertFalse(element(app,"editor-command-search").exists,"Moving selection must dismiss the stale slash range")
        XCTAssertEqual(literal.value as? String,"/usr/bin /bold")
        tap(app,"editor-save")
    }
    private func createRichResearch(_ app:XCUIApplication,title:String){
        tap(app,"new-note");type(app,"note-title",title)
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap()
        // Produce real paragraph formats through the contextual command menu,
        // not by typing legacy Markdown source into a new rich note.
        body.typeText("Overview")
        command(app,"Heading 2","heading-2")
        body.typeText("\n")
        command(app,"Clear formatting","clear-formatting")
        body.typeText("A detailed study of rule-based translation approaches, open resources and evaluation methods.\nKey Focus")
        command(app,"Heading 2","heading-2")
        body.typeText("\n")
        command(app,"Clear formatting","clear-formatting")
        body.typeText("Analyse existing rule-based and hybrid translation systems.\n")
        command(app,"Bullet list","bullet")
        body.typeText("Curate high-quality bilingual resources and dictionaries.\n")
        command(app,"Clear formatting","clear-formatting")
        body.typeText("Current Progress")
        command(app,"Heading 2","heading-2")
        body.typeText("\n")
        command(app,"Clear formatting","clear-formatting")
        body.typeText("Next: run a controlled evaluation and compare results.")
        command(app,"Quote","quote")
        body.typeText("\n")
        command(app,"Convert to checklist","editor-checklist")
        let tasks=["Resource collection and initial cleaning.","Bilingual dictionary integration.","Translation pipeline refinement.","Evaluation on representative test sets."]
        for task in tasks{type(app,"checklist-task-input",task);tap(app,"checklist-add")}
        for task in tasks.prefix(2){tap(app,"checklist-toggle-"+checklistTaskID(app,task))}
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
    }
    private func checkResearchDetail(_ app:XCUIApplication){
        let toggles=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","detail-check-"))
        XCTAssertEqual(toggles.count,4)
        XCTAssertEqual(toggles.allElementsBoundByIndex.filter{$0.label=="Mark incomplete"}.count,2)
        let unchecked=toggles.allElementsBoundByIndex.first{$0.label=="Mark complete"}
        XCTAssertNotNil(unchecked)
        guard let item=unchecked else{return}
        let id=item.identifier
        tap(app,id);XCTAssertEqual(element(app,id).label,"Mark incomplete")
        tap(app,id);XCTAssertEqual(element(app,id).label,"Mark complete")
    }
    private func dismissNativeKeyboardIfShown(_ app: XCUIApplication) {
        guard app.keyboards.firstMatch.exists else {return}
        // The real note/checklist scroll view uses interactive dismissal.
        if let scroll=app.scrollViews.allElementsBoundByIndex.filter({$0.isHittable && $0.frame.height>150}).max(by:{$0.frame.height<$1.frame.height}) {
            let start=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.55))
            let end=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.98))
            start.press(forDuration:0.02,thenDragTo:end)
        }
        let gone=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[gone],timeout:7),.completed,"Dismiss the actual keyboard before capturing the reference")
    }
    private func checklistTask(_ app:XCUIApplication,_ value:String)->XCUIElement {
        let task=app.textViews.matching(NSPredicate(format:"value == %@",value)).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout:10),"Missing real task "+value)
        return task
    }
    private func checklistTaskID(_ app:XCUIApplication,_ value:String)->String {
        let ident=checklistTask(app,value).identifier
        XCTAssertTrue(ident.hasPrefix("checklist-task-"))
        return String(ident.dropFirst("checklist-task-".count))
    }
    func testEntry09Checklist() {
        let app=XCUIApplication();entryHome(app)
        // The simulator's appearance is set before launch. Actual data
        // fills the supplied light/dark examples through native controls.
        let dark=UIScreen.main.traitCollection.userInterfaceStyle == .dark || ProcessInfo.processInfo.environment["NOTES_EVIDENCE_THEME"]=="dark"
        if !dark {
            tap(app,"tags-tab");tap(app,"add-tag");type(app,"tag-name","Planning");tap(app,"save-tag");tap(app,"tab-notes")
        }
        tap(app,"home-checklist")
        let title=dark ? "Reading & Study Plan":"Project Planning"
        let tasks=dark ? ["Read Chapter 4: Language and Meaning","Take notes and highlight key ideas","Review new vocabulary (20 words)","Complete the practice exercises","Summarise the chapter in my own words","Add important points to the main notes"] : ["Finalize the app design","Implement the note editor","Integrate cloud sync","Prepare the test build","Review and fix feedback","Publish the release"]
        type(app,"note-title",title)
        if !dark {
            tap(app,"editor-folder");tap(app,"editor-folder-work")
            tap(app,"editor-more");tapRow(app,"Tags");tapRow(app,"Planning");tap(app,"editor-tags-done")
            type(app,"checklist-intro","Key tasks for the next release.")
        }
        for task in tasks {
            type(app,"checklist-task-input",task);tap(app,"checklist-add")
            XCTAssertTrue(checklistTask(app,task).exists)
        }
        let checked=dark ? tasks[1]:tasks[0]
        tap(app,"checklist-toggle-"+checklistTaskID(app,checked))
        XCTAssertTrue(element(app,"checklist-toggle-"+checklistTaskID(app,checked)).isSelected)
        dismissNativeKeyboardIfShown(app)
        expandedCapture(app,"checklist",["Checklist",title,tasks.first!,tasks.last!],prefix:"notes-entry")
        let moved=tasks.last!
        let id=checklistTaskID(app,moved)
        tap(app,"checklist-reorder-"+id)
        tap(app,"checklist-move-up-"+id)
        XCTAssertLessThan(checklistTask(app,moved).frame.minY,checklistTask(app,tasks[tasks.count-2]).frame.minY)
        let grip=element(app,"checklist-reorder-"+checklistTaskID(app,moved))
        let above=checklistTask(app,tasks[tasks.count-3])
        reveal(app,grip);XCTAssertTrue(grip.isHittable && above.isHittable)
        let dragStart=grip.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        let dragEnd=above.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        dragStart.press(forDuration:0.8,thenDragTo:dragEnd)
        XCTAssertLessThan(checklistTask(app,moved).frame.minY,checklistTask(app,tasks[tasks.count-3]).frame.minY)
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,title);tap(app,"detail-edit")
        XCTAssertTrue(element(app,"checklist-task-input").waitForExistence(timeout:10))
        XCTAssertTrue(element(app,"checklist-toggle-"+checklistTaskID(app,checked)).isSelected)
        XCTAssertLessThan(checklistTask(app,moved).frame.minY,checklistTask(app,tasks[tasks.count-2]).frame.minY)
        tap(app,"editor-cancel")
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
