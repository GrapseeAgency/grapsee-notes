import XCTest
@testable import NotesCore

final class AdvancedArtistHandoffTests:XCTestCase{
    func testStickerMaskLayerBounceRetimeProjectReopenPreservesEditableGeometry()throws{
        var seed=DrawingEngine(document:DrawingDocument(title:"Private seed",width:640,height:640,transparentPaper:true))
        func insert(_ engine:inout DrawingEngine,_ shape:String,_ rect:GeometryRect,_ color:String)throws{
            let path=try DrawingGeometry.shape(id:shape,rect:rect)
            XCTAssertTrue(engine.insertAdvancedVector(GeometryRegion(contours:[path]),style:AdvancedVectorStyle(fillColor:color,strokeColor:nil)))
        }
        try insert(&seed,"ellipse",GeometryRect(x:80,y:80,width:480,height:480),"#CC3322")
        try insert(&seed,"rectangle",GeometryRect(x:235,y:150,width:170,height:70),"#F0CC88");seed.selectAll()
        let sticker=try AdvancedSticker.decode(AdvancedSticker.capture(engine:seed,name:"Bouncing character").encode())
        var e=DrawingEngine(document:DrawingDocument(title:"ঝিল্লি | Quiet Days",width:2560,height:1600,transparentPaper:true))
        try insert(&e,"rectangle",GeometryRect(x:0,y:1320,width:2560,height:280),"#223344");let base=e.document.activeLayerId
        XCTAssertTrue(e.addLayer("Shadow"));let shadow=e.document.activeLayerId
        try insert(&e,"ellipse",GeometryRect(x:1010,y:960,width:540,height:120),"#505050")
        XCTAssertTrue(e.addLayer("Character"));let character=e.document.activeLayerId
        XCTAssertTrue(try sticker.insert(into:&e,at:DrawingPoint(x:0.5,y:0.42),scale:1));XCTAssertEqual(e.selection.count,2)
        XCTAssertTrue(e.selectTool("select.rect"));XCTAssertTrue(e.begin(DrawingPoint(x:0.42,y:0.31)));e.append(DrawingPoint(x:0.56,y:0.53));XCTAssertTrue(e.end())
        XCTAssertTrue(e.maskSelection());let masked=e.document.activeLayer.mask;XCTAssertEqual(masked.count,4)
        let editable=e.document.activeLayer.objects;XCTAssertTrue(editable.allSatisfy{$0.vectorRegion != nil});XCTAssertEqual(editable.count,2)
        XCTAssertTrue(editable.allSatisfy{mark in !sticker.marks.contains{$0.id==mark.id}})
        var s=try XCTUnwrap(AdvancedAnimationState.fromFrame(frameId:e.document.activeFrameId,durationMs:2000));s.fps=12
        let scene=s.activeSceneId
        func key(_ target:String,_ channel:String,_ time:Int,_ value:Double)throws{s=try XCTUnwrap(s.upsertingKeyframe(sceneId:scene,targetId:target,targetKind:"layer",channel:channel,timeMs:time,value:value,easing:"linear"))}
        for (t,y) in [(0,0.0),(800,-0.18),(2000,0.0)]{try key(character,"translation-y",t,y)}
        for (t,x) in [(0,1.0),(800,1.15),(2000,1.0)]{try key(character,"scale-x",t,x)}
        for (t,a) in [(0,0.8),(800,0.4),(2000,0.8)]{try key(shadow,"opacity",t,a)}
        XCTAssertTrue(e.setAdvancedAnimationState(s));let before=e.document
        let picked=Set(try XCTUnwrap(s.activeScene).tracks.map{AdvancedTimelineKeyRef(trackId:$0.id,timeMs:800)})
        let retimed=try AdvancedTimelineEditing.move(s,sceneId:scene,selection:picked,deltaMs:200)
        XCTAssertTrue(e.setAdvancedAnimationState(retimed.state));let committed=e.document
        let projected=try AdvancedAnimationMedia.prepare(document:committed,state:retimed.state).project(sceneId:scene,timeMs:1000)
        let transform=try XCTUnwrap(projected.layerAffines[character]);XCTAssertEqual(transform.ty,-0.18,accuracy:1e-12);XCTAssertEqual(transform.a,1.15,accuracy:1e-12)
        let frame=projected.document.activeFrame
        XCTAssertEqual(frame.layers.first{$0.id==character}?.mask,masked);XCTAssertEqual(frame.layers.first{$0.id==character}?.objects,editable)
        XCTAssertEqual(try XCTUnwrap(frame.layers.first{$0.id==shadow}?.opacity),0.4,accuracy:1e-12);XCTAssertNil(projected.layerAffines[base])
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertTrue(e.redo());XCTAssertEqual(committed,e.document)
        let reopened=try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document));XCTAssertEqual(reopened,committed)
        XCTAssertEqual(reopened.width,2560);XCTAssertEqual(reopened.height,1600);XCTAssertEqual(reopened.title,"ঝিল্লি | Quiet Days")
        let samples=try XCTUnwrap(reopened.advancedAnimationState?.exportSamples());XCTAssertEqual(samples.count,24);XCTAssertEqual(samples.reduce(0){$0+$1.durationMs},2000);XCTAssertEqual(samples[12].sceneTimeMs,1000)
    }
}
