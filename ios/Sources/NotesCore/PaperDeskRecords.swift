import Foundation
import CSQLite

enum PaperDeskRecordError:Error{case corruptResource,invalidDatabase,invalidInput,stale,storage,unavailable,sqlite(Int32)}
enum DeskValue:Equatable,Sendable,Codable{
    case null,int(Int64),text(String),real(Double)
    var string:String?{if case let .text(s)=self{return s};if case let .int(n)=self{return String(n)};if case let .real(n)=self{return String(n)};return nil}
    var integer:Int64?{if case let .int(n)=self{return n};return nil}
    init(from decoder:Decoder)throws{let c=try decoder.singleValueContainer();if c.decodeNil(){self = .null}else if let v=try? c.decode(Int64.self){self = .int(v)}else if let v=try? c.decode(String.self){self = .text(v)}else{throw PaperDeskRecordError.invalidInput}}
    func encode(to encoder:Encoder)throws{var c=encoder.singleValueContainer();switch self{case .null:try c.encodeNil();case let .int(n):try c.encode(n);case let .text(s):try c.encode(s);case let .real(x):try c.encode(x)}}
}
typealias DeskRow=[String:DeskValue]
struct DeskCommand:Codable,Sendable{let name:String,args:DeskRow}
struct DeskRecordFace:Equatable,Sendable{let heading,metric,detail,action:String;let owner:String?;let series:[Double]}
struct DeskRecordSnapshot:Equatable,Sendable{let revision:Int64;let face:DeskRecordFace}
struct DeskRecordContext:Sendable{
    let day:String,at:Int64,mono:Int64,boot:String,note:String?,allow:Bool
    static let processToken=UUID().uuidString.lowercased()
    static func make(note:UUID?=nil,allow:Bool=false,now:Date=Date(),zone:TimeZone = .current)->Self{
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=zone
        let parts=calendar.dateComponents([.year,.month,.day],from:now)
        return .init(day:String(format:"%04d-%02d-%02d",parts.year ?? 0,parts.month ?? 0,parts.day ?? 0),
                     at:Int64(now.timeIntervalSince1970*1000),mono:Int64(ProcessInfo.processInfo.systemUptime*1000),boot:processToken,note:note?.uuidString.lowercased(),allow:allow)
    }
    var args:DeskRow{["day":.text(day),"at":.int(at),"mono":.int(mono),"boot":.text(boot),"note":note.map(DeskValue.text) ?? .null,"allow":.int(allow ? 1:0)]}
}
private struct DeskSQL:Decodable{
    struct Command:Decodable{let sql:String,onExists:String?,probe:String?,expectedChanges:Int}
    let format:String,version:Int,tables:[String],commands:[String:Command],faces:[String:String],reads:[String:String]
}
private struct DeskInputRule:Decodable{
    let type:String?,nullable:Bool,min:Int64?,max:Int64?,minBytes:Int?,maxBytes:Int?,minCodepoints:Int?,maxCodepoints:Int?,allowed:[String]?
    enum CodingKeys:String,CodingKey{case type,nullable,min,max,minBytes,maxBytes,minCodepoints,maxCodepoints;case allowed="enum"}
    func valid(_ v:DeskValue)->Bool{
        if v == .null{return nullable}
        if let allowed{return v.string.map(allowed.contains)==true && v.integer==nil}
        switch type{
        case "integer":guard let i=v.integer else{return false};return i >= (min ?? Int64.min) && i <= (max ?? Int64.max)
        case "identifier":guard case let .text(t)=v else{return false};return t.utf8.count >= (minBytes ?? 1) && t.utf8.count <= (maxBytes ?? 200) && !t.unicodeScalars.contains{$0.properties.generalCategory == .control}
        case "text","tag":
            guard case let .text(t)=v,!t.unicodeScalars.contains(where:{$0.value==0}) else{return false}
            return t.unicodeScalars.count >= (minCodepoints ?? 0) && t.unicodeScalars.count <= (maxCodepoints ?? 200)
        case "civilDay":guard case let .text(t)=v else{return false};return deskValidDay(t)
        case "ianaTimeZone":guard case let .text(t)=v,t.utf8.count <= (maxBytes ?? 100) else{return false};return TimeZone.knownTimeZoneIdentifiers.contains(t) || t=="UTC"
        default:return false
        }
    }
}
func deskValidDay(_ s:String)->Bool{
    let a=s.split(separator:"-",omittingEmptySubsequences:false);guard a.count==3,a[0].count==4,a[1].count==2,a[2].count==2,
        a.allSatisfy({$0.utf8.allSatisfy{(48...57).contains($0)}}),let y=Int(a[0]),let m=Int(a[1]),let d=Int(a[2]),(1...9999).contains(y) else{return false}
    var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:0)!
    return DateComponents(year:y,month:m,day:d).isValidDate(in:c)
}
private struct DeskPortable:Decodable{
    struct Table:Decodable{let columns:[String],fields:[String:Field],insert:String,maxRows:Int,select:String}
    struct Field:Decodable{
        let format:String?,max:Int64,min:Int64?,nullable:Bool,type:String
        func valid(_ value:DeskValue)->Bool{
            if value == .null{return nullable}
            if type=="integer",let n=value.integer{return n >= (min ?? Int64.min) && n<=max}
            guard type=="string",case let .text(s)=value,!s.unicodeScalars.contains(where:{$0.value==0}),Int64(s.unicodeScalars.count)<=max else{return false}
            if format=="day"{return deskValidDay(s)}
            if format=="id"{return !s.isEmpty && Int64(s.utf8.count)<=max && !s.unicodeScalars.contains{$0.properties.generalCategory == .control}}
            if format=="zone"{return TimeZone.knownTimeZoneIdentifiers.contains(s) || s=="UTC"}
            return true
        }
    }
    let format:String,maxBytes:Int,order:[String],tables:[String:Table],version:Int
}
private struct DeskPortableEnvelope:Codable{let format:String,version:Int,data:[String:[[DeskValue]]]}
struct DeskRecordSlot:Decodable,Sendable{let role:String,x:Double,y:Double,width:Double,font:Double,align:String,ink:String,anchorY:String}
struct DeskRecordGraphic:Decodable,Sendable{let type,colour:String,x,y:Double,w,h,r:Double?}
struct DeskRecordGeometry:Decodable,Sendable{let id:String,frame:[Int],slots:[DeskRecordSlot],graphic:DeskRecordGraphic?}
private struct DeskGeometryRoot:Decodable{let entries:[DeskRecordGeometry]}

