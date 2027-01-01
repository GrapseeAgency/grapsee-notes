import Foundation

/// Extra Paper stationery templates, distinct from the original 20 catalog entries.
let paperAdditionalTemplates:[NoteTemplate] = {
    func template(_ id:String,_ title:String,_ description:String,_ noteTitle:String,_ body:String,_ headings:Set<String>,checklist:Bool=false)->NoteTemplate{
        var start=0
        let runs=body.components(separatedBy:"\n").compactMap{line->RichRun? in
            let from=start,end=min(body.utf16.count,from+line.utf16.count+1);start=end
            return headings.contains(line) ? RichRun(start:from,end:end,key:"heading",value:"2") : nil
        }
        return NoteTemplate(id:"paper-"+id,title:title,description:description,noteTitle:noteTitle,body:body,checklist:checklist,runs:runs)
    }
    return [
        template("weekly-planner","Weekly planner","Plan each day and choose this week's priorities.","My week",
                 "My priorities\n1. \n2. \n3. \nMonday\nTuesday\nWednesday\nThursday\nFriday\nSaturday\nSunday",
                 ["My priorities","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"]),
        template("meeting-notes","Meeting notes","Record an actual meeting, agenda and follow-up actions.","Team sync",
                 "Date: \nAttendees: \nAgenda\nTopics: \nDecisions\nNotes: \nActions\nOwner: \nDue date: ",["Agenda","Decisions","Actions"]),
        template("daily-journal","Daily journal","A quiet page for thoughts, memories and reflection.","Dear diary",
                 "Today\nHow I feel: \nWhat happened: \nSomething beautiful\nWhat I want to remember: \nTomorrow\n",["Today","Something beautiful","Tomorrow"]),
        template("habit-tracker","Habit tracker","Use real tasks for habits you want to practice this month.","This month",
                 "My habit: \n- [ ] Monday\n- [ ] Tuesday\n- [ ] Wednesday\n- [ ] Thursday\n- [ ] Friday\n- [ ] Saturday\n- [ ] Sunday\nReflection: ",[],checklist:true),
        template("reading-log","Reading log","Keep your books, memorable passages and reflections.","My bookshelf",
                 "Book title: \nAuthor: \nStarted: \nFinished: \nThoughts\nFavorite passage: \nWhat I learned: ",["Thoughts"]),
        template("project-brief","Project brief","Define a goal, milestones, owners and a due date.","Project brief",
                 "Goal\nOutcome: \nScope\nMilestones\nOwner: \nDue date: \nSuccess criteria\n",["Goal","Scope","Milestones","Success criteria"])
    ]
}()

struct PaperTemplateSnapshot:Codable,Equatable,Sendable {
    var favoriteIDs:[String]=[]
    var customTemplates:[NoteTemplate]=[]
    func templates(builtIns:[NoteTemplate])->[NoteTemplate] {builtIns+customTemplates}
}

