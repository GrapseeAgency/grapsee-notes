import Foundation

private struct ChecklistWireKey:CodingKey{
    let stringValue:String;let intValue:Int?=nil
    init?(stringValue:String){self.stringValue=stringValue}
    init?(intValue:Int){return nil}
}
struct PaperChecklistRow:Codable,Equatable,Sendable{
    let id:String
    var createdAt:Int64?,createdDay:String?,completedAt:Int64?,completedDay:String?
    init(id:String=UUID().uuidString.lowercased(),createdAt:Int64?=nil,createdDay:String?=nil,completedAt:Int64?=nil,completedDay:String?=nil){
        self.id=id;self.createdAt=createdAt;self.createdDay=createdDay;self.completedAt=completedAt;self.completedDay=completedDay
    }
    private enum CodingKeys:String,CodingKey{case id,createdAt,createdDay,completedAt,completedDay}
    init(from decoder:Decoder)throws{
        let fields=try decoder.container(keyedBy:ChecklistWireKey.self).allKeys.map(\.stringValue)
        guard Set(fields).isSubset(of:["id","createdAt","createdDay","completedAt","completedDay"]),fields.contains("id") else{throw NotesError.invalidDocument}
        let c=try decoder.container(keyedBy:CodingKeys.self);id=try c.decode(String.self,forKey:.id)
        createdAt=c.contains(.createdAt) ? try c.decode(Int64.self,forKey:.createdAt):nil;createdDay=c.contains(.createdDay) ? try c.decode(String.self,forKey:.createdDay):nil
        completedAt=c.contains(.completedAt) ? try c.decode(Int64.self,forKey:.completedAt):nil;completedDay=c.contains(.completedDay) ? try c.decode(String.self,forKey:.completedDay):nil
        guard valid else{throw NotesError.invalidDocument}
    }
    var valid:Bool{
        func pair(_ at:Int64?,_ day:String?)->Bool{
            if let at,let day{return (0...253402300799999).contains(at) && deskValidDay(day)}
            return at==nil && day==nil
        }
        return UUID(uuidString:id)?.uuidString.lowercased()==id && pair(createdAt,createdDay) && pair(completedAt,completedDay)
    }
    static func created(now:Date=Date())->Self{
        let c=DeskRecordContext.make(now:now);return PaperChecklistRow(createdAt:c.at,createdDay:c.day)
    }
    mutating func changeChecked(_ before:Bool,_ after:Bool,now:Date){
        if before != after{if after{let c=DeskRecordContext.make(now:now);completedAt=c.at;completedDay=c.day}else{completedAt=nil;completedDay=nil}}
    }
}
struct PaperChecklistRows:Codable,Equatable,Sendable{
    let version:Int,rows:[PaperChecklistRow]
    init(rows:[PaperChecklistRow]){version=1;self.rows=rows}
    private enum CodingKeys:String,CodingKey{case version,rows}
    init(from decoder:Decoder)throws{
        let k=try decoder.container(keyedBy:ChecklistWireKey.self).allKeys.map(\.stringValue)
        guard Set(k)==["version","rows"] else{throw NotesError.invalidDocument}
        let c=try decoder.container(keyedBy:CodingKeys.self);version=try c.decode(Int.self,forKey:.version);rows=try c.decode([PaperChecklistRow].self,forKey:.rows)
        guard version==1,(1...4096).contains(rows.count),Set(rows.map(\.id)).count==rows.count,rows.allSatisfy(\.valid) else{throw NotesError.invalidDocument}
    }
    private static func rowsIn(_ body:String)->[(line:Int,start:Int,length:Int,checked:Bool)]{
        var at=0,result=[(Int,Int,Int,Bool)]()
        for (i,line) in body.components(separatedBy:"\n").enumerated(){let len=line.utf16.count
            if let task=RichTextCore.parseTaskLine(line){result.append((i,at,len,task.checked))}
            at+=len+1
        };return result
    }
    func valid(body:String,kind:NoteKind,template:PaperTemplatePresentation?)->Bool{
        guard version==1,!body.contains("\r"),kind == .checklist,template?.layoutAttached != true,(1...4096).contains(rows.count),Set(rows.map(\.id)).count==rows.count,rows.allSatisfy(\.valid) else{return false}
        let tasks=Self.rowsIn(body)
        return tasks.count==rows.count && zip(tasks,rows).allSatisfy{pair in pair.0.checked || pair.1.completedAt==nil}
    }
    static func provision(_ body:String,new:Bool=false,now:Date=Date())->Self?{
        let tasks=rowsIn(body);guard !body.contains("\r"),(1...4096).contains(tasks.count) else{return nil}
        return .init(rows:tasks.map{_ in new ? .created(now:now):PaperChecklistRow()})
    }
    var canonicalSHA:String{
        var text:String="ordinary-rows-v1\n"
        for row in rows {
            let createdAt:String=row.createdAt.map{String($0)} ?? "-"
            let completedAt:String=row.completedAt.map{String($0)} ?? "-"
            let fields:[String]=[row.id,createdAt,row.createdDay ?? "-",completedAt,row.completedDay ?? "-"]
            text.append(fields.joined(separator:"|"));text.append("\n")
        }
        return paperAssetSHA256(Data(text.utf8))
    }
    func lines(_ body:String)->[(line:Int,row:PaperChecklistRow,checked:Bool)]{
        let tasks=Self.rowsIn(body);guard tasks.count==rows.count else{return []}
        return zip(tasks,rows).map{pair in (pair.0.line,pair.1,pair.0.checked)}
    }
    func copied(owner:UUID)->Self{
        .init(rows:rows.map{row in
            let digest=paperAssetSHA256(Data(("ordinary-copy-v1\n"+owner.uuidString.lowercased()+"\n"+row.id).utf8))
            var bytes=[UInt8]();var i=digest.startIndex
            for _ in 0..<16{let end=digest.index(i,offsetBy:2);bytes.append(UInt8(digest[i..<end],radix:16)!);i=end}
            bytes[6]=(bytes[6]&0x0f)|0x80;bytes[8]=(bytes[8]&0x3f)|0x80
            let hex=bytes.map{String(format:"%02x",$0)}.joined()
            let id=[(0,8),(8,12),(12,16),(16,20),(20,32)].map{a,b in String(hex[hex.index(hex.startIndex,offsetBy:a)..<hex.index(hex.startIndex,offsetBy:b)])}.joined(separator:"-")
            return PaperChecklistRow(id:id)
        })
    }
    static func replacing(old:String,new:String,prior:Self?,range:NSRange,inserted:Int,now:Date=Date())->Self?{
        let before=rowsIn(old),after=rowsIn(new);guard !new.contains("\r"),(1...4096).contains(after.count) else{return nil}
        let identities=prior?.rows ?? before.map{_ in PaperChecklistRow()}
        guard identities.count==before.count else{return nil}
        let replaceEnd=NSMaxRange(range),delta=inserted-range.length
        var matched=[Int:(PaperChecklistRow,Bool)]()
        for (task,row) in zip(before,identities){
            let end=task.start+task.length
            let target:Int?
            if end<=range.location{target=task.start}
            else if range.location==task.start,replaceEnd<end,
                    !(new as NSString).substring(with:NSRange(location:range.location,length:inserted)).contains("\n"){target=task.start}
            else if task.start>=replaceEnd{target=task.start+delta}
            else if range.location>task.start && range.location<=end{target=task.start}
            else{target=nil}
            if let target,after.contains(where:{$0.start==target}),matched[target]==nil{matched[target]=(row,task.checked)}
        }
        return .init(rows:after.map{task in
            if var found=matched[task.start]{found.0.changeChecked(found.1,task.checked,now:now);return found.0}
            return .created(now:now)
        })
    }
    /// Exact structural row order from explicit native move/delete/prose edit.
    static func reassembled(old:String,new:String,prior:Self?,order:[Int?],now:Date=Date())->Self?{
        let before=rowsIn(old),after=rowsIn(new)
        guard !new.contains("\r"),(1...4096).contains(after.count),order.count==new.components(separatedBy:"\n").count else{return nil}
        let identities=prior?.rows ?? before.map{_ in PaperChecklistRow()}
        guard identities.count==before.count else{return nil}
        let byLine=Dictionary(uniqueKeysWithValues:zip(before,identities).map{pair in (pair.0.line,(pair.1,pair.0.checked))})
        return .init(rows:after.map{task in
            if let oldLine=order[task.line],var found=byLine[oldLine]{found.0.changeChecked(found.1,task.checked,now:now);return found.0}
            return .created(now:now)
        })
    }
}
@propertyWrapper struct SparseChecklistRows:Codable,Equatable,Sendable{
    var wrappedValue:PaperChecklistRows?
    init(wrappedValue:PaperChecklistRows?){self.wrappedValue=wrappedValue}
    init(from decoder:Decoder)throws{wrappedValue=try decoder.singleValueContainer().decode(PaperChecklistRows.self)}
    func encode(to encoder:Encoder)throws{guard let wrappedValue else{throw NotesError.invalidDocument};var c=encoder.singleValueContainer();try c.encode(wrappedValue)}
}
extension KeyedDecodingContainer{
    func decode(_ type:SparseChecklistRows.Type,forKey key:Key)throws->SparseChecklistRows{
        if !contains(key){return .init(wrappedValue:nil)}
        guard let p=try decodeIfPresent(type,forKey:key) else{throw NotesError.invalidDocument};return p
    }
}
extension KeyedEncodingContainer{
    mutating func encode(_ value:SparseChecklistRows,forKey key:Key)throws{if value.wrappedValue != nil{try encodeIfPresent(value,forKey:key)}}
}
