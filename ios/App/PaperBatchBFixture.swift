#if DEBUG
import Foundation
import UIKit

/// Separate genuine native reference notebooks for Batch B. A fresh
/// creation variant omits the existing "design"/"Open tasks" identities
/// because the supplied create references otherwise ask to duplicate them.
enum PaperBatchBFixture{
    static var creation:Bool{ProcessInfo.processInfo.arguments.contains("--paper-batch-b-create-fixture")}
    static var requested:Bool{creation || ProcessInfo.processInfo.arguments.contains("--paper-batch-b-fixture")}
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    private static func uuid(_ n:Int)->UUID{UUID(uuidString:String(format:"00000000-0000-4000-8000-%012x",n))!}
    private static func d(_ day:Int,_ h:Int,_ m:Int)->Date{
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:0)!
        return calendar.date(from:DateComponents(year:2026,month:12,day:day,hour:h,minute:m))!
    }
    private struct Seed:Encodable{
        let version=8
        let notes:[Note],folders:[NoteFolder],tags:[NoteTag],collections:[NoteCollection]
        let recentSearches:[String]=[]
    }
    private static func pdf()->Data{
        let bounds=CGRect(x:0,y:0,width:180,height:240)
        return UIGraphicsPDFRenderer(bounds:bounds).pdfData{ctx in
            for i in 1...2{
                ctx.beginPage()
                let label="Synthetic launch brief — page "+String(i)
                (label as NSString).draw(at:CGPoint(x:12,y:18),withAttributes:[.font:UIFont.systemFont(ofSize:12)])
            }
        }
    }
    private static func membership(_ n:Int)->[String]{
        var tags:[String]=[]
        let sets:[(String,Set<Int>)]=[
            ("design",[2,3,4,8,6,7,9]),("launch",[2,3,6,7]),("meeting",[3,100,101]),
            ("personal",[5,10,102,103,104,105]),("travel",[10,106]),
            ("reading",[9,107,108,109]),("ideas",[4,110,111]),("research",[2,7,112,113,114])
        ]
        for (tag,ids) in sets where ids.contains(n) && !(creation && tag=="design"){tags.append(tag)}
        return tags
    }
    private static func attachments(_ n:Int)->[NoteAttachment]{
        if n==2{return [NoteAttachment(id:uuid(2002).uuidString.lowercased(),name:"Launch brief.pdf",data:pdf())]}
        if [3,4,6,8,100,101,102,103].contains(n){
            return [NoteAttachment(id:uuid(2000+n).uuidString.lowercased(),name:"Synthetic file.txt",data:Data("Local fixture text".utf8))]
        }
        return []
    }
    private static func rawBody(_ id:Int)->String{
        switch id{
        case 2:
            return "# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again, even without a connection.\n\n## Before we ship\n- [x] Test offline search\n- [x] Review the new folder icons\n- [x] Check the dark theme\n- [ ] Choose the launch cover\n- [ ] Record the walkthrough"
        case 5:
            return "- [x] Choose a destination\n- [x] Pack the small bag\n- [ ] Book train tickets"
        case 6:
            return "- [x] Prepare project\n- [x] Confirm release notes\n- [x] Review assets\n- [x] Confirm launch time\n- [ ] Test the offline editor\n- [ ] Check the final labels\n- [ ] Confirm the checklist\n- [ ] Prepare support notes"
        case 9:
            return "- [x] Read chapter one\n- [ ] Finish A Room of One’s Own\n- [ ] Write a short reflection"
        default:return "Synthetic note for a real local collection."
        }
    }
    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let dir=support.appendingPathComponent(creation ? "GrapseePaperBatchBCreate":"GrapseePaperBatchB",isDirectory:true)
        let path=dir.appendingPathComponent("notes-v1.json"),store=FileNotesStore(url:path)
        if FileManager.default.fileExists(atPath:path.path){_=try store.snapshot();return store}
        let folderSpecs=[("Work",6),("Personal",5),("Journal",3),("Ideas",4),("Study",4),("Travel",2)]
        let folders=folderSpecs.enumerated().map{NoteFolder(id:$0.element.0.lowercased(),name:$0.element.0,art:$0.offset)}
        let tagSpecs=[("design",6),("launch",2),("meeting",4),("personal",0),("travel",5),("reading",1),("ideas",7),("research",3)]
        let tags:[NoteTag]=tagSpecs.compactMap{name,color in
            creation && name=="design" ? nil:NoteTag(id:name,name:name,color:color)
        }
        let allCollections=[
            NoteCollection(id:"open-tasks",name:"Open tasks",tagIDs:[],matchAll:true,description:"Unchecked items",paperRules:[.checklist(.open),.location(.active)]),
            NoteCollection(id:"with-files",name:"With files",tagIDs:[],matchAll:true,description:"Has an attachment",paperRules:[.attachment(true)]),
            NoteCollection(id:"this-week",name:"This week",tagIDs:[],matchAll:true,description:"Edited in the last 7 days",paperRules:[.editedWithinDays(7)])
        ]
        let collections=creation ? allCollections.filter{$0.id != "open-tasks"}:allCollections
        var notes:[Note]=[]
        func append(_ id:Int,_ name:String,_ folder:String,_ whenEdited:Date,cover:Int?=nil,pinned:Bool=false,favorite:Bool=false){
            let isChecklist=[2,5,6,9].contains(id),raw=rawBody(id)
            let rich=RichTextCore.importLegacy(raw,kind:isChecklist ? .checklist:.note)
            precondition(RichTextCore.valid(body:rich.body,version:1,runs:rich.runs))
            notes.append(Note(id:uuid(id),title:name,body:rich.body,updatedAt:whenEdited,folderId:folder,
                pinned:pinned,favorite:favorite,tags:membership(id),attachments:attachments(id),kind:rich.kind,
                richVersion:1,richRuns:rich.runs,legacyTextSource:raw,paperCoverIndex:cover))
        }
        append(2,"Product Roadmap","work",d(28,20,24),pinned:true)
        append(3,"Meeting Notes","work",d(28,15,10),pinned:true)
        append(4,"Ideas & Experiments","work",d(27,23,46),favorite:true)
        append(8,"A river in bloom","work",d(25,16,21),cover:0,favorite:true)
        append(6,"Launch checklist","work",d(24,17,42),cover:1)
        append(7,"Design review","work",d(23,9,15),cover:2)
        append(5,"Weekend Plans","personal",d(27,18,30),favorite:true)
        append(9,"Reading list","study",d(22,19,0),cover:4)
        append(10,"Birds of the wetlands","travel",d(26,11,15),cover:3,favorite:true)
        var next=100
        for(name,count) in folderSpecs{
            let existing=notes.filter{$0.folderId==name.lowercased()}.count
            for offset in existing..<count{
                let edited=next<=102 ? d(26,9,next-100):d(10,12,(next-100)%60)
                append(next,name+" notebook "+String(offset+1),name.lowercased(),edited)
                next+=1
            }
        }
        precondition(notes.count==24 && notes.filter{$0.folderId=="work"}.count==6)
        precondition(notes.filter{!$0.attachments.isEmpty}.count==9)
        precondition(paperCollectionPreview(notes,rules:[.checklist(.open),.location(.active)],matchAll:true,now:now).count==4)
        precondition(paperCollectionPreview(notes,rules:[.editedWithinDays(7)],matchAll:true,now:now).count==12)
        let counts=Dictionary(uniqueKeysWithValues:tags.map{tag in(tag.id,notes.filter{$0.tags.contains(tag.id)}.count)})
        for (tag,count) in ["design":7,"launch":4,"meeting":3,"personal":6,"travel":2,"reading":4,"ideas":3,"research":5] where !creation || tag != "design"{precondition(counts[tag]==count)}
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try JSONEncoder().encode(Seed(notes:notes,folders:folders,tags:tags,collections:collections)).write(to:path,options:.withoutOverwriting)
        let actual=try store.snapshot()
        precondition(actual.notes.count==24&&actual.tags.count==(creation ? 7:8)&&actual.collections.count==(creation ? 2:3))
        return store
    }
}
#endif
