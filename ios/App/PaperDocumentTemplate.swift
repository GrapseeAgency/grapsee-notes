import SwiftUI
import ImageIO

// The visual groups are shared by native preview, writer and reader. Each
// field is supplied by its owner; this layout never persists a second text copy.
enum PaperDocumentSectionStyle {
    case dayRail, numbered, metadata, section, actionLedger, ruled, memory, month, checklist, book, goal, comparison, timeline, cornell, quote, evidence, ideaCards, questionBlocks, ledger, resourceLinks, reflection
    static func resolve(_ kind:String)->Self {
        switch kind {
        case "day-section-stack": return .dayRail
        case "ordered-priority-list", "ordered-priorities", "three-numbered-gratitudes", "three-step-method": return .numbered
        case "date-and-attendees", "habit-name", "course-topic-date", "single-book-bibliography", "destination-date-fields", "today-date-strip", "event-date-location-attendance", "interview-context-date", "budget-period", "recipe-servings-prep-cook", "session-date-goal", "documents-budget-contact", "venue-schedule-supplies", "review-date-plan", "review-date-condition": return .metadata
        case "agenda-notes", "decision-log", "scope-writing", "success-criteria", "key-idea-summary", "next-inquiry-source", "decision-and-rationale", "context-constraints", "combination-link-notes", "next-action-list", "open-commitment-list", "followup-question-list", "next-week-priority-panel": return .section
        case "action-owner-due", "milestone-owner", "milestone-step-ledger", "responsibility-owner-deadline": return .actionLedger
        case "ruled-journal-entry", "ruled-followup", "recall-prompt-writing": return .ruled
        case "memory-callout", "moment-memory-card", "focus-date-callout", "wins-tally-writing": return .memory
        case "real-month-grid": return .month
        case "weekly-routine-tasks", "habit-daily-task-list", "grocery-category-task-list", "packing-departure-task-list": return .checklist
        case "editable-book-card": return .book
        case "goal-rule", "outcome-and-success-fields", "research-question-focus", "problem-prompt", "smallest-experiment", "skill-target-focus": return .goal
        case "included-excluded-comparison", "risk-mitigation-pairs", "analysis-limitations-pair", "transport-stay-pair", "expected-actual-income", "savings-target-actual", "estimated-actual-cost-fields", "two-option-tradeoff-comparison": return .comparison
        case "three-time-slot-schedule", "day-itinerary-timeline", "milestone-practice-ladder": return .timeline
        case "cornell-concept-definition-example", "cue-question-column": return .cornell
        case "passage-quote-with-page": return .quote
        case "source-date-evidence-table", "evidence-observations", "evidence-next-practice": return .evidence
        case "three-editable-idea-cards": return .ideaCards
        case "three-question-answer-blocks": return .questionBlocks
        case "expense-planned-actual-table", "editable-ingredient-quantity", "exercise-reps-duration-table": return .ledger
        case "resource-link-list": return .resourceLinks
        case "reflection", "two-prompt-reflection", "lesson-reflection", "application-reflection", "gentle-reflection", "adjustment-review", "substitution-next-time", "recovery-feel-rest", "next-session-adjustment": return .reflection
        default: return .section
        }
    }
}
struct PaperDocumentSlot: Identifiable, Equatable {
    let id: String
    let heading: Bool
}
enum PaperDocumentFieldTreatment { case body, heading, accent, ruled, table, quote }

