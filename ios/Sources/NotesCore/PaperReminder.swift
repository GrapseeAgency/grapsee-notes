import Foundation

public enum PaperReminderRepeat:String,Codable,CaseIterable,Sendable { case once,daily,weekly }
struct PaperReminderOccurrence:Equatable,Sendable { let dueAt:Date; let triggerAt:Date }
/// Resolve the original wall clock in its captured time zone, every day/week.
struct PaperReminderPlan:Equatable,Sendable {
    let dueAt:Date
    let repeatMode:PaperReminderRepeat
    let alertMinutes:Int
    let zoneID:String?
    var extended:Bool {repeatMode != .once || alertMinutes != 0}
    init(dueAt:Date,repeatMode:PaperReminderRepeat = .once,alertMinutes:Int=0,zoneID:String?=nil){
        self.dueAt=dueAt;self.repeatMode=repeatMode;self.alertMinutes=alertMinutes
        self.zoneID=(repeatMode != .once || alertMinutes != 0) ? zoneID:nil
    }
    var valid:Bool {
        guard dueAt.timeIntervalSince1970.isFinite,dueAt.timeIntervalSince1970>0,[0,5,15,60].contains(alertMinutes) else{return false}
        if extended {guard let zoneID,zoneID.utf8.count<=100,TimeZone(identifier:zoneID) != nil else{return false}}
        return extended || zoneID==nil
    }
    func next(after:Date)->PaperReminderOccurrence? {
        guard valid,after.timeIntervalSince1970.isFinite else{return nil}
        let seconds=Double(alertMinutes)*60
        if repeatMode == .once{
            let trigger=dueAt.addingTimeInterval(-seconds)
            return trigger>after ? PaperReminderOccurrence(dueAt:dueAt,triggerAt:trigger):nil
        }
        guard let zoneID,let zone=TimeZone(identifier:zoneID) else{return nil}
        var cal=Calendar(identifier:.gregorian);cal.timeZone=zone
        let anchor=cal.dateComponents([.hour,.minute,.second],from:dueAt)
        let fraction=dueAt.timeIntervalSince1970-floor(dueAt.timeIntervalSince1970)
        let start=cal.startOfDay(for:dueAt),nowDay=cal.startOfDay(for:after)
        let stride=repeatMode == .daily ? 1:7
        let distance=cal.dateComponents([.day],from:start,to:nowDay).day ?? 0
        var ordinal=max(0,Int(floor(Double(distance)/Double(stride)))-1)
        for _ in 0..<6 {
            guard let day=cal.date(byAdding:.day,value:ordinal*stride,to:start),
                  let event=cal.nextDate(after:day.addingTimeInterval(-1),matching:anchor,matchingPolicy:.nextTimePreservingSmallerComponents,repeatedTimePolicy:.first,direction:.forward) else{return nil}
            let resolved=ordinal==0 ? dueAt:event.addingTimeInterval(fraction)
            let trigger=resolved.addingTimeInterval(-seconds)
            if resolved>=dueAt && trigger>after{return PaperReminderOccurrence(dueAt:resolved,triggerAt:trigger)}
            ordinal+=1
        }
        return nil
    }
}

