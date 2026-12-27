import XCTest
import UIKit

// The real Notes Home entry opens the two studio views. Actual synthetic
// strokes, native screenshot pixels, editable Save and relaunch are verified.
final class DrawingStudioUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func element(_ app:XCUIApplication,_ id:String)->XCUIElement {
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func reveal(_ app:XCUIApplication,_ target:XCUIElement,within id:String?=nil) {
        for _ in 0..<18 where !target.exists || !target.isHittable {
            let scroll:XCUIElement?
            if let id=id {
                let exact=element(app,id);scroll=exact.exists ? exact:nil
            }else {
                scroll=app.scrollViews.allElementsBoundByIndex.first{v in v.isHittable && v.frame.height>48 &&
                    (!target.exists || v.descendants(matching:.any).matching(identifier:target.identifier).firstMatch.exists)}
            }
            guard let area=scroll,area.isHittable else{break}
            let down=target.exists && !target.frame.isEmpty && target.frame.midY<area.frame.midY
            let a=area.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.23:0.77))
            let b=area.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.77:0.23))
            a.press(forDuration:0.06,thenDragTo:b)
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String,within:String?=nil) {
        let target=element(app,id)
        if within != nil {reveal(app,target,within:within)}
        XCTAssertTrue(target.waitForExistence(timeout:12),"Missing native control "+id)
        if !target.isHittable{reveal(app,target,within:within)}
        XCTAssertTrue(target.isHittable,"Unreachable native control "+id)
        target.tap()
    }
    private func setText(_ field:XCUIElement,_ value:String) {
        XCTAssertTrue(field.waitForExistence(timeout:10))
        field.tap()
        let old=field.value as? String ?? ""
        if !old.isEmpty{field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))}
        field.typeText(value)
    }
    private func open(_ app:XCUIApplication) {
        tap(app,"home-draw")
        let canvas=element(app,"drawing-canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout:12))
        XCTAssertTrue(canvas.isHittable)
        XCTAssertTrue(app.staticTexts["Untitled Drawing"].exists || element(app,"drawing-title").label.contains("Untitled Drawing"))
    }
    private func rename(_ app:XCUIApplication,_ title:String) {
        tap(app,"drawing-title")
        setText(element(app,"drawing-title-field"),title)
        tap(app,"drawing-title-apply")
        XCTAssertTrue(element(app,"drawing-title").label.contains(title) || app.staticTexts[title].exists)
    }
    private func count(_ app:XCUIApplication,objects:Int,layers:Int) {
        let canvas=element(app,"drawing-canvas")
        let expected="Objects \(objects); Layers \(layers);"
        let predicate=NSPredicate(format:"value BEGINSWITH %@",expected)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:predicate,object:canvas)],timeout:8),.completed)
    }
    private func stroke(_ app:XCUIApplication,y:CGFloat) {
        let canvas=element(app,"drawing-canvas")
        XCTAssertTrue(canvas.isHittable)
        let start=canvas.coordinate(withNormalizedOffset:CGVector(dx:0.24,dy:y))
        let end=canvas.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:y))
        start.press(forDuration:0.07,thenDragTo:end)
    }
    private func capture(_ app:XCUIApplication,_ name:String) {
        let attachment=XCTAttachment(screenshot:app.screenshot())
        attachment.name="drawing-"+name;attachment.lifetime = .keepAlways;add(attachment)
    }
    private struct Pixels {
        let bytes:[UInt8];let width:Int;let height:Int
        init(_ image:UIImage) throws {
            let cg=try XCTUnwrap(image.cgImage)
            width=cg.width;height=cg.height
            var data=[UInt8](repeating:0,count:width*height*4)
            let w=width,h=height
            let success=data.withUnsafeMutableBytes{raw -> Bool in
                guard let ptr=raw.baseAddress,
                      let ctx=CGContext(data:ptr,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                       space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
                ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
            }
            XCTAssertTrue(success);bytes=data
        }
        func difference(_ other:Pixels)->Int {
            XCTAssertEqual(width,other.width);XCTAssertEqual(height,other.height)
            guard width==other.width,height==other.height else{return Int.max}
            var changed=0
            for y in height/10..<(height-height/10) {
                for x in width/10..<(width-width/10){
                    let p=(y*width+x)*4
                    if (0..<3).contains(where:{abs(Int(bytes[p+$0])-Int(other.bytes[p+$0]))>14}){changed+=1}
                }
            }
            return changed
        }
    }
    private func pixels(_ app:XCUIApplication)throws->Pixels {
        let canvas=element(app,"drawing-canvas")
        XCTAssertTrue(canvas.exists)
        return try Pixels(canvas.screenshot().image)
    }

    func testNativeCanvasDrawUndoRedoEraserLayerAndPersistedReopen() throws {
        let app=XCUIApplication();app.launch()
        let title="Drawing fixture "+String(UUID().uuidString.prefix(8))
        open(app);count(app,objects:0,layers:1)
        let canvas=element(app,"drawing-canvas")
        XCTAssertGreaterThan(canvas.frame.width,app.frame.width*0.68)
        XCTAssertGreaterThan(canvas.frame.height,app.frame.height*0.46)
        XCTAssertFalse(element(app,"drawing-undo").isEnabled)
        XCTAssertFalse(element(app,"drawing-redo").isEnabled)
        capture(app,"native-blank-canvas")
        let rail=element(app,"drawing-rail-scroll")
        XCTAssertTrue(rail.exists && rail.isHittable)
        for tool in ["pencil","brush","ink","eraser","blend","shapes","select","layers","colour","guides","text","transform","import","fill","more"]{
            let target=element(app,"drawing-toolbar-"+tool)
            reveal(app,target,within:"drawing-rail-scroll")
            XCTAssertTrue(target.exists && target.isHittable,"Unreachable actual reference rail "+tool)
            // A native frame can differ by one subpixel at a scaled device.
            XCTAssertGreaterThanOrEqual(target.frame.height,43.5,"Rail control is too short: "+tool)
        }
        for _ in 0..<18 where !element(app,"drawing-toolbar-pencil").isHittable {rail.swipeDown()}
        XCTAssertTrue(element(app,"drawing-toolbar-pencil").isHittable)
        rename(app,String(title))
        tap(app,"drawing-toolbar-pencil",within:"drawing-rail-scroll")
        let blank=try pixels(app)
        stroke(app,y:0.37);count(app,objects:1,layers:1)
        let drawn=try pixels(app), ink=blank.difference(drawn)
        XCTAssertGreaterThan(ink,60,"Real pencil gesture must alter native canvas pixels")
        tap(app,"drawing-undo");count(app,objects:0,layers:1)
        XCTAssertLessThan(blank.difference(try pixels(app)),max(15,ink/8))
        tap(app,"drawing-redo");count(app,objects:1,layers:1)
        XCTAssertLessThan(drawn.difference(try pixels(app)),max(15,ink/8))
        tap(app,"drawing-toolbar-eraser",within:"drawing-rail-scroll")
        let size=element(app,"drawing-brush-size")
        XCTAssertTrue(size.exists);size.coordinate(withNormalizedOffset:CGVector(dx:0.78,dy:0.55)).tap()
        stroke(app,y:0.37);count(app,objects:2,layers:1)
        let erased=try pixels(app)
        XCTAssertGreaterThan(drawn.difference(erased),40)
        XCTAssertLessThan(blank.difference(erased),ink,"Actual eraser removes pixels")
        tap(app,"drawing-undo");count(app,objects:1,layers:1)
        XCTAssertLessThan(drawn.difference(try pixels(app)),max(15,ink/8))
        tap(app,"drawing-layers");tap(app,"drawing-layer-add");tap(app,"drawing-panel-close")
        count(app,objects:1,layers:2)
        tap(app,"drawing-toolbar-ink",within:"drawing-rail-scroll");stroke(app,y:0.64);count(app,objects:2,layers:2)
        let layered=try pixels(app)
        XCTAssertGreaterThan(drawn.difference(layered),60)
        tap(app,"drawing-save")
        let status=element(app,"drawing-status")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@", "Saved"),object:status)],timeout:15),.completed)
        capture(app,"native-saved-layers")
        tap(app,"drawing-back")
        XCTAssertTrue(element(app,"home-draw").waitForExistence(timeout:10))
        app.terminate();app.launch()
        // Reopen through the actual local note record. No direct model fixture
        // or seed is allowed to stand in for a successful Save.
        tap(app,"search-notes")
        setText(element(app,"search-input"),String(title));tap(app,"search-submit")
        let result=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","expanded-note-",String(title))).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:12));XCTAssertTrue(result.isHittable);result.tap()
        let attachment=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","detail-drawing-")).firstMatch
        XCTAssertTrue(attachment.waitForExistence(timeout:12));reveal(app,attachment);XCTAssertTrue(attachment.isHittable);attachment.tap()
        count(app,objects:2,layers:2)
        let reopened=try pixels(app)
        XCTAssertGreaterThan(blank.difference(reopened),80)
        XCTAssertLessThan(layered.difference(reopened),max(30,blank.difference(layered)/7))
        capture(app,"native-reopened-layers")
    }

    func testNativeToolsLibraryRealTwentyOneCategoriesAndBrush() throws {
        let app=XCUIApplication();app.launch();open(app);tap(app,"drawing-tools-grid")
        XCTAssertTrue(element(app,"drawing-library").waitForExistence(timeout:10))
        capture(app,"native-tools-library")
        let expected:[(String,String)]=[("pencils","pencil.graphite"),("ink","ink.fine"),("painting","paint.watercolour"),
            ("textured","texture.grain"),("erasing","erase.hard"),("colour","color.pick"),("shapes","shape.rectangle"),
            ("vector","path.pen"),("selection","select.rect"),("layers","layer.manage"),("transform","transform.move"),
            ("guides","guide.grid"),("canvas","paper.size"),("text","text.insert"),("diagrams","diagram.connector"),
            ("effects","effect.grayscale"),("materials","stamp.leaf"),("stylus","stylus.pressure"),("animation","frame.manage"),
            ("import-export","export.png"),("presets","preset.save")]
        for (category,tool) in expected {
            tap(app,"drawing-category-"+category,within:"drawing-library-scroll")
            let target=element(app,"drawing-tool-"+tool)
            XCTAssertTrue(target.waitForExistence(timeout:10),"Reference category has no genuine tool: "+category)
            reveal(app,target);XCTAssertTrue(target.isHittable)
            tap(app,"drawing-panel-close")
        }
        let search=element(app,"drawing-search");setText(search,"Watercolour")
        let target=element(app,"drawing-tool-paint.watercolour")
        XCTAssertTrue(target.waitForExistence(timeout:10));reveal(app,target)
        tap(app,"drawing-favourite-paint.watercolour")
        tap(app,"drawing-filter-favourites")
        XCTAssertTrue(target.waitForExistence(timeout:8));tap(app,"drawing-tool-paint.watercolour")
        count(app,objects:0,layers:1)
        let blank=try pixels(app);stroke(app,y:0.5);count(app,objects:1,layers:1)
        XCTAssertGreaterThan(blank.difference(try pixels(app)),40)
        tap(app,"drawing-tools-grid");tap(app,"drawing-filter-recent")
        XCTAssertTrue(element(app,"drawing-tool-paint.watercolour").waitForExistence(timeout:8))
        tap(app,"drawing-filter-custom");tap(app,"drawing-filter-packs")
    }

    func testNativePNGExportPresentsRealFilesAndSaves() throws {
        let app=XCUIApplication();app.launch();open(app)
        let title="FixtureDraw-"+String(UUID().uuidString.prefix(8))
        rename(app,String(title));stroke(app,y:0.5);count(app,objects:1,layers:1)
        tap(app,"drawing-more");tap(app,"drawing-export");tap(app,"drawing-export-png")
        let previewReceipt=element(app,"drawing-export-receipt")
        XCTAssertTrue(previewReceipt.waitForExistence(timeout:20),"Export must generate real data")
        XCTAssertTrue(previewReceipt.label.contains("PNG"))
        XCTAssertTrue(element(app,"drawing-export-preview").exists,"Real rendered PNG preview missing")
        capture(app,"native-png-rendered-preview")
        tap(app,"drawing-export-save-file")
        // FileExporter is the actual system UI. Its Save completion, not a
        // selected menu label, is the observable native transfer result.
        let save=app.buttons.matching(NSPredicate(format:"label == %@", "Save")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout:20),"No native Files export destination")
        XCTAssertTrue(save.isHittable);save.tap()
        let receipt=element(app,"drawing-feedback")
        XCTAssertTrue(receipt.waitForExistence(timeout:20),"No actual export completion feedback")
        XCTAssertTrue(receipt.label.localizedCaseInsensitiveContains("export"))
        XCTAssertFalse(receipt.label.localizedCaseInsensitiveContains("failed"))
        capture(app,"native-png-export")
    }
}
