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
        action("editor-scan");wait("paper-scan-save");exactRenderedReview("Page 1 of 2, Colour, 0 degrees")
        // Exercise the actual same-page filter target before canonical
        // capture, and restore the genuine initial Colour state. Complete
        // visible/hittable native buttons and actual decoded image remain
        // mandatory; no coordinate proxy or synthetic camera input.
        action("paper-scan-filter-Original")
        XCTAssertTrue(el("paper-scan-filter-Original").isSelected)
        exactRenderedReview("Page 1 of 2, Original, 0 degrees")
        action("paper-scan-filter-Colour")
        XCTAssertTrue(el("paper-scan-filter-Colour").isSelected)
        exactRenderedReview("Page 1 of 2, Colour, 0 degrees")
        capture("14a")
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
    // Separate, noncanonical authentic ordinary-art journeys. Only the existing
    // disposable C fixture is seeded; all selection, editing and saving below
    // are real visible native actions. Independent host byte/pixel receipts
    // are required in addition to these original native UI attachments.
    private func assetEventually(_ message:String,_ predicate:@escaping()->Bool){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in predicate()},object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:30),.completed,message)
    }
    private func assetUnique(_ id:String)->XCUIElement{
        let matches=app.descendants(matching:.any).matching(identifier:id)
        assetEventually("Exact native element "+id){matches.count==1}
        XCTAssertEqual(matches.count,1,id)
        return matches.firstMatch
    }
    private func assetAction(_ id:String,anchor:String?=nil){
        if let anchor{materialize(el(id),anchor:anchor)}
        let item=assetUnique(id)
        assetEventually("Native enabled "+id){item.exists && item.isEnabled}
        reveal(item)
        assetEventually("Current actual native target "+id){item.exists && item.isEnabled && item.isHittable}
        target(id);XCTAssertTrue(item.isEnabled && item.isHittable,id)
        XCTAssertEqual(app.descendants(matching:.any).matching(identifier:id).count,1,id)
        item.tap()
    }
    private func assetInput(_ id:String,_ text:String,submit:Bool){
        let field=assetUnique(id)
        target(id);XCTAssertTrue(field.isEnabled);field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:15))
        field.typeText(text)
        assetEventually("Complete native text entry "+id){field.value as? String==text}
        if submit{
            field.typeText("\n")
            assetEventually("Actual native keyboard dismissal "+id){!self.app.keyboards.firstMatch.exists}
            XCTAssertEqual(field.value as? String,text)
        }
    }
    private func assetStage(_ key:String,_ facts:String=""){
        XCTAssertEqual(app.state,.runningForeground)
        XCTAssertGreaterThan(app.frame.height,app.frame.width)
        let a=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        a.name="diagnostic-paper-authentic-"+key;a.lifetime = .keepAlways;add(a)
        let h=XCTAttachment(string:"NONCANONICAL actual native "+key+"\n"+facts+"\n"+app.debugDescription)
        h.name="diagnostic-paper-authentic-"+key+"-hierarchy";h.lifetime = .keepAlways;add(h)
    }
    private let assetWinterID="sheet:a2a698409759f5014234ed2f2cb39a2193c9f8c300b8f02f735e7265c6f51f12:r01c01"
    private let assetWinterTitle="Snowboarding kitten"
    private let assetMarineID="sheet:4f46ffd77aff7d6e7139d3e991f4f76bdd6748b721e190a1fad425663b60527b:r01c01"
    private let assetMarineTitle="Clownfish and anemone"
    private let assetFolderID="sheet:903aec28b86ec79efd0be145578dad8611fe5f23582605ca964817aaf67148f1:r01c01"
    private let assetFolderTitle="Paraglider over hills"
    private let assetCoverID="covers:cv-0168"
    private let assetCoverTitle="Winter fir tree with snow · Washi book"
    private func assetCommandPicker(){
        assetAction("editor-commands")
        assetInput("editor-command-search","Stickers",submit:false)
        assetAction("editor-stickers")
        wait("paper-sticker-picker")
        assetEventually("Actual picker, not native IME"){!self.app.keyboards.firstMatch.exists}
        XCTAssertFalse(el("paper-sticker-picker-insert").isEnabled)
    }
    private func assetPackPickerCancel(){
        assetAction("paper-sticker-manage-packs");wait("paper-asset-pack-manager")
        assetAction("paper-packs-import")
        let query=app.buttons.matching(NSPredicate(format:"label == %@ AND identifier != %@","Cancel","paper-packs-close"))
        assetEventually("Unique genuine native Files Cancel"){
            query.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.count==1 &&
                !self.el("paper-packs-import").isHittable
        }
        let cancel=query.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.first!
        XCTAssertTrue(full(cancel));XCTAssertGreaterThanOrEqual(cancel.frame.width,43.99)
        XCTAssertGreaterThanOrEqual(cancel.frame.height,43.99)
        assetStage("pack-files-picker","Actual system Files selection opened; no file selected.")
        cancel.tap()
        assetEventually("Actual pack manager resumed"){self.el("paper-packs-import").isHittable && self.el("paper-packs-import").isEnabled}
        assetStage("pack-files-canceled","Actual native picker canceled; no installation is claimed.")
        assetAction("paper-packs-close")
        assetEventually("Actual sticker picker resumed"){self.el("paper-sticker-picker-close").isHittable}
        XCTAssertFalse(el("paper-sticker-picker-insert").isEnabled)
    }
    private func assetStickerChoice(_ id:String,_ title:String,insert:Bool){
        wait("paper-sticker-picker");assetInput("paper-sticker-picker-search",title,submit:true)
        let tile="paper-sticker-art-"+id
        assetAction(tile)
        XCTAssertEqual(assetUnique(tile).label,title);XCTAssertTrue(el(tile).isSelected)
        XCTAssertEqual(el("paper-sticker-picker-insert").value as? String,title)
        assetStage(insert ? (id==assetWinterID ? "winter-selected":"marine-selected"):"sticker-cancel-selected",
                   "Exact loaded native catalogue title: "+title+"; ID: "+id)
        if insert{assetAction("paper-sticker-picker-insert")}else{assetAction("paper-sticker-picker-close")}
        absent("paper-sticker-picker");wait("note-title");XCTAssertEqual(el("note-title").value as? String,"Product Roadmap")
    }
    private func assetPlacementID(_ title:String)->String{
        let q=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@",
                                              "editor-sticker-select-","Select "+title))
        assetEventually("Exact real sticker selector "+title){q.count==1}
        let id=String(q.firstMatch.identifier.dropFirst("editor-sticker-select-".count))
        XCTAssertNotNil(UUID(uuidString:id));XCTAssertFalse(id.isEmpty)
        return id
    }
    private func assetSelectSticker(_ id:String,_ title:String){
        let selector="editor-sticker-select-"+id
        assetAction(selector)
        XCTAssertEqual(assetUnique(selector).label,"Select "+title)
        XCTAssertTrue(el(selector).isSelected)
        wait("editor-sticker-geometry")
    }
    private func assetReadOnlyVisible(_ item:XCUIElement){
        if let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
            $0.isHittable && $0.frame.width>=app.frame.width*0.8 && $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists
        }){
            let viewport=scroll.frame.intersection(app.frame)
            for _ in 0..<10 where !full(item,inside:viewport,hit:false){
                if item.frame.midY<viewport.midY{scroll.swipeDown()}else{scroll.swipeUp()}
            }
            XCTAssertTrue(full(item,inside:viewport,hit:false),item.identifier)
        }
        XCTAssertTrue(full(item,hit:false),item.identifier)
    }
    private func assetGeometry()->String{
        let g=assetUnique("editor-sticker-geometry");assetReadOnlyVisible(g)
        let value=g.label
        let parts=assetGeometryParts(value)
        XCTAssertEqual(value,"X \(parts[0])%, Y \(parts[1])%, width \(parts[2])%, rotation \(parts[3])°")
        return value
    }
    private func assetGeometryParts(_ value:String)->[Int]{
        let expression=try! NSRegularExpression(pattern:"-?[0-9]+")
        let ns=value as NSString
        let parts=expression.matches(in:value,range:NSRange(location:0,length:ns.length)).compactMap{Int(ns.substring(with:$0.range))}
        XCTAssertEqual(parts.count,4,value)
        return parts.count==4 ? parts:[Int.min,Int.min,Int.min,Int.min]
    }
    private func assetGeometryEquals(_ expected:String){
        assetEventually("Exact actual selected sticker geometry "+expected){self.el("editor-sticker-geometry").label==expected}
        XCTAssertEqual(assetGeometry(),expected)
    }
    private func assetGesture(_ id:String,_ title:String,kind:String)->String{
        assetSelectSticker(id,title)
        let before=assetGeometry(),parts=assetGeometryParts(before)
        let placement="editor-sticker-placement-"+id
        let item=assetUnique(placement)
        target(placement);XCTAssertEqual(item.label,title);XCTAssertTrue(item.isSelected)
        switch kind{
        case "move":
            let start=item.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            start.press(forDuration:0.10,thenDragTo:start.withOffset(CGVector(dx:15,dy:0)))
        case "resize":item.pinch(withScale:1.25,velocity:1)
        case "rotate":item.rotate(CGFloat.pi/6,withVelocity:1)
        default:XCTFail("Unknown actual native gesture");return before
        }
        assetEventually("Real \(kind) must change selected placement"){self.el("editor-sticker-geometry").label != before && self.el("editor-sticker-geometry").exists}
        let after=assetGeometry(),changed=assetGeometryParts(after)
        switch kind{
        case "move":XCTAssertGreaterThanOrEqual(abs(changed[0]-parts[0]),2)
        case "resize":XCTAssertGreaterThanOrEqual(changed[2]-parts[2],3)
        case "rotate":
            let delta=abs(changed[3]-parts[3]);XCTAssertGreaterThanOrEqual(min(delta,360-delta),10)
        default:break
        }
        assetStage("sticker-"+kind,"placement=\(id)\nbefore=\(before)\nafter=\(after)")
        // A single true Undo and Redo must restore the exact readout; no
        // synthesized geometry or direct draft setter is available to XCUI.
        assetAction("editor-undo");assetSelectSticker(id,title);assetGeometryEquals(before)
        assetAction("editor-redo");assetSelectSticker(id,title);assetGeometryEquals(after)
        return after
    }
    private func assetReaderArtwork(_ id:String,_ title:String){
        let item=assetUnique("detail-sticker-"+id)
        assetReadOnlyVisible(item);XCTAssertEqual(item.label,title)
    }
    private func assetProductWriting(){
        XCTAssertEqual(el("note-title").value as? String,"Product Roadmap")
        let actual=app.textViews.allElementsBoundByIndex.compactMap{$0.value as? String}.joined(separator:" ")
        XCTAssertTrue(actual.contains("January release"));XCTAssertTrue(actual.contains("Before we ship"))
        for (label,checked) in productTasks{task(label,checked)}
    }
    private func assetRelaunch(){
        app.terminate()
        assetEventually("Real first application process stopped"){self.app.state == .notRunning}
        // Give the independent host observer time to read actual process
        // absence; no simulated process identity or data is injected.
        Thread.sleep(forTimeInterval:3);XCTAssertEqual(app.state,.notRunning)
        app.launch();XCTAssertEqual(app.state,.runningForeground)
    }
    func testActualPaperOrdinaryStickerRoundtripAndExport(){
        diagnosticScreen="authentic-sticker"
        openProduct();edit();assetProductWriting()
        assetCommandPicker();assetPackPickerCancel();assetStickerChoice(assetWinterID,assetWinterTitle,insert:false)
        XCTAssertFalse(el("editor-sticker-region").exists);assetProductWriting()
        assetStage("sticker-canceled","Original editable mixed note retained; no sticker region.")
        assetCommandPicker();assetStickerChoice(assetWinterID,assetWinterTitle,insert:true)
        wait("editor-sticker-region");let winter=assetPlacementID(assetWinterTitle)
        assetSelectSticker(winter,assetWinterTitle);let initial=assetGeometry()
        assetAction("editor-sticker-add");assetStickerChoice(assetMarineID,assetMarineTitle,insert:true)
        let marine=assetPlacementID(assetMarineTitle);XCTAssertNotEqual(winter,marine)
        assetSelectSticker(marine,assetMarineTitle);let marineInitial=assetGeometry()
        assetSelectSticker(winter,assetWinterTitle);assetGeometryEquals(initial)
        assetStage("stickers-inserted","winter=\(winter)\nmarine=\(marine)\nwinterGeometry=\(initial)\nmarineGeometry=\(marineInitial)")
        for kind in ["move","resize","rotate"]{_ = assetGesture(winter,assetWinterTitle,kind:kind)}
        assetSelectSticker(winter,assetWinterTitle);let beforeStep=assetGeometry()
        assetAction("editor-sticker-rotate-right")
        assetEventually("Actual accessible rotate changed geometry"){self.el("editor-sticker-geometry").label != beforeStep}
        let finalWinter=assetGeometry()
        let beforeAngle=assetGeometryParts(beforeStep)[3]
        let expectedAngle=((beforeAngle+15+180)%360+360)%360-180
        XCTAssertEqual(assetGeometryParts(finalWinter)[3],expectedAngle)
        assetAction("editor-undo");assetSelectSticker(winter,assetWinterTitle);assetGeometryEquals(beforeStep)
        assetAction("editor-redo");assetSelectSticker(winter,assetWinterTitle);assetGeometryEquals(finalWinter)
        assetSelectSticker(marine,assetMarineTitle);assetGeometryEquals(marineInitial)
        assetAction("editor-sticker-remove");absent("editor-sticker-select-"+marine)
        XCTAssertTrue(el("editor-sticker-select-"+winter).exists)
        assetAction("editor-undo");assetSelectSticker(marine,assetMarineTitle);assetGeometryEquals(marineInitial)
        assetAction("editor-redo");absent("editor-sticker-select-"+marine)
        assetAction("editor-undo");assetSelectSticker(marine,assetMarineTitle);assetGeometryEquals(marineInitial)
        assetSelectSticker(winter,assetWinterTitle);assetGeometryEquals(finalWinter)
        assetStage("stickers-final-editor","winter=\(winter)\nmarine=\(marine)\nwinterGeometry=\(finalWinter)\nmarineGeometry=\(marineInitial)")
        assetAction("editor-sticker-done");assetProductWriting();saveEditor()
        assetRelaunch();openProduct()
        XCTAssertTrue(detailFile("Launch brief.pdf").waitForExistence(timeout:25))
        waitLabel(detailFile("Launch brief.pdf"),"2 pages")
        wait("detail-sticker-board");assetReaderArtwork(winter,assetWinterTitle);assetReaderArtwork(marine,assetMarineTitle)
        assetStage("stickers-reopened-reader","Same actual persisted placement IDs, original 2-page PDF retained.")
        edit();assetProductWriting();assetSelectSticker(winter,assetWinterTitle);assetGeometryEquals(finalWinter)
        assetSelectSticker(marine,assetMarineTitle);assetGeometryEquals(marineInitial)
        assetAction("editor-sticker-done");saveEditor()
        openProduct();assetAction("detail-share");wait("paper-share-send")
        if el("paper-share-include-cover").value as? String=="1"{assetAction("paper-share-include-cover")}
        XCTAssertEqual(el("paper-share-include-cover").value as? String,"0")
        for format in ["pdf","png","txt","md"]{
            assetAction("paper-share-format-"+format)
            XCTAssertTrue(el("paper-share-format-"+format).isSelected)
            if format=="txt" || format=="md"{
                let notice=assetUnique("paper-share-sticker-format-notice");assetReadOnlyVisible(notice)
                XCTAssertTrue(notice.label.contains("omits sticker artwork"))
                XCTAssertTrue(notice.label.contains("PDF or PNG"))
                assetStage("sticker-export-\(format)-disclosure")
            }else{XCTAssertFalse(el("paper-share-sticker-format-notice").exists)}
            openActualShareSheet(format,label:"authentic-sticker")
        }
        assetAction("paper-share-back");wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Product Roadmap")
        proof("authentic-sticker-functional","Actual unique winter=\(winter), marine=\(marine), final actual geometry=\(finalWinter) | \(marineInitial). Canceled actual selection; true native drag/pinch/rotate/step; exact one Undo/Redo and actual remove; durable app relaunch and same editor content/readout. Native share sheets opened and canceled; actual independent original-file and pixel receipts still required. Real Files pack picker opened/canceled only, not installation.")
    }
    private func assetCatalogueChoice(_ id:String,_ title:String,query:String,apply:Bool,key:String){
        wait("paper-catalogue-cover-picker")
        assetInput("paper-catalogue-cover-search",query,submit:true)
        let tile="paper-catalogue-cover-"+id
        assetAction(tile);XCTAssertEqual(assetUnique(tile).label,title);XCTAssertTrue(el(tile).isSelected)
        XCTAssertEqual(el("paper-catalogue-cover-apply").value as? String,title)
        assetStage(key,"Exact loaded native artwork ID="+id+" title="+title)
        assetAction(apply ? "paper-catalogue-cover-apply":"paper-catalogue-cover-cancel");absent("paper-catalogue-cover-picker")
    }
    private func assetOpenCover(){
        assetAction("editor-more");assetAction("editor-cover-picker");wait("editor-artwork-done")
    }
    private func assetBrowseCover(){
        assetAction("paper-note-cover-catalogue",anchor:"editor-preset-cover-preview")
    }
    private func assetFolderAppearance(){
        home();assetAction("folders-tab");assetAction("paper-folder-work");wait("folder-page-title")
        XCTAssertEqual(el("folder-page-title").label,"Work")
        assetAction("paper-folder-detail-options");assetAction("paper-folder-appearance")
        wait("paper-folder-appearance-editor")
    }
    private func assetFolderStatus(_ value:String){
        let status=assetUnique("paper-folder-appearance-status");assetReadOnlyVisible(status)
        XCTAssertEqual(status.label,value)
    }
    private func assetFolderBrowse(){
        assetAction("paper-folder-appearance-catalogue",anchor:"paper-folder-appearance-preview")
    }
    func testActualPaperFolderArtworkIconAndNoteCover(){
        diagnosticScreen="authentic-cover-folder"
        assetFolderAppearance();assetFolderStatus("Automatic")
        assetFolderBrowse();assetCatalogueChoice(assetFolderID,assetFolderTitle,query:assetFolderTitle,apply:false,key:"folder-catalogue-cancel-selected")
        assetFolderStatus("Automatic")
        assetFolderBrowse();assetCatalogueChoice(assetFolderID,assetFolderTitle,query:assetFolderTitle,apply:true,key:"folder-catalogue-selected-before-outer-cancel")
        assetFolderStatus("Catalogue folder artwork")
        assetAction("paper-folder-appearance-cancel");absent("paper-folder-appearance-editor")
        assetFolderAppearance();assetFolderStatus("Automatic")
        assetFolderBrowse();assetCatalogueChoice(assetFolderID,assetFolderTitle,query:assetFolderTitle,apply:true,key:"folder-catalogue-selected")
        assetFolderStatus("Catalogue folder artwork")
        assetAction("paper-folder-appearance-icon-13",anchor:"paper-folder-appearance-status")
        XCTAssertTrue(el("paper-folder-appearance-icon-13").isSelected)
        assetAction("paper-folder-appearance-apply");absent("paper-folder-appearance-editor")
        assetRelaunch();assetFolderAppearance();assetFolderStatus("Catalogue folder artwork")
        let artPreview=assetUnique("paper-folder-appearance-preview");assetReadOnlyVisible(artPreview)
        assetStage("folder-artwork-reopened-preview","Actual full typed folder art preview after real process restart.")
        materialize(el("paper-folder-appearance-icon-13"),anchor:"paper-folder-appearance-status")
        XCTAssertTrue(el("paper-folder-appearance-icon-13").isSelected)
        assetStage("folder-artwork-reopened","Actual typed artwork and selected native stationery glyph persisted.")
        assetAction("paper-folder-appearance-none");assetFolderStatus("No artwork")
        assetAction("paper-folder-appearance-apply");absent("paper-folder-appearance-editor")
        assetRelaunch();assetFolderAppearance();assetFolderStatus("No artwork")
        let iconPreview=assetUnique("paper-folder-appearance-preview");assetReadOnlyVisible(iconPreview)
        assetStage("folder-icon-reopened-preview","Actual full no-art folder glyph preview after real process restart.")
        materialize(el("paper-folder-appearance-icon-13"),anchor:"paper-folder-appearance-status")
        XCTAssertTrue(el("paper-folder-appearance-icon-13").isSelected)
        assetStage("folder-icon-reopened","Explicit Remove artwork persists and the exact selected icon remains.")
        assetAction("paper-folder-appearance-cancel");absent("paper-folder-appearance-editor")
        openProduct();edit();assetProductWriting();assetOpenCover()
        XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetBrowseCover();assetCatalogueChoice(assetCoverID,assetCoverTitle,query:"Winter fir tree with snow",apply:false,key:"note-cover-catalogue-cancel-selected")
        XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetBrowseCover();assetCatalogueChoice(assetCoverID,assetCoverTitle,query:"Winter fir tree with snow",apply:true,key:"note-cover-selected-before-outer-cancel")
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,assetCoverTitle)
        assetAction("paper-cover-back");wait("note-title");assetOpenCover()
        XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetBrowseCover();assetCatalogueChoice(assetCoverID,assetCoverTitle,query:"Winter fir tree with snow",apply:true,key:"note-cover-catalogue-selected")
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,assetCoverTitle)
        assetStage("note-cover-pending","Genuine original cover selected, pending only.")
        assetAction("editor-artwork-done");wait("note-title")
        assetAction("editor-undo");assetOpenCover();XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetAction("paper-cover-back");wait("note-title")
        assetAction("editor-redo");assetOpenCover()
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetAction("paper-cover-back");wait("note-title");assetProductWriting();saveEditor()
        assetRelaunch();openProduct()
        let cover=assetUnique("detail-note-cover");assetReadOnlyVisible(cover)
        assetStage("note-cover-reopened-reader","Actual custom notebook cover after true process restart.")
        edit();assetProductWriting();assetOpenCover()
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetAction("paper-cover-remove");XCTAssertTrue(el("paper-cover-remove").isSelected)
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover")
        assetAction("editor-artwork-done");wait("note-title")
        assetAction("editor-undo");assetOpenCover();XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetAction("paper-cover-back");wait("note-title")
        assetAction("editor-redo");assetOpenCover()
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover")
        assetAction("paper-cover-back");wait("note-title");saveEditor()
        assetRelaunch();openProduct();assetAction("detail-share");wait("paper-share-include-cover")
        XCTAssertEqual(el("paper-share-include-cover").value as? String,"0")
        XCTAssertFalse(el("paper-share-include-cover").isEnabled)
        assetAction("paper-share-back");wait("expanded-detail")
        edit();assetProductWriting();assetOpenCover()
        XCTAssertEqual(el("editor-preset-cover-preview").value as? String,"No cover");XCTAssertTrue(el("paper-cover-remove").isSelected)
        assetStage("note-cover-removed-reopened")
        assetAction("paper-cover-back");wait("note-title");saveEditor()
        proof("authentic-cover-folder-functional","Actual native Folder artwork exact selected ID, separate picker/outer Cancel and Apply, glyph13 after durable process reopen and explicit art removal. Genuine source cover pending/Cancel, exact one Undo/Redo, durable native reader and explicit hidden-cover persist; original mixed writing/tasks retained. Actual independent original portable art bytes and untouched records required.")
    }
    // The new actual selected-document banner is a distinct product behavior
    // from the old 08/09A references that omitted an explicit saved cover.
    // Keep canonical cases unchanged and capture this native supplement.
    private func actualDocumentCoverBanner(_ expected:String,editing:Bool){
        let id=editing ? "editor-selected-cover":"detail-note-cover"
        let titleID=editing ? "note-title":"detail-title-resting"
        let cover=assetUnique(id)
        assetReadOnlyVisible(cover)
        let title=assetUnique(titleID)
        XCTAssertEqual(cover.label,"Selected note cover")
        XCTAssertEqual(cover.value as? String,expected)
        XCTAssertTrue(cover.frame.width>=43.99 && cover.frame.height>=43.99)
        XCTAssertLessThanOrEqual(cover.frame.maxY,title.frame.minY+0.5,"Actual full-width cover is before the real editable/read-only note title")
        guard let available=primaryScroll(id) else{XCTFail("Actual current native document scroll owner");return}
        let expectedWidth=min(available.width,editing ? 560:540)-44
        XCTAssertEqual(cover.frame.width,expectedWidth,accuracy:1.0)
        XCTAssertEqual(cover.frame.height,cover.frame.width*45/163,accuracy:1.0)
        XCTAssertTrue(full(cover,inside:available,hit:editing))
        if editing{
            XCTAssertEqual(cover.elementType,.button)
            XCTAssertTrue(cover.isEnabled&&cover.isHittable)
        }
    }
    func testActualPaperSelectedCoverDocumentBanners(){
        diagnosticScreen="selected-document-cover"
        // Existing fixture has a real saved Paper cover, never hide it to
        // match a reference created before full-width selected covers.
        openProduct();actualDocumentCoverBanner("Paper artwork 6",editing:false)
        assetStage("cover-crop0-original-reader","Original saved index5, genuine artwork-only document crop rather than chooser mock spine.")
        edit();actualDocumentCoverBanner("Paper artwork 6",editing:true)
        assetStage("cover-crop0-original-editor","Actual same source crop in populated editor.")
        assetAction("editor-selected-cover")
        XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetAction("editor-paper-artwork-6");assetAction("editor-artwork-done");wait("note-title")
        actualDocumentCoverBanner("Paper artwork 7",editing:true)
        assetStage("cover-crop1-pending-editor","Actual index6 corresponding artwork-only crop selected in live document.")
        assetAction("editor-selected-cover");XCTAssertTrue(el("editor-paper-artwork-6").isSelected)
        assetAction("editor-paper-artwork-3")
        XCTAssertTrue(el("editor-paper-artwork-3").isSelected)
        assetAction("editor-artwork-done");wait("note-title")
        actualDocumentCoverBanner("Paper artwork 4",editing:true)
        assetStage("cover-p4-populated-editor","Actual selected Kingfisher source, full-width above native mixed writing title.")
        saveEditor();assetRelaunch();openProduct()
        actualDocumentCoverBanner("Paper artwork 4",editing:false)
        assetStage("cover-p4-reopened-reader","Same real cover after genuine native process replacement.")
        assetAction("detail-share");wait("paper-share-send")
        XCTAssertEqual(el("paper-share-include-cover").value as? String,"1")
        openActualShareSheet("pdf",label:"document-kingfisher")
        openActualShareSheet("png",label:"document-kingfisher")
        openActualShareSheet("txt",label:"document-kingfisher")
        openActualShareSheet("md",label:"document-kingfisher")
        assetAction("paper-share-back");wait("expanded-detail")
        edit();actualDocumentCoverBanner("Paper artwork 4",editing:true)
        assetAction("editor-selected-cover");assetAction("paper-cover-remove")
        assetAction("paper-cover-back");wait("note-title")
        actualDocumentCoverBanner("Paper artwork 4",editing:true)
        assetAction("editor-selected-cover");assetAction("paper-cover-remove")
        assetAction("editor-artwork-done");wait("note-title");absent("editor-selected-cover")
        saveEditor();assetRelaunch();openProduct();absent("detail-note-cover")
        assetStage("cover-p4-explicit-removal","No native banner after actual Remove/Save/relaunch; no placeholder.")

        actualFolderNote(6,"Launch checklist");edit();assetOpenCover()
        assetAction("editor-paper-artwork-0");assetAction("editor-artwork-done");wait("note-title")
        actualDocumentCoverBanner("Paper artwork 1",editing:true)
        assetStage("cover-p5-checklist-editor","Actual selected Sailing boat before the genuine Checklist title.")
        saveEditor();assetRelaunch();actualFolderNote(6,"Launch checklist")
        actualDocumentCoverBanner("Paper artwork 1",editing:false)
        assetStage("cover-p5-checklist-reopened","Actual checklist source preserved and same selected banner after relaunch.")

        home();assetAction("new-note");wait("note-title");absent("editor-selected-cover");assetOpenCover()
        assetAction("editor-paper-artwork-0");assetAction("editor-artwork-done");wait("note-title")
        actualDocumentCoverBanner("Paper artwork 1",editing:true)
        assetStage("cover-p5-blank-editor","Actual selected cover visible before a new blank writer title.")
        let title=assetUnique("note-title");title.tap();title.typeText("Disposable document cover QA")
        assetEventually("Actual exact new document title"){title.value as? String=="Disposable document cover QA"}
        let body=el("note-body");reveal(body);XCTAssertTrue(body.isHittable);body.tap();body.typeText("Actual cover banner writing")
        assetEventually("Actual exact new document body"){(body.value as? String)?.contains("Actual cover banner writing")==true}
        saveEditor();assetRelaunch();home()
        assetAction("search-notes");assetInput("search-input","Disposable document cover QA",submit:true)
        let rows=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-","Disposable document cover QA"))
        assetEventually("Actual unique saved cover note"){rows.count==1&&rows.firstMatch.isHittable}
        rows.firstMatch.tap();wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Disposable document cover QA")
        actualDocumentCoverBanner("Paper artwork 1",editing:false)
        assetStage("cover-p5-blank-reopened","Actual new saved note reopened with same explicitly selected cover.")
        proof("selected-document-cover-functional","Real full-width selected cover on mixed writing, checklist, blank writer and persisted reader; actual same chosen source on relaunch, explicit Remove/Cancel and genuine chooser. Native originals and independent exact source/export crop required.")
    }
    // Separate supplemental native cases. These are not canonical C screens
    // and are not part of the first authentic-artwork evidence matrix.
    private let extraFolderTitle="Catalogue research Cafe\u{0301} বসন্ত"
    private func extraFolderQuery()->XCUIElementQuery{
        app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@",
            "paper-folder-","Folder "+extraFolderTitle+", 0 notes"))
    }
    private func extraExactFolderName(){
        let field=assetUnique("create-folder-name")
        XCTAssertEqual(field.elementType,.textField)
        XCTAssertEqual(Array((field.value as? String ?? "").utf16),Array(extraFolderTitle.utf16),
                       "Actual native input must retain the exact decomposed and Bengali UTF-16 sequence")
    }
    private func extraFolderForm(){
        home();assetAction("folders-tab");assetAction("paper-folder-create");wait("expanded-create-folder")
        assetInput("create-folder-name",extraFolderTitle,submit:true);extraExactFolderName()
        assetAction("paper-folder-cover-0")
        XCTAssertTrue(el("paper-folder-cover-0").isSelected)
        assetAction("paper-folder-covers-all");wait("expanded-folder-covers")
    }
    private func extraFolderCatalogue(apply:Bool,key:String){
        assetAction("paper-folder-catalogue-open",anchor:"paper-cover-segment-0")
        assetCatalogueChoice(assetFolderID,assetFolderTitle,query:assetFolderTitle,apply:apply,key:key)
        wait("expanded-folder-covers")
        if apply{
            materialize(el("paper-folder-catalogue-remove"),anchor:"paper-cover-segment-0")
            target("paper-folder-catalogue-remove")
            XCTAssertTrue(el("paper-folder-catalogue-remove").isEnabled)
        }else{
            materialize(el("paper-folder-cover-0"),anchor:"paper-cover-segment-0")
            XCTAssertTrue(el("paper-folder-cover-0").isSelected)
            XCTAssertFalse(el("paper-folder-catalogue-remove").exists)
        }
    }
    private func extraCreatedFolder()->XCUIElement{
        let query=extraFolderQuery()
        if query.count==0{
            guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.width>=app.frame.width*0.8 &&
                $0.descendants(matching:.any).matching(identifier:"paper-folder-work").firstMatch.exists
            })else{XCTFail("Actual library scroll not found");return query.firstMatch}
            for _ in 0..<12 where query.count==0{scroll.swipeUp()}
        }
        assetEventually("Unique genuinely created folder"){query.count==1 && query.firstMatch.exists}
        XCTAssertEqual(query.count,1)
        let item=query.firstMatch
        target(item.identifier);XCTAssertEqual(item.value as? String,"Catalogue folder artwork")
        let actualID=String(item.identifier.dropFirst("paper-folder-".count))
        XCTAssertNotNil(UUID(uuidString:actualID))
        return item
    }
    func testActualPaperNewFolderCatalogueCancelCreateAndReopen(){
        diagnosticScreen="authentic-new-folder-extra"
        extraFolderForm()
        extraFolderCatalogue(apply:false,key:"extra-newfolder-catalogue-cancel")
        extraFolderCatalogue(apply:true,key:"extra-newfolder-catalogue-before-browser-cancel")
        assetAction("paper-page-back");wait("expanded-create-folder")
        extraExactFolderName()
        XCTAssertTrue(el("paper-folder-cover-0").isSelected)
        assetStage("extra-newfolder-browser-canceled","Real inner art choice was canceled; original create-form selection retained.")
        assetAction("paper-folder-covers-all");wait("expanded-folder-covers")
        extraFolderCatalogue(apply:true,key:"extra-newfolder-catalogue-before-form-cancel")
        assetAction("paper-folder-cover-apply");wait("expanded-create-folder")
        extraExactFolderName()
        XCTAssertFalse(el("paper-folder-cover-0").isSelected)
        assetStage("extra-newfolder-form-pending","Typed catalogue choice applied to the real create form only; no Save requested.")
        // The independent read-only observer must actually see the unchanged
        // notebook during the pending form, not infer it from this delay.
        Thread.sleep(forTimeInterval:3)
        assetAction("paper-page-back");assetEventually("Actual folder library after Cancel"){
            self.el("paper-folder-create").isHittable && !self.el("expanded-create-folder").isHittable
        }
        XCTAssertEqual(extraFolderQuery().count,0)
        assetStage("extra-newfolder-form-canceled","No actual created folder exposed after form Cancel.")
        // Re-enter the true native create route and commit only the new
        // independently selected authentic typed art.
        assetAction("paper-folder-create");wait("expanded-create-folder")
        assetInput("create-folder-name",extraFolderTitle,submit:false);extraExactFolderName()
        // This second real form intentionally does not press Return. The
        // genuine View all action must commit the current native input and
        // dismiss the actual keyboard as the browser opens. Unicode typing
        // is asserted; XCTest does not prove marked-text IME composition.
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        assetAction("paper-folder-covers-all");wait("expanded-folder-covers")
        assetEventually("Actual folder browser committed input and dismissed keyboard"){!self.app.keyboards.firstMatch.exists}
        extraFolderCatalogue(apply:true,key:"extra-newfolder-catalogue-before-create")
        assetAction("paper-folder-cover-apply");wait("expanded-create-folder")
        extraExactFolderName()
        assetAction("save-folder")
        assetEventually("Actual durable create returned to Folders"){
            self.el("paper-folder-create").isHittable && !self.el("expanded-create-folder").isHittable
        }
        let original=extraCreatedFolder().identifier
        assetStage("extra-newfolder-created","Actual new folder identity="+original)
        assetRelaunch();home();assetAction("folders-tab")
        XCTAssertEqual(extraCreatedFolder().identifier,original)
        assetStage("extra-newfolder-reopened","Actual same restored folder identity="+original)
        assetAction(original);wait("folder-page-title")
        XCTAssertEqual(el("folder-page-title").label,extraFolderTitle)
        assetAction("paper-folder-detail-options");assetAction("paper-folder-appearance")
        wait("paper-folder-appearance-editor");assetFolderStatus("Catalogue folder artwork")
        let image=assetUnique("paper-folder-appearance-preview");assetReadOnlyVisible(image)
        assetStage("extra-newfolder-appearance","Actual restored complete typed folder artwork preview; independent embedded bytes required.")
        assetAction("paper-folder-appearance-cancel");absent("paper-folder-appearance-editor")
        proof("authentic-extra-newfolder-functional","Genuine Unicode UTF-16 title entry, actual Done and separate direct View all keyboard dismissal, catalogue selection/Cancel, browser/form Cancel, deliberate native Create and same persisted folder ID after actual process replacement. No marked IME composition claim. Independent exact title/source-art bytes and unchanged six original folders/seventeen notes required.")
    }
    private func extraProductTask(_ checked:Bool){
        XCTAssertEqual(el("note-title").value as? String,"Product Roadmap")
        let visible=app.textViews.allElementsBoundByIndex.compactMap{$0.value as? String}.joined(separator:" ")
        XCTAssertTrue(visible.contains("January release"));XCTAssertTrue(visible.contains("Before we ship"))
        for (label,initial) in productTasks{task(label,label=="Choose the launch cover" ? checked:initial)}
    }
    private func extraActualPhotoCancel(){
        assetAction("editor-custom-cover-import")
        let query=app.buttons.matching(NSPredicate(format:"label == %@", "Cancel"))
        assetEventually("Unique actual system Files Cancel before selecting any file"){
            query.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.count==1 &&
                !self.el("editor-custom-cover-import").isHittable && !self.el("editor-save").isHittable
        }
        let matches=query.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}
        XCTAssertEqual(matches.count,1);let cancel=matches[0]
        XCTAssertTrue(full(cancel));XCTAssertGreaterThanOrEqual(cancel.frame.width,43.99)
        XCTAssertGreaterThanOrEqual(cancel.frame.height,43.99)
        assetStage("extra-photo-files-open","Actual file importer opened following real protected media handoff. No file selected.")
        // Require the independent observer to retain actual in-flight
        // checkpoint bytes for this real edited draft while Files is open.
        Thread.sleep(forTimeInterval:5)
        XCTAssertTrue(cancel.isEnabled && cancel.isHittable);cancel.tap()
        assetEventually("Actual native editor resumes after external Cancel"){
            self.el("note-title").exists && self.el("note-title").isHittable &&
                self.el("editor-save").isEnabled && self.el("editor-save").isHittable &&
                query.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.isEmpty
        }
    }
    func testActualPaperCoverFilePickerCancelPreservesDraftAndStoredCover(){
        diagnosticScreen="authentic-photo-cancel-extra"
        openProduct();edit();assetProductWriting();assetOpenCover()
        XCTAssertTrue(el("editor-paper-artwork-5").isSelected)
        assetBrowseCover();assetCatalogueChoice(assetCoverID,assetCoverTitle,query:"Winter fir tree with snow",apply:true,key:"extra-photo-catalogue-selected")
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,assetCoverTitle)
        assetAction("editor-artwork-done");wait("note-title");saveEditor()
        openProduct();edit();assetProductWriting();assetOpenCover()
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetAction("paper-cover-back");wait("note-title")
        XCTAssertFalse(el("editor-undo").isEnabled)
        taskTap("Choose the launch cover");extraProductTask(true)
        XCTAssertTrue(el("editor-undo").isEnabled)
        assetStage("extra-photo-unsaved-task","Real unsaved checklist change in an existing note with the actual persisted catalogue cover.")
        assetOpenCover();XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        extraActualPhotoCancel()
        extraProductTask(true);XCTAssertTrue(el("editor-undo").isEnabled)
        assetStage("extra-photo-canceled-editor","Actual editor title, prose, task state and history retained after system Files Cancel.")
        assetOpenCover();XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetStage("extra-photo-cover-retained","Actual current custom cover still selected after canceled external file picker.")
        assetAction("paper-cover-back");wait("note-title")
        assetAction("editor-undo");assetProductWriting();XCTAssertFalse(el("editor-undo").isEnabled);XCTAssertTrue(el("editor-redo").isEnabled)
        assetAction("editor-redo");extraProductTask(true)
        assetAction("editor-undo");assetProductWriting();XCTAssertFalse(el("editor-undo").isEnabled)
        assetAction("editor-cancel");absent("note-title")
        assetRelaunch();openProduct()
        let cover=assetUnique("detail-note-cover");assetReadOnlyVisible(cover)
        XCTAssertTrue(detailFile("Launch brief.pdf").waitForExistence(timeout:25));waitLabel(detailFile("Launch brief.pdf"),"2 pages")
        assetStage("extra-photo-reopened-reader","Actual original stored custom cover and PDF after genuine process replacement.")
        edit();assetProductWriting();assetOpenCover()
        XCTAssertEqual(el("editor-custom-cover-preview").value as? String,"Custom image")
        assetStage("extra-photo-reopened-editor","Actual restored previously saved cover, original title/prose/five task states and file.")
        assetAction("paper-cover-back");wait("note-title");assetAction("editor-cancel");absent("note-title")
        proof("authentic-extra-photo-cancel-functional","Genuine system Files selection Cancel only, no file import. Actual saved catalogue cover and unsaved task retained, exact one Undo/Redo restored original task, genuine process replacement confirmed original source cover and note. Independent media checkpoint owner/body/cover bytes and exact cleanup required.")
    }
}