/// Independent one-shot local reminder. Scheduled means OS acceptance, never
/// inferred delivery. The sidecar has no title/body/attachment content.
enum PaperReminderStatus:String,Codable,CaseIterable,Sendable {
    case staged,pending,scheduled,delivered,failed,expired,canceled
    var displayLabel:String {
        switch self {
        case .staged:return "Ready to schedule after saving the note"
        case .pending:return "Scheduling not yet confirmed"
        case .scheduled:return "Scheduled on this device"
        case .delivered:return "Delivered"
        case .failed:return "Not scheduled"
        case .expired:return "Time passed; choose a new time"
        case .canceled:return "Canceled"
        }
    }
}
struct PaperReminder:Codable,Equatable,Identifiable,Sendable {
    let id:UUID
    var draftID:UUID?
    var noteID:UUID?
    let dueAt:Date
    var status:PaperReminderStatus
    var acknowledged:Bool=false
    var failure:String?=nil
    /// Match the exact persisted generation on every native receipt/callback.
    var generation:UUID=UUID()
    // Optional on disk: old once-only v1 records decode without changing bytes.
    var storedRepeatMode:PaperReminderRepeat?=nil
    var storedAlertMinutes:Int?=nil
    var zoneID:String?=nil
    var nextDueAt:Date?=nil
    var lastDeliveredAt:Date?=nil
    var lastDeliveredGeneration:UUID?=nil
    var snoozedUntil:Date?=nil
    var snoozeGeneration:UUID?=nil
    var snoozeStatus:PaperReminderStatus?=nil
    var confirmedThrough:Date?=nil
    var confirmedOccurrenceCount:Int?=nil
    var nativeRepeating:Bool?=nil
    var lastDeliveredTriggerAt:Date?=nil
    var repeatMode:PaperReminderRepeat {storedRepeatMode ?? .once}
    var alertMinutes:Int {storedAlertMinutes ?? 0}
    var plan:PaperReminderPlan {PaperReminderPlan(dueAt:dueAt,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)}
    var triggerAt:Date {(nextDueAt ?? dueAt).addingTimeInterval(-Double(alertMinutes)*60)}
    var hasUnread:Bool {!acknowledged && (status == .delivered || lastDeliveredAt != nil) && status != .canceled}
    var extended:Bool {plan.extended || lastDeliveredAt != nil || snoozedUntil != nil}
    var receiptGeneration:UUID {lastDeliveredGeneration ?? generation}
    enum CodingKeys:String,CodingKey {
        case id,draftID,noteID,dueAt,status,acknowledged,failure,generation
        case storedRepeatMode="repeatMode",storedAlertMinutes="alertMinutes",zoneID,nextDueAt,lastDeliveredAt,lastDeliveredGeneration,snoozedUntil,snoozeGeneration,snoozeStatus,confirmedThrough,confirmedOccurrenceCount,nativeRepeating,lastDeliveredTriggerAt
    }
    mutating func configure(_ plan:PaperReminderPlan,next:PaperReminderOccurrence){
        storedRepeatMode=plan.extended ? plan.repeatMode:nil
        storedAlertMinutes=plan.extended ? plan.alertMinutes:nil
        zoneID=plan.zoneID;nextDueAt=plan.repeatMode == .once ? nil:next.dueAt
    }
}
struct PaperReminderPromotion:Equatable,Sendable {
    let current:PaperReminder
    let replaced:[PaperReminder]
}
enum PaperReminderError:LocalizedError {
    case invalidTime,unreadable,limit,stale,invalidTransition
    var errorDescription:String? {
        switch self {
        case .invalidTime:return "Choose a future reminder time."
        case .unreadable:return "Reminders could not be read. The existing file was not replaced."
        case .limit:return "The local reminder limit was reached."
        case .stale:return "This reminder is no longer available."
        case .invalidTransition:return "The reminder changed before this operation completed."
        }
    }
}
/// Bridges an already-running foreground reconciliation and a subsequent
/// explicit user action without queuing competing user mutations. The actual
/// durable record/time comparisons remain in PaperReminderStore.
@MainActor
final class PaperReminderMutationGate {
    enum Kind:Equatable {case reconciliation,explicit}
    enum Failure:LocalizedError {
        case busy,timedOut
        var errorDescription:String?{
            switch self{
            case .busy:return "Another reminder change is being saved. Try again."
            case .timedOut:return "Local reminder checking did not finish in time. Review the reminder and try again."
            }
        }
    }
    private enum Wake {case finished,timedOut,cancelled}
    private struct Waiter {
        let continuation:CheckedContinuation<Wake,Never>
        let timeout:Task<Void,Never>
    }
    private(set) var active:Kind?
    private var waiters:[UUID:Waiter]=[:]
    var busy:Bool{active != nil}
    var waitingCount:Int{waiters.count}