private final class DeskNativeConnection{
    let db:OpaquePointer
    init(_ path:String)throws{
        var handle:OpaquePointer?
        guard sqlite3_open_v2(path,&handle,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK,let handle else{if let handle{sqlite3_close_v2(handle)};throw PaperDeskRecordError.storage};db=handle
        sqlite3_busy_timeout(db,4000)
    }
    deinit{sqlite3_close_v2(db)}
    private let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    func query(_ sql:String,_ args:DeskRow=[:],positional:[DeskValue]?=nil,limit:Int=2000000)throws->[DeskRow]{
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK,let stmt else{throw PaperDeskRecordError.invalidDatabase}
        defer{sqlite3_finalize(stmt)}
        let count=sqlite3_bind_parameter_count(stmt)
        if let positional,Int(count) != positional.count{throw PaperDeskRecordError.invalidInput}
        if count>0{for i in 1...count{
            let value:DeskValue
            if let positional{value=positional[Int(i)-1]}
            else{guard let name=sqlite3_bind_parameter_name(stmt,i),let p=args[String(String(cString:name).dropFirst())] else{throw PaperDeskRecordError.invalidInput};value=p}
            let status:Int32
            switch value{case .null:status=sqlite3_bind_null(stmt,i);case let .int(n):status=sqlite3_bind_int64(stmt,i,n);case let .text(s):status=s.withCString{sqlite3_bind_text(stmt,i,$0,Int32(s.utf8.count),transient)};case .real:throw PaperDeskRecordError.invalidInput}
            guard status==SQLITE_OK else{throw PaperDeskRecordError.storage}
        }}
        var rows=[DeskRow]()
        while true{let rc=sqlite3_step(stmt);if rc==SQLITE_DONE{return rows};guard rc==SQLITE_ROW,rows.count<limit else{throw PaperDeskRecordError.sqlite(rc)}
            var row=DeskRow();for i in 0..<sqlite3_column_count(stmt){
                let name=String(cString:sqlite3_column_name(stmt,i))
                switch sqlite3_column_type(stmt,i){
                case SQLITE_INTEGER:row[name] = .int(sqlite3_column_int64(stmt,i))
                case SQLITE_FLOAT:row[name] = .real(sqlite3_column_double(stmt,i))
                case SQLITE_TEXT:let len=Int(sqlite3_column_bytes(stmt,i));guard let ptr=sqlite3_column_text(stmt,i),let s=String(bytes:UnsafeBufferPointer(start:ptr,count:len),encoding:.utf8) else{throw PaperDeskRecordError.invalidDatabase};row[name] = .text(s)
                case SQLITE_NULL:row[name] = DeskValue.null
                default:throw PaperDeskRecordError.invalidDatabase
                }
            };rows.append(row)
        }
    }
    func execute(_ sql:String,_ args:DeskRow=[:],positional:[DeskValue]?=nil)throws{_=try query(sql,args,positional:positional)}
    var changes:Int{Int(sqlite3_changes(db))}
    func scalar(_ sql:String)throws->Int64{guard let v=try query(sql).first?.values.first?.integer else{throw PaperDeskRecordError.invalidDatabase};return v}
}

actor PaperDeskRecords{
    private let conn:DeskNativeConnection,engine:DeskSQL,rules:[String:[String:DeskInputRule]],portable:DeskPortable
    let geometry:[String:DeskRecordGeometry]
    private static let appID:Int64=0x47534431
    private static func resource(_ file:String,_ digest:String)throws->Data{
        #if SWIFT_PACKAGE
        let base=Bundle.module.resourceURL
        #else
        let base=Bundle.main.resourceURL?.appendingPathComponent("PaperAssets/DeskRecords",isDirectory:true)
        #endif
        guard let base else{throw PaperDeskRecordError.corruptResource}
        let options=[base.appendingPathComponent(file),base.appendingPathComponent("DeskRecords/"+file)]
        guard let data=options.compactMap({try? Data(contentsOf:$0)}).first,paperAssetSHA256(data)==digest else{throw PaperDeskRecordError.corruptResource};return data
    }
    nonisolated static func exists(notebook:URL)->Bool{
        let dir=notebook.deletingLastPathComponent().appendingPathComponent("PaperDeskRecords")
        let key=paperAssetSHA256(Data(notebook.standardizedFileURL.path.utf8))
        return FileManager.default.fileExists(atPath:dir.appendingPathComponent(key+".sqlite3").path)
    }
    init(notebook:URL)throws{
        let decoder=JSONDecoder()
        engine=try decoder.decode(DeskSQL.self,from:Self.resource("engine-v1.json","ae59d4ed3ddfbd08b60629487344243d2b372480c4183d91e998234ac9faf6b4"))
        rules=try decoder.decode([String:[String:DeskInputRule]].self,from:Self.resource("input-v1.json","ed4e79089a543177c45a7a67cc16365b17117954f39c587d0a938c23c23be08b"))
        portable=try decoder.decode(DeskPortable.self,from:Self.resource("portable-v1.json","5986b611a9d34c643e0492186200d4c2f563e75339cc2bd4d1e37b4d73ae9f3c"))
        let slots=try decoder.decode(DeskGeometryRoot.self,from:Self.resource("normalized-slot-geometry-v1.json","41d3e3af8167688a89f55a3273dfdd6b9433dd01d2ff166cd2c0e72b1103852a"))
        geometry=Dictionary(uniqueKeysWithValues:slots.entries.map{($0.id,$0)})
        guard engine.format=="grapsee-desk-records",engine.version==1,engine.faces.count==40,Set(geometry.keys)==Set(engine.faces.keys),Set(rules.keys)==Set(engine.commands.keys) else{throw PaperDeskRecordError.corruptResource}
        let directory=notebook.deletingLastPathComponent().appendingPathComponent("PaperDeskRecords",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let props=try directory.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]);guard props.isSymbolicLink != true,props.isDirectory==true else{throw PaperDeskRecordError.storage}
        let key=paperAssetSHA256(Data(notebook.standardizedFileURL.path.utf8))
        let url=directory.appendingPathComponent(key+".sqlite3")
        if FileManager.default.fileExists(atPath:url.path){let v=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey]);guard v.isSymbolicLink != true,v.isRegularFile==true else{throw PaperDeskRecordError.storage}}
        let c=try DeskNativeConnection(url.path);conn=c
        try c.execute("PRAGMA foreign_keys=ON")
        let version=try c.scalar("PRAGMA user_version"),id=try c.scalar("PRAGMA application_id")
        if version==0,id==0{
            guard try c.scalar("SELECT count(*) FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")==0 else{throw PaperDeskRecordError.invalidDatabase}
            try c.execute("BEGIN IMMEDIATE");do{for sql in engine.tables{try c.execute(sql)};try c.execute("PRAGMA application_id=1196639281");try c.execute("PRAGMA user_version=1");try c.execute("COMMIT")}catch{try? c.execute("ROLLBACK");throw error}
        }else if version != 1 || id != Self.appID{throw PaperDeskRecordError.invalidDatabase}
        guard try c.scalar("PRAGMA foreign_keys")==1 else{throw PaperDeskRecordError.storage}
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:url.path)
        #endif
    }
    func revision()throws->Int64{try conn.scalar("SELECT revision FROM desk_meta WHERE singleton=1")}
    func read(_ name:String,context:DeskRecordContext,extra:DeskRow=[:])throws->[DeskRow]{
        guard let sql=engine.reads[name],deskValidDay(context.day),context.at>=0,context.mono>=0,context.boot.utf8.count<=200 else{throw PaperDeskRecordError.invalidInput}
        var params=context.args
        for (k,v) in extra{guard ["offset","id","tag"].contains(k),k=="offset" ? ((v.integer ?? -1)>=0 && (v.integer ?? Int64.max)<=2_000_000):(v.string?.utf8.count ?? 0)>0 && (v.string?.utf8.count ?? 999)<=200 else{throw PaperDeskRecordError.invalidInput};params[k]=v}
        return try conn.query(sql,params,limit:1000)
    }
    func face(_ id:String,_ context:DeskRecordContext)throws->DeskRecordSnapshot{
        guard let sql=engine.faces[id],deskValidDay(context.day) else{throw PaperDeskRecordError.invalidInput}
        try conn.execute("BEGIN");do{
            let rev=try revision();let rows=try conn.query(sql,context.args,limit:2)
            guard rows.count==1,let r=rows.first,let h=r["heading"]?.string,let m=r["metric"]?.string,let d=r["detail"]?.string,let a=r["action"]?.string else{throw PaperDeskRecordError.invalidDatabase}
            let series=(r["series"]?.string ?? "").split(separator:",").compactMap{Double($0)};guard series.count<=4096,series.allSatisfy(\.isFinite) else{throw PaperDeskRecordError.invalidDatabase}
            try conn.execute("COMMIT");return .init(revision:rev,face:.init(heading:h,metric:m,detail:d,action:a,owner:r["owner"]?.string,series:series))
        }catch{try? conn.execute("ROLLBACK");throw error}
    }
    @discardableResult func mutate(_ batch:[DeskCommand],expected:Int64)throws->Int64{
        guard (1...256).contains(batch.count),try JSONEncoder().encode(batch).count<=1_048_576 else{throw PaperDeskRecordError.invalidInput}
        for c in batch{guard let specs=rules[c.name],Set(c.args.keys)==Set(specs.keys),specs.allSatisfy({c.args[$0.key].map($0.value.valid)==true}) else{throw PaperDeskRecordError.invalidInput}
            if c.name=="edit.record" || c.name=="note.observe"{guard c.args["rev"] != c.args["old"] else{throw PaperDeskRecordError.invalidInput}}
        }
        try conn.execute("BEGIN IMMEDIATE");do{
            guard try revision()==expected,expected<Int64.max else{throw PaperDeskRecordError.stale}
            for c in batch{let command=engine.commands[c.name]!;let exists=try command.probe.map{!(try conn.query($0,c.args)).isEmpty} ?? false
                try conn.execute(exists ? command.onExists ?? command.sql:command.sql,c.args)
                guard command.expectedChanges<0 || conn.changes==command.expectedChanges else{throw PaperDeskRecordError.stale}
            }
            try conn.execute("UPDATE desk_meta SET revision=revision+1 WHERE singleton=1");try conn.execute("COMMIT");return expected+1
        }catch{try? conn.execute("ROLLBACK");throw error}
    }
    func exportPortable(expected:Int64)throws->Data{
        try conn.execute("BEGIN")
        do{guard try revision()==expected else{throw PaperDeskRecordError.stale}
            var tables=[String:[[DeskValue]]](),bytes=0
            for name in portable.order{
                let info=portable.tables[name]!,rows=try conn.query(info.select,limit:info.maxRows+1)
                guard rows.count<=info.maxRows else{throw PaperDeskRecordError.storage}
                let mapped=try rows.map{r->[DeskValue] in try info.columns.map{key in guard let v=r[key],info.fields[key]?.valid(v)==true else{throw PaperDeskRecordError.invalidDatabase};return v}}
                bytes += try JSONEncoder().encode(mapped).count;guard bytes<=portable.maxBytes else{throw PaperDeskRecordError.storage};tables[name]=mapped
            }
            let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
            let encoded=try encoder.encode(DeskPortableEnvelope(format:portable.format,version:1,data:tables))
            guard encoded.count<=portable.maxBytes else{throw PaperDeskRecordError.storage}
            try conn.execute("COMMIT");return encoded
        } catch{try? conn.execute("ROLLBACK");throw error}
    }
    func restorePortable(_ data:Data,expected:Int64,notebookOwners:[String:String],approvedTasks:[String:DeskStableTask]=[:],approvedFacts:[String:DeskNoteFact]?=nil)throws{
        guard data.count<=portable.maxBytes else{throw PaperDeskRecordError.invalidInput}
        try validateStrictPrivateJSON(data)
        let top=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        guard Set(top?.keys.map{$0} ?? [])==Set(["format","version","data"]),
            let ver=top?["version"] as? NSNumber,String(cString:ver.objCType) != "c",ver.intValue==1 else{throw PaperDeskRecordError.invalidInput}
        guard let rawTables=top?["data"] as? [String:[[Any]]] else{throw PaperDeskRecordError.invalidInput}
        for (name,rows) in rawTables{
            guard let table=portable.tables[name] else{throw PaperDeskRecordError.invalidInput}
            for row in rows{
                guard row.count==table.columns.count else{throw PaperDeskRecordError.invalidInput}
                for (col,value) in zip(table.columns,row) where table.fields[col]?.type=="integer" && !(value is NSNull){
                    guard let n=value as? NSNumber,!(["c","d","f"].contains(String(cString:n.objCType))) else{throw PaperDeskRecordError.invalidInput}
                }
            }
        }
        let envelope=try JSONDecoder().decode(DeskPortableEnvelope.self,from:data)
        guard envelope.format==portable.format,envelope.version==1,Set(envelope.data.keys)==Set(portable.order) else{throw PaperDeskRecordError.invalidInput}
        // Import into a fresh app-created schema first. No external database
        // or SQL is ever opened. The target's final revision is compared again
        // inside the atomic transaction before copying the validated rows.
        let stage=try DeskNativeConnection(":memory:");try stage.execute("PRAGMA foreign_keys=ON")
        try stage.execute("BEGIN IMMEDIATE")
        do{for sql in engine.tables{try stage.execute(sql)};try installPortable(envelope,into:stage,notebookOwners:notebookOwners,approvedTasks:approvedTasks,approvedFacts:approvedFacts);try stage.execute("COMMIT")}
        catch{try? stage.execute("ROLLBACK");throw error}
        try conn.execute("BEGIN IMMEDIATE")
        do{guard try revision()==expected,expected<Int64.max else{throw PaperDeskRecordError.stale}
            try installPortable(envelope,into:conn,notebookOwners:notebookOwners,approvedTasks:approvedTasks,approvedFacts:approvedFacts)
            try conn.execute("UPDATE desk_meta SET revision=revision+1 WHERE singleton=1");try conn.execute("COMMIT")
        }catch{try? conn.execute("ROLLBACK");throw error}
    }
    /// A caller with the actual local notebook uses a lock shared with every
    /// existing notebook write, not a UI-provided owner list.
    func restoreForNotebook(_ data:Data,expected:Int64,store:FileNotesStore)throws{
        try NotesPersistence.transaction{
            let book=try store.snapshot()
            let facts=book.notes.map(DeskNoteFact.init)+book.deletedNotes.map{DeskNoteFact($0.note,forceInactive:true)}
            let source=facts.flatMap(\.tasks)
            try restorePortable(data,expected:expected,notebookOwners:notebookOwners(book),approvedTasks:Dictionary(uniqueKeysWithValues:source.map{($0.id,$0)}),approvedFacts:Dictionary(uniqueKeysWithValues:facts.map{($0.id,$0)}))
        }
    }
    private func installPortable(_ envelope:DeskPortableEnvelope,into target:DeskNativeConnection,notebookOwners:[String:String],approvedTasks:[String:DeskStableTask],approvedFacts:[String:DeskNoteFact]?)throws{
            for name in portable.order.reversed(){try target.execute("DELETE FROM "+name)}
            for name in portable.order{let table=portable.tables[name]!,rows=envelope.data[name]!
                guard rows.count<=table.maxRows else{throw PaperDeskRecordError.invalidInput}
                for values in rows{
                    guard values.count==table.columns.count else{throw PaperDeskRecordError.invalidInput}
                    let r=Dictionary(uniqueKeysWithValues:zip(table.columns,values))
                    guard r.allSatisfy({table.fields[$0.key]?.valid($0.value)==true}) else{throw PaperDeskRecordError.invalidInput}
                    switch name{
                    case "daily":guard r["habit"] == .int(0) else{throw PaperDeskRecordError.invalidInput}
                    case "settings":guard r["habit"] == .text("") else{throw PaperDeskRecordError.invalidInput}
                    case "note_facts":
                        guard let id=r["id"]?.string,notebookOwners[id]==r["rev"]?.string else{throw PaperDeskRecordError.stale}
                        if let approvedFacts{
                            guard let f=approvedFacts[id],r["active"] == .int(f.active ? 1:0),r["words"] == .int(Int64(f.words)),r["chars"] == .int(Int64(f.chars)) else{throw PaperDeskRecordError.stale}
                        }
                    case "tasks":
                        guard let id=r["id"]?.string,let note=r["note"]?.string,id.hasPrefix(note+":"),let task=approvedTasks[id],task.label==r["label"]?.string,task.checked==(r["stage"] == .text("done")) else{throw PaperDeskRecordError.stale}
                        if let source=task.source{
                            guard r["created"]==(source.createdDay.map(DeskValue.text) ?? .null),r["doneDay"]==(source.completedDay.map(DeskValue.text) ?? .null),r["doneAt"]==(source.completedAt.map(DeskValue.int) ?? .null) else{throw PaperDeskRecordError.stale}
                        }
                    case "timers":
                        if r["startWall"] != DeskValue.null{guard r["boot"] != DeskValue.null,r["startMono"] != DeskValue.null else{throw PaperDeskRecordError.invalidInput}}
                        if r["id"] != .text("watch"){guard let d=r["duration"]?.integer,(60000...10800000).contains(d) else{throw PaperDeskRecordError.invalidInput}}
                    default:break
                    }
                    try target.execute(table.insert,positional:values)
                }
            }
            guard try target.scalar("SELECT count(*) FROM settings WHERE singleton=1")==1,
                  try target.scalar("SELECT count(*) FROM timers WHERE id='watch'")==1,
                  try target.query("PRAGMA foreign_key_check").isEmpty,
                  try target.query("PRAGMA integrity_check").first?.values.first == .text("ok") else{throw PaperDeskRecordError.invalidDatabase}

    }

}
/// The notebook is authoritative. Older records never acquire invented creation
/// or completion timestamps. The sidecar persists only real note commit facts.
struct DeskStableTask:Codable,Equatable,Sendable{let id,label:String,checked:Bool;var source:PaperChecklistRow?=nil}
/// Same actual persisted owner text and Unicode hashtag grammar as the paired
/// Android Desk. Never treat a word fragment such as `body#word` as a tag.
func paperDeskTags(_ text:String)->[String]{
    let r=try! NSRegularExpression(pattern:#"(?<![\p{L}\p{M}\p{N}_-])#[\p{L}\p{M}\p{N}_-]+"#)
    let ns=text as NSString
    let values=r.matches(in:text,range:NSRange(location:0,length:ns.length)).map{
        ns.substring(with:$0.range).precomposedStringWithCanonicalMapping
            .lowercased(with:Locale(identifier:"en_US_POSIX")).precomposedStringWithCanonicalMapping
    }.filter{(2...140).contains($0.unicodeScalars.count)}
    return Array(Set(values)).sorted{$0.utf16.lexicographicallyPrecedes($1.utf16)}
}
private func paperDeskTagBody(_ note:Note)->String{
    let lines=note.body.components(separatedBy:"\n")
    if note.kind == .checklist{
        return lines.map{line in
            if let task=RichTextCore.parseTaskLine(line){return task.text}
            return note.richVersion==1 ? RichTextCore.checklistProseText(line):line
        }.joined(separator:"\n")
    }
    guard let template=note.templatePresentation,template.layoutAttached,
          let ranges=template.fieldRanges(body:note.body) else{return note.body}
    let ns=note.body as NSString
    var labels:[Int:String]=[:]
    for field in template.groups.flatMap(\.fields) where field.kind=="task"{
        guard let range=ranges[field.id],let task=RichTextCore.parseTaskLine(ns.substring(with:range).components(separatedBy:"\n")[0]),
              !task.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,task.text.unicodeScalars.count<=1500 else{continue}
        labels[range.location]=task.text
    }
    var offset=0
    return lines.map{line in
        let value=labels[offset] ?? line;offset+=line.utf16.count+1;return value
    }.joined(separator:"\n")
}
struct DeskNoteFact:Codable,Equatable,Sendable{
    let id,rev:String,active:Bool,words,chars:Int,tags:[String],visibleSHA:String
    let tasks:[DeskStableTask]
    init(_ n:Note){self.init(n,forceInactive:false)}
    init(_ n:Note,forceInactive:Bool){
        id=n.id.uuidString.lowercased();active = !n.archived && !forceInactive
        let draft=EditorDraft(note:n,folderId:n.folderId,kind:n.kind)
        let visible=PaperDraftDeskSnapshot.visibleBody(draft)
        visibleSHA=paperAssetSHA256(Data(visible.utf8))
        words=PaperDraftDeskSnapshot.wordCount(draft);chars=visible.count
        let stamp=String(Int64((n.updatedAt.timeIntervalSince1970*1000).rounded()))
        let titleSHA=paperAssetSHA256(Data(n.title.utf8)),bodySHA=paperAssetSHA256(Data(n.body.utf8))
        let prefix="desk-note-v1\n"+id+"\n"+stamp+"\n"+titleSHA+"\n"+bodySHA+"\n"+(n.kind == .checklist ? "checklist":"note")+"\n"+(active ? "1":"0")
        rev=paperAssetSHA256(Data((prefix+(n.checklistRows.map{"\nordinary-rows-v1\n"+$0.canonicalSHA} ?? "")).utf8))
        tags=paperDeskTags(n.title+"\n"+paperDeskTagBody(n))
        // Structured task fields carry their own durable UUID in the
        // existing notebook model. Never project a legacy mutable line index.
        if n.kind == .checklist,let model=n.templatePresentation,model.layoutAttached,let ranges=model.fieldRanges(body:n.body){
            tasks=model.groups.flatMap(\.fields).compactMap{f in
                guard f.kind=="task",let range=ranges[f.id],let parsed=RichTextCore.parseTaskLine((n.body as NSString).substring(with:range)),!parsed.text.isEmpty,parsed.text.unicodeScalars.count<=1500 else{return nil}
                return DeskStableTask(id:n.id.uuidString.lowercased()+":"+f.id,label:parsed.text,checked:parsed.checked)
            }
        }else if n.kind == .checklist,let metadata=n.checklistRows,metadata.valid(body:n.body,kind:n.kind,template:n.templatePresentation){
            let lines=n.body.components(separatedBy:"\n")
            tasks=metadata.lines(n.body).compactMap{item in
                guard let parsed=RichTextCore.parseTaskLine(lines[item.line]),!parsed.text.isEmpty,parsed.text.unicodeScalars.count<=1500 else{return nil}
                return DeskStableTask(id:n.id.uuidString.lowercased()+":row:"+item.row.id,label:parsed.text,checked:parsed.checked,source:item.row)
            }
        }else{tasks=[]}
    }
    func observe(old:String?,creationDay:String?=nil,hour:Int?=nil)->DeskCommand{
        .init(name:"note.observe",args:["id":.text(id),"rev":.text(rev),"old":old.map(DeskValue.text) ?? .null,"active":.int(active ? 1:0),"words":.int(Int64(words)),"chars":.int(Int64(chars)),"createdDay":creationDay.map(DeskValue.text) ?? .null,"createdHour":hour.map{.int(Int64($0))} ?? .null])
    }
    func tagCommands()->[DeskCommand]{
        let owner:DeskRow=["id":.text(id),"rev":.text(rev)]
        return [.init(name:"tag.guard",args:owner),.init(name:"tag.clear",args:owner)]+tags.map{.init(name:"tag.add",args:owner.merging(["tag":.text($0)]){a,_ in a})}
    }
}
struct DeskActualCommitIntent:Codable,Sendable{
    let old:DeskNoteFact?,new:DeskNoteFact,day:String,hour:Int,at:Int64
    static func directory(_ url:URL)->URL{url.deletingLastPathComponent().appendingPathComponent("PaperDeskRecords",isDirectory:true).appendingPathComponent(paperAssetSHA256(Data(url.standardizedFileURL.path.utf8))+"-intents",isDirectory:true)}
    static func prepare(_ notebook:URL,old:Note?,new:Note,now:Date)throws{
        // If the optional desk has never been used, leave the notebook alone.
        let dir=directory(notebook)
        let db=dir.deletingLastPathComponent().appendingPathComponent(paperAssetSHA256(Data(notebook.standardizedFileURL.path.utf8))+".sqlite3")
        guard FileManager.default.fileExists(atPath:db.path) else{return}
        let c=DeskRecordContext.make(now:now),h=Calendar.current.component(.hour,from:now)
        let value=DeskActualCommitIntent(old:old.map(DeskNoteFact.init),new:DeskNoteFact(new),day:c.day,hour:h,at:c.at)
        guard value.old?.rev != value.new.rev else{return}
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let p=try dir.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]);guard p.isDirectory==true,p.isSymbolicLink != true else{throw PaperDeskRecordError.storage}
        let f=dir.appendingPathComponent(value.new.rev+".json"),bytes=try JSONEncoder().encode(value)
        guard bytes.count<=1_000_000 else{throw PaperDeskRecordError.invalidInput}
        #if os(iOS)
        try bytes.write(to:f,options:[.atomic,.completeFileProtection])
        #else
        try bytes.write(to:f,options:.atomic)
        #endif
    }
}
extension PaperDeskRecords{
    func notebookOwners(_ book:NotesSnapshot)->[String:String]{
        Dictionary(uniqueKeysWithValues:(book.notes.map(DeskNoteFact.init)+book.deletedNotes.map{DeskNoteFact($0.note,forceInactive:true)}).map{($0.id,$0.rev)})
    }
    private func taskCommands(_ note:DeskNoteFact,knownCommit:DeskActualCommitIntent?=nil)throws->[DeskCommand]{
        let current=try conn.query(portable.tables["tasks"]!.select).filter{$0["note"]?.string==note.id}
        let old=Dictionary(uniqueKeysWithValues:current.compactMap{r in r["id"]?.string.map{($0,r)}})
        let owner:DeskRow=["note":.text(note.id),"rev":.text(note.rev)]
        var commands=[DeskCommand]()
        for t in note.tasks{
            let previous=old[t.id],prior=knownCommit?.old?.tasks.first(where:{$0.id==t.id})
            let actualDone=t.checked && prior?.checked==false
            let creation:DeskValue,doneDay:DeskValue,doneAt:DeskValue
            if let source=t.source{
                creation=source.createdDay.map(DeskValue.text) ?? .null
                doneDay=source.completedDay.map(DeskValue.text) ?? .null
                doneAt=source.completedAt.map(DeskValue.int) ?? .null
            }else{
                creation=previous?["created"] ?? (knownCommit != nil && prior==nil ? .text(knownCommit!.day):.null)
                doneDay=t.checked ? (actualDone ? .text(knownCommit!.day):(previous?["doneDay"] ?? .null)):.null
                doneAt=t.checked ? (actualDone ? .int(knownCommit!.at):(previous?["doneAt"] ?? .null)):.null
            }
            let stage:String=t.checked ? "done":((previous?["stage"]?.string).flatMap{["queued","active","waiting","unknown"].contains($0) ? $0:nil} ?? "unknown")
            var args=owner;args["id"] = .text(t.id);args["label"] = .text(t.label);args["stage"] = .text(stage);args["due"] = previous?["due"] ?? .null;args["created"] = creation;args["doneDay"]=doneDay;args["doneAt"]=doneAt
            commands.append(.init(name:"task.put",args:args))
        }
        let ids=Set(note.tasks.map(\.id))
        for id in old.keys where !ids.contains(id){commands.append(.init(name:"task.remove",args:owner.merging(["id":.text(id)]){a,_ in a}))}
        return commands
    }
    func bindOrdinaryChecklist(_ store:FileNotesStore,note:Note,expected:Int64)throws{
        try NotesPersistence.transaction{
            try conn.execute("BEGIN IMMEDIATE")
            do{guard try revision()==expected else{throw PaperDeskRecordError.stale}
                var book=NotesBook(store:store);try book.reload()
                try book.bindOrdinaryChecklistRows(expected:note)
                try conn.execute("COMMIT")
            }catch{try? conn.execute("ROLLBACK");throw error}
        }
        try reconcile(store)
    }
    /// User explicitly chooses a persisted field UUID on the actual
    /// notebook revision. The transient line offset is derived only after
    /// both desk and durable note owners are verified; it is never stored.
    func toggleStructuredTask(_ store:FileNotesStore,taskID:String,noteID:String,noteRevision:String,expected:Int64)throws{
        try NotesPersistence.transaction{
        try conn.execute("BEGIN IMMEDIATE")
        do{guard try revision()==expected,let id=UUID(uuidString:noteID) else{throw PaperDeskRecordError.stale}
            var book=NotesBook(store:store);try book.reload()
            guard let note=book.notes.first(where:{$0.id==id}),!note.archived,DeskNoteFact(note).rev==noteRevision else{throw PaperDeskRecordError.stale}
            let offset:Int
            if taskID.hasPrefix(noteID.lowercased()+":row:"){
                let rowID=String(taskID.dropFirst(noteID.count+5))
                guard let rows=note.checklistRows,rows.valid(body:note.body,kind:note.kind,template:note.templatePresentation),
                      let match=rows.lines(note.body).first(where:{$0.row.id==rowID}) else{throw PaperDeskRecordError.stale}
                offset=match.line
            }else{
                guard let presentation=note.templatePresentation,presentation.layoutAttached,
                      let f=presentation.groups.flatMap(\.fields).first(where:{noteID.lowercased()+":"+$0.id==taskID && $0.kind=="task"}),
                      let range=presentation.fieldRanges(body:note.body)?[f.id] else{throw PaperDeskRecordError.stale}
                let ns=note.body as NSString;offset=ns.substring(to:range.location).filter{$0=="\n"}.count
                guard RichTextCore.parseTaskLine(ns.substring(with:range)) != nil else{throw PaperDeskRecordError.stale}
            }
            try book.toggleChecklist(id:id,line:offset)
            try conn.execute("COMMIT")
        }catch{try? conn.execute("ROLLBACK");throw error}
        }
        try reconcile(store)
    }
    /// Real note snapshots feed the metric projection. Pending actual saves are
    /// accepted only if the resulting source note revision is still present in
    /// the active notebook or its genuine revision history.
    func reconcile(_ store:FileNotesStore)throws{
        let book=try store.snapshot(),current=book.notes.map(DeskNoteFact.init)+book.deletedNotes.map{DeskNoteFact($0.note,forceInactive:true)}
        let actual=Dictionary(uniqueKeysWithValues:current.map{($0.id,$0)})
        let historical=Set(book.revisions.map{DeskNoteFact($0.note).rev}+current.map(\.rev))
        let dir=DeskActualCommitIntent.directory(store.url)
        let files=(try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isSymbolicLinkKey,.isRegularFileKey])) ?? []
        var pending=[(URL,DeskActualCommitIntent)]()
        for file in files.prefix(1024){
            let v=try file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey]);guard v.isRegularFile==true,v.isSymbolicLink != true,let data=try? readPrivateRegularFile(file,maximumBytes:1_000_000),let intent=try? JSONDecoder().decode(DeskActualCommitIntent.self,from:data),intent.new.rev+".json"==file.lastPathComponent else{continue}
            if historical.contains(intent.new.rev),actual[intent.new.id] != nil{pending.append((file,intent))}
        }
        // Replayed commits are detected by the real note revision rather than
        // the time the widget was launched. Process chains when old source
        // revisions are known. Any ambiguous historical event is not counted.
        var facts=try conn.query(portable.tables["note_facts"]!.select)
        var byID=Dictionary(uniqueKeysWithValues:facts.compactMap{r in r["id"]?.string.map{($0,r)}})
        let tracked=try conn.query("SELECT trackWriting FROM settings WHERE singleton=1").first?["trackWriting"] == .int(1)
        var remaining=pending
        repeat{
            let count=remaining.count;var progressed=false
            var after=[(URL,DeskActualCommitIntent)]()
            for (file,e) in remaining{
                let previous=byID[e.new.id]?["rev"]?.string
                if previous==e.new.rev{try? FileManager.default.removeItem(at:file);continue}
                if previous==nil,let old=e.old,historical.contains(old.rev){
                    var initial=[old.observe(old:nil)]
                    guard old.tags.count<=250 else{throw PaperDeskRecordError.storage};initial+=old.tagCommands()
                    _=try mutate(initial,expected:revision());byID[old.id]=["rev":.text(old.rev)]
                    progressed=true;after.append((file,e));continue
                }
                guard previous==e.old?.rev else{after.append((file,e));continue}
                var cmds=[DeskCommand]()
                if tracked,let old=e.old,old.visibleSHA != e.new.visibleSHA,e.new.active,old.active{
                    cmds.append(.init(name:"edit.record",args:["id":.text(e.new.id),"old":.text(old.rev),"rev":.text(e.new.rev),"newWords":.int(Int64(e.new.words)),"day":.text(e.day)]))
                }
                cmds.append(e.new.observe(old:previous,creationDay:e.old==nil ? e.day:nil,hour:e.old==nil ? e.hour:nil))
                if tracked,e.old==nil,e.new.active{cmds.append(.init(name:"edit.created",args:["id":.text(e.new.id),"rev":.text(e.new.rev),"day":.text(e.day)]))}
                guard e.new.tags.count<=250 else{throw PaperDeskRecordError.storage};cmds+=e.new.tagCommands()
                if e.new.active{cmds+=try taskCommands(e.new,knownCommit:e)}
                guard cmds.count<=256 else{throw PaperDeskRecordError.storage}
                _=try mutate(cmds,expected:revision())
                try? FileManager.default.removeItem(at:file);byID[e.new.id]=["rev":.text(e.new.rev)]
            }
            remaining=after;if after.count==count && !progressed{break}
        }while !remaining.isEmpty
        facts=try conn.query(portable.tables["note_facts"]!.select)
        byID=Dictionary(uniqueKeysWithValues:facts.compactMap{r in r["id"]?.string.map{($0,r)}})
        for f in current{
            let prev=byID[f.id]?["rev"]?.string
            guard prev != f.rev else{continue}
            var cmds=[f.observe(old:prev)]
            guard f.tags.count<=250 else{throw PaperDeskRecordError.storage};cmds+=f.tagCommands()
            if f.active{cmds+=try taskCommands(f)}
            guard cmds.count<=256 else{throw PaperDeskRecordError.storage}
            _=try mutate(cmds,expected:revision())
        }
        for (id,r) in byID where actual[id]==nil{if let rev=r["rev"]?.string{_=try mutate([.init(name:"note.remove",args:["id":.text(id),"rev":.text(rev)])],expected:revision())}}
    }
}
