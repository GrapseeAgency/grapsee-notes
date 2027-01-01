import Foundation
struct PaperDeskConfig:Equatable{
 var noteID:UUID?,folderID:String?,targetDay:DateComponents?,focusUntil:Date?,revealTitle=false
}
struct PaperDeskAction:Equatable{let kind:String,owner:String?}
struct PaperDeskCard:Equatable{let heading:String,metric:String,detail:String,action:PaperDeskAction}
/// Recompute this projection (and compare owner and style digest) on tap before native routing.
func paperStyleDesk(_ row:PaperStyleRow,book:NotesSnapshot?,reminders:[PaperReminder]?,config c:PaperDeskConfig,now:Date,zone:TimeZone)->PaperDeskCard?{
 guard row.role=="widget" else{return nil}
 var cal=Calendar(identifier:.gregorian);cal.timeZone=zone
 let today=cal.startOfDay(for:now)
 func iso(_ d:Date)->String{let x=cal.dateComponents([.year,.month,.day],from:d);return String(format:"%04d-%02d-%02d",x.year!,x.month!,x.day!)}
 func card(_ metric:String,_ detail:String,_ kind:String,_ owner:String?=nil)->PaperDeskCard{PaperDeskCard(heading:row.category,metric:metric,detail:detail,action:PaperDeskAction(kind:kind,owner:owner))}
 func note(_ n:Note)->PaperDeskCard{card(c.revealTitle ? n.displayTitle:"Open note","Saved on this device","note",n.id.uuidString.lowercased())}
 func inaccessible()->PaperDeskCard{card("Unavailable","Notebook could not be read","retry")}
 let active=book?.notes.filter{!$0.archived},chosen=active?.first{$0.id==c.noteID}
 switch row.purpose{
 case "today-notes-and-due-reminders":guard let active else{return inaccessible()};return card("\(active.filter{cal.isDate($0.updatedAt,inSameDayAs:today)}.count) updated",iso(today),"recent-notes")
 case "draft-open-or-create":return card("Draft desk","Resume or start a private draft","draft-desk")
 case "open-real-checklist":guard active != nil else{return inaccessible()};if let n=chosen,n.kind == .checklist{return note(n)};return card("Choose a checklist","Only active checklists","choose-checklist")
 case "actual-local-month-and-dated-notes":
   guard let active else{return inaccessible()};let n=active.filter{a in a.checklistDueAt.map{cal.isDate($0,inSameDayAs:today)} ?? false}.count;return card(iso(today),"\(n) dated checklists today","dated-checklists")
 case "user-selected-reading-note","user-selected-habit-tracker","user-created-journal-entry","user-authored-daily-note":
   guard active != nil else{return inaccessible()};if let n=chosen{return note(n)};return card("Choose a note","No note selected","choose-note")
 case "user-configured-local-focus-session":
   guard let end=c.focusUntil else{return card("Set duration","No focus session","configure-focus")};let delta=end.timeIntervalSince(now);guard delta>0 else{return card("Finished","Session ended","configure-focus")};guard delta.isFinite,delta<Double(Int32.max) else{return card("Set duration","Focus duration is invalid","configure-focus")};let s=Int(delta);return card(String(format:"%d:%02d",s/60,s%60),"Time remaining","configure-focus")
 case "actual-local-reminders":
   guard let active,let reminders else{return card("Unavailable","Reminders could not be read","retry")};let ids=Set(active.map(\.id));let n=reminders.filter{r in r.status == .scheduled && r.noteID.map(ids.contains)==true}.count;return card("\(n) scheduled","On this device","reminders")
 case "user-pinned-active-note":
   guard let active else{return inaccessible()};let pinned=active.filter(\.pinned);let n:Note?;if let id=c.noteID{n=pinned.first{$0.id==id}}else{n=pinned.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt>$1.updatedAt}.first};if let n{return note(n)};return card("No pinned selection","Choose an active pinned note","choose-pinned")
 case "user-configured-target-date":
   guard let parts=c.targetDay,let y=parts.year,let m=parts.month,let d=parts.day else{return card("Set a date","No target date","configure-countdown")}
   let civil=DateComponents(year:y,month:m,day:d);guard civil.isValidDate(in:cal),let target=cal.date(from:civil),let n=cal.dateComponents([.day],from:today,to:target).day else{return card("Set a date","No valid target date","configure-countdown")};let unit=abs(n)==1 ? "day":"days";return card(n==0 ? "Today":n>0 ? "\(n) \(unit) left":"\(-n) \(unit) ago",iso(target),"configure-countdown")
 case "create-note-checklist-drawing":return card("Create","Note, checklist or drawing","quick-tools")
 case "user-selected-live-folder":
   guard let book else{return inaccessible()};guard let f=book.folders.first(where:{$0.id==c.folderID}) else{return card("Choose a folder","No available folder selected","choose-folder")};return card(c.revealTitle ? f.name:"Open folder","\(active?.filter{$0.folderId==f.id}.count ?? 0) active notes","folder",f.id)
 default:return nil
 }
}
