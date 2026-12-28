import XCTest
import UIKit

/// Native actual physics generation and measured evaluated render displacement.
final class AdvancedPhysicsMotionUITests:XCTestCase{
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
    private func stablePreview(_ app:XCUIApplication)throws->Frame{
        let item=el(app,"advanced-animation-frame-preview");XCTAssertTrue(item.waitForExistence(timeout:12))
        var prior=try Frame(item.screenshot().image)
        for _ in 0..<16{RunLoop.current.run(until:Date().addingTimeInterval(0.18));let next=try Frame(item.screenshot().image);if next==prior{return next};prior=next}
        XCTFail("Actual animation preview did not settle");return prior
    }
    private func renderedTime(_ app:XCUIApplication)->Int?{
        let image=app.images.matching(NSPredicate(format:"label BEGINSWITH %@","Rendered animation frame at ")).firstMatch
        guard image.exists else{return nil};return image.label.split(separator:" ").dropLast().last.flatMap{Int($0)}
    }
    private func assertMotion(_ a:Frame,_ b:Frame,ms:Int){
        XCTAssertEqual(a.w,b.w);XCTAssertEqual(a.h,b.h);guard a.w==b.w,a.h==b.h else{return}
        var positive=0,negative=0,px=0.0,py=0.0,nx=0.0,ny=0.0
        for i in 0..<(a.w*a.h){let k=i*4,base=Int(a.rgba[k])+Int(a.rgba[k+1])+Int(a.rgba[k+2]),next=Int(b.rgba[k])+Int(b.rgba[k+1])+Int(b.rgba[k+2]),d=next-base
            if d>24{positive+=1;px+=Double(i%a.w);py+=Double(i/a.w)}else if d < -24{negative+=1;nx+=Double(i%a.w);ny+=Double(i/a.w)}}
        XCTAssertGreaterThanOrEqual(positive,5);XCTAssertGreaterThanOrEqual(negative,5);guard positive>0,negative>0 else{return}
        let paperHeight=min(Double(a.w)/1080,Double(a.h)/1536)*1536,t=Double(ms)/1000
        let expected=0.5*0.8*t*t*paperHeight
        XCTAssertEqual(abs(py/Double(positive)-ny/Double(negative)),expected,accuracy:max(4,paperHeight*0.025),"Actual physics displacement follows 0.5 g t²")
        XCTAssertEqual(abs(px/Double(positive)-nx/Double(negative)),0,accuracy:max(4,Double(a.w)*0.02),"No horizontal shift on the vertical channel")
    }
    func testActualPhysicsPreviewApplySeekAndUndoPreserveRealPortraitArtwork()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"animation","animation")
        tap(app,"advanced-animation-add-scene");tap(app,"advanced-animation-scene-confirm")
        let onion=app.switches["advanced-animation-onion-enabled"];reveal(app,onion);if onion.value as? String=="1"{onion.tap()};XCTAssertEqual(onion.value as? String,"0")
        tap(app,"advanced-animation-first");let initDeadline=Date().addingTimeInterval(25)
        while Date()<initDeadline,renderedTime(app) != 0{RunLoop.current.run(until:Date().addingTimeInterval(0.15))}
        XCTAssertEqual(renderedTime(app),0);XCTAssertTrue(app.staticTexts["0 tracks"].waitForExistence(timeout:10))
        let before=try stablePreview(app)
        let target=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-animation-target-","Graphite Pencil")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout:10));reveal(app,target);XCTAssertTrue(target.isHittable);target.tap()
        tap(app,"advanced-animation-physics-open");tap(app,"advanced-animation-physics-preview")
        let receipt=el(app,"advanced-animation-physics-key-count");XCTAssertTrue(receipt.waitForExistence(timeout:12));let keys=receipt.label.split(separator:" ").first.flatMap{Int($0)}
        XCTAssertGreaterThan(try XCTUnwrap(keys),2)
        tap(app,"advanced-animation-physics-apply");XCTAssertTrue(app.staticTexts["1 tracks"].waitForExistence(timeout:12))
        let playhead=app.sliders["advanced-animation-playhead"];reveal(app,playhead);XCTAssertTrue(playhead.isHittable);playhead.adjust(toNormalizedSliderPosition:0.1)
        let deadline=Date().addingTimeInterval(25);var time=renderedTime(app) ?? 0
        while Date()<deadline,!(450...550).contains(time){RunLoop.current.run(until:Date().addingTimeInterval(0.15));time=renderedTime(app) ?? 0}
        XCTAssertTrue((450...550).contains(time),"Native slider rendered actual time: \(time)")
        let after=try stablePreview(app);XCTAssertNotEqual(after,before);assertMotion(before,after,ms:time)
        tap(app,"advanced-modern-undo");XCTAssertTrue(app.staticTexts["0 tracks"].waitForExistence(timeout:12))
        let undoDeadline=Date().addingTimeInterval(25);var restored=try stablePreview(app)
        while Date()<undoDeadline,restored != before{RunLoop.current.run(until:Date().addingTimeInterval(0.25));restored=try stablePreview(app)}
        XCTAssertEqual(restored,before,"One actual Undo restores the same evaluated frame")
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
    func testTouchTimelineMovesActualKeyAndClipboardRoundTripIsAtomic()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"animation","animation")
        tap(app,"advanced-animation-add-scene");tap(app,"advanced-animation-scene-confirm")
        tap(app,"advanced-animation-first");tap(app,"advanced-animation-key-add")
        tap(app,"advanced-animation-last");tap(app,"advanced-animation-key-add")
        let lane=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-animation-strip-")).firstMatch
        XCTAssertTrue(lane.waitForExistence(timeout:15));reveal(app,lane);XCTAssertTrue(lane.isHittable)
        func times()->[Int]{guard let v=lane.value as? String,let value=v.components(separatedBy:"; times ").last else{return []};return value.components(separatedBy:", ").compactMap{Int($0)}}
        func point(_ f:CGFloat)->XCUICoordinate{lane.coordinate(withNormalizedOffset:.init(dx:f,dy:0.5))}
        XCTAssertEqual(times(),[0,5000])
        point(0.015).press(forDuration:0.12,thenDragTo:point(0.41))
        let moved=times();XCTAssertEqual(moved.count,2);let first=try XCTUnwrap(moved.first)
        XCTAssertGreaterThan(first,1200);XCTAssertLessThan(first,2800);XCTAssertEqual(moved.last,5000)
        tap(app,"advanced-animation-key-editor");tap(app,"advanced-animation-key-copy")
        let count=el(app,"advanced-animation-clipboard-count")
        XCTAssertEqual(count.label,"1 selected · 1 copied")
        tap(app,"advanced-animation-key-paste")
        let error=el(app,"advanced-animation-feedback");XCTAssertTrue(error.waitForExistence(timeout:4));XCTAssertTrue(error.label.contains("already exists"))
        tap(app,"advanced-animation-key-cut");XCTAssertEqual(count.label,"0 selected · 1 copied")
        tap(app,"advanced-animation-key-paste");XCTAssertEqual(count.label,"1 selected · 1 copied")
        tap(app,"advanced-animation-overlay-close");XCTAssertEqual(times(),moved)
        tap(app,"advanced-animation-key-multi");point(0.985).tap()
        tap(app,"advanced-animation-key-editor");tap(app,"advanced-animation-select-range")
        XCTAssertEqual(count.label,"2 selected · 1 copied")
        tap(app,"advanced-animation-key-remove-selection");tap(app,"advanced-animation-overlay-close")
        XCTAssertTrue(app.staticTexts["0 tracks"].waitForExistence(timeout:10))
        tap(app,"advanced-modern-undo")
        XCTAssertTrue(lane.waitForExistence(timeout:12));XCTAssertEqual(times(),moved,"Deleting both keys is one undo transaction")
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);self.count(app,1);XCTAssertEqual(try pixels(app),marked)
    }

    /// Exercise the selected-key editor from the real Home -> Draw -> Timeline route.
    /// The key list is populated from persisted animation state, not from curve draft values.
    func testOutgoingCurveHandleCancelApplyAndSingleUndo()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"animation","animation")
        tap(app,"advanced-animation-add-scene");tap(app,"advanced-animation-scene-confirm")
        tap(app,"advanced-animation-first");tap(app,"advanced-animation-key-add")
        tap(app,"advanced-animation-last");tap(app,"advanced-animation-key-add")
        let lane=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-animation-strip-")).firstMatch
        XCTAssertTrue(lane.waitForExistence(timeout:12));reveal(app,lane)
        lane.coordinate(withNormalizedOffset:.init(dx:0.015,dy:0.5)).tap()
        tap(app,"advanced-animation-key-editor")
        let first=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","advanced-animation-key-entry-","-0")).firstMatch
        let last=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","advanced-animation-key-entry-","-5000")).firstMatch
        reveal(app,first);XCTAssertTrue(first.exists && last.exists)
        let original=first.label,other=last.label
        func dragHandle(){
            let h=el(app,"advanced-timing-handle-1");reveal(app,h);XCTAssertTrue(h.isHittable)
            let c=h.coordinate(withNormalizedOffset:.init(dx:0.5,dy:0.5))
            c.press(forDuration:0.12,thenDragTo:c.withOffset(.init(dx:-20,dy:-24)))
        }
        tap(app,"advanced-animation-key-curve");dragHandle();tap(app,"advanced-timing-cancel")
        XCTAssertEqual(first.label,original);XCTAssertEqual(last.label,other)
        tap(app,"advanced-animation-key-curve");dragHandle();tap(app,"advanced-timing-apply")
        XCTAssertTrue(first.label.hasSuffix("Custom"));XCTAssertEqual(last.label,other)
        tap(app,"advanced-animation-overlay-close");tap(app,"advanced-modern-undo")
        tap(app,"advanced-animation-key-editor");reveal(app,first)
        XCTAssertEqual(first.label,original);XCTAssertEqual(last.label,other)
        tap(app,"advanced-animation-overlay-close");tap(app,"advanced-header-back")
        orient(app,"drawing-canvas",landscape:false);count(app,1);XCTAssertEqual(try pixels(app),marked)
    }

}