/// Independent private local template sidecar. No note edits or external effects.
/// Applying selected template content continues through the real editor transaction.
struct PaperTemplateStore:Sendable {
    let url:URL
    let builtIns:[NoteTemplate]
    init(url:URL,builtIns:[NoteTemplate]=noteTemplates+paperAdditionalTemplates) {
        self.url=url;self.builtIns=builtIns
    }
    private struct Document:Codable {
        let version:Int
        let snapshot:PaperTemplateSnapshot
    }
    private static let maxCustom=200, maxBytes=32*1024*1024
    private func key(_ s:String)->String{
        s.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping
    }
    private func validCustom(_ t:NoteTemplate)->Bool{
        guard t.id.hasPrefix("paper-custom-"),
              let id=UUID(uuidString:String(t.id.dropFirst("paper-custom-".count))),
              t.id=="paper-custom-"+id.uuidString.lowercased() else{return false}
        return t.title==t.title.trimmingCharacters(in:.whitespacesAndNewlines) &&
            (1...120).contains(t.title.utf16.count) &&
            (1...240).contains(t.description.utf16.count) && !key(t.description).isEmpty &&
            (1...120).contains(t.noteTitle.utf16.count) && !key(t.noteTitle).isEmpty &&
            t.body.utf16.count<=100_000 && t.isValid
    }
    private func valid(_ s:PaperTemplateSnapshot)->Bool{
        let all=s.templates(builtIns:builtIns),ids=Set(all.map(\.id))
        let builtNames=Set(builtIns.map{key($0.title)}),customNames=Set(s.customTemplates.map{key($0.title)})
        return builtIns.allSatisfy(\.isValid) && s.customTemplates.count<=Self.maxCustom &&
            s.customTemplates.allSatisfy(validCustom) && ids.count==all.count &&
            customNames.count==s.customTemplates.count && customNames.isDisjoint(with:builtNames) &&
            Set(s.favoriteIDs).count==s.favoriteIDs.count && Set(s.favoriteIDs).isSubset(of:ids)
    }
    private func readLocked()throws->PaperTemplateSnapshot{
        guard let bytes=try readPrivateRegularFile(url,maximumBytes:Self.maxBytes) else{
            let empty=PaperTemplateSnapshot();guard valid(empty) else{throw NotesError.invalidDocument};return empty
        }
        return try decodeSnapshot(bytes)
    }
    private func decodeSnapshot(_ bytes:Data)throws->PaperTemplateSnapshot{
        try validateStrictPrivateJSON(bytes)
        let d=try JSONDecoder().decode(Document.self,from:bytes)
        guard d.version==1,valid(d.snapshot) else{throw NotesError.invalidDocument}
        return d.snapshot
    }
    func snapshot()throws->PaperTemplateSnapshot {try NotesPersistence.transaction{try readLocked()}}
    private func change(_ expected:PaperTemplateSnapshot,_ transform:(PaperTemplateSnapshot)throws->PaperTemplateSnapshot)throws->PaperTemplateSnapshot {
        try NotesPersistence.transaction{
            let old=try readLocked();guard old==expected else{throw NotesError.changedOnDisk}
            let next=try transform(old)
            guard valid(next) else{throw NotesError.invalidMetadata}
            guard next != old else{return old}
            let bytes=try JSONEncoder().encode(Document(version:1,snapshot:next))
            guard bytes.count<=Self.maxBytes,try decodeSnapshot(bytes)==next else{throw NotesError.invalidDocument}
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            #if os(iOS)
            try bytes.write(to:url,options:[.atomic,.completeFileProtection])
            #else
            try bytes.write(to:url,options:[.atomic])
            #endif
            return next
        }
    }
    func setFavorite(expected:PaperTemplateSnapshot,id:String,favorite:Bool)throws->PaperTemplateSnapshot{
        try change(expected){s in
            guard s.templates(builtIns:builtIns).contains(where:{$0.id==id}) else{throw NotesError.invalidMetadata}
            var next=s
            if favorite && !next.favoriteIDs.contains(id){next.favoriteIDs.append(id)}
            else if !favorite{next.favoriteIDs.removeAll{$0==id}}
            return next
        }
    }
    func saveCustom(expected:PaperTemplateSnapshot,id:String?=nil,title:String,description:String,noteTitle:String,body:String,checklist:Bool,runs:[RichRun])throws->PaperTemplateSnapshot{
        try change(expected){s in
            if let id,!s.customTemplates.contains(where:{$0.id==id}){throw NotesError.changedOnDisk}
            let t=NoteTemplate(id:id ?? "paper-custom-"+UUID().uuidString.lowercased(),title:title.trimmingCharacters(in:.whitespacesAndNewlines),
                               description:description.trimmingCharacters(in:.whitespacesAndNewlines),noteTitle:noteTitle,body:body,checklist:checklist,runs:runs)
            var next=s
            if let id {next.customTemplates=next.customTemplates.map{$0.id==id ? t : $0}}
            else{next.customTemplates.append(t)}
            return next
        }
    }
    func deleteCustom(expected:PaperTemplateSnapshot,id:String)throws->PaperTemplateSnapshot{
        try change(expected){s in
            guard s.customTemplates.contains(where:{$0.id==id}) else{throw NotesError.changedOnDisk}
            var next=s;next.customTemplates.removeAll{$0.id==id};next.favoriteIDs.removeAll{$0==id}
            return next
        }
    }
}

