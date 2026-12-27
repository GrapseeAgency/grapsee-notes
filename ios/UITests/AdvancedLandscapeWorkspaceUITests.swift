import XCTest
import UIKit

/// Actual normal Home → unsaved portrait mark → landscape tool → same
/// document. Never force landscape in the test; the app must request it.
final class AdvancedLandscapeWorkspaceUITests:XCTestCase {
    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement{
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func reveal(_ app:XCUIApplication,_ element:XCUIElement,horizontal:Bool=false){
        guard !element.isHittable else{return}
        let scroll=el(app,"advanced-workspace-horizontal-scroll")
        for attempt in 0..<12{
            if element.exists&&element.isHittable{return}
            if horizontal&&scroll.exists&&scroll.isHittable{
                // Use actual target geometry when available. Search both
                // directions if a lazy off-screen pane has no AX frame yet.
                if element.exists && !element.frame.isEmpty {
                    if element.frame.midX < scroll.frame.midX{scroll.swipeRight()}
                    else{scroll.swipeLeft()}
                }else if attempt<6{scroll.swipeLeft()}else{scroll.swipeRight()}
            }else if app.scrollViews.firstMatch.exists{
                if attempt<6{app.scrollViews.firstMatch.swipeUp()}else{app.scrollViews.firstMatch.swipeDown()}
            }else if attempt<6{app.swipeUp()}else{app.swipeDown()}
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String,horizontal:Bool=false){
        let item=el(app,id)
        _=item.waitForExistence(timeout:12)
        reveal(app,item,horizontal:horizontal)
        XCTAssertTrue(item.exists&&item.isHittable,"Actual reachable action "+id)
        if item.exists&&item.isHittable{item.tap()}
    }
    private func orient(_ app:XCUIApplication,_ id:String,landscape:Bool){
        let deadline=Date().addingTimeInterval(30)
        let item=el(app,id)
        while Date()<deadline{
            let frame=app.frame
            if item.exists && ((frame.width>frame.height)==landscape){return}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        }
        XCTFail("Actual app has not presented "+id+" in requested "+(landscape ? "landscape":"portrait"))
    }
    private func count(_ app:XCUIApplication,_ n:Int){
        let item=el(app,"drawing-canvas")
        let predicate=NSPredicate(format:"value CONTAINS %@","Objects \(n); Layers 1;")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:predicate,object:item)],timeout:15),.completed)
    }
    private struct Frame:Equatable{
        let w:Int,h:Int,rgba:[UInt8]
        init(_ image:UIImage)throws{
            let cg=try XCTUnwrap(image.cgImage);let w=cg.width,h=cg.height
            var bytes=[UInt8](repeating:0,count:w*h*4)
            let rendered=bytes.withUnsafeMutableBytes{raw->Bool in
                guard let p=raw.baseAddress,let ctx=CGContext(data:p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false}
                ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
            }
            XCTAssertTrue(rendered);self.w=w;self.h=h;rgba=bytes
        }
    }
    private func pixels(_ app:XCUIApplication)throws->Frame{
        let canvas=el(app,"drawing-canvas")
        var prior=try Frame(canvas.screenshot().image)
        for _ in 0..<12{
            RunLoop.current.run(until:Date().addingTimeInterval(0.18))
            let current=try Frame(canvas.screenshot().image)
            if current==prior{return current};prior=current
        }
        XCTFail("Actual canvas pixel output did not settle");return prior
    }
    private func setText(_ app:XCUIApplication,_ id:String,_ value:String){
        let field=el(app,id);reveal(app,field,horizontal:true)
        XCTAssertTrue(field.isHittable);field.tap()
        let current=(field.value as? String) ?? ""
        if !current.isEmpty{field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:current.count))}
        field.typeText(value)
        if app.keyboards.firstMatch.exists {
            if app.keyboards.buttons["Done"].exists{app.keyboards.buttons["Done"].tap()}
        }
    }
    func testNativePortraitLandscapeWorkspacesPreserveUnsavedDrawing()throws{
        let app=XCUIApplication()
        XCUIDevice.shared.orientation = .portrait // fixture only, not landscape
        app.launch()
        orient(app,"home-draw",landscape:false);tap(app,"home-draw")
        orient(app,"drawing-canvas",landscape:false);count(app,0)
        let blank=try pixels(app)
        let canvas=el(app,"drawing-canvas")
        canvas.coordinate(withNormalizedOffset:CGVector(dx:0.23,dy:0.44)).press(forDuration:0.08,
            thenDragTo:canvas.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:0.44)))
        count(app,1)
        let stroke=try pixels(app);XCTAssertFalse(blank==stroke,"Portrait stroke must render actual pixels")
        tap(app,"drawing-more");tap(app,"drawing-open-advanced")
        orient(app,"advanced-workspace-brush-library",landscape:true)
        tap(app,"advanced-brush-profile-advanced.studio-pencil",horizontal:true)
        tap(app,"advanced-brush-nav-editor",horizontal:true)
        orient(app,"advanced-workspace-brush-editor",landscape:true)
        tap(app,"advanced-header-back",horizontal:true)
        orient(app,"drawing-canvas",landscape:false);count(app,1)
        XCTAssertTrue(try pixels(app)==stroke,"Same exact editable portrait artwork after tool switch")
        tap(app,"drawing-tools-grid");tap(app,"drawing-category-colour")
        tap(app,"drawing-open-advanced-colour-studio")
        orient(app,"advanced-workspace-colour-studio",landscape:true)
        tap(app,"advanced-colour-mode-hex",horizontal:true)
        setText(app,"advanced-colour-hex-input","#B35D45")
        tap(app,"advanced-colour-hex-apply",horizontal:true)
        tap(app,"advanced-colour-swap",horizontal:true)
        XCTAssertEqual(el(app,"advanced-colour-hex-input").value as? String,"#FFFFFF")
        tap(app,"advanced-colour-swap",horizontal:true)
        XCTAssertEqual(el(app,"advanced-colour-hex-input").value as? String,"#B35D45")
        tap(app,"advanced-colour-generate",horizontal:true)
        tap(app,"advanced-colour-generated-0-save",horizontal:true)
        setText(app,"advanced-colour-palette-name","Landscape proof")
        tap(app,"advanced-colour-palette-save-confirm",horizontal:true)
        tap(app,"advanced-colour-tab-saved",horizontal:true)
        XCTAssertTrue(app.staticTexts["Landscape proof"].waitForExistence(timeout:10))
        // Genuine foreground park/resume of the same in-memory drawing.
        XCUIDevice.shared.press(.home);app.activate()
        orient(app,"advanced-workspace-colour-studio",landscape:true)
        tap(app,"advanced-colour-tab-saved",horizontal:true)
        XCTAssertTrue(app.staticTexts["Landscape proof"].waitForExistence(timeout:10))
        tap(app,"advanced-header-back",horizontal:true)
        orient(app,"drawing-canvas",landscape:false);count(app,1)
        XCTAssertTrue(try pixels(app)==stroke,"Exact prior stroke after colour workspace park/resume")
        tap(app,"drawing-undo");count(app,0)
        XCTAssertTrue(try pixels(app)==blank,"Normal portrait Undo still restores original artwork")
    }
}