    func acquire(_ kind:Kind,waitForReconciliation:Bool=false,
                 timeoutNanoseconds:UInt64=15_000_000_000)async throws{
        try Task.checkCancellation()
        if active == .reconciliation && kind == .explicit && waitForReconciliation{
            guard waiters.isEmpty else{throw Failure.busy}
            let token=UUID()
            let result:Wake=await withTaskCancellationHandler(operation:{
                await withCheckedContinuation{continuation in
                    if Task.isCancelled{continuation.resume(returning:.cancelled);return}
                    guard active == .reconciliation else{continuation.resume(returning:.finished);return}
                    let timeout=Task{@MainActor [weak self] in
                        do{try await Task.sleep(nanoseconds:timeoutNanoseconds)}catch{return}
                        self?.finish(token,.timedOut)
                    }
                    waiters[token]=Waiter(continuation:continuation,timeout:timeout)
                }
            },onCancel:{
                Task{@MainActor [weak self] in self?.finish(token,.cancelled)}
            })
            switch result{
            case .finished:break
            case .timedOut:throw Failure.timedOut
            case .cancelled:throw CancellationError()
            }
        }
        try Task.checkCancellation()
        // Only the originally encountered reconciliation may be awaited.
        // Any competing explicit mutation (or a new reconciliation) gets
        // the existing busy response, never a queued mutation.
        guard active==nil else{throw Failure.busy}
        active=kind
    }

    func release(){
        active=nil
        for token in Array(waiters.keys){finish(token,.finished)}
    }
    private func finish(_ token:UUID,_ reason:Wake){
        guard let waiter=waiters.removeValue(forKey:token) else{return}
        waiter.timeout.cancel()
        waiter.continuation.resume(returning:reason)
    }
}

