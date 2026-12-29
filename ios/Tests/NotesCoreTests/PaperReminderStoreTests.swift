import XCTest
@testable import NotesCore

final class PaperReminderStoreTests:XCTestCase {
    private var dir:URL!
    private var now=Date(timeIntervalSince1970:1700000000)
    private var serial=0
    override func setUpWithError()throws{
        dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    }
    override func tearDownWithError()throws{try FileManager.default.removeItem(at:dir)}
    private func id(_ n:Int)->UUID{UUID(uuidString:String(format:"00000000-0000-4000-8000-%012d",n))!}
    private func store()->PaperReminderStore{PaperReminderStore(url:dir.appendingPathComponent("reminders-v1.json"),now:{self.now},newID:{self.serial+=1;return self.id(self.serial+1000)})}
    private var future:Date{now.addingTimeInterval(60)}
    func testStagedDraftIsNotScheduledAndSurvivesReopen()throws{
        let notebook=dir.appendingPathComponent("notes-v1.json"),draft=dir.appendingPathComponent("saved-editor-draft.json")
        let n=Data("unchanged notebook bytes".utf8),d=Data("unchanged draft bytes".utf8)
        try n.write(to:notebook);try d.write(to:draft)
        let staged=try store().stage(draftID:id(1),dueAt:future)
        XCTAssertEqual(staged.status,.staged);XCTAssertNil(staged.noteID)
        XCTAssertEqual(try store().staged(draftID:id(1)),staged)
        try store().cancelDraft(draftID:id(1));XCTAssertTrue(try store().list().isEmpty)
        XCTAssertEqual(try Data(contentsOf:notebook),n);XCTAssertEqual(try Data(contentsOf:draft),d)
    }
    func testPromotionIdempotentNeverInfersDelivery()throws{
        let s=store(),staged=try s.stage(draftID:id(1),dueAt:future)
        let first=try XCTUnwrap(s.promote(draftID:id(1),noteID:id(2))).current
        XCTAssertEqual(first.id,staged.id);XCTAssertEqual(first.noteID,id(2));XCTAssertEqual(first.status,.pending)
        XCTAssertNil(try s.staged(draftID:id(1)));XCTAssertEqual(try s.promote(draftID:id(1),noteID:id(2))?.current,first)
        XCTAssertEqual(try s.list().count,1)
        XCTAssertNil(try s.transition(id:first.id,generation:staged.generation,from:[.pending],to:.scheduled))
        let confirmed=try XCTUnwrap(s.transition(id:first.id,generation:first.generation,from:[.pending],to:.scheduled))
        now=now.addingTimeInterval(120);XCTAssertEqual(try store().list().first?.status,.scheduled)
        XCTAssertFalse(try s.acknowledge(id:first.id));XCTAssertEqual(confirmed.status,.scheduled)
        let delivered=try XCTUnwrap(s.transition(id:first.id,generation:first.generation,from:[.scheduled],to:.delivered))
        XCTAssertFalse(delivered.acknowledged);XCTAssertTrue(try s.acknowledge(id:delivered.id));XCTAssertTrue(try XCTUnwrap(store().list().first).acknowledged)
    }
    func testExplicitFailureAndRetryChangesGeneration()throws{
        let s=store(),row=try s.createSaved(noteID:id(8),dueAt:future).current
        let failed=try XCTUnwrap(s.transition(id:row.id,generation:row.generation,from:[.pending],to:.failed,failure:"Permission denied"))
        XCTAssertEqual(failed.failure,"Permission denied")
        let retry=try s.retry(id:row.id);XCTAssertEqual(retry.id,row.id);XCTAssertNotEqual(retry.generation,row.generation)
        XCTAssertNil(try s.transition(id:row.id,generation:row.generation,from:[.pending],to:.scheduled))
        XCTAssertEqual(try store().list().first?.status,.pending)
    }
    func testReplaceCancelDeleteRejectStaleCallback()throws{
        let s=store(),a=try s.createSaved(noteID:id(8),dueAt:future).current
        let scheduled=try XCTUnwrap(s.transition(id:a.id,generation:a.generation,from:[.pending],to:.scheduled))
        let b=try s.createSaved(noteID:id(8),dueAt:future.addingTimeInterval(1))
        XCTAssertEqual(b.replaced,[scheduled]);XCTAssertEqual(try s.list().first{$0.id==a.id}?.status,.canceled)
        XCTAssertNil(try s.transition(id:a.id,generation:a.generation,from:[.scheduled],to:.delivered))
        XCTAssertEqual(try s.cancelNote(noteID:id(8)),[b.current]);XCTAssertTrue(try s.cancelNote(noteID:id(8)).isEmpty)
        XCTAssertNil(try s.cancel(id:b.current.id));XCTAssertTrue(try store().list().allSatisfy{$0.status == .canceled})
    }
    func testPastDraftCommitExpiresWithoutScheduling()throws{
        let s=store();XCTAssertThrowsError(try s.stage(draftID:id(1),dueAt:now))
        let row=try s.stage(draftID:id(1),dueAt:future);now=now.addingTimeInterval(120)
        let expired=try XCTUnwrap(s.promote(draftID:id(1),noteID:id(2))).current
        XCTAssertEqual(expired.id,row.id);XCTAssertEqual(expired.status,.expired);XCTAssertNotNil(expired.failure)
        XCTAssertThrowsError(try s.retry(id:expired.id))
    }
    func testCorruptSidecarFailsClosed()throws{
        let s=store(),path=dir.appendingPathComponent("reminders-v1.json")
        let bad=Data("{\"version\":999,\"reminders\":[]}".utf8);try bad.write(to:path)
        XCTAssertThrowsError(try s.list());XCTAssertThrowsError(try s.stage(draftID:id(1),dueAt:future))
        XCTAssertEqual(try Data(contentsOf:path),bad)
    }
    func testPendingCannotFakeDelivered()throws{
        let s=store(),r=try s.createSaved(noteID:id(8),dueAt:future).current
        XCTAssertThrowsError(try s.transition(id:r.id,generation:r.generation,from:[.pending],to:.delivered))
        XCTAssertEqual(try s.list().first?.status,.pending)
    }
    func testDeferredPermissionCannotRetryNewerSameIdentity()throws{
        let s=store(),r=try s.createSaved(noteID:id(8),dueAt:future).current
        let denied=try XCTUnwrap(s.transition(id:r.id,generation:r.generation,from:[.pending],to:.failed,failure:"Permission denied"))
        let newer=try s.retry(id:denied.id,expectedGeneration:denied.generation)
        let latest=try XCTUnwrap(s.transition(id:newer.id,generation:newer.generation,from:[.pending],to:.failed,failure:"Another denied attempt"))
        XCTAssertThrowsError(try s.retry(id:denied.id,expectedGeneration:denied.generation))
        XCTAssertEqual(try s.list().first,latest)
        XCTAssertEqual(try s.retry(id:latest.id,expectedGeneration:latest.generation).status,.pending)
    }
    func testIdenticalDueAndExactDisplayedRecordAreAtomic()throws{
        let s=store(),stage=try s.stage(draftID:id(1),dueAt:future,expected:nil,checkExpected:true)
        XCTAssertEqual(try s.stage(draftID:id(1),dueAt:future,expected:stage,checkExpected:true),stage)
        let replacement=try s.stage(draftID:id(1),dueAt:future.addingTimeInterval(1),expected:stage,checkExpected:true)
        XCTAssertThrowsError(try s.stage(draftID:id(1),dueAt:future.addingTimeInterval(2),expected:stage,checkExpected:true))
        XCTAssertThrowsError(try s.stage(draftID:id(1),dueAt:future.addingTimeInterval(2),expected:nil,checkExpected:true))
        XCTAssertEqual(try s.staged(draftID:id(1)),replacement)
        let row=try s.createSaved(noteID:id(2),dueAt:future,expected:nil,checkExpected:true).current
        let scheduled=try XCTUnwrap(s.transition(id:row.id,generation:row.generation,from:[.pending],to:.scheduled))
        XCTAssertEqual(try s.createSaved(noteID:id(2),dueAt:future,expected:scheduled,checkExpected:true),PaperReminderPromotion(current:scheduled,replaced:[]))
        XCTAssertThrowsError(try s.createSaved(noteID:id(2),dueAt:future.addingTimeInterval(1),expected:row,checkExpected:true))
        XCTAssertThrowsError(try s.createSaved(noteID:id(2),dueAt:future.addingTimeInterval(1),expected:nil,checkExpected:true))
        XCTAssertEqual(try s.list().first{$0.noteID==id(2)},scheduled)
    }
}
