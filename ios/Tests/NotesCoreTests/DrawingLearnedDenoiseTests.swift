import XCTest
@testable import NotesCore
final class DrawingLearnedDenoiseTests:XCTestCase{
    private func fixture()->([Int],[UInt32]){
        var state:UInt32=12345;var clean=[Int](),noisy=[UInt32]()
        for y in 0..<64{for x in 0..<64{
            let c=(20...22).contains(y)&&(8...56).contains(x) ? 235:(x<32 ? 50:185)+y/8
            state=state &* 1664525 &+ 1013904223
            let n=UInt32(max(0,min(255,c+Int((state>>16)%33)-16)))
            clean.append(c);noisy.append(0xff000000|(n<<16)|(n<<8)|n)
        }}
        return(clean,noisy)
    }
    func testLearnedOutputExactFixedPointParityAndUsefulDenoising(){
        let (clean,input)=fixture();var pixels=input
        func sse(_ values:[UInt32])->Int{values.indices.reduce(0){a,i in let d=Int(values[i]&255)-clean[i];return a+d*d}}
        XCTAssertTrue(DrawingLearnedDenoise.apply(pixels:&pixels,width:64,height:64,amount:1))
        var checksum:UInt32=2166136261
        for p in pixels{checksum=(checksum^p) &* 16777619}
        XCTAssertEqual(sse(input),363772);XCTAssertEqual(sse(pixels),79692);XCTAssertEqual(checksum,0x2dc07515)
        XCTAssertLessThan(sse(pixels),sse(input)/2)
    }
    func testAlphaBoundaryNoResizeAndZeroStrengthNoOp(){
        let (_,original)=fixture();var copy=original
        XCTAssertFalse(DrawingLearnedDenoise.apply(pixels:&copy,width:64,height:64,amount:0));XCTAssertEqual(copy,original)
        XCTAssertFalse(DrawingLearnedDenoise.apply(pixels:&copy,width:3000,height:1800,amount:1));XCTAssertEqual(copy,original)
        XCTAssertFalse(DrawingLearnedDenoise.apply(pixels:&copy,width:64,height:64,amount:.nan))
        copy[0]=0x00112233;copy[1]=0x40555555;copy[64]=0xff112233
        let alpha=copy.map{$0>>24},boundary=copy[64]
        XCTAssertTrue(DrawingLearnedDenoise.apply(pixels:&copy,width:64,height:64,amount:0.7))
        XCTAssertEqual(alpha,copy.map{$0>>24});XCTAssertEqual(copy[0],0x00112233);XCTAssertEqual(copy[64],boundary)
    }
}