struct PaperDocumentGroup<Field: View, Extra: View, Media: View>: View {
    let id: String
    let kind: String
    let slots: [PaperDocumentSlot]
    let p: GrapseePaperPalette
    let accent: Color
    @ViewBuilder let field: (PaperDocumentSlot,PaperDocumentFieldTreatment)->Field
    @ViewBuilder let extra: ()->Extra
    @ViewBuilder let media: ()->Media
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var style: PaperDocumentSectionStyle { .resolve(kind) }
    private var leadingHeading: PaperDocumentSlot? { slots.first.flatMap { $0.heading ? $0 : nil } }
    private var inner: [PaperDocumentSlot] { leadingHeading == nil ? slots : Array(slots.dropFirst()) }
    private var rule: some View { Rectangle().fill(p.divider).frame(height:0.7).accessibilityHidden(true) }
    @ViewBuilder private var header: some View {
        if let slot = leadingHeading { field(slot,.heading) }
    }
    private func line(_ slot:PaperDocumentSlot,_ treatment:PaperDocumentFieldTreatment)->some View {
        field(slot,slot.heading ? .heading : treatment)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
    private func groupLines(_ values:[PaperDocumentSlot],_ treatment:PaperDocumentFieldTreatment,_ ruled:Bool=false)->some View {
        VStack(alignment:.leading,spacing:5){
            ForEach(values){ slot in line(slot,treatment); if ruled {rule} }
        }
    }
    private func panel<Content:View>(_ tinted:Bool=false,@ViewBuilder _ content:()->Content)->some View {
        VStack(alignment:.leading,spacing:6){content()}
            .padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(tinted ? accent.opacity(p.dark ? 0.10 : 0.055) : Color.clear,in:RoundedRectangle(cornerRadius:10))
            .overlay{ RoundedRectangle(cornerRadius:10).strokeBorder(tinted ? accent.opacity(0.32) : p.divider,lineWidth:0.7).allowsHitTesting(false) }
    }
    @ViewBuilder private var comparison:some View {
        // Compact columns stack; no text is hidden, clipped or ellipsized.
        if !dynamicType.isAccessibilitySize && inner.count >= 2 {
            ViewThatFits(in:.horizontal){
                HStack(alignment:.top,spacing:8){
                    ForEach(Array(inner.prefix(2))){s in panel(true){line(s,.table)}.frame(minWidth:220)}
                }
                VStack(alignment:.leading,spacing:6){ForEach(Array(inner.prefix(2))){s in panel(true){line(s,.table)}}}
            }
            groupLines(Array(inner.dropFirst(2)),.body)
        }else{ForEach(inner){s in panel(true){line(s,.table)}}}
    }
    @ViewBuilder private var section:some View {
        switch style {
        case .dayRail:
            ForEach(slots){slot in
                HStack(alignment:.top,spacing:9){
                    Capsule().fill(p.blue).frame(width:3,height:32).accessibilityHidden(true)
                    VStack(alignment:.leading){line(slot,.accent);rule}
                }
            }
        case .numbered,.resourceLinks: header; groupLines(inner,.body,true)
        case .metadata: header; groupLines(inner,.table,true)
        case .section: header; if leadingHeading != nil {Rectangle().fill(accent).frame(width:31,height:1.2).accessibilityHidden(true)}; groupLines(inner,.body)
        case .actionLedger,.evidence,.ledger: panel{ header; groupLines(inner,.table,true) }
        case .ruled,.reflection: header; groupLines(inner,.ruled,true)
        case .memory: panel(true){header;groupLines(inner,.ruled)}
        case .month,.checklist: groupLines(slots,.body)
        case .book: panel{
            if dynamicType.isAccessibilitySize{media();header;groupLines(inner,.body);extra()}
            else{HStack(alignment:.top,spacing:9){media();VStack(alignment:.leading,spacing:4){header;groupLines(inner,.body);extra()}}}
        }
        case .goal: header; Rectangle().fill(accent).frame(width:44,height:2).accessibilityHidden(true);groupLines(inner,.ruled,true)
        case .comparison: header;comparison
        case .timeline:
            header
            ForEach(inner){s in
                HStack(alignment:.top,spacing:9){
                    VStack(spacing:0){ Circle().fill(accent).frame(width:9,height:9);Rectangle().fill(accent.opacity(0.35)).frame(width:1,height:28) }.padding(.top,12).accessibilityHidden(true)
                    VStack(alignment:.leading){line(s,.body);rule}
                }
            }
        case .cornell:
            header
            if !dynamicType.isAccessibilitySize,let first=inner.first,inner.count>1 {
                ViewThatFits(in:.horizontal){
                    HStack(alignment:.top,spacing:8){
                        panel(true){line(first,.table)}.frame(minWidth:180)
                        panel{groupLines(Array(inner.dropFirst()),.ruled,true)}.frame(minWidth:260)
                    }
                    panel{groupLines(inner,.ruled,true)}
                }
            }else{panel{groupLines(inner,.ruled,true)}}
        case .quote:
            header
            HStack(alignment:.top,spacing:9){Rectangle().fill(accent).frame(width:3,height:38).accessibilityHidden(true);groupLines(inner,.quote,true)}
        case .ideaCards: header;ForEach(inner){s in panel(true){line(s,.body)}}
        case .questionBlocks: header;ForEach(inner){s in panel{line(s,.ruled)}}
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:6){section;if style != .book {media();extra()}}
            .frame(maxWidth:.infinity,alignment:.leading).accessibilityIdentifier("paper-template-group-"+id)
    }
}

// ISO wire keys are intentionally independent from the display locale and
// today's time zone. The frozen month comes from the presented document.
struct PaperDocumentMonthValue: Equatable {
    let year: Int
    let month: Int
    init?(year:Int,month:Int){
        guard (1...9999).contains(year),(1...12).contains(month) else{return nil}
        self.year=year;self.month=month
    }
    init?(_ iso:String){
        let bytes=Array(iso.utf8)
        guard bytes.count == 7,bytes[4] == 45,bytes.enumerated().allSatisfy({$0.offset==4 || (48...57).contains($0.element)}),
              let y=Int(iso.prefix(4)),let m=Int(iso.suffix(2)) else{return nil}
        self.init(year:y,month:m)
    }
    var iso:String {String(format:"%04d-%02d",year,month)}
    private var leap:Bool {year%4==0 && (year%100 != 0 || year%400==0)}
    var length:Int { [31,leap ? 29 : 28,31,30,31,30,31,31,30,31,30,31][month-1] }
    // Gregorian CE 1-01-01 is Monday. Do not use Foundation Calendar
    // cutover defaults (historical October 1582 otherwise has missing days).
    var preceding:Int {
        let y=year-1
        let cumulative=[0,31,59,90,120,151,181,212,243,273,304,334][month-1]
        return (365*y+y/4-y/100+y/400+cumulative+(leap && month>2 ? 1:0))%7
    }
    var cells:[Int?] {
        let filled=Array(repeating:Int?.none,count:preceding)+(1...length).map(Optional.some)
        return filled+Array(repeating:nil,count:(7-filled.count%7)%7)
    }
    func adjacent(_ delta:Int)->Self?{
        guard delta == -1 || delta == 1 else{return nil}
        let index=(year-1)*12+month-1+delta
        guard index >= 0 && index < 9999*12 else{return nil}
        return Self(year:index/12+1,month:index%12+1)
    }
    func dateKey(_ day:Int)->String? {
        guard (1...length).contains(day) else{return nil}
        return iso+"-"+String(format:"%02d",day)
    }
}

struct PaperDocumentMonthGrid: View {
    let id:String
    let month:PaperDocumentMonthValue
    let completed:Set<String>
    let p:GrapseePaperPalette
    let onMonth:((String)->Void)?
    let onDate:((String)->Void)?
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo:.body) private var cell:CGFloat = 44
    private var names:DateFormatter {
        let formatter=DateFormatter();formatter.locale=locale;formatter.calendar=Calendar(identifier:.gregorian)
        return formatter
    }
    private var monthName:String{names.standaloneMonthSymbols[month.month-1]+" "+String(month.year)}
    private var days:[String]{let n=names.shortStandaloneWeekdaySymbols;return Array(n.dropFirst())+[n[0]]}
    private func arrow(_ delta:Int,_ icon:String,_ label:String,_ action:@escaping (String)->Void)->some View{
        Button{if let target=month.adjacent(delta){action(target.iso)}}label:{
            GrapseePaperIcon(name:icon,size:18,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(month.adjacent(delta)==nil).accessibilityLabel(label)
    }
    @ViewBuilder private func dayCell(_ day:Int) -> some View {
        if let key=month.dateKey(day){
            let isDone=completed.contains(key)
            let label=Text(String(day)).font(GrapseePaperTypography.font(13,bold:true))
                .foregroundStyle(isDone ? (p.dark ? p.background:p.onPrimary):p.text)
                .frame(width:max(44,cell)*0.72,height:max(44,cell)*0.72)
                .background(isDone ? p.destructive:p.fill,in:Circle())
                .frame(width:max(44,cell),height:max(44,cell)).contentShape(Rectangle())
            if let onDate{
                Button{onDate(key)}label:{label}.buttonStyle(.plain).accessibilityLabel(monthName+", "+String(day))
                    .accessibilityValue(isDone ? "Completed":"Not completed").accessibilityAddTraits(isDone ? .isSelected:[])
                    .accessibilityIdentifier("paper-template-date-"+id+"-"+key)
            }else{label.accessibilityLabel(monthName+", "+String(day)).accessibilityValue(isDone ? "Completed":"Not completed")}
        }
    }
    private var grid:some View{
        VStack(alignment:.leading,spacing:2){
            HStack(spacing:0){ForEach(Array(days.enumerated()),id:\.offset){entry in
                Text(entry.element).font(GrapseePaperTypography.font(11.5,bold:true)).foregroundStyle(p.secondary)
                    .frame(width:max(44,cell),height:26)
            }}.accessibilityHidden(true)
            let cells=month.cells
            ForEach(0..<(cells.count/7),id:\.self){row in HStack(spacing:0){
                ForEach(0..<7,id:\.self){col in
                    if let day=cells[row*7+col]{dayCell(day)}else{Color.clear.frame(width:max(44,cell),height:max(44,cell)).accessibilityHidden(true)}
                }
            }}
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:5){
            HStack{
                if let onMonth{arrow(-1,"ChevronLeft","Previous month",onMonth)}
                Text(monthName).font(GrapseePaperTypography.font(17,bold:true)).foregroundStyle(p.text).frame(maxWidth:.infinity)
                if let onMonth{arrow(1,"ChevronRight","Next month",onMonth)}
            }
            ViewThatFits(in:.horizontal){grid.fixedSize(horizontal:true,vertical:false);ScrollView(.horizontal){grid}}
            let done=(1...month.length).compactMap(month.dateKey).filter(completed.contains).count
            Text("\(done) of \(month.length) completed").font(GrapseePaperTypography.font(12.5)).foregroundStyle(p.secondary)
        }.accessibilityElement(children:.contain).accessibilityIdentifier("paper-template-month-"+id)
    }
}

struct PaperDocumentRating:View {
    let id:String
    let rating:Int?
    let p:GrapseePaperPalette
    let change:((Int?)->Void)?
    private func star(_ value:Int)->some View{
        GrapseePaperIcon(name:"Star",size:21,color:p.amber,fill:(rating ?? 0)>=value ? p.amber:nil)
            .foregroundStyle(p.amber).frame(width:44,height:44).contentShape(Rectangle())
    }
    private var stars:some View{
        HStack(spacing:0){
            ForEach(1...5,id:\.self){value in
                if let change{
                    Button{change(value)}label:{star(value)}.buttonStyle(.plain)
                        .accessibilityLabel("\(value) of 5 stars").accessibilityAddTraits(rating==value ? .isSelected:[])
                        .accessibilityIdentifier("paper-template-rating-"+id+"-"+String(value))
                }else{star(value).accessibilityHidden(true)}
            }
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:1){
            ViewThatFits(in:.horizontal){stars.fixedSize();ScrollView(.horizontal){stars}}
            if let change, rating != nil {
                Button("Clear rating"){change(nil)}.font(GrapseePaperTypography.font(13)).foregroundStyle(p.action)
                    .frame(minHeight:44).accessibilityIdentifier("paper-template-rating-clear-"+id)
            }else{Text(rating.map{"\($0) of 5 stars"} ?? "Unrated").font(GrapseePaperTypography.font(13)).foregroundStyle(p.secondary)}
        }.accessibilityElement(children:.contain).accessibilityIdentifier("paper-template-rating-"+id)
    }
}

/// A single group traversal for both modes: live controls (writer) or inert
/// values (reader/preview). All strings come from the canonical user body.
func paperDocumentAccent(_ model:PaperTemplatePresentation,_ palette:GrapseePaperPalette)->Color{
        if model.templateId=="paper-weekly-planner"{return palette.blue}
        if model.templateId=="paper-meeting-notes"{return palette.mint}
        guard let d=PaperDocumentTemplates.resolve(model),d.accent.count==2 else{return palette.action}
        let hex=d.accent[palette.dark ? 1:0]
        guard hex.count==7,hex.first=="#",let rgb=UInt32(hex.dropFirst(),radix:16) else{return palette.action}
        return Color(.sRGB,red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
    }

struct PaperDocumentProjection<Field:View>:View {
    let model:PaperTemplatePresentation
    let text:String
    let palette:GrapseePaperPalette
    let onMetadata:((PaperTemplatePresentation)->Void)?
    var visuals:[PaperInlineVisual]?=nil
    @ViewBuilder let field:(PaperTemplateField,NSRange,String,PaperDocumentFieldTreatment)->Field

    private var accent:Color{paperDocumentAccent(model,palette)}
    private func change(_ f:(inout PaperTemplatePresentation)->Void){
        guard let onMetadata else{return};var copy=model;f(&copy)
        if copy != model,copy.isValid(body:text){onMetadata(copy)}
    }
    @ViewBuilder private func extras(_ g:PaperTemplateGroup)->some View{
        if g.kind=="real-month-grid",let month=model.selectedMonth.flatMap(PaperDocumentMonthValue.init){
            PaperDocumentMonthGrid(id:g.id,month:month,completed:Set(model.completedDates),p:palette,
                onMonth:onMetadata==nil ? nil : {next in change{$0.selectedMonth=next}},
                onDate:onMetadata==nil ? nil : {date in change{p in var dates=Set(p.completedDates)
                    if dates.contains(date){dates.remove(date)}else{dates.insert(date)};p.completedDates=dates.sorted()}})
        }else if g.kind=="editable-book-card"{
            PaperDocumentRating(id:g.id,rating:model.ratings[g.id],p:palette,
                change:onMetadata==nil ? nil : {rating in change{$0.ratings[g.id]=rating}})
        }
    }
    @ViewBuilder private func pictures(_ g:PaperTemplateGroup)->some View{
        ForEach(PaperDocumentMedia.slots(model.templateId,group:g.key).filter{$0 != "k8"},id:\.self){slot in
            let hidden=model.hiddenDefaultMedia.contains(slot)
            let title=PaperDocumentMedia.description(slot)
            if !hidden{
                HStack{
                    Image(PaperDocumentMedia.asset(slot,dark:palette.dark)).resizable().scaledToFit()
                        .frame(width:g.kind=="editable-book-card" ? 40:64,height:g.kind=="editable-book-card" ? 50:62)
                        .opacity(PaperDocumentMedia.opacity(slot,dark:palette.dark)).accessibilityLabel(title)
                    if onMetadata != nil{
                        Button{change{m in m.hiddenDefaultMedia=Array(Set(m.hiddenDefaultMedia+[slot])).sorted()}}label:{
                            GrapseePaperIcon(name:"X",size:17,color:palette.secondary).frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel("Remove "+title).accessibilityIdentifier("paper-template-art-remove-"+slot)
                    }
                }
            }else if onMetadata != nil{
                Button("Restore "+title){change{$0.hiddenDefaultMedia.removeAll(where:{$0==slot})}}
                    .font(GrapseePaperTypography.font(13)).frame(minHeight:44).foregroundStyle(palette.action)
            }
        }
    }
    private func group(_ g:PaperTemplateGroup,ranges:[String:NSRange])->some View{
        let byID=Dictionary(uniqueKeysWithValues:g.fields.map{($0.id,$0)})
        return PaperDocumentGroup(id:g.id,kind:g.kind,slots:g.fields.map{PaperDocumentSlot(id:$0.id,heading:$0.kind=="heading")},
            p:palette,accent:accent,field:{slot,style in
                if let f=byID[slot.id],let range=ranges[slot.id]{
                    field(f,range,(text as NSString).substring(with:range),style)
                    ForEach(paperVisuals(at:"field",id:f.id,items:visuals,model:model),id:\.id){item in PaperPortableVisualView(visual:item.visual)}
                }
            },extra:{extras(g);ForEach(paperVisuals(at:"group",id:g.id,items:visuals,model:model),id:\.id){item in PaperPortableVisualView(visual:item.visual)}},media:{pictures(g)})
    }
    var body:some View{
        if let ranges=model.fieldRanges(body:text){
            LazyVStack(alignment:.leading,spacing:16){ForEach(model.groups,id:\.id){g in group(g,ranges:ranges)}}
        }else{
            // Never classify arbitrary rewritten user text as old labeled
            // fields. Keep date and rating values visible even after detaching.
            VStack(alignment:.leading,spacing:10){
                Text(text).textSelection(.enabled)
                ForEach(model.groups,id:\.id){g in pictures(g);extras(g)}
            }
        }
    }
}

enum PaperDocumentMedia {
    static func slots(_ template:String,group:String)->[String]{
        switch (template,group){
        case ("paper-daily-journal","today"):return ["k8"]
        case ("paper-habit-tracker","habit"):return ["p3"]
        case ("paper-reading-log","reading-entry-one"):return ["crop0L"]
        case ("paper-reading-log","reading-entry-two"):return ["p4"]
        case ("paper-reading-log","reading-entry-three"):return ["p5"]
        case ("gratitude-journal","section-3"):return ["p8"]
        case ("recipe","section-1"):return ["p11"]
        default:return []
        }
    }
    static func asset(_ slot:String,dark:Bool)->String{
        switch slot{case "crop0L":return dark ? "paper_crop0d":"paper_crop0l"
        case "p4","p5":return "paper_"+slot+"_document"
        default:return "paper_"+slot.lowercased()}
    }
    static func opacity(_ slot:String,dark:Bool)->Double{
        guard dark else{return 1}
        switch slot{case "k8":return 0.93;case "p3","p4","p5":return 0.87;default:return 1}
    }
    static func description(_ slot:String)->String{
        switch slot{case "k8":return "Winter kitten";case "p3":return "Habit illustration"
        case "p4":return "Kingfisher";case "p5":return "Sailing boat";case "crop0L":return "Book illustration"
        case "p8":return "Memory illustration";case "p11":return "Recipe illustration";default:return "Illustration"}
    }
}
struct PaperDocumentReadField:View {
    let f:PaperTemplateField
    let range:NSRange
    let text:String
    let style:PaperDocumentFieldTreatment
    let runs:[RichRun]
    let p:GrapseePaperPalette
    let pen:Color
    let accent:Color
    var showTaskGlyph=true
    var body:some View{
        let task=f.kind=="task" ? RichTextCore.parseTaskLine(text):nil
        let prefix=task?.prefixLength ?? 0
        let visible=task?.text ?? text
        let color=style == .accent || style == .heading ? accent : pen
        let size:CGFloat=style == .heading ? 18:15.3
        let noteRuns=NotesRichDisplay.project(runs,onto:NSRange(location:range.location+prefix,length:visible.utf16.count))
        let styled=NotesRichDisplay.attributed(visible,runs:noteRuns,font:GrapseePaperTypography.uiFont(size),ink:UIColor(color),struck:task?.checked==true)
        HStack(alignment:.top,spacing:6){
            if let task,showTaskGlyph{GrapseePaperIcon(name:task.checked ? "Check":"Square",size:17,color:p.action)}
            if !visible.isEmpty {ExpandedNativeRichText(attributed:styled,identifier:"template-read-field-"+f.id,linkTint:NotesRichDisplay.linkInk(UIColor(color)))}
            else if f.key.hasPrefix("line-"){Text(" ").accessibilityHidden(true)}
            else {Text(f.key.replacingOccurrences(of:"-",with:" ").capitalized).font(GrapseePaperTypography.font(14)).foregroundStyle(p.secondary)}
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct PaperDocumentTitleArtwork:View{
    let model:PaperTemplatePresentation,p:GrapseePaperPalette
    var change:((PaperTemplatePresentation)->Void)?=nil
    var body:some View{
        if model.templateId=="paper-project-brief"{GrapseePaperIcon(name:"Flag",size:20,color:paperDocumentAccent(model,p)).accessibilityLabel("Project")}
        else if model.templateId=="paper-daily-journal"{
            let hidden=model.hiddenDefaultMedia.contains("k8")
            if !hidden{
                let img=Image(PaperDocumentMedia.asset("k8",dark:p.dark)).resizable().scaledToFit().frame(width:57,height:56).opacity(PaperDocumentMedia.opacity("k8",dark:p.dark)).accessibilityLabel("Winter kitten")
                if let change{Button{var next=model;next.hiddenDefaultMedia=Array(Set(next.hiddenDefaultMedia+["k8"])).sorted();change(next)}label:{img}.accessibilityHint("Remove from this journal")}
                else{img}
            }else if let change{Button("Restore kitten"){var next=model;next.hiddenDefaultMedia.removeAll{$0=="k8"};change(next)}.frame(minHeight:44)}
        }
    }
}
struct PaperDocumentTitle:View {
    let text:String
    let model:PaperTemplatePresentation
    let p:GrapseePaperPalette
    let size:CGFloat
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:8){
            if model.templateId != "paper-project-brief",let d=PaperDocumentTemplates.resolve(model),d.showsPageIcon{
                GrapseePaperIcon(name:d.pageIcon,size:20,color:paperDocumentAccent(model,p))
            }
            if model.templateId=="paper-daily-journal",let face=AdvancedTextRenderer.uiFont(family:"caveat",weight:400,italic:false,size:size){
                Text(text).font(.custom(face.fontName,size:size,relativeTo:.title2)).foregroundStyle(p.text)
            }else{PaperCopy(value:text,size:size,bold:true,color:p.text)}
            if model.templateId=="paper-project-brief" || model.templateId=="paper-daily-journal"{
                Spacer(minLength:8)
                PaperDocumentTitleArtwork(model:model,p:p)
            }
        }
    }
}

// Per-note chosen media never depends on the original installed pack or
// document picker URL. System ImageIO composites genuine GIF frames and runs
// their original timing; no synthetic tween or SVG/script execution.
import ImageIO
import UniformTypeIdentifiers
private final class PaperVisualPlayback:ObservableObject{
    @Published var frame:UIImage?
    @Published var active=false
    private let lock=NSLock()
    private var token=UUID()
    private func newSession()->UUID{
        lock.lock();defer{lock.unlock()};token=UUID();return token
    }
    private func owns(_ t:UUID)->Bool{lock.lock();defer{lock.unlock()};return token==t}
    func stop(){_=newSession();active=false;frame=nil}
    func play(_ v:PaperVisual,onePass:Bool=false){
        guard !active,v.record.sourceType == .gif,v.record.frameCount>1 else{return}
        let t=newSession();active=true
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            guard self?.owns(t)==true else{return}
            let cg=CGImageSourceCreateWithData(v.source as CFData,[kCGImageSourceShouldCache:false] as CFDictionary)
            let props=cg.flatMap{CGImageSourceCopyProperties($0,nil) as? [CFString:Any]}
            let gif=props?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
            let repeats=(gif?[kCGImagePropertyGIFLoopCount] as? NSNumber)?.intValue
            let loops=onePass ? 1:(repeats.map{$0==0 ? 0:min(65_536,$0+1)} ?? 1)
            var completed=0
            let result=CGAnimateImageDataWithBlock(v.source as CFData,nil){[weak self] index,image,stop in
                guard let self,self.owns(t) else{stop.pointee=true;return}
                // ImageIO delivers frames on the main queue at their genuine file intervals.
                self.frame=UIImage(cgImage:image)
                if index==v.record.frameCount-1{
                    completed+=1
                    if loops>0,completed>=loops{stop.pointee=true;self.active=false}
                }
            }
            if result != 0{DispatchQueue.main.async{[weak self] in guard let self,self.owns(t) else{return};self.stop()}}
        }
    }
    deinit{_=newSession()}
}
struct PaperPortableVisualView:View{
    let visual:PaperVisual
    var banner=false
    var showsPlayback=true
    @StateObject private var playback=PaperVisualPlayback()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            if !banner,let key=PaperOwnedIconShelf.verified(visual){
                Image("paper_icon_"+key).renderingMode(.template).resizable().scaledToFit().frame(width:30,height:30)
                    .foregroundStyle(.primary).accessibilityLabel(visual.record.alt)
            }else if let image=playback.frame ?? UIImage(data:visual.display){
                if banner{
                    GeometryReader{g in Image(uiImage:image).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped()}
                        .aspectRatio(PaperDocumentCoverGeometry.widthToHeight,contentMode:.fit).accessibilityLabel(visual.record.alt)
                }else{
                    Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:340,alignment:.leading).accessibilityLabel(visual.record.alt)
                }
            }
            if showsPlayback,visual.record.frameCount>1,visual.record.sourceType == .gif{
                Button{if playback.active{playback.stop()}else{playback.play(visual,onePass:reduceMotion)}}label:{
                    Label(playback.active ? "Pause animation":(reduceMotion ? "Play once (Reduce Motion)":"Play animation"),systemImage:playback.active ? "pause.fill":"play.fill").frame(minHeight:44)
                }.disabled(phase != .active).accessibilityLabel((playback.active ? "Pause ":(reduceMotion ? "Play once with Reduce Motion: ":"Play "))+visual.record.alt)
            }
        }.onChange(of:reduceMotion){value in if value{playback.stop()}}
          .onChange(of:phase){value in if value != .active{playback.stop()}}
          .onChange(of:visual.record.sourceSha256){_ in playback.stop()}
          .onDisappear{playback.stop()}
    }
}
enum PaperPortableMediaImport {
    private static func size(_ cg:CGImageSource)throws->(Int,Int){
        guard let p=CGImageSourceCopyPropertiesAtIndex(cg,0,nil) as? [CFString:Any],
              let w=(p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,let h=(p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (1...8192).contains(w),(1...8192).contains(h),w*h<=16_777_216 else{throw NotesError.invalidMetadata}
        return(w,h)
    }
    static func make(data:Data,name:String,asset:String?=nil)throws->PaperVisual{
        guard data.count>0,data.count<=10*1024*1024 else{throw NotesError.invalidMetadata}
        let url=URL(fileURLWithPath:name),isSVG=url.pathExtension.lowercased()=="svg"
        let kind:PaperVisualKind,w:Int,h:Int,frames:Int
        let initial:CGImageSource
        if isSVG{
            let size=try DrawingSVGImport.visualViewport(data);w=size.0;h=size.1;kind = .svg;frames=1
            let bytes=try DrawingSVGImport.pngData(data)
            guard let cg=CGImageSourceCreateWithData(bytes as CFData,nil) else{throw NotesError.invalidMetadata};initial=cg
        }else{
            guard let cg=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
                  let type=CGImageSourceGetType(cg) as String? else{throw NotesError.invalidMetadata}
            let map:[String:PaperVisualKind]=["public.png":.png,"public.jpeg":.jpeg,"org.webmproject.webp":.webp,"com.compuserve.gif":.gif]
            guard let k=map[type] else{throw NotesError.invalidMetadata};kind=k
            let size=try self.size(cg);w=size.0;h=size.1;frames=CGImageSourceGetCount(cg)
            guard frames>=1,frames<=120,(kind == .gif || frames==1),kind != .gif || (max(w,h)<=1024 && w*h*frames<=8_388_608) else{throw NotesError.invalidMetadata}
            initial=cg
        }
        let sourceSHA=paperAssetSHA256(data)
        let alt=String(url.deletingPathExtension().lastPathComponent.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)}.map(String.init).joined().prefix(100))
        let properties=CGImageSourceCopyPropertiesAtIndex(initial,0,nil) as? [CFString:Any]
        let orientation=(properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        guard (1...8).contains(orientation) else{throw NotesError.invalidMetadata}
        let rotated=(5...8).contains(orientation)
        let displayW=rotated ? h:w, displayH=rotated ? w:h
        // Match portable raw width/height ceilings, even for legacy renderers.
        let bound=min(1.0,min(Double(w)/Double(displayW),Double(h)/Double(displayH)))
        let limitForRotation=max(1,Int((Double(max(w,h))*bound).rounded(.down)))
        for limit in [1600,1280,1024,800,640]{
            let d:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:min(limit,limitForRotation),kCGImageSourceShouldCacheImmediately:true,kCGImageSourceCreateThumbnailWithTransform:true]
            guard let cg=CGImageSourceCreateThumbnailAtIndex(initial,0,d as CFDictionary),let still=UIImage(cgImage:cg).pngData() else{throw NotesError.invalidMetadata}
            if still.count>4*1024*1024{continue}
            let r=PaperVisualDescriptor(sourceSha256:sourceSHA,displaySha256:paperAssetSHA256(still),sourceType:kind,sourceWidth:w,sourceHeight:h,displayWidth:cg.width,displayHeight:cg.height,frameCount:frames,sourceAssetId:asset,alt:alt)
            return try PaperVisual(r,source:data,display:still)
        }
        throw NotesError.invalidMetadata
    }
}

struct PaperDocumentPaperSurface:View{
    let visual:PaperVisual?
    var body:some View{
        if let v=visual,let image=UIImage(data:v.display){
            GeometryReader{g in
                Image(uiImage:image).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped().opacity(0.18)
            }.accessibilityHidden(true).allowsHitTesting(false)
        }
    }
}

enum PaperOwnedIconShelf{
    static let all:[String:String]={
        guard let url=Bundle.main.url(forResource:"inline-icons-v1",withExtension:"json",subdirectory:"PaperAssets"),
              let bytes=try? Data(contentsOf:url),paperAssetSHA256(bytes)=="6a1b029b39cb1b0653fb2f40b850bc351f3e1eb88b559fb300e8a46eadc98b99",
              let rows=try? JSONDecoder().decode([String:String].self,from:bytes) else{return [:]}
        return rows
    }()
    static func bytes(_ k:String)->Data?{all[k].map{Data($0.utf8)}}
    static func verified(_ v:PaperVisual)->String?{
        guard let id=v.record.sourceAssetId,id.hasPrefix("paper-icon:") else{return nil}
        let k=String(id.dropFirst(10));return bytes(k)==v.source ? k:nil
    }
}
struct PaperOwnedIconPicker:View{
    let p:GrapseePaperPalette
    let cancel:()->Void
    let choose:(String)->Void
    @State private var query=""
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{Text("Insert an icon").font(.headline);Spacer();Button("Cancel",action:cancel).frame(minHeight:44)}
            TextField("Search icons",text:$query).textFieldStyle(.roundedBorder)
            ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:68))],spacing:10){
                ForEach(PaperOwnedIconShelf.all.keys.sorted().filter{query.isEmpty || $0.localizedCaseInsensitiveContains(query)},id:\.self){key in
                    Button{choose(key)}label:{
                        VStack{Image("paper_icon_"+key).renderingMode(.template).resizable().scaledToFit().frame(width:24,height:24)
                            Text(key).font(.caption2).lineLimit(2)}.frame(minWidth:44,minHeight:48)
                    }.foregroundStyle(p.text).accessibilityLabel("Insert "+key)
                }
            }}
        }.padding(20).background(p.background).presentationDetents([.medium,.large])
    }
}

