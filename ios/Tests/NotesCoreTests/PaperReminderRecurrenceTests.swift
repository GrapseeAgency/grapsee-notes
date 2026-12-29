import Foundation
import XCTest
@testable import NotesCore

final class PaperReminderRecurrenceTests:XCTestCase {
    private func date(_ value:String)->Date{
        ISO8601DateFormatter().date(from:value)!
    }
    func testCapturedDailyWeeklyDSTGapOverlapAndElapsedOffset()throws{
        let zone="America/New_York",anchor=date("2026-03-07T07:30:00Z")
        let plan=PaperReminderPlan(dueAt:anchor,repeatMode:.daily,alertMinutes:15,zoneID:zone)
        let first=try XCTUnwrap(plan.next(after:anchor.addingTimeInterval(-3600)))
        XCTAssertEqual(first.dueAt,anchor);XCTAssertEqual(first.triggerAt,anchor.addingTimeInterval(-900))
        let gap=try XCTUnwrap(plan.next(after:first.triggerAt))
        XCTAssertEqual(gap.dueAt,date("2026-03-08T07:30:00Z"));XCTAssertEqual(gap.triggerAt,gap.dueAt.addingTimeInterval(-900))
        XCTAssertEqual(plan.next(after:gap.triggerAt)?.dueAt,date("2026-03-09T06:30:00Z"))
        let weekly=PaperReminderPlan(dueAt:date("2026-10-25T05:30:00Z"),repeatMode:.weekly,alertMinutes:60,zoneID:zone)
        let overlap=try XCTUnwrap(weekly.next(after:weekly.dueAt))
        XCTAssertEqual(overlap.dueAt,date("2026-11-01T05:30:00Z"))
        XCTAssertEqual(overlap.triggerAt,overlap.dueAt.addingTimeInterval(-3600))
        XCTAssertEqual(weekly.next(after:overlap.triggerAt)?.dueAt,date("2026-11-08T06:30:00Z"))
        XCTAssertFalse(PaperReminderPlan(dueAt:anchor,repeatMode:.daily,alertMinutes:9,zoneID:zone).valid)
    }
    func testRecurringAnchorExactCASAndMissedNeverDelivered()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("reminders-v1.json")
        var now=date("2027-01-01T00:00:00Z")
        let store=PaperReminderStore(url:url,now:{now})
        let draft=UUID(),note=UUID(),due=now.addingTimeInterval(3600)
        let staged=try store.stage(draftID:draft,dueAt:due,repeatMode:.daily,alertMinutes:15,zoneID:"Asia/Dhaka")
        XCTAssertFalse(staged.hasUnread);XCTAssertEqual(staged.triggerAt,due.addingTimeInterval(-900))
        let pending=try XCTUnwrap(store.promote(draftID:draft,noteID:note)).current
        let scheduled=try XCTUnwrap(store.transition(id:pending.id,generation:pending.generation,from:[.pending],to:.scheduled))
        now=due.addingTimeInterval(48*3600)
        XCTAssertEqual(try store.createSaved(noteID:note,dueAt:due,expected:scheduled,checkExpected:true,repeatMode:.daily,alertMinutes:15,zoneID:"Asia/Dhaka").current,scheduled)
        XCTAssertThrowsError(try store.createSaved(noteID:note,dueAt:due,expected:staged,checkExpected:true,repeatMode:.daily,alertMinutes:15,zoneID:"Asia/Dhaka"))
        let next=try XCTUnwrap(store.advance(id:pending.id,generation:pending.generation,after:now))
        XCTAssertEqual(next.dueAt,due);XCTAssertGreaterThan(next.triggerAt,now)
        XCTAssertNotEqual(next.generation,scheduled.generation);XCTAssertFalse(next.hasUnread);XCTAssertNil(next.lastDeliveredAt)
        XCTAssertNil(try store.delivered(id:scheduled.id,generation:scheduled.generation,observedAt:now))
        XCTAssertEqual(try store.list(),[next])
    }
    func testActualObservedQueueDeliveryAndSnoozeSeparateIdentity()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        var now=date("2027-01-01T00:00:00Z")
        let store=PaperReminderStore(url:dir.appendingPathComponent("reminders-v1.json"),now:{now})
        let row=try store.createSaved(noteID:UUID(),dueAt:now.addingTimeInterval(3600),repeatMode:.weekly,alertMinutes:5,zoneID:"Asia/Dhaka").current
        let scheduled=try XCTUnwrap(store.confirmRecurrence(id:row.id,generation:row.generation,count:2,through:row.dueAt.addingTimeInterval(7*86400)))
        XCTAssertEqual(scheduled.confirmedOccurrenceCount,2);XCTAssertFalse(scheduled.hasUnread)
        now=scheduled.triggerAt
        let delivered=try XCTUnwrap(store.delivered(id:row.id,generation:row.generation,observedAt:now,keepGeneration:true,occurrenceTrigger:scheduled.triggerAt))
        XCTAssertTrue(delivered.hasUnread);XCTAssertEqual(delivered.lastDeliveredAt,now)
        XCTAssertEqual(delivered.generation,row.generation)
        XCTAssertFalse(try store.acknowledge(id:row.id,expectedGeneration:row.generation,expectedDeliveredAt:now.addingTimeInterval(-1)))
        XCTAssertTrue(try store.acknowledge(id:row.id,expectedGeneration:row.generation,expectedDeliveredAt:now))
        let displayed=try XCTUnwrap(store.list().first)
        let until=now.addingTimeInterval(600)
        let snooze=try store.snooze(id:row.id,expectedGeneration:row.generation,until:until,expected:displayed,checkExpected:true)
        XCTAssertEqual(snooze.nextDueAt,displayed.nextDueAt);XCTAssertEqual(snooze.generation,displayed.generation)
        XCTAssertThrowsError(try store.snooze(id:row.id,expectedGeneration:row.generation,until:until.addingTimeInterval(1),expected:displayed,checkExpected:true))
        let token=try XCTUnwrap(snooze.snoozeGeneration)
        let accepted=try XCTUnwrap(store.settleSnooze(id:row.id,generation:token,accepted:true))
        now=until
        let receipt=try XCTUnwrap(store.delivered(id:row.id,generation:token,observedAt:now,keepGeneration:true))
        XCTAssertTrue(receipt.hasUnread);XCTAssertEqual(receipt.lastDeliveredGeneration,token)
        XCTAssertEqual(receipt.nextDueAt,accepted.nextDueAt);XCTAssertNil(receipt.snoozedUntil)
        XCTAssertEqual(try store.list(),[receipt])
        _=try store.cancel(id:row.id)
        XCTAssertNil(try store.delivered(id:row.id,generation:row.generation,observedAt:now.addingTimeInterval(8*86400)))
        XCTAssertFalse(try store.list()[0].hasUnread)
    }
    func testExplicitCancelRejectsNewerDraftAndSameSeriesRecord()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let now=date("2027-01-01T00:00:00Z"),store=PaperReminderStore(url:dir.appendingPathComponent("reminders-v1.json"),now:{now})
        let draft=UUID()
        let old=try store.stage(draftID:draft,dueAt:now.addingTimeInterval(3600))
        let newer=try store.stage(draftID:draft,dueAt:now.addingTimeInterval(7200),expected:old,checkExpected:true)
        XCTAssertThrowsError(try store.cancelDraft(draftID:draft,expected:old,checkExpected:true))
        XCTAssertEqual(try store.staged(draftID:draft),newer)
        try store.cancelDraft(draftID:draft,expected:newer,checkExpected:true);XCTAssertNil(try store.staged(draftID:draft))
        let row=try store.createSaved(noteID:UUID(),dueAt:now.addingTimeInterval(3600),repeatMode:.daily,zoneID:"UTC").current
        let updated=try XCTUnwrap(store.transition(id:row.id,generation:row.generation,from:[.pending],to:.scheduled))
        XCTAssertThrowsError(try store.cancel(id:row.id,expected:row,checkExpected:true))
        XCTAssertEqual(try store.list(),[updated])
        XCTAssertEqual(try store.cancel(id:row.id,expected:updated,checkExpected:true),updated)
    }
    func testV1UntouchedAndV2ProtectedAgainstOldOrFutureVersion()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("reminders-v1.json"),now=date("2027-01-01T00:00:00Z")
        let store=PaperReminderStore(url:url,now:{now})
        let old=try store.createSaved(noteID:UUID(),dueAt:now.addingTimeInterval(60)).current
        let bytes=try Data(contentsOf:url)
        XCTAssertEqual(try store.list(),[old]);XCTAssertEqual(try Data(contentsOf:url),bytes)
        XCTAssertEqual((try JSONSerialization.jsonObject(with:bytes) as? [String:Any])?["version"] as? Int,1)
        let event=try store.createSaved(noteID:UUID(),dueAt:now.addingTimeInterval(3600),repeatMode:.once,alertMinutes:5,zoneID:"UTC").current
        XCTAssertEqual(event.triggerAt,now.addingTimeInterval(3300))
        let actual=try Data(contentsOf:url)
        var document=try XCTUnwrap(JSONSerialization.jsonObject(with:actual) as? [String:Any])
        XCTAssertEqual(document["version"] as? Int,2)
        for invalidVersion in [1,3]{
            document["version"]=invalidVersion
            let invalid=try JSONSerialization.data(withJSONObject:document)
            try invalid.write(to:url,options:.atomic)
            XCTAssertThrowsError(try store.list());XCTAssertEqual(try Data(contentsOf:url),invalid)
        }
        try actual.write(to:url,options:.atomic);XCTAssertEqual(try store.list().count,2)
    }
}
