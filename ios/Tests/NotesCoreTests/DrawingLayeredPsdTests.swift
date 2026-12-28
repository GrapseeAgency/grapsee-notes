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
    private func independentGroupBytes(_ name:String="foreign-isolated-groups.psd")throws->Data{
        let repo=(0..<4).reduce(URL(fileURLWithPath:#filePath)){url,_ in url.deletingLastPathComponent()}
        return try Data(contentsOf:repo.appendingPathComponent("tools/psd-reference").appendingPathComponent(name))
    }
    func testOriginalLandscapeSizeSurvivesActualLayeredExportWithoutResampling()throws{
        let file=try independentGroupBytes("foreign-landscape.psd");var d=try DrawingLayeredPsdCodec.decode(file);let l=try XCTUnwrap(d.layers.first),r=try XCTUnwrap(l.raster)
        XCTAssertEqual(d.width,2560);XCTAssertEqual(d.height,1600);XCTAssertEqual(l.left,2470);XCTAssertEqual(l.top,1544);XCTAssertEqual(r.width,19);XCTAssertEqual(r.height,13);XCTAssertEqual(d.tree?.first?.folder?.id,812)
        let composed=try DrawingPsdCodec.decode(file);let i=4*(1546*d.width+2472);XCTAssertEqual(composed.rgba.subdata(in:i..<(i+4)),Data([81,141,109,255]))
        d.composite=composed;let out=try DrawingLayeredPsdCodec.encode(d),again=try DrawingLayeredPsdCodec.decode(out);XCTAssertEqual(d.tree,again.tree)
        XCTAssertEqual(r,again.layers.first?.raster);XCTAssertEqual(try DrawingPsdCodec.decode(out).rgba,composed.rgba)
        XCTAssertFalse(DrawingLayeredPsdCodec.validCanvas(4096,2048));XCTAssertFalse(DrawingLayeredPsdCodec.validCanvas(4097,1))
        if let path=ProcessInfo.processInfo.environment["GRAPSEE_PSD_LANDSCAPE_ROUNDTRIP"]{try out.write(to:URL(fileURLWithPath:path))}
    }
    func testIndependentZIPAndPredictionPreserveEveryLayerAndMergedPixel()throws{
        var data=[UInt8]();for y in 0..<64{for x in 0..<64{data.append(UInt8(truncatingIfNeeded:37*x+23*y+171));data.append(UInt8(truncatingIfNeeded:11*x+71*y+3));data.append(UInt8(truncatingIfNeeded:211*x+19*y+93));data.append(255)}}
        let expected=Data(data);for kind in 2...3{let file=try independentGroupBytes("foreign-zip-\(kind).psd")
            if kind==3{var bad=file;func u32(_ p:Int)->Int{Int(file[p])<<24 | Int(file[p+1])<<16 | Int(file[p+2])<<8 | Int(file[p+3])};var i=26;for _ in 0..<2{i+=4+u32(i)};i+=4;bad[i+4+u32(i)-1]=1;XCTAssertThrowsError(try DrawingLayeredPsdCodec.decode(bad))}
            let d=try DrawingLayeredPsdCodec.decode(file);XCTAssertEqual(d.layers.first?.name,"ZIP gradient")
            XCTAssertEqual(d.layers.first?.raster?.rgba,expected);XCTAssertEqual(try DrawingPsdCodec.decode(file).rgba,expected)
            XCTAssertThrowsError(try DrawingPsdCodec.decode(file+Data([0])));XCTAssertThrowsError(try DrawingPsdCodec.decode(Data(file.dropLast())))
        }
        let z:[UInt8]=[120,156,99,96,100,98,6,0,0,14,0,7]
        XCTAssertEqual(try DrawingPsdCodec.inflatePlane(z,width:2,rows:2,predicted:false),[0,1,2,3])
        for n in [0,3,5]{XCTAssertThrowsError(try DrawingPsdCodec.inflatePlane(z,width:1,rows:n,predicted:false))}
        XCTAssertThrowsError(try DrawingPsdCodec.inflatePlane(z+z,width:2,rows:2,predicted:false))
    }
    func testExternalPhotoshopGroupsKeepIsolatedPaintIdentityAndEditableHierarchy()throws{
        let bytes=try independentGroupBytes();var d=try DrawingLayeredPsdCodec.decode(bytes);let t=try XCTUnwrap(d.tree)
        XCTAssertEqual(d.layers.map{$0.name},["Paper","Ink under","Highlight","Ink over","Top"])
        let a=try XCTUnwrap(t[1].folder),b=try XCTUnwrap(t[1].children[1].folder)
        XCTAssertEqual(a,DrawingPsdGroup(id:310,name:"Ink",visible:true,locked:true,opacity:173,blendMode:"multiply",expanded:false))
        XCTAssertEqual(b,DrawingPsdGroup(id:311,name:"Line",visible:false,locked:false,opacity:140,blendMode:"screen"))
        XCTAssertEqual(t.compactMap{$0.folder?.id},[310,312,313]);XCTAssertTrue(t[2].children.isEmpty)
        XCTAssertEqual(t[1].children[0].layer,1);XCTAssertEqual(t[1].children[1].children[0].layer,2);XCTAssertEqual(t[1].children[2].layer,3)
        XCTAssertEqual(d.layers[1].left,4);XCTAssertEqual(d.layers[1].top,6);XCTAssertEqual(d.layers[1].raster?.rgba.prefix(4),Data([230,93,75,255]));XCTAssertEqual(d.layers[1].mask?.values.first,241)
        let plan=try DrawingLayeredPsdCodec.importFolders(d),f=plan.folders
        XCTAssertEqual(plan.parents,[nil,f[0].id,f[1].id,f[0].id,f[3].id]);XCTAssertEqual(f.map{$0.order},[1,2,4,4]);XCTAssertTrue(f[0].locked);XCTAssertFalse(f[1].visible)
        XCTAssertEqual(f[1].parentId,f[0].id);XCTAssertEqual(f[1].blendMode,"screen");XCTAssertEqual(f[0].opacity,173.0/255.0,accuracy:1e-10)
        let layers=d.layers.enumerated().map{(i,row) in var l=DrawingLayer(name:row.name);l.folderId=plan.parents[i];return l},frame=DrawingFrame(layers:layers,layerFolders:f)
        var source=DrawingDocument(width:64,height:64);source.frames=[frame];source.activeFrameId=frame.id;source.activeLayerId=layers[0].id
        XCTAssertTrue(AdvancedLayerTree.locked(layers[1],frame:frame));XCTAssertFalse(AdvancedLayerTree.visible(layers[2],frame:frame))
        XCTAssertEqual(try DrawingLayeredPsdCodec.sourceTree(source,DrawingLayeredPsdCodec.validatedSourceLayers(source),paper:0),t)
        XCTAssertEqual(f[0].collapsed,true);XCTAssertNil(f[1].collapsed)
        let reopened=try JSONDecoder().decode(DrawingDocument.self,from:JSONEncoder().encode(source));XCTAssertEqual(reopened,source)
        var editor=DrawingEngine(document:reopened);XCTAssertTrue(editor.setLayerFolderExpanded(f[0].id,expanded:true))
        XCTAssertNil(editor.document.activeFrame.layerFolders?[0].collapsed);XCTAssertTrue(editor.undo());XCTAssertEqual(editor.document,reopened)
        d.composite=try DrawingPsdCodec.decode(bytes);let encoded=try DrawingLayeredPsdCodec.encode(d);XCTAssertEqual(try DrawingLayeredPsdCodec.decode(encoded).tree,t)
        if let dest=ProcessInfo.processInfo.environment["GRAPSEE_PSD_GROUP_ROUNDTRIP"]{try encoded.write(to:URL(fileURLWithPath:dest))}
    }
    func testPositionedMaskKeepsAuthoredBoundsButNeverConcealsEditOrResize()throws{
        let e=DrawingPsdMaskExtent(canvasWidth:8,canvasHeight:8,left:2,top:3,width:3,height:2,outside:0)
        func bounds(_ m:DrawingPsdMask)->[Int]{[m.left,m.top,m.width,m.height,m.outside]}
        func expand(_ m:DrawingPsdMask)->[UInt8]{let p=Array(m.values);return (0..<64).map{i in
            let x=i%8-m.left,y=i/8-m.top;return x>=0 && y>=0 && x<m.width && y<m.height ? p[y*m.width+x]:UInt8(m.outside)}}
        var a=[UInt8](repeating:0,count:64);a[3*8+3]=214
        let same=try DrawingLayeredPsdCodec.positionedMask(8,8,a,e);XCTAssertEqual(bounds(same),[2,3,3,2,0]);XCTAssertEqual(expand(same),a)
        var layer=DrawingLayer(name:"Mask");layer.psdMaskExtent=e
        XCTAssertEqual(try JSONDecoder().decode(DrawingLayer.self,from:JSONEncoder().encode(layer)),layer)
        var edited=a;edited[6*8+7]=88;let changed=try DrawingLayeredPsdCodec.positionedMask(8,8,edited,e)
        XCTAssertEqual(bounds(changed),[3,3,5,4,0]);XCTAssertEqual(expand(changed),edited)
        let resized=DrawingPsdMaskExtent(canvasWidth:9,canvasHeight:8,left:2,top:3,width:3,height:2,outside:0)
        XCTAssertEqual(bounds(try DrawingLayeredPsdCodec.positionedMask(8,8,a,resized)),[3,3,1,1,0])
        var inverse=[UInt8](repeating:255,count:64);inverse[1]=40
        let compact=try DrawingLayeredPsdCodec.positionedMask(8,8,inverse,nil);XCTAssertEqual(bounds(compact),[1,0,1,1,255]);XCTAssertEqual(expand(compact),inverse)
        for v in [UInt8(0),255]{let uniform=[UInt8](repeating:v,count:64);XCTAssertEqual(expand(try DrawingLayeredPsdCodec.positionedMask(8,8,uniform,nil)),uniform)}
        XCTAssertFalse(DrawingPsdMaskExtent(canvasWidth:8,canvasHeight:8,left:Int.max,top:0,width:1,height:1,outside:255).valid)
    }
    func testTrueGroupsRejectCrossBoundaryClipsDuplicateIdsAndUnrepresentablePassThrough()throws{
        let bytes=try independentGroupBytes();var d=try DrawingLayeredPsdCodec.decode(bytes);d.composite=try DrawingPsdCodec.decode(bytes)
        var bad=d;bad.tree![2].folder=DrawingPsdGroup(id:310,name:"Ink");XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(bad))
        bad=d;bad.layers[1].clipping=true;XCTAssertThrowsError(try DrawingLayeredPsdCodec.encode(bad))
        bad=d;bad.tree![1].folder?.blendMode="pass";XCTAssertThrowsError(try DrawingLayeredPsdCodec.importFolders(bad))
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
