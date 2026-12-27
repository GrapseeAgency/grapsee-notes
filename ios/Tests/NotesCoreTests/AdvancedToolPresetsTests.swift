import XCTest
@testable import NotesCore
final class AdvancedToolPresetsTests:XCTestCase{
    private func id(_ n:Int)->String{String(format:"00000000-0000-4000-8000-%012d",n)}
    private func fixture()throws->AdvancedToolPresetState{
        let path=try DrawingGeometry.shape(id:"rectangle",rect:.init(x:0.1,y:0.2,width:0.3,height:0.4))
        let vector=AdvancedVectorPreset(id:id(1),name:"Editable shape",region:.init(contours:[path]),style:.init(fillColor:"#E8E1C9",strokeColor:"#6B794D",dash:[4,2],fillOpacity:0.6))
        let effect=AdvancedEffectPreset(id:id(2),name:"Warm grade",stack:.init(adjustments:.init(exposure:0.5),effects:[.init(effectId:"warm",amount:0.4),.init(effectId:"grain",amount:0.2)]))
        let tools=AdvancedToolSet(id:id(3),name:"Actual ink tools",toolIds:["pencil.graphite","ink.fine","erase.hard"])
        let layout=AdvancedLayoutPreset(id:id(4),name:"Focus vector",layout:.init(routeId:"vector-paths",showLeftPanel:false,showGuides:false))
        return .init(vectorPresets:[vector],effectPresets:[effect],toolSets:[tools],layoutPresets:[layout],activeLayoutId:layout.id,activeToolSetId:tools.id,shortcuts:["v":vector.id,"b":"advanced.studio-pencil"])
    }
    func testActualPortableRecordsAndShortcutsRoundTrip()throws{
        let s=try fixture();XCTAssertTrue(s.isValid);XCTAssertEqual(try AdvancedToolPresetCodec.decode(AdvancedToolPresetCodec.encode(s)),s)
        let bytes=try AdvancedToolPresetCodec.export(s);XCTAssertLessThan(bytes.count,AdvancedToolPresetCodec.maxBytes);let restored=try AdvancedToolPresetCodec.importPack(bytes);XCTAssertEqual(restored,s)
        XCTAssertNil(try AdvancedToolPresetCodec.importPack(AdvancedToolPresetCodec.export(.init())).shortcuts);XCTAssertEqual(restored.vectorPresets[0].region,s.vectorPresets[0].region);XCTAssertEqual(restored.effectPresets[0].stack,s.effectPresets[0].stack);XCTAssertEqual(restored.layoutPresets[0].layout.routeId,"vector-paths")
    }
    func testInvalidKnownRouteToolGeometryAndRecordBounds()throws{
        let s=try fixture();var bad=s;bad.toolSets[0].toolIds=["imaginary.tool"];XCTAssertFalse(bad.isValid)
        bad=s;bad.layoutPresets[0].layout.routeId="not-a-workspace";XCTAssertFalse(bad.isValid)
        bad=s;bad.activeLayoutId=id(99);XCTAssertFalse(bad.isValid)
        bad=s;bad.shortcuts=["Ctrl+Shift+X":id(1)];XCTAssertFalse(bad.isValid);bad.shortcuts=["x":"bad target\n"];XCTAssertFalse(bad.isValid)
        bad=s;bad.vectorPresets[0].id=bad.effectPresets[0].id;XCTAssertFalse(bad.isValid)
        bad=s;bad.vectorPresets=(0..<33).map{i in var p=s.vectorPresets[0];p.id=id(100+i);return p};XCTAssertFalse(bad.isValid)
        bad=s;bad.vectorPresets[0].region = .init(contours:[try DrawingGeometry.shape(id:"rectangle",rect:.init(x:4,y:4,width:0.5,height:0.5))]);XCTAssertFalse(bad.isValid);XCTAssertThrowsError(try AdvancedToolPresetCodec.export(bad))
    }
    func testInvalidFormatVersionTrailingOversizeAndIndependentWireFixture()throws{
        let bytes=try AdvancedToolPresetCodec.export(fixture()),text=String(decoding:bytes,as:UTF8.self)
        XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(Data((text+"junk").utf8)));XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(Data(text.replacingOccurrences(of:"\"schemaVersion\":1",with:"\"schemaVersion\":2").utf8)))
        XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(Data(repeating:0,count:AdvancedToolPresetCodec.maxBytes+1)));XCTAssertThrowsError(try AdvancedToolPresetCodec.importPack(Data([0xc3,0x28])))
        let canonical=#"{"format":"grapsee.gtoolpack","schemaVersion":1,"state":{"vectorPresets":[],"effectPresets":[],"toolSets":[{"id":"00000000-0000-4000-8000-000000000003","name":"Ink","toolIds":["ink.fine","erase.hard"]}],"layoutPresets":[{"id":"00000000-0000-4000-8000-000000000004","name":"Focus","layout":{"routeId":"guides","showLeftPanel":true,"showRightPanel":false,"showBottomBar":true,"showGuides":true}}],"activeLayoutId":"00000000-0000-4000-8000-000000000004","activeToolSetId":"00000000-0000-4000-8000-000000000003","shortcuts":{"i":"00000000-0000-4000-8000-000000000003"}}}"#
        let wire=try AdvancedToolPresetCodec.importPack(Data(canonical.utf8));XCTAssertEqual(wire.toolSets[0].toolIds,["ink.fine","erase.hard"]);XCTAssertFalse(wire.layoutPresets[0].layout.showRightPanel);XCTAssertEqual(wire.shortcuts?["i"],id(3))
    }
    func testStrictPortableWireGrammarAndExactTypesRejectMalformedOrAmbiguousPacks()throws{
        let canonical=##"{"format":"grapsee.gtoolpack","schemaVersion":1,"state":{"vectorPresets":[{"id":"00000000-0000-4000-8000-000000000001","name":"Curve ✦","region":{"contours":[{"closed":true,"nodes":[{"point":{"x":0.1,"y":0.2},"mode":"corner"},{"point":{"x":0.6,"y":0.2},"incoming":{"x":0.4,"y":0.1},"mode":"smooth"},{"point":{"x":0.6,"y":0.7},"mode":"corner"}]}]},"style":{"fillColor":"#E8E1C9","strokeColor":null,"strokeWidth":2,"opacity":1,"lineCap":"round","lineJoin":"round","dash":[],"shapeLabel":"Path","fillOpacity":0.8,"strokeOpacity":1}}],"effectPresets":[{"id":"00000000-0000-4000-8000-000000000002","name":"Tone","stack":{"adjustments":{"exposure":0.5,"contrast":0,"highlights":0,"shadows":0,"saturation":0,"temperature":0,"tint":0,"clarity":0,"detail":0},"effects":[{"effectId":"grain","amount":0.25}]}}],"toolSets":[{"id":"00000000-0000-4000-8000-000000000003","name":"Ink","toolIds":["ink.fine","erase.hard"]}],"layoutPresets":[{"id":"00000000-0000-4000-8000-000000000004","name":"Focus","layout":{"routeId":"guides","showLeftPanel":true,"showRightPanel":false,"showBottomBar":true,"showGuides":true}}],"shortcuts":{"v":"00000000-0000-4000-8000-000000000001"}}}"##
        func read(_ s:String)throws->AdvancedToolPresetState{try AdvancedToolPresetCodec.importPack(Data(s.utf8))}
        let valid=try read(canonical);XCTAssertEqual(valid.vectorPresets[0].name,"Curve ✦");XCTAssertEqual(valid.vectorPresets[0].region.contours[0].nodes[1].incoming,GeometryPoint(x:0.4,y:0.1));XCTAssertNil(valid.vectorPresets[0].style.strokeColor)
        XCTAssertEqual(valid.effectPresets[0].stack.effects[0].amount,0.25,accuracy:1e-9);XCTAssertFalse(valid.layoutPresets[0].layout.showRightPanel)
        XCTAssertEqual(try read(canonical.replacingOccurrences(of:#""strokeColor":null,"#,with:"")),valid);XCTAssertEqual(try read(canonical.replacingOccurrences(of:"Curve ✦",with:#"Curve \u2726"#)),valid)
        var invalid:[String]=[]
        invalid.append(canonical.replacingOccurrences(of:#""schemaVersion":1"#,with:#""schemaVersion":1,"schemaVersion":1"#))
        invalid.append(canonical.replacingOccurrences(of:#""schemaVersion":1"#,with:#""schemaVersion":1,"schemaVersi\u006fn":1"#))
        invalid.append(canonical.replacingOccurrences(of:#""schemaVersion":1"#,with:#""schemaVersion":01"#))
        invalid.append(canonical.replacingOccurrences(of:#""schemaVersion":1"#,with:#""schemaVersion":"1""#))
        invalid.append(canonical.replacingOccurrences(of:#""schemaVersion":1"#,with:#""schemaVersion":1/*comment*/"#))
        invalid.append(canonical.replacingOccurrences(of:#""format""#,with:"'format'"))
        invalid.append(canonical.replacingOccurrences(of:#""strokeWidth":2"#,with:#""strokeWidth":"2""#))
        invalid.append(canonical.replacingOccurrences(of:#""x":0.1"#,with:#""x":"0.1""#))
        invalid.append(canonical.replacingOccurrences(of:#""showRightPanel":false"#,with:#""showRightPanel":"false""#))
        invalid.append(canonical.replacingOccurrences(of:#""name":"Ink""#,with:#""name":73"#))
        invalid.append(canonical.replacingOccurrences(of:#""incoming":{"x":0.4,"y":0.1}"#,with:#""incoming":"invalid""#))
        invalid.append(canonical.replacingOccurrences(of:"Curve ✦",with:#"Curve \uD800"#))
        let nested=String(repeating:"[",count:42)+"0"+String(repeating:"]",count:42)
        invalid.append(String(canonical.dropLast())+",\"extension\":"+nested+"}")
        invalid.append(String(canonical.dropLast())+",}")
        invalid.append(canonical.replacingOccurrences(of:#""exposure":0.5"#,with:#""exposure":1e9999"#))
        for (i,bad) in invalid.enumerated(){XCTAssertThrowsError(try read(bad),"Malformed/ambiguous fixture \(i)")}
    }

}
