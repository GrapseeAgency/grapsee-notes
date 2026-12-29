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
        if (try? FileManager.default.destinationOfSymbolicLink(atPath:url.path)) != nil {throw NotesError.unreadable}
        let bytes:Data
        do{
            let values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            guard values.isRegularFile==true,(values.fileSize ?? Self.maxBytes+1)<=Self.maxBytes else{throw NotesError.invalidDocument}
            bytes=try Data(contentsOf:url)
        }catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile{
            let empty=PaperTemplateSnapshot();guard valid(empty) else{throw NotesError.invalidDocument};return empty
        }
        guard bytes.count<=Self.maxBytes else{throw NotesError.invalidDocument}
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
            guard bytes.count<=Self.maxBytes,try JSONDecoder().decode(Document.self,from:bytes).snapshot==next else{throw NotesError.invalidDocument}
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
