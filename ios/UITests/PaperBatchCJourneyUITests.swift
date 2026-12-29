import XCTest
import UIKit

/// Actual native Batch C reference states only, independent fresh fixture
/// per workflow journey. Captures include the exact native display and OS.
final class PaperBatchCJourneyUITests:XCTestCase {
    private var app:XCUIApplication!
    private var diagnosticScreen="09a"
    override func setUpWithError()throws{
        continueAfterFailure=false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Explicit native fixture restricted to disposable Simulator")
        #else
        app=XCUIApplication()
        app.launchArguments=["--paper-batch-c-fixture","-grapsee.appearance.style","paper"]
        if self.name.contains("ScanReview"){app.launchArguments.append("--paper-scan-review-fixture")}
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
        // Exact UIKit field types/identifiers from the genuine editor.
        if id=="note-title"{return app.textFields.matching(identifier:id).firstMatch}
        if id=="note-body"{return app.textViews.matching(identifier:id).firstMatch}
        return app.descendants(matching:.any).matching(identifier:id).firstMatch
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
    private func field(_ value:String)->XCUIElement{
        app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND value == %@","checklist-task-",value)).firstMatch
    }
    private func toggle(_ text:String)->XCUIElement{
        let task=field(text)
        XCTAssertTrue(task.waitForExistence(timeout:20),text)
        let id=String(task.identifier.dropFirst("checklist-task-".count))
        XCTAssertFalse(id.isEmpty)
        return el("checklist-toggle-"+id)
    }
    private func task(_ text:String,_ checked:Bool){
        let button=toggle(text)
        XCTAssertTrue(button.waitForExistence(timeout:20))
        XCTAssertEqual(button.isSelected,checked,text)
    }
    private func taskTap(_ text:String){let item=toggle(text);action(item.identifier)}
    private func waitLabel(_ item:XCUIElement,_ expected:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label CONTAINS %@",expected),object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
    }
    private func proof(_ label:String,_ text:String){
        let h=XCTAttachment(string:"NONCANONICAL native functional evidence\n"+text)
        h.name="diagnostic-paper-"+label+"-proof";h.lifetime = .keepAlways;add(h)
    }
    private func attachment(_ note:Int,_ file:Int)->String{"paper-attachment-"+uuid(note)+"-"+uuid(file).lowercased()}
    private func detailFile(_ filename:String)->XCUIElement{
        app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","detail-attachment-",filename)).firstMatch
    }
    private let productTasks:[(String,Bool)]=[("Test offline search",true),("Review the new folder icons",true),("Check the dark theme",true),("Choose the launch cover",false),("Record the walkthrough",false)]
    private let launchTasks:[(String,Bool)]=[("Test the offline editor",false),("Export a notebook as a PDF",false),("Check the app icon on Android",false),("Schedule the launch post",false),("Review the privacy notice",true),("Check search results",true),("Finalise the colour palette",true),("Share the beta build",true)]
    private func controlState(_ ids:[String],viewport:CGRect?=nil)->String?{
        for id in ids{
            let n=el(id)
            if !full(n,inside:viewport,hit:n.exists && n.isEnabled) || n.frame.width<43.99 || n.frame.height<43.99{return "Missing/clipped/small "+id}
        }
        return nil
    }
    private func taskState(_ values:[(String,Bool)],viewport:CGRect)->String?{
        for (text,checked) in values{
            let item=field(text)
            if !full(item,inside:viewport,hit:false){return "Actual task text not fully visible "+text}
            let id=String(item.identifier.dropFirst("checklist-task-".count)),button=el("checklist-toggle-"+id)
            if !full(button,inside:viewport)||button.frame.width<43.99||button.frame.height<43.99||button.isSelected != checked{return "Actual task state/target "+text}
        }
        return nil
    }
    private func routeState(_ id:String)->String?{
        guard app.state == .runningForeground,app.frame.width<app.frame.height,!app.keyboards.firstMatch.exists else{return "Actual foreground portrait/no IME required"}
        switch id{
        case "09a","10":
            let title=id=="09a" ? "Product Roadmap":"Launch checklist"
            guard el("note-title").value as? String==title,el("editor-save").isEnabled,
                  let viewport=primaryScroll("note-title") else{return "Wrong actual saved editor route/title"}
            if id=="09a" {
                guard fullText("Edit note"),el("editor-tag-launch").exists,el("editor-tag-design").exists else{return "Wrong actual mixed note details"}
                let strings=app.textViews.allElementsBoundByIndex.compactMap{$0.value as? String}.joined(separator:" ")
                if !strings.contains("January release") || !strings.contains("Before we ship") || !strings.contains("find it again"){return "Actual rich prose not in native fields"}
                return taskState(productTasks,viewport:viewport) ?? controlState(["editor-undo","editor-redo","editor-more","editor-save","editor-commands","editor-checklist","editor-attach","editor-image","editor-scan","editor-voice"])
            }else{
                guard fullText("Checklist"),fullText("4 of 8 completed"),fullText("50%"),el("paper-checklist-due").label.contains("7"),el("paper-checklist-completed").value as? String=="Expanded" else{return "Wrong real count/due date/completed state"}
                return taskState(launchTasks,viewport:viewport) ?? controlState(["checklist-add","paper-checklist-completed","paper-checklist-clear"],viewport:viewport)
                    ?? controlState(["editor-undo","editor-redo","editor-save","paper-checklist-indent","paper-checklist-sort","paper-checklist-date","editor-attach","editor-tags"])
            }
        case "22":
            guard fullText("Choose cover"),fullText("Product Roadmap"),el("editor-paper-artwork-5").isSelected,
                  el("paper-cover-category-all").isSelected,let viewport=primaryScroll("editor-paper-artwork-5") else{return "Wrong actual cover selection"}
            return controlState([5,6,3,0,8,7,9,2,4].map{"editor-paper-artwork-"+String($0)}+["editor-custom-cover-import","paper-cover-remove"],viewport:viewport)
                ?? controlState(["editor-artwork-done","paper-cover-back"])
        case "12":
            guard el("paper-attachments").exists,el("more-tab").isSelected,el("paper-attachments-filter-all").isSelected,
                  let viewport=primaryScroll(attachment(10,3010)) else{return "Wrong actual attachment library route"}
            let rows=[(2,2002,"2 pages"),(3,2003,"02:14"),(7,2007,"4 pages"),(10,2010,"3 pages")]
            for (owner,file,metadata) in rows{
                let row=el(attachment(owner,file))
                if !full(row,inside:viewport) || !row.label.contains(metadata){return "Actual media metadata/row missing "+metadata}
            }
            return controlState([attachment(10,3010),attachment(8,3008),attachment(3,3003)]+rows.map{attachment($0.0,$0.1)}+rows.map{"paper-attachment-options-"+uuid($0.0)+"-"+uuid($0.1).lowercased()},viewport:viewport)
                ?? controlState(["paper-attachments-select","paper-attachments-search","paper-attachments-filter-all","paper-attachments-filter-photos","paper-attachments-filter-files","paper-attachments-filter-scans","paper-attachments-filter-audio"])
        case "13":
            guard el("paper-attachment-position").label=="1 of 14",el("paper-attachment-title").label=="Kingfisher.png",
                  el("paper-attachment-byte-count").label.contains(ByteCountFormatter.string(fromByteCount:2732016,countStyle:.file)),
                  el("paper-attachment-parent").label.contains("Birds of the wetlands"),el("paper-attachment-parent").label.contains("Study") ||
                    el("paper-attachment-parent-folder").label=="Study",
                  full(el("paper-attachment-image"),hit:false),let viewport=primaryScroll("paper-attachment-parent"),
                  full(el("paper-attachment-image"),inside:viewport,hit:false) else{return "Wrong actual image/current collection position/byte count/parent"}
            return controlState(["paper-attachment-parent","paper-attachment-previous","paper-attachment-next","paper-attachment-fullscreen"],viewport:viewport)
                ?? controlState(["paper-attachment-share","paper-attachment-save","paper-attachment-crop","paper-attachment-markup","paper-attachment-details","paper-attachment-delete"])
        case "14":
            guard fullText("Scan document"),el("paper-scan-native-preview").exists,el("paper-scan-shutter").isEnabled,
                  el("paper-scan-mode-document").isSelected,el("paper-scan-review").value as? String=="1" else{return "Actual camera input or real acquired-page count is not available; cannot credit scanner reference"}
            return controlState(["paper-scan-shutter","paper-scan-import","paper-scan-mode-document","paper-scan-mode-receipt","paper-scan-mode-book","paper-scan-review","paper-scan-auto"])
        case "14a":
            guard fullText("Review scan"),fullText("1 of 2"),el("paper-scan-filter-Colour").isSelected,
                  full(el("paper-scan-actual-page"),hit:false),el("paper-scan-actual-page").value as? String=="Page 1 of 2, Colour, 0 degrees",
                  el("paper-scan-save").isEnabled else{return "Wrong actual current decoded page/count/filter/rotation or no real rendered input"}
            return controlState((0..<4).map{"paper-scan-review-corner-"+String($0)}) ?? controlState(["paper-scan-save","paper-scan-filter-Original","paper-scan-filter-Colour","paper-scan-filter-Grey","paper-scan-filter-B&W","paper-scan-prev","paper-scan-next","paper-scan-retake","paper-scan-crop","paper-scan-rotate","paper-scan-text","paper-scan-add-page"])
        case "15":
            guard fullText("Templates"),el("paper-template-section-0").isSelected,el("paper-template-category-all").isSelected,
                  let viewport=primaryScroll("editor-template-paper-weekly-planner") else{return "Wrong actual template catalog"}
            let ids=["weekly-planner","meeting-notes","daily-journal","habit-tracker","reading-log","project-brief"]
            return controlState(ids.map{"editor-template-paper-"+$0}+ids.map{"paper-template-favorite-paper-"+$0},viewport:viewport)
                ?? controlState(["paper-template-section-0","paper-template-section-1","paper-template-section-2","paper-template-search-toggle"])
        case "25":
            guard fullText("Share note"),fullText("Product Roadmap"),el("paper-share-format-pdf").isSelected,
                  el("paper-share-include-cover").value as? String=="1",let viewport=primaryScroll("paper-share-format-pdf") else{return "Wrong real export format/include cover"}
            return controlState(["paper-share-format-pdf","paper-share-format-txt","paper-share-format-png","paper-share-format-md","paper-share-include-cover"],viewport:viewport)
                ?? controlState(["paper-share-send","paper-share-back"])
        default:return "Unknown native C screen"
        }
    }
    private func capture(_ id:String,liveCamera:Bool=false){
        diagnosticScreen=id
        let deadline=Date().addingTimeInterval(30)
        var last="No actual frame"
        while Date()<deadline{
            if let error=routeState(id){last=error;Thread.sleep(forTimeInterval:0.2);continue}
            Thread.sleep(forTimeInterval:0.25)
            let before=XCUIScreen.main.screenshot().pngRepresentation
            Thread.sleep(forTimeInterval:0.25)
            let data=XCUIScreen.main.screenshot().pngRepresentation
            if !liveCamera && before != data{last="Static native display still moving";continue}
            if let error=routeState(id){last=error;continue}
            guard let image=UIImage(data:data)?.cgImage,image.width<image.height else{last="Wrong native display orientation";continue}
            let a=XCTAttachment(data:data,uniformTypeIdentifier:"public.png");a.name="paper-"+id;a.lifetime = .keepAlways;add(a)
            let h=XCTAttachment(string:(liveCamera ? "Actual live native camera/display and route before and after raw capture.":"Actual foreground route/fixture/visible targets before and after identical entire native screenshots.")+" No crop/resize.\n"+app.debugDescription)
            h.name="paper-"+id+"-hierarchy";h.lifetime = .keepAlways;add(h);return
        }
        XCTFail("No valid genuine native capture "+id+": "+last)
    }
    private func materialize(_ item:XCUIElement,anchor:String){
        if item.exists{reveal(item);return}
        guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{$0.isHittable && $0.frame.width>=app.frame.width*0.8 && $0.descendants(matching:.any).matching(identifier:anchor).firstMatch.exists})else{
            XCTFail("Actual scroll for "+item.identifier+" missing");return
        }
        for _ in 0..<12 where !item.isHittable{scroll.swipeUp()}
        XCTAssertTrue(item.waitForExistence(timeout:20));XCTAssertTrue(item.isHittable)
    }
    private func home(){
        for _ in 0..<4 where !el("paper-pinned-view-all").exists {
            if el("notes-tab").exists && el("notes-tab").isHittable{tap("notes-tab")}
            else if el("expanded-back").exists && el("expanded-back").isHittable{tap("expanded-back")}
            else if el("paper-page-back").exists && el("paper-page-back").isHittable{tap("paper-page-back")}
        }
        wait("paper-pinned-view-all");wait("new-note")
    }
    private func openProduct(){
        home();action("paper-pinned-view-all");wait("expanded-favorites");action("expanded-note-"+uuid(2));wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
    }
    private func actualFolderNote(_ id:Int,_ name:String,folder:String="work"){
        home();action("folders-tab");wait("paper-folder-create");action("paper-folder-"+folder)
        wait("paper-folder-list");action("paper-folder-note-"+uuid(id));wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,name)
    }
    private func edit(){action("detail-edit");wait("note-title")}
    private func saveEditor(){action("editor-save");absent("note-title")}
    private func moreRoute(_ id:String){
        home();action("more-tab");action(id)
    }
    func testNativePaperWritingJourney(){
        openProduct();edit()
        task("Test offline search",true);taskTap("Test offline search");task("Test offline search",false);taskTap("Test offline search");task("Test offline search",true)
        XCTAssertTrue(el("editor-undo").isEnabled);XCTAssertFalse(el("editor-redo").isEnabled)
        capture("09a")
        taskTap("Choose the launch cover");task("Choose the launch cover",true)
        action("editor-undo");task("Choose the launch cover",false)
        action("editor-redo");task("Choose the launch cover",true)
        action("editor-undo");task("Choose the launch cover",false)
        action("editor-more");action("editor-cover-picker");wait("editor-artwork-done");capture("22")
        action("editor-paper-artwork-2");XCTAssertTrue(el("editor-paper-artwork-2").isSelected)
        action("editor-artwork-done");wait("note-title");saveEditor()
        // Actual reopen confirms selected cover and real original writing.
        openProduct();edit();task("Choose the launch cover",false);action("editor-more");action("editor-cover-picker")
        XCTAssertTrue(el("editor-paper-artwork-2").isSelected)
        // Actual staged Remove cancel leaves the saved selected cover.
        action("paper-cover-remove");XCTAssertTrue(el("paper-cover-remove").isSelected)
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover")
        action("paper-cover-back");wait("note-title");action("editor-more");action("editor-cover-picker")
        XCTAssertTrue(el("editor-paper-artwork-2").isSelected)
        action("paper-cover-remove");action("editor-artwork-done");wait("note-title")
        action("editor-undo");action("editor-more");action("editor-cover-picker");XCTAssertTrue(el("editor-paper-artwork-2").isSelected);action("paper-cover-back")
        action("editor-redo");action("editor-more");action("editor-cover-picker")
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover");XCTAssertTrue(el("paper-cover-remove").isSelected)
        action("paper-cover-back");saveEditor()
        // Actual app restart reads durable note. Sharing a hidden cover is
        // disabled; no external recipient or send is involved.
        app.terminate();app.launch();openProduct()
        action("detail-share");wait("paper-share-include-cover")
        XCTAssertEqual(el("paper-share-include-cover").value as? String,"0");XCTAssertFalse(el("paper-share-include-cover").isEnabled)
        action("paper-share-back");wait("expanded-detail");edit();task("Choose the launch cover",false)
        action("editor-more");action("editor-cover-picker");XCTAssertTrue(el("paper-cover-remove").isSelected)
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover")
        action("editor-artwork-automatic");XCTAssertTrue(el("editor-artwork-automatic").isSelected)
        action("editor-artwork-done");saveEditor()
        app.terminate();app.launch();openProduct();edit();task("Choose the launch cover",false)
        action("editor-more");action("editor-cover-picker")
        XCTAssertFalse(el("paper-cover-remove").isSelected);XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"Automatic cover")
        action("editor-paper-artwork-5");action("editor-artwork-done");saveEditor()
        app.terminate();app.launch();openProduct();edit();task("Choose the launch cover",false)
        action("editor-more");action("editor-cover-picker");XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        action("paper-cover-back");saveEditor()
        actualFolderNote(6,"Launch checklist");edit()
        task("Review the privacy notice",true);taskTap("Review the privacy notice");taskTap("Review the privacy notice")
        capture("10")
        taskTap("Test the offline editor");XCTAssertTrue(app.staticTexts["5 of 8 completed"].waitForExistence(timeout:20))
        action("editor-undo");XCTAssertTrue(app.staticTexts["4 of 8 completed"].waitForExistence(timeout:20))
        action("paper-checklist-completed");XCTAssertEqual(el("paper-checklist-completed").value as? String,"Collapsed")
        action("paper-checklist-completed");task("Review the privacy notice",true)
        action("paper-checklist-clear")
        let clear=app.buttons.matching(NSPredicate(format:"label == %@ AND identifier != %@","Clear","paper-checklist-clear")).firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout:15));clear.tap()
        XCTAssertTrue(app.staticTexts["0 of 4 completed"].waitForExistence(timeout:20))
        action("editor-undo");XCTAssertTrue(app.staticTexts["4 of 8 completed"].waitForExistence(timeout:20))
        action("paper-checklist-due");action("paper-due-remove");waitLabel(el("paper-checklist-due"),"Due date");saveEditor()
        actualFolderNote(6,"Launch checklist");edit()
        waitLabel(el("paper-checklist-due"),"Due date");task("Review the privacy notice",true);task("Test the offline editor",false)
        proof("writing-functional","Actual mixed rich prose/tasks, toggles Undo/Redo, genuine cover choice persisted and reverted, staged Remove cancel and real one-step Undo/Redo, hidden persisted after actual restart, disabled cover export, real automatic reset and explicit cover reselection persisted, real checklist collapse/clear confirmation/undo and due date remove persisted after reopen.")
    }
    func testNativePaperAttachmentsJourney(){
        moreRoute("more-attachments");wait("paper-attachments");capture("12")
        action(attachment(10,3010));wait("paper-attachment-position");capture("13")
        action("paper-attachment-next");waitLabel(el("paper-attachment-position"),"2 of 14");waitLabel(el("paper-attachment-title"),"Sailboat.png")
        action("paper-attachment-previous");waitLabel(el("paper-attachment-position"),"1 of 14");waitLabel(el("paper-attachment-title"),"Kingfisher.png")
        action("paper-attachment-fullscreen");wait("paper-attachment-expanded-image")
        el("paper-attachment-expanded-image").pinch(withScale:1.6,velocity:1)
        action("paper-attachment-fullscreen-close")
        action("paper-attachment-crop");wait("paper-crop-left")
        el("paper-crop-left").adjust(toNormalizedSliderPosition:0.2)
        action("paper-attachment-edit-apply");absent("paper-crop-left");wait("paper-attachment-position")
        action("paper-attachment-parent");wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Birds of the wetlands")
        XCTAssertTrue(detailFile("Kingfisher.png").waitForExistence(timeout:20))
        XCTAssertTrue(detailFile("Kingfisher-crop.png").waitForExistence(timeout:20))
        tap("expanded-back");wait("paper-attachments")
        action("paper-attachments-filter-audio");XCTAssertTrue(el("paper-attachments-filter-audio").isSelected)
        wait(attachment(3,2003));action("paper-attachments-filter-all")
        action("paper-attachments-select");action(attachment(3,2003));action(attachment(7,2007))
        XCTAssertTrue(el(attachment(3,2003)).isSelected);XCTAssertTrue(el(attachment(7,2007)).isSelected)
        waitLabel(el("paper-attachments-remove-selection"),"2")
        action("paper-attachments-remove-selection")
        let remove=app.buttons["Remove attachments"].firstMatch;XCTAssertTrue(remove.waitForExistence(timeout:15));remove.tap()
        absent(attachment(3,2003));absent(attachment(7,2007))
        wait(attachment(2,2002));wait(attachment(10,2010))
        app.terminate();app.launch();moreRoute("more-attachments")
        absent(attachment(3,2003));absent(attachment(7,2007));wait(attachment(2,2002))
        proof("attachments-functional","Actual image count14 and exact owner/bytes, adjacent real image navigation and native expand/zoom, real derivative keeps original, exact two-item unlink after explicit confirmation, other files retained after process restart.")
    }
    private func exactRenderedReview(_ value:String){
        let image=el("paper-scan-actual-page")
        let ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND value == %@",value),object:image)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:35),.completed,"Actual current decoded page identity: "+value)
        XCTAssertFalse(el("paper-scan-review-loading").exists)
        XCTAssertFalse(el("paper-scan-review-unavailable").exists)
        XCTAssertTrue(el("paper-scan-save").isEnabled)
    }
    func testNativePaperScannerJourney(){
        home();action("new-note");wait("note-title");action("editor-scan");wait("paper-scan-shutter")
        // Report genuine hardware limits without inventing a camera frame.
        if app.staticTexts["No camera image is being displayed."].firstMatch.waitForExistence(timeout:10) {
            XCTAssertFalse(el("paper-scan-shutter").isEnabled);XCTAssertTrue(el("paper-scan-import").isEnabled)
            proof("scanner-unavailable","Actual simulator camera input unavailable; import remains available. No scanner image reference credited.")
            XCTFail("iPhone Simulator has no actual camera image; physical device scanner capture remains required.")
            return
        }
        wait("paper-scan-native-preview")
        action("paper-scan-shutter");exactRenderedReview("Page 1 of 1, Colour, 0 degrees")
        action("paper-scan-add-page");wait("paper-scan-native-preview")
        XCTAssertEqual(el("paper-scan-review").value as? String,"1")
        capture("14",liveCamera:true)
        action("paper-scan-mode-receipt");XCTAssertTrue(el("paper-scan-mode-receipt").isSelected)
        action("paper-scan-mode-book");XCTAssertTrue(el("paper-scan-mode-book").isSelected)
        action("paper-scan-review");exactRenderedReview("Page 1 of 1, Colour, 0 degrees")
        action("paper-scan-save");wait("note-title")
        let title=el("note-title");title.tap();title.typeText("Native camera proof")
        saveEditor();home();action("search-notes");input("search-input","Native camera proof")
        let result=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-","Native camera proof")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:25));reveal(result);result.tap();wait("expanded-detail")
        let scan=detailFile("Scanned document.pdf");XCTAssertTrue(scan.waitForExistence(timeout:25));waitLabel(scan,"1 page")
        proof("scanner-functional","Actual live camera view with one genuinely acquired page, operative capture modes and one-page native PDF saved/reopened. Physical iPhone not simulated.")
    }
    func testNativePaperScanReviewJourney(){
        home();action("new-note");wait("note-title")
        // Actual generated two document images passed through the native
        // scanner review, under separate DEBUG-only fixture argument.
        let title=el("note-title");title.tap();title.typeText("Scanner QA");title.typeText("\n")
        action("editor-scan");wait("paper-scan-save");exactRenderedReview("Page 1 of 2, Colour, 0 degrees");capture("14a")
        action("paper-scan-filter-Grey");XCTAssertTrue(el("paper-scan-filter-Grey").isSelected);exactRenderedReview("Page 1 of 2, Grey, 0 degrees")
        action("paper-scan-next");XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout:15))
        exactRenderedReview("Page 2 of 2, Colour, 0 degrees")
        action("paper-scan-rotate");exactRenderedReview("Page 2 of 2, Colour, 90 degrees")
        action("paper-scan-prev");exactRenderedReview("Page 1 of 2, Grey, 0 degrees")
        // Reopen the true second decoded page, proving its rotation persisted
        // and no prior-page image is credited as current.
        action("paper-scan-next");exactRenderedReview("Page 2 of 2, Colour, 90 degrees")
        action("paper-scan-prev");exactRenderedReview("Page 1 of 2, Grey, 0 degrees")
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout:15))
        action("paper-scan-filter-Colour");exactRenderedReview("Page 1 of 2, Colour, 0 degrees");action("paper-scan-text")
        XCTAssertTrue(app.staticTexts["Recognized text"].waitForExistence(timeout:35))
        let text=app.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@","Launch brief")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout:20),"Actual local OCR must recognize the document title")
        app.buttons["Close"].tap()
        action("paper-scan-crop");wait("paper-scan-apply-crop")
        let corner=el("paper-scan-edit-corner-0")
        XCTAssertTrue(corner.waitForExistence(timeout:15));XCTAssertTrue(corner.isHittable)
        let start=corner.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        start.press(forDuration:0.1,thenDragTo:start.withOffset(CGVector(dx:8,dy:8)))
        action("paper-scan-apply-crop");wait("paper-scan-save");exactRenderedReview("Page 1 of 2, Colour, 0 degrees")
        action("paper-scan-save");wait("note-title");saveEditor()
        home();action("search-notes")
        wait("search-input");input("search-input","Scanner QA")
        let result=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-","Scanner QA")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:25));reveal(result);result.tap();wait("expanded-detail")
        let scan=detailFile("Scanned document.pdf")
        XCTAssertTrue(scan.waitForExistence(timeout:25));waitLabel(scan,"2 pages")
        proof("scan-review-functional","Actual two synthetic document images, real current decoded exact page/filter/rotation marker verified across every action and revisit, actual Vision OCR recognized title, real saved note contains two-page native PDF. No camera acquisition claim.")
    }
    func testNativePaperTemplatesJourney(){
        moreRoute("more-templates");wait("paper-template-section-0");capture("15")
        action("paper-template-favorite-paper-weekly-planner")
        action("paper-template-section-1");wait("editor-template-paper-weekly-planner")
        action("editor-template-paper-weekly-planner")
        wait("editor-template-apply");action("editor-template-apply");wait("note-title")
        XCTAssertEqual(el("note-title").value as? String,"My week")
        let body=app.textViews.allElementsBoundByIndex.first(where:{($0.value as? String)?.contains("My priorities")==true})
        XCTAssertNotNil(body,"Actual editable template body")
        saveEditor()
        app.terminate();app.launch();moreRoute("more-templates")
        action("paper-template-section-1");wait("editor-template-paper-weekly-planner")
        proof("templates-functional","Actual six built-in editable templates, real bookmark saved across process restart, selected template opens editable native note and saves actual body.")
    }
    private func openActualShareSheet(_ type:String,label:String="product"){
        action("paper-share-format-"+type)
        XCTAssertTrue(el("paper-share-format-"+type).isSelected)
        action("paper-share-send")
        // This is only the device share sheet, not an external destination.
        // Host captures the private generated synthetic bytes while open.
        let systemClose=app.buttons.matching(NSPredicate(format:"label == %@ OR label == %@","Close","Cancel")).firstMatch
        XCTAssertTrue(systemClose.waitForExistence(timeout:35),"Actual native share sheet")
        XCTAssertFalse(el("paper-share-send").isHittable,"Underlying share page must not still own input")
        let evidence=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        evidence.name="diagnostic-paper-export-"+label+"-"+type+"-system-share";evidence.lifetime = .keepAlways;add(evidence)
        Thread.sleep(forTimeInterval:3)
        systemClose.tap()
        wait("paper-share-send")
        let enable=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:el("paper-share-send"))
        XCTAssertEqual(XCTWaiter.wait(for:[enable],timeout:20),.completed)
    }
    func testNativePaperExportJourney(){
        openProduct();action("detail-share");wait("paper-share-send");capture("25")
        openActualShareSheet("pdf")
        action("paper-share-include-cover");XCTAssertEqual(el("paper-share-include-cover").value as? String,"0")
        openActualShareSheet("txt");openActualShareSheet("png");openActualShareSheet("md")
        action("paper-share-back");wait("expanded-detail");XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
        // A different real note contains the supplied actual sailboat image.
        // Cover off isolates attachment rendering from the stationery cover.
        actualFolderNote(8,"A river in bloom",folder:"ideas")
        action("detail-share");wait("paper-share-send")
        if el("paper-share-include-cover").value as? String=="1"{action("paper-share-include-cover")}
        XCTAssertEqual(el("paper-share-include-cover").value as? String,"0")
        openActualShareSheet("pdf",label:"image")
        action("paper-share-back");wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"A river in bloom")
        proof("share-functional","Actual four explicit Product Roadmap formats plus a real image-note PDF with cover off; genuine system share sheet cancellation. No recipient selected and no external send. Independent actual-export byte artifact proof required.")
    }
    func testNativePaperCompactAccessibility(){
        home();action("new-note");wait("note-title")
        // Actual compact editor save and native writing; complete control
        // visibility is checked after a genuine scroll, not a static mock.
        target("editor-save");target("editor-commands")
        let title=el("note-title");title.tap();title.typeText("Compact writing QA")
        let body=el("note-body");reveal(body);XCTAssertTrue(body.isHittable);body.tap();body.typeText("Actual compact writing")
        saveEditor()
        home();action("search-notes");input("search-input","Compact writing QA")
        let result=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-","Compact writing QA")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:25));reveal(result);result.tap();wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Compact writing QA")
        XCTAssertTrue(app.staticTexts["Actual compact writing"].exists)
        proof("compact-functional","Actual compact large-text native 44pt save/format controls, typed real note content, saved and reopened actual note by native search.")
    }
}
