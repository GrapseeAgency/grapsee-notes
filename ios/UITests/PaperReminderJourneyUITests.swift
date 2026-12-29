import XCTest
import UIKit

/// Native local reminder proof for disposable iOS Simulator only. All
/// permission, note edits, stage, save, retry and cancel actions go through
/// the real app/system UI; the separate DEBUG proof reads actual UN center.
final class PaperReminderJourneyUITests: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUpWithError() throws {
        continueAfterFailure=false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Reminder verification is restricted to disposable Simulator, never a personal device.")
        #else
        app=XCUIApplication()
        app.launchArguments=["--paper-phase1-fixture","--paper-reminder-proof","-grapsee.appearance.style","paper"]
        app.launch()
        #endif
    }
    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0)>0,let app {
            let image=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
            image.name="diagnostic-reminder-failure";image.lifetime = .keepAlways;add(image)
            let hierarchy=XCTAttachment(string:"Actual disposable UI\n"+app.debugDescription+"\nSpringBoard:\n"+springboard.debugDescription)
            hierarchy.name="diagnostic-reminder-failure-hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
        }
        try super.tearDownWithError()
    }
    private func el(_ id:String)->XCUIElement {
        // Both genuine failure hierarchies show these exact native types.
        // Do not evaluate every unrelated Home/editor descendant to find a field.
        if id=="note-title" { return app.textFields.matching(identifier:id).firstMatch }
        if id=="note-body" { return app.textViews.matching(identifier:id).firstMatch }
        if id=="editor-save" || id=="editor-cancel" || id=="paper-editor-reminder" {
            return app.buttons.matching(identifier:id).firstMatch
        }
        return app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func awaitEditor(){
        XCTAssertEqual(app.state,.runningForeground,"Actual app foreground required")
        let save=el("editor-save")
        XCTAssertTrue(save.waitForExistence(timeout:25),"Actual editor Save button")
        XCTAssertTrue(el("note-title").waitForExistence(timeout:25),"Actual native title field")
    }
    private func reveal(_ item:XCUIElement){
        for _ in 0..<8 where !item.isHittable {
            guard let s=app.scrollViews.allElementsBoundByIndex.first(where:{$0.isHittable && $0.frame.height>44 && $0.descendants(matching:.any).matching(identifier:item.identifier).firstMatch.exists}) else{break}
            if item.frame.midY<s.frame.midY{s.swipeDown()}else{s.swipeUp()}
        }
    }
    private func tap(_ id:String){
        let item=el(id);XCTAssertTrue(item.waitForExistence(timeout:20),id)
        reveal(item);XCTAssertTrue(item.isHittable,id)
        XCTAssertTrue(item.isEnabled,id+" must be actionable")
        item.tap()
    }
    private func waitEnabled(_ id:String){
        let item=el(id)
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND enabled == true"),object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed,id)
    }
    private func gone(_ id:String){
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:el(id))
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:30),.completed,id)
    }
    private func proof(_ label:String,_ detail:String){
        let a=XCTAttachment(string:"NONCANONICAL disposable native reminder evidence\n"+detail)
        a.name="diagnostic-reminder-"+label;a.lifetime = .keepAlways;add(a)
    }
    private func permission(allow:Bool){
        let alert=springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout:25),"Actual system notification permission alert")
        let content=alert.staticTexts.allElementsBoundByIndex.map{$0.label}.joined(separator:" ").lowercased()
        XCTAssertTrue(content.contains("grapsee notes") && content.contains("notification"),"Unexpected actual system alert: "+content)
        let image=XCTAttachment(data:XCUIScreen.main.screenshot().pngRepresentation,uniformTypeIdentifier:"public.png")
        image.name="diagnostic-reminder-permission-"+(allow ? "allow":"deny");image.lifetime = .keepAlways;add(image)
        let action=alert.buttons[allow ? "Allow":"Don’t Allow"].firstMatch
        if action.exists { action.tap() }
        else{
            // System English punctuation differs between runtime versions.
            let alternate=alert.buttons[allow ? "Allow":"Don't Allow"].firstMatch
            XCTAssertTrue(alternate.exists && alternate.isHittable);alternate.tap()
        }
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:alert)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:20),.completed)
        proof("permission-"+(allow ? "allow":"deny"),content)
    }
    private func begin(_ title:String,_ body:String){
        tap("new-note");awaitEditor()
        let t=el("note-title"),b=el("note-body")
        XCTAssertTrue(t.isHittable && t.isEnabled);t.tap();t.typeText(title)
        XCTAssertTrue(b.waitForExistence(timeout:25));XCTAssertTrue(b.isHittable && b.isEnabled);b.tap();b.typeText(body)
        XCTAssertEqual(t.value as? String,title);XCTAssertEqual(b.value as? String,body)
    }
    private func openSetup(){
        tap("paper-editor-reminder")
        XCTAssertTrue(el("paper-reminder-date").waitForExistence(timeout:15))
        waitEnabled("paper-reminder-confirm")
    }
    private func closeSetup(){
        waitEnabled("paper-reminder-close");tap("paper-reminder-close");gone("paper-reminder-confirm")
        awaitEditor()
    }
    private func save(_ title:String,_ body:String){
        tap("editor-save");gone("note-title")
        let notice=app.staticTexts["Reminder status"]
        if notice.waitForExistence(timeout:15){
            XCTAssertTrue(app.buttons["OK"].waitForExistence(timeout:10));app.buttons["OK"].tap()
        }
        XCTAssertTrue(el("new-note").waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:20),"Actual committed note title")
    }
    private func inbox(){tap("paper-notifications")}
    private func closeInbox(){tap("paper-notifications-close");gone("paper-notifications-close")}
    private func emptyInbox(){
        inbox();XCTAssertTrue(app.staticTexts["No reminders yet"].waitForExistence(timeout:20))
        XCTAssertFalse(springboard.alerts.firstMatch.exists,"Opening Bell never requests permission")
        closeInbox()
    }
    private func statusID(_ label:String)->String{
        let prefix="paper-notification-status-"
        let matcher=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label == %@",prefix,label))
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in matcher.count == 1}),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:25),.completed)
        XCTAssertEqual(matcher.count,1)
        let id=String(matcher.firstMatch.identifier.dropFirst(prefix.count))
        XCTAssertNotNil(UUID(uuidString:id))
        return id
    }
    private func verifyStatus(_ id:String,_ label:String){
        let item=el("paper-notification-status-"+id)
        let e=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label == %@",label),object:item)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:25),.completed)
    }
    private func actualReader(_ title:String){
        XCTAssertTrue(el("expanded-detail").waitForExistence(timeout:20))
        let heading=el("detail-title-resting")
        XCTAssertTrue(heading.waitForExistence(timeout:20),"Actual Paper reader title")
        XCTAssertEqual(heading.label,title)
    }
    private func returnFromEditor(_ title:String){
        tap("editor-cancel");gone("note-title")
        let returned=XCTNSPredicateExpectation(predicate:NSPredicate(block:{_,_ in
            let reader=self.el("expanded-detail"),home=self.el("new-note")
            let back=self.el("paper-page-back")
            return (reader.exists && back.exists && back.isHittable) || (!reader.exists && home.exists && home.isHittable)
        }),object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[returned],timeout:20),.completed,"Actual Cancel returns to reader or Home")
        if el("expanded-detail").exists{
            actualReader(title)
            let back=el("paper-page-back")
            XCTAssertEqual(back.label,"Back");XCTAssertGreaterThanOrEqual(back.frame.width,43.99);XCTAssertGreaterThanOrEqual(back.frame.height,43.99)
            tap("paper-page-back")
        }
        XCTAssertTrue(el("new-note").waitForExistence(timeout:20))
        XCTAssertFalse(el("expanded-detail").exists)
    }
    private func verifySavedBody(_ id:String,_ title:String,_ body:String){
        tap("paper-notification-open-"+id);actualReader(title)
        tap("detail-edit");awaitEditor()
        XCTAssertEqual(el("note-title").value as? String,title)
        XCTAssertEqual(el("note-body").value as? String,body)
        returnFromEditor(title)
    }
    func testNativeReminderDeniedAndStableRetry() {
        emptyInbox()
        begin("Denied reminder proof","Private synthetic body")
        openSetup()
        XCTAssertFalse(springboard.alerts.firstMatch.exists,"Opening setup must not prompt")
        closeSetup()
        openSetup();tap("paper-reminder-confirm");permission(allow:false)
        XCTAssertTrue(el("paper-reminder-staged").waitForExistence(timeout:20))
        XCTAssertTrue(el("paper-reminder-feedback").waitForExistence(timeout:20))
        closeSetup()
        // Reopen same unchanged chosen time and explicitly confirm. iOS
        // will not prompt again after denial; proof verifies stable ID.
        openSetup();tap("paper-reminder-confirm")
        XCTAssertTrue(el("paper-reminder-feedback").waitForExistence(timeout:20))
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        closeSetup()
        save("Denied reminder proof","Private synthetic body")
        inbox();let id=statusID("Not scheduled")
        tap("paper-notification-retry-"+id);verifyStatus(id,"Not scheduled")
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        closeInbox()
        app.terminate();app.launch()
        inbox();verifyStatus(id,"Not scheduled")
        verifySavedBody(id,"Denied reminder proof","Private synthetic body")
        inbox();tap("paper-notification-cancel-"+id)
        gone("paper-notification-"+id)
        proof("denied-proof","Actual denied permission, stage retained, stable failed reminder UUID "+id+" after explicit retry, restart and unchanged saved note contents; actual cancel.")
    }
    private func createGranted(_ title:String,_ body:String)->String{
        emptyInbox()
        begin(title,body);openSetup()
        XCTAssertFalse(springboard.alerts.firstMatch.exists)
        tap("paper-reminder-confirm");permission(allow:true)
        // A granted explicit confirmation dismisses the actual draft
        // sheet. Verify the editor's real stage before committing the note.
        gone("paper-reminder-confirm")
        let stage=el("paper-editor-reminder")
        XCTAssertTrue(stage.waitForExistence(timeout:20))
        XCTAssertEqual(stage.value as? String,"Staged until note Save")
        save(title,body)
        inbox();return statusID("Scheduled on this device")
    }
    func testNativeReminderGrantDiscardCancelAndDelete() {
        let id=createGranted("Scheduled reminder proof","Never include saved content in alerts")
        closeInbox()
        // New independent unpublished draft can be staged/discarded without
        // harming the exact existing scheduled note or posting another alarm.
        begin("Discarded synthetic draft","This must never be committed")
        openSetup();tap("paper-reminder-confirm")
        gone("paper-reminder-confirm")
        XCTAssertEqual(el("paper-editor-reminder").value as? String,"Staged until note Save")
        tap("editor-cancel")
        let discard=app.buttons["Discard changes"]
        XCTAssertTrue(discard.waitForExistence(timeout:15));discard.tap();gone("note-title")
        inbox();verifyStatus(id,"Scheduled on this device")
        closeInbox();app.terminate();app.launch()
        inbox();verifyStatus(id,"Scheduled on this device")
        verifySavedBody(id,"Scheduled reminder proof","Never include saved content in alerts")
        inbox();tap("paper-notification-cancel-"+id);gone("paper-notification-"+id)
        closeInbox()
        // Real saved-note editor can schedule an existing committed note
        // directly, without pretending any new document was saved.
        let saved=app.staticTexts["Scheduled reminder proof"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:20));reveal(saved);saved.tap()
        actualReader("Scheduled reminder proof")
        tap("detail-edit");awaitEditor();openSetup();tap("paper-reminder-confirm")
        XCTAssertTrue(el("paper-reminder-staged").waitForExistence(timeout:20))
        waitEnabled("paper-reminder-close");closeSetup()
        returnFromEditor("Scheduled reminder proof")
        inbox();let second=statusID("Scheduled on this device")
        XCTAssertNotEqual(second,id)
        tap("paper-notification-open-"+second);actualReader("Scheduled reminder proof")
        tap("detail-delete");tap("detail-delete-confirm")
        gone("expanded-detail")
        inbox();gone("paper-notification-"+second)
        proof("grant-proof","Actual grant and OS-scheduled reminder "+id+"; separate draft discard; same saved note reopened; cancel, reschedule "+second+" and actual deletion.")
    }
    func testNativeReminderBeforeReboot(){
        let id=createGranted("Reboot reminder proof","Synthetic persisted reboot note")
        proof("before-reboot","Actual scheduled UUID "+id)
    }
    func testNativeReminderAfterReboot(){
        // The workflow must boot the SAME disposable device with its prior
        // app data, not create a new one. External receipt matches proof IDs.
        inbox();let id=statusID("Scheduled on this device")
        verifySavedBody(id,"Reboot reminder proof","Synthetic persisted reboot note")
        inbox();tap("paper-notification-cancel-"+id);gone("paper-notification-"+id)
        proof("after-reboot","Same-device simulator reboot, actual scheduled UUID "+id+" and note read, actual cancel. OS pending observed via native service after launch, not before process start.")
    }
}
