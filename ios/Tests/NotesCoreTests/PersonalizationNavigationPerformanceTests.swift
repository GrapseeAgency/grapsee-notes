import Foundation
import XCTest
@testable import NotesCore

final class PersonalizationNavigationPerformanceTests:XCTestCase {
    func testBoundedRecentHomeUsesExactlyTheExistingActiveTimestampAndUUIDOrder() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let url=directory.appendingPathComponent("book.json")
        // Actual decoder/storage entry, deterministically varied timestamps,
        // ties and archived records; no layout or device result is mocked.
        let notes=(0..<10000).map { i in
            Note(id:UUID(uuidString:String(format:"00000000-0000-0000-0000-%012X",i))!,title:"Note \(i)",body:"Actual note text",
                 updatedAt:Date(timeIntervalSince1970:Double(i%203)),archived:i%7==0)
        }.reversed()
        struct Fixture:Codable {let version:Int;let notes:[Note]}
        try JSONEncoder().encode(Fixture(version:1,notes:Array(notes))).write(to:url,options:.atomic)
        var book=NotesBook(store:FileNotesStore(url:url));try book.reload()
        let full=Array(book.visible("").prefix(8))
        XCTAssertEqual(book.recentHomeNotes(),full);XCTAssertEqual(full.count,8)
        XCTAssertFalse(full.contains{$0.archived})
        var oldTimes:[Double]=[],boundedTimes:[Double]=[]
        for _ in 0..<7 {
            var start=DispatchTime.now().uptimeNanoseconds
            let reference=Array(book.visible("").prefix(8))
            oldTimes.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1_000_000)
            start=DispatchTime.now().uptimeNanoseconds
            let result=book.recentHomeNotes()
            boundedTimes.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1_000_000)
            XCTAssertEqual(result,reference)
        }
        print("Host synthetic 10k Home full-sort median=\(oldTimes.sorted()[3]) ms, bounded median=\(boundedTimes.sorted()[3]) ms; not device UI timing")
    }
}
