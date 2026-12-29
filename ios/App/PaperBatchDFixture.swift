#if DEBUG
import Foundation
import UIKit

/// True test-only notebook records, not notification deliveries or reference UI.
/// Every archived/deleted/revision row contains a real editable Note snapshot.
enum PaperBatchDFixture {
    static var requested:Bool{ProcessInfo.processInfo.arguments.contains("--paper-batch-d-fixture")}
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    static let displayName="Arafat"
    static let priorBody="# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again."
    static let currentBody="# January release\nThe first release should be available offline. The launch date is 15 January. Choose the final cover before shipping."
    static func uuid(_ n:Int)->UUID{UUID(uuidString:String(format:"00000000-0000-4000-8000-%012x",n))!}
    private static func stamp(_ day:Int,_ h:Int,_ m:Int)->Date{
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        return cal.date(from:DateComponents(year:2026,month:12,day:day,hour:h,minute:m))!
    }
    private struct Seed:Encodable{
        let version=10
        let notes:[Note],folders:[NoteFolder],tags:[NoteTag],collections:[NoteCollection]
        let recentSearches:[String]=[]
        let deletedNotes:[DeletedNote],revisions:[NoteRevision]
    }
    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let dir=support.appendingPathComponent("GrapseePaperBatchD",isDirectory:true)
        let path=dir.appendingPathComponent("notes-v1.json"),store=FileNotesStore(url:path)
        if FileManager.default.fileExists(atPath:path.path){_=try store.snapshot();return store}
        precondition(!FileManager.default.fileExists(atPath:dir.appendingPathComponent("reminders-v1.json").path))
        let names=["Work","Personal","Journal","Ideas","Study","Travel"]
        let folders=names.enumerated().map{NoteFolder(id:$0.element.lowercased(),name:$0.element,art:$0.offset)}
        let tags=[NoteTag(id:"launch",name:"launch",color:2),NoteTag(id:"design",name:"design",color:6)]
        let collections=[NoteCollection(id:"launch-plan",name:"Launch plan",tagIDs:["launch"],description:"Local test collection"),
            NoteCollection(id:"design-notes",name:"Design notes",tagIDs:["design"],description:"Local test collection"),
            NoteCollection(id:"open-tasks",name:"Open checklists",tagIDs:[],description:"Local test collection",paperRules:[.checklist(.open)])]
        func media(_ id:Int,_ name:String,_ value:String,_ time:Date)->NoteAttachment{
            NoteAttachment(id:uuid(id).uuidString.lowercased(),name:name,data:Data(value.utf8),addedAt:time,sourceKind:.file)
        }
        let currentFile=media(2002,"Current launch.txt","Current launch attachment — v5",stamp(28,20,24))
        let priorFile=media(2102,"Prior launch.txt","Prior launch attachment — v4",stamp(28,18,10))
        let archivedFile=media(2040,"Ferry ticket.txt","Synthetic ferry booking attachment",stamp(1,8,0))
        let deletedFile=media(2060,"Winter itinerary.txt","Synthetic deleted note attachment — restore retains bytes",stamp(25,10,0))
        func row(_ id:Int,_ title:String,_ folder:String,_ edited:Date,_ raw:String,cover:Int?=nil,star:Bool=false,pinned:Bool=false,
            archivedAt:Date?=nil,checklist:Bool=false,tags:[String]=[],files:[NoteAttachment]=[])->Note{
            let rich=RichTextCore.importLegacy(raw,kind:checklist ? .checklist:.note)
            precondition(RichTextCore.valid(body:rich.body,version:1,runs:rich.runs))
            return Note(id:uuid(id),title:title,body:rich.body,updatedAt:edited,folderId:folder,pinned:pinned,favorite:star,archived:archivedAt != nil,
                tags:tags,attachments:files,kind:rich.kind,richVersion:1,richRuns:rich.runs,legacyTextSource:raw,paperCoverIndex:cover,archivedAt:archivedAt)
        }
        var notes=[
            row(2,"Product Roadmap","work",stamp(28,20,24),currentBody,cover:5,pinned:true,tags:["launch","design"],files:[currentFile]),
            row(3,"Meeting Notes","work",stamp(28,15,10),"Discuss the product review. Check local version history.",cover:6,pinned:true,tags:["design"]),
            row(4,"Ideas & Experiments","ideas",stamp(27,23,46),"Explore a new local notebook idea.",cover:7,star:true),
            row(5,"Weekend Plans","personal",stamp(27,18,30),"Book train tickets and set a private local reminder.",cover:8,star:true),
            row(10,"Birds of the wetlands","study",stamp(26,11,15),"Kingfisher field note.",cover:3,star:true),
            row(8,"A river in bloom","journal",stamp(25,16,21),"A quiet river in bloom.",cover:0,star:true),
            row(6,"Launch checklist","work",stamp(24,17,42),"- [ ] Choose the final launch cover\n- [ ] Check offline search\n- [x] Review the beta\n- [x] Confirm the first release",cover:1,checklist:true,tags:["launch"])
        ]
        for i in 0...16 {notes.append(row(100+i,"Local page "+String(i+1),names[i%6].lowercased(),stamp(20-i,9,i),"Private synthetic notebook page "+String(i+1)))}
        let archiveTitles=["Summer ferry times","Bedtime stories","Lake house booking","Wetland field trip","Café shortlist","Notes from the cabin"]
        let archiveDays=[22,19,18,15,11,7],archiveCovers=[0,4,10,3,9,7]
        for (i,title) in archiveTitles.enumerated(){
            let time=stamp(archiveDays[i],9,15)
            // Actual fixture edit and archive chronology differ. Every edit
            // occurs before archival; sorting by edited would reverse the six.
            let edited=stamp(1+i,8,0)
            notes.append(row(40+i,title,i==0 ? "travel":"journal",edited,"Archived synthetic page: "+title,cover:archiveCovers[i],archivedAt:time,files:i==0 ? [archivedFile]:[]))
        }
        let titles=["Winter break","Breakfast club","Postcards from home","Habit tracker"],daysAgo=[3,11,19,28],covers=[7,9,10,6]
        let calendar=Calendar.current
        let deleted=try titles.enumerated().map{(i,title)->DeletedNote in
            guard let day=calendar.date(byAdding:.day,value:-daysAgo[i],to:calendar.startOfDay(for:Date())),
                  let time=calendar.date(bySettingHour:10,minute:0,second:0,of:day) else{throw NotesError.invalidDocument}
            return DeletedNote(note:row(60+i,title,"personal",time,"Deleted synthetic page: "+title,cover:covers[i],tags:i==0 ? ["design"]:[],files:i==0 ? [deletedFile]:[]),deletedAt:time)
        }
        let times=[stamp(28,18,10),stamp(27,16,17),stamp(24,9,0),stamp(22,14,20)]
        let bodies=[priorBody,"# January release\nPrepare a native review.","# Product direction\nReview the first local prototype.","# Draft\nCapture ideas in the notebook."]
        let revisions=times.enumerated().map{(i,time) in NoteRevision(id:uuid(500+i),note:row(2,"Product Roadmap","work",time,bodies[i],cover:5,pinned:true,tags:["launch","design"],files:i==0 ? [priorFile]:[]),capturedAt:time)}
        precondition(notes.filter{!$0.archived}.count==24 && notes.filter{$0.archived}.count==6)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try JSONEncoder().encode(Seed(notes:notes,folders:folders,tags:tags,collections:collections,deletedNotes:deleted,revisions:revisions)).write(to:path,options:.withoutOverwriting)
        let s=try store.snapshot()
        precondition(s.notes==notes && s.deletedNotes==deleted && s.revisions==revisions && s.collections==collections)
        precondition(!FileManager.default.fileExists(atPath:dir.appendingPathComponent("reminders-v1.json").path))
        return store
    }
}
#endif
