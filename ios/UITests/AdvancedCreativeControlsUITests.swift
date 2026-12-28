import XCTest
import UIKit

/// Actual native landscape controls, not fixture-injected state or screenshot-only acceptance.
final class AdvancedCreativeControlsUITests:XCTestCase{
    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    private func orient(_ app:XCUIApplication,_ id:String,landscape:Bool){
        let deadline=Date().addingTimeInterval(30),item=el(app,id)
        while Date()<deadline{if item.exists && ((app.frame.width>app.frame.height)==landscape){return};RunLoop.current.run(until:Date().addingTimeInterval(0.15))}
        XCTFail("Actual workspace not presented in requested orientation: "+id)
    }
    private func reveal(_ app:XCUIApplication,_ item:XCUIElement){
        for attempt in 0..<16{
            if item.exists && item.isHittable{return}
            let root=el(app,"advanced-workspace-horizontal-scroll")
            if root.exists,root.isHittable,item.exists,!item.frame.isEmpty,(item.frame.midX<app.frame.minX || item.frame.midX>app.frame.maxX){
                if item.frame.midX<root.frame.midX{root.swipeRight()}else{root.swipeLeft()};continue
            }
            let scrolls=app.scrollViews.allElementsBoundByIndex.filter{$0.isHittable && $0.identifier != "advanced-workspace-horizontal-scroll"}
            if let scroll=scrolls.first(where:{s in item.exists && item.frame.midX>=s.frame.minX && item.frame.midX<=s.frame.maxX}) ?? scrolls.last{
                if item.exists && !item.frame.isEmpty{if item.frame.midY<scroll.frame.midY{scroll.swipeDown()}else{scroll.swipeUp()}}
                else if attempt<8{scroll.swipeUp()}else{scroll.swipeDown()}
            }else if root.exists,root.isHittable{if attempt<8{root.swipeLeft()}else{root.swipeRight()}}
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String){let item=el(app,id);_=item.waitForExistence(timeout:12);reveal(app,item);XCTAssertTrue(item.exists&&item.isHittable,"Actual reachable action "+id);if item.isHittable{item.tap()}}
    private func count(_ app:XCUIApplication,_ n:Int){let item=el(app,"drawing-canvas"),predicate=NSPredicate(format:"value CONTAINS %@", "Objects \(n);");XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:predicate,object:item)],timeout:15),.completed)}
    private func selected(_ app:XCUIApplication,_ n:Int){let p=NSPredicate(format:"value CONTAINS %@","Selected objects \(n);");XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:p,object:el(app,"drawing-canvas"))],timeout:15),.completed)}
    private struct Frame:Equatable{
        let w:Int,h:Int,rgba:[UInt8]
        init(_ image:UIImage)throws{let cg=try XCTUnwrap(image.cgImage),w=cg.width,h=cg.height;var bytes=[UInt8](repeating:0,count:w*h*4)
            let ok=bytes.withUnsafeMutableBytes{raw->Bool in guard let p=raw.baseAddress,let ctx=CGContext(data:p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false};ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true}
            XCTAssertTrue(ok);self.w=w;self.h=h;rgba=bytes}
    }
    private func pixels(_ app:XCUIApplication)throws->Frame{let canvas=el(app,"drawing-canvas");var prior=try Frame(canvas.screenshot().image);for _ in 0..<12{RunLoop.current.run(until:Date().addingTimeInterval(0.18));let current=try Frame(canvas.screenshot().image);if current==prior{return current};prior=current};XCTFail("Actual canvas pixels did not settle");return prior}
    private func stroke(_ app:XCUIApplication,_ a:CGVector,_ b:CGVector){let c=el(app,"drawing-canvas");XCTAssertTrue(c.isHittable);c.coordinate(withNormalizedOffset:a).press(forDuration:0.08,thenDragTo:c.coordinate(withNormalizedOffset:b))}
    private func start(_ app:XCUIApplication)throws->Frame{
        XCUIDevice.shared.orientation = .portrait // fixture only; app requests landscape.
        app.launch();orient(app,"home-draw",landscape:false);tap(app,"home-draw");orient(app,"drawing-canvas",landscape:false);count(app,0)
        let blank=try pixels(app);stroke(app,CGVector(dx:0.22,dy:0.22),CGVector(dx:0.42,dy:0.22));count(app,1);let marked=try pixels(app);XCTAssertNotEqual(blank,marked);return marked
    }
    private func advanced(_ app:XCUIApplication,_ category:String,_ route:String){tap(app,"drawing-tools-grid");tap(app,"drawing-category-"+category);tap(app,"drawing-open-advanced-"+route);orient(app,"advanced-workspace-"+route,landscape:true)}
    private func awaitRenderedChange(_ app:XCUIApplication,_ original:Frame)throws{
        let deadline=Date().addingTimeInterval(30)
        while Date()<deadline{let render=try pixels(app);if render != original{XCTAssertEqual(render.w,original.w);XCTAssertEqual(render.h,original.h);return};RunLoop.current.run(until:Date().addingTimeInterval(0.25))}
        XCTFail("Actual material/effect renderer did not produce changed pixels")
    }
    private func portrait(_ app:XCUIApplication){tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false)}
    private func actualCard(_ app:XCUIApplication,_ id:String){
        let matches=app.descendants(matching:.any).matching(identifier:id)
        for _ in 0..<10{if let actual=matches.allElementsBoundByIndex.first(where:{$0.isHittable}){actual.tap();return};let item=matches.firstMatch;reveal(app,item)}
        XCTFail("Actual card not hittable: "+id)
    }
    func testEditableStickerCapturePlacementUndoAndShelfReopen()throws {
        let app=XCUIApplication(),marked=try start(app),name="Sticker-"+String(UUID().uuidString.prefix(6))
        advanced(app,"materials","materials");tap(app,"advanced-material-tab-stamps");tap(app,"advanced-material-sticker-shelf")
        tap(app,"advanced-sticker-create")
        let object=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-sticker-source-")).firstMatch
        XCTAssertTrue(object.waitForExistence(timeout:8));object.tap()
        let field=el(app,"advanced-sticker-name");field.tap();field.typeText(name+"\n")
        tap(app,"advanced-sticker-save")
        let item=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-sticker-entry-",name)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:10));item.tap()
        tap(app,"advanced-sticker-insert");tap(app,"advanced-sticker-close");count(app,2)
        portrait(app);count(app,2);XCTAssertNotEqual(try pixels(app),marked)
        tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
        advanced(app,"materials","materials");tap(app,"advanced-material-tab-stamps");tap(app,"advanced-material-sticker-shelf")
        XCTAssertTrue(item.waitForExistence(timeout:10));item.tap();tap(app,"advanced-sticker-remove");tap(app,"advanced-sticker-remove-confirm")
        let absent=NSPredicate(format:"exists == false")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:absent,object:item)],timeout:8),.completed)
    }
    func testPhysicalMangaToneChangesPixelsAndUndo()throws {
        let app=XCUIApplication(),marked=try start(app);advanced(app,"effects","effects")
        tap(app,"advanced-effects-category-artistic");tap(app,"advanced-effects-add-manga-screentone")
        tap(app,"advanced-tone-pattern-0");XCTAssertTrue(app.buttons["Lines"].waitForExistence(timeout:8));app.buttons["Lines"].tap()
        let period=app.sliders["advanced-tone-period-0"]
        reveal(app,period);XCTAssertTrue(period.isHittable);period.adjust(toNormalizedSliderPosition:0.3)
        tap(app,"advanced-tone-preserve-0");tap(app,"advanced-effects-stack-apply");portrait(app)
        count(app,1);try awaitRenderedChange(app,marked)
        tap(app,"drawing-undo");XCTAssertEqual(try pixels(app),marked)
    }

    func testRealMaterialLayerTextureChangesActualPixelsAndUndo()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"materials","materials")
        actualCard(app,"advanced-material-profile-watercolour-paper");tap(app,"advanced-material-apply")
        portrait(app);count(app,1);try awaitRenderedChange(app,marked)
        tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
    func testRealExposureNativeSliderApplyAndExactUndo()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"effects","effects");tap(app,"advanced-effects-tab-adjust")
        let slider=app.sliders["advanced-effects-adjust-exposure"];reveal(app,slider);XCTAssertTrue(slider.isHittable)
        slider.adjust(toNormalizedSliderPosition:0.75)
        let value=el(app,"advanced-effects-adjust-exposure-value");XCTAssertTrue(value.exists)
        let exposure=Double((value.value as? String ?? "").replacingOccurrences(of:",",with:"."))
        XCTAssertEqual(try XCTUnwrap(exposure),1.5,accuracy:0.15)
        tap(app,"advanced-effects-adjust-apply");portrait(app);count(app,1);try awaitRenderedChange(app,marked)
        tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
    func testRealFingerDrawingSettingPreventsTouchInkAndPersistsAcrossRoute()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"stylus","stylus");tap(app,"advanced-stylus-tab-palm")
        let finger=app.switches["advanced-stylus-finger-drawing"];reveal(app,finger);XCTAssertEqual(finger.value as? String,"1");finger.tap();XCTAssertEqual(finger.value as? String,"0")
        portrait(app);stroke(app,CGVector(dx:0.22,dy:0.55),CGVector(dx:0.60,dy:0.55));RunLoop.current.run(until:Date().addingTimeInterval(0.5));count(app,1);XCTAssertEqual(try pixels(app),marked)
        advanced(app,"stylus","stylus");tap(app,"advanced-stylus-tab-palm");reveal(app,finger);XCTAssertEqual(finger.value as? String,"0");finger.tap();XCTAssertEqual(finger.value as? String,"1")
        portrait(app);stroke(app,CGVector(dx:0.22,dy:0.55),CGVector(dx:0.60,dy:0.55));count(app,2);XCTAssertNotEqual(try pixels(app),marked)
        // This proves actual finger-touch behavior only. No fake physical Apple Pencil force, tilt or battery evidence.
    }
    func testRealNamedVectorPresetSurvivesArtworkUndoAndRecreatesEditableGeometry()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"shapes","shapes")
        tap(app,"advanced-shape-card-rectangle");tap(app,"advanced-shape-footer-insert");count(app,2);selected(app,1);portrait(app);count(app,2)
        advanced(app,"presets","presets");tap(app,"advanced-presets-tab-vector");tap(app,"advanced-presets-create")
        let name=el(app,"advanced-preset-name");XCTAssertTrue(name.waitForExistence(timeout:10));name.tap();name.typeText("Native Geometry Preset")
        if app.keyboards.buttons["Done"].exists{app.keyboards.buttons["Done"].tap()}
        tap(app,"advanced-preset-create-confirm")
        let card=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-preset-card-","Native Geometry Preset")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout:12));let cardId=card.identifier
        portrait(app);tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
        // The actual named preset remains a local stored preference, independent of artwork Undo.
        advanced(app,"presets","presets");tap(app,"advanced-presets-tab-vector");tap(app,cardId);tap(app,"advanced-preset-apply")
        portrait(app);count(app,2);XCTAssertNotEqual(try pixels(app),marked)
        tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
    func testDeviceLibraryRestoresADeletedDrawingPresetWithoutChangingArtwork()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"shapes","shapes")
        tap(app,"advanced-shape-card-rectangle");tap(app,"advanced-shape-footer-insert");portrait(app);count(app,2)
        advanced(app,"presets","presets");tap(app,"advanced-presets-tab-vector");tap(app,"advanced-presets-create")
        let title="Shelf "+String(UUID().uuidString.prefix(8))
        let name=el(app,"advanced-preset-name");name.tap();name.typeText(title)
        if app.keyboards.buttons["Done"].exists{app.keyboards.buttons["Done"].tap()};tap(app,"advanced-preset-create-confirm")
        let card=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-preset-card-",title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout:12));let cardId=card.identifier;tap(app,cardId)
        tap(app,"advanced-presets-open-device-library");tap(app,"advanced-device-presets-save")
        let saved=el(app,"advanced-device-presets-feedback")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label BEGINSWITH %@","Saved to the device library."),object:saved)],timeout:12),.completed)
        tap(app,"advanced-device-presets-clear");tap(app,"advanced-device-presets-cancel-confirm");tap(app,"advanced-device-presets-close")
        tap(app,"advanced-preset-delete");tap(app,"advanced-preset-delete-confirm");XCTAssertFalse(el(app,cardId).exists)
        tap(app,"advanced-presets-open-device-library");tap(app,"advanced-device-presets-apply")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","available in this drawing"),object:saved)],timeout:12),.completed)
        tap(app,"advanced-device-presets-close");XCTAssertTrue(el(app,cardId).waitForExistence(timeout:12))
        portrait(app);count(app,2);tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
}
