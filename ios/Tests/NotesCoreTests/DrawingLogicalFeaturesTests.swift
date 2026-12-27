import XCTest
@testable import NotesCore
final class DrawingLogicalFeaturesTests:XCTestCase{
    private let png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
    func testMagicRefinementMaskUndoAndIsolation(){
        var e=DrawingEngine(document:DrawingDocument(width:128,height:128))
        e.setBrush(color:"#882233");XCTAssertTrue(e.fillAt(DrawingPoint(x:0.5,y:0.5)));let first=e.document.activeLayer
        XCTAssertTrue(e.addLayer("Ink"));e.setBrush(color:"#BBCCDD");XCTAssertTrue(e.fillAt(DrawingPoint(x:0.5,y:0.5)))
        let before=e.document
        var p=[UInt32](repeating:0xff000000,count:81)
        for y in 3...5{for x in 3...5{p[y*9+x]=0xffffffff}};p[0]=0xffffffff
        let selected=DrawingPixelTools.selectRegion(pixels:p,width:9,height:9,seedX:4,seedY:4,tolerance:0)!
        XCTAssertEqual(selected.pixels.filter{$0 != 0}.count,9);XCTAssertEqual(selected.pixels[0],0)
        XCTAssertTrue(e.setRasterSelection(selected));XCTAssertTrue(e.refineRasterSelection(1));XCTAssertEqual(e.rasterSelection!.pixels.filter{$0 != 0}.count,25)
        XCTAssertTrue(e.refineRasterSelection(-1));XCTAssertEqual(e.rasterSelection,selected)
        XCTAssertFalse(e.maskSelection(rasterMaskBase64:"bad png"));XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.maskSelection(rasterMaskBase64:png));XCTAssertEqual(e.document.activeLayer.rasterMaskBase64,png)
        XCTAssertEqual(e.document.activeFrame.layers.first,first);XCTAssertNil(e.rasterSelection)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.setRasterSelection(selected));XCTAssertTrue(e.deleteRasterSelection(png));XCTAssertTrue(e.clearLayerMask());XCTAssertNil(e.document.activeLayer.rasterMaskBase64)
        let source=(0..<81).map{UInt32((3...5).contains($0/9)&&(3...5).contains($0%9) ? 0x80aa0044:0)}
        var hidden=source;hidden[4*9+4]=0
        let actual=DrawingPixelTools.liftRegion(source:source,width:9,height:9,selection:selected,visible:hidden)!
        XCTAssertEqual(actual.left,3);XCTAssertEqual(actual.top,3);XCTAssertEqual(actual.cut.filter{$0==0xffffffff}.count,8)
        XCTAssertEqual(actual.image[4],0);XCTAssertEqual(actual.image.first!>>24,128)
        XCTAssertNil(DrawingPixelTools.liftRegion(source:[UInt32](repeating:0,count:81),width:9,height:9,selection:selected))
        let beforeLift=e.document;XCTAssertTrue(e.setRasterSelection(selected))
        XCTAssertTrue(e.liftRasterSelection(cutBase64:png,imageBase64:png,topLeft:DrawingPoint(x:0.3,y:0.3),bottomRight:DrawingPoint(x:0.6,y:0.6)))
        XCTAssertEqual(e.document.activeLayer.objects.suffix(2).map{$0.shape},["region-cut","region-lift"])
        let cut=e.document.activeLayer.objects[e.document.activeLayer.objects.count-2],lifted=e.document.activeLayer.objects.last!
        XCTAssertEqual(e.selection,[lifted.id]);XCTAssertTrue(e.transformSelection(dx:0.1))
        XCTAssertEqual(cut,e.document.activeLayer.objects[e.document.activeLayer.objects.count-2])
        XCTAssertTrue(e.undo());XCTAssertTrue(e.undo());XCTAssertEqual(beforeLift,e.document)

    }
    func testWorkspaceTextDPIAndLegacyDecode()throws{
        var e=DrawingEngine();e.setBrush(size:35,color:"#446688");e.setSecondaryColor("#DDCCAA")
        XCTAssertTrue(e.addSwatch("#aabbcc"));XCTAssertTrue(e.addSwatch("#AABBCC"));XCTAssertEqual(e.document.swatches,["#AABBCC"])
        XCTAssertTrue(e.setResolution(600));XCTAssertFalse(e.setResolution(10));XCTAssertEqual(e.document.resolutionDpi,600)
        XCTAssertTrue(e.setTransparentPaper(true));XCTAssertTrue(e.setGestureSettings(fingerDrawing:false,twoFingerUndo:true))
        e.setGuide(DrawingGuide(kind:"grid",spacing:0.1,snap:true));XCTAssertTrue(e.saveWorkspacePreset("Manga"));let preset=e.document.workspacePresets!.first!
        e.selectTool("ink.fine");e.setBrush(size:5);e.setGuide(DrawingGuide());e.setGestureSettings(fingerDrawing:true,twoFingerUndo:false)
        XCTAssertTrue(e.applyWorkspacePreset(preset.id));XCTAssertEqual(e.brush.size,35);XCTAssertEqual(e.document.fingerDrawing,false)
        XCTAssertTrue(e.insertText("First",fontStyle:"mono",fontSize:48));let t=e.document.activeLayer.objects.last!
        XCTAssertTrue(e.updateText(t.id,text:"Updated",fontStyle:"italic",fontSize:32,at:DrawingPoint(x:0.4,y:0.6),color:"#224488"))
        XCTAssertEqual(e.document.activeLayer.objects.last?.size,32);XCTAssertEqual(e.document.activeLayer.objects.last?.color,"#224488")
        XCTAssertTrue(e.insertDiagramNote("Storyboard note",fontSize:28,color:"#AA3399"));XCTAssertEqual(e.document.activeLayer.objects.last?.shape,"diagram-note");XCTAssertEqual(e.document.activeLayer.objects.last?.color,"#AA3399");XCTAssertEqual(e.brush.color,"#446688")
        XCTAssertTrue(e.setLayerEffect("autoTone",amount:0.5));XCTAssertEqual(e.document.activeLayer.effectAmount,0.5)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
        let restored=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(DrawingDocument()))
        XCTAssertNil(restored.transparentPaper);XCTAssertNil(restored.activeLayer.effect);XCTAssertNil(restored.workspacePresets);XCTAssertNil(restored.resolutionDpi)
        let legacy=DrawingDocument(brush:DrawingBrushPreset(toolId:"diagram.note"))
        var reopened=DrawingEngine(document:try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(legacy)))
        XCTAssertEqual(reopened.toolId,"shape.rectangle")
        XCTAssertTrue(reopened.begin(DrawingPoint(x:0.2,y:0.2)));reopened.append(DrawingPoint(x:0.7,y:0.7));XCTAssertTrue(reopened.end())
        XCTAssertEqual(reopened.document.activeLayer.objects.last?.shape,"rectangle")
    }
    func testToneAndRealMixDistinctAndAlphaSafe(){
        let original:[UInt32]=[0,0x80004060,0xffaabbcd];var full=original,half=original,auto=original
        XCTAssertTrue(DrawingPixelTools.applyTone(pixels:&full,effect:"grayscale"))
        XCTAssertTrue(DrawingPixelTools.applyTone(pixels:&half,effect:"grayscale",amount:0.5));XCTAssertNotEqual(full,half);XCTAssertNotEqual(original,half)
        XCTAssertTrue(DrawingPixelTools.applyTone(pixels:&auto,effect:"autoTone"));XCTAssertEqual(auto[0],0);XCTAssertEqual(auto[1]>>24,128)
        let base=(0..<4096).map{UInt32($0%64<32 ? 0xffff0000:0xff0000ff)}
        let marks=[("blend.mix","pixel-mix"),("blend.blur","pixel-blur"),("blend.soften","pixel-blur")]
        let results=marks.map{id,shape in var pixels=base
            XCTAssertTrue(DrawingPixelTools.applyBlend(pixels:&pixels,width:64,height:64,sourceWidth:64,object:DrawingObject(kind:"blend",toolId:id,points:[DrawingPoint(x:0.35,y:0.5),DrawingPoint(x:0.65,y:0.5)],size:32,shape:shape)));return pixels}
        XCTAssertNotEqual(results[0],results[1]);XCTAssertNotEqual(results[1],results[2]);XCTAssertTrue(results.allSatisfy{$0[0]==base[0]&&$0.allSatisfy{$0>>24==255}})
    }
    func testFilledSvgAndNewMaterialObjects(){
        var e=DrawingEngine();let o=DrawingObject(kind:"path",toolId:"path.pen",points:[DrawingPoint(x:0.2,y:0.2),DrawingPoint(x:0.8,y:0.2),DrawingPoint(x:0.5,y:0.8)],color:"#EEAA11",shape:"svg-fill")
        XCTAssertTrue(e.insertObjects([o]));e.selectTool("select.rect");e.begin(DrawingPoint(x:0.5,y:0.4));e.end();XCTAssertEqual(e.selection,[o.id])
        XCTAssertTrue(e.moveAnchor(o.id,index:2,to:DrawingPoint(x:0.6,y:0.75)))
        for id in ["material.sticker","stamp.pattern"]{XCTAssertTrue(e.selectTool(id));XCTAssertTrue(e.begin(DrawingPoint(x:0.45,y:0.45)));XCTAssertTrue(e.end())}
        XCTAssertEqual(e.document.activeLayer.objects.map{$0.shape},["svg-fill","sticker","pattern"])
    }

    func testNonlinearBendAndLearnedEffectBounds(){
        var e=DrawingEngine();e.selectTool("path.polyline");e.begin(DrawingPoint(x:0.2,y:0.4));e.append(DrawingPoint(x:0.8,y:0.4));XCTAssertTrue(e.end())
        e.selectAll();let before=e.document
        XCTAssertTrue(e.bendSelection(amount:0.15,axis:"vertical"))
        let points=e.document.activeLayer.objects.first!.points
        XCTAssertGreaterThan(points.count,2);XCTAssertEqual(points.first!.y,0.4,accuracy:1e-9);XCTAssertEqual(points.last!.y,0.4,accuracy:1e-9)
        XCTAssertEqual(points.map{$0.y}.max()!,0.55,accuracy:1e-9)
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before)
        XCTAssertTrue(e.setLayerEffect("learned-denoise",amount:0.65));XCTAssertEqual(e.document.activeLayer.effect,"learned-denoise")
        let withEffect=e.document;XCTAssertFalse(e.setCanvasSize(width:2500,height:1000));XCTAssertEqual(e.document,withEffect)
        XCTAssertTrue(e.setLayerEffect("none"));XCTAssertTrue(e.setCanvasSize(width:2500,height:1000));XCTAssertFalse(e.setLayerEffect("learned-denoise"))
        XCTAssertTrue(e.lastError?.contains("2048")==true)
        e.selectTool("shape.rectangle");e.begin(DrawingPoint(x:0.1,y:0.1));e.append(DrawingPoint(x:0.4,y:0.4));e.end();e.selectAll()
        let shapes=e.document;XCTAssertFalse(e.bendSelection(amount:0.1,axis:"vertical"));XCTAssertEqual(e.document,shapes)
    }
}
