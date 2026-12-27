import Foundation
import XCTest
@testable import NotesCore

final class AdvancedStickerScreenToneTests:XCTestCase {
    func testSelectedArtIsPrivateEditableAndPortable() throws {
        let ink=DrawingObject(points:[DrawingPoint(x:0.25,y:0.25,pressure:0.35,tilt:0.2,elapsedMs:0),DrawingPoint(x:0.5,y:0.75,pressure:0.9,tilt:0.4,elapsedMs:12)],size:4)
        let rect=try DrawingGeometry.shape(id:"rectangle",rect:GeometryRect(x:0.25,y:0.25,width:0.25,height:0.5))
        let path=try AdvancedVector.mark(.init(contours:[rect]),style:.init(fillColor:"#228833",strokeWidth:2,dash:[4,6]))
        let other=DrawingObject(kind:"text",toolId:"text.insert",points:[DrawingPoint(x:0.1,y:0.1)],text:"PRIVATE UNSELECTED")
        var src=DrawingEngine(document:.init(title:"DO NOT EXPORT NOTE TITLE",width:400,height:200,frames:[.init(layers:[.init(objects:[ink,path,other])])]))
        XCTAssertTrue(src.selectAdvancedObject(ink.id));XCTAssertTrue(src.selectAdvancedObject(path.id,additive:true))
        let original=src.document,bytes=try AdvancedSticker.capture(engine:src,name:"Artist sticker").encode()
        XCTAssertEqual(original,src.document);XCTAssertFalse(String(decoding:bytes,as:UTF8.self).contains("PRIVATE UNSELECTED"));XCTAssertFalse(String(decoding:bytes,as:UTF8.self).contains("DO NOT EXPORT"))
        let s=try AdvancedSticker.decode(bytes);XCTAssertEqual(s.marks,[ink,path])
        let preview=s.previewArtwork;XCTAssertEqual(preview.width,256);XCTAssertEqual(preview.height,256);XCTAssertEqual(preview.activeLayer.objects.count,2);XCTAssertEqual(preview.transparentPaper,true)
        var dest=DrawingEngine(document:.init(width:200,height:400));let before=dest.document
        XCTAssertTrue(try s.insert(into:&dest));let m=dest.document.activeLayer.objects
        XCTAssertEqual(m.count,2);XCTAssertEqual(Set(m.map{$0.id}),dest.selection);XCTAssertNotEqual(m[0].id,ink.id);XCTAssertEqual(m[0].sourceStrokeId,ink.id)
        let a=m[0].points[0],b=m[0].points[1];XCTAssertEqual((b.x-a.x)*200,100,accuracy:1e-7);XCTAssertEqual((b.y-a.y)*400,100,accuracy:1e-7)
        XCTAssertEqual(a.pressure,ink.points[0].pressure);XCTAssertEqual(b.elapsedMs,12);XCTAssertEqual(m[0].size,4,accuracy:1e-9);XCTAssertEqual(m[1].advancedVectorStyle,path.advancedVectorStyle)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(dest.document)).activeLayer.objects,m)
        XCTAssertTrue(dest.undo());XCTAssertEqual(before,dest.document);XCTAssertTrue(dest.redo());XCTAssertEqual(m,dest.document.activeLayer.objects);XCTAssertTrue(try s.insert(into:&dest));XCTAssertEqual(Set(dest.document.activeLayer.objects.map{$0.id}).count,4)
    }
    func testInvalidFilesSelectionsAndLayersLeaveDocumentAlone()throws {
        let ink=DrawingObject(points:[.init(x:0.3,y:0.4)])
        var l=DrawingLayer(objects:[ink]),e=DrawingEngine(document:.init(frames:[.init(layers:[l])]))
        XCTAssertThrowsError(try AdvancedSticker.capture(engine:e,name:"Empty"));XCTAssertTrue(e.selectAdvancedObject(ink.id))
        let s=try AdvancedSticker.capture(engine:e,name:"Stamp"),bytes=try s.encode()
        var dup=Data("{\"format\":\"other\",".utf8);dup.append(bytes.dropFirst());XCTAssertThrowsError(try AdvancedSticker.decode(dup))
        XCTAssertThrowsError(try AdvancedSticker.decode(Data(repeating:0,count:AdvancedSticker.maximumBytes+1)))
        l.locked=true;var blocked=DrawingEngine(document:.init(frames:[.init(layers:[l])]));let before=blocked.document
        XCTAssertThrowsError(try s.insert(into:&blocked));XCTAssertEqual(before,blocked.document);XCTAssertFalse(blocked.canUndo)
        l.locked=false;l.opacity=0.5;var blended=DrawingEngine(document:.init(frames:[.init(layers:[l])]));XCTAssertTrue(blended.selectAdvancedObject(ink.id));XCTAssertThrowsError(try AdvancedSticker.capture(engine:blended,name:"No flatten"))
    }
    func testRealScreenAnglePeriodCoverageInkAndAlpha(){
        let gray:UInt32=0xff808080,black:UInt32=0xff000000,white:UInt32=0xffffffff,n=96
        func image(_ t:AdvancedScreenTone)->[UInt32]{var px=[UInt32](repeating:gray,count:n*n);XCTAssertTrue(t.apply(pixels:&px,width:n,height:n));return px}
        var line=AdvancedScreenTone(pattern:"lines",period:12,angle:0,ink:"#000000",paper:"#FFFFFF",preserveInk:false)
        let rows=image(line);XCTAssertEqual(rows[0],black);XCTAssertEqual(rows[6*n],white);XCTAssertEqual(rows[0],rows[12*n]);XCTAssertTrue(rows.prefix(n).allSatisfy{$0==rows[0]})
        line.angle=90;let col=image(line);XCTAssertEqual(col[6],white);XCTAssertEqual(col[6*n],black)
        line.angle=22.5;var images=[[UInt32]]()
        for mode in ["dots","lines","cross"]{line.pattern=mode;let px=image(line);images.append(px);let mean=Double(px.reduce(0){$0+Int($1&255)})/Double(px.count);XCTAssertEqual(mean,128,accuracy:3)}
        XCTAssertNotEqual(images[0],images[1]);XCTAssertNotEqual(images[1],images[2]);XCTAssertNotEqual(images[0],images[2])
        var p:[UInt32]=[0xff101010,0x60808080,0x00123456,white];line.preserveInk=true;XCTAssertTrue(line.apply(pixels:&p,width:4,height:1));XCTAssertEqual(p[0],0xff101010);XCTAssertEqual(p[1]>>24,0x60);XCTAssertEqual(p[2],0x00123456);XCTAssertEqual(p[3],white)
        var tiny=[UInt32](repeating:gray,count:64);XCTAssertTrue(line.apply(pixels:&tiny,width:8,height:8,sourceWidth:4096));XCTAssertTrue(tiny.allSatisfy{$0==gray})
    }
    func testReferenceSizedPaperSavesAndRejectsUnsupportedTileSize()throws {
        var e=DrawingEngine(document:.init(width:2560,height:1600));let before=e.document
        let stack=AdvancedEffectStack(effects:[.init(effectId:"manga-screentone",amount:0.8,screenTone:.init(pattern:"cross",period:11,angle:33,ink:"#152023",paper:"#FEF5DD",preserveInk:true))])
        XCTAssertTrue(e.setAdvancedImageEffects(stack));XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)).activeLayer.advancedImageEffects,stack)
        XCTAssertFalse(e.setAdvancedImageEffects(.init(effects:[.init(effectId:"restore-learned")])))
        XCTAssertFalse(e.setCanvasSize(width:4096,height:4096));XCTAssertTrue(e.undo());XCTAssertEqual(e.document,before);XCTAssertTrue(e.setAdvancedMaterial(.init()));XCTAssertTrue(e.undo())
        var px=[UInt32](repeating:0,count:2560*1600);px[0]=0xff808080;px[1]=0x00446688;XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&px,width:2560,height:1600,stack:stack));XCTAssertNotEqual(px[0],0xff808080);XCTAssertEqual(px[1],0x00446688)
        XCTAssertFalse(AdvancedEffectLimits.raster(2560,2000));XCTAssertFalse(AdvancedScreenTone(period:0).isValid);XCTAssertFalse(AdvancedImageEffect(effectId:"grain",screenTone:.init()).isValid)
    }
}
