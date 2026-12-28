import XCTest
@testable import NotesCore

final class AdvancedExportPlanTests:XCTestCase{
    private func make(_ format:String,_ w:Int,_ h:Int,timeline:Bool=false,samples:Int?=nil,preserve:Bool=true)throws->AdvancedExportPlan{
        try AdvancedExportPlan.make(format:format,sourceWidth:2560,sourceHeight:1600,requestedWidth:w,requestedHeight:h,preserveLayers:preserve,legacyFrameCount:2,timelineSampleCount:samples,hasTimeline:timeline,layerCount:2)
    }
    func testOriginalLargePngAndProjectAndPsdPreflight()throws{
        for f in ["png","gdraw"]{let plan=try make(f,2560,1600);XCTAssertEqual(plan.encodedWidth,2560);XCTAssertEqual(plan.encodedHeight,1600)}
        XCTAssertEqual(try make("psd",2560,1600).encodedWidth,2560)
        XCTAssertThrowsError(try make("psd",4096,2048,preserve:false))
        XCTAssertThrowsError(try make("psd",2048,1280))
        XCTAssertEqual(try make("psd",2048,1280,preserve:false).width,2048)
        XCTAssertThrowsError(try make("gdraw",2048,1280))
    }
    func testAnimationSizeIsExplicitWithRealPixelBudgets()throws{
        XCTAssertThrowsError(try make("gif",2560,1600,timeline:true,samples:1))
        XCTAssertThrowsError(try make("gif",2048,1280,timeline:true,samples:120))
        XCTAssertThrowsError(try make("mp4",1280,720,timeline:true,samples:24))
        let gif=try make("gif",640,400,timeline:true,samples:40)
        XCTAssertEqual(gif.encodedWidth,640);XCTAssertEqual(gif.encodedHeight,400);XCTAssertEqual(gif.frames,40)
        let mp4=try make("mp4",641,401,timeline:true,samples:24)
        XCTAssertEqual(mp4.encodedWidth,642);XCTAssertEqual(mp4.encodedHeight,402)
        XCTAssertThrowsError(try make("png-sequence",640,400))
        XCTAssertThrowsError(try make("webm",640,400,timeline:true,samples:1))
        let available=try AdvancedExportPlan.make(format:"webm",sourceWidth:2560,sourceHeight:1600,requestedWidth:641,requestedHeight:401,preserveLayers:true,legacyFrameCount:2,timelineSampleCount:24,hasTimeline:true,layerCount:2,webmAvailable:true)
        XCTAssertEqual(available.encodedWidth,642);XCTAssertEqual(available.encodedHeight,402)
    }
    func testReferenceDimensionsAndExactEditableProjectRoundTrip()throws{
        let original=DrawingDocument(width:2560,height:1600)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(original)),original)
        let gif=try make("gif",1024,640,timeline:true,samples:2)
        XCTAssertEqual(gif.encodedWidth,1024);XCTAssertEqual(gif.encodedHeight,640);XCTAssertEqual(gif.frames,2)
        XCTAssertThrowsError(try make("gif",2560,1600,timeline:true,samples:2))
    }
}
