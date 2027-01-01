import Foundation
struct PaperDeskManual:Codable,Equatable,Sendable{
 var label="",value="",detail=""
 var valid:Bool{[(label,64),(value,200),(detail,120)].allSatisfy{s,n in s.utf16.count<=n && !s.unicodeScalars.contains{$0.properties.generalCategory == .control}}}
}
/// Match the paired widget display boundary: complete extended graphemes,
/// not bytes or UTF-16 code units. Manual storage limits remain UTF-16 units.
func paperCompanionExcerptText(_ text:String)->String{
 String(text.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").prefix(200))
}
func paperCompanionDesk(_ row:PaperStyleRow,book:NotesSnapshot?,config c:PaperDeskConfig,now:Date,zone:TimeZone,actualDraftWords:Int?=nil,allowExcerpt:Bool=false,manual:PaperDeskManual?=nil)->PaperDeskCard?{
 guard !PaperAuthoredGeometry.slots(row.id).isEmpty,let pp=row.purpose,pp.hasPrefix("authored-") else{return nil};let p=String(pp.dropFirst(9))
 var cal=Calendar(identifier:.gregorian);cal.timeZone=zone;let day=cal.startOfDay(for:now);let m=manual.flatMap{$0.valid ? $0:nil}
 func trim(_ x:String)->String{x.trimmingCharacters(in:.whitespacesAndNewlines)}
 func filled(_ s:String?,_ def:String)->String{let t=trim(s ?? "");return t.isEmpty ? def:t}
 func card(_ h:String,_ v:String,_ d:String,_ a:String,_ o:String?=nil)->PaperDeskCard{.init(heading:h,metric:v,detail:d,action:.init(kind:a,owner:o))}
 func iso(_ d:Date)->String{let x=cal.dateComponents([.year,.month,.day],from:d);return String(format:"%04d-%02d-%02d",x.year!,x.month!,x.day!)}
 switch p{
 case "manual-source":return card(filled(m?.label,row.category),filled(m?.value,"Not set"),trim(m?.detail ?? ""),"configure-manual")
 case "civil-today":let f=DateFormatter();f.locale=Locale(identifier:"en_GB");f.calendar=cal;f.timeZone=zone;f.dateFormat="EEE";let h=f.string(from:day);f.dateFormat="MMMM";return card(h,"\(cal.component(.day,from:day))",f.string(from:day),"recent-notes")
 case "actual-draft-count":return card("Draft",actualDraftWords.flatMap{$0>=0 ? String($0):nil} ?? "—","words","draft-desk")
 case "selected-countdown":
  guard let parts=c.targetDay,let y=parts.year,let mo=parts.month,let d=parts.day else{return card("Countdown","Set date","No deadline","configure-countdown")};let dc=DateComponents(year:y,month:mo,day:d);guard dc.isValidDate(in:cal),let tar=cal.date(from:dc),let n=cal.dateComponents([.day],from:day,to:tar).day else{return card("Countdown","Set date","No valid date","configure-countdown")};let u=abs(n)==1 ? "day":"days";return card("Countdown",n==0 ? "Today":n>0 ? "\(n) \(u)":"\(-n) \(u) ago",filled(m?.label,iso(tar)),"configure-countdown")
 default:break
 }
 guard let book else{return card(row.category,"Unavailable","Notebook could not be read","retry")};let active=book.notes.filter{!$0.archived}.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt>$1.updatedAt}
 func preview(_ n:Note?)->String{guard let n else{return "—"};guard allowExcerpt else{return "Content hidden"};return paperCompanionExcerptText(visibleNoteBody(n))}
 let pinned:Note?;if let target=c.noteID{pinned=active.first{$0.id==target}}else{pinned=active.first{$0.pinned}}
 switch p{
 case "pinned-excerpt","latest-excerpt","pinned-note":
  let a=p=="latest-excerpt" ? active.first:pinned, ex=preview(a),words=ex.split(separator:" ");let v=p=="pinned-note" ? ex:words.prefix(2).joined(separator:" "),d=p=="pinned-note" ? a.map{iso($0.updatedAt)} ?? "Empty":words.dropFirst(2).joined(separator:" ");return card(row.category,v,d,a==nil ? (p=="latest-excerpt" ? "choose-note":"choose-pinned"):"note",a?.id.uuidString.lowercased())
 case "active-archived-notes":return card("Notebook","\(active.count)","\(book.notes.count-active.count) archived","all-active-notes")
 case "starred-notes":let fav=active.filter(\.favorite);return card("Starred notes","\(fav.count)",fav.isEmpty ? "Star a note":preview(fav.first),"favorites")
 case "task-inbox","task-pinboard":
  let open=active.filter{$0.kind == .checklist}.flatMap{n in n.body.components(separatedBy:"\n").compactMap(RichTextCore.parseTaskLine).filter{!$0.checked}.map{(n.id,$0.text)}}
  if p=="task-inbox"{return card("Inbox","\(open.count)","","choose-checklist")}
  let lines=open.prefix(2).map{allowExcerpt ? $0.1:"Content hidden"};return card("Tasks",lines.first ?? "—",lines.dropFirst().first ?? "",open.isEmpty ? "choose-checklist":"note",open.first?.0.uuidString.lowercased())
 case "visible-questions","visible-links","mean-length":
  let vals=active.map(visibleNoteBody)
  if p=="mean-length"{let total=vals.reduce(0){$0+trim($1).unicodeScalars.count};return card("Mean length",vals.isEmpty ? "0":String(Int((Double(total)/Double(vals.count)).rounded())),"characters","all-active-notes")}
  let u=try! NSRegularExpression(pattern:#"https?://[^\s]+"#,options:.caseInsensitive),q=try! NSRegularExpression(pattern:"[?？]+")
  let n=vals.reduce(0){sum,s in let range=NSRange(s.startIndex...,in:s);if p=="visible-links"{return sum+u.numberOfMatches(in:s,range:range)};let plain=u.stringByReplacingMatches(in:s,range:range,withTemplate:"");return sum+q.numberOfMatches(in:plain,range:NSRange(plain.startIndex...,in:plain))}
  return p=="visible-links" ? card("Web links","\(n)","collected","all-active-notes"):card("Questions","\(n)","in your notes","all-active-notes")
 default:return nil
 }
}
