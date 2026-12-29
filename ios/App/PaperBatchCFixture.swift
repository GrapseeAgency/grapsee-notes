#if DEBUG
import Foundation
import UIKit
import CryptoKit

/// Actual disposable private note records and attachment bytes, never a
/// reference screenshot. Original separated art is injected only by CI into
/// the disposable unsigned Simulator debug app after its normal build hash.
enum PaperBatchCFixture {
    static var requested:Bool{ProcessInfo.processInfo.arguments.contains("--paper-batch-c-fixture")}
    static let now=ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    static func uuid(_ n:Int)->UUID{UUID(uuidString:String(format:"00000000-0000-4000-8000-%012x",n))!}
    private static func d(_ day:Int,_ h:Int,_ m:Int)->Date{
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        return cal.date(from:DateComponents(year:2026,month:12,day:day,hour:h,minute:m))!
    }
    private struct Seed:Encodable {
        let version=9
        let notes:[Note],folders:[NoteFolder],tags:[NoteTag]
        let collections:[NoteCollection]=[],recentSearches:[String]=[]
    }
    private static func media(_ name:String,_ ext:String,_ expect:String)throws->Data{
        guard let url=Bundle.main.url(forResource:name,withExtension:ext) else{throw NotesError.invalidDocument}
        let bytes=try Data(contentsOf:url)
        guard SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined()==expect else{throw NotesError.invalidDocument}
        return bytes
    }
    private static func pdf(_ name:String,_ pages:Int)->Data{
        let bounds=CGRect(x:0,y:0,width:612,height:792)
        return UIGraphicsPDFRenderer(bounds:bounds).pdfData{ctx in
            for i in 1...pages {
                ctx.beginPage()
                (name as NSString).draw(at:CGPoint(x:36,y:42),withAttributes:[.font:UIFont.boldSystemFont(ofSize:22)])
                ("Synthetic local document — page \(i) of \(pages)" as NSString).draw(at:CGPoint(x:36,y:92),withAttributes:[.font:UIFont.systemFont(ofSize:18)])
            }
        }
    }
    private static func smallImage(_ i:Int)throws->Data{
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let image=UIGraphicsImageRenderer(size:CGSize(width:96,height:96),format:format).image{ctx in
            UIColor(red:CGFloat(225-i*3)/255,green:CGFloat(238-i)/255,blue:CGFloat(217+i)/255,alpha:1).setFill()
            ctx.fill(CGRect(x:0,y:0,width:96,height:96))
            UIColor(red:CGFloat(28+i*8)/255,green:CGFloat(80+i*7)/255,blue:135/255,alpha:1).setFill()
            ctx.cgContext.fillEllipse(in:CGRect(x:CGFloat(13+i),y:29,width:34,height:34))
        }
        guard let data=image.pngData() else{throw NotesError.invalidDocument};return data
    }
    /// Actual generated document input for the application's native image
    /// filter, perspective/crop, OCR and PDF pipeline. Not camera proof.
    static func scanPages()throws->[Data]{
        precondition(requested)
        let size=CGSize(width:1100,height:1510)
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        return try (1...2).map{page in
            let image=UIGraphicsImageRenderer(size:size,format:format).image{ctx in
                let ink=UIColor(red:35/255,green:52/255,blue:65/255,alpha:1)
                UIColor(red:121/255,green:118/255,blue:108/255,alpha:1).setFill();ctx.fill(CGRect(origin:.zero,size:size))
                UIColor(red:1,green:254/255,blue:249/255,alpha:1).setFill();ctx.fill(CGRect(x:45,y:55,width:1010,height:1400))
                func line(_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ bold:Bool=false,_ serif:Bool=false){
                    let font=serif ? (UIFont(name:"Georgia-Bold",size:size) ?? .boldSystemFont(ofSize:size)):(bold ? .boldSystemFont(ofSize:size):.systemFont(ofSize:size))
                    (value as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[.font:font,.foregroundColor:ink])
                }
                line("Grapsee",105,98,43,true);line("28 DEC 2026",790,113,24,true)
                ctx.cgContext.setStrokeColor(ink.cgColor);ctx.cgContext.setLineWidth(3)
                ctx.cgContext.move(to:CGPoint(x:105,y:180));ctx.cgContext.addLine(to:CGPoint(x:995,y:180));ctx.cgContext.strokePath()
                line("Launch brief",105,214,82,true,true)
                line("Grapsee Notes   /   January release",105,322,34,true)
                line("What we are testing",105,445,44,true)
                line("Can a new reader find a page from last week?",105,528,32)
                line("Try the folder view, search and tags with a full library.",105,578,31)
                line("Repeat the same steps without a connection.",105,628,32)
                line("Final review",105,750,44,true)
                let checks=["Readability in both themes","Pen pressure and palm rejection","Opening a scan from a note"]
                for (i,t) in checks.enumerated(){
                    let y=CGFloat(835+i*82)
                    ctx.cgContext.stroke(CGRect(x:108,y:y+6,width:26,height:26))
                    line(t,158,y,34)
                }
                line("Ready for review",105,1180,41,true,true)
                ctx.cgContext.move(to:CGPoint(x:105,y:1310));ctx.cgContext.addLine(to:CGPoint(x:995,y:1310));ctx.cgContext.strokePath()
                line("Product team",105,1343,29,true);line("\(page) / 2",930,1343,29)
            }
            guard let data=image.pngData() else{throw NotesError.invalidDocument}
            return data
        }
    }
    static func store()throws->FileNotesStore{
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let dir=support.appendingPathComponent("GrapseePaperBatchC",isDirectory:true)
        let path=dir.appendingPathComponent("notes-v1.json"),store=FileNotesStore(url:path)
        if FileManager.default.fileExists(atPath:path.path){_=try store.snapshot();return store}
        let folders=["Work","Personal","Journal","Ideas","Study","Travel"].enumerated().map{NoteFolder(id:$0.element.lowercased(),name:$0.element,art:$0.offset)}
        let tags=[NoteTag(id:"launch",name:"launch",color:2),NoteTag(id:"design",name:"design",color:6)]
        let bird=try media("paper-batch-c-kingfisher","png","4522a32629318ea8ea895a7dfe6a017f0036885513a3317636580d2938b027ca")
        let boat=try media("paper-batch-c-boat","png","066c616e52e85a0b7d30bdd468fccb02f6150686a3d336d68c7a5562d722794c")
        let audio=try media("paper-batch-c-audio","m4a","6f4ba31d549d7550c1de6de51a55771f7529c0fcff58ae77a626818fa604a1d8")
        guard let daisy=UIImage(named:"paper_book1l")?.pngData() else{throw NotesError.invalidDocument}
        func attachment(_ id:Int,_ name:String,_ data:Data,_ kind:NoteAttachmentKind,_ added:Date)->NoteAttachment{
            NoteAttachment(id:uuid(id).uuidString.lowercased(),name:name,data:data,addedAt:added,sourceKind:kind)
        }
        let product="# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again, even without a connection.\n\n## Before we ship\n- [x] Test offline search\n- [x] Review the new folder icons\n- [x] Check the dark theme\n- [ ] Choose the launch cover\n- [ ] Record the walkthrough"
        let launch="- [ ] Test the offline editor\n- [ ] Export a notebook as a PDF\n- [ ] Check the app icon on Android\n- [ ] Schedule the launch post\n- [x] Review the privacy notice\n- [x] Check search results\n- [x] Finalise the colour palette\n- [x] Share the beta build"
        var notes:[Note]=[]
        func add(_ id:Int,_ title:String,_ folder:String,_ edited:Date,_ raw:String,checklist:Bool=false,cover:Int?=nil,pinned:Bool=false,tags:[String]=[],files:[NoteAttachment]=[],due:Date?=nil){
            let rich=RichTextCore.importLegacy(raw,kind:checklist ? .checklist:.note)
            precondition(RichTextCore.valid(body:rich.body,version:1,runs:rich.runs))
            notes.append(Note(id:uuid(id),title:title,body:rich.body,updatedAt:edited,folderId:folder,pinned:pinned,tags:tags,attachments:files,kind:rich.kind,richVersion:1,richRuns:rich.runs,legacyTextSource:raw,paperCoverIndex:cover,checklistDueAt:due))
        }
        let due=ISO8601DateFormatter().date(from:"2027-01-07T00:00:00Z")!
        add(2,"Product Roadmap","work",d(28,20,24),product,checklist:true,cover:5,pinned:true,tags:["launch","design"],files:[
            attachment(2002,"Launch brief.pdf",pdf("Launch brief",2),.file,d(28,20,24))])
        add(6,"Launch checklist","work",d(28,19,50),launch,checklist:true,tags:["launch"],due:due)
        add(3,"Meeting Notes","work",d(28,17,0),"Team sync. Local media.",cover:6,files:[
            attachment(2003,"Monday stand-up.m4a",audio,.audio,d(28,20,20)),
            attachment(3003,"Daisy.png",daisy,.image,d(28,21,10))])
        add(7,"Design review","work",d(28,16,0),"Real local cover samples.",files:[
            attachment(2007,"Cover options.pdf",pdf("Cover options",4),.file,d(28,20,19))])
        add(8,"A river in bloom","ideas",d(28,14,0),"A real attached illustration.",cover:0,files:[attachment(3008,"Sailboat.png",boat,.image,d(28,21,12))])
        add(10,"Birds of the wetlands","study",d(28,13,0),"Local field notebook.",cover:3,files:[
            attachment(3010,"Kingfisher.png",bird,.image,d(28,21,14)),
            attachment(2010,"Field notes.pdf",pdf("Field notes",3),.scan,d(28,20,14))])
        for i in 0...10 {
            let data=try smallImage(i)
            add(100+i,"Local photo "+String(i+1),"personal",d(25,9,i),"Synthetic private test image.",files:[attachment(3100+i,"Local image "+String(i+1)+".png",data,.image,d(25,9,i))])
        }
        let all=notes.flatMap(\.attachments)
        precondition(notes.count==17 && all.filter{$0.sourceKind == .image}.count==14 && all.filter{$0.sourceKind == .file}.count==2 && all.filter{$0.sourceKind == .scan}.count==1 && all.filter{$0.sourceKind == .audio}.count==1)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try JSONEncoder().encode(Seed(notes:notes,folders:folders,tags:tags)).write(to:path,options:.withoutOverwriting)
        let actual=try store.snapshot();precondition(actual.notes==notes)
        return store
    }
}
#endif
