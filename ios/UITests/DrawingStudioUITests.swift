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
    private func gesture(_ app:XCUIApplication,_ x0:CGFloat,_ y0:CGFloat,_ x1:CGFloat,_ y1:CGFloat) {
        let canvas=element(app,"drawing-canvas")
        XCTAssertTrue(canvas.isHittable)
        let start=canvas.coordinate(withNormalizedOffset:CGVector(dx:x0,dy:y0))
        let end=canvas.coordinate(withNormalizedOffset:CGVector(dx:x1,dy:y1))
        start.press(forDuration:0.07,thenDragTo:end)
    }
    private func stroke(_ app:XCUIApplication,y:CGFloat){gesture(app,0.24,y,0.75,y)}
    private let railIDs=["pencil","brush","ink","eraser","blend","shapes","select","layers","colour","guides","text","transform","import","fill","more"].map{"drawing-toolbar-"+$0}
    private let familyIDs=["essential","sketch","inking","painting","textures","artistic"].map{"drawing-family-"+$0}
    private let filterIDs=["all","recent","favourites","custom","packs"].map{"drawing-filter-"+$0}
    private let categoryIDs=["pencils","ink","painting","textured","erasing","colour","shapes","vector","selection","layers","transform","guides","canvas","text","diagrams","effects","materials","stylus","animation","import-export","presets"].map{"drawing-category-"+$0}
    private func fitting(_ app:XCUIApplication)->Bool {
        app.frame.width>=350 && app.frame.height/app.frame.width*934>=1600
    }
    private func geometry(_ app:XCUIApplication,library:Bool)->String {
        let scale=934/max(1,app.frame.width)
        let ids=library ? ["drawing-library","drawing-search","drawing-library-filters","drawing-library-scroll","drawing-library-recent-shelf","drawing-library-favourites-shelf","drawing-library-footer"]+filterIDs+categoryIDs :
            ["drawing-studio","drawing-back","drawing-undo","drawing-redo","drawing-zoom","drawing-save","drawing-more","drawing-title","drawing-canvas","drawing-rail","drawing-rail-scroll","drawing-brush-panel","drawing-family-rail","drawing-tools-grid"]+railIDs+familyIDs
        var lines=["screen=\(app.frame.width)x\(app.frame.height) referenceFitting=\(fitting(app))"]
        for id in ids {
            let target=element(app,id)
            if target.exists {
                let r=target.frame
                let normalized=CGRect(x:r.minX*scale,y:r.minY*scale,width:r.width*scale,height:r.height*scale)
                lines.append(id+"="+NSCoder.string(for:normalized)+" hittable="+String(target.isHittable))
            }
        }
        return lines.joined(separator:"\n")
    }
    private func enforceGeometry(_ app:XCUIApplication,library:Bool) {
        let scale=934/max(1,app.frame.width),h=app.frame.height*scale
        func r(_ id:String)->CGRect{
            let item=element(app,id)
            XCTAssertTrue(item.exists,"Missing actual reference geometry "+id)
            let f=item.frame;return CGRect(x:f.minX*scale,y:f.minY*scale,width:f.width*scale,height:f.height*scale)
        }
        func contained(_ ids:[String],_ container:String,_ minHeight:CGFloat){
            let outer=r(container)
            for id in ids{
                let item=element(app,id);XCTAssertTrue(item.exists && item.isHittable,"Unreachable visible reference control "+id)
                let rect=r(id)
                XCTAssertGreaterThanOrEqual(rect.height,minHeight, id)
                XCTAssertTrue(outer.insetBy(dx:-4,dy:-4).contains(rect),"Partially clipped control "+id)
            }
        }
        guard fitting(app) else{return}
        if !library {
            let canvas=r("drawing-canvas")
            XCTAssertTrue((113...163).contains(canvas.minX)&&(895...934).contains(canvas.maxX),"Canvas left/right reference")
            XCTAssertTrue((195...300).contains(canvas.minY)&&abs(canvas.maxY-(h-336))<=68,"Canvas vertical reference")
            let heads=["drawing-back","drawing-undo","drawing-redo","drawing-zoom","drawing-save","drawing-more"].map(r)
            XCTAssertLessThanOrEqual((heads.map(\.midY).max() ?? 0)-(heads.map(\.midY).min() ?? 0),46,"Single reference header")
            for pair in zip(heads,heads.dropFirst()){XCTAssertLessThanOrEqual(pair.0.maxX,pair.1.minX+4,"Header targets overlap")}
            let railContainer=element(app,"drawing-rail").exists ? "drawing-rail":"drawing-rail-scroll"
            contained(railIDs,railContainer,48);contained(familyIDs,"drawing-family-rail",42)
            let rail=railIDs.map(r)
            for pair in zip(rail,rail.dropFirst()){XCTAssertLessThanOrEqual(pair.0.maxY,pair.1.minY+4,"Rail hit areas overlap")}
        } else {
            contained(filterIDs,"drawing-library-filters",36);contained(categoryIDs,"drawing-library-scroll",49)
            let search=r("drawing-search"),first=r("drawing-category-pencils")
            XCTAssertTrue((116...210).contains(search.minY)&&search.maxY<=254,"Search reference anchor")
            XCTAssertTrue((480...605).contains(first.minY)&&(54...105).contains(first.height),"Category rows reference anchor and height")
            XCTAssertLessThanOrEqual(r("drawing-category-presets").maxY,r("drawing-library-footer").minY+4)
            XCTAssertLessThanOrEqual(abs(r("drawing-library-footer").minY-(h-174)),75)
        }
    }
    private func capture(_ app:XCUIApplication,_ name:String) {
        let library=name.contains("tools-library"),preview=name.contains("rendered-preview")
        let expected=library ? "drawing-library":preview ? "drawing-export-preview":"drawing-canvas"
        let marker=element(app,expected)
        let actualAction=element(app,library ? "drawing-search":preview ? "drawing-export-save-file":"drawing-save")
        XCTAssertTrue(marker.waitForExistence(timeout:10) && !marker.frame.isEmpty && actualAction.waitForExistence(timeout:8) && actualAction.isHittable,
                      "Actual reference route and real native action not presented "+expected)
        let route=library ? "tools":preview || name.contains("png-export") ? "export":"canvas"
        var previous:Pixels?;var previousHierarchy:String?
        for _ in 0..<12{
            XCTAssertEqual(app.state,.runningForeground)
            let before=app.debugDescription
            guard before.contains(expected),!(element(app,"home-draw").exists && element(app,"home-draw").isHittable) else {Thread.sleep(forTimeInterval:0.22);continue}
            let screenshot=app.screenshot()
            let after=app.debugDescription
            if let sample=try? Pixels(screenshot.image),let old=previous,old.difference(sample)==0,before==after,previousHierarchy==before{
                let attachment=XCTAttachment(screenshot:screenshot)
                attachment.name="drawing-"+name;attachment.lifetime = .keepAlways;add(attachment)
                let receipt=XCTAttachment(string:"route="+route+"\ncapture="+name+"\nstable_frames=2\n"+geometry(app,library:library)+"\n"+after)
                receipt.name="drawing-"+name+"-hierarchy";receipt.lifetime = .keepAlways;add(receipt)
                return
            }
            previous=try? Pixels(screenshot.image);previousHierarchy=after==before ? before:nil
            Thread.sleep(forTimeInterval:0.23)
        }
        let diagnostic=XCTAttachment(screenshot:app.screenshot())
        diagnostic.name="drawing-"+name+"-unverified";diagnostic.lifetime = .keepAlways;add(diagnostic)
        XCTFail("Native drawing route did not present two stable verified frames: "+name)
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
        func difference(_ other:Pixels,x0:Double=0.1,y0:Double=0.1,x1:Double=0.9,y1:Double=0.9)->Int {
            XCTAssertEqual(width,other.width);XCTAssertEqual(height,other.height)
            guard width==other.width,height==other.height else{return Int.max}
            var changed=0
            for y in Int(Double(height)*y0)..<Int(Double(height)*y1) {
                for x in Int(Double(width)*x0)..<Int(Double(width)*x1){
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
        enforceGeometry(app,library:false)
        let rail=element(app,element(app,"drawing-rail").exists ? "drawing-rail":"drawing-rail-scroll")
        XCTAssertTrue(rail.exists && !rail.frame.isEmpty)
        for id in railIDs{
            let target=element(app,id)
            if !fitting(app){ reveal(app,target,within:"drawing-rail-scroll") }
            XCTAssertTrue(target.exists && target.isHittable,"Unreachable actual reference rail "+id)
            // Reference normal portrait presents all 15 closely packed rows;
            // explicit compact/large-type scrolling uses full 44pt controls.
            XCTAssertGreaterThanOrEqual(target.frame.height,fitting(app) ? 28:43.5,"Rail control is too short: "+id)
        }
        for _ in 0..<18 where !element(app,"drawing-toolbar-pencil").isHittable {rail.swipeDown()}
        XCTAssertTrue(element(app,"drawing-toolbar-pencil").isHittable)
        rename(app,String(title))
        tap(app,"drawing-toolbar-pencil",within:"drawing-rail-scroll")
        let blank=try pixels(app)
        stroke(app,y:0.37);count(app,objects:1,layers:1)
        let drawn=try pixels(app), ink=blank.difference(drawn)
        capture(app,"native-inked-canvas")
        XCTAssertGreaterThan(ink,60,"Real pencil gesture must alter native canvas pixels")
        tap(app,"drawing-undo");count(app,objects:0,layers:1)
        let undone=try pixels(app);capture(app,"native-undone-canvas")
        XCTAssertLessThan(blank.difference(undone),max(15,ink/8))
        tap(app,"drawing-redo");count(app,objects:1,layers:1)
        let redone=try pixels(app);capture(app,"native-redone-canvas")
        XCTAssertLessThan(drawn.difference(redone),max(15,ink/8))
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
        enforceGeometry(app,library:true)
        XCTAssertTrue(app.staticTexts["Try these"].exists,"New suggestions must not masquerade as recent use")
        for id in ["paint.watercolour","layer.manage","select.rect","transform.move","color.pick"] {
            let card=element(app,"drawing-suggested-"+id);XCTAssertTrue(card.exists)
            if fitting(app){XCTAssertTrue(card.isHittable)}
        }
        for id in ["pencil.sketch","paint.oil","texture.grain","stamp.flower"]{
            let card=element(app,"drawing-favourites-"+id);XCTAssertTrue(card.exists)
            if fitting(app){XCTAssertTrue(card.isHittable)}
        }
        tap(app,"drawing-filter-recent")
        XCTAssertTrue(app.staticTexts["Use a drawing tool and it will appear here."].waitForExistence(timeout:8))
        tap(app,"drawing-filter-all")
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
        tap(app,"drawing-tab-canvas");count(app,objects:1,layers:1)
        // Four overlapping physical ink strokes close a freehand raster
        // boundary; no vector rectangle or old shape fill is used.
        tap(app,"drawing-toolbar-ink",within:"drawing-rail-scroll")
        element(app,"drawing-brush-size").coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.55)).tap()
        gesture(app,0.26,0.20,0.72,0.20);gesture(app,0.71,0.18,0.71,0.41)
        gesture(app,0.72,0.39,0.26,0.39);gesture(app,0.27,0.41,0.27,0.18)
        count(app,objects:5,layers:1)
        let outline=try pixels(app)
        tap(app,"drawing-toolbar-fill",within:"drawing-rail-scroll")
        let canvas=element(app,"drawing-canvas")
        canvas.coordinate(withNormalizedOffset:CGVector(dx:0.49,dy:0.29)).tap()
        count(app,objects:6,layers:1)
        let bucket=try pixels(app)
        XCTAssertGreaterThan(outline.difference(bucket,x0:0.34,y0:0.23,x1:0.64,y1:0.35),80,"Real bucket fills the enclosed polygon")
        XCTAssertLessThan(outline.difference(bucket,x0:0.76,y0:0.21,x1:0.84,y1:0.37),20,"Bucket preserves unrelated outside pixels")
        capture(app,"native-bucket-filled")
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
