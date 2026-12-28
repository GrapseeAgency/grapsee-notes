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
    private func diagramCounts(_ app:XCUIApplication,_ nodes:Int,_ edges:Int){
        tap(app,"advanced-diagram-tab-data")
        XCTAssertTrue(app.staticTexts["Nodes · \(nodes)"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["Connectors · \(edges)"].waitForExistence(timeout:10))
    }
    private func addDiagramNode(_ app:XCUIApplication,_ title:String){
        tap(app,"advanced-diagram-add-data")
        let field=el(app,"advanced-diagram-create-title");XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();field.typeText(title)
        if app.keyboards.buttons["Done"].exists{app.keyboards.buttons["Done"].tap()}else if app.keyboards.buttons["Return"].exists{app.keyboards.buttons["Return"].tap()}
        tap(app,"advanced-diagram-node-create")
    }
    private func diagramNode(_ app:XCUIApplication,_ title:String)throws->String{
        let item=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-diagram-node-",title)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:10));return item.identifier
    }
    func testTapOnActualConnectorShaftChoosesThatEdgeWithoutMovingArtwork()throws {
        let app=XCUIApplication();_ = try start(app);advanced(app,"diagrams","diagrams")
        diagramCounts(app,0,0);addDiagramNode(app,"West");addDiagramNode(app,"East");diagramCounts(app,2,1)
        let west=try diagramNode(app,"West"),east=try diagramNode(app,"East")
        for (id,x) in [(west,"100"),(east,"700")] {
            tap(app,id);number(app,"advanced-diagram-node-x",x);number(app,"advanced-diagram-node-y","500")
            number(app,"advanced-diagram-node-width","180");number(app,"advanced-diagram-node-height","64")
            tap(app,"advanced-diagram-node-update")
        }
        let edge=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-diagram-edge-","West → East")).firstMatch
        XCTAssertTrue(edge.waitForExistence(timeout:10));tap(app,edge.identifier);tap(app,"advanced-diagram-edge-edit")
        tap(app,"advanced-diagram-connector-straight");tap(app,"advanced-diagram-connector-apply")
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);let before=try pixels(app)
        advanced(app,"diagrams","diagrams");diagramCounts(app,2,1);tap(app,west);tap(app,"advanced-diagram-tab-style")
        let canvas=el(app,"advanced-diagram-node-overlay");reveal(app,canvas)
        XCTAssertTrue(canvas.isHittable)
        let w=Double(canvas.frame.width),h=Double(canvas.frame.height),scale=min(w/1080,h/1536)
        // With the authored equal-height nodes the straight connector spans (280,532) to (700,532).
        let pt=CGVector(dx:((w-1080*scale)/2+490*scale)/w,dy:((h-1536*scale)/2+532*scale)/h)
        canvas.coordinate(withNormalizedOffset:pt).tap()
        let target=el(app,"advanced-diagram-paint-target")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@", "West → East"),object:target)],timeout:10),.completed)
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false)
        XCTAssertEqual(try pixels(app),before,"Picking a connector is not an artwork edit")
    }

    func testDiagramElementPaintTargetsActuallyRenderAndUndoIndependently()throws {
        let app=XCUIApplication();_ = try start(app);advanced(app,"diagrams","diagrams")
        diagramCounts(app,0,0);addDiagramNode(app,"Paint A");addDiagramNode(app,"Paint B");diagramCounts(app,2,1)
        let nodeA=try diagramNode(app,"Paint A"),nodeB=try diagramNode(app,"Paint B")
        let edge=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-diagram-edge-","Paint A → Paint B")).firstMatch
        XCTAssertTrue(edge.waitForExistence(timeout:10));let edgeID=edge.identifier
        func status(_ expected:String,file:StaticString=#filePath,line:UInt=#line) {
            let current=el(app,"advanced-diagram-paint-current");reveal(app,current)
            let expect=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",expected),object:current)
            XCTAssertEqual(XCTWaiter.wait(for:[expect],timeout:10),.completed,file:file,line:line)
        }
        func node(_ id:String){tap(app,"advanced-diagram-tab-data");tap(app,id);tap(app,"advanced-diagram-tab-style")}
        func connector(){tap(app,"advanced-diagram-tab-data");tap(app,edgeID);tap(app,"advanced-diagram-edge-edit")}
        func portrait()throws->Frame{tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);return try pixels(app)}
        let before=try portrait();advanced(app,"diagrams","diagrams")
        node(nodeA);status("Inherited · Fill #E8E1C9")
        tap(app,"advanced-diagram-fill-rust");tap(app,"advanced-diagram-style-apply");status("Custom · Fill #C75D38")
        node(nodeB);status("Inherited · Fill #E8E1C9")
        tap(app,"advanced-diagram-target-diagram");status("Defaults · Fill #E8E1C9")
        let nodeOnly=try portrait();XCTAssertNotEqual(nodeOnly,before,"Changing one node must change actual rendered artwork")
        advanced(app,"diagrams","diagrams");connector();status("Inherited · Line #6B794D")
        tap(app,"advanced-diagram-line-lapis");tap(app,"advanced-diagram-connector-style-apply");status("Custom · Line #4E6C9A")
        let both=try portrait();XCTAssertNotEqual(both,nodeOnly,"Changing only the edge must change actual rendered artwork")
        advanced(app,"diagrams","diagrams");connector();tap(app,"advanced-diagram-paint-inherit");status("Inherited · Line #6B794D")
        XCTAssertEqual(try portrait(),nodeOnly,"Removing edge paint must restore precisely the prior node-only render")
        tap(app,"drawing-undo");XCTAssertEqual(try pixels(app),both,"One undo restores the edge without repainting any node")
        advanced(app,"diagrams","diagrams");node(nodeA);status("Custom · Fill #C75D38");node(nodeB);status("Inherited · Fill #E8E1C9")
        connector();status("Custom · Line #4E6C9A");tap(app,"advanced-diagram-target-diagram");status("Defaults · Fill #E8E1C9")
    }

    func testRealDiagramSmartConnectorNodeMotionAndRemovalUndo()throws{
        let app=XCUIApplication(),marked=try start(app);advanced(app,"diagrams","diagrams")
        tap(app,"advanced-diagram-kind-flowchart");diagramCounts(app,0,0)
        addDiagramNode(app,"Native Start");diagramCounts(app,1,0)
        addDiagramNode(app,"Native Review");diagramCounts(app,2,1)
        let edge=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","advanced-diagram-edge-","Native Start → Native Review")).firstMatch
        XCTAssertTrue(edge.waitForExistence(timeout:10))
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false)
        let connected=try pixels(app);XCTAssertNotEqual(connected,marked,"Actual graph art must render")
        advanced(app,"diagrams","diagrams");diagramCounts(app,2,1);tap(app,try diagramNode(app,"Native Review"))
        let field=el(app,"advanced-diagram-node-x");reveal(app,field)
        func physical(_ id:String)throws->Double{let text=(el(app,id).value as? String ?? "").replacingOccurrences(of:",",with:"");return try XCTUnwrap(Double(text))}
        let old=try physical("advanced-diagram-node-x"),y=try physical("advanced-diagram-node-y"),w=try physical("advanced-diagram-node-width"),h=try physical("advanced-diagram-node-height")
        let dx=old+w<950 ? 90.0 : -90.0
        // Overlay is the actual interactive graph hit region on the same fitted document.
        let canvas=el(app,"advanced-diagram-node-overlay");XCTAssertTrue(canvas.isHittable)
        let cw=Double(canvas.frame.width),ch=Double(canvas.frame.height),scale=min(cw/1080,ch/1536)
        let ax=((cw-1080*scale)/2+(old+w/2)*scale)/cw,ay=((ch-1536*scale)/2+(y+h/2)*scale)/ch
        canvas.coordinate(withNormalizedOffset:.init(dx:ax,dy:ay)).press(forDuration:0.08,thenDragTo:canvas.coordinate(withNormalizedOffset:.init(dx:ax+dx*scale/cw,dy:ay)))
        let movedDeadline=Date().addingTimeInterval(12)
        while Date()<movedDeadline,abs(((try? physical("advanced-diagram-node-x")) ?? old)-old-dx)>5{RunLoop.current.run(until:Date().addingTimeInterval(0.15))}
        XCTAssertEqual(try physical("advanced-diagram-node-x"),old+dx,accuracy:5)
        tap(app,"advanced-canvas-undo");XCTAssertEqual(try physical("advanced-diagram-node-x"),old,accuracy:0.2)
        let moved=old<350 ? "640":"128"
        number(app,"advanced-diagram-node-x",moved);tap(app,"advanced-diagram-node-update")
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false)
        XCTAssertNotEqual(try pixels(app),connected,"Actual moved node and connector change pixels")
        tap(app,"drawing-undo");XCTAssertEqual(try pixels(app),connected)
        advanced(app,"diagrams","diagrams");diagramCounts(app,2,1);tap(app,try diagramNode(app,"Native Review"));tap(app,"advanced-diagram-node-delete");tap(app,"advanced-diagram-node-delete-confirm")
        diagramCounts(app,1,0);tap(app,"advanced-canvas-undo");diagramCounts(app,2,1)
        XCTAssertTrue(edge.waitForExistence(timeout:10));tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false);XCTAssertEqual(try pixels(app),connected)
    }


    func testActualPenDraftAtZoomFinishUndoAndRedo()throws{
        let app=XCUIApplication(),marked=try start(app)
        advanced(app,"vector","vector-paths")
        tap(app,"advanced-canvas-zoom")
        let twice=app.buttons["200%"].firstMatch;XCTAssertTrue(twice.waitForExistence(timeout:5));twice.tap()
        tap(app,"advanced-vector-footer-pen")
        let paper=el(app,"drawing-canvas")
        func at(_ x:CGFloat,_ y:CGFloat)->XCUICoordinate{paper.coordinate(withNormalizedOffset:CGVector(dx:x,dy:y))}
        at(0.32,0.56).tap()
        at(0.49,0.41).press(forDuration:0.10,thenDragTo:at(0.57,0.35))
        at(0.70,0.58).tap()
        XCTAssertTrue(el(app,"advanced-vector-pen-summary").label.contains("3 pen anchors"));count(app,1)
        tap(app,"advanced-vector-pen-remove");XCTAssertTrue(el(app,"advanced-vector-pen-summary").label.contains("2 pen anchors"))
        at(0.69,0.57).tap();tap(app,"advanced-vector-pen-close");count(app,2)
        XCTAssertTrue(objects(app).contains{$0.label.contains("Pen Path")})
        tap(app,"advanced-header-back");orient(app,"drawing-canvas",landscape:false)
        let completed=try pixels(app);XCTAssertNotEqual(completed,marked)
        tap(app,"drawing-undo");count(app,1);XCTAssertEqual(try pixels(app),marked)
        tap(app,"drawing-redo");count(app,2);XCTAssertEqual(try pixels(app),completed)
    }
}