/// Omission means ordinary/classic note; an explicitly null presentation is
/// damaged or downgraded data and is never silently treated as an old note.
@propertyWrapper
struct SparsePaperTemplate:Codable,Equatable,Sendable {
    var wrappedValue:PaperTemplatePresentation?
    init(wrappedValue:PaperTemplatePresentation?){self.wrappedValue=wrappedValue}
    init(from decoder:Decoder)throws{let c=try decoder.singleValueContainer();wrappedValue=try c.decode(PaperTemplatePresentation.self)}
    func encode(to encoder:Encoder)throws{
        guard let p=wrappedValue else{throw NotesError.invalidDocument}
        var c=encoder.singleValueContainer();try c.encode(p)
    }
}
extension KeyedDecodingContainer {
    func decode(_ type:SparsePaperTemplate.Type,forKey key:Key)throws->SparsePaperTemplate {
        if !contains(key){return SparsePaperTemplate(wrappedValue:nil)}
        guard let p=try decodeIfPresent(type,forKey:key) else{throw NotesError.invalidDocument}
        return p
    }
}
extension KeyedEncodingContainer {
    mutating func encode(_ value:SparsePaperTemplate,forKey key:Key)throws{
        if value.wrappedValue != nil{try encodeIfPresent(value,forKey:key)}
    }
}





