import XCTest
@testable import NotesCore
final class AdvancedRasterWarpTests:XCTestCase{
    private func p(_ x:Double,_ y:Double)->GeometryPoint{.init(x:x,y:y)}
    private func pixel(_ x:Int,_ y:Int)->UInt32{0xff000000 | (UInt32(x*10)<<16) | (UInt32(y*10)<<8) | 31}
    private func data()->[UInt32]{(0..<256).map{pixel($0%16,$0/16)}}
    private func quad(_ w:Double,_ h:Double)->[GeometryPoint]{[p(0,0),p(w,0),p(w,h),p(0,h)]}
    func testExactIdentityTranslationAndTransparentPadding()throws{
        let src=data();XCTAssertEqual(try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:quad(16,16)),src);XCTAssertEqual(try AdvancedRasterWarp.perspective(pixels:[0x00abcdef,0xff102030],width:2,height:1,quad:quad(2,1)),[0x00abcdef,0xff102030])
        let r=try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:quad(16,16).map{$0+p(2,3)},outputWidth:20,outputHeight:20)
        for y in 0..<20{for x in 0..<20{XCTAssertEqual(r[y*20+x],(2...17).contains(x) && (3...18).contains(y) ? pixel(x-2,y-3):0)}}
    }
    func testRealProjectiveMappingAndAlphaCorrectSampling()throws{
        let src=data(),r=try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:[p(0,0),p(16,0),p(8,8),p(0,8)])
        for y in 1...5{for x in 1...6{let py=Double(y)+0.5,px=Double(x)+0.5,v=py/(16-py),u=px*(1+v)/16,got=r[y*16+x];XCTAssertEqual(got>>24,255);XCTAssertLessThanOrEqual(abs(Int(((u*16-0.5)*10).rounded())-Int((got>>16)&255)),1);XCTAssertLessThanOrEqual(abs(Int(((v*16-0.5)*10).rounded())-Int((got>>8)&255)),1)}}
        XCTAssertEqual(r[10*16+10],0);let off=try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:[p(10,0),p(20,0),p(30,20),p(15,10)],outputWidth:32,outputHeight:24)
        let xx=15.5,yy=5.5,den=10/(xx-0.5*yy),u=2*(1-den),v=yy*den/10,got=off[5*32+15];XCTAssertEqual(got>>24,255);XCTAssertLessThanOrEqual(abs(Int(((u*16-0.5)*10).rounded())-Int((got>>16)&255)),1);XCTAssertLessThanOrEqual(abs(Int(((v*16-0.5)*10).rounded())-Int((got>>8)&255)),1)
        let a=try AdvancedRasterWarp.perspective(pixels:[0xffff0000,0x000000ff],width:2,height:1,quad:quad(4,1),outputWidth:4,outputHeight:1)[1];XCTAssertEqual(a>>24,191);XCTAssertEqual((a>>16)&255,255);XCTAssertEqual(a&255,0)
    }
    func testMeshInteriorDeformationAndFoldRejection()throws{
        let src=data(),grid=(0...2).flatMap{y in (0...2).map{x in p(Double(x)*8,Double(y)*8)}};XCTAssertEqual(try AdvancedRasterWarp.mesh(pixels:src,width:16,height:16,columns:3,rows:3,points:grid),src)
        var w=grid;w[4]=p(12.5,10.5);let r=try AdvancedRasterWarp.mesh(pixels:src,width:16,height:16,columns:3,rows:3,points:w);XCTAssertNotEqual(src[10*16+12],r[10*16+12]);XCTAssertLessThanOrEqual(abs(75-Int((r[10*16+12]>>16)&255)),1);XCTAssertLessThanOrEqual(abs(75-Int((r[10*16+12]>>8)&255)),1);XCTAssertTrue(r.allSatisfy{$0>>24==255})
        var f=grid;f[4]=p(30,30);XCTAssertThrowsError(try AdvancedRasterWarp.mesh(pixels:src,width:16,height:16,columns:3,rows:3,points:f));XCTAssertThrowsError(try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:[p(0,0),p(16,16),p(16,0),p(0,16)]))
    }
    func testLiquifyLocalDisplacementAndBounds()throws{
        let src=data(),c=p(8.5,8.5),d=p(2,0);XCTAssertEqual(try AdvancedRasterWarp.liquify(pixels:src,width:16,height:16,center:c,delta:d,radius:5,strength:0),src)
        let r=try AdvancedRasterWarp.liquify(pixels:src,width:16,height:16,center:c,delta:d,radius:5,strength:1);XCTAssertEqual(r[8*16+8],pixel(6,8));var changed=0
        for y in 0..<16{for x in 0..<16{if (p(Double(x)+0.5,Double(y)+0.5)-c).length>=5{XCTAssertEqual(src[y*16+x],r[y*16+x])}else if src[y*16+x] != r[y*16+x]{changed+=1}}};XCTAssertGreaterThan(changed,20)
        XCTAssertThrowsError(try AdvancedRasterWarp.liquify(pixels:src,width:16,height:16,center:c,delta:p(8,0),radius:5,strength:1));XCTAssertThrowsError(try AdvancedRasterWarp.perspective(pixels:src,width:16,height:16,quad:quad(16,16),outputWidth:2049,outputHeight:1))
    }

    func testRasterWarpCommitRejectsChangedSameImageAndKeepsSingleUndo()throws{
        // Real valid, differently coloured RGBA PNGs; second object has other dimensions.
        let originalPNG="iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAO0lEQVR4nGNgYGD4r80g+D+MQel/I4PxfwYGS/H/2pYa/8MsLf83WnoBBYr0/msX2f8PKwr431iU+B8AtoIT7SundXAAAAAASUVORK5CYII="
        let changedPNG="iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAPElEQVR4nGMQVDL+b6Pk8j9dKfT/JKW0/wyC0V7/baKj/6dH5/yfFF0LFJiS+N9mStH/9CnN/ydNmfIfADFJGLWv1hDyAAAAAElFTkSuQmCC"
        let stalePNG="iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAPklEQVR4nAEzAMz/ACZMcv9RTIP/fEyU/6dMpf8AJoWJ/1GFmv98hav/p4W8/wAmvqD/Ub6x/3y+wv+nvtP/yOEenRNqimoAAAAASUVORK5CYII="
        let otherPNG="iVBORw0KGgoAAAANSUhEUgAAAAIAAAAFCAYAAABvsz2cAAAAM0lEQVR4nGOwrdr+P6PqxH8G283n/mdsvg9kvHn6P+PNNyBD9c//DFVeICNO+H9GnMp/AEtbGK/oSm03AAAAAElFTkSuQmCC"
        let original=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:0.1,y:0.1),.init(x:0.4,y:0.5)],imageBase64:originalPNG,advancedAssetName:"First.png",advancedAssetKind:"png")
        let other=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:0.6,y:0.1),.init(x:0.9,y:0.8)],imageBase64:otherPNG,advancedAssetName:"Second.png",advancedAssetKind:"png")
        let layer=DrawingLayer(objects:[original,other]),frame=DrawingFrame(layers:[layer])
        let document=DrawingDocument(width:640,height:480,frames:[frame],activeFrameId:frame.id,activeLayerId:layer.id)
        XCTAssertTrue(document.isValid)
        var engine=DrawingEngine(document:document)
        XCTAssertTrue(engine.selectAdvancedObject(original.id))
        XCTAssertFalse(engine.canUndo)
        let first=AdvancedRasterWarpResult(objectId:original.id,original:original,pngBase64:changedPNG)
        let stale=AdvancedRasterWarpResult(objectId:original.id,original:original,pngBase64:stalePNG)
        XCTAssertTrue(engine.commitAdvancedRasterWarp(first))
        var updated=original;updated.imageBase64=changedPNG
        XCTAssertEqual(engine.document.activeLayer.objects,[updated,other])
        let committed=engine.document
        XCTAssertFalse(engine.commitAdvancedRasterWarp(stale))
        XCTAssertEqual(engine.document,committed)
        XCTAssertTrue(engine.undo())
        XCTAssertEqual(engine.document,document)
        XCTAssertFalse(engine.canUndo)
        XCTAssertTrue(engine.canRedo)
        XCTAssertTrue(engine.redo())
        XCTAssertEqual(engine.document,committed)
        XCTAssertFalse(engine.canRedo)
    }
}
