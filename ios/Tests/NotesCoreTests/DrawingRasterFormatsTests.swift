import Foundation
import XCTest
@testable import NotesCore

final class DrawingRasterFormatsTests: XCTestCase {
    func testActualPsdRgbaRoundTripAndRejection() throws {
        let raster=DrawingRgbaRaster(width:2,height:1,rgba:Data([255,0,10,255,4,120,220,64]))
        let data=try DrawingPsdCodec.encode(raster)
        XCTAssertEqual(try DrawingPsdCodec.decode(data),raster)
        XCTAssertThrowsError(try DrawingPsdCodec.decode(Data(data.dropLast())))
        var depth=data;depth[23]=16
        XCTAssertThrowsError(try DrawingPsdCodec.decode(depth))
        var compression=data;compression[39]=2
        XCTAssertThrowsError(try DrawingPsdCodec.decode(compression))
        XCTAssertThrowsError(try DrawingPsdCodec.encode(DrawingRgbaRaster(width:4096,height:4097,rgba:Data())))
    }

    func testGenuineRgbRawAndPackBitsComposite() throws {
        func fixture(_ compression:Int)->Data{
            var data=Data([56,66,80,83,0,1,0,0,0,0,0,0,0,3,0,0,0,1,0,0,0,2,0,8,0,3])
            data.append(contentsOf:Array(repeating:UInt8(0),count:12))
            data.append(contentsOf:[0,UInt8(compression)])
            if compression==0{data.append(contentsOf:[0,255,5,10,70,70])}
            else{data.append(contentsOf:[0,3,0,3,0,2,1,0,255,1,5,10,255,70])}
            return data
        }
        let raster=DrawingRgbaRaster(width:2,height:1,rgba:Data([0,5,70,255,255,10,70,255]))
        XCTAssertEqual(try DrawingPsdCodec.decode(fixture(0)),raster)
        XCTAssertEqual(try DrawingPsdCodec.decode(fixture(1)),raster)
        XCTAssertThrowsError(try DrawingPsdCodec.decode(Data(fixture(1).dropLast())))
    }
}