private func ptKey(_ s:String)->Bool { !s.isEmpty && s.utf8.count<=100 && s.utf8.allSatisfy{(97...122).contains($0)||(48...57).contains($0)||$0==45} }
private func ptSHA(_ s:String)->Bool{s.utf8.count==64 && s.utf8.allSatisfy{(97...102).contains($0)||(48...57).contains($0)}}
private func ptID(_ s:String)->Bool{ UUID(uuidString:s)?.uuidString.lowercased()==s }
private func ptDate(_ s:String,month:Bool)->Bool{
 let b=Array(s.utf8); guard b.count==(month ? 7:10), b[4]==45, month || b[7]==45 else{return false}
 func num(_ start:Int,_ length:Int)->Int?{var n=0;for v in b[start..<start+length]{guard v>=48 && v<=57 else{return nil}; n=n*10+Int(v-48)};return n}
 guard let y=num(0,4), y>0, let m=num(5,2),(1...12).contains(m) else{return false}; if month{return true}
 let days=[31,(y%4==0 && (y%100 != 0 || y%400==0)) ? 29:28,31,30,31,30,31,31,30,31,30,31]
 guard let d=num(8,2) else{return false};return (1...days[m-1]).contains(d)
}
struct PaperTemplateField:Codable,Equatable,Sendable {var id:String;var key:String;var kind:String;var lineCount:Int}
struct PaperTemplateGroup:Codable,Equatable,Sendable {var id:String;var key:String;var kind:String;var fields:[PaperTemplateField]}
struct PaperTemplatePresentation:Codable,Equatable,Sendable{
 var version:Int;var templateId:String;var designID:String;var definitionSHA:String
 var layoutAttached:Bool;var groups:[PaperTemplateGroup];var selectedMonth:String?;var completedDates:[String]
 // Group UUID to user selected rating; an absent entry is explicitly unrated.
 var ratings:[String:Int];var hiddenDefaultMedia:[String]=[]
 func isValid(body:String)->Bool {
  guard ptStructure(self),version==1,ptKey(templateId),ptKey(designID),ptSHA(definitionSHA),!groups.isEmpty,groups.count<=128,
        Set(groups.map(\.key)).count==groups.count, completedDates.count<=65536,
        completedDates==completedDates.sorted(),Set(completedDates).count==completedDates.count,
        completedDates.allSatisfy({ptDate($0,month:false)}) else{return false}
  let habit=templateId=="paper-habit-tracker";guard habit ? selectedMonth.map({ptDate($0,month:true)})==true : (selectedMonth==nil && completedDates.isEmpty) else{return false}
  let books=Set(groups.filter{$0.kind=="editable-book-card"}.map(\.id))
  guard ratings.allSatisfy({books.contains($0.key) && (0...5).contains($0.value)}) else{return false}
  var ids=Set<String>(),lines=0;for g in groups{
   guard ptKey(g.key),ptKey(g.kind),ptID(g.id),ids.insert(g.id).inserted,g.fields.count<=128,Set(g.fields.map(\.key)).count==g.fields.count else{return false}
   for f in g.fields {guard ptID(f.id),ids.insert(f.id).inserted,ptKey(f.key),["text","heading","task"].contains(f.kind),f.lineCount>0,f.lineCount<=Int.max-lines else{return false};lines+=f.lineCount}
  }
  return !layoutAttached || lines==1+body.utf8.reduce(0){$0+($1==10 ? 1:0)}
 }
 /// Offsets are computed only for this body; never serialize offsets.
 func fieldRanges(body:String)->[String:NSRange]? {
  guard layoutAttached,isValid(body:body) else{return nil}
  var ends=[Int]();for (i,x) in body.utf16.enumerated() where x==10{ends.append(i)}
  ends.append(body.utf16.count);var row=0;var ranges=[String:NSRange]();for g in groups{for field in g.fields{
   let start=row==0 ? 0:ends[row-1]+1;row+=field.lineCount;let end=ends[row-1]
   ranges[field.id]=NSRange(location:start,length:end-start)
  }};return ranges
 }
 /// Replace a single specified field, preserving canonical body, exact other fields and runs.
 func replacingField(id:String,expected:String,with value:String,body:String,runs:[RichRun])->(String,[RichRun],Self)? {
  guard let range=fieldRanges(body:body)?[id] else{return nil}
  let old=(body as NSString).substring(with:range);guard old.utf16.elementsEqual(expected.utf16) else{return nil}
  if old.utf16.elementsEqual(value.utf16){return(body,runs,self)}
  let next=(body as NSString).replacingCharacters(in:range,with:value);var p=self
  for gi in p.groups.indices{for fi in p.groups[gi].fields.indices where p.groups[gi].fields[fi].id==id {
   p.groups[gi].fields[fi].lineCount=1+value.utf8.reduce(0){$0+($1==10 ? 1:0)}
  }}
  guard p.isValid(body:next) else{return nil}
  let d=RichTextCore.replacement(old:old,new:value)
  return(next,RichTextCore.replaceRange(old:body,new:next,runs:runs,start:range.location+d.start,oldEnd:range.location+d.oldEnd,newEnd:range.location+d.newEnd),p)
 }
 func detached()->Self{var p=self;p.layoutAttached=false;return p}
}
struct PaperTemplateDefinition:Decodable,Equatable,Sendable {
 struct Group:Decodable,Equatable,Sendable{let key:String;let kind:String;let fields:[Field]}
 struct Field:Decodable,Equatable,Sendable{let key:String;let kind:String;let lineCount:Int}
 let id:String;let designID:String;let definitionSHA:String;let sourceSHA:String;let initialTitle:String;let initialBody:String
 let initialRuns:[RichRun];let groups:[Group];let pageIcon:String;let showsPageIcon:Bool;let accent:[String];let titleTreatment:String
 func instantiate(localMonth:String)->PaperTemplatePresentation?{
  let gs=groups.map{g in PaperTemplateGroup(id:UUID().uuidString.lowercased(),key:g.key,kind:g.kind,fields:g.fields.map{f in PaperTemplateField(id:UUID().uuidString.lowercased(),key:f.key,kind:f.kind,lineCount:f.lineCount)})}
  let p=PaperTemplatePresentation(version:1,templateId:id,designID:designID,definitionSHA:definitionSHA,layoutAttached:true,groups:gs,selectedMonth:id=="paper-habit-tracker" ? localMonth:nil,completedDates:[],ratings:[:]);return p.isValid(body:initialBody) ? p:nil
 }
}
struct PaperTemplateDefinitions:Decodable,Equatable,Sendable{let format:String;let version:Int;let definitions:[PaperTemplateDefinition];let classicIDs:[String]}

