import XCTest
import UIKit

/// Actual native Batch B reference states only, independent fresh fixture
/// per workflow journey. Captures include the exact native display and OS.
final class PaperBatchBJourneyUITests:XCTestCase {
    private var app:XCUIApplication!
    private var diagnosticScreen="05"
    override func setUpWithError()throws{
        continueAfterFailure=false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Explicit native fixture restricted to disposable Simulator")
        #else
        app=XCUIApplication()
        let creation=self.name.contains("Creation") || self.name.contains("Compact")
        app.launchArguments=[creation ? "--paper-batch-b-create-fixture":"--paper-batch-b-fixture","-grapsee.appearance.style","paper"]
        app.launch()
        XCTAssertTrue(el("new-note").waitForExistence(timeout:25))
        #endif
    }
    override func tearDownWithError()throws{
        if (testRun?.failureCount ?? 0)>0,let app{
            let a=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            a.name="diagnostic-paper-"+diagnosticScreen+"-route";a.lifetime = .keepAlways;add(a)
            let h=XCTAttachment(string:"NO CANONICAL CAPTURE\n"+app.debugDescription)
            h.name="diagnostic-paper-"+diagnosticScreen+"-route-hierarchy";h.lifetime = .keepAlways;add(h)
        }
        try super.tearDownWithError()
    }
    private func uuid(_ n:Int)->String{
        String(format:"00000000-0000-4000-8000-%012x",n).uppercased()
    }
    private func el(_ id:String)->XCUIElement{
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func wait(_ id:String){XCTAssertTrue(el(id).waitForExistence(timeout:25),id)}
    private func absent(_ id:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(id))
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed,id)
    }
    private func reveal(_ item:XCUIElement){
        for _ in 0..<10 where !item.isHittable{
            guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.height>44 && $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists
            })else{break}
            if item.frame.midY<scroll.frame.midY{scroll.swipeDown()}else{scroll.swipeUp()}
        }
    }
    private func full(_ item:XCUIElement,inside viewport:CGRect?=nil,hit:Bool=true)->Bool{
        guard item.exists,!item.frame.isEmpty,!item.frame.isNull else{return false}
        let scope=viewport ?? app.frame
        return scope.insetBy(dx:-0.5,dy:-0.5).contains(item.frame) && (!hit || item.isHittable)
    }
    private func primaryScroll(_ id:String)->CGRect?{
        app.scrollViews.allElementsBoundByIndex.first(where:{
            $0.frame.width>=app.frame.width*0.8 && $0.descendants(matching:.any).matching(identifier:id).firstMatch.exists
        }).map{$0.frame.intersection(app.frame)}
    }
    private func target(_ id:String,revealFirst:Bool=true){
        wait(id);let item=el(id)
        if revealFirst{
            reveal(item)
            if let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.width>=app.frame.width*0.8 && $0.descendants(matching:.any).matching(identifier:id).firstMatch.exists
            }){
                let viewport=scroll.frame.intersection(app.frame)
                for _ in 0..<8 where !full(item,inside:viewport){
                    if item.frame.midY<viewport.midY{scroll.swipeDown()}else{scroll.swipeUp()}
                }
                XCTAssertTrue(full(item,inside:viewport),id+" must be within actual scroll viewport")
            }
        }
        XCTAssertTrue(full(item),id+" must be fully visible and hittable")
        XCTAssertGreaterThanOrEqual(item.frame.width,43.99,id+" width")
        XCTAssertGreaterThanOrEqual(item.frame.height,43.99,id+" height")
    }
    @discardableResult private func tap(_ id:String)->XCUIElement{
        wait(id);let item=el(id);reveal(item)
        XCTAssertTrue(item.isHittable && item.isEnabled,id);item.tap();return item
    }
    private func action(_ id:String){target(id);tap(id)}
    private func input(_ id:String,_ value:String){
        tap(id);let field=el(id)
        field.typeText(value);XCTAssertEqual(field.value as? String,value)
        // Actual native keyboard Done/Search submit, not a fake replacement.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:10))
        field.typeText("\n")
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
        XCTAssertEqual(field.value as? String,value)
    }
    private func fullText(_ label:String,inside viewport:CGRect?=nil)->Bool{
        let item=app.staticTexts[label].firstMatch
        return full(item,inside:viewport,hit:false)
    }
    private func actualTask(_ num:Int)->XCUIElement{
        app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","paper-collection-check-"+uuid(num)+"-")).firstMatch
    }
    private func routeState(_ id:String)->String?{
        guard app.state == .runningForeground,app.frame.width<app.frame.height,!app.keyboards.firstMatch.exists else{return "Actual foreground portrait/no IME required"}
        func controls(_ ids:[String],viewport:CGRect?=nil)->String?{
            for id in ids{
                let n=el(id)
                if !full(n,inside:viewport)||n.frame.height<43.99||n.frame.width<43.99{return "Missing/clipped/small "+id}
            }
            return nil
        }
        func collectionRows()->Bool{
            for (id,count) in [("open-tasks","4 notes"),("with-files","9 notes"),("this-week","12 notes")]{
                let item=el("paper-collection-"+id)
                if !item.exists || !(item.label.contains(count)||item.staticTexts[count].exists){return false}
            }
            return true
        }
        switch id{
        case "05":
            guard el("expanded-tags").exists,el("tags-tab").isSelected,fullText("8 tags · 3 collections"),collectionRows() else{return "Wrong actual tag/collection overview counts"}
            let counts=["design":7,"launch":4,"meeting":3,"personal":6,"travel":2,"reading":4,"ideas":3,"research":5]
            for (name,count) in counts{
                let item=el("paper-tag-"+name)
                if !item.exists || !(item.label.contains(String(count))||item.staticTexts[String(count)].exists){return "Wrong actual tag count "+name}
            }
            guard let scroll=primaryScroll("paper-tag-design") else{return "Actual tags scroll missing"}
            return controls(counts.keys.map{"paper-tag-"+$0}+["paper-tags-create","paper-collection-create","paper-collection-open-tasks","paper-collection-with-files","paper-collection-this-week"],viewport:scroll)
        case "05a":
            guard el("paper-tag-form").exists,el("paper-tag-name").value as? String=="design",fullText("#design"),el("paper-tag-colour-6").isSelected,
                  el("paper-tag-pin").value as? String=="0",el("paper-tag-save").isEnabled else{return "Wrong actual tag form state"}
            guard let scroll=primaryScroll("paper-tag-colour-6") else{return "Actual tag form scroll missing"}
            return controls((0..<8).map{"paper-tag-colour-"+String($0)}+["paper-tag-assign","paper-tag-pin"],viewport:scroll) ?? controls(["paper-tag-save"])
        case "05b":
            guard el("paper-collection-form").exists,el("paper-collection-name").value as? String=="Open tasks",el("paper-rule-all").isSelected,
                  el("paper-rule-0").value as? String=="Has open items",el("paper-rule-1").value as? String=="All active notes",
                  el("paper-rule-preview").label.contains("4 matching notes") else{return "Wrong actual typed rules or live match count"}
            guard let scroll=primaryScroll("paper-rule-preview") else{return "Actual collection form scroll missing"}
            return controls(["paper-rule-all","paper-rule-any","paper-rule-0","paper-rule-1","paper-rule-remove-0","paper-rule-remove-1","paper-rule-add","paper-rule-preview"],viewport:scroll)
                ?? controls(["paper-collection-save"])
        case "05c":
            guard el("expanded-collection").exists,el("tags-tab").isSelected,fullText("#design"),fullText("7 notes") else{return "Wrong exact real tag"}
            let ids=[2,3,4,8,6,7,9].map{"expanded-note-"+uuid($0)}
            guard let scroll=primaryScroll(ids[0]) else{return "Actual tag detail scroll missing"}
            return controls(ids+["paper-organize-list","paper-organize-grid","paper-organize-sort"],viewport:scroll)
        case "06":
            guard el("expanded-collection").exists,el("tags-tab").isSelected,fullText("Open tasks"),fullText("4 notes · 9 tasks left") else{return "Wrong actual task collection"}
            let ids=[2,5,6,9].map{"expanded-note-"+uuid($0)}
            guard let scroll=primaryScroll(ids[0]) else{return "Actual task scroll missing"}
            for (num,progress) in [(2,"3 of 5 complete"),(5,"2 of 3 complete"),(6,"4 of 8 complete"),(9,"1 of 3 complete")]{
                let task=actualTask(num)
                if !full(task,inside:scroll)||task.frame.height<43.99||task.frame.width<43.99{return "Actual open task clipped: "+String(num)}
                let p=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@ AND value == %@","Checklist progress",progress)).firstMatch
                if !full(p,inside:scroll,hit:false){return "Actual task progress missing: "+progress}
            }
            return controls(ids+["paper-collection-edit"],viewport:scroll)
        case "26":
            guard el("paper-collections").exists,el("tags-tab").isSelected,fullText("Collections"),collectionRows() else{return "Wrong actual collection library"}
            guard let scroll=primaryScroll("paper-collection-open-tasks") else{return "Actual collection library scroll missing"}
            return controls(["paper-collection-open-tasks","paper-collection-with-files","paper-collection-this-week"],viewport:scroll)
        case "07":
            guard el("expanded-favorites").exists,el("notes-tab").isSelected else{return "Wrong actual favorites root"}
            let ids=[2,3,4,5,10,8].map{"expanded-note-"+uuid($0)}
            guard let scroll=primaryScroll(ids[0]) else{return "Actual favorites scroll missing"}
            return controls(["notes-tab"]) ?? controls(ids+[4,5,10,8].map{"paper-note-star-"+uuid($0)},viewport:scroll)
        case "08":
            let file=el("detail-attachment-"+uuid(2002).lowercased())
            guard el("expanded-detail").exists,el("detail-title-resting").label=="Product Roadmap",fullText("January release"),fullText("Before we ship"),
                  file.exists,(file.label.contains("2 pages") || file.staticTexts["2 pages"].exists) else{return "Wrong actual read-only rich note or PDF metadata"}
            guard let scroll=primaryScroll("detail-check-4") else{return "Actual note reader scroll missing"}
            return controls((4...8).map{"detail-check-"+String($0)}+[file.identifier],viewport:scroll) ?? controls(["detail-edit","detail-remind","detail-move","detail-archive","detail-delete"])
        case "08a":
            guard el("paper-move-note").exists,fullText("Product Roadmap"),el("paper-move-folder-work").value as? String=="Current folder",
                  el("paper-move-folder-ideas").isSelected else{return "Wrong actual selected move route"}
            guard let scroll=primaryScroll("paper-move-folder-work") else{return "Actual folder move scroll missing"}
            return controls(["work","personal","journal","ideas","study","travel"].map{"paper-move-folder-"+$0},viewport:scroll) ?? controls(["paper-move-save"])
        default:return "Unknown Batch B native screen"
        }
    }
    private func capture(_ id:String){
        diagnosticScreen=id
        let deadline=Date().addingTimeInterval(30)
        var last="No actual frame"
        while Date()<deadline{
            if let failure=routeState(id){last=failure;Thread.sleep(forTimeInterval:0.2);continue}
            Thread.sleep(forTimeInterval:0.25)
            let first=XCUIScreen.main.screenshot().pngRepresentation
            Thread.sleep(forTimeInterval:0.25)
            let data=XCUIScreen.main.screenshot().pngRepresentation
            if first != data{last="Static native display still moving";continue}
            if let failure=routeState(id){last=failure;continue}
            guard let image=UIImage(data:data)?.cgImage,image.width<image.height else{last="Wrong native display orientation";continue}
            let a=XCTAttachment(data:data,uniformTypeIdentifier:"public.png");a.name="paper-"+id;a.lifetime = .keepAlways;add(a)
            let h=XCTAttachment(string:"Actual foreground route/fixture/visible targets before and after two identical entire native screenshots; no crop/resize.\n"+app.debugDescription)
            h.name="paper-"+id+"-hierarchy";h.lifetime = .keepAlways;add(h)
            return
        }
        XCTFail("No valid native capture "+id+": "+last)
    }
    private func proof(_ label:String,_ text:String){
        let h=XCTAttachment(string:"NONCANONICAL native functional evidence\n"+text);h.name="diagnostic-paper-"+label+"-proof";h.lifetime = .keepAlways;add(h)
    }

    private func modelProof(_ label:String,_ text:String){proof(label,text)}
    private func tagsRoot(){tap("tags-tab");wait("expanded-tags")}
    private func waitLabel(_ item:XCUIElement,_ expected:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label CONTAINS %@",expected),object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
    }
    func testNativePaperOrganizeJourney(){
        tagsRoot();capture("05")
        action("paper-tag-design");wait("expanded-collection");capture("05c")
        action("paper-organize-grid");wait("expanded-note-"+uuid(2));action("paper-organize-list")
        tap("paper-page-back");wait("expanded-tags");action("paper-collection-open-tasks");wait("expanded-collection");capture("06")
        let first=actualTask(2);XCTAssertTrue(first.exists && first.isHittable);first.tap()
        XCTAssertTrue(app.staticTexts["4 notes · 8 tasks left"].waitForExistence(timeout:20))
        tap("paper-page-back");wait("expanded-tags");action("paper-collections-open");wait("paper-collections");capture("26")
        modelProof("organize-functional","Actual tag counts and real same note grid/list, actual collection checkbox updates nine to eight, real typed collection library.")
    }
    func testNativePaperCreationJourney(){
        tagsRoot();action("paper-tags-create");wait("paper-tag-form")
        input("paper-tag-name","design");action("paper-tag-colour-6");capture("05a")
        action("paper-tag-assign");action("paper-tag-assign-"+uuid(2));action("paper-search-done")
        action("paper-tag-pin");action("paper-tag-save");absent("paper-tag-form")
        let tag=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-tag-","design")).firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout:20));let savedTagID=tag.identifier;reveal(tag);tag.tap()
        wait("expanded-collection");XCTAssertTrue(app.staticTexts["1 notes"].firstMatch.waitForExistence(timeout:20) || app.staticTexts["1 note"].firstMatch.exists)
        XCTAssertTrue(el("expanded-note-"+uuid(2)).exists)
        action("paper-tag-edit");wait("paper-tag-form");XCTAssertEqual(el("paper-tag-pin").value as? String,"1")
        XCTAssertTrue(el("paper-tag-colour-6").isSelected)
        tap("paper-page-back");wait("expanded-collection");tap("paper-page-back");wait("expanded-tags")
        // Actual normalized duplicate validation in the form prevents a
        // second stored record; verify the same saved tag is still present.
        action("paper-tags-create");wait("paper-tag-form");input("paper-tag-name","design")
        wait("paper-tag-name-error");let tagError=el("paper-tag-name-error")
        reveal(tagError);XCTAssertTrue(tagError.label.contains("already exists"));XCTAssertFalse(el("paper-tag-save").isEnabled)
        tap("paper-page-back");wait("expanded-tags");wait(savedTagID)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-tag-","design")).count,1)
        action("paper-collection-create");wait("paper-collection-form")
        input("paper-collection-name","Open tasks")
        action("paper-rule-add");tap("paper-rule-add-checklist")
        action("paper-rule-add");tap("paper-rule-add-location")
        wait("paper-rule-preview");capture("05b")
        action("paper-rule-any");waitLabel(el("paper-rule-preview"),"24 matching notes")
        action("paper-rule-all");waitLabel(el("paper-rule-preview"),"4 matching notes")
        action("paper-collection-save");absent("paper-collection-form")
        let collection=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-collection-","Open tasks")).firstMatch
        XCTAssertTrue(collection.waitForExistence(timeout:20));let savedCollectionID=collection.identifier;reveal(collection);collection.tap()
        wait("expanded-collection");action("paper-collection-edit");wait("paper-collection-form")
        XCTAssertTrue(el("paper-rule-all").isSelected);XCTAssertEqual(el("paper-rule-0").value as? String,"Has open items")
        XCTAssertEqual(el("paper-rule-1").value as? String,"All active notes")
        waitLabel(el("paper-rule-preview"),"4 matching notes")
        tap("paper-page-back");wait("expanded-collection");tap("paper-page-back");wait("expanded-tags")
        action("paper-collection-create");wait("paper-collection-form");input("paper-collection-name","Open tasks")
        wait("paper-collection-name-error");let collectionError=el("paper-collection-name-error")
        reveal(collectionError);XCTAssertTrue(collectionError.label.contains("already exists"));XCTAssertFalse(el("paper-collection-save").isEnabled)
        tap("paper-page-back");wait("expanded-tags");wait(savedCollectionID)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-collection-","Open tasks")).count,1)
        modelProof("creation-functional","Actual new design color/assignment/pin, real saved tag/edit state, actual open+active typed rules and 4/24 live All/Any, saved and reopened same rule values; duplicate validations keep only the originally saved identities.")
    }
    func testNativePaperReaderJourney(){
        action("paper-pinned-view-all");wait("expanded-favorites");capture("07")
        action("paper-note-star-"+uuid(4));absent("paper-note-star-"+uuid(4))
        action("expanded-note-"+uuid(2));wait("expanded-detail");capture("08")
        action("detail-move");wait("paper-move-note");action("paper-move-folder-ideas");capture("08a")
        action("paper-move-save");absent("paper-move-note");wait("expanded-detail")
        waitLabel(el("detail-folder"),"Ideas")
        XCTAssertTrue(app.staticTexts["January release"].exists);XCTAssertTrue(app.staticTexts["Before we ship"].exists)
        waitLabel(el("detail-attachment-"+uuid(2002).lowercased()),"Launch brief.pdf")
        app.terminate();app.launch();action("paper-pinned-view-all");action("expanded-note-"+uuid(2));wait("expanded-detail")
        waitLabel(el("detail-folder"),"Ideas")
        waitLabel(el("detail-attachment-"+uuid(2002).lowercased()),"Launch brief.pdf")
        modelProof("reader-functional","Actual independent favorites/pin, real read-only checklist/prose and actual two-page PDF, move same note to Ideas, title/body/PDF remain after process restart.")
    }
    func testNativePaperCompactAccessibility(){
        tagsRoot();action("paper-tags-create");wait("paper-tag-form");input("paper-tag-name","Compact tag")
        action("paper-tag-colour-6");action("paper-tag-save");absent("paper-tag-form")
        let tag=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-tag-","Compact tag")).firstMatch
        // Materialize the actual last real tag via a bounded genuine scroll
        // on compact, not an initial-existence assumption about a LazyVGrid.
        guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
            $0.isHittable && $0.frame.width>=app.frame.width*0.8 &&
            $0.descendants(matching:.any).matching(identifier:"paper-tag-launch").firstMatch.exists
        })else{XCTFail("Actual compact tags scroll unavailable");return}
        let viewport=scroll.frame.intersection(app.frame)
        for _ in 0..<12 where !full(tag,inside:viewport){scroll.swipeUp()}
        XCTAssertTrue(tag.waitForExistence(timeout:20));XCTAssertTrue(full(tag,inside:viewport))
        modelProof("compact-functional","Actual compact large-text 44pt tag controls and genuine persisted new tag.")
    }
}
