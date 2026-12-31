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
/// Only the Paper inspector's pending values; never serialized to a drawing.
/// The complete saved record and actual source profile are captured, not just
/// their IDs. Every fresh selection/discard/accepted Use gets a new owner.
struct PaperBrushPresetDraft:Equatable,Sendable{
    struct Values:Equatable,Sendable{
        var source:AdvancedBrushProfile
        var settings:AdvancedBrushSettings
        var includeColour:Bool
    }
    let incarnation:UUID
    let saved:AdvancedBrushProfile
    let baseline:Values
    private(set) var values:Values
    init(saved:AdvancedBrushProfile,profiles:[AdvancedBrushProfile]){
        let source=saved.sourceBrushId.flatMap{id in profiles.first{$0.id==id}} ?? saved
        let start=Values(source:source,settings:saved.settings,includeColour:saved.presetColor != nil)
        self.init(saved:saved,baseline:start)
    }
    private init(saved:AdvancedBrushProfile,baseline:Values,values:Values?=nil){
        self.saved=saved;self.baseline=baseline;self.values=values ?? baseline;incarnation=UUID()
    }
    func reowning()->Self{Self(saved:saved,baseline:baseline,values:values)}
    var dirty:Bool{values != baseline}
    func matchesSaved(_ profiles:[AdvancedBrushProfile])->Bool{profiles.first{$0.id==saved.id}==saved}
    func matchesSource(_ profiles:[AdvancedBrushProfile])->Bool{profiles.first{$0.id==values.source.id}==values.source}
    mutating func edit(owner:UUID,profiles:[AdvancedBrushProfile],_ change:(inout Values)->Void)->Bool{
        guard incarnation==owner,matchesSaved(profiles) else{return false}
        var next=values;change(&next)
        guard next.settings.isValid,profiles.first(where:{$0.id==next.source.id})==next.source else{return false}
        values=next;return true
    }
    var sourceOverride:String?{
        let stored=saved.sourceBrushId ?? saved.id
        return values.source.id==stored || values.source.id==saved.id ? nil:values.source.id
    }
    func discarding(profiles:[AdvancedBrushProfile])->Self?{
        guard let current=profiles.first(where:{$0.id==saved.id}) else{return nil}
        return Self(saved:current,profiles:profiles)
    }
    func accepting(owner:UUID,profiles:[AdvancedBrushProfile])->Self?{
        guard incarnation==owner,matchesSaved(profiles),matchesSource(profiles) else{return nil}
        return Self(saved:saved,baseline:values)
    }
    @discardableResult func apply(owner:UUID,to engine:inout DrawingEngine)->Bool{
        let profiles=engine.advancedBrushState.allProfiles
        guard incarnation==owner,matchesSaved(profiles),matchesSource(profiles) else{return false}
        return engine.applyPaperBrushPreset(id:saved.id,sourceBrushID:sourceOverride,settings:values.settings,includeColor:values.includeColour)
    }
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
    public var hasPaperProfileReferences:Bool{
        let refs=Array((shortcuts ?? [:]).values)+Array((tags ?? [:]).keys)+(favorites ?? [])
        return refs.contains{AdvancedBrushCatalog.paperProfileIds.contains($0)}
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
struct PortablePresetJson{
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
        guard state.isValid else{throw DrawingGeometryError.invalid("Invalid custom tool preset state")};let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];return try bounded(encoder.encode(Pack(format:format,schemaVersion:state.hasPaperProfileReferences ? 2:1,state:state)))
    }
    public static func importPack(_ bytes:Data)throws->AdvancedToolPresetState{
        let clean=try bounded(bytes);var validator=try PortablePresetJson(clean);try validator.check();let pack=try JSONDecoder().decode(Pack.self,from:clean)
        guard pack.format==format,pack.schemaVersion==(pack.state.hasPaperProfileReferences ? 2:1),pack.state.isValid else{throw DrawingGeometryError.invalid("Invalid or unsupported tool pack")};return pack.state
    }
    public static func encode(state:AdvancedToolPresetState)throws->Data{try encode(state)}
    public static func decode(bytes:Data)throws->AdvancedToolPresetState{try decode(bytes)}
    public static func export(state:AdvancedToolPresetState)throws->Data{try export(state)}
    public static func importPack(bytes:Data)throws->AdvancedToolPresetState{try importPack(bytes)}
}

