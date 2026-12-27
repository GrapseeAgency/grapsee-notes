import XCTest
import UIKit

/// Real normal-entry advanced geometry/measurement interactions. No forced landscape.
final class AdvancedGeometryWorkspaceUITests:XCTestCase{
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
    private func number(_ app:XCUIApplication,_ id:String,_ value:String){let field=el(app,id);reveal(app,field);XCTAssertTrue(field.isHittable);field.tap();let prior=(field.value as? String) ?? "";if !prior.isEmpty{field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:prior.count))};field.typeText(value)
        if app.keyboards.buttons["Done"].exists{app.keyboards.buttons["Done"].tap()}else if app.keyboards.buttons["Return"].exists{app.keyboards.buttons["Return"].tap()}}
    private func objects(_ app:XCUIApplication)->[XCUIElement]{app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","advanced-vector-object-")).allElementsBoundByIndex}
    func testRealLandscapeShapesNodesBooleanUndoAndPortraitReturn()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"shapes","shapes")
        tap(app,"advanced-shape-card-rectangle");tap(app,"advanced-shape-footer-insert");count(app,2)
        tap(app,"advanced-shape-card-ellipse");number(app,"advanced-shape-x","280");tap(app,"advanced-shape-footer-insert");count(app,3)
        tap(app,"advanced-shape-footer-path");orient(app,"advanced-workspace-vector-paths",landscape:true);XCTAssertEqual(objects(app).count,2)
        let ids=objects(app).map(\.identifier);tap(app,"advanced-vector-clear-selection");tap(app,ids[0]);selected(app,1)
        tap(app,"advanced-vector-footer-edit");XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","4 nodes")).firstMatch.waitForExistence(timeout:10))
        tap(app,"advanced-vector-add-node");XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","5 nodes")).firstMatch.waitForExistence(timeout:10));count(app,3)
        tap(app,"advanced-vector-multi-select");tap(app,ids[1]);selected(app,2)
        tap(app,"advanced-vector-footer-boolean");tap(app,"advanced-vector-boolean-union");count(app,2)
        XCTAssertEqual(objects(app).count,1);tap(app,"advanced-canvas-undo");count(app,3);XCTAssertEqual(objects(app).count,2)
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);count(app,3)
        XCTAssertNotEqual(try pixels(app),marked,"Actual vector art visible on original document")
    }
    func testRealGuideMeasurementUsesCalibratedUnitsAndReturnsSameInk()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"guides","guides")
        tap(app,"advanced-guides-grid-square");tap(app,"advanced-guides-tab-perspective");tap(app,"advanced-guides-perspective-two")
        XCTAssertTrue(el(app,"advanced-guides-vanishing-index").exists)
        tap(app,"advanced-guides-tab-measure")
        number(app,"advanced-guides-measure-ax","0");number(app,"advanced-guides-measure-ay","0");number(app,"advanced-guides-measure-bx","300");number(app,"advanced-guides-measure-by","400")
        tap(app,"advanced-guides-measure-unit");let cm=app.buttons["cm"].firstMatch;XCTAssertTrue(cm.waitForExistence(timeout:10));cm.tap()
        let receipt=app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@","Length ")).firstMatch;XCTAssertTrue(receipt.waitForExistence(timeout:10))
        let value=receipt.label.split(separator:" ").dropFirst().first.flatMap{Double($0)};XCTAssertEqual(try XCTUnwrap(value),500*2.54/300,accuracy:0.03)
        tap(app,"advanced-guides-measure-canvas");stroke(app,CGVector(dx:0.42,dy:0.5),CGVector(dx:0.58,dy:0.5))
        XCTAssertTrue(el(app,"advanced-guides-canvas-measure-result").waitForExistence(timeout:10));count(app,1)
        tap(app,"advanced-guides-measure-clear");tap(app,"advanced-guides-clear");tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);count(app,1);XCTAssertEqual(try pixels(app),marked)
    }
}
