import XCTest
@testable import NotesCore

final class DrawingEngineTests:XCTestCase {
    private func dot(_ x:Double=0.25,_ y:Double=0.3,_ p:Double=1)->DrawingPoint{DrawingPoint(x:x,y:y,pressure:p)}
    private func stroke(_ e:inout DrawingEngine,_ tool:String="pencil.graphite"){
        XCTAssertTrue(e.selectTool(tool));XCTAssertTrue(e.begin(dot()));e.append(dot(0.45,0.55,0.4));XCTAssertTrue(e.end())
    }
    func testBlankAndPortableCodec()throws{
        let doc=DrawingDocument();XCTAssertTrue(doc.isValid);XCTAssertTrue(doc.activeLayer.objects.isEmpty)
        XCTAssertEqual(doc.frames.count,1);XCTAssertEqual(doc.activeFrame.layers.count,1)
        XCTAssertEqual(doc.favorites,["pencil.sketch","paint.oil","texture.grain","stamp.flower"])
        XCTAssertTrue(doc.recent.isEmpty)
        var cleared=doc;cleared.favorites=[]
        XCTAssertTrue(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(cleared)).favorites.isEmpty)
        var e=DrawingEngine(document:doc);e.toggleFavorite("pencil.sketch");XCTAssertFalse(e.document.favorites.contains("pencil.sketch"))
        let bytes=try DrawingDocumentCodec.encode(doc);XCTAssertEqual(try DrawingDocumentCodec.decode(bytes),doc)
        var bad=doc;bad.activeLayerId="no-layer"
        XCTAssertThrowsError(try DrawingDocumentCodec.decode(JSONEncoder().encode(bad)))
        XCTAssertThrowsError(try DrawingDocumentCodec.decode(Data(repeating:0,count:DrawingDocumentCodec.maximumBytes+1)))
    }
    func testPressureUndoRedoCancelAndNonDrawingActions(){
        var e=DrawingEngine();e.setBrush(size:22,color:"#99A84A",pressure:true);e.setBrush(smoothing:0)
        stroke(&e)
        XCTAssertEqual(e.document.activeLayer.objects[0].points.last!.pressure,0.4,accuracy:0.000001)
        XCTAssertTrue(e.begin(dot(0.6,0.6)));e.cancel();XCTAssertEqual(e.document.activeLayer.objects.count,1)
        e.recordToolUse("layer.delete");e.selectTool("layer.delete");XCTAssertEqual(e.toolId,"pencil.graphite")
        XCTAssertEqual(e.document.activeFrame.layers.count,1)
        e.setBrush(color:"#F0C43A");XCTAssertTrue(e.undo());XCTAssertTrue(e.document.activeLayer.objects.isEmpty)
        XCTAssertEqual(e.brush.color,"#F0C43A");XCTAssertTrue(e.redo());XCTAssertEqual(e.document.activeLayer.objects.count,1)
    }
    func testLayerEraseLockVisibilityGroupingAndMask(){
        var e=DrawingEngine();stroke(&e);let base=e.document.activeLayerId
        XCTAssertTrue(e.addLayer("Top"));let top=e.document.activeLayerId;stroke(&e,"erase.hard")
        XCTAssertEqual(e.document.activeLayer.objects[0].kind,"erase");XCTAssertEqual(e.document.activeFrame.layers[0].objects[0].kind,"stroke")
        XCTAssertTrue(e.setLayer(top,locked:true));XCTAssertFalse(e.begin(dot()));XCTAssertTrue(e.lastError?.contains("Unlock")==true);XCTAssertTrue(e.setLayer(top,locked:false,opacity:0.6,blendMode:"multiply"))
        XCTAssertTrue(e.reorderLayer(top,index:0));XCTAssertEqual(e.document.activeFrame.layers[0].id,top)
        XCTAssertTrue(e.setLayerGroup(base,group:"Ink"));XCTAssertTrue(e.setLayerGroup(top,group:"Ink"))
        XCTAssertTrue(e.setGroupVisibility("Ink",visible:false));XCTAssertTrue(e.document.activeFrame.layers.allSatisfy{!$0.visible})
        XCTAssertTrue(e.setGroupVisibility("Ink",visible:true));e.selectLayer(base)
        e.selectTool("select.rect");e.begin(dot(0.1,0.1));e.append(dot(0.7,0.7));e.end()
        XCTAssertTrue(e.maskSelection());XCTAssertEqual(e.document.activeLayer.mask.count,4)
        XCTAssertTrue(e.clearLayerMask());XCTAssertTrue(e.document.activeLayer.mask.isEmpty)
    }
    func testFillGradientAnchorAndWarp(){
        var e=DrawingEngine();e.selectTool("shape.rectangle");e.begin(dot(0.2,0.2));e.append(dot(0.6,0.6));e.end()
        e.setBrush(color:"#EF8833");XCTAssertTrue(e.fillAt(dot(0.4,0.4)));XCTAssertEqual(e.document.activeLayer.objects.map{$0.kind},["fill","shape"])
        e.setBrush(color:"#222222");e.fillAt(dot(0.9,0.9));e.setBrush(color:"#334455");e.fillAt(dot(0.9,0.9))
        XCTAssertEqual(e.document.activeLayer.objects.filter{$0.kind=="fill" && $0.shape=="canvas"}.count,1)
        XCTAssertEqual(e.document.activeLayer.objects[0].color,"#334455")
        e.selectTool("color.gradient");e.setSecondaryColor("#55FF99");e.begin(dot(0.1,0.2));e.append(dot(0.8,0.5));e.end()
        XCTAssertEqual(e.document.activeLayer.objects.last?.secondaryColor,"#55FF99")
        e.selectTool("path.pen");e.begin(dot(0.2,0.3));e.append(dot(0.3,0.4));e.append(dot(0.5,0.7));e.end()
        let path=e.document.activeLayer.objects.last!;XCTAssertTrue(e.moveAnchor(path.id,index:1,to:dot(0.35,0.45)))
        XCTAssertEqual(e.document.activeLayer.objects.last!.points[1].x,0.35,accuracy:0.000001)
        e.selectAll();XCTAssertTrue(e.warpSelection(horizontal:0.1));XCTAssertTrue(e.document.activeLayer.objects.contains{$0.skewX==0.1})
        XCTAssertNotEqual(path.points,e.document.activeLayer.objects.last?.points)
    }
    func testFramesActualContentDurationAndHistory(){
        var e=DrawingEngine();stroke(&e);let original=e.document.activeFrameId
        XCTAssertTrue(e.duplicateFrame());let copy=e.document.activeFrameId
        XCTAssertNotEqual(original,copy);XCTAssertNotEqual(e.document.frames[0].layers[0].objects[0].id,e.document.activeLayer.objects[0].id)
        XCTAssertTrue(e.setFrameDuration(240));XCTAssertTrue(e.setOnionSkin(true));XCTAssertTrue(e.addFrame())
        XCTAssertTrue(e.document.activeLayer.objects.isEmpty);XCTAssertTrue(e.selectFrame(copy));XCTAssertEqual(e.document.activeFrame.durationMs,240)
        XCTAssertTrue(e.removeFrame(original));XCTAssertTrue(e.undo());XCTAssertEqual(e.document.frames.count,3)
    }
    func testImageTextAndPresetRoundtrip()throws{
        var e=DrawingEngine()
        let image="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        XCTAssertFalse(e.insertImage("not an image"));XCTAssertTrue(e.insertImage(image))
        XCTAssertEqual(e.document.activeLayer.objects[0].imageBase64,image)
        XCTAssertTrue(e.insertText("Manga panel",fontStyle:"curve"));XCTAssertEqual(e.document.activeLayer.objects.last?.fontStyle,"curve")
        e.selectTool("paint.watercolour");e.setBrush(size:36,opacity:0.35,pressure:false);XCTAssertTrue(e.savePreset("Wash"))
        let p=e.document.presets[0];e.selectTool("ink.dip");XCTAssertTrue(e.applyPreset(p.id));XCTAssertEqual(e.toolId,"paint.watercolour")
        e.toggleFavorite("paint.watercolour");XCTAssertEqual(e.document.favorites,["pencil.sketch","paint.oil","texture.grain","stamp.flower","paint.watercolour"])
        let encoded=try DrawingDocumentCodec.encode(e.document)
        XCTAssertEqual(try DrawingDocumentCodec.decode(encoded),e.document)
        for _ in 0..<10{XCTAssertEqual(try DrawingDocumentCodec.encode(e.document),encoded)}
    }
    func testTransformedEllipseUsesPaperAspectAndFillRetainsTransform(){
        var e=DrawingEngine();e.selectTool("shape.ellipse");e.begin(dot(0.2,0.3));e.append(dot(0.6,0.5));e.end()
        let id=e.document.activeLayer.objects[0].id;e.selectAll()
        XCTAssertTrue(e.transformSelection(rotation:90));XCTAssertTrue(e.warpSelection(horizontal:0.1))
        e.selectTool("select.rect");e.begin(dot(0.4,0.53));e.end();XCTAssertEqual(e.selection,Set([id]))
        XCTAssertTrue(e.fillAt(dot(0.4,0.53)));let fill=e.document.activeLayer.objects[0]
        XCTAssertEqual(fill.shape,"ellipse");XCTAssertEqual(fill.rotation,90);XCTAssertEqual(fill.skewX,0.1)
    }
    func testLiveMoveIsTransientClampedAndCommitsExactlyOneUndo(){
        var e=DrawingEngine();e.selectTool("path.pen");e.begin(dot(0.8,0.4));e.append(dot(0.9,0.5));e.end()
        e.selectAll();e.selectTool("transform.move");let before=e.document
        XCTAssertTrue(e.begin(dot(0.85,0.45)));e.append(dot(1,0.45))
        XCTAssertEqual(before,e.document);XCTAssertEqual(e.displayDocument.activeLayer.objects.last!.points.map{$0.x}.max()!,1,accuracy:1e-9)
        e.cancel();XCTAssertEqual(before,e.displayDocument)
        e.begin(dot(0.85,0.45));e.append(dot(1,0.45));let proposed=e.displayDocument;XCTAssertTrue(e.end())
        XCTAssertEqual(proposed,e.document);XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)
    }
    func testLassoCrossingSegmentsAndActualShapeContours(){
        var e=DrawingEngine();e.selectTool("path.pen");e.begin(dot(0.1,0.5));e.append(dot(0.9,0.5));e.end()
        let id=e.document.activeLayer.objects.last!.id
        e.selectTool("select.lasso");e.begin(dot(0.45,0.45));e.append(dot(0.55,0.45));e.append(dot(0.55,0.55));e.append(dot(0.45,0.55));e.end()
        XCTAssertEqual(Set([id]),e.selection)
        e.selectTool("select.rect");e.begin(dot(0.1,0.8));e.append(dot(0.2,0.9));e.end();XCTAssertTrue(e.selection.isEmpty)
    }
    func testRulerSnapVersionedMarksAndFillRegion(){
        var e=DrawingEngine();e.setGuide(DrawingGuide(kind:"ruler",snap:true));e.selectTool("pencil.graphite")
        e.begin(dot(0.7,0.52));e.end();XCTAssertEqual(e.document.activeLayer.objects.last!.points[0].y,0.5,accuracy:1e-9)
        XCTAssertEqual(e.document.activeLayer.objects.last!.shape,"brush-v2")
        e.setGuide(DrawingGuide());e.selectTool("blend.soften");e.begin(dot(0.7,0.5));e.end();XCTAssertEqual(e.document.activeLayer.objects.last!.shape,"pixel-blur")
        let png="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        let before=e.document;XCTAssertTrue(e.insertFillRegion(png,topLeft:dot(0.2,0.2),bottomRight:dot(0.5,0.5)))
        XCTAssertEqual(e.document.activeLayer.objects.last?.shape,"region");XCTAssertEqual(e.document.activeLayer.objects.last?.toolId,"fill.solid")
        XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before)
        XCTAssertFalse(e.insertFillRegion("invalid",topLeft:dot(0.2,0.2),bottomRight:dot(0.5,0.5)));XCTAssertNotNil(e.lastError)
    }
    func testCatalog(){
        XCTAssertEqual(DrawingCatalog.categories.count,21)
        XCTAssertEqual(Set(DrawingCatalog.tools.map{$0.id}).count,DrawingCatalog.tools.count)
        XCTAssertTrue(DrawingCatalog.categories.allSatisfy{category in DrawingCatalog.tools.contains{$0.categoryId==category.id}})
    }
}
