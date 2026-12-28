import XCTest
@testable import NotesCore
final class SeededSubjectSelectionTests:XCTestCase{
    private func tap(_ x:Int,_ y:Int,_ w:Int,_ h:Int)->DrawingPoint{.init(x:Double(x)/Double(w-1),y:Double(y)/Double(h-1))}
    private func rgb(_ v:Int)->UInt32{0xff000000 | (UInt32(v)<<16) | (UInt32(v)<<8) | UInt32(v)}
    private let squareMask="iVBORw0KGgoAAAANSUhEUgAAAEAAAABAAQMAAACQp+OdAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAAUSURBVHjaY2AYdOD//8HFGAV4AAD3tB/hlvR3HgAAAABJRU5ErkJggg=="
    func testClickedForegroundOnlyDespiteTexturedMulticolourBackdrop()throws{
        let w=80,h=64
        func first(_ x:Int,_ y:Int)->Bool{(12...31).contains(x)&&(14...35).contains(y)}
        func other(_ x:Int,_ y:Int)->Bool{(46...64).contains(x)&&(22...41).contains(y)}
        var source=[UInt32](repeating:0,count:w*h)
        for i in source.indices{let x=i%w,y=i/w,noise=(x*17+y*11)%7-3;let v=(first(x,y)||other(x,y) ? 126:(x<40 ? 45:202))+noise
            source[i]=0xff000000 | UInt32(v)<<16 | UInt32(v-5)<<8 | UInt32(v+4)
        }
        let untouched=source
        let a=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(24,24,w,h),tolerance:24)
        let b=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(52,30,w,h),tolerance:24)
        for i in source.indices{XCTAssertEqual(a.pixels[i],first(i%w,i/w) ? 0xffffffff:0);XCTAssertEqual(b.pixels[i],other(i%w,i/w) ? 0xffffffff:0)}
        XCTAssertEqual(a.pixels.filter{local in local != 0}.count,440);XCTAssertEqual(b.pixels.filter{local in local != 0}.count,380);XCTAssertEqual(untouched,source)
    }
    func testFaintButCoherentBoundaryAndAmbiguousNoiseAreDifferent()throws{
        let w=80,h=64
        func inside(_ x:Int,_ y:Int)->Bool{(12...31).contains(x)&&(14...35).contains(y)}
        func distract(_ x:Int,_ y:Int)->Bool{(46...64).contains(x)&&(22...41).contains(y)}
        let source=(0..<w*h).map{i in let x=i%w,y=i/w;return rgb(120+(inside(x,y)||distract(x,y) ? 5:0)+(x*13+y*7)%3-1)}
        let a=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(24,24,w,h),tolerance:24)
        XCTAssertEqual(a.pixels.filter{local in local != 0}.count,440);for i in source.indices{XCTAssertEqual(a.pixels[i] != 0,inside(i%w,i/w))}
        let noise=(0..<w*h).map{i in rgb(120+(i%w*13+i/w*7)%3-1)}
        XCTAssertThrowsError(try AdvancedSelection.foreground(source:noise,width:w,height:h,point:tap(24,24,w,h),tolerance:64)){ error in XCTAssertTrue(error.localizedDescription.contains("No reliable edge"))}
        XCTAssertThrowsError(try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(0,8,w,h),tolerance:24))
        XCTAssertThrowsError(try AdvancedSelection.foreground(source:[0],width:4096,height:4096,point:tap(24,24,w,h),tolerance:24))
    }
    func testOriginalSizeTransparentAlphaIslandWithoutWeakBridgeLeak()throws{
        let w=2560,h=1600,i=1500*w+2450
        var source=[UInt32](repeating:0,count:w*h)
        source[i]=0x80bb3322;source[i+1]=0x20bb3322;source[i+2]=0x08bb3322;source[i+3]=0x08bb3322;source[i+4]=0xffbb3322;source[i+5]=0xffbb3322
        let a=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(2450,1500,w,h),tolerance:24)
        XCTAssertEqual(a.width,w);XCTAssertEqual(a.height,h);XCTAssertEqual(a.pixels.filter{local in local != 0}.count,3)
        XCTAssertEqual(a.pixels[i],0x80ffffff);XCTAssertEqual(a.pixels[i+1],0x20ffffff);XCTAssertEqual(a.pixels[i+2],0x08ffffff);XCTAssertEqual(a.pixels[i+3],0);XCTAssertEqual(a.pixels[i+4],0)
        let b=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(2454,1500,w,h),tolerance:24)
        XCTAssertEqual(b.pixels[i],0);XCTAssertEqual(b.pixels[i+3],0x08ffffff);XCTAssertEqual(b.pixels[i+4],0xffffffff)
        XCTAssertNil(AdvancedSelection.pixels(source:source,width:w,height:h,settings:.init(mode:"subject"),points:[tap(2000,1000,w,h)]))
    }
    func testRejectedForegroundLeavesDocumentAndActualMaskIsOneUndo()throws{
        let w=64,h=64;var e=DrawingEngine(document:.init(width:w,height:h));let before=e.document
        XCTAssertTrue(e.setAdvancedSelection(mode:"subject"))
        let flat=[UInt32](repeating:rgb(150),count:w*h)
        XCTAssertNil(AdvancedSelection.pixels(source:flat,width:w,height:h,settings:e.advancedSelectionSettings,points:[tap(20,20,w,h)]))
        XCTAssertEqual(before,e.document);XCTAssertNil(e.rasterSelection);XCTAssertFalse(e.canUndo)
        let source=(0..<w*h).map{i in rgb((16...31).contains(i%w)&&(16...31).contains(i/w) ? 90:150)}
        let picked=try AdvancedSelection.foreground(source:source,width:w,height:h,point:tap(20,20,w,h),tolerance:24);XCTAssertEqual(picked.pixels.filter{local in local != 0}.count,256)
        XCTAssertTrue(e.applyAdvancedSelection(picked));XCTAssertEqual(before,e.document);XCTAssertTrue(e.setLayerMaskFromAdvancedSelection(squareMask));XCTAssertEqual(e.document.activeLayer.rasterMaskBase64,squareMask)
        XCTAssertTrue(e.undo());XCTAssertEqual(before,e.document);XCTAssertTrue(e.redo());XCTAssertEqual(e.document.activeLayer.rasterMaskBase64,squareMask)
    }

    func testPlacedOpaquePhotoUsesOwnBoundaryWithoutSelectingItsWholePlate()throws{
        let w=128,h=96
        func subject(_ x:Int,_ y:Int)->Bool{(41...60).contains(x)&&(25...42).contains(y)}
        func other(_ x:Int,_ y:Int)->Bool{(76...91).contains(x)&&(35...49).contains(y)}
        var photo=[UInt32](repeating:0,count:w*h)
        for y in 14...81 {for x in 26...103 {photo[y*w+x]=rgb(subject(x,y)||other(x,y) ? 175:53)}}
        let region=try AdvancedSelection.foreground(source:photo,width:w,height:h,point:tap(48,30,w,h),tolerance:24)
        let expected:[UInt32]=(0..<w*h).map{i in subject(i%w,i/w) ? 0xffffffff:0}
        XCTAssertEqual(region.pixels,expected)
        XCTAssertNil(AdvancedSelection.pixels(source:photo,width:w,height:h,settings:.init(mode:"subject"),points:[tap(30,20,w,h)]))
        let solid=photo.map{p in p != 0 ? rgb(70):0}
        let shape=try AdvancedSelection.foreground(source:solid,width:w,height:h,point:tap(48,30,w,h),tolerance:24)
        XCTAssertEqual(shape.pixels,solid.map{p in p != 0 ? 0xffffffff:0})
    }
}