enum PaperLocalStyles{
    static let store:PaperStylePackStore?=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first.map{PaperStylePackStore(directory:$0.appendingPathComponent("GrapseePaper/Styles",isDirectory:true))}
}
/// Legacy pack management is confined to Settings. Built-in resources are
/// signed, read-only and automatically browsable; an old local copy can never
/// replace them or cause deletion of embedded note artwork.
private struct PaperLocalPackInventory:View{
    let heading:String
    let inventory:[String:Bool]
    let bundled:Set<String>
    let close:()->Void
    let remove:(String)->Void
    @State private var confirm:String?
    var body:some View{
        NavigationStack{
            List{
                Section{Text("Included collections are read-only. Personal local collections can be removed without changing artwork already embedded in notes.").font(.footnote)}
                ForEach(inventory.keys.sorted(),id:\.self){key in
                    VStack(alignment:.leading,spacing:5){
                        Text(key).font(.subheadline).textSelection(.enabled)
                        HStack{Text(bundled.contains(key) ? "Included in app" : inventory[key]==true ? "Local collection":"Unavailable in this build").font(.caption)
                            Spacer()
                            if inventory[key]==true && !bundled.contains(key){Button("Remove",role:.destructive){confirm=key}.buttonStyle(.borderless).frame(minHeight:44)}
                        }
                    }
                }
            }.navigationTitle(heading).toolbar{ToolbarItem(placement:.cancellationAction){Button("Close",action:close)}}
            .confirmationDialog("Remove personal artwork collection?",isPresented:Binding(get:{confirm != nil},set:{if !$0{confirm=nil}}),titleVisibility:.visible){
                if let id=confirm,!bundled.contains(id){Button("Remove collection",role:.destructive){confirm=nil;remove(id)}}
                Button("Cancel",role:.cancel){confirm=nil}
            }
        }
    }
}
/// Only used by the existing Settings > Storage sheet, never a picker.
struct PaperLegacyArtworkSettings:View{
    let p:GrapseePaperPalette
    @State private var catalog:PaperAssetCatalogStore?
    @State private var kind:String?,inventory=[String:Bool](),bundled=Set<String>(),problem=""
    @State private var complete=false
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Text("Artwork library").font(.headline)
            Text(complete ? "Included artwork is ready offline. No collection import is required.":"This app build does not have the complete built-in artwork library.").font(.footnote)
            Button("Manage personal sticker and folder collections"){kind="compatibility"}.disabled(catalog==nil).frame(minHeight:44)
            Button("Review original cover collections"){loadInventory("cover")}.frame(minHeight:44)
            Button("Review stationery collections"){loadInventory("style")}.frame(minHeight:44)
            if !problem.isEmpty{Text(problem).font(.footnote).foregroundStyle(p.destructive)}
        }.task{do{
            let store=try await Task.detached(priority:.utility){try PaperAssetCatalogStore.open()}.value
            guard !Task.isCancelled else{return};catalog=store;complete=store.includesCompleteArtwork
        }catch{problem="Artwork library could not be read safely."}}
        .sheet(isPresented:Binding(get:{kind != nil},set:{if !$0{kind=nil}})){
            if kind=="compatibility",let catalog{PaperAssetPackManager(store:catalog,close:{kind=nil})}
            else if let current=kind{PaperLocalPackInventory(heading:current=="cover" ? "Original covers":"Stationery",inventory:inventory,bundled:bundled,close:{kind=nil},remove:{id in
                guard !bundled.contains(id) else{return}
                Task{do{
                    if current=="cover",let store=PaperOriginalCoverLibrary.store{try await store.remove(pack:id);inventory=try await store.packInventory()}
                    if current=="style",let store=PaperLocalStyles.store{try await store.remove(pack:id);inventory=try await store.packInventory()}
                }catch{problem="Could not remove the personal collection."}}
            })}
        }
    }
    private func loadInventory(_ selected:String){Task{do{
        if selected=="cover",let store=PaperOriginalCoverLibrary.store{inventory=try await store.packInventory();bundled=try await store.builtInPackIDs()}
        else if selected=="style",let store=PaperLocalStyles.store{inventory=try await store.packInventory();bundled=try await store.builtInPackIDs()}
        else{throw NotesError.invalidMetadata};kind=selected
    }catch{problem="Could not check the artwork library."}}}
}
private struct PaperGalleryNativeThumbnail:@unchecked Sendable{let image:UIImage}
private struct PaperGalleryThumbnail<Row:Hashable & Sendable>:View{
    let row:Row
    let load:@Sendable(Row)async throws->Data?
    let p:GrapseePaperPalette
    @State private var image:UIImage?
    @State private var shown:Row?
    @State private var failed=false
    var body:some View{
        ZStack{
            RoundedRectangle(cornerRadius:10).fill(p.fill)
            if shown==row,let image{Image(uiImage:image).resizable().scaledToFit().padding(4).accessibilityHidden(true)}
            else if shown==row && failed{GrapseePaperIcon(name:"Image",size:20,color:p.secondary).accessibilityLabel("Artwork unavailable")}
            else{ProgressView().accessibilityLabel("Loading artwork")}
        }.frame(width:72,height:64).task(id:row){let expected=row;image=nil;shown=nil;failed=false
            do{
                let result=try await PaperAssetPreviewLanes.shared.runAsync{
                    guard let bytes=try await load(expected) else{throw NotesError.invalidMetadata}
                    try Task.checkCancellation()
                    let worker=Task.detached(priority:.utility){()->PaperGalleryNativeThumbnail? in
                        try Task.checkCancellation()
                        guard let source=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
                              let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:240,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
                              cg.width>0,cg.height>0,max(cg.width,cg.height)<=240 else{return nil}
                        return PaperGalleryNativeThumbnail(image:UIImage(cgImage:cg))
                    }
                    return try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                }
                guard !Task.isCancelled,row==expected else{return};shown=expected;image=result?.image;failed=result==nil
            }catch{guard !Task.isCancelled,row==expected else{return};shown=expected;failed=true}
        }.onDisappear{image=nil;shown=nil;failed=false}
    }
}
struct PaperOptionalStylePicker:View{
    let role:String
    let p:GrapseePaperPalette
    let close:()->Void
    let choose:(PaperStyleRow,Data)->Void
    @State private var entries:[PaperStyleRow]=[]
    @State private var matches:[PaperStyleRow]=[]
    @State private var index:PaperSearchIndex?
    @State private var complete=false,query="",category="",problem=""
    @State private var categories:[String]=[]
    @State private var preview:PaperStyleRow?
    @State private var bytes:Data?
    @State private var loading=true
    @State private var revision=UUID(),searchGeneration=UUID(),owner=UUID()
    private static func actualBytes(_ row:PaperStyleRow)async throws->Data?{
        try await PaperLocalStyles.store?.bytes(for:row)
    }
    private func select(_ row:PaperStyleRow){
        let request=UUID();owner=request;preview=row;bytes=nil;problem=""
        Task{do{
            guard let result=try await Self.actualBytes(row) else{throw NotesError.invalidMetadata}
            guard owner==request,preview==row else{return};bytes=result
        }catch{if owner==request{problem="This artwork could not be verified."}}}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            HStack{Text(role=="surface" ? "Writing paper":"Widget artwork").font(.headline);Spacer();Button("Close",action:close).frame(minHeight:44)}
            if let preview{
                if let bytes,let image=UIImage(data:bytes){Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:200).accessibilityLabel(preview.title)}
                else if problem.isEmpty{ProgressView("Loading artwork")}
                Text(preview.title).font(.subheadline)
                HStack{Button("Back to styles"){owner=UUID();self.preview=nil;bytes=nil;problem=""}.frame(minHeight:44);Spacer()
                    Button("Use this style"){if let bytes{choose(preview,bytes)}}.frame(minHeight:44).disabled(bytes==nil)}
            }else{
                TextField(role=="surface" ? "Describe writing paper":"Describe widget artwork",text:$query).textFieldStyle(.roundedBorder)
                Menu(category.isEmpty ? "All categories":category){Button("All categories"){category=""};ForEach(categories,id:\.self){cat in Button(cat){category=cat}}}.frame(minHeight:44)
                Text("\(matches.count) of \(entries.count) styles").font(.footnote)
                if !complete && !loading{Text("Full built-in artwork is unavailable in this app build.").font(.footnote).foregroundStyle(p.secondary)}
                if loading{ProgressView("Loading artwork")}
                else if matches.isEmpty{Text(entries.isEmpty ? "Artwork unavailable.":"No matching styles.").font(.footnote)}
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:9){ForEach(matches,id:\.id){row in
                        Button{select(row)}label:{
                            HStack(spacing:12){PaperGalleryThumbnail(row:row,load:Self.actualBytes,p:p)
                                VStack(alignment:.leading){Text(row.title).foregroundStyle(p.text);Text(row.category).font(.caption).foregroundStyle(p.secondary)}
                                Spacer(minLength:0);GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                            }.frame(maxWidth:.infinity,minHeight:64,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }}
                }
            }
            if !problem.isEmpty{Text(problem).font(.footnote).foregroundStyle(p.destructive)}
            if !loading && !problem.isEmpty && preview==nil{Button("Retry"){revision=UUID()}.frame(minHeight:44)}
        }.padding(16).background(p.background).presentationDetents([.large])
        .task(id:revision){
            loading=true;problem="";let r=revision;guard let store=PaperLocalStyles.store else{problem="Artwork unavailable.";loading=false;return}
            do{let actual=try await store.rows(role:role),included=try await store.includesCompleteArtwork()
                let ranked=await Task.detached(priority:.utility){PaperAssetCatalogStore.styleSearch(actual)}.value
                guard !Task.isCancelled,r==revision else{return}
                entries=actual;index=ranked;categories=Array(Set(actual.map(\.category))).sorted();complete=included;loading=false;searchGeneration=UUID()
            }catch{if r==revision{problem="Artwork could not be read safely.";loading=false}}
        }
        .task(id:[query,category,searchGeneration.uuidString]){
            let q=query,cat=category,token=searchGeneration,actual=entries,snapshot=index,requestedRole=role
            let result=await Task.detached(priority:.userInitiated){()->[PaperStyleRow] in
                let filtered=actual.filter{cat.isEmpty || $0.category==cat}
                guard !q.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,let snapshot else{return filtered}
                let lookup=Dictionary(uniqueKeysWithValues:filtered.map{($0.id,$0)})
                return snapshot.find(q,role:requestedRole,category:cat.isEmpty ? nil:PaperAssetCatalogStore.styleCategory(cat)).compactMap{lookup[$0.id]}
            }.value
            guard !Task.isCancelled,token==searchGeneration,q.utf16.elementsEqual(query.utf16),category==cat else{return};matches=result
        }.onDisappear{owner=UUID();searchGeneration=UUID()}
    }
}

