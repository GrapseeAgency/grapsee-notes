#if DEBUG
import Foundation
import UIKit

/// Explicit Batch A test-only notebook, completely separate from the
/// user's application store and from Phase 1. Actual private attachment
/// bytes and real model records exercise native search rather than mock counts.
enum PaperBatchAFixture {
    static var requested:Bool {
        ProcessInfo.processInfo.arguments.contains("--paper-batch-a-fixture")
    }
    private static var searchDistinctFixture:Bool {
        requested && ProcessInfo.processInfo.arguments.contains("--paper-batch-a-search-distinct-fixture")
    }
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    private static func uuid(_ number:Int)->UUID {
        UUID(uuidString:String(format:"00000000-0000-4000-8000-%012x",number))!
    }
    private static func instant(_ day:Int,_ hour:Int,_ minute:Int)->Date{
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:0)!
        return calendar.date(from:DateComponents(year:2026,month:12,day:day,hour:hour,minute:minute))!
    }
    private struct Seed:Encodable{
        let version=9
        let notes:[Note],folders:[NoteFolder],tags:[NoteTag],collections:[NoteCollection],recentSearches:[String]
    }
    private static func png(second:Bool=false)->Data {
        // An actual tiny synthetic image, not a UI/reference or an app cover.
        let format=UIGraphicsImageRendererFormat();format.scale=1
        return UIGraphicsImageRenderer(size:CGSize(width:24,height:24),format:format).pngData{ctx in
            UIColor(red:0.24,green:0.55,blue:0.46,alpha:1).setFill()
            if second{UIColor(red:0.45,green:0.32,blue:0.59,alpha:1).setFill()}
            ctx.fill(CGRect(x:0,y:0,width:24,height:24))
            UIColor.white.setFill();ctx.fill(CGRect(x:6,y:6,width:12,height:12))
        }
    }
    private static func pdf()->Data {
        let rect=CGRect(x:0,y:0,width:120,height:160)
        return UIGraphicsPDFRenderer(bounds:rect).pdfData{ctx in
            ctx.beginPage()
            ("Synthetic scan" as NSString).draw(at:CGPoint(x:10,y:14),withAttributes:[.font:UIFont.systemFont(ofSize:12)])
        }
    }
    private static func wave()->Data {
        // Valid 0.1-second PCM mono silent WAV, not fabricated type metadata.
        let samples=800,bytes=samples*2
        var d=Data()
        func ascii(_ value:String){d.append(contentsOf:value.utf8)}
        func u16(_ value:UInt16){d.append(UInt8(truncatingIfNeeded:value));d.append(UInt8(truncatingIfNeeded:value>>8))}
        func u32(_ value:UInt32){for shift in [0,8,16,24]{d.append(UInt8(truncatingIfNeeded:value>>shift))}}
        ascii("RIFF");u32(UInt32(36+bytes));ascii("WAVEfmt ");u32(16)
        u16(1);u16(1);u32(8000);u32(16000);u16(2);u16(16)
        ascii("data");u32(UInt32(bytes));d.append(Data(repeating:0,count:bytes));return d
    }
    private static func attachments(_ index:Int)throws->[NoteAttachment]{
        var values:[NoteAttachment]=[]
        func add(_ seq:Int,_ name:String,_ data:Data,_ kind:NoteAttachmentKind){
            values.append(NoteAttachment(id:uuid(10000+index*10+seq).uuidString.lowercased(),name:name,data:data,sourceKind:kind))
        }
        if index<14{add(0,"Sample image.png",png(),.image)}
        if searchDistinctFixture && index==0{
            // Two genuine different images belong to ONE original note.
            let extra=png(second:true)
            precondition(extra != values[0].data && UIImage(data:extra) != nil)
            add(5,"Second sample image.png",extra,.image)
            // Genuine WAV bytes imported as a file, never an app recording.
            add(6,"Imported audio.wav",wave(),.file)
        }
        if index>=6 && index<10{add(1,"Scanned document.pdf",pdf(),.scan)}
        if index>=11 && index<14{add(2,"Synthetic silence.wav",wave(),.audio)}
        if index>=14 && index<19{
            let id=uuid(10000+index*10+3).uuidString.lowercased()
            let doc=DrawingDocument(id:id,title:"Synthetic sketch",width:64,height:64)
            guard doc.isValid else{throw NotesError.invalidDocument}
            let data=try DrawingDocumentCodec.encode(doc)
            values.append(NoteAttachment(id:id,name:"Synthetic sketch.gdraw",data:data,sourceKind:.drawing))
            guard try decodeDrawingNoteAttachment(values.last!)?.id==id else{throw NotesError.invalidDocument}
        }
        if index>=15 && index<24{add(4,"Synthetic document.txt",Data("Fixture text".utf8),.file)}
        return values
    }
    private static func checkList(_ index:Int)->Bool {
        [2,6,8,10,12,14].contains(index)
    }
    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let dir=support.appendingPathComponent(searchDistinctFixture ? "GrapseePaperBatchASearchDistinct":"GrapseePaperBatchA",isDirectory:true)
        let path=dir.appendingPathComponent("notes-v1.json")
        let store=FileNotesStore(url:path)
        if FileManager.default.fileExists(atPath:path.path){_=try store.snapshot();return store}
        let folderSpecs=[("Work",6),("Personal",5),("Journal",3),("Ideas",4),("Study",4),("Travel",2)]
        let folders=folderSpecs.enumerated().map{NoteFolder(id:$0.element.0.lowercased(),name:$0.element.0,art:$0.offset)}
        let tags=[NoteTag(id:"launch",name:"launch"),NoteTag(id:"design",name:"design",color:2),NoteTag(id:"personal",name:"personal",color:3)]
        let work:[(Int,String,String,Date,Int?)]=[
            (2,"Product Roadmap","The launch date is 15 January.",instant(28,20,24),nil),
            (3,"Meeting Notes","Confirm the launch date with Sakib.",instant(28,15,10),nil),
            (6,"Launch checklist","Everything we need before launch.\n- [ ] Confirm assets",instant(24,17,42),1),
            (7,"Design review","Pick a cover for the launch post.",instant(23,9,15),2),
            // The reference's last-edited ordering contradicts its final
            // two date captions. Keep actual chronological sort; these
            // controlled fixture timestamps make all six identities/order real.
            (4,"Ideas & Experiments","Explore new ideas.",instant(22,23,46),nil),
            (8,"A river in bloom","A small drawing study.",instant(18,16,21),0)
        ]
        var notes:[Note]=[]
        for (index,spec) in work.enumerated(){
            notes.append(Note(id:uuid(spec.0),title:spec.1,body:spec.2,updatedAt:spec.3,folderId:"work",
                pinned:index<2,tags:index<4 ? ["launch"]:[],attachments:try attachments(index),
                kind:checkList(index) ? .checklist:.note,paperCoverIndex:spec.4))
        }
        var index=6
        for (name,count) in folderSpecs.dropFirst(){
            for offset in 0..<count{
                let title=name+" notebook "+String(offset+1)
                let body=checkList(index) ? "- [ ] Synthetic task":"Synthetic comparison content"
                notes.append(Note(id:uuid(100+index),title:title,body:body,updatedAt:instant(15,12,index%60),folderId:name.lowercased(),
                    tags:name=="Personal" ? ["personal"]:name=="Ideas" ? ["design"]:[],attachments:try attachments(index),
                    kind:checkList(index) ? .checklist:.note))
                index += 1
            }
        }
        precondition(notes.count==24 && notes.filter{$0.folderId=="work"}.count==6)
        precondition(notes.filter{$0.kind == .checklist}.count==6)
        if searchDistinctFixture{
            let original=notes.first{$0.id==uuid(2)}!
            precondition(original.attachments.count==3 && Set(original.attachments.map(\.id)).count==3)
            precondition(notes.flatMap(\.attachments).filter{$0.sourceKind == .image}.count==15)
            precondition(notes.filter{$0.attachments.contains(where:{$0.sourceKind == .image})}.count==14)
            precondition(notes.filter{$0.attachments.contains(where:{$0.sourceKind == .audio})}.count==3)
            precondition(notes.filter{$0.attachments.contains(where:{$0.sourceKind == .file})}.count==10)
        }
        let data=try JSONEncoder().encode(Seed(notes:notes,folders:folders,tags:tags,collections:[],
            recentSearches:["product roadmap","weekend","garden sketches"]))
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try data.write(to:path,options:.withoutOverwriting)
        let check=try store.snapshot()
        precondition(check.notes.count==24 && check.folders.count==6 && check.tags.count==3 && check.recentSearches.count==3)
        return store
    }
}
#endif
