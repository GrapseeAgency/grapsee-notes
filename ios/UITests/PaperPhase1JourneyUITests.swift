import XCTest
import UIKit

/// Synthetic NotesBook and an actual editable DrawingDocument, through the
/// normal app entry points. Full-screen XCUIScreen captures include OS UI.
final class PaperPhase1JourneyUITests:XCTestCase {
    override func setUpWithError() throws { continueAfterFailure=false }
    private func uuid(_ number:Int)->String{
        String(format:"00000000-0000-4000-8000-%012x",number)
    }
    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement{
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func reveal(_ app:XCUIApplication,_ item:XCUIElement){
        for _ in 0..<8 where !item.isHittable{
            guard let scroll=app.scrollViews.allElementsBoundByIndex.first(where:{
                $0.isHittable && $0.frame.height>44 && $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists
            }) else {break}
            if item.frame.midY<scroll.frame.midY{scroll.swipeDown()}else{scroll.swipeUp()}
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String){
        let item=el(app,id)
        XCTAssertTrue(item.waitForExistence(timeout:15),"Missing \(id)")
        reveal(app,item)
        XCTAssertTrue(item.isHittable,"Unreachable \(id)")
        item.tap()
    }
    private func target(_ app:XCUIApplication,_ id:String,min:CGFloat=44){
        let item=el(app,id)
        XCTAssertTrue(item.waitForExistence(timeout:12))
        reveal(app,item);XCTAssertTrue(item.isHittable,"Unreachable "+id)
        XCTAssertGreaterThanOrEqual(item.frame.width,min-0.01,"Small width for "+id)
        XCTAssertGreaterThanOrEqual(item.frame.height,min-0.01,"Small height for "+id)
    }
    private func capture(_ app:XCUIApplication,_ screen:String){
        // The actual system screenshot bytes, not XCUI app-element crop.
        let shot=XCUIScreen.main.screenshot()
        let image=XCTAttachment(data:shot.pngRepresentation,uniformTypeIdentifier:"public.png")
        image.name="paper-"+screen;image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:"screen="+screen+"\n"+app.debugDescription)
        hierarchy.name="paper-"+screen+"-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
    }
    private func orientation(_ app:XCUIApplication,landscape:Bool){
        let deadline=Date().addingTimeInterval(30)
        while Date()<deadline{
            if (app.frame.width>app.frame.height)==landscape{return}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        }
        XCTFail("Real app did not rotate to requested orientation")
    }
    private func title(_ app:XCUIApplication,_ title:String)->XCUIElement{
        app.buttons.matching(NSPredicate(format:"label CONTAINS %@",title)).firstMatch
    }
    func testNativePaperReferenceJourney()throws{
        let app=XCUIApplication()
        app.launchArguments.append("--paper-phase1-fixture")
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts["Hello, Arafat"].exists)
        XCTAssertTrue(title(app,"Product Roadmap").exists)
        XCTAssertTrue(title(app,"Meeting Notes").exists)
        XCTAssertTrue(title(app,"Ideas & Experiments").exists)
        XCTAssertTrue(title(app,"Weekend Plans").exists)
        XCTAssertEqual(app.descendants(matching:.any).matching(identifier:"paper-tab-create").count,1)
        capture(app,"01")
        target(app,"new-note");target(app,"home-draw")
        target(app,"paper-tab-create");target(app,"folders-tab")
        tap(app,"folders-tab")
        XCTAssertTrue(app.staticTexts["6 folders · 24 notes"].waitForExistence(timeout:10))
        capture(app,"02")
        target(app,"paper-folder-create")
        // Foreground restoration must not redirect Folders back to Home.
        XCUIDevice.shared.press(.home);app.activate()
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        tap(app,"paper-folder-work")
        XCTAssertTrue(title(app,"Product Roadmap").waitForExistence(timeout:10))
        let folderBack=app.buttons["Back"]
        XCTAssertTrue(folderBack.waitForExistence(timeout:10));folderBack.tap()
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        tap(app,"notes-tab")
        tap(app,"new-note")
        XCTAssertTrue(el(app,"note-title").waitForExistence(timeout:15))
        XCTAssertTrue(el(app,"editor-save").isHittable)
        capture(app,"09")
        target(app,"editor-save")
        // Native editor interaction followed by a real process restart.
        let titleField=el(app,"note-title")
        titleField.tap();titleField.typeText("Paper Phase 1 persistence")
        let body=el(app,"note-body")
        XCTAssertTrue(body.waitForExistence(timeout:10))
        body.tap();body.typeText("Synthetic note")
        tap(app,"editor-save")
        // Wait for actual editor dismissal, not an animation or a toast.
        let absent=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(app,"note-title"))
        XCTAssertEqual(XCTWaiter.wait(for:[absent],timeout:20),.completed)
        app.terminate();app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:15))
        let persisted=title(app,"Paper Phase 1 persistence")
        XCTAssertTrue(persisted.waitForExistence(timeout:15));reveal(app,persisted)
        XCTAssertTrue(persisted.isHittable);persisted.tap()
        tap(app,"detail-edit")
        XCTAssertEqual(el(app,"note-title").value as? String,"Paper Phase 1 persistence")
        XCTAssertEqual(el(app,"note-body").value as? String,"Synthetic note")
        tap(app,"editor-cancel")
        if el(app,"expanded-back").isHittable{tap(app,"expanded-back")}
        tap(app,"home-draw")
        XCTAssertTrue(el(app,"drawing-canvas").waitForExistence(timeout:20))
        tap(app,"drawing-tools-grid")
        tap(app,"drawing-category-layers")
        tap(app,"drawing-open-advanced-layers")
        // Never force landscape externally. Application owns its rotation.
        orientation(app,landscape:true)
        let top=el(app,"advanced-layer-select-"+uuid(204))
        XCTAssertTrue(top.waitForExistence(timeout:20))
        XCTAssertTrue(top.isSelected)
        for id in [201,202,203,204] {
            XCTAssertTrue(el(app,"advanced-layer-select-"+uuid(id)).exists)
        }
        XCTAssertTrue(app.staticTexts["91%"].exists)
        RunLoop.current.run(until:Date().addingTimeInterval(0.7))
        capture(app,"11.06")
        target(app,"advanced-canvas-save");target(app,"advanced-layer-visible-"+uuid(204))
        let eye=el(app,"advanced-layer-visible-"+uuid(204))
        XCTAssertTrue(eye.label.contains("Hide"))
        tap(app,"advanced-layer-visible-"+uuid(204))
        XCTAssertTrue(eye.label.contains("Show"))
        tap(app,"advanced-canvas-save")
        // Close the workspace and verify actual saved note and editable state
        // after an app process restart. Do not re-enter debug sample creation.
        tap(app,"advanced-canvas-back")
        orientation(app,landscape:false)
        let status=el(app,"drawing-status")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@", "Saved"),object:status)],timeout:15),.completed)
        tap(app,"drawing-back")
        XCTAssertTrue(el(app,"home-draw").waitForExistence(timeout:15))
        app.terminate();app.launch()
        let drawingNote=title(app,"Paper Phase 1 riverboat")
        XCTAssertTrue(drawingNote.waitForExistence(timeout:15));reveal(app,drawingNote)
        XCTAssertTrue(drawingNote.isHittable);drawingNote.tap()
        tap(app,"detail-drawing-"+uuid(200))
        tap(app,"drawing-tools-grid");tap(app,"drawing-category-layers");tap(app,"drawing-open-advanced-layers")
        orientation(app,landscape:true)
        XCTAssertTrue(el(app,"advanced-layer-visible-"+uuid(204)).waitForExistence(timeout:15))
        XCTAssertTrue(el(app,"advanced-layer-visible-"+uuid(204)).label.contains("Show"),"Hidden layer state did not survive native Save/reopen")
    }

    /// Additional real compact simulator + OS enlarged-text test.
    /// No fake settings or additional reference screenshots.
    func testNativePaperCompactAccessibility()throws{
        let app=XCUIApplication()
        app.launchArguments.append("--paper-phase1-fixture")
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(el(app,"new-note").waitForExistence(timeout:15))
        XCTAssertLessThanOrEqual(app.frame.width,375.1,"Compact simulator required")
        XCTAssertLessThanOrEqual(app.frame.height,667.1,"Short simulator required")
        target(app,"new-note");target(app,"folders-tab")
        tap(app,"folders-tab")
        XCTAssertTrue(app.staticTexts["My folders"].waitForExistence(timeout:10))
        let travel=el(app,"paper-folder-travel")
        XCTAssertTrue(travel.waitForExistence(timeout:10))
        reveal(app,travel);XCTAssertTrue(travel.isHittable,"Last real folder must remain reachable at enlarged text")
        tap(app,"notes-tab");tap(app,"new-note")
        target(app,"editor-save")
        let titleField=el(app,"note-title")
        titleField.tap();titleField.typeText("Long responsive title for a genuinely small phone")
        let body=el(app,"note-body")
        reveal(app,body);XCTAssertTrue(body.isHittable)
        body.tap();body.typeText("Keyboard, enlarged text, and a saved note.")
        target(app,"editor-save");tap(app,"editor-save")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(app,"note-title"))],timeout:20),.completed)
        app.terminate();app.launch()
        XCTAssertTrue(title(app,"Long responsive title for a genuinely small phone").waitForExistence(timeout:15))
    }
}