private struct PaperWidgetChoice:Codable,Equatable,Identifiable{
    let id:String,sha:String,purpose:String
    var noteID:UUID?,folderID:String?,target:DateComponents?,focus:Date?,reveal=false
    var manual:PaperDeskManual?=nil,excerpt:Bool?=nil
    var config:PaperDeskConfig{PaperDeskConfig(noteID:noteID,folderID:folderID,targetDay:target,focusUntil:focus,revealTitle:reveal)}
}
private struct PaperWidgetModal:Identifiable{let id=UUID(),widget:String,action:String}
struct PaperArtWidgetDesk:View{
    let notebook:FileNotesStore
    let p:GrapseePaperPalette
    let openNote:(Note)->Void,openFolder:(String)->Void,openReminders:()->Void,openDraft:()->Void
    let newNote:()->Void,newCheck:()->Void,newDrawing:()->Void
    var actualDraftWords:Int?=nil
    @State private var manual=PaperDeskManual()
    @State private var choices:[PaperWidgetChoice]=[]
    @State private var records:PaperDeskRecords?,recordFaces:[String:DeskRecordSnapshot]=[:],recordRoute:PaperDeskFormRoute?
    @State private var recordGeometry:[String:DeskRecordGeometry]=[:]
    @State private var deskExport:PaperDeskRecordDocument?,exportDesk=false,importDesk=false,restoreDesk:Data?,confirmDeskRestore=false
    @State private var index:[String:PaperStyleRow]=[:],images:[String:UIImage]=[:]
    @State private var book:NotesSnapshot?,reminders:[PaperReminder]?
    @State private var lift=false,modal:PaperWidgetModal?
    @State private var epoch=UUID(),life=UUID()
    @State private var feedback=""
    @State private var target=Date()
    private var prefs:String{"grapsee.paper.widgets.v1."+paperAssetSHA256(Data(notebook.url.standardizedFileURL.path.utf8))}
    private func persist(_ rows:[PaperWidgetChoice]){
        guard rows.count<=80,rows.allSatisfy({$0.manual?.valid ?? true}),let bytes=try? JSONEncoder().encode(rows) else{return}
        UserDefaults.standard.set(bytes,forKey:prefs);choices=rows;epoch=UUID()
    }
    private func change(_ w:PaperWidgetChoice,_ update:(inout PaperWidgetChoice)->Void){
        guard let i=choices.firstIndex(of:w) else{return};var list=choices;update(&list[i]);persist(list);modal=nil
    }
    private func load()async{
        let request=epoch,owner=life,store=notebook
        let decoded=(UserDefaults.standard.data(forKey:prefs).flatMap{try? JSONDecoder().decode([PaperWidgetChoice].self,from:$0)}) ?? []
        guard decoded.count<=80,Set(decoded.map(\.id)).count==decoded.count,Set(decoded.map(\.purpose)).count==decoded.count else{feedback="Saved widget configuration could not be read.";return}
        let raw=await Task.detached{() -> (NotesSnapshot?,[PaperReminder]?) in
            (try? store.snapshot(),try? PaperReminderStore(url:store.url.deletingLastPathComponent().appendingPathComponent("reminders-v1.json")).list())
        }.value
        guard let source=PaperLocalStyles.store else{return}
        do{
            let all=try await source.rows(role:"widget"),lookup=Dictionary(uniqueKeysWithValues:all.map{($0.id,$0)})
            var loaded:[String:UIImage]=[:]
            for row in decoded{
                guard let hit=lookup[row.id],hit.sha==row.sha,hit.purpose==row.purpose else{continue}
                if let bytes=try await source.bytes(for:hit),let image=UIImage(data:bytes){loaded[row.id]=image}
                if Task.isCancelled{return}
            }
            guard !Task.isCancelled,epoch==request,life==owner else{return}
            choices=decoded;index=lookup;images=loaded;book=raw.0;reminders=raw.1
            if decoded.contains(where:{$0.purpose.hasPrefix("record-")}) || PaperDeskRecords.exists(notebook:store.url){
                do{let engine=try PaperDeskRecords(notebook:store.url);try await engine.reconcile(store)
                    guard epoch==request,life==owner,!Task.isCancelled else{return}
                    records=engine;recordGeometry=await engine.geometry
                    await refreshRecords()
                }catch{feedback="Private records could not be opened. Existing notes and artwork are unchanged."}
            }
        }catch{if epoch==request{feedback="Widget artwork could not be read safely."}}
    }
    private func refreshRecords()async{
        guard let engine=records else{return};let token=life,r=epoch
        var found=[String:DeskRecordSnapshot]()
        for c in choices where c.purpose.hasPrefix("record-"){
            guard index[c.id]?.sha==c.sha,recordGeometry[c.id] != nil else{continue}
            if let snapshot=try? await engine.face(c.id,DeskRecordContext.make(note:c.noteID,allow:c.excerpt==true)){found[c.id]=snapshot}
            if Task.isCancelled{return}
        }
        if life==token,epoch==r{recordFaces=found}
    }
    private func invokeRecord(_ choice:PaperWidgetChoice,_ shown:DeskRecordSnapshot,_ row:PaperStyleRow){
        guard let engine=records else{return};let r=epoch,owner=life
        Task{do{
            guard let lib=PaperLocalStyles.store,let bytes=try await lib.bytes(for:row),paperAssetSHA256(bytes)==choice.sha else{throw PaperDeskRecordError.stale}
            try await engine.reconcile(notebook)
            let context=DeskRecordContext.make(note:choice.noteID,allow:choice.excerpt==true)
            let latest=try await engine.face(choice.id,context)
            guard life==owner,epoch==r,choices.contains(choice),latest.revision==shown.revision,latest.face.action==shown.face.action,latest.face.owner==shown.face.owner else{throw PaperDeskRecordError.stale}
            recordRoute=PaperDeskFormRoute(widgetID:choice.id,snapshot:latest,context:context)
        }catch{feedback="This record or notebook changed. Review the latest values.";await refreshRecords()}}
    }
    private func exportRecords(){
        guard let engine=records else{return}
        Task{do{try await engine.reconcile(notebook);let revision=try await engine.revision();let bytes=try await engine.exportPortable(expected:revision);deskExport=PaperDeskRecordDocument(bytes);exportDesk=true}
            catch{feedback="The local desk records could not be exported."}}
    }
    private func commitDeskRestore(){
        guard let engine=records,let bytes=restoreDesk else{return};restoreDesk=nil
        Task{do{try await engine.reconcile(notebook);let rev=try await engine.revision()
            try await engine.restoreForNotebook(bytes,expected:rev,store:notebook);feedback="Private desk records restored.";await refreshRecords()}
            catch{feedback="Restore was rejected. Current local desk records remain unchanged."}}
    }
    private func projection(_ row:PaperStyleRow,_ choice:PaperWidgetChoice,_ book:NotesSnapshot?,_ reminders:[PaperReminder]?,_ now:Date)->PaperDeskCard?{
        if row.purpose?.hasPrefix("authored-")==true{return paperCompanionDesk(row,book:book,config:choice.config,now:now,zone:.current,actualDraftWords:actualDraftWords,allowExcerpt:choice.excerpt==true,manual:choice.manual)}
        return paperStyleDesk(row,book:book,reminders:reminders,config:choice.config,now:now,zone:.current)
    }
    private func invoke(_ selection:PaperWidgetChoice,_ shown:PaperDeskCard,_ row:PaperStyleRow){
        let request=epoch,owner=life,storage=notebook
        Task{
            guard let library=PaperLocalStyles.store,let expected=try? await library.bytes(for:row),paperAssetSHA256(expected)==selection.sha else{feedback="This style is no longer available.";epoch=UUID();return}
            let fresh=await Task.detached{() -> (NotesSnapshot?,[PaperReminder]?) in
                (try? storage.snapshot(),try? PaperReminderStore(url:storage.url.deletingLastPathComponent().appendingPathComponent("reminders-v1.json")).list())
            }.value
            guard !Task.isCancelled,life==owner,epoch==request,choices.contains(selection),
                  let current=projection(row,selection,fresh.0,fresh.1,Date()),
                  current.action==shown.action else{feedback="This widget changed. Its latest details are shown.";epoch=UUID();return}
            book=fresh.0;reminders=fresh.1
            switch current.action.kind{
            case "note":
                guard let n=fresh.0?.notes.first(where:{$0.id.uuidString.lowercased()==current.action.owner && !$0.archived}) else{return};openNote(n)
            case "folder":if let id=current.action.owner,fresh.0?.folders.contains(where:{$0.id==id})==true{openFolder(id)}
            case "reminders":openReminders()
            case "draft-desk":openDraft()
            case "retry":epoch=UUID()
            default:manual=selection.manual ?? PaperDeskManual();modal=PaperWidgetModal(widget:selection.id,action:current.action.kind)
            }
        }
    }
    @ViewBuilder private func picker(_ route:PaperWidgetModal)->some View{
        if let row=choices.first(where:{$0.id==route.widget}){
            NavigationStack{List{
                if route.action=="configure-manual"{
                    Text("Enter your own information. This widget does not retrieve weather, news or other live data.").font(.footnote)
                    TextField("Label",text:$manual.label)
                    TextField("Value",text:$manual.value)
                    TextField("Detail",text:$manual.detail)
                    Button("Save widget values"){let chosen=manual;guard chosen.valid else{return};change(row){$0.manual=chosen}}.disabled(!manual.valid)
                }else if route.action=="configure-focus"{
                    ForEach([5,10,15,25,45,60],id:\.self){n in Button("Start \(n) minutes"){change(row){$0.focus=Date().addingTimeInterval(Double(n*60))}}}
                    if row.focus != nil{Button("End focus session"){change(row){$0.focus=nil}}}
                }else if route.action=="configure-countdown"{
                    DatePicker("Target day",selection:$target,displayedComponents:.date)
                    Button("Set date"){change(row){$0.target=Calendar.current.dateComponents([.year,.month,.day],from:target)}}
                }else if route.action=="quick-tools"{
                    Button("New note"){modal=nil;newNote()};Button("New checklist"){modal=nil;newCheck()};Button("Drawing"){modal=nil;newDrawing()}
                }else if route.action=="choose-folder"{
                    ForEach(book?.folders ?? [],id:\.id){folder in Button(folder.name){change(row){$0.folderID=folder.id}}}
                }else{
                    let notes=(book?.notes ?? []).filter{n in
                        guard !n.archived else{return false}
                        switch route.action{
                        case "choose-checklist":return n.kind == .checklist
                        case "choose-pinned":return n.pinned
                        case "recent-notes":return Calendar.current.isDateInToday(n.updatedAt)
                        case "all-active-notes":return true
                        case "favorites":return n.favorite
                        case "dated-checklists":return n.checklistDueAt.map{Calendar.current.isDateInToday($0)}==true
                        default:return true
                        }
                    }.sorted{$0.updatedAt>$1.updatedAt}
                    if notes.isEmpty{Text("No matching notes.")}
                    ForEach(notes){n in Button(n.displayTitle){if ["recent-notes","dated-checklists","favorites","all-active-notes"].contains(route.action){modal=nil;openNote(n)}else{change(row){$0.noteID=n.id}}}}
                }
            }.navigationTitle("Widget").toolbar{ToolbarItem(placement:.cancellationAction){Button("Close"){modal=nil}}}}
        }else{Text("This widget was removed.")}
    }
    private func paperWidgetInk(_ hex:String?)->Color{
        guard let hex,hex.hasPrefix("#"),hex.count==7,let x=UInt32(hex.dropFirst(),radix:16) else{return Color(red:0.15,green:0.13,blue:0.18)}
        return Color(.sRGB,red:Double((x>>16)&255)/255,green:Double((x>>8)&255)/255,blue:Double(x&255)/255)
    }
    @ViewBuilder private func recordCard(_ choice:PaperWidgetChoice,_ row:PaperStyleRow,_ image:UIImage){
        if let result=recordFaces[choice.id],let geometry=recordGeometry[choice.id]{
            let wide=(geometry.frame.first ?? 175)>200
            VStack(alignment:.leading){
                Button{invokeRecord(choice,result,row)}label:{
                    Image(uiImage:image).resizable().scaledToFit()
                        .overlay{PaperDeskRecordFaceOverlay(geometry:geometry,face:result.face)}
                        .frame(maxWidth:wide ? 365:200,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(result.face.heading+", "+result.face.metric+", "+result.face.detail)
                Menu("Configure "+row.category){
                    Button("Open records"){invokeRecord(choice,result,row)}
                    Button(choice.excerpt==true ? "Hide private excerpts":"Allow private excerpts"){change(choice){$0.excerpt=($0.excerpt != true)}}
                    Button("Remove widget",role:.destructive){persist(choices.filter{$0.id != choice.id})}
                }.frame(minHeight:44)
            }
        }else{Text("Record data is unavailable.").font(.footnote)}
    }
    @ViewBuilder private func card(_ choice:PaperWidgetChoice,_ now:Date)->some View{
        if choice.purpose.hasPrefix("record-"),let row=index[choice.id],row.sha==choice.sha,let image=images[choice.id]{
            recordCard(choice,row,image)
        }else if let row=index[choice.id],row.sha==choice.sha,let image=images[choice.id],
           let c=projection(row,choice,book,reminders,now){
            let f=row.frame ?? [175,175],wide=(f.first ?? 175)>175
            VStack(alignment:.leading,spacing:4){
                Button{invoke(choice,c,row)}label:{
                    Image(uiImage:image).resizable().scaledToFit().overlay{
                        GeometryReader{g in
                            let scale=g.size.width/CGFloat(f[0]),variant=row.variant ?? 0
                            if variant==5{
                                ForEach(Array(PaperAuthoredGeometry.slots(row.id).enumerated()),id:\.offset){_,slot in
                                    let text=slot.role=="heading" ? c.heading:slot.role=="metric" ? c.metric:c.detail
                                    let w=slot.width*Double(scale),center=slot.align=="left" ? slot.x+slot.width/2:slot.align=="right" ? slot.x-slot.width/2:slot.x
                                    let align:Alignment=slot.align=="left" ? .leading:slot.align=="right" ? .trailing:.center
                                    Text(text).font(GrapseePaperTypography.font(CGFloat(slot.font)*scale,bold:slot.role=="metric")).foregroundStyle(paperWidgetInk(slot.ink))
                                       .lineLimit(1).minimumScaleFactor(0.68).frame(width:CGFloat(w),alignment:align).position(x:CGFloat(center)*scale,y:CGFloat(slot.y)*scale)
                                }
                            }else{
                            let x:CGFloat=(variant==3 ? 28:wide ? 21:15)*scale
                            let textWidth:CGFloat=(wide ? (variant==3 ? 186:203):98)*scale
                            let y:CGFloat=(variant==4 ? 17:16)*scale
                            let detailY:CGFloat=(variant==4 ? 78:52)*scale
                            let ink=paperWidgetInk(row.ink)
                            Text(c.heading).font(GrapseePaperTypography.font(max(9,13*scale),bold:true)).foregroundStyle(ink)
                                .lineLimit(1).minimumScaleFactor(0.68).frame(width:textWidth,alignment:.leading).offset(x:x,y:y)
                            VStack(alignment:.leading,spacing:4*scale){
                                Text(c.metric).font(GrapseePaperTypography.font(max(12,19*scale),bold:true)).lineLimit(2)
                                Text(c.detail).font(GrapseePaperTypography.font(max(9,11*scale))).lineLimit(2)
                            }.foregroundStyle(ink).minimumScaleFactor(0.68).frame(width:textWidth,alignment:.leading).offset(x:x,y:detailY)
                            }
                        }
                    }.frame(maxWidth:wide ? 365:175,minHeight:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(c.heading+", "+c.metric+", "+c.detail)
                Menu("Configure "+row.category){
                    if ["note","choose-note","choose-checklist","choose-pinned"].contains(c.action.kind){
                        Button("Choose a note"){let a=c.action.kind=="choose-pinned" || row.purpose=="user-pinned-active-note" || row.purpose=="authored-pinned-note" || row.purpose=="authored-pinned-excerpt" ? "choose-pinned":c.action.kind=="choose-checklist" || row.purpose=="open-real-checklist" ? "choose-checklist":"choose-note";modal=PaperWidgetModal(widget:choice.id,action:a)}
                    }
                    if c.action.kind=="folder" || c.action.kind=="choose-folder"{Button("Choose folder"){modal=PaperWidgetModal(widget:choice.id,action:"choose-folder")}}
                    Button(choice.reveal ? "Hide titles":"Show titles"){change(choice){$0.reveal.toggle()}}
                    if row.purpose?.hasPrefix("authored-")==true{
                        Button(choice.excerpt==true ? "Hide note excerpts":"Allow note excerpts"){change(choice){$0.excerpt=($0.excerpt != true)}}
                        if row.purpose=="authored-manual-source"{
                            Button("Edit widget values"){manual=choice.manual ?? PaperDeskManual();modal=PaperWidgetModal(widget:choice.id,action:"configure-manual")}
                        }
                    }
                    Button("Remove widget",role:.destructive){persist(choices.filter{$0.id != choice.id})}
                }.frame(minHeight:44)
            }
        }else{
            HStack{Text("Widget artwork is not installed.");Button("Remove"){persist(choices.filter{$0.id != choice.id})}}.font(.footnote).frame(minHeight:44)
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            Button{lift=true}label:{Label("Add or change a widget",systemImage:"rectangle.grid.2x2").frame(minHeight:44)}
            if records != nil{
                Menu("Private desk backup"){Button("Export desk records"){exportRecords()};Button("Restore desk records"){importDesk=true}}.frame(minHeight:44)
            }
            if !feedback.isEmpty{Text(feedback).font(.footnote)}
            TimelineView(.periodic(from:.now,by:choices.contains(where:{($0.focus ?? .distantPast)>Date()}) ? 1:60)){context in
                ForEach(choices){choice in card(choice,context.date)}
            }
        }.task(id:epoch){await load()}
         .task(id:epoch){while !Task.isCancelled{let ticking=recordFaces.values.contains{["edit-focus","edit-stopwatch"].contains($0.face.action)};try? await Task.sleep(nanoseconds:ticking ? 1_000_000_000:60_000_000_000);if Task.isCancelled{return};if records != nil{await refreshRecords()}}}
         .onDisappear{life=UUID()}
         .sheet(item:$recordRoute){r in
             if let engine=records{PaperDeskRecordForm(engine:engine,route:r,notebook:notebook,p:p,chooseNote:{id in
                 if let w=choices.first(where:{$0.id==r.widgetID}){change(w){$0.noteID=id}};recordRoute=nil
             },openNote:openNote,newNote:newNote,close:{recordRoute=nil},changed:{Task{await refreshRecords()}})}
         }
         .fileExporter(isPresented:$exportDesk,document:deskExport,contentType:.json,defaultFilename:"Grapsee-Desk-Records"){result in if case .failure=result{feedback="Desk backup was not exported."};deskExport=nil}
         .fileImporter(isPresented:$importDesk,allowedContentTypes:[.json]){result in
            guard case let .success(url)=result else{return}
            let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
            do{let props=try url.resourceValues(forKeys:[.fileSizeKey]);guard (props.fileSize ?? Int.max)<=64*1024*1024 else{throw PaperDeskRecordError.invalidInput};restoreDesk=try Data(contentsOf:url);confirmDeskRestore=true}
            catch{feedback="Could not read that desk backup."}
         }
         .confirmationDialog("Replace local desk records from this backup?",isPresented:$confirmDeskRestore,titleVisibility:.visible){Button("Restore matching records",role:.destructive){commitDeskRestore()};Button("Cancel",role:.cancel){restoreDesk=nil}}
         .sheet(isPresented:$lift){PaperOptionalStylePicker(role:"widget",p:p,close:{lift=false},choose:{row,_ in
            guard let purpose=row.purpose,row.role=="widget" else{return}
            let prior=choices.first{$0.purpose==purpose}
            var next=PaperWidgetChoice(id:row.id,sha:row.sha,purpose:purpose)
            next.noteID=prior?.noteID;next.folderID=prior?.folderID;next.target=prior?.target;next.focus=prior?.focus;next.reveal=prior?.reveal ?? false;next.manual=prior?.manual;next.excerpt=prior?.excerpt
            persist(choices.filter{$0.purpose != purpose}+[next]);lift=false
         })}
         .sheet(item:$modal){route in picker(route)}
    }
}
enum PaperOriginalCoverLibrary{
    static let directory=Bundle.main.resourceURL?.appendingPathComponent("PaperAssets/starter-originals",isDirectory:true)
    static let starters:[PaperHQCoverRow]={
        guard let directory,let bytes=try? Data(contentsOf:directory.appendingPathComponent("index.json")),paperAssetSHA256(bytes)=="9110978aef4a817d2391576b5390cebdfd03b92158b90dac9d6a2e316a66f733",let r=try? JSONDecoder().decode([PaperHQCoverRow].self,from:bytes),r.count==8 else{return []};return r
    }()
    static let store=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first.map{PaperHQCoverStore(directory:$0.appendingPathComponent("GrapseePaper/OriginalCovers",isDirectory:true))}
    static func all()async throws->[PaperHQCoverRow]{
        let added=try await store?.rows() ?? []
        var seen=Set<String>();return (starters+added).filter{seen.insert($0.id).inserted}
    }
    static func bytes(_ row:PaperHQCoverRow)async throws->Data?{
        if starters.contains(row),let directory{
            let data=try Data(contentsOf:directory.appendingPathComponent(row.sha+".webp"))
            guard data.count==row.byteCount,paperAssetSHA256(data)==row.sha else{throw NotesError.invalidMetadata};return data
        }
        return try await store?.original(for:row)
    }
}
struct PaperOriginalCoverPicker:View{
    let p:GrapseePaperPalette
    let close:()->Void
    let choose:(PaperHQCoverRow,PaperVisual)->String?
    private static let store=PaperOriginalCoverLibrary.store
    @State private var installed=[PaperHQCoverRow](),matches=[PaperHQCoverRow]()
    @State private var query="",feedback="",busy=false,loading=true,complete=false,revision=UUID(),owner=UUID(),searchGeneration=UUID()
    @State private var selected:PaperHQCoverRow?,visual:PaperVisual?,index:PaperSearchIndex?
    @State private var category="",categories=[String](),categoriesByID=[String:String]()
    private func originalFacetLabel(_ category:String)->String{
        switch category{case "notebook-covers":return "Notebook covers";case "covers":return "Covers";default:return category}
    }
    private static func actualBytes(_ row:PaperHQCoverRow)async throws->Data?{try await PaperOriginalCoverLibrary.bytes(row)}
    private func read(_ row:PaperHQCoverRow){
        let nonce=UUID();owner=nonce;selected=row;visual=nil;feedback="";busy=true
        Task{do{
            guard let bytes=try await Self.actualBytes(row) else{throw NotesError.invalidMetadata}
            let picture=try await Task.detached(priority:.userInitiated){try PaperPortableMediaImport.make(data:bytes,name:row.title+"."+row.type,asset:row.id)}.value
            guard nonce==owner,selected==row else{return}
            guard picture.record.sourceSha256==row.sha else{throw NotesError.invalidMetadata}
            visual=picture;busy=false
        }catch{if nonce==owner{busy=false;feedback="The original could not be opened. Nothing has changed."}}}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            HStack{Text("Original-resolution covers").font(.headline);Spacer();Button("Close",action:close).frame(minHeight:44)}
            if let row=selected{
                if let visual{PaperPortableVisualView(visual:visual,banner:true,showsPlayback:false)}
                Text(row.title);Text(String(row.width)+" × "+String(row.height)+" · original preserved").font(.footnote)
                HStack{
                    Button("Back to covers"){owner=UUID();selected=nil;visual=nil;busy=false;feedback=""}
                    Spacer();Button("Choose this cover"){if let visual,let m=choose(row,visual){feedback=m}}.disabled(visual==nil || busy)
                }.frame(minHeight:44)
            }else{
                TextField("Describe a cover",text:$query).textFieldStyle(.roundedBorder)
                Menu(category.isEmpty ? "All cover categories":originalFacetLabel(category)){
                    Button("All categories"){category=""}
                    ForEach(categories,id:\.self){cat in Button(originalFacetLabel(cat)){category=cat}}
                }.frame(minHeight:44)
                Text("\(matches.count) of \(installed.count) original covers").font(.footnote)
                if !loading && !complete{Text("Full built-in artwork is unavailable in this app build.").font(.footnote).foregroundStyle(p.secondary)}
                if loading{ProgressView("Loading artwork")}
                else if matches.isEmpty{Text(installed.isEmpty ? "Artwork unavailable.":"No matching covers.").font(.footnote)}
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:9){ForEach(matches,id:\.id){r in
                        Button{read(r)}label:{
                            HStack(spacing:12){
                                PaperGalleryThumbnail(row:r,load:Self.actualBytes,p:p)
                                VStack(alignment:.leading){Text(r.title).foregroundStyle(p.text);Text(String(r.width)+" × "+String(r.height)).font(.caption).foregroundStyle(p.secondary)}
                                Spacer(minLength:0);GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                            }.frame(maxWidth:.infinity,minHeight:64,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }}
                }
            }
            if busy{ProgressView("Opening original")}
            if !feedback.isEmpty{Text(feedback).font(.footnote).foregroundStyle(p.destructive)}
            if !loading && !feedback.isEmpty && selected==nil{Button("Retry"){revision=UUID()}.frame(minHeight:44)}
        }.padding(16).background(p.background).presentationDetents([.large])
         .task(id:revision){loading=true;feedback="";let r=revision
            do{let v=try await PaperOriginalCoverLibrary.all(),included=try await Self.store?.includesCompleteArtwork() ?? false
               let pair=await Task.detached(priority:.utility){
                    (PaperAssetCatalogStore.coverOriginalSearch(v),Dictionary(v.map{($0.id,PaperAssetCatalogStore.originalCategory($0))},uniquingKeysWith:{a,_ in a}))
               }.value
               guard !Task.isCancelled,r==revision else{return};installed=v;index=pair.0;categoriesByID=pair.1;categories=Array(Set(pair.1.values)).sorted();complete=included;loading=false;searchGeneration=UUID()
            }catch{if r==revision{feedback="Artwork could not be read safely.";loading=false}}}
         .task(id:[query,category,searchGeneration.uuidString]){
            let q=query,cat=category,token=searchGeneration,v=installed,facets=categoriesByID,snapshot=index
            let result=await Task.detached(priority:.userInitiated){()->[PaperHQCoverRow] in
                let available=v.filter{cat.isEmpty || facets[$0.id]==cat}
                guard !q.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,let snapshot else{return available}
                let lookup=Dictionary(uniqueKeysWithValues:available.map{($0.id,$0)})
                return snapshot.find(q,role:"cover",category:nil).compactMap{lookup[$0.id]}
            }.value
            guard !Task.isCancelled,token==searchGeneration,query.utf16.elementsEqual(q.utf16),category==cat else{return};matches=result
         }.onDisappear{owner=UUID();searchGeneration=UUID()}
    }
}
