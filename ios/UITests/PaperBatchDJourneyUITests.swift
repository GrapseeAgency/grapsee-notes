import XCTest
import UIKit

/// Actual disposable Batch D management and reminder native journeys.
/// Every capture comes from real app-owned rendered display.
final class PaperBatchDJourneyUITests:XCTestCase {
    private var app:XCUIApplication!
    private var diagnosticScreen="16"
    override func setUpWithError()throws{
        continueAfterFailure=false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Explicit native fixture restricted to disposable Simulator")
        #else
        app=XCUIApplication()
        app.launchArguments=["--paper-batch-d-fixture","--paper-reminder-proof"]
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
    private func exactArchiveInput(_ value:String){
        let id="paper-archive-search",field=tap(id)
        field.typeText(value)
        // The actual Dark run observed a transient partial UIKit value after
        // the same real typeText. Keep the exact literal and actual keyboard
        // submission; wait only for the live native field to commit it.
        let ready=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            self.app.state == .runningForeground && field.exists && field.isEnabled &&
              (field.value as? String)?.utf16.elementsEqual(value.utf16)==true && self.app.keyboards.firstMatch.exists
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:15),.completed,"Actual exact typed archive query before native Return")
        XCTAssertEqual(Array((field.value as? String ?? "").utf16),Array(value.utf16))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        field.typeText("\n")
        let hidden=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[hidden],timeout:20),.completed)
        XCTAssertEqual(Array((field.value as? String ?? "").utf16),Array(value.utf16))
    }
    private func fullText(_ label:String,inside viewport:CGRect?=nil)->Bool{
        let item=app.staticTexts[label].firstMatch
        return full(item,inside:viewport,hit:false)
    }
    private func waitLabel(_ item:XCUIElement,_ expected:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label CONTAINS %@",expected),object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
    }
    private func proof(_ label:String,_ text:String){
        let h=XCTAttachment(string:"NONCANONICAL native functional evidence\n"+text)
        h.name="diagnostic-paper-"+label+"-proof";h.lifetime = .keepAlways;add(h)
    }
    private func detailFile(_ filename:String)->XCUIElement{
        app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","detail-attachment-",filename)).firstMatch
    }
    private let archivedTitles=["Summer ferry times","Bedtime stories","Lake house booking","Wetland field trip","Café shortlist","Notes from the cabin"]
    private let deletedTitles=["Winter break","Breakfast club","Postcards from home","Habit tracker"]
    private let recentTitles=["Product Roadmap","Meeting Notes","Ideas & Experiments","Weekend Plans","Birds of the wetlands","A river in bloom","Launch checklist"]
    private let recentIDs=[2,3,4,5,10,8,6]
    private var reminderID:String?
    private var selectedDay:String?
    private let springboard=XCUIApplication(bundleIdentifier:"com.apple.springboard")
    private func controlState(_ ids:[String],viewport:CGRect?=nil)->String?{
        for id in ids{
            let n=el(id)
            if !full(n,inside:viewport,hit:n.exists && n.isEnabled) || n.frame.width<43.99 || n.frame.height<43.99{return "Missing/clipped/small "+id}
        }
        return nil
    }
    private func rowState(_ prefix:String,_ ids:[Int],_ labels:[String])->String?{
        guard let id=ids.first,let v=primaryScroll(prefix+uuid(id)) else{return "Reference actual scroll missing"}
        for (i,n) in ids.enumerated(){
            let row=el(prefix+uuid(n))
            if !full(row,inside:v) || !row.label.contains(labels[i]) || row.frame.height<43.99 || row.frame.width<43.99{return "Wrong/clipped row: "+labels[i]}
        }
        return nil
    }
    private func routeState(_ id:String)->String?{
        guard app.state == .runningForeground,app.frame.width<app.frame.height,!app.keyboards.firstMatch.exists else{return "Actual foreground portrait/no IME required"}
        switch id{
        case "16":
            guard el("paper-archive").exists,fullText("Archived notes"),fullText("6 notes"),el("more-tab").isSelected,
                  el("paper-archive-filter").value as? String=="All folders" else{return "Actual archive route/count/default folder filter"}
            return rowState("paper-archived-",Array(40...45),archivedTitles) ?? controlState(Array(40...45).map{"paper-archive-options-"+uuid($0)}) ?? controlState(["paper-page-back","paper-select-mode","paper-archive-search","paper-archive-filter","paper-organize-sort","paper-organize-grid","paper-organize-list"])
        case "17":
            guard el("paper-bin").exists,fullText("Recently deleted"),fullText("4 notes") else{return "Actual bin route/count"}
            return rowState("paper-bin-note-",Array(60...63),deletedTitles) ?? controlState(Array(60...63).map{"paper-bin-restore-"+uuid($0)}) ?? controlState(["paper-page-back","paper-bin-restore-all","paper-bin-delete-all"])
        case "18":
            guard el("paper-versions").exists,fullText("Product Roadmap"),el("paper-version-"+uuid(500)).isSelected,
                  app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","The launch date is 15 January.")).firstMatch.exists else{return "Actual selected saved material version"}
            return controlState(["paper-version-current","paper-version-compare","paper-version-restore"]+Array(500...503).map{"paper-version-"+uuid($0)})
        case "19":
            guard el("paper-notifications-page").exists,fullText("0 unread"),fullText("Updates"),el("notes-tab").isSelected,let r=reminderID,
                  el("paper-notification-"+r).exists,el("paper-notification-status-"+r).label.lowercased().contains("scheduled"),
                  el("paper-notification-"+r).descendants(matching:.staticText).matching(NSPredicate(format:"label == %@","Launch checklist")).firstMatch.exists else{return "Actual scheduled future local reminder, no fabricated unread"}
            return controlState(["notes-tab","paper-notifications-close","paper-notification-open-"+r,"paper-notification-change-"+r,"paper-notification-cancel-"+r])
        case "20":
            guard el("expanded-more").exists,fullText("Arafat"),fullText("24 notes · 6 folders"),el("more-tab").isSelected else{return "Actual More profile/count route"}
            return controlState(["paper-more-all-notes","more-favorites","paper-more-collections","more-templates","more-attachments","more-archive","paper-more-bin","paper-more-settings"])
        case "21":
            guard el("paper-settings").exists,fullText("Settings"),el("paper-settings-profile").label.contains("Arafat") else{return "Actual Settings route/profile"}
            return controlState(["paper-settings-profile","paper-settings-appearance","paper-settings-editor","paper-settings-notifications","paper-settings-language","paper-settings-privacy","paper-settings-backup","paper-settings-storage","paper-settings-help"])
        case "21a":
            guard el("paper-appearance").exists,fullText("Theme"),el("paper-appearance-mode-system").isSelected,
                  el("paper-appearance-covers").value as? String=="1",el("paper-appearance-illustrations").value as? String=="1",
                  el("paper-appearance-default-view").label.contains("Grid") else{return "Actual appearance preference state"}
            return controlState(["paper-appearance-preview-light","paper-appearance-preview-dark","paper-appearance-mode-light","paper-appearance-mode-dark","paper-appearance-mode-system","paper-appearance-text-size","paper-appearance-default-view","paper-appearance-covers","paper-appearance-illustrations"])
        case "23":
            guard fullText("Reminder"),fullText("Launch checklist"),let day=selectedDay,el(day).isSelected,
                  el("paper-reminder-repeat").value as? String=="Never",el("paper-reminder-alert").value as? String=="At the time",
                  el("paper-reminder-remove-stage").isEnabled else{return "Actual selected existing one-shot reminder"}
            return controlState(["paper-reminder-back","paper-reminder-confirm","paper-reminder-prev-month","paper-reminder-next-month",day,"paper-reminder-time","paper-reminder-repeat","paper-reminder-alert","paper-reminder-remove-stage"])
        case "24":
            guard el("paper-all-notes").exists,fullText("All notes"),fullText("24 notes · 6 folders"),el("notes-tab").isSelected else{return "Actual All Notes route/count"}
            return rowState("expanded-note-",recentIDs,recentTitles) ?? controlState(["notes-tab","paper-organize-sort","paper-organize-grid","paper-organize-list"])
        case "24a":
            guard el("paper-create-page").exists,fullText("Create"),fullText("Start a page") else{return "Actual Create route"}
            return controlState(["paper-create-close","paper-create-note","paper-create-checklist","paper-create-scan","paper-create-draw","paper-create-template","paper-create-folder","paper-create-tag"])
        default:return "Unknown D screen"
        }
    }
    private func capture(_ id:String){
        diagnosticScreen=id
        let deadline=Date().addingTimeInterval(45);var last="No actual frame"
        while Date()<deadline{
            if let error=routeState(id){last=error;Thread.sleep(forTimeInterval:0.2);continue}
            Thread.sleep(forTimeInterval:0.25)
            let before=XCUIScreen.main.screenshot().pngRepresentation
            Thread.sleep(forTimeInterval:0.25)
            let frame=XCUIScreen.main.screenshot().pngRepresentation
            if before != frame{last="Static native display still moving";continue}
            if let error=routeState(id){last=error;continue}
            guard let image=UIImage(data:frame)?.cgImage,image.width<image.height else{last="Wrong native display orientation";continue}
            let a=XCTAttachment(data:frame,uniformTypeIdentifier:"public.png");a.name="paper-"+id;a.lifetime = .keepAlways;add(a)
            let deviation=id=="19" ? " Actual scheduled future reminder with OS-confirmed pending request. No fabricated unread, collaboration or past delivery; reference data inevitably differs.":id=="17" ? " Real deleted snapshots; no unauthorized automatic purge.":id=="23" ? " Future local date selected, no device clock override.":""
            let h=XCTAttachment(string:"Actual foreground route/fixture/visible targets before and after identical entire native frames. No crop/resize."+deviation+"\n"+app.debugDescription)
            h.name="paper-"+id+"-hierarchy";h.lifetime = .keepAlways;add(h);return
        }
        XCTFail("No valid actual native D capture "+id+": "+last)
    }
    private func more(_ route:String){
        wait("more-tab");action("more-tab");wait("expanded-more");action(route)
    }
    private func home(){
        for _ in 0..<6 where !el("new-note").exists {
            let back=el("paper-page-back"),notes=el("notes-tab"),close=el("paper-notifications-close")
            if back.exists && back.isHittable{tap("paper-page-back")}
            else if notes.exists && notes.isHittable{tap("notes-tab")}
            else if close.exists && close.isHittable{tap("paper-notifications-close")}
        }
        wait("new-note")
    }
    private func openProduct(_ n:Int=2,_ title:String="Product Roadmap"){
        home();action("folders-tab");action("paper-folder-work");wait("paper-folder-list")
        action("paper-folder-note-"+uuid(n));wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,title)
    }
    private func menuText(_ text:String){
        let item=app.buttons[text].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:20),text);XCTAssertTrue(item.isHittable);item.tap()
    }
    private func enterNote(_ title:String,_ body:String){
        wait("note-title");tap("note-title");el("note-title").typeText(title)
        let writing=el("note-body");XCTAssertTrue(writing.waitForExistence(timeout:20));writing.tap();writing.typeText(body)
        action("editor-save");absent("note-title")
    }
    private func waitMissing(_ id:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(id))
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:25),.completed,id)
    }
    private func assertActualArchiveOrder(_ ids:[Int]){
        let expected=ids.map{"paper-archived-"+uuid($0)}
        XCTAssertEqual(Set(expected).count,expected.count)
        // One genuine accessibility hierarchy snapshot avoids serial remote
        // exists/frame IPC for each row while preserving the exact vertical
        // order predicate. Canonical visibility and real touch gates remain.
        func collect(_ node:any XCUIElementSnapshot,_ predicate:(any XCUIElementSnapshot)->Bool)->[any XCUIElementSnapshot]{
            var found:[any XCUIElementSnapshot]=predicate(node) ? [node]:[]
            for child in node.children{found.append(contentsOf:collect(child,predicate))}
            return found
        }
        var actual="No successful actual archive accessibility snapshot"
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            guard self.app.state == .runningForeground,let tree=try? self.app.snapshot() else{
                actual="Actual foreground application accessibility snapshot unavailable";return false
            }
            let roots=collect(tree){$0.identifier=="paper-archive"}
            guard roots.count==1 else{actual="Actual archive roots: "+String(roots.count);return false}
            let rows=collect(roots[0]){$0.identifier.hasPrefix("paper-archived-") && $0.elementType == .button}
            let observed=rows.map{($0.identifier,$0.frame)}
            actual="Actual archive snapshot rows: "+observed.map{"\($0.0) frame=\($0.1)"}.joined(separator:" | ")
            guard observed.count==expected.count,Set(observed.map{$0.0}).count==expected.count,
                  observed.allSatisfy({!$0.1.isEmpty && !$0.1.isNull && $0.1.minX.isFinite && $0.1.maxX.isFinite && $0.1.minY.isFinite && $0.1.maxY.isFinite}) else{return false}
            let ordered=observed.sorted{$0.1.minY<$1.1.minY}
            actual="Actual archive snapshot vertical order: "+ordered.map{"\($0.0) frame=\($0.1)"}.joined(separator:" | ")
            guard ordered.map({$0.0})==expected else{return false}
            return zip(ordered,ordered.dropFirst()).allSatisfy{$0.0.1.minY<$0.1.1.minY}
        }),object:nil)
        let result=XCTWaiter.wait(for:[e],timeout:45)
        let detail=XCTAttachment(string:"Expected archive IDs: "+expected.joined(separator:", ")+"\n"+actual)
        detail.name="diagnostic-paper-archive-order";detail.lifetime = .keepAlways;add(detail)
        XCTAssertEqual(result,.completed,"Actual archive row order must reflect requested real metadata: "+actual)
    }
    private func archiveFolder(_ option:String,_ title:String){
        action("paper-archive-filter");let item=el("paper-archive-filter-"+option)
        XCTAssertTrue(item.waitForExistence(timeout:20));XCTAssertTrue(item.isHittable);item.tap()
        let menu=el("paper-archive-filter")
        let value=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND value == %@",title),object:menu)
        XCTAssertEqual(XCTWaiter.wait(for:[value],timeout:20),.completed,"Actual selected folder filter")
        XCTAssertEqual(el("paper-organize-sort").value as? String,"Date archived")
    }
    private func archiveCount(_ label:String){
        let count=app.staticTexts[label].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout:20));XCTAssertTrue(full(count,hit:false),"Actual filtered count must be visible")
    }
    func testNativePaperArchiveBinJourney(){
        more("more-archive");wait("paper-archive");action("paper-organize-list")
        XCTAssertEqual(el("paper-organize-sort").value as? String,"Date archived")
        assertActualArchiveOrder(Array(40...45));capture("16")
        // Exercise genuine saved folder membership after the unmodified
        // canonical state. Changing filters must never mutate archive data.
        archiveFolder("folder-travel","Travel");archiveCount("1 of 6 notes")
        wait("paper-archived-"+uuid(40));for id in 41...45{waitMissing("paper-archived-"+uuid(id))}
        archiveFolder("folder-journal","Journal");archiveCount("5 of 6 notes")
        assertActualArchiveOrder(Array(41...45));waitMissing("paper-archived-"+uuid(40))
        // Real selected Journal record must not survive a scope change.
        action("paper-select-mode");action("paper-archived-"+uuid(41))
        XCTAssertTrue(el("paper-archived-"+uuid(41)).isSelected)
        XCTAssertTrue(el("paper-archive-trash-selected").isEnabled)
        archiveFolder("unfiled","Unfiled");archiveCount("0 of 6 notes")
        for id in 40...45{waitMissing("paper-archived-"+uuid(id))}
        XCTAssertTrue(app.staticTexts["No matching archived notes"].waitForExistence(timeout:20))
        XCTAssertFalse(el("paper-archive-trash-selected").isEnabled);XCTAssertFalse(el("paper-archive-restore-selected").isEnabled)
        archiveFolder("all","All folders");archiveCount("6 notes")
        wait("paper-archived-"+uuid(41));XCTAssertFalse(el("paper-archived-"+uuid(41)).isSelected)
        action("paper-select-mode");assertActualArchiveOrder(Array(40...45))
        // Search and selected sort remain real independent filters.
        exactArchiveInput("Bedtime");archiveCount("1 of 6 notes");wait("paper-archived-"+uuid(41))
        archiveFolder("folder-travel","Travel");archiveCount("0 of 6 notes")
        XCTAssertEqual(el("paper-archive-search").value as? String,"Bedtime")
        archiveFolder("all","All folders");archiveCount("1 of 6 notes");wait("paper-archived-"+uuid(41))
        action("paper-archive-search-clear");archiveCount("6 notes");assertActualArchiveOrder(Array(40...45))
        action("paper-organize-sort");action("paper-organize-sort-oldest");assertActualArchiveOrder(Array((40...45).reversed()))
        action("paper-organize-sort");action("paper-organize-sort-title");assertActualArchiveOrder([41,44,42,45,40,43])
        action("paper-organize-sort");action("paper-archive-sort-date");assertActualArchiveOrder(Array(40...45))
        XCTAssertEqual(el("paper-organize-sort").value as? String,"Date archived")
        action("paper-archive-options-"+uuid(40));menuText("Restore note");waitMissing("paper-archived-"+uuid(40))
        action("paper-page-back");wait("expanded-more");action("paper-more-bin");wait("paper-bin");capture("17")
        action("paper-bin-restore-"+uuid(60));waitMissing("paper-bin-note-"+uuid(60))
        action("paper-select-mode");action("paper-bin-note-"+uuid(61));action("paper-bin-delete-all")
        menuText("Cancel");XCTAssertTrue(el("paper-bin-note-"+uuid(61)).exists)
        action("paper-bin-delete-all");menuText("Permanently delete");waitMissing("paper-bin-note-"+uuid(61))
        if el("paper-select-mode").label=="Done"{action("paper-select-mode")}
        action("paper-bin-restore-all");waitMissing("paper-bin-note-"+uuid(62));waitMissing("paper-bin-note-"+uuid(63))
        app.terminate();app.launch();more("more-archive");wait("paper-archive");action("paper-organize-list")
        action("paper-select-mode");action("paper-archived-"+uuid(41));action("paper-archive-trash-selected");menuText("Move to Bin")
        waitMissing("paper-archived-"+uuid(41));action("paper-page-back");wait("expanded-more");action("paper-more-bin")
        wait("paper-bin-note-"+uuid(41));XCTAssertTrue(el("paper-bin-note-"+uuid(41)).label.contains("Bedtime stories"))
        proof("management-functional","Actual archive folder filters/query/date sort preserve all real saved rows, scope clears hidden selection, archive restore and individual trash restore, explicit cancel then permanent delete of only synthetic selected record, bulk restore, genuine restart and selected archive→Bin. Independent actual persisted notebook bytes required.")
    }
    func testNativePaperHistoryJourney(){
        openProduct();action("detail-more");menuText("Version history");wait("paper-versions")
        action("paper-version-"+uuid(500));capture("18")
        action("paper-version-compare");XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","Current")).firstMatch.waitForExistence(timeout:20))
        if app.buttons["Done"].exists{menuText("Done")}else{action("paper-page-back")}
        action("paper-version-restore");menuText("Cancel")
        action("paper-version-restore");menuText("Restore version");wait("paper-version-current")
        action("paper-version-"+uuid(503));action("paper-version-delete");menuText("Cancel")
        XCTAssertTrue(el("paper-version-"+uuid(503)).exists)
        action("paper-version-delete");menuText("Delete version");waitMissing("paper-version-"+uuid(503))
        app.terminate();app.launch();openProduct()
        let paragraph="The launch date is 15 January. The first release should make it easy to capture an idea and find it again."
        let priorFileId="detail-attachment-"+uuid(2102).lowercased()
        // The actual reader uses UIKit TextView owner/child rather than a
        // StaticText. The owner value is abbreviated by accessibility; the
        // genuine labelled native child carries the complete paragraph.
        func actualRestoredReader()->Bool{
            guard app.state == .runningForeground,el("expanded-detail").exists,
                  !app.keyboards.firstMatch.exists,
                  el("detail-title-resting").label=="Product Roadmap",
                  let viewport=primaryScroll("detail-rich-line-1") else{return false}
            let ownerMatches=app.textViews.matching(identifier:"detail-rich-line-1")
            guard ownerMatches.count==1 else{return false}
            let owner=ownerMatches.firstMatch
            guard full(owner,inside:viewport,hit:false) else{return false}
            let text=owner.descendants(matching:.textView).matching(NSPredicate(format:"label == %@",paragraph))
            guard text.count==1,full(text.firstMatch,inside:viewport,hit:false) else{return false}
            let files=app.buttons.matching(identifier:priorFileId)
            guard files.count==1 else{return false}
            let file=files.firstMatch
            let label=file.staticTexts.matching(NSPredicate(format:"label == %@","Prior launch.txt"))
            return file.label=="Prior launch.txt, 30 bytes" &&
                full(file,inside:viewport) && file.isEnabled &&
                file.frame.width>=43.99 && file.frame.height>=43.99 &&
                label.count==1 && full(label.firstMatch,inside:viewport,hit:false)
        }
        let actualReader=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in actualRestoredReader()}),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[actualReader],timeout:25),.completed,"Exact actual restored rich reader paragraph and prior attachment")
        XCTAssertTrue(actualRestoredReader())
        proof("history-functional","Actual selected material version, comparison, canceled restore then explicitly confirmed true restore, prior current retained, selected historical deletion with Cancel safeguard; actual reopened reader text and old attachment. Independent persisted notebook verification required.")
    }
    /// Separate noncanonical fresh Simulator journey: actual in-app Draft
    /// desk, ordinary native writing and explicit saved draft; no system
    /// widget, sample record, media injection or canonical layout credit.
    func testActualDraftDeskExplicitRoundtripPrivacyAndRelaunch(){
        diagnosticScreen="draft-desk"
        let title="Paper Desk QA Cafe\u{0301}"
        let body="Blue paper\nCafe\u{0301} garden"
        func exactNativeValue(_ field:XCUIElement,_ expected:String){
            let ready=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
                guard field.exists,let actual=field.value as? String else{return false}
                return actual.utf16.elementsEqual(expected.utf16)
            }),object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:20),.completed,"Exact real native field text")
            XCTAssertEqual(Array((field.value as? String ?? "").utf16),Array(expected.utf16))
        }
        func evidence(_ stage:String){
            let shot=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            shot.name="diagnostic-paper-draft-desk-"+stage;shot.lifetime = .keepAlways;add(shot)
            let h=XCTAttachment(string:"NONCANONICAL actual Draft desk "+stage+"\n"+app.debugDescription)
            h.name="diagnostic-paper-draft-desk-"+stage+"-hierarchy";h.lifetime = .keepAlways;add(h)
        }
        func desk(){
            func activeDesk()->Bool{
                app.state == .runningForeground && el("paper-draft-desk").exists &&
                    el("paper-draft-desk-back").exists && el("paper-draft-desk-back").isHittable
            }
            func activeDetail()->Bool{
                app.state == .runningForeground && el("expanded-detail").exists &&
                    el("paper-page-back").exists && el("paper-page-back").isHittable
            }
            func activeRoot()->Bool{
                app.state == .runningForeground && el("more-tab").exists && el("more-tab").isHittable &&
                    !el("note-title").isHittable
            }
            let routeReady=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
                activeDesk() || activeDetail() || activeRoot()
            }),object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[routeReady],timeout:35),.completed,"Actual current foreground route after editor exit")
            if !activeDesk(){
                if activeDetail(){action("paper-page-back")}
                if !activeDesk(){
                    XCTAssertTrue(activeRoot())
                    action("more-tab");action("paper-more-draft-desk")
                }
            }
            wait("paper-draft-desk")
            let ready=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
                activeDesk() && !self.el("paper-draft-desk-loading").exists &&
                    self.el("paper-draft-desk-tile").exists && self.el("paper-draft-desk-tile").isEnabled
            }),object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:35),.completed,"Actual live Draft desk ready")
            XCTAssertEqual(app.descendants(matching:.any).matching(identifier:"paper-draft-desk").count,1)
            target("paper-draft-desk-tile")
        }
        func empty(){
            desk()
            wait("paper-draft-desk-empty");target("paper-draft-desk-tile");target("paper-draft-desk-new")
            XCTAssertEqual(el("paper-draft-desk-tile").value as? String,"No word count")
            XCTAssertFalse(el("paper-draft-desk-saved-title").exists)
            XCTAssertFalse(el("paper-draft-desk-media-title").exists)
            XCTAssertFalse(el("paper-draft-desk-resume").exists)
        }
        func saved(preview:Bool,stage:String){
            desk()
            let tile=el("paper-draft-desk-tile")
            let exact=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
                tile.exists && tile.value as? String=="4 words" &&
                    self.el("paper-draft-desk-saved-title").exists &&
                    self.el("paper-draft-desk-saved-title").label.utf16.elementsEqual(title.utf16) &&
                    self.el("paper-draft-desk-saved-counts").label=="4 words · 0 attachments" &&
                    self.el("paper-draft-desk-saved-characters").label=="22 characters"
            }),object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[exact],timeout:30),.completed,"Actual durable draft title and real counts")
            XCTAssertEqual(app.descendants(matching:.any).matching(identifier:"paper-draft-desk-saved").count,1)
            XCTAssertFalse(el("paper-draft-desk-new").exists)
            XCTAssertFalse(el("paper-draft-desk-media-title").exists)
            target("paper-draft-desk-preview")
            XCTAssertEqual(el("paper-draft-desk-preview").value as? String,preview ? "1":"0")
            let owner=el("paper-draft-desk-saved")
            let changed=owner.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Changed "))
            XCTAssertEqual(changed.count,1);XCTAssertGreaterThan(changed.firstMatch.label.count,"Changed ".count)
            let titleView=el("paper-draft-desk-saved-title");reveal(titleView)
            XCTAssertTrue(full(titleView,hit:false))
            let countView=el("paper-draft-desk-saved-counts");reveal(countView)
            XCTAssertTrue(full(countView,hit:false))
            let characters=el("paper-draft-desk-saved-characters");reveal(characters)
            XCTAssertTrue(full(characters,hit:false))
            if preview{
                let actual=el("paper-draft-desk-saved-preview");wait("paper-draft-desk-saved-preview");reveal(actual)
                XCTAssertTrue(full(actual,hit:false))
                XCTAssertEqual(Array(actual.label.utf16),Array(body.utf16))
            }else{
                XCTAssertFalse(el("paper-draft-desk-saved-preview").exists)
                XCTAssertEqual(app.staticTexts.matching(NSPredicate(format:"label == %@",body)).count,0)
            }
            target("paper-draft-desk-resume")
            evidence(stage)
        }
        empty()
        XCTAssertEqual(el("paper-draft-desk-preview").value as? String,"0")
        evidence("empty")
        // Actual tile itself invokes genuine New, rather than a preview.
        action("paper-draft-desk-tile");wait("note-title")
        let titleField=el("note-title");tap("note-title");titleField.typeText(title)
        exactNativeValue(titleField,title)
        let bodyField=el("note-body");tap("note-body");bodyField.typeText(body)
        exactNativeValue(bodyField,body)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        evidence("actual-editor")
        action("editor-more");action("editor-option-save-draft")
        saved(preview:false,stage:"first-saved-hidden")
        // Genuine refresh, real privacy control and underlying actual record.
        action("paper-draft-desk-refresh");saved(preview:false,stage:"refreshed-hidden")
        // A second genuine Refresh immediately followed by actual Back and
        // re-entry. There is deliberately no artificial worker delay or
        // claim that an obsolete task was observed if loading is too quick.
        target("paper-draft-desk-refresh");target("paper-draft-desk-back")
        let refreshStarted=ProcessInfo.processInfo.systemUptime
        action("paper-draft-desk-refresh")
        let refreshReturned=ProcessInfo.processInfo.systemUptime
        let actualLoadingObserved=el("paper-draft-desk-loading").exists
        action("paper-draft-desk-back")
        let backReturned=ProcessInfo.processInfo.systemUptime
        let returned=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            self.app.state == .runningForeground && self.el("paper-more-draft-desk").exists &&
                self.el("paper-more-draft-desk").isHittable && !self.el("paper-draft-desk-back").isHittable
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[returned],timeout:25),.completed,"Actual More returned without a foreground earlier Desk")
        action("paper-more-draft-desk")
        saved(preview:false,stage:"refresh-back-reentered-hidden")
        let reentered=ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(refreshStarted<=refreshReturned && refreshReturned<=backReturned && backReturned<reentered)
        let reentry=XCTAttachment(string:"refreshStarted=\(refreshStarted)\nrefreshReturned=\(refreshReturned)\nbackReturned=\(backReturned)\nreentered=\(reentered)\nactualLoadingObserved=\(actualLoadingObserved)\nactualMoreReturned=true\nactualSameSavedContentAndPrivacy=true\n")
        reentry.name="diagnostic-paper-draft-desk-refresh-reentry-proof";reentry.lifetime = .keepAlways;add(reentry)
        action("paper-draft-desk-preview")
        saved(preview:true,stage:"explicit-preview")
        app.terminate()
        XCTAssertEqual(app.state,.notRunning)
        // The separate read-only host observer samples the actual terminated
        // app. This cannot substitute for either real XCUI state assertion.
        Thread.sleep(forTimeInterval:3)
        XCTAssertEqual(app.state,.notRunning)
        app.launch();wait("new-note")
        saved(preview:true,stage:"actual-relaunch-preview")
        action("paper-draft-desk-preview");saved(preview:false,stage:"relaunch-hidden")
        target("paper-draft-desk-resume") // independently real primary action and target
        action("paper-draft-desk-tile");wait("note-title") // actual tile Resume action
        exactNativeValue(el("note-title"),title);exactNativeValue(el("note-body"),body)
        evidence("actual-resumed")
        action("editor-save")
        empty()
        XCTAssertEqual(el("paper-draft-desk-preview").value as? String,"0")
        evidence("actual-committed-empty")
        // Reopen the genuinely saved note via the ordinary Search route.
        action("paper-draft-desk-back")
        if !el("search-notes").exists{action("notes-tab")}
        action("search-notes")
        let search=el("search-input");tap("search-input");search.typeText("Paper Desk QA")
        exactNativeValue(search,"Paper Desk QA")
        XCTAssertTrue(app.keyboards.firstMatch.exists);search.typeText("\n")
        let keyboardGone=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[keyboardGone],timeout:20),.completed)
        exactNativeValue(search,"Paper Desk QA")
        let result=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-","Paper Desk QA"))
        XCTAssertTrue(result.firstMatch.waitForExistence(timeout:25));XCTAssertEqual(result.count,1)
        reveal(result.firstMatch);XCTAssertTrue(result.firstMatch.isHittable);result.firstMatch.tap()
        wait("expanded-detail")
        XCTAssertEqual(Array(el("detail-title-resting").label.utf16),Array(title.utf16))
        action("detail-edit");wait("note-title")
        exactNativeValue(el("note-title"),title);exactNativeValue(el("note-body"),body)
        action("editor-cancel");wait("expanded-detail")
        evidence("actual-saved-reopen")
        proof("draft-desk-functional","Actual empty Draft widget tile opens new native editor, exact Unicode writing, explicit Save Draft, live title/word counts, real privacy opt-in and refresh, actual terminate/relaunch, preview hidden again, true Resume same body/title, actual Save removes visible draft, genuine reopened durable note. Independent actual private checkpoint/notebook identity and bytes required.")
    }

    // Separate noncanonical, fresh disposable D fixture only. Phase 1
    // never calls terminate or relaunch: a distinct authorized host observer
    // must verify the actual background process and durable files, then stop
    // that exact app. Phase 2 is a separate native XCTest in the same guest.
    private var journalOriginalTitle:String{"Journal QA original Cafe\u{0301}"}
    private var journalOriginalBody:String{"Original field note"}
    private var journalRecoveredTitle:String{"Journal QA recovered Cafe\u{0301} বসন্ত"}
    private var journalRecoveredBody:String{"Recovered field\nCafe\u{0301} বসন্ত garden"}
    private var journalBTitle:String{"Journal QA separate B"}
    private var journalBBody:String{"Independent writing"}

    private func journalWait(_ description:String,timeout:TimeInterval=30,_ predicate:@escaping ()->Bool){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in predicate()}),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:timeout),.completed,description)
        XCTAssertTrue(predicate(),description)
    }
    private func journalUnique(_ id:String)->XCUIElement{
        let q:XCUIElementQuery
        if id=="note-title"{q=app.textFields.matching(identifier:id)}
        else if id=="note-body"{q=app.textViews.matching(identifier:id)}
        else{q=app.descendants(matching:.any).matching(identifier:id)}
        journalWait("Actual unique foreground element "+id){q.count==1&&q.firstMatch.exists}
        XCTAssertEqual(q.count,1)
        return q.firstMatch
    }
    private func journalExactField(_ id:String,_ expected:String){
        let field=journalUnique(id)
        journalWait("Exact actual UTF16 editor field "+id){
            guard let value=field.value as? String else{return false}
            return value.utf16.elementsEqual(expected.utf16)
        }
        XCTAssertEqual(Array((field.value as? String ?? "").utf16),Array(expected.utf16))
    }
    private func journalAction(_ id:String){
        let item=journalUnique(id)
        target(id)
        XCTAssertTrue(app.state == .runningForeground && item.isEnabled && item.isHittable)
        item.tap()
    }
    private func journalInput(_ id:String,new:String,replacing old:String?=nil){
        let field=journalUnique(id)
        if let old{journalExactField(id,old)}
        reveal(field)
        XCTAssertTrue(full(field) && field.isEnabled && field.frame.width>=43.99 && field.frame.height>=43.99,id)
        field.tap()
        journalWait("Actual native editor keyboard"){self.app.keyboards.firstMatch.exists}
        if let old{
            // The existing native editor preserves insertion position; a
            // genuine click at the far trailing edge of this single-line
            // original positions it at its end. No model mutation.
            let y:CGFloat=id=="note-title" ? 0.5:min(0.12,22/max(field.frame.height,1))
            field.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:y)).tap()
            field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))
        }
        field.typeText(new);journalExactField(id,new)
    }
    private func journalStatus(_ value:String){
        let item=journalUnique("editor-active-recovery-status")
        journalWait("Actual active recovery status: "+value){item.label==value}
        reveal(item);XCTAssertTrue(full(item,hit:false));XCTAssertEqual(item.label,value)
    }
    @discardableResult private func journalStage(_ phase:String,_ stage:String,foreground:Bool=true,state:String?=nil)->String?{
        diagnosticScreen="active-recovery-"+phase+"-"+stage
        let prefix="diagnostic-paper-active-recovery-"+phase+"-"+stage
        var actualHierarchy:String?
        if foreground{
            XCTAssertEqual(app.state,.runningForeground)
            let png=XCUIScreen.main.screenshot().pngRepresentation
            let attachment=XCTAttachment(data:png,uniformTypeIdentifier:"public.png");attachment.name=prefix;attachment.lifetime = .keepAlways;add(attachment)
            let observed=app.debugDescription;actualHierarchy=observed
            let hierarchy=XCTAttachment(string:"NONCANONICAL actual foreground active-editor recovery "+phase+" "+stage+"\n"+observed)
            hierarchy.name=prefix+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        }
        let marker="PAPER_ACTIVE_RECOVERY_NATIVE "+phase+" "+stage+(state.map{" state="+$0} ?? "")
        let attachment=XCTAttachment(string:marker+"\n");attachment.name=prefix+"-stage";attachment.lifetime = .keepAlways;add(attachment)
        // Unbuffered stdout is a live readiness signal, never a substitute
        // for the independent host's actual PID and private-file observation.
        FileHandle.standardOutput.write(Data((marker+"\n").utf8))
        return actualHierarchy
    }
    private func journalStable(_ description:String,_ predicate:()->Bool){
        let deadline=ProcessInfo.processInfo.systemUptime+2.5
        var samples=0
        repeat{
            XCTAssertTrue(predicate(),description)
            samples+=1
            if ProcessInfo.processInfo.systemUptime<deadline{Thread.sleep(forTimeInterval:0.15)}
        }while ProcessInfo.processInfo.systemUptime<deadline || samples<2
        XCTAssertGreaterThanOrEqual(samples,2)
    }
    private func journalActualAppPID(_ hierarchy:String)throws->Int{
        let expression=try NSRegularExpression(pattern:#"(?m)^\s*(?:Attributes:\s*)?Application,[^\n]*?\bpid:\s*(\d+)\b"#)
        let matches=expression.matches(in:hierarchy,range:NSRange(hierarchy.startIndex...,in:hierarchy))
        let pids=Set(matches.compactMap{m->Int? in
            guard let range=Range(m.range(at:1),in:hierarchy) else{return nil}
            return Int(hierarchy[range])
        })
        XCTAssertEqual(pids.count,1,"One actual application PID in native foreground hierarchy")
        let pid=try XCTUnwrap(pids.first)
        XCTAssertGreaterThan(pid,0)
        return pid
    }
    private func journalRunnerReadiness(pid:Int,state:String)throws->Data{
        let directory=try XCTUnwrap(FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first)
        XCTAssertEqual(Bundle.main.bundleIdentifier,"com.grapsee.notes.uitests.xctrunner","Handshake belongs only to the actual GrapseeNotesUITests runner sandbox")
        let url=directory.appendingPathComponent("paper-active-recovery-phase1-ready.json",isDirectory:false)
        XCTAssertFalse(FileManager.default.fileExists(atPath:url.path),"Fresh runner handshake must not preexist")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let data=try JSONSerialization.data(withJSONObject:["schemaVersion":1,"stage":"phase1-background-ready","appPid":pid,"state":state],options:[.sortedKeys])
        try data.write(to:url,options:.atomic)
        XCTAssertEqual(try Data(contentsOf:url),data)
        let attachment=XCTAttachment(data:data,uniformTypeIdentifier:"public.json")
        attachment.name="diagnostic-paper-active-recovery-phase1-background-ready-json";attachment.lifetime = .keepAlways;add(attachment)
        return data
    }
    private func journalForegroundRoot(){
        journalWait("Actual Home is current foreground"){
            self.app.state == .runningForeground && self.el("new-note").exists && self.el("new-note").isHittable &&
                !self.el("note-title").isHittable && !self.el("active-editor-recovery-offer").exists
        }
    }
    private func journalReader(_ title:String){
        journalWait("Actual exact current saved reader"){
            self.app.state == .runningForeground && self.el("expanded-detail").exists &&
              self.el("detail-title-resting").exists && self.el("detail-title-resting").label.utf16.elementsEqual(title.utf16) &&
              self.el("detail-edit").isHittable && !self.el("note-title").isHittable
        }
        XCTAssertEqual(Array(journalUnique("detail-title-resting").label.utf16),Array(title.utf16))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }
    private func journalOffer(_ action:String){
        let owner=journalUnique("active-editor-recovery-offer")
        XCTAssertTrue(owner.exists && !owner.frame.isEmpty)
        let q=owner.buttons.matching(NSPredicate(format:"label == %@",action))
        journalWait("Actual single active-editor recovery choice "+action){q.count==1&&q.firstMatch.isHittable&&q.firstMatch.isEnabled}
        let button=q.firstMatch
        XCTAssertTrue(full(button));XCTAssertGreaterThanOrEqual(button.frame.width,43.99);XCTAssertGreaterThanOrEqual(button.frame.height,43.99)
        XCTAssertEqual(owner.buttons.matching(NSPredicate(format:"label == %@","Open saved note")).count,0)
        XCTAssertEqual(owner.buttons.matching(NSPredicate(format:"label == %@","Review interrupted media")).count,0)
    }
    private func journalTapOffer(_ action:String){
        journalOffer(action)
        let owner=journalUnique("active-editor-recovery-offer")
        let q=owner.buttons.matching(NSPredicate(format:"label == %@",action))
        XCTAssertEqual(q.count,1);q.firstMatch.tap()
    }
    private func journalDesk(){
        func activeDesk()->Bool{app.state == .runningForeground && el("paper-draft-desk").exists && el("paper-draft-desk-back").isHittable}
        if !activeDesk(){
            if el("expanded-detail").exists && el("paper-page-back").isHittable{journalAction("paper-page-back")}
            if !activeDesk(){
                journalWait("Actual root More tab"){self.app.state == .runningForeground&&self.el("more-tab").isHittable}
                journalAction("more-tab");wait("expanded-more");journalAction("paper-more-draft-desk")
            }
        }
        _=journalUnique("paper-draft-desk")
        journalWait("Actual desk read ready"){
            !self.el("paper-draft-desk-loading").exists && self.el("paper-draft-desk-tile").exists &&
                self.el("paper-draft-desk-tile").isEnabled && self.el("paper-draft-desk-back").isHittable
        }
        journalActionTarget("paper-draft-desk-preview")
        XCTAssertEqual(journalUnique("paper-draft-desk-preview").value as? String,"0")
    }
    private func journalActionTarget(_ id:String){
        _=journalUnique(id);target(id)
    }
    private func journalDeskProtected(){
        let title=journalUnique("paper-draft-desk-active-recovery-title")
        journalWait("Actual exact recovered title in Desk"){title.label.utf16.elementsEqual(self.journalRecoveredTitle.utf16)}
        XCTAssertEqual(Array(title.label.utf16),Array(journalRecoveredTitle.utf16))
        XCTAssertEqual(journalUnique("paper-draft-desk-active-recovery-counts").label,"5 words · 0 attachments")
        XCTAssertEqual(journalUnique("paper-draft-desk-active-recovery-characters").label,"\(journalRecoveredBody.count) characters")
        XCTAssertFalse(el("paper-draft-desk-active-recovery-preview").exists)
        XCTAssertFalse(el("paper-draft-desk-saved-title").exists)
        XCTAssertFalse(el("paper-draft-desk-media-title").exists)
        XCTAssertFalse(el("paper-draft-desk-resume").exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format:"label == %@",journalRecoveredBody)).count,0)
        journalActionTarget("paper-draft-desk-review-active-recovery")
    }
    private func journalReopen(_ title:String,_ body:String){
        if el("expanded-detail").exists && el("paper-page-back").isHittable{journalAction("paper-page-back")}
        if !el("paper-all-notes").exists || !el("paper-organize-list").isHittable{
            journalWait("Actual More root"){self.el("more-tab").isHittable}
            journalAction("more-tab");journalAction("paper-more-all-notes")
        }
        _=journalUnique("paper-all-notes")
        journalAction("paper-organize-list")
        let row=originRow("expanded-note-",title)
        XCTAssertTrue(row.label.contains(title));row.tap();journalReader(title)
        journalAction("detail-edit");journalExactField("note-title",title);journalExactField("note-body",body)
        journalAction("editor-cancel");journalReader(title)
    }

    func testActualActiveRecoveryPhase1HostTermination()throws{
        diagnosticScreen="active-recovery-phase1"
        journalForegroundRoot()
        journalStable("Actual initial Home remains current before synthetic A creation"){
            self.app.state == .runningForeground && self.el("new-note").exists && self.el("new-note").isHittable &&
                !self.el("note-title").isHittable && !self.el("active-editor-recovery-offer").exists
        }
        journalStage("phase1","initial-home")
        journalAction("new-note")
        journalInput("note-title",new:journalOriginalTitle)
        journalInput("note-body",new:journalOriginalBody)
        journalAction("editor-save");journalReader(journalOriginalTitle)
        journalStable("Actual original A saved reader remains current before editing"){
            guard self.app.state == .runningForeground && self.el("detail-title-resting").exists &&
                self.el("detail-title-resting").label.utf16.elementsEqual(self.journalOriginalTitle.utf16) &&
                self.el("detail-edit").isHittable && !self.el("note-title").isHittable &&
                !self.app.keyboards.firstMatch.exists else{return false}
            let q=self.app.textViews.matching(identifier:"detail-rich-line-0")
            guard q.count==1,self.full(q.firstMatch,hit:false) else{return false}
            let owner=q.firstMatch
            if let actual=owner.value as? String,actual.utf16.elementsEqual(self.journalOriginalBody.utf16){return true}
            let native=owner.descendants(matching:.textView).matching(NSPredicate(format:"label == %@",self.journalOriginalBody))
            return native.count==1 && self.full(native.firstMatch,hit:false) &&
                native.firstMatch.label.utf16.elementsEqual(self.journalOriginalBody.utf16)
        }
        journalStage("phase1","A-saved")
        journalAction("detail-edit");journalExactField("note-title",journalOriginalTitle);journalExactField("note-body",journalOriginalBody)
        journalInput("note-title",new:journalRecoveredTitle,replacing:journalOriginalTitle)
        journalInput("note-body",new:journalRecoveredBody,replacing:journalOriginalBody)
        journalExactField("note-title",journalRecoveredTitle);journalExactField("note-body",journalRecoveredBody)
        journalStatus("Recovery copy saved")
        let actualHierarchy=try XCTUnwrap(journalStage("phase1","latest-protected"))
        let pid=try journalActualAppPID(actualHierarchy)
        // Native Home produces actual inactive/background lifecycle; the
        // app remains alive until the host has observed its exact raw journal.
        XCUIDevice.shared.press(.home)
        journalWait("Actual background application state"){self.app.state == .runningBackground || self.app.state == .runningBackgroundSuspended}
        let backgroundState=app.state
        XCTAssertTrue(backgroundState == .runningBackground || backgroundState == .runningBackgroundSuspended)
        let state=backgroundState == .runningBackground ? "runningBackground":"runningBackgroundSuspended"
        let readiness=try journalRunnerReadiness(pid:pid,state:state)
        journalStage("phase1","background-ready",foreground:false,state:state)
        journalWait("Only the authorized external host may terminate this actual app",timeout:180){self.app.state == .notRunning}
        XCTAssertEqual(app.state,.notRunning)
        let receipt=XCTAttachment(data:readiness,uniformTypeIdentifier:"public.json")
        receipt.name="diagnostic-paper-active-recovery-phase1-host-terminated-ready-json";receipt.lifetime = .keepAlways;add(receipt)
        journalStage("phase1","host-terminated",foreground:false,state:"notRunning")
    }

    func testActualActiveRecoveryPhase2Resume(){
        diagnosticScreen="active-recovery-phase2"
        journalOffer("Later");journalOffer("Resume")
        journalStage("phase2","startup-offer")
        journalTapOffer("Later");journalForegroundRoot()
        journalStage("phase2","later-home")
        journalAction("new-note");journalInput("note-title",new:journalBTitle);journalInput("note-body",new:journalBBody)
        journalStatus("Earlier recovery copy kept; this editor is not protected yet")
        journalStage("phase2","B-blocked")
        journalAction("editor-save");journalReader(journalBTitle)
        journalStage("phase2","B-saved")
        journalStable("Actual B reader remains current before Desk"){
            self.app.state == .runningForeground && self.el("detail-title-resting").exists &&
            self.el("detail-title-resting").label.utf16.elementsEqual(self.journalBTitle.utf16) &&
            self.el("detail-edit").isHittable && !self.el("note-title").isHittable
        }
        journalDesk();journalDeskProtected()
        journalStage("phase2","desk-recovery")
        journalAction("paper-draft-desk-review-active-recovery");journalOffer("Resume")
        journalStage("phase2","desk-offer")
        journalTapOffer("Resume");journalExactField("note-title",journalRecoveredTitle);journalExactField("note-body",journalRecoveredBody)
        journalStatus("Recovery copy saved")
        journalStage("phase2","resumed-A")
        journalStable("Actual claimed A remains exact before final Save"){
            self.app.state == .runningForeground &&
            (self.el("note-title").value as? String)?.utf16.elementsEqual(self.journalRecoveredTitle.utf16)==true &&
            (self.el("note-body").value as? String)?.utf16.elementsEqual(self.journalRecoveredBody.utf16)==true &&
            self.el("editor-active-recovery-status").label=="Recovery copy saved"
        }
        journalAction("editor-save");journalReader(journalRecoveredTitle)
        journalStage("phase2","A-saved-final")
        journalDesk()
        journalActionTarget("paper-draft-desk-new")
        _=journalUnique("paper-draft-desk-empty")
        XCTAssertFalse(el("paper-draft-desk-active-recovery-title").exists)
        XCTAssertFalse(el("paper-draft-desk-saved-title").exists)
        XCTAssertFalse(el("paper-draft-desk-media-title").exists)
        XCTAssertFalse(el("paper-draft-desk-review-active-recovery").exists)
        journalStage("phase2","final-empty-desk")
        journalAction("paper-draft-desk-back")
        journalReopen(journalRecoveredTitle,journalRecoveredBody)
        journalStage("phase2","reopened-A")
        journalReopen(journalBTitle,journalBBody)
        journalStage("phase2","reopened-B")
    }

    // Separate noncanonical D fixture only. No user files, cloud provider,
    // fake document picker, or test-only production readback instrumentation.
    private func backupEventually(_ text:String,timeout:TimeInterval=25,_ check:@escaping()->Bool){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in check()}),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:timeout),.completed,text);XCTAssertTrue(check(),text)
    }
    private func backupStage(_ key:String,facts:[String:String]=[:])throws{
        XCTAssertEqual(app.state,.runningForeground)
        let prefix="diagnostic-paper-notebook-backup-"+key
        let screenshot=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        screenshot.name=prefix;screenshot.lifetime = .keepAlways;add(screenshot)
        let hierarchy=XCTAttachment(string:"NONCANONICAL actual notebook backup "+key+"\n"+app.debugDescription)
        hierarchy.name=prefix+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        let data=try JSONSerialization.data(withJSONObject:["stage":key,"observed":facts],options:[.sortedKeys])
        let receipt=XCTAttachment(data:data,uniformTypeIdentifier:"public.json");receipt.name=prefix+"-state";receipt.lifetime = .keepAlways;add(receipt)
    }
    private func openActualBackup(){
        action("more-tab");action("paper-more-settings");wait("paper-settings")
        action("paper-settings-backup")
        backupEventually("Actual Backup sheet and export action are foreground"){
            self.app.state == .runningForeground && self.app.staticTexts["Backup"].exists &&
                self.el("paper-backup-export").exists && self.el("paper-backup-export").isHittable && self.el("paper-backup-export").isEnabled &&
                !self.el("paper-settings-backup").isHittable
        }
        target("paper-backup-export");XCTAssertFalse(el("paper-backup-receipt").exists)
    }
    private func closeActualBackup(){
        let q=app.buttons.matching(identifier:"paper-page-back")
        backupEventually("Actual unique foreground Backup Back"){
            q.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.count==1 && self.el("paper-backup-export").isHittable
        }
        let back=q.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.first!
        XCTAssertTrue(full(back));XCTAssertGreaterThanOrEqual(back.frame.width,43.99);XCTAssertGreaterThanOrEqual(back.frame.height,43.99);back.tap()
        backupEventually("Actual Settings owner resumed"){self.el("paper-settings-backup").isHittable && !self.el("paper-backup-export").exists}
    }
    private func reopenActualBackup(){
        action("paper-settings-backup")
        backupEventually("Actual fresh Backup owner without stale receipt"){
            self.app.staticTexts["Backup"].exists && self.el("paper-backup-export").isHittable && self.el("paper-backup-export").isEnabled && !self.el("paper-backup-receipt").exists
        }
        target("paper-backup-export")
    }
    private func actualBackupPickerCancel()->XCUIElement{
        let q=app.buttons.matching(NSPredicate(format:"label == %@","Cancel"))
        backupEventually("Actual unique system Files Cancel covering backup",timeout:40){
            q.allElementsBoundByIndex.filter{$0.isEnabled && $0.isHittable}.count==1 && !self.el("paper-backup-export").isHittable
        }
        let c=q.allElementsBoundByIndex.filter{$0.isEnabled && $0.isHittable}.first!
        XCTAssertTrue(full(c));XCTAssertGreaterThanOrEqual(c.frame.width,43.99);XCTAssertGreaterThanOrEqual(c.frame.height,43.99)
        return c
    }
    private func actualBackupReceipt(_ labels:Set<String>)->String{
        let item=el("paper-backup-receipt")
        backupEventually("Actual current immutable export result",timeout:50){
            item.exists && labels.contains(item.label) && self.el("paper-backup-export").isHittable && self.el("paper-backup-export").isEnabled && !self.el("paper-backup-progress").exists
        }
        XCTAssertTrue(full(item,hit:false));return item.label
    }
    func testActualNotebookBackupCancelAndReopen()throws{
        diagnosticScreen="notebook-backup-cancel"
        openActualBackup();try backupStage("cancel-initial")
        action("paper-backup-export");let cancel=actualBackupPickerCancel();try backupStage("cancel-native-picker")
        cancel.tap()
        let expected="Export canceled. The original notebook was not changed by this operation."
        let receipt=actualBackupReceipt([expected]);try backupStage("cancel-native-receipt",facts:["receipt":receipt])
        closeActualBackup();reopenActualBackup();try backupStage("cancel-fresh-reopened")
        action("paper-backup-export");let second=actualBackupPickerCancel();try backupStage("cancel-second-picker")
        second.tap();let secondReceipt=actualBackupReceipt([expected]);try backupStage("cancel-second-receipt",facts:["receipt":secondReceipt])
        closeActualBackup()
        proof("notebook-backup-cancel-functional","Genuine native Files exporter canceled twice with fresh Backup sheet owner and actual Cancel receipt. No provider selected or saved copy claimed. Independent original synthetic notebook bytes required.")
    }
    private func actualBackupLocalRow()->XCUIElement?{
        // Only the affirmative real local provider row. No iCloud Drive,
        // external provider, heuristic coordinate or file-system injection.
        let title="On My iPhone",predicate=NSPredicate(format:"label == %@",title)
        // Some native providers expose the title on a real cell's child
        // rather than on the cell itself. Keep the actual unique native row
        // owner and reject any distinct unrelated hit region.
        func ownsTitle(_ item:XCUIElement)->Bool{
            item.label==title || item.staticTexts.matching(predicate).count==1
        }
        let cells=app.cells.allElementsBoundByIndex.filter{$0.isEnabled && $0.isHittable && ownsTitle($0)}
        let buttons=app.buttons.allElementsBoundByIndex.filter{$0.isEnabled && $0.isHittable && ownsTitle($0)}
        if cells.count==1 && buttons.allSatisfy({cells[0].frame.contains($0.frame)}){return cells[0]}
        if cells.isEmpty && buttons.count==1{return buttons[0]}
        return nil
    }
    func testActualNotebookBackupLocalProviderSave()throws{
        diagnosticScreen="notebook-backup-local-provider"
        openActualBackup();action("paper-backup-export");_ = actualBackupPickerCancel()
        // The OS may initially show Browse, Recents or another provider.
        // Navigate only the real affirmative Browse/On My iPhone location.
        let browse=app.buttons.matching(NSPredicate(format:"label == %@","Browse"))
        if actualBackupLocalRow()==nil{
            let entries=browse.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}
            if entries.count==1{entries[0].tap()}
        }
        let deadline=Date().addingTimeInterval(20)
        repeat{if actualBackupLocalRow() != nil{break};RunLoop.current.run(until:Date().addingTimeInterval(0.3))}while Date()<deadline
        guard let local=actualBackupLocalRow() else{
            try backupStage("local-provider-unavailable",facts:["availability":"No unique actionable On My iPhone location in actual native picker; no file saved."])
            actualBackupPickerCancel().tap()
            _=actualBackupReceipt(["Export canceled. The original notebook was not changed by this operation."])
            XCTFail("Actual local Files provider unavailable; no local Save claimed.");return
        }
        XCTAssertTrue(full(local));XCTAssertGreaterThanOrEqual(local.frame.width,43.99);XCTAssertGreaterThanOrEqual(local.frame.height,43.99)
        let chosenTitle=local.label=="On My iPhone" ? local.label:local.staticTexts.matching(NSPredicate(format:"label == %@","On My iPhone")).firstMatch.label
        XCTAssertEqual(chosenTitle,"On My iPhone")
        try backupStage("local-provider-choice",facts:["provider":chosenTitle]);local.tap()
        let nav=app.navigationBars.matching(NSPredicate(format:"identifier == %@ OR label == %@","On My iPhone","On My iPhone"))
        backupEventually("Actual selected local On My iPhone location"){
            nav.count==1 && nav.firstMatch.exists && !self.el("paper-backup-export").isHittable
        }
        let save=app.buttons.matching(NSPredicate(format:"label == %@","Save"))
        let names=["Grapsee-notebook","Grapsee-notebook.json"]
        backupEventually("Actual selected local provider, Save and intended notebook filename"){
            nav.count==1 && nav.firstMatch.exists && save.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.count==1 &&
            (self.app.textFields.allElementsBoundByIndex.contains{field in names.contains(field.value as? String ?? "")} || names.contains(where:{self.app.staticTexts[$0].exists}))
        }
        let actualSave=save.allElementsBoundByIndex.filter{$0.isHittable && $0.isEnabled}.first!
        XCTAssertTrue(full(actualSave));XCTAssertGreaterThanOrEqual(actualSave.frame.width,43.99);XCTAssertGreaterThanOrEqual(actualSave.frame.height,43.99)
        let fieldName=app.textFields.allElementsBoundByIndex.compactMap{$0.value as? String}.first(where:{names.contains($0)})
        let shownName=fieldName ?? names.first(where:{app.staticTexts[$0].exists})
        XCTAssertNotNil(shownName)
        try backupStage("local-provider-before-save",facts:["provider":"On My iPhone","filename":try XCTUnwrap(shownName)])
        XCTAssertEqual(nav.count,1);XCTAssertTrue(nav.firstMatch.exists && actualSave.isHittable && actualSave.isEnabled)
        actualSave.tap()
        // A collision is never replaced automatically, even on the fresh
        // disposable device. Only a real new local Save can be credited.
        let replace=app.buttons.matching(NSPredicate(format:"label == %@","Replace"))
        let receipt=el("paper-backup-receipt")
        let terminal=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            (receipt.exists && self.el("paper-backup-export").isEnabled && self.el("paper-backup-export").isHittable) || replace.firstMatch.isHittable
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[terminal],timeout:55),.completed)
        if replace.firstMatch.isHittable{
            try backupStage("local-provider-collision",facts:["availability":"Actual native file collision; not replaced."])
            // Cancel only the actual current collision alert, not a generic
            // background Files button; if ambiguous leave everything alone.
            let alerts=app.alerts.allElementsBoundByIndex.filter{alert in alert.exists && alert.buttons.matching(NSPredicate(format:"label == %@","Replace")).firstMatch.isHittable}
            if alerts.count==1{
                let cancel=alerts[0].buttons.matching(NSPredicate(format:"label == %@","Cancel"))
                if cancel.count==1 && cancel.firstMatch.isHittable && cancel.firstMatch.isEnabled{cancel.firstMatch.tap()}
            }
            XCTFail("Existing output was not replaced; no new local provider Save claimed.");return
        }
        let verified="Notebook copy saved and verified. The exported bytes match the prepared saved notebook exactly."
        let unavailable="The provider reported that the copy was saved, but its contents could not be verified. The original notebook was not changed by this operation."
        let result=actualBackupReceipt([verified,unavailable])
        try backupStage("local-provider-result",facts:["receipt":result,"appReadbackVerified":result==verified ? "true":"false","providerReportedSaved":"true"])
        closeActualBackup();reopenActualBackup();try backupStage("local-provider-fresh-reopen")
        closeActualBackup()
        proof("notebook-backup-local-provider-functional","Actual explicit local On My iPhone Save, truthful app provider result and readback status; independent original notebook unchanged required. No independent external file bytes asserted without returned authorized URL access.")
    }

    func testNativePaperSettingsJourney(){
        action("more-tab");capture("20");action("paper-more-settings");wait("paper-settings");capture("21")
        action("paper-settings-appearance");wait("paper-appearance")
        action("paper-appearance-default-view");menuText("Grid");capture("21a")
        // Each actual miniature button describes the same real bounded
        // Home ranking, without repeating a pinned note in Recent.
        let summary="Pinned: Product Roadmap, Meeting Notes; Recent: Ideas & Experiments, Weekend Plans"
        func exactMiniatures(){
            for id in ["paper-appearance-preview-light","paper-appearance-preview-dark"] {
                target(id);XCTAssertEqual(el(id).value as? String,summary)
            }
        }
        exactMiniatures()
        action("paper-appearance-preview-dark");XCTAssertTrue(el("paper-appearance-preview-dark").isSelected)
        XCTAssertTrue(el("paper-appearance-mode-dark").isSelected);exactMiniatures()
        action("paper-appearance-preview-light");XCTAssertTrue(el("paper-appearance-preview-light").isSelected)
        XCTAssertTrue(el("paper-appearance-mode-light").isSelected);exactMiniatures()
        action("paper-appearance-mode-system");XCTAssertTrue(el("paper-appearance-mode-system").isSelected)
        action("paper-appearance-mode-dark");XCTAssertTrue(el("paper-appearance-mode-dark").isSelected)
        action("paper-appearance-mode-light");XCTAssertTrue(el("paper-appearance-mode-light").isSelected)
        action("paper-appearance-mode-system");XCTAssertTrue(el("paper-appearance-mode-system").isSelected)
        action("paper-appearance-text-size");menuText("Large")
        action("paper-appearance-default-view");menuText("List")
        action("paper-appearance-covers");XCTAssertEqual(el("paper-appearance-covers").value as? String,"0")
        action("paper-appearance-illustrations");XCTAssertEqual(el("paper-appearance-illustrations").value as? String,"0")
        action("paper-page-back");wait("paper-settings");action("paper-settings-profile")
        wait("paper-profile-name");tap("paper-profile-name");el("paper-profile-name").typeText("Local Review Profile")
        action("paper-profile-save");wait("paper-settings-profile")
        app.terminate();app.launch();more("paper-more-settings");wait("paper-settings")
        XCTAssertTrue(el("paper-settings-profile").label.contains("Local Review Profile"))
        action("paper-settings-appearance");XCTAssertEqual(el("paper-appearance-covers").value as? String,"0")
        XCTAssertEqual(el("paper-appearance-illustrations").value as? String,"0")
        XCTAssertTrue(el("paper-appearance-default-view").label.contains("List"))
        XCTAssertTrue(el("paper-appearance-text-size").label.contains("Large"))
        exactMiniatures() // Actual local note ranking still unchanged, while persisted cover/illustration preferences remain off.
        action("paper-appearance-text-size");menuText("System")
        action("paper-appearance-default-view");menuText("Grid")
        action("paper-appearance-covers");action("paper-appearance-illustrations")
        // The actual Appearance page remains available in either design
        // system. Its real style Menu is inside one current native owner,
        // and selecting Original does not itself navigate away.
        func scopedPage(_ id:String)->XCUIElement{
            let q=app.otherElements.matching(identifier:id),page=q.firstMatch
            XCTAssertTrue(page.waitForExistence(timeout:35),id)
            XCTAssertEqual(q.count,1);XCTAssertEqual(app.state,.runningForeground)
            return page
        }
        func within(_ outer:CGRect,_ inner:CGRect)->Bool{
            !outer.isNull && !outer.isEmpty && !inner.isNull && !inner.isEmpty &&
            [outer.minX,outer.minY,outer.maxX,outer.maxY,inner.minX,inner.minY,inner.maxX,inner.maxY].allSatisfy{$0.isFinite} &&
            inner.minX>=outer.minX-0.5 && inner.minY>=outer.minY-0.5 &&
            inner.maxX<=outer.maxX+0.5 && inner.maxY<=outer.maxY+0.5
        }
        func scopedButton(_ page:XCUIElement,_ id:String,scrolling:Bool=false)->XCUIElement{
            let q=page.buttons.matching(identifier:id),item=q.firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:35),id);XCTAssertEqual(q.count,1)
            func fullActual(_ viewport:CGRect)->Bool{
                item.exists && item.isEnabled && item.isHittable && item.frame.width>=43.99 && item.frame.height>=43.99 &&
                within(app.frame,item.frame) && within(viewport,item.frame)
            }
            if scrolling{
                let scrolls=page.scrollViews
                XCTAssertEqual(scrolls.count,1,"Actual current Appearance owns its one real scroll")
                let scroll=scrolls.firstMatch
                for _ in 0..<6{
                    if fullActual(scroll.frame){break}
                    XCTAssertTrue(scroll.exists&&scroll.isHittable)
                    if item.frame.minY<scroll.frame.minY{scroll.swipeDown()}else{scroll.swipeUp()}
                }
                XCTAssertTrue(fullActual(scroll.frame),"Actual full style Menu must fit its own current Appearance viewport")
            }else{XCTAssertTrue(fullActual(page.frame),id)}
            XCTAssertEqual(q.count,1);XCTAssertTrue(page.exists&&item.isEnabled&&item.isHittable)
            return item
        }
        let appearance=scopedPage("paper-appearance")
        let style=scopedButton(appearance,"paper-appearance-style",scrolling:true)
        XCTAssertEqual(style.label,"Grapsee Paper");style.tap()
        let choices=app.buttons.matching(NSPredicate(format:"label == %@","Original Grapsee")),choice=choices.firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout:25));XCTAssertEqual(choices.count,1)
        XCTAssertTrue(choice.isEnabled&&choice.isHittable);choice.tap()
        let selected=appearance.buttons.matching(identifier:"paper-appearance-style").firstMatch
        let choiceApplied=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label == %@","Original Grapsee"),object:selected)
        XCTAssertEqual(XCTWaiter.wait(for:[choiceApplied],timeout:35),.completed)
        scopedButton(appearance,"paper-page-back").tap()
        let settings=scopedPage("paper-settings");scopedButton(settings,"paper-page-back").tap()
        // Legacy More has its own genuine Notes rail. Do not infer Legacy
        // from the shared new-note ID or from an assumed automatic route.
        let legacyNotes=app.buttons.matching(identifier:"tab-notes")
        XCTAssertTrue(legacyNotes.firstMatch.waitForExistence(timeout:35));XCTAssertEqual(legacyNotes.count,1)
        let notes=legacyNotes.firstMatch
        XCTAssertTrue(notes.isEnabled&&notes.isHittable&&within(app.frame,notes.frame))
        XCTAssertGreaterThanOrEqual(notes.frame.width,43.99);XCTAssertGreaterThanOrEqual(notes.frame.height,43.99)
        notes.tap()
        let legacyHome=app.buttons.matching(identifier:"new-note"),legacyQuick=app.buttons.matching(identifier:"floating-new-note")
        XCTAssertTrue(legacyHome.firstMatch.waitForExistence(timeout:35));XCTAssertEqual(legacyHome.count,1)
        XCTAssertTrue(legacyHome.firstMatch.isEnabled&&legacyHome.firstMatch.isHittable)
        XCTAssertTrue(legacyQuick.firstMatch.waitForExistence(timeout:25),"Actual Legacy-only native Home control")
        XCTAssertEqual(legacyQuick.count,1)
        XCTAssertFalse(app.buttons.matching(identifier:"paper-tab-create").firstMatch.exists)
        proof("settings-functional","Real More/Settings/Appearance native controls, genuine miniature-card theme choices, shared actual pinned/recent ranking without duplicates, separate theme modes, grid/text size/covers/illustrations profile preferences persist on native restart, Original Grapsee retained; actual notebook still intact (independent persisted notebook validation).")
    }
    private func actualWorkFolder(){
        home();action("folders-tab");action("paper-folder-work");wait("paper-folder-list")
        XCTAssertEqual(el("folder-page-title").label,"Work")
    }
    private func actualWorkCreate(_ kind:String){
        action("paper-tab-create");wait("paper-create-page");action(kind);wait("note-title");wait("editor-folder")
        XCTAssertTrue(el("editor-folder").label.contains("Work"),"Actual draft must inherit the real Work folder")
    }
    func testNativePaperAllCreateJourney(){
        more("paper-more-all-notes");wait("paper-all-notes");action("paper-organize-list");capture("24")
        action("paper-organize-sort");menuText("Title A–Z");XCTAssertTrue(el("paper-organize-sort").value as? String=="Title A–Z")
        action("paper-organize-grid");action("paper-organize-list");action("paper-organize-sort");menuText("Last edited")
        action("paper-tab-create");wait("paper-create-page");capture("24a")
        action("paper-create-close");wait("paper-all-notes")
        action("paper-tab-create");action("paper-create-note");wait("editor-folder")
        XCTAssertTrue(el("editor-folder").label.contains("All notes"),"Root Create genuinely unfiled")
        enterNote("Disposable D new note","Actual saved note from Create")
        home();action("folders-tab")
        action("paper-folder-library-options");action("paper-folder-sort-name")
        XCTAssertEqual(el("paper-folder-library-options").value as? String,"Name A–Z")
        action("paper-folder-library-options");action("paper-folder-sort-original")
        XCTAssertEqual(el("paper-folder-library-options").value as? String,"Original order")
        action("paper-folder-library-options");action("paper-folder-find-folders")
        input("paper-folder-library-search-input","Work");wait("paper-folder-work")
        absent("paper-folder-travel");absent("paper-folder-journal")
        action("search-notes");wait("expanded-search");input("search-input","Product Roadmap")
        wait("paper-search-results");action("paper-tab-create");wait("paper-create-page");action("paper-create-close");wait("expanded-search");wait("paper-search-results")
        XCTAssertEqual(el("search-input").value as? String,"Product Roadmap");wait("expanded-note-"+uuid(2));action("paper-page-back")
        wait("paper-folder-library-search-input");XCTAssertEqual(el("paper-folder-library-search-input").value as? String,"Work")
        wait("paper-folder-work");absent("paper-folder-travel");absent("paper-folder-journal")
        XCTAssertEqual(el("paper-folder-library-options").value as? String,"Original order")
        action("paper-folder-library-search-close");absent("paper-folder-library-search-input");wait("paper-folder-travel");wait("paper-folder-journal")
        actualWorkFolder();action("paper-tab-create");wait("paper-create-page");action("paper-create-close");wait("paper-folder-list");XCTAssertEqual(el("folder-page-title").label,"Work")
        actualWorkCreate("paper-create-note");enterNote("Disposable D Work note","Actual saved Work note from Create")
        actualWorkFolder();actualWorkCreate("paper-create-checklist")
        let title=el("note-title");title.tap();title.typeText("Disposable D Work checklist")
        let task=el("checklist-task-input");wait("checklist-task-input");tap("checklist-task-input");task.typeText("D actual Work task");task.typeText("\n")
        let savedTask=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier != %@ AND (label CONTAINS %@ OR value CONTAINS %@)","checklist-task-","checklist-task-input","D actual Work task","D actual Work task")).firstMatch
        XCTAssertTrue(savedTask.waitForExistence(timeout:20),"Actual committed checklist task")
        action("editor-save");absent("note-title")
        // The native scanner route itself must carry the actual Work draft.
        // Never claim a physical capture on a simulator without camera data.
        actualWorkFolder();action("paper-tab-create");wait("paper-create-page");action("paper-create-scan")
        let allowAlert=app.alerts.firstMatch
        if allowAlert.waitForExistence(timeout:3){
            let deny=allowAlert.buttons.matching(NSPredicate(format:"label == %@ OR label == %@","Don’t Allow","Don't Allow")).firstMatch
            if deny.exists && deny.isHittable{deny.tap()}
        }
        wait("paper-scan-close");action("paper-scan-close");wait("note-title");wait("editor-folder")
        XCTAssertTrue(el("editor-folder").label.contains("Work"),"Actual scanner Close preserves Work draft")
        action("editor-cancel")
        if app.buttons["Discard changes"].waitForExistence(timeout:3){menuText("Discard changes")}
        absent("note-title")
        app.terminate();app.launch();actualWorkFolder()
        for name in ["Disposable D Work note","Disposable D Work checklist"]{
            let row=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","paper-folder-note-",name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout:25),name);reveal(row);XCTAssertTrue(row.isHittable)
        }
        more("paper-more-all-notes");action("paper-organize-list");wait("paper-all-notes")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","27 notes")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Disposable D new note")).firstMatch.waitForExistence(timeout:20))
        proof("create-functional","Actual All Notes sort/grid/list, seven real Create controls, exact global Search/Work return and actual root unfiled note plus saved Work note/checklist after restart. Actual scanner route Close retained Work draft; no iPhone simulator camera capture claimed. Independent actual notebook snapshot verifies original records.")
    }
    private func originRoot(){
        action("notes-tab");wait("new-note")
    }
    private func originStart(_ work:Bool){
        if work{actualWorkFolder()}else{originRoot()}
        action("paper-tab-create");wait("paper-create-page")
    }
    private func originReturn(_ work:Bool){
        if work{wait("paper-folder-list");XCTAssertEqual(el("folder-page-title").label,"Work")}
        else{wait("new-note")}
    }
    private func drawingObjects()->Int?{
        guard let value=el("drawing-canvas").value as? String,
              let first=value.split(separator:";").first,first.hasPrefix("Objects ") else{return nil}
        return Int(first.dropFirst("Objects ".count))
    }
    private func waitDrawingObjects(_ n:Int){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in self.drawingObjects()==n},object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:30),.completed,"Actual editable drawing object count")
    }
    private func originDrawing(_ work:Bool,_ title:String){
        originStart(work);action("paper-create-draw");wait("drawing-canvas");waitDrawingObjects(0)
        XCTAssertFalse(el("drawing-undo").isEnabled);target("drawing-save");target("drawing-back")
        let c=el("drawing-canvas");XCTAssertTrue(c.isHittable)
        c.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.35)).press(forDuration:0.08,thenDragTo:c.coordinate(withNormalizedOffset:CGVector(dx:0.67,dy:0.55)),withVelocity:.slow,thenHoldForDuration:0.05)
        waitDrawingObjects(1);action("drawing-title")
        let field=app.textFields.matching(identifier:"drawing-title-field").firstMatch;XCTAssertTrue(field.waitForExistence(timeout:25))
        let old=field.value as? String ?? "";field.tap()
        field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count)+title)
        XCTAssertEqual(field.value as? String,title);action("drawing-title-apply")
        XCTAssertTrue(el("drawing-title").label.contains(title))
        action("drawing-save")
        let saved=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@", "Saved"),object:el("drawing-save"))
        XCTAssertEqual(XCTWaiter.wait(for:[saved],timeout:40),.completed,"Actual durable drawing Save")
        action("drawing-back");originReturn(work)
    }
    private func originTemplate(_ work:Bool,_ id:String,_ title:String,_ bodyAnchor:String){
        originStart(work);action("paper-create-template");wait("paper-template-section-0")
        action("editor-template-"+id);action("editor-template-apply");wait("note-title");wait("note-body");wait("editor-folder")
        XCTAssertEqual(el("note-title").value as? String,title);XCTAssertTrue((el("note-body").value as? String)?.contains(bodyAnchor)==true)
        XCTAssertTrue(el("editor-folder").label.contains(work ? "Work":"All notes"))
        action("editor-save");absent("note-title");wait("paper-template-section-0")
        action("paper-template-back");wait("paper-create-page");action("paper-create-close");originReturn(work)
    }
    private func originFolder(_ work:Bool,_ name:String){
        originStart(work);action("paper-create-folder");wait("expanded-create-folder");wait("paper-folder-location")
        XCTAssertTrue(el("paper-folder-location").label.contains(work ? "Work":"My folders"),"Actual contextual parent before any selection")
        input("create-folder-name",name);action("save-folder");absent("expanded-create-folder")
        wait("paper-create-page");action("paper-create-close");originReturn(work)
    }
    private func originRow(_ prefix:String,_ name:String)->XCUIElement{
        let q=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@",prefix,name))
        let item=q.firstMatch
        for _ in 0..<12 where !item.exists || !item.isHittable{
            if item.exists{reveal(item)}
            else if let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{$0.isHittable&&$0.frame.width>app.frame.width*0.65}){scroll.swipeUp()}
            else{break}
        }
        XCTAssertTrue(item.waitForExistence(timeout:15),name);reveal(item);XCTAssertEqual(q.count,1)
        XCTAssertTrue(item.isHittable);XCTAssertGreaterThanOrEqual(item.frame.width,43.99);XCTAssertGreaterThanOrEqual(item.frame.height,43.99)
        return item
    }
    private func reopenOriginDrawing(_ work:Bool,_ title:String){
        if work{actualWorkFolder();originRow("paper-folder-note-",title).tap()}
        else{more("paper-more-all-notes");wait("paper-all-notes");action("paper-organize-list");originRow("expanded-note-",title).tap()}
        wait("expanded-detail");XCTAssertEqual(el("detail-title-resting").label,title)
        let q=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@", "detail-drawing-"))
        let attachment=q.firstMatch;XCTAssertTrue(attachment.waitForExistence(timeout:25));XCTAssertEqual(q.count,1)
        reveal(attachment);XCTAssertTrue(attachment.isHittable);attachment.tap()
        wait("drawing-canvas");waitDrawingObjects(1);XCTAssertTrue(el("drawing-title").label.contains(title))
        action("drawing-back");wait("expanded-detail");action("paper-page-back")
    }
    func testNativePaperContextualCreateOriginJourney(){
        originDrawing(true,"Disposable D Work drawing")
        originTemplate(true,"paper-weekly-planner","My week","My priorities")
        originFolder(true,"Disposable D Work child")
        originDrawing(false,"Disposable D root drawing")
        originTemplate(false,"paper-meeting-notes","Team sync","Agenda")
        originFolder(false,"Disposable D root folder")
        app.terminate();app.launch()
        reopenOriginDrawing(true,"Disposable D Work drawing");reopenOriginDrawing(false,"Disposable D root drawing")
        actualWorkFolder();originRow("paper-folder-note-","My week").tap();wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"My week");XCTAssertTrue(fullText("My priorities"));action("paper-page-back")
        originRow("paper-subfolder-","Disposable D Work child").tap();wait("paper-folder-list")
        XCTAssertEqual(el("folder-page-title").label,"Disposable D Work child")
        originRoot();action("folders-tab");originRow("paper-folder-","Disposable D root folder").tap();wait("paper-folder-list")
        XCTAssertEqual(el("folder-page-title").label,"Disposable D root folder")
        more("paper-more-all-notes");wait("paper-all-notes");action("paper-organize-list")
        originRow("expanded-note-","Team sync").tap();wait("expanded-detail");XCTAssertEqual(el("detail-title-resting").label,"Team sync")
        XCTAssertTrue(fullText("Agenda"))
        proof("origin-functional","Actual Work and root Create drawings: genuine native stroke and durable Save, exact editable drawing reopened after restart. Real local template applied with editable body, actual Work/unfiled scope; contextual child vs root folder verified. Independent persisted notebook/GDRAW validation checks exact ownership and source bytes.")
    }
    private func allowNotification(){
        let alert=springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout:25),"Actual OS permission only on explicit confirmation")
        let message=alert.staticTexts.allElementsBoundByIndex.map{$0.label}.joined(separator:" ").lowercased()
        XCTAssertTrue(message.contains("grapsee notes")&&message.contains("notification"))
        let allow=alert.buttons["Allow"];XCTAssertTrue(allow.exists&&allow.isHittable);allow.tap()
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:alert)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
        proof("permission-allow",message)
    }
    private func findReminder(repeating:Bool)->String{
        // Require the exact existing truthful status for this actual
        // one-shot or native weekly notification. The original parser
        // still independently validates the OS pending request/timing.
        let owner=app.otherElements.matching(identifier:"paper-notifications-page")
        XCTAssertTrue(owner.firstMatch.waitForExistence(timeout:25));XCTAssertEqual(owner.count,1)
        let statuses=owner.firstMatch.staticTexts.matching(NSPredicate(format:"identifier BEGINSWITH %@","paper-notification-status-"))
        let label=repeating ? "Repeating reminder confirmed on this device":"Scheduled on this device"
        let matching=statuses.matching(NSPredicate(format:"label == %@",label)),status=matching.firstMatch
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label == %@",label),object:status)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:35),.completed)
        XCTAssertEqual(matching.count,1);XCTAssertEqual(statuses.count,1);XCTAssertEqual(status.label,label)
        let id=String(status.identifier.dropFirst("paper-notification-status-".count));XCTAssertNotNil(UUID(uuidString:id))
        return id
    }
    private func actualAdjacentCalendar(_ day:Date,calendar base:Calendar){
        var cal=base;cal.firstWeekday=2
        let formatter=DateFormatter();formatter.locale=cal.locale ?? .current
        formatter.calendar=cal;formatter.timeZone=cal.timeZone;formatter.dateStyle = .full;formatter.timeStyle = .none
        func id(_ date:Date)->String{
            let d=cal.dateComponents([.year,.month,.day],from:date)
            return "paper-reminder-day-\(d.year!)-\(d.month!)-\(d.day!)"
        }
        func dateLabel(_ date:Date){let item=el(id(date));target(id(date));XCTAssertEqual(item.label,formatter.string(from:date))}
        dateLabel(day);XCTAssertTrue(el(id(day)).isSelected)
        let origin=cal.dateInterval(of:.month,for:day)!.start
        let leadingOffset=(cal.component(.weekday,from:origin)-cal.firstWeekday+7)%7
        let leading=cal.date(byAdding:.day,value:-leadingOffset,to:origin)!
        var past="not present in original grid"
        if leadingOffset>0 && leading<cal.startOfDay(for:Date()){
            // Disabled date has real full bounds but no available action.
            let item=el(id(leading));wait(id(leading))
            XCTAssertTrue(full(item,hit:false));XCTAssertGreaterThanOrEqual(item.frame.width,43.99)
            XCTAssertGreaterThanOrEqual(item.frame.height,43.99)
            XCTAssertEqual(item.label,formatter.string(from:leading));XCTAssertFalse(item.isEnabled)
            past=formatter.string(from:leading)
        }
        // Real month arrows only. A Sunday month end has no trailing
        // adjacent dates; move to a month with a genuine trailing date.
        var month=origin;var steps=0
        func last(_ m:Date)->Date{cal.date(byAdding:.day,value:-1,to:cal.date(byAdding:.month,value:1,to:m)!)!}
        while cal.component(.weekday,from:last(month))==1 && steps<3{
            action("paper-reminder-next-month");month=cal.date(byAdding:.month,value:1,to:month)!;steps+=1
            dateLabel(month)
        }
        XCTAssertNotEqual(cal.component(.weekday,from:last(month)),1)
        let adjacent=cal.date(byAdding:.month,value:1,to:month)!
        XCTAssertGreaterThan(adjacent,cal.startOfDay(for:Date()))
        dateLabel(adjacent);XCTAssertFalse(el(id(adjacent)).isSelected)
        action(id(adjacent));dateLabel(adjacent);XCTAssertTrue(el(id(adjacent)).isSelected)
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        for _ in 0...steps{action("paper-reminder-prev-month")}
        dateLabel(day);XCTAssertFalse(el(id(day)).isSelected)
        action(id(day));dateLabel(day);XCTAssertTrue(el(id(day)).isSelected)
        let confirm=el("paper-reminder-confirm");target("paper-reminder-confirm")
        XCTAssertEqual(confirm.label,"Save");XCTAssertTrue(confirm.isEnabled)
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        proof("reminder-calendar-adjacent","Actual future trailing adjacent date \(formatter.string(from:adjacent)) selected and real original date \(formatter.string(from:day)) restored; full localized day semantics and 44pt native actions. Earlier leading date disabled: \(past). No permission prompt before explicit Save.")
    }
    func testNativePaperReminderCalendarJourney(){
        let cal=Calendar.current
        let approved=cal.date(from:DateComponents(year:2027,month:1,day:7,hour:9))!
        let day=approved>Date().addingTimeInterval(172800) ? approved:cal.date(byAdding:.day,value:9,to:Date())!
        let components=cal.dateComponents([.year,.month,.day],from:day)
        let dayID="paper-reminder-day-\(components.year!)-\(components.month!)-\(components.day!)";selectedDay=dayID
        openProduct(6,"Launch checklist");action("detail-remind");wait("paper-reminder-confirm")
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        for _ in 0..<3 where !el(dayID).exists{action("paper-reminder-next-month")}
        action(dayID);XCTAssertTrue(el(dayID).isSelected)
        actualAdjacentCalendar(day,calendar:cal)
        action("paper-reminder-time")
        wait("paper-reminder-datepicker-time")
        let wheels=el("paper-reminder-datepicker-time").pickerWheels.allElementsBoundByIndex
        XCTAssertTrue((2...3).contains(wheels.count),"Actual native time picker wheel")
        wheels[0].adjust(toPickerWheelValue:"9");wheels[1].adjust(toPickerWheelValue:"00")
        if wheels.count==3{wheels[2].adjust(toPickerWheelValue:"AM")}
        menuText("Apply");XCTAssertFalse(springboard.alerts.firstMatch.exists)
        action("paper-reminder-confirm");allowNotification();wait("expanded-detail")
        action("detail-remind");wait("paper-reminder-confirm");capture("23")
        action("paper-reminder-confirm");wait("expanded-detail")
        home();action("paper-notifications");wait("paper-notifications-page");reminderID=findReminder(repeating:false);capture("19")
        let first=requireReminderID();action("paper-notification-open-"+first);wait("expanded-detail")
        XCTAssertEqual(el("detail-title-resting").label,"Launch checklist")
        action("detail-remind");action("paper-reminder-repeat");menuText("Every week")
        action("paper-reminder-alert");menuText("15 minutes before");action("paper-reminder-confirm");wait("expanded-detail")
        app.terminate();app.launch();home();action("paper-notifications");wait("paper-notifications-page")
        let recurring=findReminder(repeating:true);XCTAssertNotEqual(first,recurring)
        action("paper-notification-cancel-"+recurring);waitMissing("paper-notification-"+recurring)
        proof("reminder-calendar-functional","Explicit actual disposable permission, future one-shot local notification, same plan confirmation and genuine future 0-unread inbox; real note opens, real weekly and early alert recurrence, durable reopening and cancel. Independent actual OS pending request/time/cancellation proof required; no simulated delivery or clock override.")
    }
    private func requireReminderID()->String{
        guard let r=reminderID else{XCTFail("Actual reminder row missing");return "invalid"}
        return r
    }
    func testNativePaperCompactAccessibility(){
        more("paper-more-settings");action("paper-settings-appearance")
        action("paper-appearance-covers");XCTAssertEqual(el("paper-appearance-covers").value as? String,"0")
        action("paper-appearance-covers");XCTAssertEqual(el("paper-appearance-covers").value as? String,"1")
        action("paper-page-back");action("paper-page-back");action("paper-tab-create");action("paper-create-note")
        enterNote("D compact real note","Compact accessible writing")
        proof("compact-functional","Actual compact native Settings/Appearance reachable switches and dedicated Create→editor typed/saved using fully visible ≥44pt controls; private notebook observer validates real saved record.")
    }
}
