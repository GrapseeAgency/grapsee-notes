import Foundation
import XCTest
@testable import NotesCore

final class AdvancedStickerFilesTests:XCTestCase {
    func testShelfSurvivesReopenWithUntrustedNamesQuotaAndDeletes() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=AdvancedStickerFiles(directory:dir,maxEntries:2,budget:8)
        let first=try await store.put(name:"../glass",bytes:Data([1,2,3]))
        let second=try await store.put(name:"桜",bytes:Data([4,5,6]))
        let reopen=AdvancedStickerFiles(directory:dir,maxEntries:2,budget:8)
        let list=try await reopen.list();XCTAssertEqual(Set(list.map(\.id)),[first.id,second.id])
        let roundtrip=try await reopen.bytes(id:first.id);XCTAssertEqual(roundtrip,Data([1,2,3]))
        do {_ = try await store.put(name:"third",bytes:Data([7]));XCTFail("Maximum entry count")} catch AdvancedStickerFiles.Failure.full {}
        try await reopen.remove(id:first.id)
        do {_ = try await store.put(name:"oversize",bytes:Data(repeating:0,count:6));XCTFail("Total byte quota")} catch AdvancedStickerFiles.Failure.full {}
        let disk=try FileManager.default.contentsOfDirectory(atPath:dir.path);XCTAssertEqual(disk,[second.id.uuidString.lowercased()+".sticker"])
        do {_ = try await reopen.bytes(id:first.id);XCTFail("Deleted sticker still readable")} catch {}
        do {_ = try await store.put(name:" ",bytes:Data([1]));XCTFail("Empty name")}catch AdvancedStickerFiles.Failure.name{}
    }
    func testProviderReadLimitChecksActualBytes()throws {
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:path)}
        for n in [0,AdvancedStickerFiles.maximumBytes,AdvancedStickerFiles.maximumBytes+1] {
            try Data(repeating:70,count:n).write(to:path)
            let file=try FileHandle(forReadingFrom:path);defer{try? file.close()}
            if n==AdvancedStickerFiles.maximumBytes {XCTAssertEqual(try AdvancedStickerFiles.readBounded(file).count,n)}
            else {XCTAssertThrowsError(try AdvancedStickerFiles.readBounded(file))}
        }
    }
}
