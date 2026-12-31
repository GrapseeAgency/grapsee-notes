import XCTest
import UIKit

/// Actual native Batch A reference states only, independent fresh fixture
/// per workflow journey. Captures include the exact native display and OS.
final class PaperBatchAJourneyUITests:XCTestCase {
    private var app:XCUIApplication!
    private var diagnosticScreen="02a"
    private let work=[2,3,6,7,4,8]
    private let launch=[2,3,6,7]
    override func setUpWithError()throws{
        continueAfterFailure=false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Explicit native fixture restricted to disposable Simulator")
        #else
        app=XCUIApplication()
        app.launchArguments=["--paper-batch-a-fixture","-grapsee.appearance.style","paper"]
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
        if revealFirst{reveal(item)}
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
        field.typeText(value)
        // XCUI may initially observe only the first real keystroke while
        // UIKit commits the remaining typed text. Do not submit until the
        // same actual field has its complete exact value and keyboard.
        let typed=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            self.app.state == .runningForeground && field.exists && field.isEnabled &&
                field.value as? String == value && self.app.keyboards.firstMatch.exists
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[typed],timeout:15),.completed,"Actual complete typed value before Return: "+id)
        XCTAssertEqual(field.value as? String,value)
        // Actual native keyboard Done/Search submit, not a fake replacement.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:10))
        field.typeText("\n")
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
        XCTAssertEqual(field.value as? String,value)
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
        switch id{
        case "02a":
            guard el("expanded-create-folder").exists,!el("expanded-folder-covers").exists,el("create-folder-name").value as? String=="Garden",
                  el("paper-folder-cover-6").isSelected else{return "Wrong real creation draft/cover"}
            guard let scroll=primaryScroll("paper-folder-cover-6"),full(el("paper-folder-live-name"),inside:scroll,hit:false) else{return "Live Garden preview missing"}
            return controls((0..<8).map{"paper-folder-cover-"+String($0)}+["paper-folder-covers-all","paper-folder-location","paper-folder-pinned"],viewport:scroll)
                ?? controls(["save-folder"])
        case "02b":
            guard el("expanded-folder-covers").exists,!el("expanded-create-folder").exists,el("paper-folder-cover-6").isSelected,
                  el("paper-cover-segment-0").isSelected else{return "Wrong cover browser state"}
            guard let scroll=primaryScroll("paper-folder-cover-6") else{return "Actual cover grid scroll missing"}
            return controls((0..<9).map{"paper-folder-cover-"+String($0)}+["paper-cover-segment-0","paper-cover-segment-1","paper-cover-segment-2"],viewport:scroll)
                ?? controls(["paper-folder-cover-apply"])
        case "03","03a":
            let style=id=="03" ? "paper-folder-list":"paper-folder-grid"
            let other=id=="03" ? "paper-folder-grid":"paper-folder-list"
            let toggle=id=="03" ? "paper-folder-view-list":"paper-folder-view-grid"
            guard el(style).exists,!el(other).exists,el(toggle).isSelected,el("folder-page-title").label=="Work",
                  app.staticTexts["6 notes"].firstMatch.exists,el("folders-tab").isSelected else{return "Wrong folder/grid/list identity"}
            let ids=(id=="03" ? work:Array(work.prefix(4))).map{"paper-folder-note-"+uuid($0)}
            guard let scroll=primaryScroll(ids[0]),full(el("folder-page-title"),inside:scroll,hit:false) else{return "Actual folder heading clipped"}
            return controls(ids+["paper-folder-view-grid","paper-folder-view-list","paper-folder-note-sort"],viewport:scroll)
        case "04":
            guard el("expanded-search").exists,el("paper-search-discovery").exists,!el("paper-search-results").exists,
                  el("notes-tab").isSelected else{return "Wrong discovery route"}
            let expected=["images":14,"checklists":6,"scans":4,"recordings":3,"drawings":5,"files":9]
            for (k,v) in expected{
                if el("paper-search-type-"+k).label != k.capitalized+", "+String(v){return "Actual type count not ready: "+k}
            }
            guard let scroll=primaryScroll("paper-search-type-images") else{return "Actual discovery scroll missing"}
            return controls(["notes-tab"]) ?? controls(["product roadmap","weekend","garden sketches"].map{"paper-recent-search-"+$0}
                + expected.keys.map{"paper-search-type-"+$0}
                + ["paper-search-tag-launch","paper-search-tag-design","paper-search-tag-personal"],viewport:scroll)
        case "04a":
            guard el("expanded-search").exists,el("paper-search-results").exists,!el("paper-search-discovery").exists,
                  el("notes-tab").isSelected,el("search-input").value as? String=="launch",
                  el("paper-search-note-count").label=="4 notes",app.staticTexts["1 tag"].firstMatch.exists else{return "Wrong query/results identity"}
            let ids=launch.map{"expanded-note-"+uuid($0)}
            guard let scroll=primaryScroll(ids[0]) else{return "Actual result scroll missing"}
            return controls(["notes-tab"]) ?? controls(ids+["search-tag-launch"],viewport:scroll)
        default:return "Unknown Batch A route"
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
    private func createForm(){tap("folders-tab");wait("paper-folder-create");action("paper-folder-create");wait("expanded-create-folder")}
    private func gardenCard()->XCUIElement{
        let item=app.buttons.matching(NSPredicate(format:"label == %@", "Folder Garden, 0 notes")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:25));reveal(item)
        XCTAssertTrue(item.isHittable);XCTAssertEqual(item.value as? String,"Illustrated cover 7")
        return item
    }
    private func leaveActualPaperReader(title:String,returnMarker:String){
        wait("expanded-detail");wait("detail-title-resting")
        XCTAssertEqual(el("detail-title-resting").label,title,"Must open the exact selected real note")
        action("paper-page-back");wait(returnMarker);absent("expanded-detail")
    }
    func testNativePaperFoldersJourney(){
        createForm();input("create-folder-name","Garden");action("paper-folder-cover-6");capture("02a")
        action("paper-folder-covers-all");wait("expanded-folder-covers");capture("02b")
        action("paper-folder-cover-1");action("paper-page-back")
        wait("expanded-create-folder");XCTAssertEqual(el("create-folder-name").value as? String,"Garden")
        XCTAssertTrue(el("paper-folder-cover-6").isSelected)
        action("paper-folder-covers-all");action("paper-folder-cover-6");action("paper-folder-cover-apply")
        wait("expanded-create-folder");XCTAssertEqual(el("create-folder-name").value as? String,"Garden")
        XCTAssertTrue(el("paper-folder-cover-6").isSelected)
        action("save-folder");absent("expanded-create-folder")
        let original=gardenCard().identifier
        action("paper-folder-work");wait("paper-folder-list");capture("03")
        action("paper-folder-view-grid");wait("paper-folder-grid");capture("03a")
        action("paper-folder-view-list");action("paper-folder-note-sort")
        XCTAssertTrue(app.buttons["Title A–Z"].waitForExistence(timeout:10));app.buttons["Title A–Z"].tap()
        let a=el("paper-folder-note-"+uuid(8)),b=el("paper-folder-note-"+uuid(2))
        let ordered=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in a.exists && b.exists && a.frame.minY<b.frame.minY}),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[ordered],timeout:20),.completed)
        action("paper-folder-note-sort");app.buttons["Last edited"].tap()
        action("paper-folder-note-"+uuid(2));leaveActualPaperReader(title:"Product Roadmap",returnMarker:"paper-folder-list")
        action("paper-folder-back");wait("paper-folder-create")
        // Genuine nested folder creation, separate from reference state.
        action("paper-folder-create");input("create-folder-name","Nested research")
        action("paper-folder-location");action("paper-folder-parent-work")
        action("paper-folder-pinned");XCTAssertEqual(el("paper-folder-pinned").value as? String,"1")
        action("save-folder");absent("expanded-create-folder")
        app.terminate();app.launch();tap("folders-tab")
        XCTAssertEqual(gardenCard().identifier,original)
        action("paper-folder-work");wait("paper-folder-list")
        let sub=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-subfolder-","Nested research")).firstMatch
        XCTAssertTrue(sub.waitForExistence(timeout:20));reveal(sub);sub.tap()
        XCTAssertEqual(el("folder-page-title").label,"Nested research")
        action("paper-folder-detail-options")
        XCTAssertTrue(app.buttons["Unpin folder"].waitForExistence(timeout:20),"Actual saved pin property")
        proof("folder-functional","Native cover Cancel/Apply preserving draft title; actual Garden cover seven saved/reopened same ID; same Work notes list/grid/actual sort; actual nested location and pin survived process restart.")
    }
    func testNativePaperSearchJourney(){
        action("search-notes");wait("expanded-search");capture("04")
        input("search-input","launch");wait("paper-search-results");capture("04a")
        action("search-filter-notes");absent("search-tag-launch");XCTAssertEqual(el("paper-search-note-count").label,"4 notes")
        action("search-filter-tags");wait("search-tag-launch");absent("expanded-note-"+uuid(2))
        action("search-filter-all");wait("paper-search-note-count")
        action("expanded-note-"+uuid(2));leaveActualPaperReader(title:"Product Roadmap",returnMarker:"expanded-search");wait("paper-search-note-count")
        XCTAssertEqual(el("search-input").value as? String,"launch");XCTAssertEqual(el("paper-search-note-count").label,"4 notes")
        action("search-clear-query");wait("paper-search-discovery")
        action("paper-search-type-images");wait("paper-search-note-count");XCTAssertEqual(el("paper-search-note-count").label,"14 notes")
        action("paper-search-clear-type");wait("paper-search-discovery")
        action("paper-search-clear-history");absent("paper-recent-search-launch");absent("paper-recent-search-product roadmap")
        tap("paper-page-back")
        app.terminate();app.launch();action("search-notes");wait("paper-search-discovery")
        XCTAssertFalse(el("paper-recent-search-launch").exists);XCTAssertFalse(el("paper-recent-search-product roadmap").exists)
        proof("search-functional","Actual type counts/search four launch notes and tag, scope changes, actual note detail/Back query, image filter, stored history clear surviving process restart.")
    }
    // Noncanonical, separate real persisted fixture. Do not call capture()
    // here: different attachment counts must not replace either reference.
    func testNativePaperSearchDistinctCountsJourney(){
        diagnosticScreen="search-distinct"
        app.terminate()
        app.launchArguments.append("--paper-batch-a-search-distinct-fixture")
        app.launch();wait("new-note")
        var evidence:[String]=[]
        action("search-notes");wait("paper-search-discovery")

        func diagnostic(_ stage:String){
            XCTAssertEqual(app.state,.runningForeground)
            XCTAssertLessThan(app.frame.width,app.frame.height)
            let png=XCUIScreen.main.screenshot().pngRepresentation
            XCTAssertNotNil(UIImage(data:png)?.cgImage,"Actual native diagnostic PNG")
            let a=XCTAttachment(data:png,uniformTypeIdentifier:"public.png")
            a.name="diagnostic-paper-search-distinct-"+stage;a.lifetime = .keepAlways;add(a)
            let h=XCTAttachment(string:"NONCANONICAL actual native hierarchy\n"+app.debugDescription)
            h.name="diagnostic-paper-search-distinct-"+stage+"-hierarchy";h.lifetime = .keepAlways;add(h)
        }
        func selectType(_ kind:String,_ expected:[Int]){
            let category="paper-search-type-"+kind
            target(category)
            let label=el(category).label
            XCTAssertEqual(label,kind.capitalized+", "+String(expected.count))
            diagnostic(kind+"-discovery")
            tap(category);wait("paper-search-results");wait("paper-search-note-count")
            XCTAssertEqual(el("paper-search-note-count").label,"\(expected.count) notes")
            XCTAssertEqual(el("paper-search-clear-type").label,"Clear "+kind.capitalized+" filter")
            evidence.append(label+" -> "+el("paper-search-note-count").label)
            diagnostic(kind+"-results")
        }
        func collectExactRows(_ expected:[Int]){
            let wanted=Set(expected.map{"expanded-note-"+uuid($0)})
            let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.width>=app.frame.width*0.8 &&
                    $0.descendants(matching:.any).matching(identifier:"paper-search-note-count").firstMatch.exists
            })
            guard let scroll else{XCTFail("Missing actual Search result scroll");return}
            for _ in 0..<22 where !el("paper-search-clear-type").isHittable{
                scroll.swipeDown()
            }
            target("paper-search-clear-type")
            var observed=Set<String>()
            for _ in 0..<22{
                XCTAssertEqual(app.state,.runningForeground)
                XCTAssertTrue(el("paper-search-results").exists)
                // One native accessibility snapshot per physical materialization;
                // do not infer result IDs from a count or fabricated UI state.
                guard let tree=try? scroll.snapshot() else{XCTFail("No actual Search accessibility snapshot");return}
                func rows(_ node:any XCUIElementSnapshot)->[String]{
                    var found:[String]=[]
                    if node.elementType == .button && node.identifier.hasPrefix("expanded-note-"){found.append(node.identifier)}
                    for child in node.children{found.append(contentsOf:rows(child))}
                    return found
                }
                let current=rows(tree)
                XCTAssertEqual(current.count,Set(current).count,"Duplicate live result rows")
                XCTAssertTrue(Set(current).isSubset(of:wanted),"Unexpected actual Search note identity")
                observed.formUnion(current)
                if observed==wanted{break}
                scroll.swipeUp()
            }
            XCTAssertEqual(observed,wanted,"Every distinct expected note must materialize")
            evidence.append("Actual unique note IDs: "+observed.sorted().joined(separator:","))
            // Return to the real header using actual scroll gestures.
            for _ in 0..<22 where !el("paper-search-clear-type").isHittable{
                scroll.swipeDown()
            }
            target("paper-search-clear-type")
        }

        let images=work+Array(106...113)
        selectType("images",images)
        // First row is the exact original note, with both actual PNG files and
        // the imported WAV. Verify the real selected reader and image preview.
        action("expanded-note-"+uuid(2));wait("expanded-detail");wait("detail-title-resting")
        XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
        wait("detail-rich-line-0")
        let body=el("detail-rich-line-0")
        XCTAssertTrue(body.value as? String == "The launch date is 15 January." || body.label == "The launch date is 15 January.",
                      "Actual original note body")
        let attachments=[(10000,"Sample image.png"),(10005,"Second sample image.png"),(10006,"Imported audio.wav")]
        for (id,file) in attachments{
            let row="detail-attachment-"+uuid(id).lowercased()
            target(row);XCTAssertTrue(el(row).label.contains(file),file)
        }
        action("detail-attachment-"+uuid(10005).lowercased())
        wait("paper-attachment-title");XCTAssertEqual(el("paper-attachment-title").label,"Second sample image.png")
        wait("paper-attachment-image");XCTAssertTrue(full(el("paper-attachment-image"),hit:false),"Actual second PNG is rendered")
        XCTAssertEqual(el("paper-attachment-position").label,"2 of 2")
        diagnostic("second-image-preview")
        target("paper-attachment-parent");XCTAssertTrue(el("paper-attachment-parent").label.contains("Product Roadmap"))
        diagnostic("second-image-parent")
        action("paper-attachment-back");wait("expanded-detail")
        action("paper-page-back");wait("paper-search-results");absent("expanded-detail")
        XCTAssertEqual(el("paper-search-note-count").label,"14 notes")
        collectExactRows(images)
        action("paper-search-clear-type");wait("paper-search-discovery")

        selectType("recordings",[111,112,113])
        absent("expanded-note-"+uuid(2)) // Imported WAV must not be a recording.
        collectExactRows([111,112,113])
        action("paper-search-clear-type");wait("paper-search-discovery")

        let files=[2]+Array(115...123)
        selectType("files",files)
        // The imported audio is discoverable under Files and still opens
        // the same original note, never a duplicate result or another note.
        action("expanded-note-"+uuid(2));wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
        let imported="detail-attachment-"+uuid(10006).lowercased()
        target(imported);XCTAssertTrue(el(imported).label.contains("Imported audio.wav"))
        action("paper-page-back");wait("paper-search-results");absent("expanded-detail")
        XCTAssertEqual(el("paper-search-note-count").label,"10 notes")
        collectExactRows(files)
        action("paper-search-clear-type");wait("paper-search-discovery")

        // Actual independent store survives relaunch with no phantom
        // recording or new note count.
        app.terminate();app.launch();wait("new-note")
        action("search-notes");wait("paper-search-discovery")
        for (kind,count) in [("images",14),("recordings",3),("files",10)]{
            let category="paper-search-type-"+kind
            target(category);XCTAssertEqual(el(category).label,kind.capitalized+", "+String(count))
        }
        proof("search-distinct-counts","Actual separate 24-note fixture with two different PNGs on original Product Roadmap and genuine imported WAV file; original reader and second rendered image identity verified. All three exact native result sets, discovery labels and post-relaunch counts verified. "+evidence.joined(separator:"\n"))
    }
    /** The compact native LazyVGrid materializes cells only after real
     * scroll input. Do not wait on an off-screen ID before scrolling or
     * substitute another cell. Actual target remains >=44pt and hittable. */
    private func compactMaterialize(_ item:XCUIElement,routeMarker:String){
        wait(routeMarker)
        XCTAssertFalse(app.keyboards.firstMatch.exists,"Expected actual compact scroll without keyboard")
        guard let scroll=app.scrollViews.allElementsBoundByIndex.filter({$0.isHittable && $0.frame.width>=app.frame.width*0.8 && $0.frame.height>44}).max(by:{$0.frame.height<$1.frame.height}) else{
            XCTFail("Actual compact primary scroll not reachable on "+routeMarker);return
        }
        for attempt in 0..<16{
            let viewport=scroll.frame.intersection(app.frame)
            if item.exists{
                if full(item,inside:viewport) && item.frame.width>=43.99 && item.frame.height>=43.99{return}
                if item.frame.midY<viewport.midY{scroll.swipeDown()}else{scroll.swipeUp()}
            }else{
                // Search forward first; a previously scrolled returning
                // form may start lower, so also traverse back if necessary.
                if attempt<8{scroll.swipeUp()}else{scroll.swipeDown()}
            }
            Thread.sleep(forTimeInterval:0.18)
        }
        XCTFail("Exact actual compact cell did not materialize as a full 44pt target on "+routeMarker)
    }
    func testNativePaperCompactAccessibility(){
        createForm();input("create-folder-name","Compact Garden")
        action("paper-folder-covers-all")
        let cover=el("paper-folder-cover-6")
        compactMaterialize(cover,routeMarker:"expanded-folder-covers");action("paper-folder-cover-6")
        XCTAssertTrue(cover.isSelected);action("paper-folder-cover-apply")
        wait("expanded-create-folder");XCTAssertEqual(el("create-folder-name").value as? String,"Compact Garden")
        compactMaterialize(cover,routeMarker:"expanded-create-folder");XCTAssertTrue(cover.isSelected)
        action("save-folder");absent("expanded-create-folder");wait("paper-folder-create")
        let saved=app.buttons.matching(NSPredicate(format:"label == %@","Folder Compact Garden, 0 notes")).firstMatch
        compactMaterialize(saved,routeMarker:"paper-folder-create")
        XCTAssertEqual(saved.value as? String,"Illustrated cover 7")
        tap("notes-tab");action("search-notes");input("search-input","launch")
        action("search-filter-notes");action("expanded-note-"+uuid(2));wait("expanded-detail");wait("detail-title-resting");XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
        proof("compact-functional","Actual compact large-text 44pt controls, lazy scroll materialization of exact cover 7, preserved selected choice/name and actual persisted folder card, real search opens exact original note; not canonical screenshots.")
    }
}
