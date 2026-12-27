import XCTest
@testable import NotesCore
final class AdvancedInputEngineTests:XCTestCase{
    func testMissingPalmPolicyMatchesInspectorAndExplicitOptOutSurvives()throws{
        let unconfigured=DrawingDocument()
        XCTAssertNil(unconfigured.advancedInputSettings)
        XCTAssertEqual(AdvancedInputSettings.rejectsPalms(unconfigured.advancedInputSettings),AdvancedInputSettings().palmRejection)
        var engine=DrawingEngine(document:unconfigured)
        var profile=AdvancedInputSettings();profile.palmRejection=false
        XCTAssertTrue(engine.setAdvancedInputSettings(profile))
        let decoded=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(engine.document))
        XCTAssertFalse(AdvancedInputSettings.rejectsPalms(decoded.advancedInputSettings))
        // Input preferences are intentionally independent of the artwork undo stack.
        XCTAssertFalse(engine.canUndo)
        let originalLayers=engine.document.activeFrame.layers
        XCTAssertTrue(engine.addLayer("Actual edit"))
        XCTAssertEqual(engine.document.activeFrame.layers.count,originalLayers.count+1)
        XCTAssertTrue(engine.undo())
        XCTAssertEqual(engine.document.activeFrame.layers,originalLayers)
        XCTAssertFalse(AdvancedInputSettings.rejectsPalms(engine.document.advancedInputSettings))
        XCTAssertEqual(engine.document.advancedInputSettings,profile)
    }

    func testActualCalibratedPenAndPortableProfile()throws{
        var e=DrawingEngine(document:DrawingDocument(width:256,height:200));let options=AdvancedInputSettings(pressureSensitivity:1.5,minimumPressure:0.15,tiltSensitivity:1.2,tiltRange:0.6,offsetX:8,offsetY:-5,threeFingerSwipe:"switch-tool"),p=DrawingPoint(x:0.4,y:0.5,pressure:0.4,tilt:0.3)
        let pen=options.calibrated(p,width:256,height:200,stylus:true)
        XCTAssertEqual(pen.x,0.43125,accuracy:1e-10);XCTAssertEqual(pen.y,0.475,accuracy:1e-10);XCTAssertGreaterThan(pen.pressure,p.pressure);XCTAssertEqual(pen.tilt,0.6,accuracy:1e-10);XCTAssertEqual(p,options.calibrated(p,width:256,height:200,stylus:false))
        var disabled=options;disabled.tiltEnabled=false;XCTAssertEqual(disabled.calibrated(p,width:256,height:200,stylus:true).tilt,0)
        disabled.pressureCurve=[0,0.8,0.1,1];XCTAssertFalse(e.setAdvancedInputSettings(disabled));XCTAssertTrue(e.setAdvancedInputSettings(options))
        XCTAssertTrue(e.selectTool("ink.fine"));XCTAssertTrue(e.selectTool("erase.hard"));XCTAssertTrue(e.switchAdvancedTool());XCTAssertEqual("ink.fine",e.toolId)
        XCTAssertEqual(options,try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).advancedInputSettings)
        XCTAssertTrue(e.setGestureSettings(fingerDrawing:false,twoFingerUndo:false));XCTAssertFalse(e.advancedInputSettings.fingerDrawing);XCTAssertEqual("none",e.advancedInputSettings.twoFingerTap);XCTAssertTrue(e.setAdvancedInputSettings(options))
        XCTAssertTrue(e.begin(pen));var last=pen;last.x=0.6;e.append(last);XCTAssertTrue(e.end());XCTAssertTrue(e.undo());XCTAssertEqual(options,e.document.advancedInputSettings)
    }
    func testGraphDragIsLiveAndCommitsOneUndo()throws{
        var e=DrawingEngine(document:DrawingDocument(width:300,height:240));let graph=GeometryDiagramGraph(nodes:[GeometryDiagramNode(id:"a",title:"Start",rect:GeometryRect(x:20,y:20,width:50,height:30)),GeometryDiagramNode(id:"b",title:"Finish",rect:GeometryRect(x:180,y:150,width:60,height:40))],edges:[GeometryDiagramEdge(id:"link",fromId:"a",toId:"b")],rootId:"a")
        XCTAssertTrue(e.setAdvancedDiagramGraph(graph));let before=e.document
        XCTAssertEqual("a",e.beginAdvancedDiagramGesture(DrawingPoint(x:0.15,y:0.12)));XCTAssertFalse(e.endAdvancedDiagramGesture());XCTAssertEqual(before,e.document)
        XCTAssertEqual("a",e.beginAdvancedDiagramGesture(DrawingPoint(x:0.15,y:0.12)));e.appendAdvancedDiagramGesture(DrawingPoint(x:0.25,y:0.22));XCTAssertEqual(before,e.document);XCTAssertNotEqual(before,e.displayDocument)
        XCTAssertTrue(e.endAdvancedDiagramGesture());let moved=try XCTUnwrap(e.advancedDiagramGraph);XCTAssertEqual(moved.nodes[0].rect.x,50,accuracy:1e-8);XCTAssertNotEqual(try DrawingDiagramLayout.connector(graph:graph,edge:graph.edges[0]),try DrawingDiagramLayout.connector(graph:moved,edge:moved.edges[0]))
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertEqual("a",e.beginAdvancedDiagramGesture(DrawingPoint(x:0.15,y:0.12)));e.appendAdvancedDiagramGesture(DrawingPoint(x:0.4,y:0.4));e.cancelAdvancedDiagramGesture();XCTAssertEqual(before,e.displayDocument)
    }
    func testBrushStabilizationChangesActualDabsAndPreservesEndpoint()throws{
        let points=[DrawingPoint(x:0.1,y:0.5),DrawingPoint(x:0.2,y:0.65),DrawingPoint(x:0.3,y:0.35),DrawingPoint(x:0.4,y:0.65),DrawingPoint(x:0.5,y:0.35),DrawingPoint(x:0.6,y:0.5)]
        let settings=AdvancedBrushSettings(spacing:0.1,scatter:0,jitter:0);var adjusted=settings;adjusted.stabilization=1
        let normal=AdvancedBrushRaster.dabs(points:points,paperWidth:400,paperHeight:400,size:12,settings:settings,strokeId:"fixed"),stable=AdvancedBrushRaster.dabs(points:points,paperWidth:400,paperHeight:400,size:12,settings:adjusted,strokeId:"fixed")
        XCTAssertFalse(normal.isEmpty);XCTAssertFalse(stable.isEmpty);XCTAssertNotEqual(normal,stable);XCTAssertLessThan(stable.count,normal.count)
        XCTAssertEqual(normal.last!.x,stable.last!.x,accuracy:0.01);XCTAssertEqual(normal.last!.y,stable.last!.y,accuracy:0.01)
        XCTAssertEqual(adjusted,try JSONDecoder().decode(AdvancedBrushSettings.self,from:JSONEncoder().encode(adjusted)))
    }
    func testDuplicateActualPresetAndJoinOpenPaths()throws{
        var e=DrawingEngine(document:DrawingDocument(width:256,height:256))
        func path(_ x:Double,_ y:Double)->GeometryRegion{GeometryRegion(contours:[GeometryPath(nodes:[GeometryNode(point:GeometryPoint(x:x,y:y)),GeometryNode(point:GeometryPoint(x:x+30,y:y+20))],closed:false)])}
        XCTAssertTrue(e.insertAdvancedVector(path(10,10),style:AdvancedVectorStyle(strokeColor:"#112233")));let a=try XCTUnwrap(e.selection.first)
        XCTAssertTrue(e.insertAdvancedVector(path(40,30),style:AdvancedVectorStyle(strokeColor:"#112233")));let b=try XCTUnwrap(e.selection.first)
        let before=e.document;XCTAssertTrue(e.joinAdvancedVectors([a,b]));XCTAssertEqual(e.document.activeLayer.objects.count,1);XCTAssertEqual(e.document.activeLayer.objects.first?.vectorRegion?.contours.count,1)
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document)
        XCTAssertTrue(e.saveAdvancedVectorPreset("Shape",objectId:a));let first=e.advancedToolPresetState.vectorPresets[0];XCTAssertTrue(e.duplicateAdvancedToolPreset(first.id,name:"Duplicate"));let duplicate=e.advancedToolPresetState.vectorPresets[1];XCTAssertNotEqual(first.id,duplicate.id);XCTAssertEqual(first.region,duplicate.region);XCTAssertEqual(first.style,duplicate.style)
    }
}
