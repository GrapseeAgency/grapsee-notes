#if DEBUG
import Foundation
import UIKit

/// Explicit native simulator fixture only. The regular app store and drawing
/// are untouched. This seed is read by actual NotesBook / DrawingEngine code.
enum PaperPhase1Fixture {
    static var requested: Bool {
        ProcessInfo.processInfo.arguments.contains("--paper-phase1-fixture")
    }
    static let now = ISO8601DateFormatter().date(from:"2026-12-28T22:00:00Z")!
    static let displayName = "Arafat"
    private static func uuid(_ n:Int)->String {
        String(format:"00000000-0000-4000-8000-%012x",n)
    }
    private static func instant(_ day:Int,_ hour:Int,_ minute:Int)->Date {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(secondsFromGMT:0)!
        return c.date(from:DateComponents(year:2026,month:12,day:day,hour:hour,minute:minute))!
    }
    private struct Seed:Encodable {
        let version=6
        let notes:[Note],folders:[NoteFolder]
        let tags:[NoteTag]=[],collections:[NoteCollection]=[],recentSearches:[String]=[]
    }
    static func store() throws -> FileNotesStore {
        precondition(requested)
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let dir=support.appendingPathComponent("GrapseePaperPhase1",isDirectory:true)
        let path=dir.appendingPathComponent("notes-v1.json")
        let store=FileNotesStore(url:path)
        // Preserve state on relaunch; never overwrite previously saved tests.
        if FileManager.default.fileExists(atPath:path.path) { _=try store.snapshot(); return store }
        let specs=[("Work",6),("Personal",5),("Journal",3),("Ideas",4),("Study",4),("Travel",2)]
        let folders=specs.enumerated().map{NoteFolder(id:$0.element.0.lowercased(),name:$0.element.0,art:$0.offset)}
        var notes:[Note]=[
            Note(id:UUID(uuidString:uuid(2))!,title:"Product Roadmap",body:"Milestones",updatedAt:instant(28,20,24),folderId:"work",pinned:true),
            Note(id:UUID(uuidString:uuid(3))!,title:"Meeting Notes",body:"Follow-up",updatedAt:instant(28,15,10),folderId:"work",pinned:true),
            Note(id:UUID(uuidString:uuid(4))!,title:"Ideas & Experiments",body:"New ideas",updatedAt:instant(27,23,46),folderId:"ideas"),
            Note(id:UUID(uuidString:uuid(5))!,title:"Weekend Plans",body:"Plans",updatedAt:instant(27,18,30),folderId:"personal")
        ]
        var n=100
        for (folder,count) in specs {
            for index in notes.filter({$0.folderId==folder.lowercased()}).count..<count {
                notes.append(Note(id:UUID(uuidString:uuid(n))!,title:"\(folder) notebook \(index+1)",body:"Synthetic comparison content",updatedAt:instant(20,12,index),folderId:folder.lowercased()))
                n += 1
            }
        }
        precondition(notes.count==24)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        try JSONEncoder().encode(Seed(notes:notes,folders:folders)).write(to:path,options:.withoutOverwriting)
        let check=try store.snapshot()
        precondition(check.notes.count==24 && check.folders.count==6)
        return store
    }

    /// The supplied p5 painting is a flattened illustration, not original
    /// separated artwork. Import the actual art-only crop on locked Sky and
    /// add three independent editable strokes. Their pixels intentionally
    /// differ from the mockup; never represent this as an original PSD.
    static func drawing() throws -> DrawingDocument {
        precondition(requested)
        guard let url=Bundle.main.url(forResource:"paper-phase1-scene",withExtension:"jpg") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let data=try Data(contentsOf:url)
        guard let image=UIImage(data:data),let cg=image.cgImage else{throw CocoaError(.fileReadCorruptFile)}
        let artwork=DrawingObject(id:uuid(211),kind:"image",toolId:"import.image",points:[DrawingPoint(x:0,y:0),DrawingPoint(x:1,y:1)],imageBase64:data.base64EncodedString(),advancedAssetName:"Imported flattened sample",advancedAssetKind:"jpeg")
        func stroke(_ id:Int,_ color:String,_ start:DrawingPoint,_ end:DrawingPoint)->DrawingObject {
            DrawingObject(id:uuid(id),kind:"stroke",toolId:"pencil.graphite",points:[start,end],color:color,size:10)
        }
        let layers=[
            DrawingLayer(id:uuid(201),name:"Sky",locked:true,objects:[artwork]),
            DrawingLayer(id:uuid(202),name:"Riverbank",objects:[stroke(212,"#A5C170",DrawingPoint(x:0.11,y:0.57),DrawingPoint(x:0.19,y:0.56))]),
            DrawingLayer(id:uuid(203),name:"Boat",objects:[stroke(213,"#D8A44B",DrawingPoint(x:0.44,y:0.77),DrawingPoint(x:0.58,y:0.77))]),
            DrawingLayer(id:uuid(204),name:"Red sail",opacity:0.91,objects:[stroke(214,"#D94F27",DrawingPoint(x:0.45,y:0.43),DrawingPoint(x:0.53,y:0.49))])
        ]
        let frame=DrawingFrame(id:uuid(220),layers:layers)
        let doc=DrawingDocument(id:uuid(200),title:"Paper Phase 1 riverboat",width:cg.width,height:cg.height,background:"#FFFFFF",frames:[frame],activeLayerId:layers[3].id,paperTexture:false)
        guard doc.isValid else{throw CocoaError(.fileReadCorruptFile)}
        return doc
    }
}
#endif