private enum PTWireError:Error{case invalid}
private struct PTWireKey:CodingKey{var stringValue:String;var intValue:Int?{nil};init?(stringValue:String){self.stringValue=stringValue};init?(intValue:Int){return nil}}
private func ptKnown(_ d:Decoder,_ required:Set<String>,_ opt:Set<String>=[])throws{
 let c=try d.container(keyedBy:PTWireKey.self),s=Set(c.allKeys.map(\.stringValue))
 guard required.isSubset(of:s),s.isSubset(of:required.union(opt)) else{throw PTWireError.invalid}
}
extension PaperTemplateField{
 init(from d:Decoder)throws{try ptKnown(d,["id","key","kind","lineCount"]);let c=try d.container(keyedBy:CodingKeys.self)
 self.init(id:try c.decode(String.self,forKey:.id),key:try c.decode(String.self,forKey:.key),kind:try c.decode(String.self,forKey:.kind),lineCount:try c.decode(Int.self,forKey:.lineCount))}
}
extension PaperTemplateGroup{
 init(from d:Decoder)throws{try ptKnown(d,["id","key","kind","fields"]);let c=try d.container(keyedBy:CodingKeys.self)
 self.init(id:try c.decode(String.self,forKey:.id),key:try c.decode(String.self,forKey:.key),kind:try c.decode(String.self,forKey:.kind),fields:try c.decode([PaperTemplateField].self,forKey:.fields))}
}
extension PaperTemplatePresentation{
 init(from d:Decoder)throws{try ptKnown(d,["version","templateId","designID","definitionSHA","layoutAttached","groups","completedDates","ratings","hiddenDefaultMedia"],["selectedMonth"]);let c=try d.container(keyedBy:CodingKeys.self)
 self.init(version:try c.decode(Int.self,forKey:.version),templateId:try c.decode(String.self,forKey:.templateId),designID:try c.decode(String.self,forKey:.designID),definitionSHA:try c.decode(String.self,forKey:.definitionSHA),layoutAttached:try c.decode(Bool.self,forKey:.layoutAttached),groups:try c.decode([PaperTemplateGroup].self,forKey:.groups),selectedMonth:c.contains(.selectedMonth) ? try c.decode(String.self,forKey:.selectedMonth):nil,completedDates:try c.decode([String].self,forKey:.completedDates),ratings:try c.decode([String:Int].self,forKey:.ratings),hiddenDefaultMedia:try c.decode([String].self,forKey:.hiddenDefaultMedia))}
}
private func ptStructure(_ x:PaperTemplatePresentation)->Bool{
 guard let w=ptWitness[x.templateId],w[0]==x.designID,w[1]==x.definitionSHA,x.groups.count<=128,x.hiddenDefaultMedia.count<=16,x.hiddenDefaultMedia==x.hiddenDefaultMedia.sorted(),Set(x.hiddenDefaultMedia).count==x.hiddenDefaultMedia.count,Set(x.hiddenDefaultMedia).isSubset(of:w[2].split(separator:",").map(String.init)) else{return false}
 let book=x.templateId=="paper-reading-log";let ref=w[3].split(separator:";").map(String.init);if !book && ref.count != x.groups.count{return false}
 for (i,g) in x.groups.enumerated(){guard g.fields.count<=128 else{return false}
 let fs=g.fields.map{$0.key+":"+$0.kind}.joined(separator:",");let sig=g.key+"|"+g.kind+"|"+fs
 if book{if !ref.contains(sig){guard g.key.hasPrefix("entry-"),ptID(String(g.key.dropFirst(6))),ref.last?.split(separator:"|").dropFirst().joined(separator:"|")==g.kind+"|"+fs else{return false}}}
 else if ref[i] != sig{return false}
 };return true
}

