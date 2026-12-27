import Foundation

private func validPresetID(_ id:String)->Bool{UUID(uuidString:id)?.uuidString.lowercased()==id}
private func validPresetName(_ name:String)->Bool{!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (1...120).contains(name.utf16.count)}

public struct AdvancedVectorPreset:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var region:GeometryRegion;public var style:AdvancedVectorStyle
    public init(id:String=UUID().uuidString.lowercased(),name:String,region:GeometryRegion,style:AdvancedVectorStyle){self.id=id;self.name=name;self.region=region;self.style=style}
    public var isValid:Bool{validPresetID(id) && validPresetName(name) && region.isValid(normalized:true) && style.isValid}
}
public struct AdvancedEffectPreset:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var stack:AdvancedEffectStack
    public init(id:String=UUID().uuidString.lowercased(),name:String,stack:AdvancedEffectStack){self.id=id;self.name=name;self.stack=stack}
    public var isValid:Bool{validPresetID(id) && validPresetName(name) && stack.isValid}
}
public struct AdvancedToolSet:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var toolIds:[String]
    public init(id:String=UUID().uuidString.lowercased(),name:String,toolIds:[String]){self.id=id;self.name=name;self.toolIds=toolIds}
    public var isValid:Bool{validPresetID(id) && validPresetName(name) && (1...64).contains(toolIds.count) && Set(toolIds).count==toolIds.count && toolIds.allSatisfy{DrawingCatalog.find($0) != nil}}
}
public struct AdvancedWorkspaceLayout:Codable,Equatable,Sendable{
    public var routeId:String;public var showLeftPanel:Bool;public var showRightPanel:Bool;public var showBottomBar:Bool;public var showGuides:Bool
    public init(routeId:String,showLeftPanel:Bool=true,showRightPanel:Bool=true,showBottomBar:Bool=true,showGuides:Bool=true){self.routeId=routeId;self.showLeftPanel=showLeftPanel;self.showRightPanel=showRightPanel;self.showBottomBar=showBottomBar;self.showGuides=showGuides}
    public var isValid:Bool{AdvancedDrawingPage(rawValue:routeId) != nil}
}
public struct AdvancedLayoutPreset:Codable,Equatable,Sendable,Identifiable{
    public var id:String;public var name:String;public var layout:AdvancedWorkspaceLayout
    public init(id:String=UUID().uuidString.lowercased(),name:String,layout:AdvancedWorkspaceLayout){self.id=id;self.name=name;self.layout=layout}
    public var isValid:Bool{validPresetID(id) && validPresetName(name) && layout.isValid}
}
/// Real portable bounded tag labels attached to actual preset IDs.
public enum AdvancedPresetTags{
    public static let maxLabels=12
    public static let maxTargets=256
    public static func validLabel(_ label:String)->Bool{
        label==label.trimmingCharacters(in:.whitespacesAndNewlines) && !label.isEmpty && (1...48).contains(label.utf8.count) && label.unicodeScalars.allSatisfy{$0.value>=32 && !(127...159).contains($0.value)}
    }
    public static func canonical(_ labels:[String])->[String]?{
        guard labels.count<=maxLabels else{return nil};let values=labels.map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
        guard values.allSatisfy({validLabel($0)}),Set(values.map{$0.lowercased()}).count==values.count else{return nil};return values
    }
    public static func valid(_ map:[String:[String]])->Bool{
        map.count<=maxTargets && map.allSatisfy{id,list in (1...120).contains(id.utf8.count)&&id.utf8.allSatisfy{(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)||[45,46,95].contains($0)} && !list.isEmpty && canonical(list)==list}
    }
    public static func matching(_ map:[String:[String]],query:String)->Set<String>{
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased();if q.isEmpty{return Set(map.keys)}
        return Set(map.filter{$0.value.contains{ $0.lowercased().contains(q) }}.keys)
    }
}
public struct AdvancedToolPresetState:Codable,Equatable,Sendable{
    public var vectorPresets:[AdvancedVectorPreset];public var effectPresets:[AdvancedEffectPreset];public var toolSets:[AdvancedToolSet];public var layoutPresets:[AdvancedLayoutPreset]
    public var activeLayoutId:String?;public var activeToolSetId:String?;public var shortcuts:[String:String]?;public var tags:[String:[String]]?;public var favorites:[String]?
    public init(vectorPresets:[AdvancedVectorPreset]=[],effectPresets:[AdvancedEffectPreset]=[],toolSets:[AdvancedToolSet]=[],layoutPresets:[AdvancedLayoutPreset]=[],activeLayoutId:String?=nil,activeToolSetId:String?=nil,shortcuts:[String:String]?=nil,tags:[String:[String]]?=nil,favorites:[String]?=nil){
        self.vectorPresets=vectorPresets;self.effectPresets=effectPresets;self.toolSets=toolSets;self.layoutPresets=layoutPresets;self.activeLayoutId=activeLayoutId;self.activeToolSetId=activeToolSetId;self.shortcuts=shortcuts;self.tags=tags;self.favorites=favorites
    }
    public var isValid:Bool{
        guard [vectorPresets.count,effectPresets.count,toolSets.count,layoutPresets.count].allSatisfy({$0<=32}),vectorPresets.allSatisfy(\.isValid),effectPresets.allSatisfy(\.isValid),toolSets.allSatisfy(\.isValid),layoutPresets.allSatisfy(\.isValid)else{return false}
        let ids=vectorPresets.map(\.id)+effectPresets.map(\.id)+toolSets.map(\.id)+layoutPresets.map(\.id)
        let nodes=vectorPresets.reduce(0){$0+$1.region.contours.reduce(0){$0+$1.nodes.count}}
        let validShortcuts=shortcuts.map{entries in entries.count<=36 && entries.allSatisfy{key,target in
            key.utf8.count==1 && key.utf8.allSatisfy{(97...122).contains($0)||(48...57).contains($0)} &&
            (1...120).contains(target.utf8.count) && target.utf8.allSatisfy{(97...122).contains($0)||(65...90).contains($0)||(48...57).contains($0)||[45,46,95].contains($0)}
        }} ?? true
        return Set(ids).count==ids.count && nodes<=8192 && (activeLayoutId==nil || layoutPresets.contains{$0.id==activeLayoutId}) && (activeToolSetId==nil || toolSets.contains{$0.id==activeToolSetId}) && validShortcuts && (tags.map{AdvancedPresetTags.valid($0)} ?? true) && (favorites.map{list in list.count<=128 && Set(list).count==list.count && list.allSatisfy{ids.contains($0)}} ?? true)
    }
}
/// Bound recursion, reject duplicate (even escaped) keys and malformed standard JSON before decoding.
private struct PortablePresetJson{
    let bytes:[UInt8];var i=0
    init(_ data:Data)throws{guard String(data:data,encoding:.utf8) != nil else{throw DrawingGeometryError.invalid("Tool pack is not valid UTF-8")};bytes=Array(data)}
    private func invalid()->DrawingGeometryError{.invalid("Malformed or excessively nested tool pack JSON")}
    private func need(_ ok:Bool)throws{guard ok else{throw invalid()}}
    private mutating func ws(){while i<bytes.count && [UInt8(32),9,13,10].contains(bytes[i]){i+=1}}
    private mutating func take(_ c:UInt8)->Bool{ws();guard i<bytes.count,bytes[i]==c else{return false};i+=1;return true}
    private mutating func expect(_ c:UInt8)throws{let got=take(c);try need(got)}
    private mutating func hex()throws->Int{try need(i+4<=bytes.count);var value=0
        for _ in 0..<4{let c=bytes[i];i+=1;let n:Int;switch c{case 48...57:n=Int(c)-48;case 97...102:n=Int(c)-87;case 65...70:n=Int(c)-55;default:throw invalid()};value=value*16+n};return value
    }
    private mutating func string(key:Bool=false)throws->String{
        ws();let start=i;try need(i<bytes.count && bytes[i]==34);i+=1
        while i<bytes.count{let c=bytes[i];i+=1
            if c==34{return key ? try JSONDecoder().decode(String.self,from:Data(bytes[start..<i])):""}
            if c==92{try need(i<bytes.count);let e=bytes[i];i+=1
                if e==117{let n=try hex();if (0xd800...0xdbff).contains(n){try need(i+2<=bytes.count && bytes[i]==92 && bytes[i+1]==117);i+=2;let low=try hex();try need((0xdc00...0xdfff).contains(low))}else{try need(!(0xdc00...0xdfff).contains(n))}}
                else{try need([UInt8(34),92,47,98,102,110,114,116].contains(e))}
            }else{try need(c>=32)}
        };throw invalid()
    }
    private mutating func digits()->Bool{let start=i;while i<bytes.count && (48...57).contains(bytes[i]){i+=1};return i>start}
    private mutating func number()throws{
        let start=i;if i<bytes.count && bytes[i]==45{i+=1};try need(i<bytes.count)
        if bytes[i]==48{i+=1}else{try need((49...57).contains(bytes[i]));let found=digits();try need(found)}
        if i<bytes.count && bytes[i]==46{i+=1;let found=digits();try need(found)}
        if i<bytes.count && [UInt8(69),101].contains(bytes[i]){i+=1;if i<bytes.count && [UInt8(43),45].contains(bytes[i]){i+=1};let found=digits();try need(found)}
        try need(i-start<=128 && Double(String(decoding:bytes[start..<i],as:UTF8.self))?.isFinite==true)
    }
    private mutating func literal(_ s:String)throws{let value=Array(s.utf8);try need(i+value.count<=bytes.count && bytes[i..<(i+value.count)].elementsEqual(value));i+=value.count}
    private mutating func value(_ depth:Int)throws{
        ws();try need(depth<=40 && i<bytes.count)
        switch bytes[i]{
        case 123:i+=1;var keys=Set<Data>();if take(125){return};repeat{let key=try string(key:true);try need(keys.insert(Data(key.utf8)).inserted);try expect(58);try value(depth+1)}while take(44);try expect(125)
        case 91:i+=1;if take(93){return};repeat{try value(depth+1)}while take(44);try expect(93)
        case 34:_=try string()
        case 116:try literal("true")
        case 102:try literal("false")
        case 110:try literal("null")
        case 45,48...57:try number()
        default:throw invalid()
        }
    }
    mutating func check()throws{try value(0);ws();try need(i==bytes.count)}
}
/// Bounded local tool pack; no cloud account or executable input.
public enum AdvancedToolPresetCodec{
    public static let maxBytes=512*1024
    public static let format="grapsee.gtoolpack"
    private struct Pack:Codable{let format:String;let schemaVersion:Int;let state:AdvancedToolPresetState}
    private static func bounded(_ bytes:Data)throws->Data{guard (1...maxBytes).contains(bytes.count)else{throw DrawingGeometryError.invalid("Tool pack exceeds 512 KiB or is empty")};return bytes}
    public static func encode(_ state:AdvancedToolPresetState)throws->Data{
        guard state.isValid else{throw DrawingGeometryError.invalid("Invalid custom tool preset state")};let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];return try bounded(encoder.encode(state))
    }
    public static func decode(_ bytes:Data)throws->AdvancedToolPresetState{
        let clean=try bounded(bytes);var validator=try PortablePresetJson(clean);try validator.check();let state=try JSONDecoder().decode(AdvancedToolPresetState.self,from:clean);guard state.isValid else{throw DrawingGeometryError.invalid("Invalid custom tool preset state")};return state
    }
    public static func export(_ state:AdvancedToolPresetState)throws->Data{
        guard state.isValid else{throw DrawingGeometryError.invalid("Invalid custom tool preset state")};let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];return try bounded(encoder.encode(Pack(format:format,schemaVersion:1,state:state)))
    }
    public static func importPack(_ bytes:Data)throws->AdvancedToolPresetState{
        let clean=try bounded(bytes);var validator=try PortablePresetJson(clean);try validator.check();let pack=try JSONDecoder().decode(Pack.self,from:clean)
        guard pack.format==format,pack.schemaVersion==1,pack.state.isValid else{throw DrawingGeometryError.invalid("Invalid or unsupported tool pack")};return pack.state
    }
    public static func encode(state:AdvancedToolPresetState)throws->Data{try encode(state)}
    public static func decode(bytes:Data)throws->AdvancedToolPresetState{try decode(bytes)}
    public static func export(state:AdvancedToolPresetState)throws->Data{try export(state)}
    public static func importPack(bytes:Data)throws->AdvancedToolPresetState{try importPack(bytes)}
}
