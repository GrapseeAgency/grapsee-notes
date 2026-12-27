import Foundation
import XCTest
@testable import NotesCore
final class AdvancedAnimationZipTests:XCTestCase{
    func testRealStoredZipCrcCentralDirectoryAndNoDuplicate()throws{
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".zip")
        defer{try? FileManager.default.removeItem(at:url)}
        let writer=try AdvancedAnimationZipWriter(url:url)
        let png=try XCTUnwrap(Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l6kAAAAASUVORK5CYII="))
        let manifest=Data(#"{"durationMs":125,"frames":[{"file":"frame-00001.png","durationMs":125}]}"#.utf8)
        try writer.append(name:"frame-00001.png",bytes:png)
        XCTAssertThrowsError(try writer.append(name:"frame-00001.png",bytes:png))
        XCTAssertThrowsError(try writer.append(name:"../escape",bytes:png))
        try writer.append(name:"timeline.json",bytes:manifest)
        try writer.finish()
        XCTAssertThrowsError(try writer.finish());XCTAssertThrowsError(try AdvancedAnimationZipWriter(url:url))
        let b=[UInt8](try Data(contentsOf:url))
        func u16(_ i:Int)->Int{Int(b[i])+Int(b[i+1])*256}
        func u32(_ i:Int)->Int{u16(i)+u16(i+2)*65536}
        XCTAssertEqual(u32(0),0x04034b50);XCTAssertEqual(u16(8),0)
        let size=u32(18),nameLen=u16(26),header=30+nameLen+u16(28)
        XCTAssertEqual(size,png.count);XCTAssertEqual(String(bytes:b[30..<30+nameLen],encoding:.utf8),"frame-00001.png")
        XCTAssertEqual(Data(b[header..<header+size]),png)
        let eocd=b.count-22;XCTAssertEqual(u32(eocd),0x06054b50);XCTAssertEqual(u16(eocd+10),2)
        let central=u32(eocd+16);XCTAssertEqual(u32(central),0x02014b50)
        XCTAssertEqual(u32(central+42),0);XCTAssertEqual(u32(central+16),u32(14))
        let next=central+46+u16(central+28)+u16(central+30)+u16(central+32)
        XCTAssertEqual(u32(next),0x02014b50);let secondLocal=u32(next+42)
        XCTAssertEqual(u32(secondLocal),0x04034b50);let secondStart=secondLocal+30+u16(secondLocal+26)+u16(secondLocal+28)
        XCTAssertEqual(Data(b[secondStart..<secondStart+u32(secondLocal+18)]),manifest)
    }
}