private let ptWitness:[String:[String]] = [
"paper-weekly-planner":["week-day-rail","ae8f556f4860760a39947804eea677ad9c0df41d54de3df2cd437dec29535146","","day-planner|day-section-stack|line-4:heading,line-5:heading,line-6:heading,line-7:heading,line-8:heading,line-9:heading,line-10:heading;priorities|ordered-priority-list|line-0:heading,line-1:text,line-2:text,line-3:text"],
"paper-meeting-notes":["meeting-action-minutes","69aca9987708572d6eec8d47680f370b93f036c020d4cb66507b796fa1e85347","","meeting-date|date-and-attendees|line-0:text,line-1:text;agenda|agenda-notes|line-2:heading,line-3:text;actions|action-owner-due|line-6:heading,line-7:text,line-8:text;decisions|decision-log|line-4:heading,line-5:text"],
"paper-daily-journal":["handwritten-ruled-diary","968a187eef0d48ded67596d886321bfbc1466c9acf585170dd4adb08a2845143","k8","today|ruled-journal-entry|line-0:heading,line-1:text,line-2:text;beautiful|memory-callout|line-3:heading,line-4:text;tomorrow|ruled-followup|line-5:heading,line-6:text"],
"paper-habit-tracker":["monthly-habit-bead-calendar","41d95816b9f40c3cf971f51f4d1766f0c9fb5d5e53fba3a9d95fb06862a4e224","p3","habit|habit-name|line-0:text;month|real-month-grid|;weekly-routine|weekly-routine-tasks|line-1:task,line-2:task,line-3:task,line-4:task,line-5:task,line-6:task,line-7:task;reflection|reflection|line-8:text"],
"paper-reading-log":["three-entry-bookshelf-ratings","672214209c0d28043d46e46a34f49f6ca71a977c51127844e2cb165673d0666e","crop0L,p4,p5","reading-entry-one|editable-book-card|line-0:text,line-1:text,line-2:text,line-3:text,line-4:heading,line-5:text,line-6:text;reading-entry-two|editable-book-card|book-title:text,author:text,started:text,finished:text,thoughts:text,favorite-passage:text,what-i-learned:text;reading-entry-three|editable-book-card|book-title:text,author:text,started:text,finished:text,thoughts:text,favorite-passage:text,what-i-learned:text"],
"paper-project-brief":["flag-milestone-brief","45a66c5ae7ccb919bef81649d4c48dd183c49487a19055a86e873941f970f196","","goal|goal-rule|line-0:heading,line-1:text;milestones|milestone-owner|line-3:heading,line-4:text,line-5:text;scope|scope-writing|line-2:heading;success|success-criteria|line-6:heading,line-7:text"],
"daily-planner":["focus-time-dayplan","3c5c3ae2d015ce3b102eda7444737697f0adb66439c148ffa47422404eac558e","","section-1|focus-date-callout|line-0:heading,line-1:text,line-2:text;section-2|ordered-priorities|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|three-time-slot-schedule|line-7:heading,line-8:text,line-9:text,line-10:text;section-4|two-prompt-reflection|line-11:heading,line-12:text,line-13:text"],
"weekly-review":["four-quadrant-week-review","caeec0580f22bf1f1f2195e0126a0160af85c805fe225bb15a2e1b0456db8475","","section-1|wins-tally-writing|line-0:heading,line-1:text;section-2|lesson-reflection|line-2:heading,line-3:text,line-4:text;section-3|open-commitment-list|line-5:heading,line-6:text;section-4|next-week-priority-panel|line-7:heading,line-8:text,line-9:text"],
"project-plan":["objective-scope-risk-roadmap","8aa2796e097a49468ab57d4b2ba9cb1b896fb3f788ce97874437b706e9952d72","","section-1|outcome-and-success-fields|line-0:heading,line-1:text,line-2:text;section-2|included-excluded-comparison|line-3:heading,line-4:text,line-5:text;section-3|milestone-step-ledger|line-6:heading,line-7:text,line-8:text,line-9:text;section-4|risk-mitigation-pairs|line-10:heading,line-11:text,line-12:text;section-5|next-action-list|line-13:heading,line-14:text"],
"study-notes":["cornell-study-page","fa67cfece9004b03959f7b4480ddae9c103ea25e2a7e5b4305829333b148c545","","section-1|course-topic-date|line-0:heading,line-1:text,line-2:text;section-2|cornell-concept-definition-example|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|cue-question-column|line-7:heading,line-8:text;section-4|recall-prompt-writing|line-9:heading,line-10:text;section-5|review-date-plan|line-11:heading,line-12:text"],
"reading-journal":["single-book-quote-journal","cc5f07a0be588b9f34eba80a0f64e49995ff36c2c91e6262b9c3673ec3af6368","","section-1|single-book-bibliography|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|key-idea-summary|line-4:heading,line-5:text;section-3|passage-quote-with-page|line-6:heading,line-7:text,line-8:text;section-4|application-reflection|line-9:heading,line-10:text"],
"research-brief":["evidence-source-ledger","2818c72780fef2f49634ceca17786a6f67998f4188dee371c25887785be2b8ba","","section-1|research-question-focus|line-0:heading,line-1:text,line-2:text;section-2|source-date-evidence-table|line-3:heading,line-4:text,line-5:text;section-3|analysis-limitations-pair|line-6:heading,line-7:text,line-8:text;section-4|next-inquiry-source|line-9:heading,line-10:text,line-11:text"],
"brainstorm":["three-idea-index-cards","32989baefcf2bb6a99824e01c3171ec7588b78a0b58ed39e683f934947553ec8","","section-1|problem-prompt|line-0:heading,line-1:text;section-2|three-editable-idea-cards|line-2:heading,line-3:text,line-4:text,line-5:text;section-3|combination-link-notes|line-6:heading,line-7:text;section-4|smallest-experiment|line-8:heading,line-9:text"],
"travel-plan":["journey-itinerary-timeline","bae1edf8a8a6faf9e956d7918588b9ea44669f80761eeccb0c93d350b2a2e5fc","","section-1|destination-date-fields|line-0:heading,line-1:text,line-2:text;section-2|transport-stay-pair|line-3:heading,line-4:text,line-5:text;section-3|day-itinerary-timeline|line-6:heading,line-7:text,line-8:text;section-4|documents-budget-contact|line-9:heading,line-10:text,line-11:text,line-12:text"],
"gratitude-journal":["three-gratitudes-memory-page","7cc08bd00ef09573b3a555707025e44a6c580abac39bf84760d6db1247ffc5ab","p8","section-1|today-date-strip|line-0:heading,line-1:text;section-2|three-numbered-gratitudes|line-2:heading,line-3:text,line-4:text,line-5:text;section-3|moment-memory-card|line-6:heading,line-7:text;section-4|gentle-reflection|line-8:heading,line-9:text"],
"habit-checklist":["daily-real-checklist-progress","880fd578bfa792eb540e949d3fe8352d30c8a348977ac29ed0b5fb4553558058","","section-1|habit-daily-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task"],
"grocery-list":["market-checklist-sections","676542d478e6ea55329417e7805bd49b544777eba48ba06ac4881935136cb38a","","section-1|grocery-category-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task"],
"packing-checklist":["departure-packing-inventory","1548e4ffcff1bba3f30c6ef589cfe6796923d4b48d5a5ac2680f21ec56d4d237","","section-1|packing-departure-task-list|line-0:heading,line-1:text,line-2:task,line-3:task,line-4:task,line-5:task,line-6:task"],
"event-plan":["event-logistics-responsibility-sheet","f45ac0469d9db9bc58f35cc670ef35ca250e13e8edb9aee4a412a6c1a7b5eff8","","section-1|event-date-location-attendance|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|venue-schedule-supplies|line-4:heading,line-5:text,line-6:text,line-7:text;section-3|responsibility-owner-deadline|line-8:heading,line-9:text,line-10:text,line-11:text;section-4|estimated-actual-cost-fields|line-12:heading,line-13:text,line-14:text"],
"interview-notes":["question-answer-observation-sheet","2b3ea1512de51bd3899d134027963e83f3bd3d70e7562cf3ce889b033226e818","","section-1|interview-context-date|line-0:heading,line-1:text,line-2:text;section-2|three-question-answer-blocks|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|evidence-observations|line-7:heading,line-8:text;section-4|followup-question-list|line-9:heading,line-10:text"],
"budget-plan":["planned-actual-budget-ledger","2b6ad1e999851c08d691911aea3d80b9c5fc8d07792f197a0a3023dffbe07e83","","section-1|budget-period|line-0:heading,line-1:text;section-2|expected-actual-income|line-2:heading,line-3:text,line-4:text;section-3|expense-planned-actual-table|line-5:heading,line-6:text,line-7:text,line-8:text;section-4|savings-target-actual|line-9:heading,line-10:text,line-11:text;section-5|adjustment-review|line-12:heading,line-13:text"],
"recipe":["ingredients-method-notebook","7eb71c030904990596005db8082af4216eaf470df4387ced0ca538c1041ee542","p11","section-1|recipe-servings-prep-cook|line-0:heading,line-1:text,line-2:text,line-3:text;section-2|editable-ingredient-quantity|line-4:heading,line-5:text;section-3|three-step-method|line-6:heading,line-7:text,line-8:text,line-9:text;section-4|substitution-next-time|line-10:heading,line-11:text,line-12:text"],
"workout-log":["session-repetition-log","19c61f4cb466ccf9480d27061f7cc0c8ac28176e1b1c2a9806d1fc68ef541a3b","","section-1|session-date-goal|line-0:heading,line-1:text,line-2:text;section-2|exercise-reps-duration-table|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|recovery-feel-rest|line-7:heading,line-8:text,line-9:text;section-4|next-session-adjustment|line-10:heading,line-11:text"],
"learning-roadmap":["milestone-practice-ladder","eb2df0ca825fab95de2a2f4935b254cf79957227a77806eff21c3558565fdcda","","section-1|skill-target-focus|line-0:heading,line-1:text,line-2:text;section-2|milestone-practice-ladder|line-3:heading,line-4:text,line-5:text;section-3|resource-link-list|line-6:heading,line-7:text;section-4|evidence-next-practice|line-8:heading,line-9:text,line-10:text"],
"decision-record":["two-option-decision-sheet","ae14a6102f41a6b7273f1d2c280cb1f1f5f3c5ffe5f149a1ecd3300aac93cb9c","","section-1|context-constraints|line-0:heading,line-1:text,line-2:text;section-2|two-option-tradeoff-comparison|line-3:heading,line-4:text,line-5:text,line-6:text;section-3|decision-and-rationale|line-7:heading,line-8:text,line-9:text;section-4|review-date-condition|line-10:heading,line-11:text,line-12:text"]
]

