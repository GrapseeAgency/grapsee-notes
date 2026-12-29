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
    private var busy=false
    private var opened:[UUID]=[]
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
        if PaperBatchCFixture.requested{folder="GrapseePaperBatchC"}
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
    private func mutate<T>(_ block:() async throws->T) async throws->T {
        guard !busy else{throw PaperReminderNativeError.busy}
        let before=try store.list()
        busy=true
        defer{
            busy=false
            if let after=try? store.list(),after != before{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        }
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
    private struct OSProof:Codable {
        let observedAt:Date,event:String,authorizationStatus:Int
        let records:[PaperReminder],pending:[String],delivered:[String]
    }
    private func captureProof(_ event:String) async {
        guard PaperPhase1Fixture.requested,
              ProcessInfo.processInfo.arguments.contains("--paper-reminder-proof"),
              notebookURL.deletingLastPathComponent().lastPathComponent=="GrapseePaperPhase1" else{return}
        do{
            let before=try store.list(),pending=await pendingIDs(),delivered=await deliveredIDs()
            let authorization=await settings().authorizationStatus.rawValue
            let after=try store.list()
            // Never combine an OS observation with a different local revision.
            guard before==after else{return}
            let snapshot=OSProof(observedAt:Date(),event:event,authorizationStatus:authorization,records:after,
                pending:pending.filter{$0.hasPrefix(prefix)}.sorted(),delivered:delivered.filter{$0.hasPrefix(prefix)}.sorted())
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
    private func deliveredIDs() async ->Set<String>{
        await withCheckedContinuation{continuation in
            center.getDeliveredNotifications{continuation.resume(returning:Set($0.map{$0.request.identifier}))}
        }
    }
    private func identifier(_ row:PaperReminder)->String{
        prefix+row.id.uuidString.lowercased()+"."+row.generation.uuidString.lowercased()
    }
    private func parse(_ identifier:String)->(UUID,UUID)?{
        guard identifier.hasPrefix(prefix)else{return nil}
        let pieces=identifier.dropFirst(prefix.count).split(separator:".",omittingEmptySubsequences:false)
        guard pieces.count==2,let id=UUID(uuidString:String(pieces[0])),let generation=UUID(uuidString:String(pieces[1]))else{return nil}
        return(id,generation)
    }
    private func removeOS(_ r:PaperReminder) async throws {
        let key=identifier(r)
        center.removePendingNotificationRequests(withIdentifiers:[key]);center.removeDeliveredNotifications(withIdentifiers:[key])
        // Do not claim removal on the API call alone; actual OS request
        // snapshots may briefly lag, so allow a bounded acknowledgment.
        for _ in 0..<4 {
            let pending=await pendingIDs(),delivered=await deliveredIDs()
            if !pending.contains(key) && !delivered.contains(key){return}
            try await Task.sleep(nanoseconds:150_000_000)
        }
        throw PaperReminderNativeError.removalUnconfirmed
    }
    private func update(_ r:PaperReminder,_ to:PaperReminderStatus,reason:String?=nil)throws->PaperReminder{
        guard let next=try store.transition(id:r.id,generation:r.generation,from:[r.status],to:to,failure:reason)else{throw PaperReminderError.invalidTransition}
        if !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
        return next
    }
    private func activate(_ row:PaperReminder) async throws->PaperReminder{
        guard row.status == .pending || row.status == .scheduled else{return row}
        guard row.dueAt>Date() else{
            try await removeOS(row)
            return try update(row,.expired,reason:"The reminder time has passed; choose a new time")
        }
        guard permitted(await settings().authorizationStatus) else{
            try await removeOS(row)
            return try update(row,.failed,reason:"Notifications are disabled. Enable them and retry before the chosen time.")
        }
        // Absolute chosen time converted to a native calendar trigger in UTC;
        // selecting local time is UI-only. No system calendar entry is made.
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        var parts=cal.dateComponents([.year,.month,.day,.hour,.minute,.second],from:row.dueAt);parts.timeZone=cal.timeZone
        let trigger=UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
        guard let date=trigger.nextTriggerDate(),abs(date.timeIntervalSince(row.dueAt))<=1.0,date>Date() else{
            return try update(row,.failed,reason:"The iPhone reminder time could not be scheduled. Choose a new time.")
        }
        let content=UNMutableNotificationContent()
        content.title="Grapsee Notes";content.body="You have a note reminder.";content.sound = .default
        let request=UNNotificationRequest(identifier:identifier(row),content:content,trigger:trigger)
        do{
            try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
                center.add(request){error in if let error{continuation.resume(throwing:error)}else{continuation.resume()}}
            }
        }catch{
            try await removeOS(row)
            return try update(row,.failed,reason:"iPhone could not schedule this reminder. Retry before the chosen time.")
        }
        let pending=await pendingIDs(),delivered=await deliveredIDs(),key=identifier(row)
        // A genuine delivery callback may have arrived while awaiting the
        // OS. Retain the exact persisted result rather than regressing it.
        if let current=try store.list().first(where:{$0.id==row.id&&$0.generation==row.generation}),current.status == .delivered{return current}
        guard pending.contains(key)||delivered.contains(key) else{
            try await removeOS(row)
            return try update(row,.failed,reason:"iPhone did not confirm the scheduled request; retry before the chosen time.")
        }
        let confirmed:PaperReminder
        if row.status == .pending{confirmed=try update(row,.scheduled)}else{confirmed=row}
        if delivered.contains(key){return try update(confirmed,.delivered)}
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
    func stage(draftID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false) async throws->PaperReminder{
        try await mutate {
            // Staging applies only to a new, as-yet-unsaved draft. Existing
            // notes use scheduleSaved() explicitly. This absence check binds
            // crash promotion to the actual ID created by EditorDraft.save.
            let actual=try await notes()
            guard !actual.contains(where:{$0.id==draftID})else{throw PaperReminderNativeError.ambiguousDraft}
            return try store.stage(draftID:draftID,dueAt:dueAt,expected:expected,checkExpected:checkExpected)
        }
    }
    func cancelDraft(draftID:UUID)throws{
        guard !busy else{throw PaperReminderNativeError.busy}
        let before=try store.staged(draftID:draftID)
        try store.cancelDraft(draftID:draftID)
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
    func scheduleSaved(noteID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false) async throws->PaperReminder{
        try await mutate {
            let actual=try await notes()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            return try await schedulePromotion(store.createSaved(noteID:noteID,dueAt:dueAt,expected:expected,checkExpected:checkExpected))
        }
    }
    func cancel(id:UUID) async throws{
        try await mutate {
            if let old=try store.cancel(id:id){try await removeOS(old)}
            else if let canceled=try store.list().first(where:{$0.id==id && $0.status == .canceled}){try await removeOS(canceled)}
        }
    }
    func retry(id:UUID,expectedGeneration:UUID?=nil) async throws->PaperReminder{
        try await mutate {
            guard let old=try store.list().first(where:{$0.id==id && (expectedGeneration==nil || $0.generation==expectedGeneration)}),let noteID=old.noteID else{throw PaperReminderError.stale}
            let actual=try await notes()
            guard actual.contains(where:{$0.id==noteID})else{throw PaperReminderNativeError.missingNote}
            let next=try store.retry(id:id,expectedGeneration:expectedGeneration);try await removeOS(old)
            return try await activate(next)
        }
    }
    func acknowledge(id:UUID)throws{
        let before=try store.list().first(where:{$0.id==id})
        if try store.acknowledge(id:id),let row=try store.list().first(where:{$0.id==id}){
            center.removeDeliveredNotifications(withIdentifiers:[identifier(row)])
            if row != before && !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}
            #if DEBUG
            Task{@MainActor [weak self] in await self?.captureProof("acknowledge")}
            #endif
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
        try await mutate {
            let initial=try store.list();if initial.isEmpty{return initial}
            let actual=try await notes(),ids=Set(actual.map(\.id))
            let deleted=Set(initial.filter{r in r.status != .canceled && r.noteID.map{!ids.contains($0)}==true}.compactMap(\.noteID))
            for noteID in deleted{for row in try store.cancelNote(noteID:noteID){try await removeOS(row)}}
            // Cleanup old requests before promoting/scheduling replacements.
            for row in try store.list() where row.status == .canceled{try await removeOS(row)}
            for row in initial where row.status == .staged{
                if let draftID=row.draftID,ids.contains(draftID),let result=try store.promote(draftID:draftID,noteID:draftID){_ = try await schedulePromotion(result)}
            }
            let pending=await pendingIDs(),delivered=await deliveredIDs()
            for row in try store.list(){
                let key=identifier(row)
                switch row.status{
                case .pending:_ = try await activate(row)
                case .scheduled:
                    if delivered.contains(key){_ = try update(row,.delivered)}
                    else if !permitted(await settings().authorizationStatus){
                        try await removeOS(row);_ = try update(row,.failed,reason:"Notifications are disabled. Enable them and retry before the chosen time.")
                    }else if !pending.contains(key){
                        if row.dueAt>Date(){_ = try await activate(row)}
                        else{_ = try update(row,.expired,reason:"No delivery was confirmed by iPhone. It may have been dismissed or suppressed.")}
                    }
                case .delivered:
                    if row.acknowledged{center.removeDeliveredNotifications(withIdentifiers:[key])}
                default:break
                }
            }
            return try store.list()
        }
    }
    /// The system delegate provides real delivery/tap evidence, not a clock
    /// heuristic. Reject stale/canceled/deleted records before presentation.
    private func observe(_ request:UNNotificationRequest) async throws->PaperReminder?{
        guard let (id,generation)=parse(request.identifier),var row=try store.list().first(where:{$0.id==id && $0.generation==generation}),
              let noteID=row.noteID,[.pending,.scheduled,.delivered].contains(row.status)else{return nil}
        let actual=try await notes()
        guard actual.contains(where:{$0.id==noteID})else{
            if let old=try store.cancel(id:id){try await removeOS(old);if !busy{NotificationCenter.default.post(name:Self.remindersChanged,object:nil)}};return nil
        }
        // Re-read after the await so a cancel/replace cannot be revived.
        guard let live=try store.list().first(where:{$0.id==id && $0.generation==generation}),[.pending,.scheduled,.delivered].contains(live.status)else{return nil}
        row=live
        if row.status == .pending{row=try update(row,.scheduled)}
        if row.status == .scheduled{row=try update(row,.delivered)}
        #if DEBUG
        Task{@MainActor [weak self] in await self?.captureProof("actual-delivery")}
        #endif
        return row
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){
        Task{@MainActor [weak self] in
            do{
                guard let self,try await self.observe(notification.request) != nil else{completionHandler([]);return}
                completionHandler([.banner,.list,.sound])
            }catch{completionHandler([])}
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping()->Void){
        Task{@MainActor [weak self] in
            defer{completionHandler()}
            guard response.actionIdentifier==UNNotificationDefaultActionIdentifier,let self else{return}
            do{
                guard let row=try await self.observe(response.notification.request),let noteID=row.noteID else{return}
                if !self.opened.contains(noteID){self.opened.append(noteID)}
                NotificationCenter.default.post(name:Self.responseAvailable,object:nil)
            }catch{/* No stale note navigation or artificial receipt. */}
        }
    }
    func takeOpenedNote()->UUID?{opened.isEmpty ? nil:opened.removeFirst()}
    func acknowledgeOpenedNote(_ noteID:UUID)throws{
        if let row=try store.list().first(where:{$0.noteID==noteID&&$0.status == .delivered}){try acknowledge(id:row.id)}
    }
}
