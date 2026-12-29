import Foundation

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
            let timestamp=r.dueAt.timeIntervalSince1970
            guard timestamp.isFinite,timestamp>0 else{return false}
            if r.status == .staged{return r.draftID != nil && r.noteID == nil && !r.acknowledged && r.failure==nil}
            guard r.noteID != nil, !r.acknowledged || r.status == .delivered || r.status == .canceled else{return false}
            if r.status == .failed || r.status == .expired {return r.failure.map{!$0.isEmpty && $0.utf16.count<=200} ?? false}
            return r.failure==nil
        }
    }
    private func readLocked()throws->[PaperReminder] {
        let fm=FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath:url.path)) != nil{throw PaperReminderError.unreadable}
        let data:Data
        do{
            let attributes=try fm.attributesOfItem(atPath:url.path)
            guard let size=attributes[.size] as? NSNumber,size.intValue<=Self.maxBytes else{throw PaperReminderError.unreadable}
            data=try Data(contentsOf:url)
        }catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            if (try? fm.destinationOfSymbolicLink(atPath:url.path)) != nil{throw PaperReminderError.unreadable}
            return []
        }catch{throw PaperReminderError.unreadable}
        do{
            let value=try JSONDecoder().decode(Document.self,from:data)
            guard value.version==1,valid(value.reminders) else{throw PaperReminderError.unreadable}
            return value.reminders
        }catch{throw PaperReminderError.unreadable}
    }
    private func writeLocked(_ rows:[PaperReminder])throws{
        guard rows.count<=Self.maxRows else{throw PaperReminderError.limit}
        guard valid(rows) else{throw PaperReminderError.invalidTransition}
        let data=try JSONEncoder().encode(Document(version:1,reminders:rows))
        guard data.count<=Self.maxBytes else{throw PaperReminderError.limit}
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
    func stage(draftID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false)throws->PaperReminder{
        try mutate{rows in
            guard dueAt.timeIntervalSince1970.isFinite,dueAt>now() else{throw PaperReminderError.invalidTime}
            let current=rows.first{$0.status == .staged && $0.draftID==draftID}
            if checkExpected && current != expected{throw PaperReminderError.stale}
            if let current,current.dueAt==dueAt{return (rows,current)}
            let row=PaperReminder(id:newID(),draftID:draftID,noteID:nil,dueAt:dueAt,status:.staged,generation:newID())
            return (rows.filter{!($0.status == .staged && $0.draftID==draftID)}+[row],row)
        }
    }
    func cancelDraft(draftID:UUID)throws{
        try mutate{rows in (rows.filter{!($0.status == .staged && $0.draftID==draftID)},())}
    }
    private func canceled(_ r:PaperReminder)->PaperReminder{
        var next=r;next.status = .canceled;next.acknowledged=true;next.failure=nil
        // Retain the exact request generation for cancel/restart cleanup;
        // status alone invalidates its stale OS callbacks.
        return next
    }
    private func pending(_ r:PaperReminder,noteID:UUID)->PaperReminder{
        var next=r;next.noteID=noteID;next.acknowledged=false;next.generation=newID()
        if r.dueAt>now(){next.status = .pending;next.failure=nil}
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
    func createSaved(noteID:UUID,dueAt:Date,expected:PaperReminder?=nil,checkExpected:Bool=false)throws->PaperReminderPromotion{
        try mutate{rows in
            guard dueAt.timeIntervalSince1970.isFinite,dueAt>now() else{throw PaperReminderError.invalidTime}
            let replaced=rows.filter{$0.noteID==noteID && $0.status != .canceled}
            let current=replaced.first
            if checkExpected && current != expected{throw PaperReminderError.stale}
            if let current,current.dueAt==dueAt{return (rows,PaperReminderPromotion(current:current,replaced:[]))}
            let ids=Set(replaced.map(\.id))
            let r=PaperReminder(id:newID(),draftID:nil,noteID:noteID,dueAt:dueAt,status:.pending,generation:newID())
            return (rows.map{ids.contains($0.id) ? canceled($0):$0}+[r],PaperReminderPromotion(current:r,replaced:replaced))
        }
    }
    func cancel(id:UUID)throws->PaperReminder?{
        try mutate{rows in
            guard let row=rows.first(where:{$0.id==id && $0.status != .canceled}) else{return (rows,nil)}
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
            guard row.dueAt>now() else{throw PaperReminderError.invalidTime}
            row.status = .pending;row.acknowledged=false;row.failure=nil;row.generation=newID()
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
            }else{guard failure==nil else{throw PaperReminderError.invalidTransition};row.failure=nil}
            row.status=to;row.acknowledged=false
            return (rows.map{$0.id==id ? row:$0},row)
        }
    }
    func acknowledge(id:UUID)throws->Bool{
        try mutate{rows in
            guard var row=rows.first(where:{$0.id==id && $0.status == .delivered})else{return (rows,false)}
            row.acknowledged=true
            return (rows.map{$0.id==id ? row:$0},true)
        }
    }
}