/// Device-local portable saved definitions, never a drawing's artwork, draft or active tool.
public struct AdvancedStudioPresetLibrary:Codable,Equatable,Sendable{
    public static let maxBytes=2*1024*1024
    private static let format="grapsee.gstudio-library"
    public static let empty=Self(brushes:AdvancedBrushState(),tools:AdvancedToolPresetState())
    public let brushes:AdvancedBrushState
    public let tools:AdvancedToolPresetState
    public init(brushes:AdvancedBrushState,tools:AdvancedToolPresetState){
        self.brushes=brushes
        var canonical=tools
        // Both platforms omit the legacy default even-odd winding on the wire, preserving
        // the same geometry rather than manufacturing a separate conflicting preset record.
        canonical.vectorPresets=tools.vectorPresets.map{record in var r=record;if r.style.fillRule=="evenodd"{r.style.fillRule=nil};return r}
        self.tools=canonical
    }
    public static func capture(brushes:AdvancedBrushState,tools:AdvancedToolPresetState)->Self{
        var b=brushes,t=tools;b.selectedId=empty.brushes.selectedId;b.draftSettings=nil;b.draftSourceBrushId=nil;b.recent=[];t.activeLayoutId=nil;t.activeToolSetId=nil
        return Self(brushes:b,tools:t)
    }
    public var requiredSchemaVersion:Int{brushes.hasPaperGeometry || brushes.hasPaperPresetMetadata || tools.hasPaperProfileReferences ? 2:1}
    public var isValid:Bool{
        guard brushes.selectedId==Self.empty.brushes.selectedId,brushes.draftSettings==nil,brushes.draftSourceBrushId==nil,brushes.recent.isEmpty,tools.activeLayoutId==nil,tools.activeToolSetId==nil,brushes.isValid,tools.isValid else{return false}
        let ids=brushes.allProfiles.map(\.id)+tools.vectorPresets.map(\.id)+tools.effectPresets.map(\.id)+tools.toolSets.map(\.id)+tools.layoutPresets.map(\.id)
        let unique=Set(ids)
        return unique.count==ids.count && (tools.tags?.keys.allSatisfy{unique.contains($0)} ?? true) && (tools.shortcuts?.values.allSatisfy{unique.contains($0)} ?? true)
    }
    private struct Envelope:Codable{let format:String;let schemaVersion:Int;let brushes:AdvancedBrushState;let tools:AdvancedToolPresetState}
    public func encoded()throws->Data{
        guard isValid else{throw DrawingGeometryError.invalid("Invalid saved preset library or missing referenced brush.")}
        _=try AdvancedToolPresetCodec.export(tools)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(Envelope(format:Self.format,schemaVersion:requiredSchemaVersion,brushes:brushes,tools:tools))
        guard data.count<=Self.maxBytes else{throw DrawingGeometryError.invalid("Preset library exceeds 2 MiB; save fewer definitions.")};return data
    }
    public static func decode(_ bytes:Data)throws->Self{
        guard (1...maxBytes).contains(bytes.count)else{throw DrawingGeometryError.invalid("Library exceeds 2 MiB or is empty.")}
        var validator=try PortablePresetJson(bytes);try validator.check()
        guard let root=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],Set(root.keys)==Set(["format","schemaVersion","brushes","tools"])else{throw DrawingGeometryError.invalid("Unsupported preset library.")}
        let raw=try JSONDecoder().decode(Envelope.self,from:bytes)
        guard raw.format==format,(1...2).contains(raw.schemaVersion) else{throw DrawingGeometryError.invalid("Unsupported preset library.")}
        let library=Self(brushes:raw.brushes,tools:raw.tools)
        guard raw.schemaVersion==library.requiredSchemaVersion else{throw DrawingGeometryError.invalid("Unsupported preset library feature version.")}
        let canonical=try JSONSerialization.jsonObject(with:library.encoded())
        try exactFields(root,canonical)
        return library
    }
    private static let optionalFields:Set<String>=["draftSettings","stabilization","tipSource","textureSource","taper","pressureEnabled","presetColor","sourceBrushId","draftSourceBrushId","activeLayoutId","activeToolSetId","shortcuts","tags","favorites","incoming","outgoing","fillColor","strokeColor","fillRule"]
    private static func exactFields(_ actual:Any,_ canonical:Any)throws{
        if let a=actual as? [String:Any],let c=canonical as? [String:Any]{
            for (key,value) in c{if let other=a[key]{try exactFields(other,value)}else{guard optionalFields.contains(key),value is NSNull else{throw DrawingGeometryError.invalid("Missing library field \(key)")}}}
            for (key,value) in a where c[key]==nil{guard optionalFields.contains(key),(value is NSNull || (key=="fillRule" && (value as? String)=="evenodd")) else{throw DrawingGeometryError.invalid("Unknown library field \(key)")}}
        }else if let a=actual as? [Any],let c=canonical as? [Any]{guard a.count==c.count else{throw DrawingGeometryError.invalid("Invalid library array.")};for (x,y) in zip(a,c){try exactFields(x,y)}}
    }
    public func merging(_ other:Self)throws->Self{
        guard isValid,other.isValid else{throw DrawingGeometryError.invalid("Invalid preset library.")}
        func records<T:Equatable>(_ a:[T],_ b:[T],_ id:(T)->String)throws->[T]{
            var list=a,index=Dictionary(uniqueKeysWithValues:a.map{(id($0),$0)})
            for item in b{let key=id(item);if let prior=index[key]{guard prior==item else{throw DrawingGeometryError.invalid("Saved record \(key) differs; resolve the conflict or explicitly replace the device library.")}}else{index[key]=item;list.append(item)}}
            return list
        }
        func union(_ a:[String],_ b:[String],fold:Bool=false)->[String]{var seen=Set<String>();return (a+b).filter{seen.insert(fold ? $0.lowercased():$0).inserted}}
        var b=brushes;b.custom=try records(b.custom,other.brushes.custom,{$0.id});b.imported=try records(b.imported,other.brushes.imported,{$0.id});b.collections=try records(b.collections,other.brushes.collections,{$0.id});b.favorites=union(b.favorites,other.brushes.favorites)
        var t=tools;t.vectorPresets=try records(t.vectorPresets,other.tools.vectorPresets,{$0.id});t.effectPresets=try records(t.effectPresets,other.tools.effectPresets,{$0.id});t.toolSets=try records(t.toolSets,other.tools.toolSets,{$0.id});t.layoutPresets=try records(t.layoutPresets,other.tools.layoutPresets,{$0.id})
        var shortcuts=t.shortcuts ?? [:];for (key,id) in other.tools.shortcuts ?? [:]{guard shortcuts[key]==nil||shortcuts[key]==id else{throw DrawingGeometryError.invalid("Shortcut \(key) already refers to another preset.")};shortcuts[key]=id};t.shortcuts=shortcuts.isEmpty ? nil:shortcuts
        var tags=t.tags ?? [:];for (key,labels) in other.tools.tags ?? [:]{tags[key]=union(tags[key] ?? [],labels,fold:true)};t.tags=tags.isEmpty ? nil:tags
        let stars=union(t.favorites ?? [],other.tools.favorites ?? []);t.favorites=stars.isEmpty ? nil:stars
        let result=Self(brushes:b,tools:t);_=try result.encoded();return result
    }
}

