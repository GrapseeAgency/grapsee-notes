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

    private func chooseArt(_ app:XCUIApplication,_ art:Int) {
        // Keep the actual keyboard-visible More route under regression.
        tap(app,"editor-more");tap(app,"editor-cover-picker")
        pickerChoice(app,"editor-artwork-"+String(art))
        tap(app,"editor-artwork-done")
    }
    private func catalogLocation(_ id:String)->(prefix:String,index:Int)?{
        if id.hasPrefix("editor-artwork-"),let index=Int(id.dropFirst("editor-artwork-".count)){
            return ("editor-cover-catalog",index)
        }
        if id.hasPrefix("editor-theme-"),let index=Int(id.dropFirst("editor-theme-".count)){
            return ("editor-theme-catalog",index)
        }
        if id.hasPrefix("editor-template-"){
            let choices=["meeting-notes","daily-planner","weekly-review","project-plan","study-notes","reading-journal","research-brief","brainstorm","travel-plan","gratitude-journal","habit-checklist","grocery-list","packing-checklist","event-plan","interview-notes","budget-plan","recipe","workout-log","learning-roadmap","decision-record"]
            if let index=choices.firstIndex(of:String(id.dropFirst("editor-template-".count))){return ("editor-template-catalog",index)}
        }
        return nil
    }
    private func revealCatalogChoice(_ app:XCUIApplication,_ id:String){
        guard let location=catalogLocation(id) else{XCTFail("Unknown actual catalog choice "+id);return}
        let page=element(app,location.prefix+"-page")
        XCTAssertTrue(page.waitForExistence(timeout:10),"Visible catalog range missing: "+location.prefix)
        let wanted=location.index/4+1
        guard var current=Int(page.value as? String ?? "") else{XCTFail("Missing native catalog page value");return}
        for _ in 0..<5 where current != wanted{
            let direction=current<wanted ? 1:-1
            tap(app,location.prefix+(direction>0 ? "-next":"-previous"))
            let expected=current+direction
            let receipt=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",String(expected)),object:page)
            XCTAssertEqual(XCTWaiter.wait(for:[receipt],timeout:10),.completed,"Real catalog page did not advance")
            current=expected
        }
        XCTAssertEqual(current,wanted)
        let target=element(app,id)
        let scroll=app.scrollViews.matching(identifier:location.prefix+"-scroll").firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout:10),"Missing exact chooser scroll "+location.prefix)
        // All four bounded rows are real native controls. Move only inside
        // this sheet's own viewport, using the actual target direction,
        // never the largest arbitrary editor scroll or a full-screen flick.
        for _ in 0..<8{
            if target.exists && target.isHittable{break}
            let down=target.exists && !target.frame.isEmpty && target.frame.midY<scroll.frame.midY
            let start=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.23:0.77))
            let end=scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.77:0.23))
            start.press(forDuration:0.1,thenDragTo:end)
        }
        XCTAssertTrue(target.waitForExistence(timeout:10),"Missing "+id)
        XCTAssertTrue(target.isHittable,"Unreachable "+id)
    }
    private func pickerChoice(_ app:XCUIApplication,_ id:String){
        revealCatalogChoice(app,id)
        let target=element(app,id)
        target.tap()
        XCTAssertTrue(target.isSelected,"The real choice should show selected")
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
            let save=element(app,"editor-save")
            XCTAssertTrue(save.isHittable)
            XCTAssertGreaterThanOrEqual(save.frame.height,44)
            XCTAssertGreaterThanOrEqual(save.frame.width,78)
            XCTAssertGreaterThan(save.frame.width,save.frame.height*1.5,"Save must retain a comfortable broad native target")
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
        let folderSave=element(app,"save-folder")
        XCTAssertTrue(folderSave.isHittable)
        XCTAssertGreaterThanOrEqual(folderSave.frame.height,44)
        XCTAssertGreaterThan(folderSave.frame.width/folderSave.frame.height,2.2)
        folderSave.tap()
        XCTAssertTrue(element(app,"folder-save-feedback").waitForExistence(timeout:5))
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
        captureCaretSequence(app,field:"body")
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        capture(app,name:"notes-caret-body-native-selection")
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
        command(app,"Indent level 2","indent-2")
        assertStyle(app,"Indent level 2","indent-2",selected:true)
        command(app,"Code block","code-block")
        assertStyle(app,"Code block","code-block",selected:true)
        command(app,"Numbered list","numbered")
        command(app,"Quote","quote")
        assertStyle(app,"Numbered list","numbered",selected:true)
        assertStyle(app,"Quote","quote",selected:true)
        capture(app,name:"notes-editor-native-code-indent-number-quote")
        command(app,"Quote","quote")
        command(app,"Numbered list","numbered")
        command(app,"Reset indentation","indent-reset")
        assertStyle(app,"Indent level 2","indent-2",selected:false)
        XCTAssertEqual(body.value as? String,formatted,"Block formatting must preserve literal text")
        command(app,"Insert link","format-link")
        let link=app.textFields["editor-link-url"]
        XCTAssertTrue(link.waitForExistence(timeout:10));link.tap()
        let invalid="https://user:pass@example.com"
        link.typeText(invalid)
        XCTAssertFalse(element(app,"editor-link-apply").isEnabled,"Credentials in a URL must not be accepted")
        link.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:invalid.count))
        link.typeText("https://example.com")
        XCTAssertTrue(element(app,"editor-link-apply").isEnabled)
        tap(app,"editor-link-apply")
        XCTAssertEqual(body.value as? String,formatted,"Selected linked text must remain literal")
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
    private struct CaretSampleImage {
        let pixels:[UInt8],width:Int,height:Int,originX:Int,originY:Int
        let scaleX:Double,scaleY:Double
        static func read(_ image:UIImage,screen:CGRect,field:CGRect)->CaretSampleImage?{
            guard image.imageOrientation == .up,let source=image.cgImage,screen.width>0,screen.height>0 else{return nil}
            let sx=Double(source.width)/Double(screen.width),sy=Double(source.height)/Double(screen.height)
            guard sx>0,sy>0,abs(sx-sy)<=0.05 else{return nil}
            // Exact test scenario: the literal word "selected" is on the
            // leading first line. Crop only that native field, never header
            // artwork, keyboard, or buttons that also use the golden tint.
            let roi=CGRect(x:field.minX,y:field.minY,width:min(field.width,200),height:min(field.height,65))
            let x0=max(0,Int(floor(Double(roi.minX-screen.minX)*sx)))
            let y0=max(0,Int(floor(Double(roi.minY-screen.minY)*sy)))
            let x1=min(source.width,Int(ceil(Double(roi.maxX-screen.minX)*sx)))
            let y1=min(source.height,Int(ceil(Double(roi.maxY-screen.minY)*sy)))
            let w=x1-x0,h=y1-y0
            guard w>0,h>0,let cropped=source.cropping(to:CGRect(x:CGFloat(x0),y:CGFloat(y0),width:CGFloat(w),height:CGFloat(h))),
                let colorSpace=CGColorSpace(name:CGColorSpace.sRGB) else{return nil}
            var data=Array(repeating:UInt8(0),count:w*h*4)
            let rendered=data.withUnsafeMutableBytes {buffer -> Bool in
                let bitmap=CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                guard let context=CGContext(data:buffer.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:colorSpace,bitmapInfo:bitmap) else{return false}
                context.translateBy(x:0,y:CGFloat(h));context.scaleBy(x:1,y:-1)
                context.interpolationQuality = .none
                context.draw(cropped,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)))
                return true
            }
            guard rendered else{return nil}
            return CaretSampleImage(pixels:data,width:w,height:h,originX:x0,originY:y0,scaleX:sx,scaleY:sy)
        }
        struct Component{
            let x:Int,y:Int,width:Int,height:Int,area:Int,r:Int,g:Int,b:Int,target:Int
            var centerY:Double{Double(y)+Double(height-1)/2}
        }
        // Pixel values are composited sRGB. Measure actual visible color,
        // not the view's declared opacity or an inaccessible CA state.
        private static let accents=[(140,109,54),(204,174,104)]
        func components(target index:Int)->[Component]{
            let accent=Self.accents[index],n=width*height
            var mask=Array(repeating:UInt8(0),count:n)
            for i in 0..<n{
                let p=i*4,dr=abs(Int(pixels[p])-accent.0),dg=abs(Int(pixels[p+1])-accent.1),db=abs(Int(pixels[p+2])-accent.2)
                if dr<=22 && dg<=22 && db<=22 && dr+dg+db<=42{mask[i]=1}
            }
            var found:[Component]=[]
            let minWidth=max(1,Int(floor(scaleX*0.75))),maxWidth=max(2,Int(ceil(scaleX*3.5)))
            let minHeight=max(2,Int(floor(scaleY*1.25))),maxHeight=max(3,Int(ceil(scaleY*50)))
            for seed in 0..<n where mask[seed]==1{
                var queue=[seed],head=0
                mask[seed]=0
                var left=seed%width,right=left,top=seed/width,bottom=top
                var bestDistance=Int.max,best=(0,0,0)
                while head<queue.count{
                    let p=queue[head];head+=1
                    let x=p%width,y=p/width,offset=p*4
                    left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y)
                    let rgb=(Int(pixels[offset]),Int(pixels[offset+1]),Int(pixels[offset+2]))
                    let distance=abs(rgb.0-accent.0)+abs(rgb.1-accent.1)+abs(rgb.2-accent.2)
                    if distance<bestDistance{bestDistance=distance;best=rgb}
                    if x>0 && mask[p-1]==1{mask[p-1]=0;queue.append(p-1)}
                    if x+1<width && mask[p+1]==1{mask[p+1]=0;queue.append(p+1)}
                    if y>0 && mask[p-width]==1{mask[p-width]=0;queue.append(p-width)}
                    if y+1<height && mask[p+width]==1{mask[p+width]=0;queue.append(p+width)}
                }
                let w=right-left+1,h=bottom-top+1
                if w>=minWidth && w<=maxWidth && h>=minHeight && h<=maxHeight && Double(queue.count)>=Double(w*h)*0.65{
                    found.append(Component(x:left,y:top,width:w,height:h,area:queue.count,r:best.0,g:best.1,b:best.2,target:index))
                }
            }
            return found
        }
        func changedFraction(from baseline:CaretSampleImage,excluding box:CGRect)->Double?{
            guard width==baseline.width,height==baseline.height,originX==baseline.originX,originY==baseline.originY else{return nil}
            var count=0,changed=0
            for y in 0..<height{for x in 0..<width{
                if box.contains(CGPoint(x:CGFloat(x),y:CGFloat(y))){continue}
                let p=(y*width+x)*4
                count+=1
                if (0..<3).contains(where:{abs(Int(pixels[p+$0])-Int(baseline.pixels[p+$0]))>12}){changed+=1}
            }}
            return count>0 ? Double(changed)/Double(count):nil
        }
    }
    private func captureCaretSequence(_ app:XCUIApplication,field:String){
        // Real screenshots + monotonic acquisition windows. The exact test
        // keeps a single literal word and selection still for two+ cycles.
        // Never infer FPS, layer opacity, or physical handset behavior from
        // these simulator samples.
        let start=ProcessInfo.processInfo.systemUptime
        let body=app.textViews["note-body"],area=body.frame,screen=app.frame,text=body.value as? String
        var timing:[String]=[],images:[CaretSampleImage?]=[],windows:[(Double,Double)]=[]
        for index in 0..<24{
            if index==1{Thread.sleep(forTimeInterval:0.55)}
            else if index>1{Thread.sleep(forTimeInterval:0.14)}
            let before=ProcessInfo.processInfo.systemUptime-start
            let screenshot=app.screenshot(),frame=XCTAttachment(screenshot:screenshot)
            let after=ProcessInfo.processInfo.systemUptime-start
            let stem="notes-caret-"+field+"-frame-"+String(index)+"-ms-"+String(Int(before*1000))+"-"+String(Int(after*1000))
            frame.name=stem;frame.lifetime = .keepAlways;add(frame)
            let image=screenshot.image
            timing.append(stem+" pixels="+String(image.cgImage?.width ?? 0)+"x"+String(image.cgImage?.height ?? 0))
            windows.append((before,after));images.append(CaretSampleImage.read(image,screen:screen,field:area))
        }
        let receipt=XCTAttachment(string:"field-frame-points="+String(describing:area)+"\napp-frame-points="+String(describing:screen)+"\ncaret-accent=light:#8C6D36 dark:#CCAE68\n"+timing.joined(separator:"\n"))
        receipt.name="notes-caret-"+field+"-sample-timestamps-and-geometry";receipt.lifetime = .keepAlways;add(receipt)
        let endFrame=body.frame
        let frameStable=abs(endFrame.minX-area.minX)<=0.5 && abs(endFrame.minY-area.minY)<=0.5 && abs(endFrame.width-area.width)<=0.5 && abs(endFrame.height-area.height)<=0.5
        var problems:[String]=[],lines:[String]=[]
        func require(_ result:Bool,_ reason:String){if !result{problems.append(reason)}}
        require(frameStable,"Native writing field frame changed during idle sampling")
        require(text=="selected" && (body.value as? String)==text,"The actual literal text changed during idle sampling")
        require((windows.last?.1 ?? 0)-(windows.first?.0 ?? 0)>=3.0,"Actual capture window did not cover two 1.35-second cycles")
        let initial=images.first.flatMap{$0}
        let seed=initial.flatMap{ image in
            (image.components(target:0)+image.components(target:1)).max(by:{$0.area<$1.area})
        }
        var measured:[CaretSampleImage.Component]=[]
        if let seed{
            for (index,image) in images.enumerated(){
                guard let image else{problems.append("Frame "+String(index)+" could not be decoded in the real writing crop");continue}
                let matching=image.components(target:seed.target).filter{
                    abs($0.x-seed.x)<=2 && abs($0.centerY-seed.centerY)<=2 && abs($0.width-seed.width)<=2
                }.max(by:{$0.area<$1.area})
                guard let c=matching else{problems.append("Frame "+String(index)+" lacked a visible golden stem at the original native position");continue}
                measured.append(c)
                let w=windows[index]
                lines.append("frame="+String(index)+" t_start_ms="+String(Int(w.0*1000))+" t_end_ms="+String(Int(w.1*1000))+" x_px="+String(image.originX+c.x)+" width_px="+String(c.width)+" y_crop_px="+String(c.y)+" center_y_crop_px="+String(c.centerY)+" height_px="+String(c.height)+" rgb="+String(c.r)+","+String(c.g)+","+String(c.b))
            }
        }else{problems.append("No isolatable golden native caret component in the first writing-field frame")}
        if measured.count==images.count,let seed,let baseline=initial,
           let maximum=measured.map(\.height).max(),let minimum=measured.map(\.height).min(),maximum>0{
            let ratio=Double(minimum)/Double(maximum)
            let widthSpread=(measured.map(\.width).max() ?? 0)-(measured.map(\.width).min() ?? 0)
            let xSpread=(measured.map(\.x).max() ?? 0)-(measured.map(\.x).min() ?? 0)
            let centerSpread=(measured.map(\.centerY).max() ?? 0)-(measured.map(\.centerY).min() ?? 0)
            let colorSpread=measured.map{max(abs($0.r-seed.r),abs($0.g-seed.g),abs($0.b-seed.b))}.max() ?? 0
            var last:Int?=nil,contractions=0,expansions=0
            for c in measured{
                let value=Double(c.height)/Double(maximum),state:Int?=value>=0.82 ? 1:value<=0.34 ? 0:nil
                guard let state else{continue}
                if let previous=last,previous != state{if state==0{contractions+=1}else{expansions+=1}}
                last=state
            }
            let x0=(measured.map(\.x).min() ?? 0)-3,x1=(measured.map{$0.x+$0.width}.max() ?? 0)+3
            let y0=(measured.map(\.y).min() ?? 0)-3,y1=(measured.map{$0.y+$0.height}.max() ?? 0)+3
            let exclusion=CGRect(x:CGFloat(x0),y:CGFloat(y0),width:CGFloat(x1-x0),height:CGFloat(y1-y0))
            let fractions=images.compactMap{$0?.changedFraction(from:baseline,excluding:exclusion)}
            let outside=fractions.max() ?? 1
            lines.append("summary samples="+String(measured.count)+" full_height_px="+String(maximum)+" trough_px="+String(minimum)+" ratio="+String(ratio)+" width_spread_px="+String(widthSpread)+" x_spread_px="+String(xSpread)+" center_y_spread_px="+String(centerSpread)+" rendered_rgb_channel_spread="+String(colorSpread)+" contractions="+String(contractions)+" expansions="+String(expansions)+" outside_caret_changed_fraction="+String(outside))
            require((0.14...0.30).contains(ratio),"Observed trough/full height ratio is outside .22±.08")
            require(widthSpread<=1 && xSpread<=1,"The vertical stem changed rendered width or horizontal position")
            require(centerSpread<=1.5,"Vertical center moved while expanding/contracting")
            require(colorSpread<=12,"Rendered core accent changed between idle frames (opacity cannot be separately inferred from composited pixels)")
            require(contractions>=2 && expansions>=2,"Actual samples did not demonstrate two complete vertical contraction/expansion cycles")
            require(fractions.count==images.count && outside<=0.005,"Pixels outside the caret region were not stable")
        }else{problems.append("Insufficient visible native stem samples; cannot establish pixel motion")}
        let evidence=XCTAttachment(string:"Actual cropped sRGB measurements; simulator only. No FPS or physical-device claim. Source schedules idle 450ms; screenshots do not independently time the final UIKit edit event.\n"+lines.joined(separator:"\n")+"\nRESULT="+(problems.isEmpty ? "PASS":"NOT VERIFIED")+"\n"+problems.joined(separator:"\n"))
        evidence.name="notes-caret-"+field+"-measured-native-motion";evidence.lifetime = .keepAlways;add(evidence)
        XCTAssertTrue(problems.isEmpty,problems.joined(separator:"; "))
    }
    private func openFreshCommandSearch(_ app:XCUIApplication,_ query:String){
        tap(app,"editor-commands")
        let search=element(app,"editor-command-search")
        XCTAssertTrue(search.waitForExistence(timeout:10))
        let before=search.value as? String ?? ""
        XCTAssertTrue(before.isEmpty || before=="Search blocks and formatting","A new palette must not retain the previous command query: "+before)
        type(app,"editor-command-search",query)
        XCTAssertEqual(search.value as? String,query,"Search must contain only the new intentional query")
    }
    private func command(_ app:XCUIApplication,_ query:String,_ id:String){
        openFreshCommandSearch(app,query)
        tap(app,id)
    }
    private func assertStyle(_ app:XCUIApplication,_ query:String,_ id:String,selected:Bool){
        openFreshCommandSearch(app,query)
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
        let search=element(app,"editor-command-search")
        search.tap();XCTAssertEqual(search.value as? String,"italic")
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
    func testNativeLinkPromptIndentAndCodeBlockPersistActualFormatting(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Native link and paragraph audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap();body.typeText("linked text")
        body.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        command(app,"Insert link","format-link")
        let url=app.textFields["editor-link-url"]
        XCTAssertTrue(url.waitForExistence(timeout:10));url.tap();url.typeText("https://user:pass@example.com")
        XCTAssertFalse(element(app,"editor-link-apply").isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertEqual(body.value as? String,"linked text","Cancelled invalid link must not edit the document")
        assertStyle(app,"Insert link","format-link",selected:false)
        command(app,"Insert link","format-link")
        type(app,"editor-link-url","https://example.com");tap(app,"editor-link-apply")
        XCTAssertEqual(body.value as? String,"linked text")
        assertStyle(app,"Insert link","format-link",selected:true)
        // Collapse to the literal end of the first paragraph. In this case a
        // valid URL is actually inserted; the title and earlier text remain.
        body.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.20)).tap()
        body.typeText("\n")
        command(app,"Insert link","format-link")
        type(app,"editor-link-url","https://example.org/path");tap(app,"editor-link-apply")
        let expected="linked text\nhttps://example.org/path"
        XCTAssertEqual(body.value as? String,expected)
        command(app,"Indent level 3","indent-3")
        command(app,"Code block","code-block")
        assertStyle(app,"Indent level 3","indent-3",selected:true)
        assertStyle(app,"Code block","code-block",selected:true)
        command(app,"Reset indentation","indent-reset")
        assertStyle(app,"Indent level 3","indent-3",selected:false)
        XCTAssertEqual(body.value as? String,expected)
        dismissNativeKeyboardIfShown(app)
        let hierarchy=XCTAttachment(string:app.debugDescription)
        hierarchy.name="notes-entry-link-block-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        capture(app,name:"notes-entry-link-block")
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tapRow(app,"Native link and paragraph audit");tap(app,"detail-edit")
        let reopened=app.textViews["note-body"]
        XCTAssertTrue(reopened.waitForExistence(timeout:10));XCTAssertEqual(reopened.value as? String,expected)
        reopened.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Insert link","format-link",selected:true)
        reopened.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.20)).tap()
        assertStyle(app,"Code block","code-block",selected:true)
        assertStyle(app,"Indent level 3","indent-3",selected:false)
        reopened.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        command(app,"Remove link","editor-remove-link")
        assertStyle(app,"Insert link","format-link",selected:false)
        XCTAssertEqual(reopened.value as? String,expected,"Removing the first link must preserve document text")
        tap(app,"editor-save")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        tap(app,"detail-edit")
        let restored=app.textViews["note-body"]
        XCTAssertTrue(restored.waitForExistence(timeout:10));XCTAssertEqual(restored.value as? String,expected)
        restored.coordinate(withNormalizedOffset:CGVector(dx:0.10,dy:0.025)).doubleTap()
        assertStyle(app,"Insert link","format-link",selected:false)
        restored.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.20)).tap()
        assertStyle(app,"Insert link","format-link",selected:true)
        tap(app,"editor-cancel")
    }
    func testNativeWriterGroupedPreviewSearchAndNormalEnter(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Writer palette and Enter audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap();body.typeText("Heading text")
        // Browse the actual docked two-column Basic blocks, then resolve an
        // alias at the native search field. Tiles are real actions, not an
        // imitation of Notion's unsupported entries.
        tap(app,"editor-commands");tap(app,"editor-command-category-basic-blocks")
        let h1=element(app,"heading-1"),h2=element(app,"heading-2")
        XCTAssertTrue(h1.waitForExistence(timeout:10));XCTAssertTrue(h2.exists)
        if app.frame.width>=340 && h1.isHittable && h2.isHittable{
            XCTAssertGreaterThan(h2.frame.midX,h1.frame.midX)
            XCTAssertEqual(h1.frame.midY,h2.frame.midY,accuracy:4)
        }
        let browse=XCTAttachment(string:app.debugDescription);browse.name="notes-entry-writer-palette-hierarchy";browse.lifetime = .keepAlways;add(browse)
        capture(app,name:"notes-entry-writer-palette")
        type(app,"editor-command-search","h2");tap(app,"heading-2")
        assertStyle(app,"Heading 2","heading-2",selected:true)
        body.typeText("\nNormal paragraph")
        assertStyle(app,"Heading 2","heading-2",selected:false)
        // Search uses actual intent aliases, not just command names.
        command(app,"strong","bold")
        openFreshCommandSearch(app,"italic");tap(app,"editor-commands")
        // Cancel/search focus must not clear a pending style or create a
        // phantom Undo transaction. One Undo removes the actual Bold, and
        // Redo restores it without touching the literal document.
        command(app,"Undo","editor-undo")
        XCTAssertEqual(body.value as? String,"Heading text\nNormal paragraph")
        assertStyle(app,"Bold","bold",selected:false)
        command(app,"Redo","editor-redo")
        assertStyle(app,"Bold","bold",selected:true)
        body.typeText(" bold")
        assertStyle(app,"Bold","bold",selected:true)
        body.typeText("\nNormal again")
        assertStyle(app,"Bold","bold",selected:false)
        let expected="Heading text\nNormal paragraph bold\nNormal again"
        XCTAssertEqual(body.value as? String,expected,"Enter must not insert formatting tokens or repeat heading/bold")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tapRow(app,"Writer palette and Enter audit");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,expected)
        tap(app,"editor-cancel")
    }
    func testNativeChecklistReturnCreatesTaskThenOrderedProse(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"home-checklist");type(app,"note-title","Mixed checklist Return audit")
        type(app,"checklist-task-input","First task");tap(app,"checklist-add")
        let first=checklistTask(app,"First task")
        guard let firstID=Int(checklistTaskID(app,"First task")) else{XCTFail("Real task identifier is not canonical");return}
        first.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.5)).tap();first.typeText("\n")
        let second=app.textViews["checklist-task-"+String(firstID+1)]
        XCTAssertTrue(second.waitForExistence(timeout:10),"Return must create a real following unchecked task")
        second.tap();second.typeText("Second task")
        second.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.5)).tap();second.typeText("\n")
        let empty=app.textViews["checklist-task-"+String(firstID+2)]
        XCTAssertTrue(empty.waitForExistence(timeout:10))
        empty.tap();empty.typeText("\n")
        let prose=app.textViews["checklist-intro"]
        XCTAssertTrue(prose.waitForExistence(timeout:10),"Empty Return must exit to real plain prose in source order")
        prose.tap();prose.typeText("Plain prose after tasks")
        XCTAssertFalse(empty.exists)
        XCTAssertEqual(app.textViews.matching(NSPredicate(format:"identifier BEGINSWITH %@","checklist-task-")).count,2)
        XCTAssertEqual(prose.value as? String,"Plain prose after tasks")
        XCTAssertLessThan(checklistTask(app,"First task").frame.minY,checklistTask(app,"Second task").frame.minY)
        XCTAssertLessThan(checklistTask(app,"Second task").frame.minY,prose.frame.minY)
        dismissNativeKeyboardIfShown(app)
        let order=XCTAttachment(string:app.debugDescription);order.name="notes-entry-mixed-checklist-hierarchy";order.lifetime = .keepAlways;add(order)
        capture(app,name:"notes-entry-mixed-checklist")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tapRow(app,"Mixed checklist Return audit");tap(app,"detail-edit")
        let reopened=app.textViews["checklist-intro"]
        XCTAssertEqual(reopened.value as? String,"Plain prose after tasks")
        XCTAssertLessThan(checklistTask(app,"Second task").frame.minY,reopened.frame.minY)
        XCTAssertEqual(app.textViews.matching(NSPredicate(format:"identifier BEGINSWITH %@","checklist-task-")).count,2)
        tap(app,"editor-cancel")
    }
    func testNativeCalloutContinuationAndSafeExit(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Native callout continuation audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap();body.typeText("First callout")
        command(app,"Callout","callout")
        assertStyle(app,"Callout","callout",selected:true)
        body.typeText("\nSecond callout")
        XCTAssertEqual(body.value as? String,"First callout\nSecond callout")
        assertStyle(app,"Callout","callout",selected:true)
        // First Return starts a real empty continuation; the next Return
        // exits the callout at that exact collapsed caret with no extra line.
        body.typeText("\n")
        assertStyle(app,"Callout","callout",selected:true)
        body.typeText("\n")
        XCTAssertEqual(body.value as? String,"First callout\nSecond callout\n")
        assertStyle(app,"Callout","callout",selected:false)
        body.typeText("Plain after")
        let expected="First callout\nSecond callout\nPlain after"
        XCTAssertEqual(body.value as? String,expected)
        dismissNativeKeyboardIfShown(app)
        let hierarchy=XCTAttachment(string:app.debugDescription)
        hierarchy.name="notes-entry-callout-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        capture(app,name:"notes-entry-callout")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        tapRow(app,"Native callout continuation audit");tap(app,"detail-edit")
        let reopened=app.textViews["note-body"]
        XCTAssertTrue(reopened.waitForExistence(timeout:10));XCTAssertEqual(reopened.value as? String,expected)
        reopened.coordinate(withNormalizedOffset:CGVector(dx:0.26,dy:0.025)).tap()
        assertStyle(app,"Callout","callout",selected:true)
        reopened.coordinate(withNormalizedOffset:CGVector(dx:0.93,dy:0.25)).tap()
        assertStyle(app,"Callout","callout",selected:false)
        tap(app,"editor-cancel")
    }
    func testChecklistContextualDescriptionAndSlash(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"home-checklist");type(app,"note-title","Checklist description audit")
        command(app,"Description","checklist-description")
        let intro=app.textViews["checklist-intro"]
        XCTAssertTrue(intro.waitForExistence(timeout:10),"Both themes must expose real editable checklist prose")
        reveal(app,intro);XCTAssertTrue(intro.isHittable);intro.tap();intro.typeText("Study /italic")
        XCTAssertTrue(element(app,"italic").waitForExistence(timeout:10))
        let search=element(app,"editor-command-search")
        search.tap();XCTAssertEqual(search.value as? String,"italic")
        tap(app,"italic");intro.typeText("today")
        XCTAssertEqual(intro.value as? String,"Study today","Slash formatting must be applied to actual prose without markup")
        type(app,"checklist-task-input","Independent task");tap(app,"checklist-add")
        XCTAssertTrue(checklistTask(app,"Independent task").exists)
        dismissNativeKeyboardIfShown(app)
        let hierarchy=XCTAttachment(string:app.debugDescription)
        hierarchy.name="notes-entry-checklist-description-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        capture(app,name:"notes-entry-checklist-description")
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Checklist description audit");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["checklist-intro"].value as? String,"Study today")
        XCTAssertTrue(checklistTask(app,"Independent task").exists)
        tap(app,"editor-cancel")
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
    func testLiveChecklistEntrySurvivesDirectSaveDraftAndHandoff(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"home-checklist")
        let task="  literal task with spaces  "
        type(app,"checklist-task-input",task)
        // No title, no Add/Return. A real task must already exist in the
        // active draft so Save is enabled while the entry remains focused.
        XCTAssertTrue(element(app,"editor-save").isEnabled)
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Untitled note");tap(app,"detail-edit")
        XCTAssertEqual(checklistTask(app,task).value as? String,task)
        XCTAssertEqual(app.textViews.matching(NSPredicate(format:"identifier BEGINSWITH %@","checklist-task-")).count,1)
        tap(app,"editor-cancel");tap(app,"tab-notes")

        tap(app,"home-checklist");type(app,"note-title","Live checklist draft audit")
        let pending="  recover this exact task  "
        type(app,"checklist-task-input",pending)
        // Closing the live entry is a real dirty draft operation, not a
        // silent dismissal because the user forgot the + button.
        tap(app,"editor-cancel")
        XCTAssertTrue(app.buttons["Keep editing"].waitForExistence(timeout:10))
        app.buttons["Keep editing"].tap()
        XCTAssertEqual(checklistTask(app,pending).value as? String,pending)
        let draftOnly="  also save this without Add  "
        type(app,"checklist-task-input",draftOnly)
        tap(app,"editor-more");tapRow(app,"Save Draft")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        app.terminate();app.launch();tap(app,"new-note")
        XCTAssertTrue(app.buttons["Resume draft"].waitForExistence(timeout:10));app.buttons["Resume draft"].tap()
        XCTAssertEqual(checklistTask(app,pending).value as? String,pending)
        XCTAssertEqual(checklistTask(app,draftOnly).value as? String,draftOnly)
        XCTAssertEqual(app.textViews.matching(NSPredicate(format:"identifier BEGINSWITH %@","checklist-task-")).count,2)

        let pickerTask="  keep during native picker  "
        type(app,"checklist-task-input",pickerTask)
        command(app,"Attach file","editor-attach")
        let cancel=app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout:15));cancel.tap()
        XCTAssertEqual(checklistTask(app,pickerTask).value as? String,pickerTask)
        dismissNativeKeyboardIfShown(app)
        let info=XCTAttachment(string:app.debugDescription)
        info.name="notes-entry-live-checklist-hierarchy";info.lifetime = .keepAlways;add(info)
        capture(app,name:"notes-entry-live-checklist")
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Live checklist draft audit");tap(app,"detail-edit")
        for expected in [pending,draftOnly,pickerTask]{XCTAssertEqual(checklistTask(app,expected).value as? String,expected)}
        XCTAssertEqual(app.textViews.matching(NSPredicate(format:"identifier BEGINSWITH %@","checklist-task-")).count,3)
        tap(app,"editor-cancel")
    }
    func testNativeLongDocumentTypingNavigationResponsiveness(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Native typing responsiveness audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap()
        // Real native typing, no setup fixture flag or hardcoded production
        // data. CPU-only core tests separately stress much longer rich text.
        let fixture=(0..<12).map{"Paragraph "+String($0)+" — offline reading and writing for a longer research document."}.joined(separator:"\n")
        body.typeText(fixture)
        XCTAssertEqual(body.value as? String,fixture)
        var expected=fixture
        let characters=Array(" native typing sample.")
        var samples:[Double]=[],lines=["fixture_utf16="+String(fixture.utf16.count),
            "timings include real XCUITest typing and native value read; not display FPS or isolated keystroke latency"]
        for (index,character) in characters.enumerated(){
            let start=ProcessInfo.processInfo.systemUptime
            body.typeText(String(character));expected+=String(character)
            XCTAssertEqual(body.value as? String,expected)
            let milliseconds=(ProcessInfo.processInfo.systemUptime-start)*1000
            samples.append(milliseconds)
            lines.append("typing_operation_"+String(index)+"_ms="+String(format:"%.3f",milliseconds))
            XCTAssertLessThan(milliseconds,3000,"Native instrumented typing stalled")
        }
        let sorted=samples.sorted()
        if !sorted.isEmpty{lines.append("typing_operation_p95_ms="+String(sorted[Int(Double(sorted.count-1)*0.95)]))}
        let start=ProcessInfo.processInfo.systemUptime
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        lines.append("native_save_ms="+String((ProcessInfo.processInfo.systemUptime-start)*1000))
        tapRow(app,"Native typing responsiveness audit");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,expected)
        tap(app,"editor-cancel");tap(app,"tab-more");tap(app,"more-search")
        type(app,"search-input","Native typing responsiveness audit");tap(app,"search-submit")
        tapRow(app,"Native typing responsiveness audit")
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        lines.append("passed=true")
        let evidence=XCTAttachment(string:lines.joined(separator:"\n"))
        evidence.name="notes-native-typing-interaction-times";evidence.lifetime = .keepAlways;add(evidence)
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
            // The next actual entry must remain above the real keyboard
            // after every appended row, not require a user to rescue it
            // by repeated blind scrolls.
            let entry=element(app,"checklist-task-input")
            XCTAssertTrue(entry.waitForExistence(timeout:10))
            XCTAssertTrue(entry.isHittable,"New checklist row pushed the next native task entry behind the keyboard")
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

    func testNativeNotePersonalizationAndResponsiveSave(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        let save=element(app,"editor-save")
        XCTAssertTrue(save.waitForExistence(timeout:10));XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(element(app,"editor-save-requirement").exists)
        tap(app,"editor-save")
        XCTAssertTrue(app.staticTexts["Nothing to save"].waitForExistence(timeout:10))
        tapRow(app,"OK")
        XCTAssertTrue(app.textFields["note-title"].exists,"Invalid save must keep the editor open")
        type(app,"note-title","Personalized writing audit")
        let body=app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout:10));body.tap()
        command(app,"Red 700","color-b91c1c")
        body.typeText("Garden")
        assertStyle(app,"Red 700","color-b91c1c",selected:true)
        command(app,"Blue 700","color-1d4ed8")
        body.typeText(" notes remain literal")
        assertStyle(app,"Blue 700","color-1d4ed8",selected:true)
        XCTAssertTrue(save.isEnabled);XCTAssertTrue(save.isHittable,"Save stays above the real keyboard")
        command(app,"Opening lead","lead-word")
        XCTAssertEqual(body.value as? String,"Garden notes remain literal")
        assertStyle(app,"Opening lead","lead-word",selected:true)
        chooseArt(app,19)
        XCTAssertTrue(element(app,"editor-selected-cover").exists)
        tap(app,"editor-more");tap(app,"editor-theme-picker")
        pickerChoice(app,"editor-theme-19");tap(app,"editor-theme-done")
        tap(app,"editor-more");tap(app,"editor-theme-picker")
        tap(app,"editor-paper-swatch-e9f0df");tap(app,"editor-pen-swatch-31462f")
        XCTAssertTrue(element(app,"editor-paper-swatch-e9f0df").isSelected)
        XCTAssertTrue(element(app,"editor-pen-swatch-31462f").isSelected)
        capture(app,name:"notes-custom-paper-pen-preview")
        tap(app,"editor-theme-done")
        // Cancelling another selection cannot overwrite saved staged values.
        tap(app,"editor-more");tap(app,"editor-theme-picker")
        tap(app,"editor-paper-swatch-fbe9e7")
        tap(app,"editor-personalization-cancel")
        XCTAssertTrue(save.isEnabled);tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","note-")).count,1,"The invalid blank Save must not create another note")
        tapRow(app,"Personalized writing audit")
        XCTAssertTrue(element(app,"detail-note-cover").exists)
        capture(app,name:"notes-personalized-detail")
        tap(app,"detail-edit")
        let restored=app.textViews["note-body"]
        XCTAssertEqual(restored.value as? String,"Garden notes remain literal")
        reveal(app,restored)
        restored.coordinate(withNormalizedOffset:CGVector(dx:0.06,dy:0.025)).doubleTap()
        assertStyle(app,"Red 700","color-b91c1c",selected:true)
        restored.coordinate(withNormalizedOffset:CGVector(dx:0.36,dy:0.025)).doubleTap()
        assertStyle(app,"Blue 700","color-1d4ed8",selected:true)
        tap(app,"editor-more");tap(app,"editor-theme-picker")
        let paper=element(app,"editor-paper-swatch-e9f0df"),pen=element(app,"editor-pen-swatch-31462f")
        XCTAssertTrue(paper.waitForExistence(timeout:10));XCTAssertTrue(pen.exists)
        XCTAssertTrue(paper.isSelected,"Actual custom paper must persist")
        XCTAssertTrue(pen.isSelected,"Actual custom default pen must persist")
        XCTAssertFalse(element(app,"editor-paper-swatch-fbe9e7").isSelected,"Cancelled preview must not persist")
        revealCatalogChoice(app,"editor-theme-19")
        let theme=element(app,"editor-theme-19")
        XCTAssertTrue(theme.exists);XCTAssertTrue(theme.isSelected,"Saved custom theme must reopen selected")
        tap(app,"editor-personalization-cancel")
        tap(app,"editor-cancel")
    }

    func testNativeTemplatePreviewAndExplicitReplacement(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        type(app,"note-title","Keep my writing")
        type(app,"note-body","This text must survive cancel.")
        tap(app,"editor-more");tap(app,"editor-template-picker")
        pickerChoice(app,"editor-template-meeting-notes")
        tap(app,"editor-template-apply")
        XCTAssertTrue(app.staticTexts["Replace note content?"].waitForExistence(timeout:10))
        tapRow(app,"Keep note")
        tap(app,"editor-personalization-cancel")
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Keep my writing")
        XCTAssertEqual(app.textViews["note-body"].value as? String,"This text must survive cancel.")
        tap(app,"editor-more");tap(app,"editor-template-picker")
        pickerChoice(app,"editor-template-habit-checklist")
        tap(app,"editor-template-apply")
        XCTAssertTrue(app.staticTexts["Replace note content?"].waitForExistence(timeout:10))
        tapRow(app,"Replace")
        XCTAssertTrue(app.textFields["note-title"].waitForExistence(timeout:10))
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Habit checklist")
        let task=element(app,"checklist-task-2")
        XCTAssertTrue(task.waitForExistence(timeout:10));XCTAssertEqual(task.value as? String,"Plan the day")
        tap(app,"checklist-toggle-2")
        capture(app,name:"notes-template-real-checklist")
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Habit checklist");tap(app,"detail-edit")
        XCTAssertEqual(element(app,"checklist-task-2").value as? String,"Plan the day")
        XCTAssertTrue(element(app,"checklist-toggle-2").isSelected)
        tap(app,"editor-cancel")
    }

    func testNativeHomeScanUsesExistingMediaRoute(){
        let app=XCUIApplication();entryHome(app)
        let scan=app.buttons["home-scan"]
        XCTAssertTrue(scan.isHittable)
        scan.tap()
        // VisionKit documents whether this environment supports its real
        // scanner. Simulator may correctly give the existing visible
        // unsupported-camera dialog; never generate a fake attachment.
        let unavailable=app.staticTexts["Media unavailable"]
        if unavailable.waitForExistence(timeout:8){
            tap(app,"OK")
        }else{
            let cancel=app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout:10),"Real scanner or explicit unsupported-camera feedback must appear")
            cancel.tap()
        }
        XCTAssertTrue(element(app,"editor-save").waitForExistence(timeout:10))
        capture(app,name:"notes-home-scan-return")
        tap(app,"editor-cancel")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["No notes yet"].exists,"Cancel must not fabricate a saved note")
    }

    func testNativeHomeRecentHorizontalEightNoteLimit(){
        let app=XCUIApplication();entryHome(app)
        XCTAssertTrue(app.staticTexts["No notes yet"].exists,"Run on a fresh disposable notebook")
        let marker="Pager audit"
        for index in 1...9{
            create(app,title:marker+" "+String(index),body:"Real recent note "+String(index),art:index==9 ? 19:nil)
        }
        // Ordinary Home, with no Show all tap. The initial screen
        // directly offers eight real vertically scrolling notes.
        let defaultCount=element(app,"home-recent-all-count")
        XCTAssertTrue(defaultCount.waitForExistence(timeout:10))
        XCTAssertEqual(defaultCount.label,"All 8 recent notes")
        XCTAssertFalse(element(app,"home-recent-strip").exists)
        capture(app,name:"notes-recent-default-expanded")
        for number in [5,4,2]{
            let item=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","note-",marker+" "+String(number))).firstMatch
            for _ in 0..<8{if item.isHittable{break};app.swipeUp()}
            XCTAssertTrue(item.isHittable,"Default recent note \(number) must be reachable without revealing anything")
            item.tap()
            XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
            XCTAssertTrue(app.staticTexts[marker+" "+String(number)].exists)
            tap(app,"expanded-back")
            XCTAssertTrue(defaultCount.waitForExistence(timeout:10))
        }
        let initialSwipeView=app.buttons["home-recent-collapse-bottom"]
        for _ in 0..<8{if initialSwipeView.isHittable{break};app.swipeUp()}
        XCTAssertTrue(initialSwipeView.isHittable)
        capture(app,name:"notes-recent-default-bottom")
        initialSwipeView.tap()
        let strip=element(app,"home-recent-strip")
        XCTAssertTrue(strip.waitForExistence(timeout:10));XCTAssertTrue(strip.isHittable)
        let quick=app.staticTexts["Quick Access"]
        XCTAssertTrue(quick.exists)
        let quickY=quick.frame.minY-strip.frame.minY
        let range=element(app,"home-recent-range")
        func row(_ number:Int)->XCUIElement{
            app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","note-",marker+" "+String(number))).firstMatch
        }
        func inViewport(_ number:Int)->Bool{
            let item=row(number)
            guard item.exists,item.frame.width>0,item.frame.height>0 else{return false}
            let visible=item.frame.intersection(strip.frame)
            return !visible.isNull && visible.width>=item.frame.width*0.60 && visible.height>=item.frame.height*0.80
        }
        func expectRange(_ text:String){
            XCTAssertTrue(range.waitForExistence(timeout:10))
            let expectation=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@",text),object:range)
            XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:10),.completed)
        }
        func drag(_ next:Bool){
            let start=strip.coordinate(withNormalizedOffset:CGVector(dx:next ? 0.93:0.08,dy:0.5))
            let end=strip.coordinate(withNormalizedOffset:CGVector(dx:next ? 0.08:0.93,dy:0.5))
            start.press(forDuration:0.12,thenDragTo:end)
        }
        expectRange("1–3 of 8")
        XCTAssertTrue(inViewport(9));XCTAssertTrue(inViewport(8));XCTAssertTrue(inViewport(7))
        XCTAssertFalse(inViewport(6));XCTAssertFalse(row(1).exists)
        XCTAssertFalse(app.buttons["home-recent-previous"].isEnabled)
        XCTAssertTrue(app.buttons["home-recent-next"].isEnabled)
        capture(app,name:"notes-recent-first-three")
        drag(true)
        expectRange("4–6 of 8")
        XCTAssertTrue(inViewport(6));XCTAssertTrue(inViewport(5));XCTAssertTrue(inViewport(4))
        XCTAssertEqual(quick.frame.minY-strip.frame.minY,quickY,accuracy:2)
        capture(app,name:"notes-recent-next-three")
        tap(app,"home-recent-next")
        expectRange("7–8 of 8")
        XCTAssertTrue(inViewport(3));XCTAssertTrue(inViewport(2))
        XCTAssertFalse(row(1).exists,"Only the most recent eight belong to the strip")
        XCTAssertFalse(app.buttons["home-recent-next"].isEnabled)
        XCTAssertEqual(quick.frame.minY-strip.frame.minY,quickY,accuracy:2)
        capture(app,name:"notes-recent-final-two")
        tap(app,"home-recent-previous");expectRange("4–6 of 8")
        XCTAssertTrue(inViewport(5));XCTAssertTrue(inViewport(4))
        drag(false);expectRange("1–3 of 8")
        XCTAssertTrue(inViewport(9));XCTAssertTrue(inViewport(8))
        tap(app,"home-recent-show-all")
        XCTAssertTrue(element(app,"home-recent-all-count").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"home-recent-all-count").label,"All 8 recent notes")
        capture(app,name:"notes-recent-all-expanded")
        for number in [5,4,2]{
            // Real vertical Home scroll and actual note-button touch.
            let item=row(number)
            for _ in 0..<8{if item.isHittable{break};app.swipeUp()}
            XCTAssertTrue(item.isHittable,"Expanded recent note \(number) must be reachable")
            item.tap()
            XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
            XCTAssertTrue(app.staticTexts[marker+" "+String(number)].exists)
            tap(app,"expanded-back")
            XCTAssertTrue(element(app,"home-recent-all-count").waitForExistence(timeout:10))
        }
        let collapse=app.buttons["home-recent-collapse-bottom"]
        for _ in 0..<8{if collapse.isHittable{break};app.swipeUp()}
        XCTAssertTrue(collapse.isHittable)
        capture(app,name:"notes-recent-all-bottom")
        collapse.tap()
        XCTAssertTrue(strip.waitForExistence(timeout:10))
        expectRange("1–3 of 8")
        XCTAssertFalse(element(app,"home-recent-all-count").exists)
        tap(app,"view-all-notes")
        type(app,"search-input",marker+" 1");tap(app,"search-submit")
        let result=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-",marker+" 1")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:10));XCTAssertTrue(result.isHittable)
        result.tap()
        XCTAssertTrue(element(app,"expanded-detail").waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts[marker+" 1"].exists)
    }

    func testNativeDiscoverablePersonalizationAndManualCoverCancel(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        let save=element(app,"editor-save")
        XCTAssertTrue(save.waitForExistence(timeout:10));XCTAssertTrue(save.isHittable)
        save.tap()
        XCTAssertTrue(app.staticTexts["Nothing to save"].waitForExistence(timeout:10))
        tapRow(app,"OK")
        type(app,"note-title","Manual personalisation")
        type(app,"note-body","Keep this writing through the actual file picker.")
        XCTAssertTrue(save.isHittable);XCTAssertGreaterThanOrEqual(save.frame.height,44)
        XCTAssertGreaterThan(save.frame.width,save.frame.height*1.5)
        capture(app,name:"notes-save-wide-short-keyboard")
        // Discover appearance while writing, not through hidden metadata.
        for id in ["editor-direct-cover","editor-direct-theme","editor-direct-templates"]{
            let control=element(app,id);XCTAssertTrue(control.exists);reveal(app,control);XCTAssertTrue(control.isHittable)
        }
        tap(app,"editor-direct-cover")
        pickerChoice(app,"editor-artwork-2");tap(app,"editor-artwork-done")
        XCTAssertTrue(element(app,"editor-selected-cover").exists)
        tap(app,"editor-direct-cover")
        XCTAssertTrue(element(app,"editor-custom-cover-import").isHittable)
        capture(app,name:"notes-manual-cover-import-action")
        tap(app,"editor-custom-cover-import")
        let cancel=app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout:15),"Genuine system Files importer must open")
        cancel.tap()
        XCTAssertTrue(app.textViews["note-body"].waitForExistence(timeout:15))
        XCTAssertEqual(app.textViews["note-body"].value as? String,"Keep this writing through the actual file picker.")
        tap(app,"editor-direct-cover")
        XCTAssertTrue(element(app,"editor-artwork-2").waitForExistence(timeout:10))
        XCTAssertTrue(element(app,"editor-artwork-2").isSelected,"Cancelling custom import must preserve existing cover")
        tap(app,"editor-personalization-cancel")
        tap(app,"editor-more")
        for id in ["editor-cover-picker","editor-theme-picker","editor-template-picker"]{
            XCTAssertTrue(element(app,id).waitForExistence(timeout:10))
        }
        capture(app,name:"notes-more-recognizable-icon-options")
        tap(app,"editor-options-close")
        app.textViews["note-body"].tap()
        command(app,"Paper and pen","editor-theme-command")
        XCTAssertTrue(element(app,"editor-paper-color").waitForExistence(timeout:10))
        XCTAssertTrue(element(app,"editor-pen-color").exists)
        capture(app,name:"notes-manual-theme-controls")
        tap(app,"editor-paper-swatch-e9f0df");tap(app,"editor-pen-swatch-31462f");tap(app,"editor-theme-done")
        XCTAssertTrue(save.isHittable);save.tap()
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Manual personalisation");tap(app,"detail-edit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,"Keep this writing through the actual file picker.")
        tap(app,"editor-direct-theme")
        XCTAssertTrue(element(app,"editor-paper-swatch-e9f0df").isSelected)
        XCTAssertTrue(element(app,"editor-pen-swatch-31462f").isSelected)
        tap(app,"editor-personalization-cancel");tap(app,"editor-cancel")
    }

    // Run this separately only on a simulator/device containing a user-
    // selected synthetic image in the system Files library. This is a hard
    // gate, not a fixture bypass: successful real provider transfer is
    // intentionally not asserted by the portable cancel-only journey.
    func testNativeManualCoverImportFromProvidedFile(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note");type(app,"note-title","Actual imported custom cover")
        type(app,"note-body","Preserve this literal body")
        func importFixture(){
            tap(app,"editor-direct-cover");tap(app,"editor-custom-cover-import")
            let cancel=app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout:15))
            let query=NSPredicate(format:"label CONTAINS[c] %@","Grapsee-cover-fixture")
            let file=app.descendants(matching:.any).matching(query).firstMatch
            if !file.exists,app.searchFields.firstMatch.exists{
                let field=app.searchFields.firstMatch;field.tap();field.typeText("Grapsee-cover-fixture")
            }
            XCTAssertTrue(file.waitForExistence(timeout:15),"Provide an actual synthetic PNG named Grapsee-cover-fixture in Files before this test")
            file.tap()
            XCTAssertTrue(element(app,"editor-custom-cover-preview").waitForExistence(timeout:20),"Real imported bytes must appear as staged preview")
        }
        importFixture()
        capture(app,name:"notes-imported-cover-staged")
        tap(app,"editor-personalization-cancel")
        XCTAssertFalse(element(app,"editor-selected-cover").exists,"Cancelling a staged import must not apply it")
        importFixture();tap(app,"editor-artwork-done")
        let cover=element(app,"editor-selected-cover")
        XCTAssertTrue(cover.waitForExistence(timeout:10))
        XCTAssertEqual(cover.value as? String,"Custom image")
        capture(app,name:"notes-imported-cover-editor")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        app.terminate();app.launch()
        tapRow(app,"Actual imported custom cover")
        let detail=element(app,"detail-note-cover")
        XCTAssertTrue(detail.waitForExistence(timeout:10));XCTAssertEqual(detail.value as? String,"Custom image")
        capture(app,name:"notes-imported-cover-reopened-detail")
        tap(app,"detail-edit");XCTAssertEqual(app.textViews["note-body"].value as? String,"Preserve this literal body")
        tap(app,"editor-direct-cover")
        XCTAssertTrue(element(app,"editor-custom-cover-preview").waitForExistence(timeout:10))
        tap(app,"editor-artwork-automatic");tap(app,"editor-artwork-done")
        XCTAssertFalse(element(app,"editor-selected-cover").exists)
        tap(app,"editor-save")
        // Same actual provider fixture, but now a blank draft containing
        // only the user's chosen custom PNG is meaningful saved content.
        if !app.buttons["new-note"].waitForExistence(timeout:5){
            tap(app,"expanded-back")
        }
        tap(app,"new-note")
        importFixture();tap(app,"editor-artwork-done")
        XCTAssertEqual(element(app,"editor-direct-cover").value as? String,"Custom image")
        XCTAssertFalse(element(app,"editor-save-requirement").exists)
        tap(app,"editor-save")
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        app.terminate();app.launch()
        tapRow(app,"Untitled note")
        XCTAssertTrue(element(app,"detail-note-cover").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"detail-note-cover").value as? String,"Custom image")
        capture(app,name:"notes-imported-cover-only-reopened")
    }

    /// Every named native choice is tapped in the actual picker. This does
    /// not turn catalog enumeration into a fictitious native pass; the real
    /// selected state and visible preview must update for all 60 controls.
    func testNativeAllTwentyCoverThemeTemplateChoices(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        type(app,"note-title","Catalog interaction audit")
        let body=app.textViews["note-body"]
        body.tap();body.typeText("Preserve before Apply")
        let covers=["Alpine Horizon","Dewdrop","Gilded Library","Open Skies","Spring Blossom","Country Cottage","Quiet Tea","Golden Valley","Crescent Dream","Sunlit Clouds","Willow River","Autumn Path","Coastal Beacon","Lavender Dusk","Snowbound Cabin","Wildflower Meadow","Ancient Oak","Rainlit Window","Starlit Observatory","Secret Garden"]
        let themes=["Parchment","Olive Grove","Sage Mist","Golden Hour","Rosewater","Lavender Letter","Blue Sky","Ocean Ink","Midnight Blue","Pine Forest","Terracotta","Cocoa Letter","Pearl","Slate","Sandstone","Mint Garden","Plum Ink","Burgundy","Amber Light","Charcoal"]
        let templates:[(String,String)]=[("meeting-notes","Meeting Notes"),("daily-planner","Daily Planner"),("weekly-review","Weekly Review"),("project-plan","Project Plan"),("study-notes","Study Notes"),("reading-journal","Reading Journal"),("research-brief","Research Brief"),("brainstorm","Brainstorm"),("travel-plan","Travel Plan"),("gratitude-journal","Gratitude Journal"),("habit-checklist","Habit Checklist"),("grocery-list","Grocery List"),("packing-checklist","Packing Checklist"),("event-plan","Event Plan"),("interview-notes","Interview Notes"),("budget-plan","Budget Plan"),("recipe","Recipe"),("workout-log","Workout Log"),("learning-roadmap","Learning Roadmap"),("decision-record","Decision Record")]
        func verifyPreview(_ id:String,_ value:String){
            let preview=element(app,id)
            XCTAssertTrue(preview.waitForExistence(timeout:10),"Missing visible selected preview "+id)
            let selection=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",value),object:preview)
            XCTAssertEqual(XCTWaiter.wait(for:[selection],timeout:5),.completed)
            XCTAssertTrue(preview.frame.intersects(app.frame),"Preview is in the actual viewport")
        }
        tap(app,"editor-direct-cover")
        for (index,name) in covers.enumerated(){
            let id="editor-artwork-"+String(index)
            pickerChoice(app,id);XCTAssertEqual(element(app,id).label,name)
            verifyPreview("editor-preset-cover-preview","Artwork "+String(index+1))
        }
        capture(app,name:"notes-catalog-20th-cover-preview")
        XCTAssertFalse(element(app,"editor-cover-catalog-next").isEnabled)
        pickerChoice(app,"editor-artwork-0")
        verifyPreview("editor-preset-cover-preview","Artwork 1")
        XCTAssertFalse(element(app,"editor-cover-catalog-previous").isEnabled)
        tap(app,"editor-personalization-cancel")
        XCTAssertFalse(element(app,"editor-selected-cover").exists)
        XCTAssertEqual(body.value as? String,"Preserve before Apply")
        tap(app,"editor-direct-cover");pickerChoice(app,"editor-artwork-19");tap(app,"editor-artwork-done")
        XCTAssertTrue(element(app,"editor-selected-cover").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"editor-selected-cover").value as? String,"Artwork 20")
        tap(app,"editor-direct-theme")
        for (index,name) in themes.enumerated(){
            let id="editor-theme-"+String(index)
            pickerChoice(app,id);XCTAssertEqual(element(app,id).label,name)
            verifyPreview("editor-theme-preview","Theme "+String(index+1))
        }
        capture(app,name:"notes-catalog-20th-theme-preview")
        tap(app,"editor-personalization-cancel");tap(app,"editor-direct-theme")
        XCTAssertTrue(element(app,"editor-theme-original").isSelected,"Cancelled theme browsing must not apply a preset")
        pickerChoice(app,"editor-theme-19");tap(app,"editor-theme-done")
        tap(app,"editor-direct-templates")
        for (id,name) in templates{
            let control="editor-template-"+id
            pickerChoice(app,control);XCTAssertEqual(element(app,control).label,name)
            verifyPreview("editor-template-preview",id)
        }
        capture(app,name:"notes-catalog-20th-template-preview")
        tap(app,"editor-personalization-cancel")
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Catalog interaction audit")
        XCTAssertEqual(body.value as? String,"Preserve before Apply")
        tap(app,"editor-direct-templates")
        pickerChoice(app,"editor-template-meeting-notes")
        tap(app,"editor-template-apply")
        XCTAssertTrue(app.staticTexts["Replace note content?"].waitForExistence(timeout:10))
        tapRow(app,"Replace")
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Meeting notes")
        XCTAssertTrue((body.value as? String ?? "").hasPrefix("Agenda\nPurpose: "), "Template must become actual editable text")
        XCTAssertEqual(element(app,"editor-selected-cover").value as? String,"Artwork 20")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        app.terminate();app.launch()
        tapRow(app,"Meeting notes")
        XCTAssertTrue(element(app,"detail-note-cover").waitForExistence(timeout:10))
        XCTAssertEqual(element(app,"detail-note-cover").value as? String,"Artwork 20")
        tap(app,"detail-edit")
        XCTAssertTrue((app.textViews["note-body"].value as? String ?? "").hasPrefix("Agenda\nPurpose: "))
        tap(app,"editor-direct-theme")
        verifyPreview("editor-theme-preview","Theme 20")
        revealCatalogChoice(app,"editor-theme-19")
        let storedTheme=element(app,"editor-theme-19")
        XCTAssertTrue(storedTheme.exists)
        XCTAssertTrue(storedTheme.isSelected,"Applied theme must reopen selected without a new tap")
        tap(app,"editor-personalization-cancel")
        tap(app,"editor-cancel")
    }

    func testNativeHeaderManualThemeAndFullTemplatePreview(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        type(app,"note-title","Final manual theme audit")
        type(app,"note-body","Keep my actual writing")
        let save=element(app,"editor-save"),more=element(app,"editor-more")
        XCTAssertTrue(app.keyboards.firstMatch.exists,"Exercise real editor keyboard visibility")
        XCTAssertTrue(save.isHittable);XCTAssertTrue(more.isHittable,"More must be a reachable fixed header button with keyboard active")
        XCTAssertGreaterThan(save.frame.width,save.frame.height*1.5)
        XCTAssertGreaterThanOrEqual(save.frame.height,44);XCTAssertGreaterThanOrEqual(more.frame.width,44)
        more.tap()
        XCTAssertTrue(element(app,"editor-cover-picker").waitForExistence(timeout:10))
        capture(app,name:"notes-final-keyboard-header-more")
        tap(app,"editor-options-close")
        tap(app,"editor-direct-theme")
        pickerChoice(app,"editor-theme-3")
        tap(app,"editor-theme-custom")
        tap(app,"editor-paper-swatch-e9f0df");tap(app,"editor-pen-swatch-31462f")
        let themePreview=element(app,"editor-theme-preview")
        XCTAssertEqual(themePreview.value as? String,"Theme 4, customized")
        // Retapping the actual selected preset is an inspection, not a
        // silent reset of the explicitly chosen paper and pen.
        pickerChoice(app,"editor-theme-3")
        XCTAssertEqual(themePreview.value as? String,"Theme 4, customized")
        tap(app,"editor-theme-custom")
        XCTAssertTrue(element(app,"editor-paper-swatch-e9f0df").isSelected)
        XCTAssertTrue(element(app,"editor-pen-swatch-31462f").isSelected)
        tap(app,"editor-personalization-cancel")
        tap(app,"editor-direct-theme")
        XCTAssertTrue(element(app,"editor-theme-original").isSelected)
        tap(app,"editor-theme-custom");tap(app,"editor-paper-swatch-e9f0df");tap(app,"editor-pen-swatch-31462f")
        XCTAssertFalse(element(app,"editor-theme-original").isSelected)
        XCTAssertTrue(element(app,"editor-theme-custom").isSelected)
        XCTAssertEqual(element(app,"editor-theme-preview").value as? String,"Original, customized")
        capture(app,name:"notes-final-manual-theme-without-preset")
        tap(app,"editor-theme-done")
        tap(app,"editor-direct-templates")
        pickerChoice(app,"editor-template-habit-checklist")
        tap(app,"editor-template-full-preview")
        XCTAssertTrue(element(app,"editor-template-full-content").waitForExistence(timeout:10))
        for actual in ["Today's habits","Plan the day","Reflect before sleep"] {
            let line=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@",actual)).firstMatch
            XCTAssertTrue(line.waitForExistence(timeout:5),"Full preview must display actual template line "+actual)
        }
        capture(app,name:"notes-final-full-real-template-preview")
        tap(app,"editor-template-full-preview")
        XCTAssertTrue(element(app,"editor-template-preview").exists)
        XCTAssertEqual(element(app,"editor-template-preview").value as? String,"habit-checklist")
        tap(app,"editor-personalization-cancel")
        XCTAssertEqual(app.textFields["note-title"].value as? String,"Final manual theme audit")
        XCTAssertEqual(app.textViews["note-body"].value as? String,"Keep my actual writing")
        app.textViews["note-body"].tap()
        XCTAssertTrue(save.isHittable);save.tap()
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        tapRow(app,"Final manual theme audit");tap(app,"detail-edit")
        tap(app,"editor-direct-theme")
        XCTAssertEqual(element(app,"editor-theme-preview").value as? String,"Original, customized")
        XCTAssertTrue(element(app,"editor-theme-custom").isSelected)
        XCTAssertFalse(element(app,"editor-theme-original").isSelected)
        tap(app,"editor-theme-custom")
        XCTAssertTrue(element(app,"editor-paper-swatch-e9f0df").isSelected)
        XCTAssertTrue(element(app,"editor-pen-swatch-31462f").isSelected)
        tap(app,"editor-personalization-cancel");tap(app,"editor-cancel")
    }

    func testNativeFixedDirectPersonalizationAndSaveFeedback(){
        let app=XCUIApplication();entryHome(app)
        tap(app,"new-note")
        let directIDs=["editor-direct-cover","editor-direct-theme","editor-direct-templates"]
        func assertFixedAppearance(){
            let save=element(app,"editor-save"),more=element(app,"editor-more")
            XCTAssertTrue(save.waitForExistence(timeout:10));XCTAssertTrue(save.isHittable)
            XCTAssertTrue(more.isHittable)
            let frames=directIDs.map{id -> CGRect in
                let button=element(app,id)
                XCTAssertTrue(button.waitForExistence(timeout:10),"Initial visible control "+id)
                XCTAssertTrue(button.isHittable,"Fixed appearance control must not require rescue scrolling: "+id)
                XCTAssertGreaterThanOrEqual(button.frame.height,44)
                return button.frame
            }
            XCTAssertTrue(frames.allSatisfy{$0.minY>=save.frame.minY && $0.maxY<=app.frame.maxY})
            return
        }
        assertFixedAppearance()
        XCTAssertEqual(element(app,"editor-direct-cover").value as? String,"Automatic")
        XCTAssertEqual(element(app,"editor-direct-theme").value as? String,"Original")
        XCTAssertTrue(element(app,"editor-save-requirement").label.contains("your own cover"))
        capture(app,name:"notes-fixed-personalization-initial")
        tap(app,"editor-direct-cover");pickerChoice(app,"editor-artwork-0");tap(app,"editor-artwork-done")
        XCTAssertEqual(element(app,"editor-direct-cover").value as? String,"Alpine Horizon")
        // A decorative preset alone must never manufacture a blank note.
        tap(app,"editor-save")
        XCTAssertTrue(app.staticTexts["Nothing to save"].waitForExistence(timeout:10));tapRow(app,"OK")
        type(app,"note-title","Fixed appearance audit")
        type(app,"note-body","The document remains editable")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        assertFixedAppearance()
        capture(app,name:"notes-fixed-personalization-keyboard")
        tap(app,"editor-direct-theme");tap(app,"editor-theme-custom")
        tap(app,"editor-paper-swatch-e9f0df");tap(app,"editor-pen-swatch-31462f")
        tap(app,"editor-theme-done")
        XCTAssertEqual(element(app,"editor-direct-theme").value as? String,"Original · custom")
        XCTAssertEqual(app.textViews["note-body"].value as? String,"The document remains editable")
        app.textViews["note-body"].tap();assertFixedAppearance()
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","note-")).count,1)
        tapRow(app,"Fixed appearance audit");tap(app,"detail-edit")
        XCTAssertEqual(element(app,"editor-direct-cover").value as? String,"Alpine Horizon")
        XCTAssertEqual(element(app,"editor-direct-theme").value as? String,"Original · custom")
        tap(app,"editor-cancel");tap(app,"expanded-back")
        // The art-free checklist editor has the same visible direct controls,
        // broad Save, and correct validation of real task/custom-cover content.
        tap(app,"home-checklist");assertFixedAppearance()
        XCTAssertTrue(element(app,"editor-save-requirement").label.contains("task"))
        XCTAssertTrue(element(app,"editor-save-requirement").label.contains("your own cover"))
        tap(app,"editor-save");XCTAssertTrue(app.staticTexts["Nothing to save"].waitForExistence(timeout:10));tapRow(app,"OK")
        let task=element(app,"checklist-task-input")
        XCTAssertTrue(task.waitForExistence(timeout:10));reveal(app,task);task.tap();task.typeText("A real live task")
        assertFixedAppearance();capture(app,name:"notes-fixed-checklist-keyboard")
        tap(app,"editor-save");XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout:15))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","note-")).count>=2)
    }

}
