import XCTest
@testable import NotesCore

final class PaperAdvancedTextSelectionTests:XCTestCase{
    // DrawingObject identifiers use the same canonical lowercase UUID
    // contract as actual saved drawing objects.
    private let underlayID="00000000-0000-4000-8000-000000000041"
    private func prepared(alignment:String?,rotation:Double=0,affine:Bool=false)throws->DrawingEngine{
        var fixture=DrawingEngine(document:DrawingDocument(width:1000,height:600))
        let underlay=DrawingObject(id:underlayID,kind:"shape",toolId:"shape.rectangle",
            points:[.init(x:0.05,y:0.05),.init(x:0.95,y:0.95)],color:"#7AA2CC",shape:"rectangle")
        XCTAssertTrue(underlay.isValid)
        XCTAssertTrue(fixture.insertObjects([underlay]))
        XCTAssertEqual(fixture.document.activeLayer.objects,[underlay])
        if let alignment{
            XCTAssertTrue(fixture.insertAdvancedText("Centered type",at:.init(x:500,y:300),
                style:AdvancedTextStyle(family:"caveat",fontSize:40,weight:700,alignment:alignment)))
        }else{
            XCTAssertTrue(fixture.insertText("Centered type",at:.init(x:0.5,y:0.5),fontSize:40))
        }
        if rotation != 0{
            let id=try XCTUnwrap(fixture.document.activeLayer.objects.last?.id)
            XCTAssertTrue(fixture.selectAdvancedObject(id))
            if affine{
                XCTAssertTrue(fixture.transformAdvancedSelection(scaleX:1.2,scaleY:0.9,rotation:rotation,pivot:.init(x:500,y:300)))
            }else{
                XCTAssertTrue(fixture.transformSelection(rotation:rotation))
            }
        }
        // Start a genuine fresh engine with the native route's actual picker
        // tool. Selecting the tool changes preferences, not drawing history.
        var fresh=DrawingEngine(document:fixture.document)
        XCTAssertTrue(fresh.selectTool("select.rect"))
        return fresh
    }
    private func hit(_ engine:inout DrawingEngine,_ point:DrawingPoint,_ id:String){
        let before=engine.document
        engine.clearSelection()
        XCTAssertTrue(engine.begin(point));XCTAssertTrue(engine.end())
        XCTAssertEqual(engine.selection,Set([id]))
        XCTAssertEqual(engine.document,before)
        XCTAssertFalse(engine.canUndo);XCTAssertFalse(engine.canRedo)
    }
    func testCenterRightUseActualBaselineAlignmentNotLegacyLeftRegion()throws{
        var center=try prepared(alignment:"center")
        let centred=try XCTUnwrap(center.document.activeLayer.objects.last)
        hit(&center,.init(x:0.425,y:0.46),centred.id)
        hit(&center,.init(x:0.7,y:0.46),underlayID)
        let c=try XCTUnwrap(center.advancedObjectBounds(centred.id))
        XCTAssertEqual(c.center.x,500,accuracy:1e-8)
        var right=try prepared(alignment:"right")
        let item=try XCTUnwrap(right.document.activeLayer.objects.last)
        hit(&right,.init(x:0.36,y:0.46),item.id)
        hit(&right,.init(x:0.65,y:0.46),underlayID)
        let r=try XCTUnwrap(right.advancedObjectBounds(item.id))
        XCTAssertEqual(r.x+r.width,500,accuracy:1e-8)
    }
    func testRotatedAndAffineCenteredTextSelectsTransformedLeftHalf()throws{
        let angle=37.0,point=DrawingPoint(x:0.425,y:0.46),rad=angle*Double.pi/180
        let dx=(point.x-0.5)*1000,dy=(point.y-0.5)*600
        let rotated=DrawingPoint(x:0.5+(dx*cos(rad)-dy*sin(rad))/1000,y:0.5+(dx*sin(rad)+dy*cos(rad))/600)
        var rotation=try prepared(alignment:"center",rotation:angle)
        let r=try XCTUnwrap(rotation.document.activeLayer.objects.last)
        XCTAssertEqual(r.rotation,angle,accuracy:1e-8)
        hit(&rotation,rotated,r.id)
        var affine=try prepared(alignment:"center",rotation:angle,affine:true)
        let a=try XCTUnwrap(affine.document.activeLayer.objects.last)
        let transform=try XCTUnwrap(a.advancedAffine)
        hit(&affine,transform.map(point),a.id)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(affine.document)),affine.document)
    }
    func testPaperOutlineUsesExactSelectedAdvancedTextCornersWithoutChangingArtwork()throws{
        var engine=try prepared(alignment:"center",rotation:37,affine:true)
        let text=try XCTUnwrap(engine.document.activeLayer.objects.last)
        let transform=try XCTUnwrap(text.advancedAffine)
        XCTAssertNil(engine.paperSelectedTextContour())
        let before=engine.document
        hit(&engine,transform.map(.init(x:0.425,y:0.46)),text.id)
        let outline=try XCTUnwrap(engine.paperSelectedTextContour())
        XCTAssertEqual(outline.count,4)
        // Compute the four independent pre-affine baseline bounds of this
        // real text, then apply the exact stored affine to those corners.
        let half=text.size*Double(text.text.unicodeScalars.count)*0.56/1000/2
        let height=text.size*0.95/600
        let expected=[DrawingPoint(x:0.5-half,y:0.5-height),DrawingPoint(x:0.5+half,y:0.5-height),
            DrawingPoint(x:0.5+half,y:0.5+height*0.25),DrawingPoint(x:0.5-half,y:0.5+height*0.25)].map(transform.map)
        for (actual,wanted) in zip(outline,expected){
            XCTAssertEqual(actual.x,wanted.x,accuracy:1e-10);XCTAssertEqual(actual.y,wanted.y,accuracy:1e-10)
        }
        // A true rotated top edge is not the axis-aligned bounding box.
        XCTAssertGreaterThan(abs(outline[1].y-outline[0].y),0.01)
        let bounds=try XCTUnwrap(engine.advancedObjectBounds(text.id))
        XCTAssertEqual(bounds.x,outline.map(\.x).min()!*1000,accuracy:1e-8)
        XCTAssertEqual(bounds.y,outline.map(\.y).min()!*600,accuracy:1e-8)
        XCTAssertTrue(engine.selectAdvancedObject(underlayID,additive:true))
        XCTAssertNil(engine.paperSelectedTextContour(),"Multiple selected objects keep the existing outline behavior")
        engine.clearSelection();XCTAssertNil(engine.paperSelectedTextContour())
        XCTAssertEqual(engine.document,before);XCTAssertFalse(engine.canUndo)
        XCTAssertTrue(engine.selectAdvancedObject(text.id))
        XCTAssertNotNil(engine.paperSelectedTextContour())
        // Hiding the actual layer may retain its selection id. There must
        // be no visible selection contour for the hidden source.
        XCTAssertTrue(engine.setLayer(engine.document.activeLayerId,visible:false))
        XCTAssertTrue(engine.selection.contains(text.id))
        XCTAssertNil(engine.paperSelectedTextContour())
        XCTAssertTrue(engine.undo());XCTAssertTrue(engine.document.activeLayer.visible)
        XCTAssertTrue(engine.selectAdvancedObject(text.id))
        XCTAssertNotNil(engine.paperSelectedTextContour())
        XCTAssertTrue(engine.setAdvancedObjectVisibility(text.id,visible:false))
        XCTAssertNil(engine.paperSelectedTextContour())
        var legacy=try prepared(alignment:nil)
        let old=try XCTUnwrap(legacy.document.activeLayer.objects.last)
        hit(&legacy,.init(x:0.56,y:0.46),old.id)
        XCTAssertNil(legacy.paperSelectedTextContour(),"Legacy text retains its original selection behavior")
    }

    func testPaperOutlineAlsoUsesActualNonAffineRotation()throws{
        let angle=37.0,rad=angle*Double.pi/180
        var engine=try prepared(alignment:"right",rotation:angle)
        let text=try XCTUnwrap(engine.document.activeLayer.objects.last)
        XCTAssertNil(text.advancedAffine)
        let dx=(0.36-0.5)*1000,dy=(0.46-0.5)*600
        let point=DrawingPoint(x:0.5+(dx*cos(rad)-dy*sin(rad))/1000,y:0.5+(dx*sin(rad)+dy*cos(rad))/600)
        hit(&engine,point,text.id)
        let outline=try XCTUnwrap(engine.paperSelectedTextContour())
        XCTAssertEqual(outline.count,4)
        let edgeX=(outline[1].x-outline[0].x)*1000,edgeY=(outline[1].y-outline[0].y)*600
        XCTAssertEqual(atan2(edgeY,edgeX),rad,accuracy:1e-8)
        XCTAssertFalse(engine.canUndo)
    }

    func testLegacyAndExplicitLeftRetainOriginalGeometry()throws{
        let alignments:[String?]=[nil,"left"]
        for alignment in alignments{
            var engine=try prepared(alignment:alignment)
            let text=try XCTUnwrap(engine.document.activeLayer.objects.last)
            XCTAssertEqual(text.advancedText?.alignment,alignment)
            hit(&engine,.init(x:0.425,y:0.46),underlayID)
            hit(&engine,.init(x:0.56,y:0.46),text.id)
            let bounds=try XCTUnwrap(engine.advancedObjectBounds(text.id))
            XCTAssertEqual(bounds.x,500,accuracy:1e-8)
        }
    }
}
