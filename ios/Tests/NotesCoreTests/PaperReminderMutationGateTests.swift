import Foundation
import XCTest
@testable import NotesCore

final class PaperReminderMutationGateTests:XCTestCase{
    @MainActor private func waitForRegistered(_ gate:PaperReminderMutationGate)async throws{
        // A bounded test wait observes the real continuation registration.
        // It does not release the gate or advance the actual store clock.
        let end=Date().addingTimeInterval(2)
        while gate.waitingCount != 1 && Date()<end{await Task.yield()}
        guard gate.waitingCount==1 else{throw TestFailure.waiterNotRegistered}
    }
    private enum TestFailure:Error{case waiterNotRegistered}
    @MainActor func testExplicitIntentWaitsOnlyForActualReconciliationThenWritesOneRecord()async throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=PaperReminderStore(url:dir.appendingPathComponent("reminders-v1.json"))
        let note=UUID(),due=Date().addingTimeInterval(600),gate=PaperReminderMutationGate()
        try await gate.acquire(.reconciliation)
        let action=Task{@MainActor in
            try await gate.acquire(.explicit,waitForReconciliation:true)
            defer{gate.release()}
            return try store.createSaved(noteID:note,dueAt:due,expected:nil,checkExpected:true).current
        }
        try await waitForRegistered(gate)
        XCTAssertEqual(gate.active,.reconciliation)
        XCTAssertTrue(try store.list().isEmpty)
        do{try await gate.acquire(.explicit,waitForReconciliation:true);XCTFail("A competing explicit change was queued")}
        catch let failure as PaperReminderMutationGate.Failure{XCTAssertEqual(failure,.busy)}
        XCTAssertEqual(gate.waitingCount,1)
        gate.release()
        let result=try await action.value
        XCTAssertEqual(result.noteID,note);XCTAssertEqual(result.dueAt,due)
        XCTAssertEqual(result.status,.pending) // no OS receipt inferred
        XCTAssertEqual(try store.list(),[result]);XCTAssertFalse(gate.busy)
        try await gate.acquire(.explicit)
        do{try await gate.acquire(.explicit,waitForReconciliation:true);XCTFail("Explicit mutation must remain exclusive")}
        catch let failure as PaperReminderMutationGate.Failure{XCTAssertEqual(failure,.busy)}
        XCTAssertEqual(gate.waitingCount,0);gate.release()
    }

    @MainActor func testCancellationAndBoundedTimeoutNeverAcquireOrChangeStore()async throws{
        let gate=PaperReminderMutationGate()
        try await gate.acquire(.reconciliation)
        let cancelled=Task{@MainActor in
            try await gate.acquire(.explicit,waitForReconciliation:true)
            defer{gate.release()}
            XCTFail("Cancelled intent acquired service ownership")
        }
        try await waitForRegistered(gate)
        cancelled.cancel()
        do{try await cancelled.value;XCTFail("Expected cancellation")}
        catch is CancellationError{}
        XCTAssertEqual(gate.active,.reconciliation);XCTAssertEqual(gate.waitingCount,0)
        // The real timeout does not clear the still-running reconciliation.
        do{try await gate.acquire(.explicit,waitForReconciliation:true,timeoutNanoseconds:20_000_000);XCTFail("Expected bounded timeout")}
        catch let failure as PaperReminderMutationGate.Failure{XCTAssertEqual(failure,.timedOut)}
        XCTAssertEqual(gate.active,.reconciliation);XCTAssertEqual(gate.waitingCount,0)
        gate.release();try await gate.acquire(.explicit);gate.release()
        XCTAssertFalse(gate.busy)
    }

    @MainActor func testExactCASAndActualFutureTimeStillCheckedAfterWaiting()async throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        var now=Date(timeIntervalSince1970:1_900_000_000)
        let url=dir.appendingPathComponent("reminders-v1.json"),gate=PaperReminderMutationGate()
        let store=PaperReminderStore(url:url,now:{now}),note=UUID(),due=now.addingTimeInterval(60)
        try await gate.acquire(.reconciliation)
        let stale=Task{@MainActor in
            try await gate.acquire(.explicit,waitForReconciliation:true)
            defer{gate.release()}
            return try store.createSaved(noteID:note,dueAt:due,expected:nil,checkExpected:true).current
        }
        try await waitForRegistered(gate)
        // A genuinely changed durable state, as reconciliation can reveal.
        let actual=try store.createSaved(noteID:note,dueAt:due.addingTimeInterval(1)).current
        let before=try Data(contentsOf:url)
        gate.release()
        do{_ = try await stale.value;XCTFail("Stale expected absence was accepted")}
        catch let error as PaperReminderError{XCTAssertEqual(error,.stale)}
        XCTAssertEqual(try store.list(),[actual]);XCTAssertEqual(try Data(contentsOf:url),before)
        try await gate.acquire(.reconciliation)
        let other=UUID()
        let expired=Task{@MainActor in
            try await gate.acquire(.explicit,waitForReconciliation:true)
            defer{gate.release()}
            return try store.createSaved(noteID:other,dueAt:due,expected:nil,checkExpected:true).current
        }
        try await waitForRegistered(gate);now=due.addingTimeInterval(2);gate.release()
        do{_ = try await expired.value;XCTFail("Past date accepted after wait")}
        catch let error as PaperReminderError{XCTAssertEqual(error,.invalidTime)}
        XCTAssertEqual(try store.list(),[actual]);XCTAssertEqual(try Data(contentsOf:url),before)
        XCTAssertFalse(gate.busy)
    }
}
