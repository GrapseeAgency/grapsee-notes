import XCTest
import UIKit

/// Additional native logical acceptance. Actual Home → Draw and Library
/// controls are used throughout. No debug launcher, injected engine fixture,
/// or substitute screenshot; real touch marks must change native pixels.
final class DrawingStudioLogicalAcceptanceTests:XCTestCase {
    override func setUpWithError() throws {continueAfterFailure=false}
    private func el(_ app:XCUIApplication,_ id:String)->XCUIElement {
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func reveal(_ app:XCUIApplication,_ target:XCUIElement){
        for _ in 0..<18 where !target.exists || !target.isHittable {
            guard let area=app.scrollViews.allElementsBoundByIndex.first(where:{v in
                v.isHittable && v.frame.height>48 && (!target.exists || v.descendants(matching:.any).matching(identifier:target.identifier).firstMatch.exists)
            }) else{break}
            let down=target.exists && !target.frame.isEmpty && target.frame.midY<area.frame.midY
            area.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.22:0.78))
                .press(forDuration:0.07,thenDragTo:area.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.78:0.22)))
        }
    }
    private func tap(_ app:XCUIApplication,_ id:String) {
        let item=el(app,id);if !item.isHittable{reveal(app,item)}
        XCTAssertTrue(item.waitForExistence(timeout:12),"Missing actual control "+id)
        if !item.isHittable{reveal(app,item)}
        XCTAssertTrue(item.isHittable,"Unreachable actual control "+id);item.tap()
    }
    private func close(_ app:XCUIApplication){if el(app,"drawing-panel-close").exists && el(app,"drawing-panel-close").isHittable{tap(app,"drawing-panel-close")}}
    private func canvas(_ app:XCUIApplication){
        close(app)
        if el(app,"drawing-library").exists && el(app,"drawing-tab-canvas").isHittable{tap(app,"drawing-tab-canvas")}
        XCTAssertTrue(el(app,"drawing-canvas").waitForExistence(timeout:12));XCTAssertTrue(el(app,"drawing-canvas").isHittable)
    }
    private func open()->XCUIApplication{
        let app=XCUIApplication();app.launch();tap(app,"home-draw");canvas(app)
        state(app,contains:"Objects 0; Layers 1;");return app
    }
    private func tool(_ app:XCUIApplication,_ category:String,_ id:String){
        close(app)
        if !el(app,"drawing-library").exists{tap(app,"drawing-tools-grid")}
        XCTAssertTrue(el(app,"drawing-library").waitForExistence(timeout:12))
        tap(app,"drawing-category-"+category);tap(app,"drawing-tool-"+id)
    }
    private func state(_ app:XCUIApplication,contains value:String){
        let item=el(app,"drawing-canvas")
        let predicate=NSPredicate(format:"value CONTAINS %@",value)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:predicate,object:item)],timeout:18),.completed)
    }
    private func gesture(_ app:XCUIApplication,_ x:CGFloat,_ y:CGFloat,_ x2:CGFloat,_ y2:CGFloat){
        let item=el(app,"drawing-canvas")
        item.coordinate(withNormalizedOffset:CGVector(dx:x,dy:y)).press(forDuration:0.07,thenDragTo:item.coordinate(withNormalizedOffset:CGVector(dx:x2,dy:y2)))
    }
    private func setText(_ app:XCUIApplication,_ id:String,_ value:String){
        let item=el(app,id);reveal(app,item);XCTAssertTrue(item.isHittable);item.tap()
        let current=item.value as? String ?? ""
        if !current.isEmpty{item.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:current.count))}
        item.typeText(value)
    }
    private func slider(_ app:XCUIApplication,_ id:String,_ value:CGFloat){
        let item=el(app,id);reveal(app,item);XCTAssertTrue(item.exists&&item.isHittable)
        if item.elementType == .slider{item.adjust(toNormalizedSliderPosition:value)}
        else{item.coordinate(withNormalizedOffset:CGVector(dx:value,dy:0.5)).tap()}
    }
    private func colour(_ app:XCUIApplication,_ hex:String){
        canvas(app);tap(app,"drawing-toolbar-colour");tap(app,"drawing-swatch-"+hex);close(app)
    }

    private struct Pixels {
        let width:Int,height:Int,data:[UInt8]
        init(_ image:UIImage)throws{
            let cg=try XCTUnwrap(image.cgImage);width=cg.width;height=cg.height
            let w=width,h=height;var bytes=[UInt8](repeating:0,count:w*h*4)
            let ok=bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let pointer=raw.baseAddress,let ctx=CGContext(data:pointer,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
                ctx.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)));return true
            }
            XCTAssertTrue(ok);data=bytes
        }
        func diff(_ other:Pixels,threshold:Int=14)->Int{
            XCTAssertEqual(width,other.width);XCTAssertEqual(height,other.height)
            guard width==other.width,height==other.height else{return Int.max}
            var count=0
            for y in height/12..<height-height/12{
                for x in width/12..<width-width/12{
                    let i=(y*width+x)*4
                    if (0..<3).contains(where:{abs(Int(data[i+$0])-Int(other.data[i+$0]))>threshold}){count+=1}
                }
            };return count
        }
    }
    /// Independent screen-pixel oracle for layer brightness (25 at full
    /// strength, 10 at 40%). A generic >14 threshold cannot observe the
    /// intended partial result. Do not weaken other image assertions.
    private func verifyPartialBrightness(blank:Pixels,original:Pixels,full:Pixels,partial:Pixels){
        for frame in [blank,full,partial]{
            XCTAssertEqual(frame.width,original.width);XCTAssertEqual(frame.height,original.height)
            guard frame.width==original.width,frame.height==original.height else{return}
        }
        let inks=[[187,121,93],[54,119,149],[101,115,41]]
        var samples=[Int](repeating:0,count:3),good=[Int](repeating:0,count:3)
        var paper=0,badPaper=0,badMaximum=0
        for y in original.height/12..<original.height-original.height/12{
            for x in original.width/12..<original.width-original.width/12{
                let index=(y*original.width+x)*4
                let source=(0..<3).map{Int(original.data[index+$0])}
                let untouched=(0..<3).map{Int(blank.data[index+$0])}
                let complete=(0..<3).map{Int(full.data[index+$0])}
                let fractional=(0..<3).map{Int(partial.data[index+$0])}
                let delta=(0..<3).map{fractional[$0]-source[$0]}
                if source==untouched{
                    paper+=1
                    if (0..<3).contains(where:{abs(delta[$0])>1 || abs(complete[$0]-source[$0])>1}){badPaper+=1}
                    continue
                }
                for i in inks.indices {
                    if (0..<3).allSatisfy({abs(source[$0]-inks[i][$0])<=1}){
                        samples[i]+=1
                        let correct=(0..<3).allSatisfy{channel in
                            let partialDelta=delta[channel],fullDelta=complete[channel]-source[channel]
                            return abs(partialDelta-10)<=1 && abs(fullDelta-25)<=1 && fractional[channel]<complete[channel]
                        }
                        if correct{good[i]+=1}
                        if delta.contains(where:{$0 < -1 || $0>11}){badMaximum+=1}
                    }
                }
            }
        }
        print("Native iOS partial brightness samples \(samples), analytic agreement \(good), paper \(paper), changed \(badPaper), excessive \(badMaximum)")
        for i in inks.indices{
            XCTAssertGreaterThan(samples[i],50,"Actual known solid ink interior is required")
            XCTAssertGreaterThanOrEqual(good[i]*100,samples[i]*98,"Actual +10 partial and +25 full on ink \(i)")
        }
        XCTAssertGreaterThan(paper,20_000,"Independent untouched paper pixels required")
        XCTAssertEqual(badPaper,0,"Layer tone must not modify unrelated paper")
        XCTAssertEqual(badMaximum,0,"The 40% effect cannot produce full-strength changes on solid ink")
    }
    private func pixels(_ app:XCUIApplication)throws->Pixels{
        let item=el(app,"drawing-canvas")
        var last=try Pixels(item.screenshot().image)
        for _ in 0..<14{
            Thread.sleep(forTimeInterval:0.17)
            let next=try Pixels(item.screenshot().image)
            if next.diff(last,threshold:0)==0{return next};last=next
        }
        XCTFail("Actual canvas pixels did not settle");return last
    }
    private func marks(_ groups:[(String,[String])])throws{
        let app=open();colour(app,"BB795D");slider(app,"drawing-brush-size",0.55)
        let blank=try pixels(app)
        for (category,ids) in groups{for id in ids{
            tool(app,category,id);canvas(app);gesture(app,0.23,0.37,0.72,0.57)
            state(app,contains:"Objects 1; Layers 1;")
            XCTAssertGreaterThan(blank.diff(try pixels(app)),15,id+" must render actual artwork")
            tap(app,"drawing-undo");state(app,contains:"Objects 0; Layers 1;")
            XCTAssertLessThan(blank.diff(try pixels(app)),20,id+" undo must restore paper")
        }}
    }
    func testNativeEachPencilAndInkingVariantDrawsAndUndoes()throws{
        try marks([("pencils",["pencil.graphite","pencil.mechanical","pencil.sketch","pencil.charcoal"]),
                   ("ink",["ink.fine","ink.dip","ink.calligraphy","ink.brush"])])
    }
    func testNativeEachPaintAndMaterialBrushVariantDrawsAndUndoes()throws{
        try marks([("painting",["paint.watercolour","paint.oil","paint.gouache","paint.acrylic"]),
                   ("textured",["texture.grain","texture.canvas","texture.chalk","texture.paper","texture.fabric"])])
    }
    func testNativeEveryShapePathDiagramAndStampProducesRealPixels()throws{
        try marks([("shapes",["shape.line","shape.rectangle","shape.ellipse","shape.triangle","shape.polygon","shape.arrow"]),
                   ("vector",["path.pen","path.polyline","path.curve"]),
                   ("diagrams",["diagram.connector","diagram.box","diagram.ellipse"]),
                   ("materials",["stamp.leaf","stamp.flower","stamp.star","stamp.dots","material.sticker","stamp.pattern"])])
    }
    func testNativeEraseAndFourPixelBlendModesProduceUndoableOutput()throws{
        let app=open();tool(app,"ink","ink.fine");canvas(app)
        slider(app,"drawing-brush-size",0.75)
        colour(app,"BB795D");gesture(app,0.23,0.43,0.77,0.43)
        colour(app,"367795");gesture(app,0.23,0.51,0.77,0.51)
        state(app,contains:"Objects 2; Layers 1;");let original=try pixels(app)
        for id in ["erase.hard","erase.soft","blend.smudge","blend.soften","blend.mix","blend.blur"]{
            tool(app,"erasing",id);canvas(app);gesture(app,0.43,0.35,0.46,0.59)
            state(app,contains:"Objects 3; Layers 1;")
            XCTAssertGreaterThan(original.diff(try pixels(app)),5,id+" should operate on actual layer pixels")
            tap(app,"drawing-undo");state(app,contains:"Objects 2; Layers 1;")
            XCTAssertLessThan(original.diff(try pixels(app)),20)
        }
    }
    func testNativeMagicWandLiftMoveScaleAndUndoRestoresOriginalPixels()throws{
        let app=open();tool(app,"ink","ink.fine");canvas(app);colour(app,"BB795D");slider(app,"drawing-brush-size",0.72)
        gesture(app,0.22,0.26,0.59,0.26);state(app,contains:"Objects 1; Layers 1;")
        let original=try pixels(app)
        tool(app,"selection","select.magic");canvas(app)
        el(app,"drawing-canvas").coordinate(withNormalizedOffset:CGVector(dx:0.39,dy:0.26)).tap()
        state(app,contains:"Raster selection active;")
        tool(app,"selection","select.refine");tap(app,"drawing-selection-lift");canvas(app)
        state(app,contains:"Objects 3; Layers 1;");state(app,contains:"Selected objects 1;")
        gesture(app,0.39,0.26,0.48,0.52)
        tool(app,"transform","transform.scale")
        slider(app,"drawing-transform-scale-value",0.16);tap(app,"drawing-transform-scale-apply");canvas(app)
        tool(app,"selection","select.clear");canvas(app)
        XCTAssertGreaterThan(original.diff(try pixels(app)),30)
        tap(app,"drawing-undo");state(app,contains:"Objects 3;")
        tap(app,"drawing-undo");state(app,contains:"Objects 3;")
        tap(app,"drawing-undo");state(app,contains:"Objects 1;")
        XCTAssertLessThan(original.diff(try pixels(app)),20,"Lift, move, scale restore the original pixels and object stream")
    }
    func testNativeAllTextStylesAndDiagramNoteRenderAndUndo()throws{
        let app=open();colour(app,"BB795D")
        let blank=try pixels(app)
        for id in ["text.insert","text.serif","text.sans","text.bold","text.italic","text.curve","text.mono","diagram.note"]{
            tool(app,id=="diagram.note" ? "diagrams":"text",id)
            setText(app,"drawing-text-input","Native "+id)
            slider(app,"drawing-text-size",0.11);tap(app,"drawing-insert-text");canvas(app)
            state(app,contains:"Objects 1; Layers 1;")
            XCTAssertGreaterThan(blank.diff(try pixels(app)),5,id+" inserts real editable text")
            tap(app,"drawing-undo");state(app,contains:"Objects 0;")
            XCTAssertLessThan(blank.diff(try pixels(app)),20)
        }
    }
    func testNativeLayerToneFiltersAndResetActualOutput()throws{
        let app=open();tool(app,"ink","ink.fine");canvas(app);slider(app,"drawing-brush-size",0.7)
        let blank=try pixels(app)
        colour(app,"BB795D");gesture(app,0.22,0.28,0.77,0.28)
        colour(app,"367795");gesture(app,0.22,0.48,0.77,0.48)
        colour(app,"657329");gesture(app,0.22,0.68,0.77,0.68)
        state(app,contains:"Objects 3; Layers 1;");let original=try pixels(app)
        for id in ["effect.grayscale","effect.sepia","effect.brightness","effect.contrast","effect.autoTone"]{
            tool(app,"effects",id);canvas(app)
            XCTAssertGreaterThan(original.diff(try pixels(app)),5,id+" actually changes pixels")
            tool(app,"effects","effect.reset");canvas(app)
            XCTAssertLessThan(original.diff(try pixels(app)),20,id+" reset actually restores pixels")
        }
        // Compare the same whole-layer filter at both actual strengths;
        // the earlier object-effect shortcut is intentionally a separate
        // gate. The native control reports the applied value, not a fake
        // test-only field.
        tool(app,"layers","layer.effect");tap(app,"drawing-layer-effect-brightness")
        slider(app,"drawing-layer-effect-amount",1)
        XCTAssertTrue(app.staticTexts["Effect amount 100%"].waitForExistence(timeout:10))
        canvas(app);state(app,contains:"Objects 3; Layers 1;")
        let full=try pixels(app)
        XCTAssertGreaterThan(original.diff(full),5)
        tool(app,"layers","layer.effect")
        slider(app,"drawing-layer-effect-amount",0.40)
        XCTAssertTrue(app.staticTexts["Effect amount 40%"].waitForExistence(timeout:10))
        canvas(app);state(app,contains:"Objects 3; Layers 1;")
        let partial=try pixels(app)
        verifyPartialBrightness(blank:blank,original:original,full:full,partial:partial)
        // iOS commits the layer effect and subsequent strength adjustment
        // as two user edits. Undo both through the actual canvas controls.
        tap(app,"drawing-undo");state(app,contains:"Objects 3; Layers 1;")
        XCTAssertEqual(full.diff(try pixels(app),threshold:0),0,"Undo strength restores exact full effect")
        tap(app,"drawing-undo");state(app,contains:"Objects 3; Layers 1;")
        XCTAssertEqual(original.diff(try pixels(app),threshold:0),0,"Undo effect restores original RGB pixels")
    }

    func testNativeGradientSavedSwatchWorkspaceAndFingerPreference()throws{
        let app=open();colour(app,"BB795D")
        let swatch=el(app,"drawing-colour-swatch")
        let original=try Pixels(swatch.screenshot().image)
        tool(app,"colour","color.swatches");tap(app,"drawing-swatch-save")
        tap(app,"drawing-swatch-367795");tap(app,"drawing-saved-swatch-BB795D");canvas(app)
        XCTAssertLessThan(original.diff(try Pixels(swatch.screenshot().image)),5)
        tool(app,"presets","preset.workspace");setText(app,"drawing-preset-name","Native palette workspace")
        tap(app,"drawing-workspace-preset-save");canvas(app)
        colour(app,"367795");XCTAssertGreaterThan(original.diff(try Pixels(swatch.screenshot().image)),5)
        tool(app,"presets","preset.workspace")
        let saved=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND NOT (identifier CONTAINS %@)","drawing-workspace-preset-","delete")).matching(NSPredicate(format:"label CONTAINS %@","Native palette workspace")).firstMatch
        reveal(app,saved);XCTAssertTrue(saved.waitForExistence(timeout:12)&&saved.isHittable);saved.tap();canvas(app)
        XCTAssertLessThan(original.diff(try Pixels(swatch.screenshot().image)),5)
        let blank=try pixels(app)
        tool(app,"colour","color.gradient")
        XCTAssertTrue(el(app,"drawing-gradient-end-colour").exists)
        tap(app,"drawing-gradient");canvas(app);gesture(app,0.23,0.25,0.77,0.73)
        state(app,contains:"Objects 1;");XCTAssertGreaterThan(blank.diff(try pixels(app)),1000)
        tap(app,"drawing-undo");state(app,contains:"Objects 0;")
        tool(app,"stylus","stylus.shortcuts");tap(app,"drawing-finger-drawing");canvas(app)
        gesture(app,0.25,0.5,0.7,0.5);state(app,contains:"Objects 0;")
        tool(app,"stylus","stylus.shortcuts");tap(app,"drawing-finger-drawing");canvas(app)
        tool(app,"ink","ink.fine");canvas(app);gesture(app,0.25,0.5,0.7,0.5);state(app,contains:"Objects 1;")
    }
    func testNativeLayeredPsdAndGifProjectSvgActualFileReceiptsAndPsdReopen()throws{
        let app=open()
        let title="NativeLogical-"+String(UUID().uuidString.prefix(8))
        tap(app,"drawing-title");setText(app,"drawing-title-field",title);tap(app,"drawing-title-apply")
        tool(app,"canvas","paper.size")
        setText(app,"drawing-canvas-width-input","128");setText(app,"drawing-canvas-height-input","128")
        tap(app,"drawing-canvas-size-apply")
        setText(app,"drawing-resolution-dpi","144");tap(app,"drawing-resolution-apply")
        tap(app,"drawing-paper-transparent");canvas(app)
        tool(app,"ink","ink.fine");canvas(app);colour(app,"BB795D")
        gesture(app,0.22,0.36,0.76,0.36);state(app,contains:"Objects 1; Layers 1;")
        tool(app,"layers","layer.add");canvas(app);colour(app,"367795")
        gesture(app,0.22,0.64,0.76,0.64);state(app,contains:"Objects 2; Layers 2;")
        func saveFormat(_ id:String,_ name:String){
            tool(app,"import-export",id)
            let receipt=el(app,"drawing-export-receipt")
            XCTAssertTrue(receipt.waitForExistence(timeout:30),id+" must encode actual data")
            XCTAssertTrue(receipt.label.contains(name) && receipt.label.contains("128 × 128 px"),receipt.label)
            let regex=try! NSRegularExpression(pattern:"([0-9]+) bytes")
            let text=receipt.label as NSString
            let match=regex.firstMatch(in:receipt.label,range:NSRange(location:0,length:text.length))
            let count=match.flatMap{Int(text.substring(with:$0.range(at:1)))} ?? 0
            XCTAssertGreaterThan(count,100,"Real encoded file size must be nonempty")
            tap(app,"drawing-export-save-file")
            let save=app.buttons.matching(NSPredicate(format:"label == %@","Save")).firstMatch
            XCTAssertTrue(save.waitForExistence(timeout:25)&&save.isHittable);save.tap()
            let feedback=el(app,"drawing-feedback")
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","Drawing exported"),object:feedback)],timeout:30),.completed)
            XCTAssertFalse(feedback.label.localizedCaseInsensitiveContains("failed"))
            canvas(app)
        }
        saveFormat("export.psd","PSD");saveFormat("export.project","GDRAW");saveFormat("export.svg","SVG")
        tool(app,"animation","frame.manage")
        setText(app,"drawing-frame-duration-input","300");tap(app,"drawing-frame-duration-apply");canvas(app)
        tool(app,"animation","frame.add");canvas(app);colour(app,"657329");gesture(app,0.25,0.49,0.74,0.49)
        state(app,contains:"Frames 2;")
        tool(app,"animation","frame.manage");setText(app,"drawing-frame-duration-input","320");tap(app,"drawing-frame-duration-apply");canvas(app)
        tool(app,"animation","frame.play")
        let view=el(app,"drawing-playback-image");XCTAssertTrue(view.waitForExistence(timeout:30))
        let first=try Pixels(view.screenshot().image);var changed=false
        for _ in 0..<12{Thread.sleep(forTimeInterval:0.20);if first.diff(try Pixels(view.screenshot().image))>30{changed=true;break}}
        XCTAssertTrue(changed,"Native animation preview shows actual different frame pixels")
        close(app);canvas(app);saveFormat("export.gif","GIF")
        // Reopen the actual previously saved layered PSD through the real
        // system file picker, never inject decoded model fixtures.
        tool(app,"import-export","import.psd")
        let file=app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@ AND (label CONTAINS[c] %@ OR label == %@)",title,"psd",title)).firstMatch
        if !file.waitForExistence(timeout:8){
            let search=app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout:10)&&search.isHittable,"Native Files search is unavailable")
            search.tap();search.typeText(title)
        }
        XCTAssertTrue(file.waitForExistence(timeout:20));reveal(app,file);XCTAssertTrue(file.isHittable);file.tap()
        if el(app,"drawing-discard-import").waitForExistence(timeout:12){tap(app,"drawing-discard-import")}
        canvas(app);state(app,contains:"Layers 2;")
    }
}