/// An immutable validated result that can be prepared off-main. Only the exact source document may consume it.
public struct AdvancedStudioPresetInstall:Sendable{
    let source:DrawingDocument
    let candidate:DrawingDocument
    private init(source:DrawingDocument,candidate:DrawingDocument){self.source=source;self.candidate=candidate}
    public static func prepare(document:DrawingDocument,library:AdvancedStudioPresetLibrary)throws->Self{
        guard document.isValid else{throw DrawingGeometryError.invalid("The current drawing is invalid.")}
        let oldBrush=document.advancedBrushState ?? AdvancedBrushState(),oldTool=document.advancedToolPresetState ?? AdvancedToolPresetState()
        let merged=try AdvancedStudioPresetLibrary.capture(brushes:oldBrush,tools:oldTool).merging(library)
        var brush=merged.brushes,tool=merged.tools,candidate=document
        brush.selectedId=oldBrush.selectedId;brush.draftSettings=oldBrush.draftSettings;brush.draftSourceBrushId=oldBrush.draftSourceBrushId;brush.recent=oldBrush.recent
        tool.activeLayoutId=oldTool.activeLayoutId;tool.activeToolSetId=oldTool.activeToolSetId
        candidate.advancedBrushState=brush;candidate.advancedToolPresetState=tool;candidate=candidate.normalizedPaperSchema()
        guard candidate.isValid else{throw DrawingGeometryError.invalid("Combined preset library exceeds this drawing's limits.")}
        return Self(source:document,candidate:candidate)
    }
}
