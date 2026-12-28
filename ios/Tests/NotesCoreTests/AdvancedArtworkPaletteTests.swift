import XCTest
@testable import NotesCore
final class AdvancedArtworkPaletteTests:XCTestCase{
    func testActualSolidCoverageAndTransparencyPreserved()throws{
        let values=(0..<64).map{i -> UInt32 in if i<32{return 0xffcc3322};if i<52{return 0xff2244cc};if i<60{return 0x8011aa44};return 0x00ff00ff}
        XCTAssertEqual(try AdvancedArtworkPalette.extract(values,width:8,height:8,count:5),["#CC3322","#2244CC","#11AA44"])
        XCTAssertEqual(try AdvancedArtworkPalette.extract([UInt32](repeating:0xff2244cc,count:10),width:10,height:1,count:12),["#2244CC"])
        XCTAssertTrue(try AdvancedArtworkPalette.extract([UInt32](repeating:0x00ff00ff,count:64),width:8,height:8).isEmpty)
    }
    func testDeterministicBoundedClusteringReturnsOnlyActualSourceColours()throws{
        let pixels=(0..<(256*256)).map{i->UInt32 in let x=UInt32(i%256),y=UInt32(i/256);return 0xff000000 | (x<<16) | (y<<8) | ((x*3+y*5)%256)}
        let picked=try AdvancedArtworkPalette.extract(pixels,width:256,height:256,count:8)
        XCTAssertEqual(picked.count,8);XCTAssertEqual(picked,try AdvancedArtworkPalette.extract(pixels,width:256,height:256,count:8))
        let source=Set(pixels.map{String(format:"#%06X",$0&0xffffff)});XCTAssertTrue(picked.allSatisfy{source.contains($0)})
        XCTAssertThrowsError(try AdvancedArtworkPalette.extract([0],width:513,height:1))
    }
}