/// Separate atomic app-private file, never mutating the notebook or draft
/// codecs. All local callers serialize full read/compare/write transitions.
struct PaperReminderStore {
    let url:URL
    private let now:()->Date
    private let newID:()->UUID
    private static let lock=NSLock()
    private static let maxRows=4096,maxBytes=2*1024*1024
    private struct Document:Codable { let version:Int;let reminders:[PaperReminder] }
    init(url:URL,now:@escaping()->Date={Date()},newID:@escaping()->UUID={UUID()}){
        self.url=url;self.now=now;self.newID=newID
    }
    private func locked<T>(_ block:() throws->T)rethrows->T {
        Self.lock.lock();defer{Self.lock.unlock()};return try block()
    }
    private func valid(_ rows:[PaperReminder])->Bool {
        guard rows.count<=Self.maxRows,Set(rows.map(\.id)).count==rows.count else{return false}
        let staged=rows.filter{$0.status == .staged}
        guard Set(staged.compactMap(\.draftID)).count==staged.count else{return false}
        let current=rows.filter{$0.noteID != nil && $0.status != .canceled}
        guard Set(current.compactMap(\.noteID)).count==current.count else{return false}
        return rows.allSatisfy{r in
            guard r.plan.valid else{return false}
            guard (r.storedRepeatMode==nil)==(r.storedAlertMinutes==nil),
                  (r.storedRepeatMode != nil)==r.plan.extended,
                  (r.zoneID != nil)==r.plan.extended else{return false}
            if r.confirmedThrough != nil || r.confirmedOccurrenceCount != nil || r.nativeRepeating != nil {
                guard r.repeatMode != .once else{return false}
                if let count=r.confirmedOccurrenceCount {guard (0...8).contains(count)else{return false}}
                if r.nativeRepeating==true {guard r.confirmedThrough==nil && r.confirmedOccurrenceCount==nil else{return false}}
                else {guard let count=r.confirmedOccurrenceCount,(count==0)==(r.confirmedThrough==nil)else{return false}}
            }
            if let trigger=r.lastDeliveredTriggerAt{guard trigger.timeIntervalSince1970.isFinite,r.lastDeliveredAt != nil else{return false}}
            if let next=r.nextDueAt{
                guard r.repeatMode != .once,next.timeIntervalSince1970.isFinite,next>=r.dueAt else{return false}
            }
            guard (r.lastDeliveredAt==nil)==(r.lastDeliveredGeneration==nil),
                  (r.snoozedUntil==nil)==(r.snoozeGeneration==nil),
                  (r.snoozedUntil==nil)==(r.snoozeStatus==nil) else{return false}
            if let delivered=r.lastDeliveredAt {guard delivered.timeIntervalSince1970.isFinite,delivered.timeIntervalSince1970>0 else{return false}}
            if let snoozed=r.snoozedUntil {guard snoozed.timeIntervalSince1970.isFinite,snoozed.timeIntervalSince1970>0,
                r.snoozeStatus.map({[PaperReminderStatus.pending,.scheduled,.failed].contains($0)})==true else{return false}}
            if r.status == .staged{return r.draftID != nil && r.noteID == nil && !r.acknowledged && r.failure==nil && r.lastDeliveredAt==nil && r.snoozeGeneration==nil}
            guard r.noteID != nil, !r.acknowledged || r.lastDeliveredAt != nil || r.status == .delivered || r.status == .canceled else{return false}
            if r.status == .failed || r.status == .expired {return r.failure.map{!$0.isEmpty && $0.utf16.count<=200} ?? false}
            return r.failure==nil
        }
    }
    private func readLocked()throws->[PaperReminder] {
        let data:Data
        do{
            guard let actual=try readPrivateRegularFile(url,maximumBytes:Self.maxBytes) else{return []}
            data=actual
        }catch{throw PaperReminderError.unreadable}
        return try decodeRows(data)
    }
    private func decodeRows(_ data:Data)throws->[PaperReminder]{
        do{
            try validateStrictPrivateJSON(data)
            let value=try JSONDecoder().decode(Document.self,from:data)
            guard [1,2].contains(value.version),valid(value.reminders),
                  value.version==2 || !value.reminders.contains(where:{$0.extended}) else{throw PaperReminderError.unreadable}
            return value.reminders
        }catch{throw PaperReminderError.unreadable}
    }
    private func writeLocked(_ rows:[PaperReminder])throws{
        guard rows.count<=Self.maxRows else{throw PaperReminderError.limit}
        guard valid(rows) else{throw PaperReminderError.invalidTransition}
        let data=try JSONEncoder().encode(Document(version:rows.contains(where:{$0.extended}) ? 2:1,reminders:rows))
        guard data.count<=Self.maxBytes else{throw PaperReminderError.limit}
        guard try decodeRows(data)==rows else{throw PaperReminderError.unreadable}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    private func mutate<T>(_ block:([PaperReminder])throws->([PaperReminder],T))throws->T {
        try locked{
            let before=try readLocked()
            let (after,value)=try block(before)
            if after != before{try writeLocked(after)}
            return value
        }
    }
    func list()throws->[PaperReminder]{
        try locked{try readLocked().sorted{a,b in a.dueAt==b.dueAt ? a.id.uuidString<b.id.uuidString:a.dueAt<b.dueAt}}
    }
    func staged(draftID:UUID)throws->PaperReminder?{try list().first{$0.status == .staged && $0.draftID==draftID}}
    func stage(draftID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false,
               repeatMode:PaperReminderRepeat = .once,alertMinutes:Int=0,zoneID:String=TimeZone.current.identifier)throws->PaperReminder{
        try mutate{rows in
            let plan=PaperReminderPlan(dueAt:dueAt,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)
            guard plan.valid else{throw PaperReminderError.invalidTime}
            let current=rows.first{$0.status == .staged && $0.draftID==draftID}
            if checkExpected && current != expected{throw PaperReminderError.stale}
            if let current,current.plan==plan{return (rows,current)}
            guard dueAt>now(),let next=plan.next(after:now()),next.dueAt==dueAt else{throw PaperReminderError.invalidTime}
            var row=PaperReminder(id:newID(),draftID:draftID,noteID:nil,dueAt:dueAt,status:.staged,generation:newID())
            row.configure(plan,next:next)
            return (rows.filter{!($0.status == .staged && $0.draftID==draftID)}+[row],row)
        }
    }
    func cancelDraft(draftID:UUID,expected:PaperReminder?=nil,checkExpected:Bool=false)throws{
        try mutate{rows in
            let current=rows.first{$0.status == .staged && $0.draftID==draftID}
            if checkExpected && current != expected{throw PaperReminderError.stale}
            return (rows.filter{!($0.status == .staged && $0.draftID==draftID)},())
        }
    }
    private func canceled(_ r:PaperReminder)->PaperReminder{
        var next=r;next.status = .canceled;next.acknowledged=true;next.failure=nil
        next.confirmedThrough=nil;next.confirmedOccurrenceCount=nil;next.nativeRepeating=nil
        // Retain the exact request generation for cancel/restart cleanup;
        // status alone invalidates its stale OS callbacks.
        return next
    }
    private func pending(_ r:PaperReminder,noteID:UUID)->PaperReminder{
        var next=r;next.noteID=noteID;next.acknowledged=false;next.generation=newID()
        if let occurrence=r.plan.next(after:now()){next.status = .pending;next.failure=nil;next.configure(r.plan,next:occurrence)}
        else{next.status = .expired;next.failure="The chosen time passed before scheduling"}
        return next
    }
    /// Call only after the native adapter verified a real saved note.
    func promote(draftID:UUID,noteID:UUID)throws->PaperReminderPromotion?{
        try mutate{rows in
            guard let staged=rows.first(where:{$0.status == .staged && $0.draftID==draftID}) else{
                let existing=rows.first{$0.draftID==draftID && $0.noteID==noteID && $0.status != .canceled}
                return (rows,existing.map{PaperReminderPromotion(current:$0,replaced:[])})
            }
            let replaced=rows.filter{$0.noteID==noteID && $0.status != .canceled}
            let current=pending(staged,noteID:noteID),ids=Set(replaced.map(\.id))
            let updated=rows.map{if $0.id==staged.id{return current};if ids.contains($0.id){return canceled($0)};return $0}
            return (updated,PaperReminderPromotion(current:current,replaced:replaced))
        }
    }
    func createSaved(noteID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false,
                     repeatMode:PaperReminderRepeat = .once,alertMinutes:Int=0,zoneID:String=TimeZone.current.identifier)throws->PaperReminderPromotion{
        try mutate{rows in
            let plan=PaperReminderPlan(dueAt:dueAt,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)
            guard plan.valid else{throw PaperReminderError.invalidTime}
            let replaced=rows.filter{$0.noteID==noteID && $0.status != .canceled}
            let current=replaced.first
            if checkExpected && current != expected{throw PaperReminderError.stale}
            if let current,current.plan==plan{return (rows,PaperReminderPromotion(current:current,replaced:[]))}
            guard dueAt>now(),let next=plan.next(after:now()),next.dueAt==dueAt else{throw PaperReminderError.invalidTime}
            let ids=Set(replaced.map(\.id))
            var r=PaperReminder(id:newID(),draftID:nil,noteID:noteID,dueAt:dueAt,status:.pending,generation:newID())
            r.configure(plan,next:next)
            return (rows.map{ids.contains($0.id) ? canceled($0):$0}+[r],PaperReminderPromotion(current:r,replaced:replaced))
        }
    }
    func cancel(id:UUID,expected:PaperReminder?=nil,checkExpected:Bool=false)throws->PaperReminder?{
        try mutate{rows in
            let current=rows.first{$0.id==id && $0.status != .canceled}
            if checkExpected && current != expected{throw PaperReminderError.stale}
            guard let row=current else{return (rows,nil)}
            if row.status == .staged{return (rows.filter{$0.id != id},row)}
            return (rows.map{$0.id==id ? canceled($0):$0},row)
        }
    }
    func cancelNote(noteID:UUID)throws->[PaperReminder]{
        try mutate{rows in
            let target=rows.filter{$0.noteID==noteID && $0.status != .canceled},ids=Set(target.map(\.id))
            return (rows.map{ids.contains($0.id) ? canceled($0):$0},target)
        }
    }
    func retry(id:UUID,expectedGeneration:UUID?=nil)throws->PaperReminder{
        try mutate{rows in
            guard var row=rows.first(where:{$0.id==id && $0.status == .failed && (expectedGeneration==nil || $0.generation==expectedGeneration)}) else{throw PaperReminderError.stale}
            guard let occurrence=row.plan.next(after:now()) else{throw PaperReminderError.invalidTime}
            row.status = .pending;row.failure=nil;row.generation=newID();row.configure(row.plan,next:occurrence)
            row.confirmedThrough=nil;row.confirmedOccurrenceCount=nil;row.nativeRepeating=nil
            return (rows.map{$0.id==id ? row:$0},row)
        }
    }
    /// Exact state/generation compare-and-swap; no inferred delivery and no
    /// canceled/replaced requests can publish a later callback.
    func transition(id:UUID,generation:UUID,from:Set<PaperReminderStatus>,to:PaperReminderStatus,failure:String?=nil)throws->PaperReminder?{
        try mutate{rows in
            guard var row=rows.first(where:{$0.id==id && $0.generation==generation && from.contains($0.status)}) else{return (rows,nil)}
            let allowed:Set<PaperReminderStatus>
            switch row.status{
            case .pending:allowed=[.scheduled,.failed,.expired]
            case .scheduled:allowed=[.delivered,.failed,.expired]
            default:allowed=[]
            }
            guard allowed.contains(to) else{throw PaperReminderError.invalidTransition}
            if to == .failed || to == .expired{
                guard let failure,!failure.isEmpty,failure.utf16.count<=200 else{throw PaperReminderError.invalidTransition}
                row.failure=failure
                row.confirmedThrough=nil;row.confirmedOccurrenceCount=nil;row.nativeRepeating=nil
            }else{guard failure==nil else{throw PaperReminderError.invalidTransition};row.failure=nil}
            row.status=to;if row.lastDeliveredAt==nil{row.acknowledged=false}
            return (rows.map{$0.id==id ? row:$0},row)
        }
    }
    func advance(id:UUID,generation:UUID,after:Date,keepGeneration:Bool=false)throws->PaperReminder?{
        try mutate{rows in
            guard var r=rows.first(where:{$0.id==id && $0.generation==generation && $0.repeatMode != .once && [.pending,.scheduled].contains($0.status)}),
                  let next=r.plan.next(after:after) else{return (rows,nil)}
            if next.dueAt==(r.nextDueAt ?? r.dueAt){return (rows,r)}
            r.nextDueAt=next.dueAt;if !keepGeneration{r.status = .pending}
            if !keepGeneration{r.generation=newID()}
            return (rows.map{$0.id==id ? r:$0},r)
        }
    }
    /// Actual OS request/date evidence, never the mere elapsed due time.
    func delivered(id:UUID,generation:UUID,observedAt:Date,keepGeneration:Bool=false,occurrenceTrigger:Date?=nil)throws->PaperReminder?{
        try mutate{rows in
            guard var r=rows.first(where:{$0.id==id && $0.status != .canceled && $0.status != .staged})else{return (rows,nil)}
            let snoozed=r.snoozeGeneration==generation && r.snoozeStatus == .scheduled
            let regular=r.generation==generation && [.pending,.scheduled].contains(r.status)
            guard snoozed || regular,observedAt.timeIntervalSince1970.isFinite,observedAt.timeIntervalSince1970>0 else{return (rows,nil)}
            if let date=r.lastDeliveredAt,date>=observedAt{return (rows,r)}
            if snoozed {guard let time=r.snoozedUntil,observedAt>=time else{return (rows,nil)}}
            else if let occurrenceTrigger,r.repeatMode != .once{
                // Absolute queued occurrence ID proves its intended event
                // independently of a newer pending recurrence.
                guard let occurrence=r.plan.next(after:occurrenceTrigger.addingTimeInterval(-0.001)),
                      abs(occurrence.triggerAt.timeIntervalSince(occurrenceTrigger))<=0.001,
                      observedAt>=occurrenceTrigger else{return (rows,nil)}
            }else if observedAt<r.triggerAt{return (rows,nil)}
            r.acknowledged=false
            if snoozed{
                r.lastDeliveredAt=observedAt;r.lastDeliveredGeneration=generation;r.lastDeliveredTriggerAt=nil
                r.snoozedUntil=nil;r.snoozeGeneration=nil;r.snoozeStatus=nil
            }else if r.repeatMode == .once{
                if r.extended{r.lastDeliveredAt=observedAt;r.lastDeliveredGeneration=generation}
                r.status = .delivered
            }else{
                guard let next=r.plan.next(after:max(observedAt,now()))else{return (rows,nil)}
                r.lastDeliveredAt=observedAt;r.lastDeliveredGeneration=generation;r.lastDeliveredTriggerAt=occurrenceTrigger;r.nextDueAt=next.dueAt
                r.status=keepGeneration ? .scheduled:.pending;r.failure=nil
                if !keepGeneration{r.generation=newID()}
            }
            return (rows.map{$0.id==id ? r:$0},r)
        }
    }
    func snooze(id:UUID,expectedGeneration:UUID,until:Date,expected:PaperReminder?=nil,checkExpected:Bool=false)throws->PaperReminder{
        try mutate{rows in
            guard var r=rows.first(where:{$0.id==id && $0.status != .canceled &&
                ($0.generation==expectedGeneration || $0.lastDeliveredGeneration==expectedGeneration) &&
                ($0.status == .delivered || $0.lastDeliveredAt != nil)})else{throw PaperReminderError.stale}
            if checkExpected && r != expected{throw PaperReminderError.stale}
            guard until.timeIntervalSince1970.isFinite,until>now()else{throw PaperReminderError.invalidTime}
            r.snoozedUntil=until;r.snoozeGeneration=newID();r.snoozeStatus = .pending
            return (rows.map{$0.id==id ? r:$0},r)
        }
    }
    func settleSnooze(id:UUID,generation:UUID,accepted:Bool)throws->PaperReminder?{
        try mutate{rows in
            guard var r=rows.first(where:{$0.id==id && $0.snoozeGeneration==generation && $0.status != .canceled &&
                ($0.snoozeStatus == .pending || $0.snoozeStatus == .scheduled)})else{return (rows,nil)}
            r.snoozeStatus=accepted ? .scheduled:.failed
            return (rows.map{$0.id==id ? r:$0},r)
        }
    }
    /// Only after actual native pending request enumeration. A finite queue
    /// receipt never means that the entire recurrence is scheduled someday.
    func confirmRecurrence(id:UUID,generation:UUID,count:Int,through:Date?,repeating:Bool=false)throws->PaperReminder?{
        try mutate{rows in
            guard var r=rows.first(where:{$0.id==id && $0.generation==generation && $0.repeatMode != .once && [.pending,.scheduled].contains($0.status)})else{return (rows,nil)}
            guard (0...8).contains(count),repeating ? (count==1 && through==nil):((count==0)==(through==nil)) else{throw PaperReminderError.invalidTransition}
            r.nativeRepeating=repeating ? true:nil
            r.confirmedThrough=through;r.confirmedOccurrenceCount=repeating ? nil:count
            if count>0{r.status = .scheduled;r.failure=nil}
            return (rows.map{$0.id==id ? r:$0},r)
        }
    }
    func acknowledge(id:UUID,expectedGeneration:UUID?=nil,expectedDeliveredAt:Date?=nil)throws->Bool{
        try mutate{rows in
            guard var row=rows.first(where:{$0.id==id && $0.status != .canceled &&
                ($0.status == .delivered || $0.lastDeliveredAt != nil) &&
                (expectedGeneration==nil || $0.receiptGeneration==expectedGeneration) &&
                (expectedDeliveredAt==nil || $0.lastDeliveredAt==expectedDeliveredAt)})else{return (rows,false)}
            row.acknowledged=true
            return (rows.map{$0.id==id ? row:$0},true)
        }
    }
}
