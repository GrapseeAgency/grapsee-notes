import XCTest
@testable import NotesCore

final class DrawingPixelToolsTests:XCTestCase {
    let white:UInt32=0xFFF1F0E8,black:UInt32=0xFF101010,green:UInt32=0xFF558F39,red:UInt32=0xFFFF0000
    func testBucketStopsAtClosedInkAndPreservesHoles(){
        var data=[UInt32](repeating:white,count:144)
        for i in 2...9{data[2*12+i]=black;data[9*12+i]=black;data[i*12+2]=black;data[i*12+9]=black}
        data[5*12+5]=black
        let r=DrawingPixelTools.floodRegion(pixels:data,width:12,height:12,seedX:4,seedY:4,color:green)!
        XCTAssertEqual(r.left,3);XCTAssertEqual(r.top,3);XCTAssertEqual(r.width,6);XCTAssertEqual(r.height,6)
        XCTAssertEqual(r.pixels.filter{$0==green}.count,35);XCTAssertEqual(r.pixels[14],0)
        let outside=DrawingPixelTools.floodRegion(pixels:data,width:12,height:12,seedX:0,seedY:0,color:green)!
        XCTAssertEqual(outside.width,12);XCTAssertEqual(outside.height,12);XCTAssertEqual(outside.pixels[4*12+4],0)
    }
    func testBucketConnectivityAndBounds(){
        let p=[white,black,black,white]
        let r=DrawingPixelTools.floodRegion(pixels:p,width:2,height:2,seedX:0,seedY:0,color:green,tolerance:0)!
        XCTAssertEqual(r.width,1);XCTAssertEqual(r.height,1)
        XCTAssertNil(DrawingPixelTools.floodRegion(pixels:p,width:2,height:2,seedX:2,seedY:0,color:green))
    }
    private func mark(_ tool:String,_ shape:String,_ points:[DrawingPoint])->DrawingObject{
        DrawingObject(kind:"blend",toolId:tool,points:points,color:"#00FF00",size:24,shape:shape)
    }
    func testRealBlurChangesExistingAlphaWithoutPaintingSelectedColor(){
        var a=[UInt32](repeating:0,count:4096);a[32*64+32]=red
        let o=mark("blend.soften","pixel-blur",[DrawingPoint(x:32.0/63,y:32.0/63)])
        let before=a;XCTAssertTrue(DrawingPixelTools.applyBlend(pixels:&a,width:64,height:64,sourceWidth:64,object:o))
        XCTAssertNotEqual(a[32*64+32],before[32*64+32]);XCTAssertGreaterThan(a.filter{$0 != 0}.count,1)
        XCTAssertTrue(a.allSatisfy{(($0>>8)&255)==0})
        var replay=before;DrawingPixelTools.applyBlend(pixels:&replay,width:64,height:64,sourceWidth:64,object:o)
        XCTAssertEqual(a,replay)
        var blank=[UInt32](repeating:0,count:4096);XCTAssertFalse(DrawingPixelTools.applyBlend(pixels:&blank,width:64,height:64,sourceWidth:64,object:o))
        XCTAssertTrue(blank.allSatisfy{$0==0})
    }
    func testSmudgeMovesExistingRedIntoNeighborAndLeavesFarPixelsAlone(){
        var a=[UInt32](repeating:0,count:4096)
        for y in 26...38{for x in 14...16{a[y*64+x]=red}}
        let before=a
        var o=mark("blend.smudge","pixel-smudge",[DrawingPoint(x:15.0/63,y:32.0/63),DrawingPoint(x:35.0/63,y:32.0/63)])
        XCTAssertTrue(DrawingPixelTools.applyBlend(pixels:&a,width:64,height:64,sourceWidth:64,object:o))
        XCTAssertTrue(a.indices.contains{i in i%64>16&&before[i]==0&&a[i] != 0})
        XCTAssertTrue(a.allSatisfy{(($0>>8)&255)==0});XCTAssertEqual(a[4095],0)
        var legacy=before;o.shape=""
        XCTAssertFalse(DrawingPixelTools.applyBlend(pixels:&legacy,width:64,height:64,sourceWidth:64,object:o));XCTAssertEqual(legacy,before)
    }
    func testGenuineBrushPacksAndDistinctProfiles(){
        XCTAssertEqual(DrawingCatalog.brushTools("Essential").map{$0.id},["pencil.graphite","pencil.mechanical","ink.fine","ink.brush","erase.hard","erase.soft","paint.watercolour","paint.oil"])
        for family in DrawingCatalog.families{
            let tools=DrawingCatalog.brushTools(family);XCTAssertFalse(tools.isEmpty);XCTAssertTrue(tools.allSatisfy{$0.kind != "action"})
        }
        XCTAssertEqual(DrawingBrushProfiles.profile("pencil.mechanical").alpha,1)
        let profiles=DrawingCatalog.tools.filter{$0.kind=="stroke"}.map{DrawingBrushProfiles.profile($0.id)}
        let identity=profiles.map{p in "\(p.style):\(p.width):\(p.minPressure):\(p.pressureExponent):\(p.tiltWidth):\(p.alpha):\(p.grainCount):\(p.grainSize)"}
        XCTAssertEqual(Set(identity).count,profiles.count)
    }
}
