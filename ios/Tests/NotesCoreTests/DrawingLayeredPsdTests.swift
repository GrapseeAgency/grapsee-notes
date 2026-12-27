import XCTest
@testable import NotesCore

final class DrawingLayeredPsdTests:XCTestCase{
    private func pixel(_ w:Int,_ h:Int,_ c:[UInt8])->DrawingRgbaRaster{DrawingRgbaRaster(width:w,height:h,rgba:Data((0..<(w*h*4)).map{c[$0%4]}))}
    private func create()->DrawingLayeredPsd{
        let mask=DrawingPsdMask(left:1,top:1,width:2,height:2,values:Data([0,64,127,255]),outside:0)
        return DrawingLayeredPsd(width:64,height:64,layers:[
            DrawingPsdLayer(name:"Paper",raster:pixel(64,64,[11,22,33,255])),
            DrawingPsdLayer(name:"নদী",left:3,top:4,raster:pixel(5,6,[220,40,60,160]),opacity:173,blendMode:"multiply",groups:["Art","Ink"],mask:mask),
            DrawingPsdLayer(name:"Hidden",left:7,top:8,raster:pixel(2,3,[20,130,240,255]),visible:false,locked:true,blendMode:"screen",groups:["Art"])
        ],composite:pixel(64,64,[11,22,33,255]))
    }
    func testIndependentLayersGroupsMasksOpacityAndUnicodeRoundTrip()throws{
        let doc=create(),encoded=try DrawingLayeredPsdCodec.encode(doc)
        var decoded=try DrawingLayeredPsdCodec.decode(encoded)
        XCTAssertEqual(decoded.layers.map{$0.name},["Paper","নদী","Hidden"]);XCTAssertEqual(decoded.width,64);XCTAssertEqual(decoded.height,64)
        for(a,b) in zip(doc.layers,decoded.layers){
            XCTAssertEqual(a.left,b.left);XCTAssertEqual(a.top,b.top);XCTAssertEqual(a.visible,b.visible);XCTAssertEqual(a.locked,b.locked)
            XCTAssertEqual(a.opacity,b.opacity);XCTAssertEqual(a.blendMode,b.blendMode);XCTAssertEqual(a.groups,b.groups);XCTAssertEqual(a.raster,b.raster)
        }
        let a=try XCTUnwrap(doc.layers[1].mask),b=try XCTUnwrap(decoded.layers[1].mask)
        XCTAssertEqual(a.left,b.left);XCTAssertEqual(a.top,b.top);XCTAssertEqual(a.outside,b.outside);XCTAssertEqual(a.values,b.values)
        decoded.composite=doc.composite;XCTAssertEqual(try DrawingLayeredPsdCodec.encode(decoded),encoded)
    }
    func testFlattenedRgbPsdRetainsActualPixelsAndAlpha()throws{
        let raster=pixel(64,64,[80,90,100,128]);let decoded=try DrawingLayeredPsdCodec.decode(DrawingPsdCodec.encode(raster))
        XCTAssertEqual(decoded.layers.count,1);XCTAssertEqual(decoded.layers[0].raster,raster)
    }
    func testMalformedOrUnsupportedNeverReturnsPartialProject()throws{
        let good=try DrawingLayeredPsdCodec.encode(create())
        for length in [0,25,50,150,300]{XCTAssertThrowsError(try DrawingLayeredPsdCodec.decode(Data(good.prefix(length))))}
        var broken=good;broken[13]=127;XCTAssertThrowsError(try DrawingLayeredPsdCodec.decode(broken))
        var doc=create();doc.layers=[DrawingPsdLayer(name:"Bad",blendMode:"unsupported")];XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(doc))
        XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(DrawingLayeredPsd(width:3000,height:1800,layers:doc.layers,composite:doc.composite)))
        var oversized=good;oversized[14]=0;oversized[15]=0;oversized[16]=11;oversized[17]=184
        XCTAssertThrowsError(try DrawingLayeredPsdCodec.decode(oversized))

        doc.layers=[DrawingPsdLayer(name:"Off canvas",left:63,raster:pixel(2,2,[0,0,0,255]))];XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(doc))
    }
    func testRealPackBitsLayerChannelsIndependentFixture()throws{
        // Independent PSD bytes, not the application's encoder: 2x2 RGBA
        // pixel layer, four individually RLE-encoded planar channel rows.
        struct W{
            var data=Data()
            mutating func byte(_ v:Int){data.append(UInt8(truncatingIfNeeded:v))}
            mutating func u16(_ v:Int){byte(v>>8);byte(v)}
            mutating func u32(_ v:Int){byte(v>>24);byte(v>>16);byte(v>>8);byte(v)}
            mutating func text(_ s:String){data.append(contentsOf:s.utf8)}
        }
        func plane(_ v:Int)->Data{var w=W();w.u16(1);w.u16(2);w.u16(2);for _ in 0..<2{w.byte(255);w.byte(v)};return w.data}
        let channels=[(-1,128),(0,210),(1,40),(2,90)].map{($0.0,plane($0.1))}
        var extra=W();extra.u32(0);extra.u32(0);extra.byte(3);extra.text("RLE")
        var info=W();info.u16(1);info.u32(0);info.u32(0);info.u32(2);info.u32(2);info.u16(channels.count)
        for(id,p) in channels{info.u16(id);info.u32(p.count)}
        info.text("8BIM");info.text("norm");info.byte(255);info.byte(0);info.byte(0);info.byte(0)
        info.u32(extra.data.count);info.data.append(extra.data);for(_,p) in channels{info.data.append(p)};if info.data.count%2 != 0{info.byte(0)}
        var outer=W();outer.u32(info.data.count);outer.data.append(info.data);outer.u32(0)
        var d=W();d.text("8BPS");d.u16(1);for _ in 0..<6{d.byte(0)};d.u16(3);d.u32(2);d.u32(2);d.u16(8);d.u16(3)
        d.u32(0);d.u32(0);d.u32(outer.data.count);d.data.append(outer.data);d.u16(0)
        for v in [210,40,90]{for _ in 0..<4{d.byte(v)}}
        let decoded=try DrawingLayeredPsdCodec.decode(d.data)
        XCTAssertEqual(decoded.layers.first?.name,"RLE");XCTAssertEqual(decoded.layers.first?.raster,pixel(2,2,[210,40,90,128]))
    }
    func testActualClippingAndTransparencyOnlyLockRecords()throws{
        let base=pixel(64,64,[20,40,70,128]),top=pixel(16,16,[255,3,7,255])
        let first=DrawingPsdLayer(name:"Base",raster:base,groups:["Art"]),last=DrawingPsdLayer(name:"Clipped",left:2,top:3,raster:top,groups:["Art"],clipping:true,alphaLock:true)
        let doc=DrawingLayeredPsd(width:64,height:64,layers:[first,last],composite:base),bytes=try DrawingLayeredPsdCodec.encode(doc)
        var decoded=try DrawingLayeredPsdCodec.decode(bytes);XCTAssertFalse(decoded.layers[0].clipping);XCTAssertTrue(decoded.layers[1].clipping);XCTAssertTrue(decoded.layers[1].alphaLock);XCTAssertFalse(decoded.layers[1].locked)
        XCTAssertEqual(decoded.layers[1].groups,["Art"]);XCTAssertEqual(decoded.layers[1].raster,top);XCTAssertEqual(decoded.layers[0].raster,base)
        decoded.composite=base;XCTAssertEqual(try DrawingLayeredPsdCodec.encode(decoded),bytes)
        var bad=doc;bad.layers=[last];XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(bad));var other=last;other.groups=["Other"];bad.layers=[first,other];XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(bad));other=last;other.clipping=false;bad.layers=[first,.init(name:"Outside"),other];XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(bad))
    }
    func testClippingOrphanAfterRealReorderOrDeletionCannotBindToSyntheticPaper()throws{
        var drawing=DrawingDocument(width:64,height:64);drawing.transparentPaper=false
        var e=DrawingEngine(document:drawing);let base=e.document.activeLayerId
        XCTAssertTrue(e.addLayer("Clipped"));let clip=e.document.activeLayerId;XCTAssertTrue(e.setLayerClipping(clip,enabled:true));let original=e.document
        XCTAssertEqual(try DrawingLayeredPsdCodec.validatedSourceLayers(original).map{$0.id},[base,clip])
        XCTAssertTrue(e.reorderLayer(clip,index:0));let reordered=e.document;XCTAssertTrue(reordered.isValid);XCTAssertEqual(reordered.transparentPaper,false)
        XCTAssertThrowsError(try DrawingLayeredPsdCodec.validatedSourceLayers(reordered));XCTAssertEqual(reordered,e.document)
        XCTAssertTrue(e.undo());XCTAssertEqual(original,e.document);XCTAssertTrue(e.removeLayer(base));let removed=e.document
        XCTAssertTrue(removed.isValid);XCTAssertEqual(removed.transparentPaper,false);XCTAssertEqual(removed.activeLayer.clippingMask,true)
        XCTAssertThrowsError(try DrawingLayeredPsdCodec.validatedSourceLayers(removed));XCTAssertEqual(removed,e.document);XCTAssertTrue(e.undo());XCTAssertEqual(original,e.document)
    }
}
