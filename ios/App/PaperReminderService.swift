import Foundation
import UserNotifications

private enum PaperReminderNativeError:LocalizedError {
    case busy,missingNote,ambiguousDraft,removalUnconfirmed
    var errorDescription:String? {
        switch self {
        case .busy:return "Another reminder change is being saved. Try again."
        case .missingNote:return "The note is not saved. No reminder was scheduled."
        case .ambiguousDraft:return "The saved note identity did not match this staged reminder. No reminder was scheduled."
        case .removalUnconfirmed:return "The reminder was canceled locally, but iPhone has not confirmed removing its request. Open Reminders to retry cleanup."
        }
    }
}

/// Native one-shot local reminders, separate from the notes file. Every OS
/// notification includes generic content only, never authored note text.
/// No background extension, network access, system calendar, or permission
/// prompt occurs on construction or reconciliation.
@MainActor
final class PaperReminderService:NSObject,UNUserNotificationCenterDelegate {
    static let responseAvailable=Notification.Name("GrapseePaperReminderResponseAvailable")
    static let remindersChanged=Notification.Name("GrapseePaperRemindersChanged")
    private static var instances:[URL:PaperReminderService]=[:]
    private let notebookURL:URL
    private let store:PaperReminderStore
    private let center:UNUserNotificationCenter
    private let prefix:String
    private let mutationGate=PaperReminderMutationGate()
    private var busy:Bool{mutationGate.busy}
    private var opened:[UUID]=[]
    private struct OpenReceipt {let id:UUID;let generation:UUID;let deliveredAt:Date?}
    private var openedReceipts:[UUID:OpenReceipt]=[:]
    private init(notebookURL:URL){
        self.notebookURL=notebookURL
        self.store=PaperReminderStore(url:notebookURL.deletingLastPathComponent().appendingPathComponent("reminders-v1.json"))
        self.center=UNUserNotificationCenter.current()
        // Actual production and explicit DEBUG fixture each have their own
        // app-private notebook directory. Never put the full filesystem path
        // or note metadata into the OS identifier.
        let namespace=notebookURL.deletingLastPathComponent().lastPathComponent
        self.prefix="grapsee.paper.reminder."+namespace+"."
        super.init();center.delegate=self
    }
    static func forNotebook(_ url:URL)->PaperReminderService {
        let key=url.standardizedFileURL
        if let service=instances[key]{service.center.delegate=service;return service}
        let service=PaperReminderService(notebookURL:key);instances[key]=service;return service
    }
    /// Register iOS's delegate at app launch, before a user tapping a real
    /// notification can be routed. It does not read or create a notebook,
    /// prompt for permission, schedule work or post a notification.
    static func bootstrap(){
        guard let dir=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else{return}
        var folder="GrapseeNotes"
        #if DEBUG
        if PaperDrawingNativeFixture.requested{folder="GrapseePaperDrawingNative"}
        else if PaperBatchDFixture.requested{folder="GrapseePaperBatchD"}
        else if PaperBatchCFixture.requested{folder="GrapseePaperBatchC"}
        else if PaperBatchBFixture.requested{folder=PaperBatchBFixture.creation ? "GrapseePaperBatchBCreate" : "GrapseePaperBatchB"}
        else if PaperBatchAFixture.requested{folder="GrapseePaperBatchA"}
        else if PaperPhase1Fixture.requested{folder="GrapseePaperPhase1"}
        #endif
        _=forNotebook(dir.appendingPathComponent(folder,isDirectory:true).appendingPathComponent("notes-v1.json"))
    }
    private func notes() async throws->[Note] {
        let actual=FileNotesStore(url:notebookURL)
        return try await Task.detached(priority:.utility){try actual.read()}.value
    }
    private func mutate<T>(reconciliation:Bool=false,waitForReconciliation:Bool=false,_ block:() async throws->T) async throws->T {
        try await mutationGate.acquire(reconciliation ? .reconciliation:.explicit,waitForReconciliation:waitForReconciliation)
        var before:[PaperReminder]?
        defer{
            mutationGate.release()
            if let before,let after=try? store.list(),after != before{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        }
        before=try store.list()
        do{
            let result=try await block()
            #if DEBUG
            await captureProof("mutation")
            #endif
            return result
        }catch{
            #if DEBUG
            await captureProof("mutation-error")
            #endif
            throw error
        }
    }
    #if DEBUG
    /// Disposable, explicit fixture observation only. This never injects a
    /// notification, modifies the reminder store, copies note text, or
    /// changes release behavior. Preserve actual system IDs and durable
    /// record identity in a bounded separate test artifact.
    private struct PendingProof:Codable {let id:String;let nextTriggerAt:Date?;let repeats:Bool}
    private struct DeliveredProof:Codable {let id:String;let actualDeliveredAt:Date}
    private struct OSProof:Codable {
        let observedAt:Date,event:String,authorizationStatus:Int
        let records:[PaperReminder],pending:[String],delivered:[String]
        let pendingRequests:[PendingProof]?,deliveredReceipts:[DeliveredProof]?
    }
    private func captureProof(_ event:String) async {
        let folder=notebookURL.deletingLastPathComponent().lastPathComponent
        let phase1=PaperPhase1Fixture.requested && folder=="GrapseePaperPhase1"
        let batchD=PaperBatchDFixture.requested && folder=="GrapseePaperBatchD"
        guard (phase1 || batchD),ProcessInfo.processInfo.arguments.contains("--paper-reminder-proof") else{return}
        do{
            let before=try store.list()
            let actualPending=await pendingRequests().filter{$0.identifier.hasPrefix(prefix)}
            let actualDelivered=await deliveredNotifications().filter{$0.request.identifier.hasPrefix(prefix)}
            let pending=actualPending.map(\.identifier),delivered=actualDelivered.map{$0.request.identifier}
            let pendingProof=batchD ? actualPending.map{r in
                let calendar=r.trigger as? UNCalendarNotificationTrigger
                return PendingProof(id:r.identifier,nextTriggerAt:calendar?.nextTriggerDate(),repeats:calendar?.repeats ?? false)
            }.sorted{$0.id<$1.id}:nil
            let deliveredProof=batchD ? actualDelivered.map{DeliveredProof(id:$0.request.identifier,actualDeliveredAt:$0.date)}.sorted{$0.id<$1.id}:nil
            let authorization=await settings().authorizationStatus.rawValue
            let after=try store.list()
            // Never combine an OS observation with a different local revision.
            guard before==after else{return}
            let snapshot=OSProof(observedAt:Date(),event:event,authorizationStatus:authorization,records:after,
                pending:pending.sorted(),delivered:delivered.sorted(),pendingRequests:pendingProof,deliveredReceipts:deliveredProof)
            let url=notebookURL.deletingLastPathComponent().appendingPathComponent("paper-reminder-proof.json")
            var proof:[OSProof]=[]
            if FileManager.default.fileExists(atPath:url.path){proof=try JSONDecoder().decode([OSProof].self,from:Data(contentsOf:url))}
            proof.append(snapshot)
            guard proof.count<=150 else{return}
            try JSONEncoder().encode(proof).write(to:url,options:[.atomic,.completeFileProtection])
        }catch{/* A missing proof fails the native test, not reminder behavior. */}
    }
    #endif

    private func settings() async ->UNNotificationSettings {
        await withCheckedContinuation{continuation in center.getNotificationSettings{continuation.resume(returning:$0)}}
    }
    private func permitted(_ status:UNAuthorizationStatus)->Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }
    /// Called exclusively by the user's explicit reminder Confirm/Retry; no
    /// sidecar mutation or scheduling as a consequence of this permission call.
    func requestPermission() async throws->Bool {
        let status=await settings().authorizationStatus
        if status == .notDetermined{
            let granted=try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Bool,Error>) in
                center.requestAuthorization(options:[.alert,.sound]){granted,error in
                    if let error{continuation.resume(throwing:error)}else{continuation.resume(returning:granted)}
                }
            }
            #if DEBUG
            await captureProof("permission")
            #endif
            return granted
        }
        #if DEBUG
        await captureProof("permission")
        #endif
        return permitted(status)
    }
    private func pendingIDs() async ->Set<String>{
        await withCheckedContinuation{continuation in
            center.getPendingNotificationRequests{continuation.resume(returning:Set($0.map(\.identifier)))}
        }
    }
    private func deliveredNotifications() async ->[UNNotification]{
        await withCheckedContinuation{continuation in center.getDeliveredNotifications{continuation.resume(returning:$0)}}
    }
    private func pendingRequests() async ->[UNNotificationRequest]{
        await withCheckedContinuation{continuation in center.getPendingNotificationRequests{continuation.resume(returning:$0)}}
    }
    private func deliveredIDs() async ->Set<String>{Set(await deliveredNotifications().map{$0.request.identifier})}
    private func rowPrefix(_ row:PaperReminder)->String{prefix+row.id.uuidString.lowercased()+"."}
    private func identifier(_ row:PaperReminder,generation:UUID?=nil,occurrence:Date?=nil)->String{
        var key=rowPrefix(row)+(generation ?? row.generation).uuidString.lowercased()
        if let occurrence{key+="."+String(Int64((occurrence.timeIntervalSince1970*1000).rounded()))}
        return key
    }
    private func parse(_ identifier:String)->(UUID,UUID,Date?)?{
        guard identifier.hasPrefix(prefix)else{return nil}
        let pieces=identifier.dropFirst(prefix.count).split(separator:".",omittingEmptySubsequences:false)
        guard (pieces.count==2 || pieces.count==3),let id=UUID(uuidString:String(pieces[0])),let generation=UUID(uuidString:String(pieces[1]))else{return nil}
        if pieces.count==3{
            guard let milliseconds=Int64(pieces[2]),milliseconds>0 else{return nil}
            return(id,generation,Date(timeIntervalSince1970:Double(milliseconds)/1000))
        }
        return(id,generation,nil)
    }
    private func removeOS(_ r:PaperReminder) async throws {
        for _ in 0..<4 {
            let pending=await pendingIDs(),delivered=await deliveredIDs()
            let p=pending.filter{$0.hasPrefix(rowPrefix(r))},d=delivered.filter{$0.hasPrefix(rowPrefix(r))}
            if p.isEmpty && d.isEmpty{return}
            center.removePendingNotificationRequests(withIdentifiers:Array(p));center.removeDeliveredNotifications(withIdentifiers:Array(d))
            try await Task.sleep(nanoseconds:150_000_000)
        }
        let pending=await pendingIDs(),delivered=await deliveredIDs()
        if pending.contains(where:{$0.hasPrefix(rowPrefix(r))})||delivered.contains(where:{$0.hasPrefix(rowPrefix(r))}){throw PaperReminderNativeError.removalUnconfirmed}
    }
    private func removeRegularPending(_ r:PaperReminder) async throws{
        let key=identifier(r)
        func matches(_ candidate:String)->Bool{candidate==key || candidate.hasPrefix(key+".")}
        for _ in 0..<4{
            let keys=await pendingIDs().filter(matches)
            if keys.isEmpty{return}
            center.removePendingNotificationRequests(withIdentifiers:Array(keys))
            try await Task.sleep(nanoseconds:150_000_000)
        }
        if await pendingIDs().contains(where:matches){throw PaperReminderNativeError.removalUnconfirmed}
    }
    private func removeExactPending(_ keys:[String]) async throws{
        guard !keys.isEmpty else{return}
        for _ in 0..<4{
            let actual=await pendingIDs(),remaining=keys.filter(actual.contains)
            if remaining.isEmpty{return}
            center.removePendingNotificationRequests(withIdentifiers:remaining)
            try await Task.sleep(nanoseconds:150_000_000)
        }
        let actual=await pendingIDs()
        if keys.contains(where:actual.contains){throw PaperReminderNativeError.removalUnconfirmed}
    }
    private func absoluteTrigger(at time:Date)->UNCalendarNotificationTrigger? {
        // Round upward to native second granularity, never schedule early.
        let rounded=Date(timeIntervalSince1970:ceil(time.timeIntervalSince1970))
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        var parts=cal.dateComponents([.year,.month,.day,.hour,.minute,.second],from:rounded);parts.timeZone=cal.timeZone
        let trigger=UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
        guard let next=trigger.nextTriggerDate(),next>=time,next.timeIntervalSince(time)<=1.001,next>Date()else{return nil}
        return trigger
    }
    private func request(_ key:String,trigger:UNNotificationTrigger) async throws{
        let content=UNMutableNotificationContent()
        content.title="Grapsee Notes";content.body="You have a note reminder.";content.sound = .default
        let request=UNNotificationRequest(identifier:key,content:content,trigger:trigger)
        try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
            center.add(request){error in if let error{continuation.resume(throwing:error)}else{continuation.resume(returning:())}}
        }
    }
    private func recurringTrigger(_ row:PaperReminder,first:PaperReminderOccurrence)->UNCalendarNotificationTrigger?{
        guard let zoneID=row.zoneID,let zone=TimeZone(identifier:zoneID),
              zone.nextDaylightSavingTimeTransition(after:Date())==nil else{return nil}
        // In a zone without known DST transitions, a native repeating local
        // calendar can exactly retain the wall-clock event and alert offset.
        var cal=Calendar(identifier:.gregorian);cal.timeZone=zone
        var components=cal.dateComponents(row.repeatMode == .weekly ? [.weekday,.hour,.minute,.second]:[.hour,.minute,.second],from:first.triggerAt)
        components.timeZone=zone
        let trigger=UNCalendarNotificationTrigger(dateMatching:components,repeats:true)
        guard let next=trigger.nextTriggerDate(),next>=first.triggerAt,next.timeIntervalSince(first.triggerAt)<=1.001 else{return nil}
        // A far-future first date would have caused early native recurrence.
        return trigger
    }
    private func activateRecurring(_ initial:PaperReminder) async throws->PaperReminder{
        let clock=Date()
        guard let first=initial.plan.next(after:clock)else{return try update(initial,.failed,reason:"The next recurring time could not be resolved")}
        let row=try store.advance(id:initial.id,generation:initial.generation,after:clock,keepGeneration:true) ?? initial
        let rootKey=identifier(row)
        let all=await pendingRequests()
        let own=all.filter{$0.identifier==rootKey || $0.identifier.hasPrefix(rootKey+".")}
        if let repeating=recurringTrigger(row,first:first){
            if own.count==1,own[0].identifier==rootKey,let actual=own[0].trigger as? UNCalendarNotificationTrigger,actual.repeats,
               let next=actual.nextTriggerDate(),next>=first.triggerAt,next.timeIntervalSince(first.triggerAt)<=1.001{
                return try store.confirmRecurrence(id:row.id,generation:row.generation,count:1,through:nil,repeating:true) ?? row
            }
            if !own.isEmpty{try await removeRegularPending(row)}
            do{try await request(rootKey,trigger:repeating)}catch{return try update(row,.failed,reason:"iPhone could not schedule the recurrence")}
            let actual=await pendingRequests().first(where:{$0.identifier==rootKey})
            if let trigger=actual?.trigger as? UNCalendarNotificationTrigger,trigger.repeats,
               let next=trigger.nextTriggerDate(),next>=first.triggerAt,next.timeIntervalSince(first.triggerAt)<=1.001{
                return try store.confirmRecurrence(id:row.id,generation:row.generation,count:1,through:nil,repeating:true) ?? row
            }
            try await removeExactPending([rootKey])
            return try update(row,.failed,reason:"iPhone did not confirm the repeating request")
        }
        // Exact finite absolute occurrences for future-anchor/DST/offset
        // cases that native repeating calendars cannot safely express.
        // Reserve capacity for actual one-shot reminders and explicit snooze.
        let capacity=min(8,max(0,56-(all.count-own.count)))
        var occurrences:[PaperReminderOccurrence]=[],after=Date()
        for _ in 0..<capacity{
            guard let next=row.plan.next(after:after)else{break}
            occurrences.append(next);after=next.triggerAt.addingTimeInterval(0.001)
        }
        let keys=occurrences.map{identifier(row,occurrence:$0.triggerAt)}
        let undesired=own.map(\.identifier).filter{!keys.contains($0)}
        if !undesired.isEmpty{
            try await removeExactPending(undesired)
        }
        var known=await pendingIDs()
        for (key,occurrence) in zip(keys,occurrences) where !known.contains(key){
            guard let trigger=absoluteTrigger(at:occurrence.triggerAt)else{continue}
            do{try await request(key,trigger:trigger)}catch{break}
            known=await pendingIDs()
        }
        let native=await pendingRequests()
        let confirmed=Set(zip(keys,occurrences).compactMap{key,occurrence -> String? in
            guard let accepted=native.first(where:{$0.identifier==key}),
                  let trigger=accepted.trigger as? UNCalendarNotificationTrigger,!trigger.repeats,
                  let date=trigger.nextTriggerDate(),date>=occurrence.triggerAt,date.timeIntervalSince(occurrence.triggerAt)<=1.001 else{return nil}
            return key
        })
        // A gap in capacity/acceptance is not represented as full schedule:
        // only the consecutive earliest actually pending occurrences count.
        let consecutive=zip(keys,occurrences).prefix(while:{confirmed.contains($0.0)}).map{$0.1}
        let permittedKeys=Set(keys.prefix(consecutive.count))
        let unconfirmed=native.map(\.identifier).filter{key in
            (key==rootKey || key.hasPrefix(rootKey+".")) && !permittedKeys.contains(key)
        }
        if !unconfirmed.isEmpty{try await removeExactPending(unconfirmed)}
        if consecutive.isEmpty{
            _=try store.confirmRecurrence(id:row.id,generation:row.generation,count:0,through:nil)
            return try update(row,.failed,reason:"No future occurrence was confirmed; retry when iPhone has reminder capacity")
        }
        return try store.confirmRecurrence(id:row.id,generation:row.generation,count:consecutive.count,through:consecutive.last?.dueAt) ?? row
    }
    private func update(_ r:PaperReminder,_ to:PaperReminderStatus,reason:String?=nil)throws->PaperReminder{
        guard let next=try store.transition(id:r.id,generation:r.generation,from:[r.status],to:to,failure:reason)else{throw PaperReminderError.invalidTransition}
        if !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        return next
    }
    private func purgeStalePending(_ row:PaperReminder) async throws{
        let actual=await pendingIDs()
        let stale=actual.filter{key in
            guard let (id,generation,_)=parse(key),id==row.id else{return false}
            return generation != row.generation && generation != row.snoozeGeneration
        }
        try await removeExactPending(Array(stale))
    }
    private func activate(_ row:PaperReminder) async throws->PaperReminder{
        guard row.status == .pending || row.status == .scheduled else{return row}
        try await purgeStalePending(row)
        if row.repeatMode == .once && row.triggerAt<=Date(){
            try await removeRegularPending(row)
            return try update(row,.expired,reason:"The reminder time has passed; choose a new time")
        }
        guard permitted(await settings().authorizationStatus) else{
            try await removeRegularPending(row)
            return try update(row,.failed,reason:"Notifications are disabled. Enable them and retry.")
        }
        if row.repeatMode != .once{return try await activateRecurring(row)}
        guard let trigger=absoluteTrigger(at:row.triggerAt)else{
            return try update(row,.failed,reason:"The iPhone reminder time could not be scheduled. Choose a new time.")
        }
        do{try await request(identifier(row),trigger:trigger)}catch{
            try await removeRegularPending(row)
            return try update(row,.failed,reason:"iPhone could not schedule this reminder. Retry before the chosen time.")
        }
        let pending=await pendingIDs(),delivered=await deliveredIDs(),key=identifier(row)
        // A genuine delivery callback may have arrived while awaiting the
        // OS. Retain the exact persisted result rather than regressing it.
        if let current=try store.list().first(where:{$0.id==row.id&&$0.generation==row.generation}),current.status == .delivered{return current}
        guard pending.contains(key)||delivered.contains(key) else{
            try await removeRegularPending(row)
            return try update(row,.failed,reason:"iPhone did not confirm the scheduled request; retry before the chosen time.")
        }
        let confirmed:PaperReminder
        if row.status == .pending{confirmed=try update(row,.scheduled)}else{confirmed=row}
        if delivered.contains(key),let actual=await deliveredNotifications().first(where:{$0.request.identifier==key}){
            return try recordObserved(confirmed,notification:actual) ?? confirmed
        }
        return confirmed
    }
    private func schedulePromotion(_ result:PaperReminderPromotion) async throws->PaperReminder{
        // If OS cancellation is not verified, retain the new pending
        // intention rather than creating a second alarm for the same note.
        for replaced in result.replaced{try await removeOS(replaced)}
        if result.current.status == .pending{return try await activate(result.current)}
        return result.current
    }
    func staged(draftID:UUID)throws->PaperReminder?{try store.staged(draftID:draftID)}
    func stage(draftID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false,
               repeatMode:PaperReminderRepeat = .once,alertMinutes:Int=0,zoneID:String=TimeZone.current.identifier) async throws->PaperReminder{
        try await mutate(waitForReconciliation:true) {
            // Staging applies only to a new, as-yet-unsaved draft. Existing
            // notes use scheduleSaved() explicitly. This absence check binds
            // crash promotion to the actual ID created by EditorDraft.save.
            let actual=try await notes()
            try Task.checkCancellation()
            guard !actual.contains(where:{$0.id==draftID})else{throw PaperReminderNativeError.ambiguousDraft}
            return try store.stage(draftID:draftID,dueAt:dueAt,expected:expected,checkExpected:checkExpected,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)
        }
    }
    /// Called only after actual explicit owner removal. The shared local
    /// transaction rechecks every independent recovery copy and the exact
    /// previously observed staged row off the main actor.
    func cancelDraftIfUnowned(draftID:UUID,expected:PaperReminder)async throws->Bool{
        try await mutate{
            let noteURL=notebookURL,reminderURL=store.url
            return try await Task.detached(priority:.utility){
                let folder=noteURL.deletingLastPathComponent()
                return try cancelStagedReminderAfterOwnedDiscard(expected,draftID:draftID,
                    notebook:FileNotesStore(url:noteURL),drafts:EditorDraftStore(url:folder.appendingPathComponent("editor-draft.json")),
                    media:EditorMediaCheckpointStore(url:folder.appendingPathComponent("editor-handoff.json")),
                    recovery:ActiveEditorRecoveryStore(url:folder.appendingPathComponent("editor-active-recovery.json")),
                    reminders:PaperReminderStore(url:reminderURL))
            }.value
        }
    }
    func cancelDraft(draftID:UUID,expected:PaperReminder?=nil,checkExpected:Bool=false)throws{
        guard !busy else{throw PaperReminderNativeError.busy}
        let before=try store.staged(draftID:draftID)
        try store.cancelDraft(draftID:draftID,expected:expected,checkExpected:checkExpected)
        if before != nil{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        #if DEBUG
        Task{@MainActor [weak self] in await self?.captureProof("cancel-draft")}
        #endif
    }
    func noteSaved(draftID:UUID,noteID:UUID) async throws->PaperReminder?{
        try await mutate {
            let records=try store.list()
            guard records.contains(where:{$0.draftID==draftID && $0.status != .canceled})else{return nil}
            guard draftID==noteID else{throw PaperReminderNativeError.ambiguousDraft}
            let actual=try await notes()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            guard let result=try store.promote(draftID:draftID,noteID:noteID)else{return nil}
            return try await schedulePromotion(result)
        }
    }
    func scheduleSaved(noteID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false,
                       repeatMode:PaperReminderRepeat = .once,alertMinutes:Int=0,zoneID:String=TimeZone.current.identifier) async throws->PaperReminder{
        try await mutate(waitForReconciliation:true) {
            let actual=try await notes()
            try Task.checkCancellation()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            return try await schedulePromotion(store.createSaved(noteID:noteID,dueAt:dueAt,expected:expected,checkExpected:checkExpected,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID))
        }
    }
    func cancel(id:UUID,expected:PaperReminder?=nil,checkExpected:Bool=false) async throws{
        try await mutate {
            if let old=try store.cancel(id:id,expected:expected,checkExpected:checkExpected){try await removeOS(old)}
            else if let canceled=try store.list().first(where:{$0.id==id && $0.status == .canceled}){try await removeOS(canceled)}
        }
    }
    func retry(id:UUID,expectedGeneration:UUID?=nil) async throws->PaperReminder{
        try await mutate(waitForReconciliation:true) {
            guard let old=try store.list().first(where:{$0.id==id && (expectedGeneration==nil || $0.generation==expectedGeneration)}),let noteID=old.noteID else{throw PaperReminderError.stale}
            let actual=try await notes()
            try Task.checkCancellation()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            let next=try store.retry(id:id,expectedGeneration:expectedGeneration);try await removeRegularPending(old)
            return try await activate(next)
        }
    }
    func acknowledge(id:UUID,expectedGeneration:UUID?=nil,expectedDeliveredAt:Date?=nil)throws{
        let before=try store.list().first(where:{$0.id==id})
        if try store.acknowledge(id:id,expectedGeneration:expectedGeneration,expectedDeliveredAt:expectedDeliveredAt),let row=try store.list().first(where:{$0.id==id}){
            if let date=row.lastDeliveredAt{
                Task{@MainActor [weak self] in
                    guard let self else{return}
                    let keys=await self.deliveredNotifications().filter{$0.date<=date && $0.request.identifier.hasPrefix(self.rowPrefix(row))}.map{$0.request.identifier}
                    self.center.removeDeliveredNotifications(withIdentifiers:keys)
                }
            }else{center.removeDeliveredNotifications(withIdentifiers:[identifier(row)])}
            if row != before && !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
            #if DEBUG
            Task{@MainActor [weak self] in await self?.captureProof("acknowledge")}
            #endif
        }
    }
    private func activateSnooze(_ row:PaperReminder) async throws->PaperReminder{
        guard let generation=row.snoozeGeneration,let time=row.snoozedUntil,
              row.snoozeStatus == .pending || row.snoozeStatus == .scheduled else{return row}
        let key=identifier(row,generation:generation)
        guard permitted(await settings().authorizationStatus),let trigger=absoluteTrigger(at:time)else{
            center.removePendingNotificationRequests(withIdentifiers:[key])
            return try store.settleSnooze(id:row.id,generation:generation,accepted:false) ?? row
        }
        do{try await request(key,trigger:trigger)}catch{return try store.settleSnooze(id:row.id,generation:generation,accepted:false) ?? row}
        let pending=await pendingIDs(),delivered=await deliveredNotifications()
        let actual=delivered.first{$0.request.identifier==key}
        let result=try store.settleSnooze(id:row.id,generation:generation,accepted:pending.contains(key)||actual != nil) ?? row
        if let actual{return try recordObserved(result,notification:actual) ?? result}
        return result
    }
    func snooze(id:UUID,expectedGeneration:UUID,until:Date,expected:PaperReminder?=nil,checkExpected:Bool=false) async throws->PaperReminder{
        try await mutate{
            guard let old=try store.list().first(where:{$0.id==id}),let noteID=old.noteID else{throw PaperReminderError.stale}
            let actual=try await notes()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            guard old.generation==expectedGeneration || old.lastDeliveredGeneration==expectedGeneration else{throw PaperReminderError.stale}
            if checkExpected && old != expected{throw PaperReminderError.stale}
            // Confirm cancellation before replacing the old independent token.
            // If the following store CAS fails, the old authorized intention
            // remains durable and normal reconciliation can restore it.
            if let token=old.snoozeGeneration{try await removeExactPending([identifier(old,generation:token)])}
            let next=try store.snooze(id:id,expectedGeneration:expectedGeneration,until:until,expected:expected,checkExpected:checkExpected)
            return try await activateSnooze(next)
        }
    }
    func noteDeleted(noteID:UUID) async throws{
        try await mutate {
            let actual=try await notes()
            guard !actual.contains(where:{$0.id==noteID})else{return}
            try store.cancelDraft(draftID:noteID)
            for row in try store.cancelNote(noteID:noteID){try await removeOS(row)}
        }
    }
    func list() async throws->[PaperReminder]{
        // A simultaneously running foreground reconciliation may expose its
        // actual durable intermediate state rather than block/restart it.
        if busy{return try store.list()}
        return try await reconcile()
    }
    func reconcile() async throws->[PaperReminder]{
        try await mutate(reconciliation:true) {
            let initial=try store.list();if initial.isEmpty{return initial}
            let actual=try await notes(),ids=Set(actual.map(\.id))
            let deleted=Set(initial.filter{r in r.status != .canceled && r.noteID.map{!ids.contains($0)}==true}.compactMap(\.noteID))
            for noteID in deleted{for row in try store.cancelNote(noteID:noteID){try await removeOS(row)}}
            // Cleanup old requests before promoting/scheduling replacements.
            for row in try store.list() where row.status == .canceled{try await removeOS(row)}
            for row in initial where row.status == .staged{
                if let draftID=row.draftID,ids.contains(draftID),let result=try store.promote(draftID:draftID,noteID:draftID){_ = try await schedulePromotion(result)}
            }
            // Actual delivered records before advancing the calendar. No
            // missed due time is interpreted as an observed notification.
            let delivered=await deliveredNotifications().sorted{$0.date<$1.date}
            for notification in delivered{
                if let (id,_,_)=parse(notification.request.identifier),let row=try store.list().first(where:{$0.id==id}),
                   let noteID=row.noteID,ids.contains(noteID){_ = try recordObserved(row,notification:notification)}
            }
            for row in try store.list(){
                let key=identifier(row),pending=await pendingIDs()
                if row.acknowledged,let date=row.lastDeliveredAt{
                    let keys=delivered.filter{$0.date<=date && $0.request.identifier.hasPrefix(rowPrefix(row))}.map{$0.request.identifier}
                    center.removeDeliveredNotifications(withIdentifiers:keys)
                }
                switch row.status{
                case .pending:_ = try await activate(row)
                case .scheduled:
                    if !permitted(await settings().authorizationStatus){
                        try await removeRegularPending(row);_ = try update(row,.failed,reason:"Notifications are disabled. Enable them and retry.")
                    }else if row.repeatMode != .once{_ = try await activate(row)}
                    else if !pending.contains(key){
                        if row.triggerAt>Date(){_ = try await activate(row)}
                        else{_ = try update(row,.expired,reason:"No delivery was confirmed by iPhone. It may have been dismissed or suppressed.")}
                    }
                case .delivered:
                    if row.acknowledged && row.lastDeliveredAt==nil{center.removeDeliveredNotifications(withIdentifiers:[key])}
                default:break
                }
            }
            for row in try store.list() where row.status != .canceled{
                if let generation=row.snoozeGeneration,row.snoozeStatus == .pending || row.snoozeStatus == .scheduled{
                    let key=identifier(row,generation:generation)
                    if !(await pendingIDs().contains(key)){_ = try await activateSnooze(row)}
                }
            }
            return try store.list()
        }
    }
    /// The system delegate provides real delivery/tap evidence, not a clock
    /// heuristic. Reject stale/canceled/deleted records before presentation.
    private func recordObserved(_ row:PaperReminder,notification:UNNotification)throws->PaperReminder?{
        guard let (id,generation,occurrence)=parse(notification.request.identifier),id==row.id,row.status != .canceled,row.status != .staged else{return nil}
        let regular=row.generation==generation && [.pending,.scheduled,.delivered].contains(row.status)
        let snoozed=row.snoozeGeneration==generation && row.snoozeStatus == .scheduled
        let prior=row.receiptGeneration==generation && (row.status == .delivered || row.lastDeliveredAt != nil)
        guard regular || snoozed || prior else{return nil}
        if row.repeatMode == .once && row.status == .delivered && !snoozed{return row}
        if !regular && !snoozed{return prior ? row:nil}
        let next=try store.delivered(id:id,generation:generation,observedAt:notification.date,keepGeneration:true,occurrenceTrigger:occurrence)
        if let next,next != row && !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        return next
    }
    private func observe(_ notification:UNNotification) async throws->PaperReminder?{
        guard let (id,_,_)=parse(notification.request.identifier),let row=try store.list().first(where:{$0.id==id}),let noteID=row.noteID else{return nil}
        let actual=try await notes()
        guard actual.contains(where:{$0.id==noteID})else{
            if let old=try store.cancel(id:id){try await removeOS(old);if !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}};return nil
        }
        // Re-read after await; exact ID/generation receipt cannot revive
        // canceled/replaced records.
        guard let live=try store.list().first(where:{$0.id==id})else{return nil}
        let result=try recordObserved(live,notification:notification)
        #if DEBUG
        if result != nil{Task{@MainActor [weak self] in await self?.captureProof("actual-delivery")}}
        #endif
        return result
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){
        Task{@MainActor [weak self] in
            do{
                guard let self,try await self.observe(notification) != nil else{completionHandler([]);return}
                completionHandler([.banner,.list,.sound])
            }catch{completionHandler([])}
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping()->Void){
        Task{@MainActor [weak self] in
            defer{completionHandler()}
            guard response.actionIdentifier==UNNotificationDefaultActionIdentifier,let self else{return}
            do{
                guard let row=try await self.observe(response.notification),let noteID=row.noteID,
                      let (_,generation,_)=self.parse(response.notification.request.identifier) else{return}
                self.openedReceipts[noteID]=OpenReceipt(id:row.id,generation:generation,deliveredAt:row.extended ? response.notification.date:nil)
                if !self.opened.contains(noteID){self.opened.append(noteID)}
                NotificationCenter.default.post(name:Self.responseAvailable,object:nil)
            }catch{/* No stale note navigation or artificial receipt. */}
        }
    }
    func takeOpenedNote()->UUID?{opened.isEmpty ? nil:opened.removeFirst()}
    func acknowledgeOpenedNote(_ noteID:UUID)throws{
        if let receipt=openedReceipts.removeValue(forKey:noteID){
            try acknowledge(id:receipt.id,expectedGeneration:receipt.generation,expectedDeliveredAt:receipt.deliveredAt)
        }
    }
}