/// Only the reviewed, exact resource can author a new Paper presentation.
/// Existing saved presentations stay locally readable when catalogues change.
enum PaperDocumentTemplates {
    static let catalog:[String:PaperTemplateDefinition] = {
        #if SWIFT_PACKAGE
        let url=Bundle.module.url(forResource:"template-definitions-v1",withExtension:"json")
        #else
        let url=Bundle.main.url(forResource:"template-definitions-v1",withExtension:"json",subdirectory:"PaperAssets")
        #endif
        guard let url,let data=try? Data(contentsOf:url),paperAssetSHA256(data)=="11440757222fce5cf20dab569e1627a6f97cb92ebe48c8243344a3c5af875422",
              let d=try? JSONDecoder().decode(PaperTemplateDefinitions.self,from:data),
              d.format=="grapsee-paper-template-definitions",d.version==1,d.definitions.count==25,
              Set(d.definitions.map(\.id)).count==25,Set(d.definitions.map(\.designID)).count==25,
              d.classicIDs==["meeting-notes"] else{return [:]}
        return Dictionary(uniqueKeysWithValues:d.definitions.map{($0.id,$0)})
    }()
    static func resolve(_ p:PaperTemplatePresentation)->PaperTemplateDefinition?{
        guard let d=catalog[p.templateId],d.designID==p.designID,d.definitionSHA==p.definitionSHA else{return nil};return d
    }
    static func prepare(_ template:NoteTemplate,at instant:Date=Date(),zone:TimeZone = .current)->NoteTemplate?{
        guard let d=catalog[template.id] else{return template}
        guard let original=(paperAdditionalTemplates+noteTemplates).first(where:{$0.id==template.id}),original==template else{return nil}
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=zone
        let parts=calendar.dateComponents([.year,.month],from:instant)
        guard let year=parts.year,let month=parts.month,
              let p=d.instantiate(localMonth:String(format:"%04d-%02d",year,month)) else{return nil}
        var out=template;out.preparedPaper=p;return out
    }
    static func defaultCover(_ id:String)->Int?{
        switch id{case "paper-weekly-planner":return 5;case "paper-meeting-notes":return 6;case "travel-plan":return 0;default:return nil}
    }
}
