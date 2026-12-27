import XCTest
@testable import NotesCore
final class AdvancedBrushEngineTests:XCTestCase{
    private let points=[DrawingPoint(x:0.1,y:0.4,pressure:0.25,tilt:0.1,elapsedMs:0),DrawingPoint(x:0.4,y:0.5,pressure:0.65,tilt:0.5,elapsedMs:170),DrawingPoint(x:0.85,y:0.3,pressure:1,tilt:0.8,elapsedMs:420)]
    private var base:AdvancedBrushSettings{AdvancedBrushSettings(size:36,flow:0.7,spacing:0.12,pressureSize:0.8,pressureOpacity:0.6,textureEnabled:true,grainStrength:0.4)}
    private func dabs(_ s:AdvancedBrushSettings,_ pts:[DrawingPoint]?=nil)->[AdvancedBrushDab]{
        AdvancedBrushRaster.dabs(points:pts ?? points,paperWidth:256,paperHeight:192,size:36,settings:s,strokeId:"actual-synthetic-stroke")
    }
    func testActualCatalogAndNamedProfiles(){
        let all=AdvancedBrushCatalog.builtIns;XCTAssertEqual(all.count,49);XCTAssertEqual(Set(all.map{$0.id}).count,all.count)
        XCTAssertTrue(all.allSatisfy{$0.isValid})
        for c in AdvancedBrushCatalog.categories where c != "Custom"{XCTAssertTrue(all.contains{$0.category==c})}
        let names=["Studio Pencil","Soft Sketch","Mechanical Pencil","Textured Pencil","Charcoal Stick","Compressed Charcoal","Conte Pencil","Graphite Wash","Soft Round","Inking Pen","Watercolour Wash","Oil Paint","Charcoal Grain","Soft Airbrush","Cloud Texture"]
        for name in names{XCTAssertTrue(all.contains{$0.name==name})}
        for i in all.indices{for j in all.indices where i<j{XCTAssertNotEqual(all[i].settings,all[j].settings)}}
        XCTAssertTrue(AdvancedBrushState().favorites.isEmpty);XCTAssertTrue(AdvancedBrushState().recent.isEmpty)
    }
    func testDeterministicActualPressureFlowTiltSpeedAndSpacing(){
        var s=base;let normal=dabs(s);XCTAssertGreaterThan(normal.count,10);XCTAssertEqual(normal,dabs(s))
        s.spacing=0.5;XCTAssertLessThan(dabs(s).count,normal.count)
        s=base;s.flow=0.25;XCTAssertTrue(zip(dabs(s),normal).allSatisfy{$0.0.alpha<$0.1.alpha})
        s=base;s.scatter=0.7;XCTAssertNotEqual(normal,dabs(s));s=base;s.jitter=0.8;XCTAssertNotEqual(normal,dabs(s))
        s=base;s.roundness=0.4;s.angle=35;s.rotateWithStroke=true;XCTAssertNotEqual(normal,dabs(s))
        s=base;s.pressureCurve=[0,0.05,0.35,1];XCTAssertLessThan(dabs(s).first!.diameter,normal.first!.diameter)
        s=base;s.speedSize=1;s.speedOpacity=1;s.tiltSize=0.7;s.tiltOpacity=0.7;s.tiltAngle=60
        let fast=dabs(s,points.enumerated().map{i,p in var q=p;q.elapsedMs=Double(i)*15;return q})
        let slow=dabs(s,points.enumerated().map{i,p in var q=p;q.elapsedMs=Double(i)*500;return q})
        XCTAssertLessThan(fast.first!.diameter,slow.first!.diameter);XCTAssertLessThan(fast.first!.alpha,slow.first!.alpha)
        s=base;s.tiltSize=1;s.tiltAngle=80;XCTAssertGreaterThan(dabs(s).last!.diameter,normal.last!.diameter)
    }
    func testEveryActualTipAndMaterialDistinct(){
        var plain=base;plain.grainStrength=0;plain.textureEnabled=false;plain.hardness=0.55
        let masks=AdvancedBrushCatalog.shapes.map{shape->[UInt8] in var s=plain;s.shape=shape;return AdvancedBrushRaster.tipMask(settings:s)}
        XCTAssertTrue(masks.allSatisfy{$0.count==96*96&&$0.contains{v in v>0}&&$0.contains(0)})
        XCTAssertEqual(Set(masks).count,masks.count)
        var soft=plain;soft.hardness=0.12;var hard=plain;hard.hardness=0.94
        XCTAssertGreaterThan(AdvancedBrushRaster.tipMask(settings:hard).reduce(0){$0+Int($1)},AdvancedBrushRaster.tipMask(settings:soft).reduce(0){$0+Int($1)})
        let textures=AdvancedBrushCatalog.textures.map{texture->[UInt8] in var s=base;s.textureKind=texture;return AdvancedBrushRaster.tipMask(settings:s,variant:2)}
        XCTAssertEqual(Set(textures).count,textures.count)
        let blends=AdvancedBrushCatalog.textureBlends.map{blend->[UInt8] in var s=base;s.textureBlend=blend;return AdvancedBrushRaster.tipMask(settings:s,variant:3)}
        XCTAssertEqual(Set(blends).count,blends.count)
        var s=base;s.textureScale=2.3;XCTAssertNotEqual(AdvancedBrushRaster.tipMask(settings:base,variant:2),AdvancedBrushRaster.tipMask(settings:s,variant:2))
        s=base;s.flipX=true;XCTAssertNotEqual(AdvancedBrushRaster.tipMask(settings:base,variant:1),AdvancedBrushRaster.tipMask(settings:s,variant:1))
        s=base;s.flipY=true;XCTAssertNotEqual(AdvancedBrushRaster.tipMask(settings:base,variant:1),AdvancedBrushRaster.tipMask(settings:s,variant:1))
    }
    func testAdvancedHistoryImmutableStrokeAndPortablePacks()throws{
        var e=DrawingEngine();let old=e.document;XCTAssertNil(old.advancedBrushState);XCTAssertNil(old.brush.advancedBrush)
        XCTAssertTrue(e.selectAdvancedBrush("advanced.studio-pencil"));let first=e.advancedBrushState.selectedProfile.settings
        XCTAssertTrue(e.begin(points[0]));e.append(points[1]);e.append(points[2]);XCTAssertTrue(e.end())
        let mark=e.document.activeLayer.objects[0];XCTAssertEqual(mark.advancedBrush,first);XCTAssertEqual(mark.shape,"advanced-brush-v1")
        XCTAssertEqual(mark.points.last?.elapsedMs,420)
        var edit=first;edit.size=72;edit.flow=0.41;edit.spacing=0.33;edit.shape="diamond"
        XCTAssertTrue(e.updateAdvancedBrushSettings(edit));XCTAssertTrue(e.canUndoAdvancedBrushEdit)
        XCTAssertTrue(e.undoAdvancedBrushEdit());XCTAssertEqual(e.advancedBrushState.selectedProfile.settings,first)
        XCTAssertTrue(e.redoAdvancedBrushEdit());XCTAssertEqual(e.advancedBrushState.selectedProfile.settings,edit)
        XCTAssertEqual(e.document.activeLayer.objects[0],mark)
        XCTAssertTrue(e.saveAdvancedBrush("Story pencil"));let id=e.advancedBrushState.selectedId
        XCTAssertTrue(e.toggleAdvancedBrushFavorite(id));XCTAssertTrue(e.createAdvancedBrushCollection("Manga set",brushIds:[id]))
        let pack=try e.exportAdvancedBrushes([id]),decoded=try AdvancedBrushCodec.decodePack(pack)
        XCTAssertEqual(decoded.profiles.first?.settings,edit);XCTAssertEqual(decoded.collections.first?.name,"Manga set")
        XCTAssertTrue(e.importAdvancedBrushes(pack));XCTAssertNotEqual(e.advancedBrushState.imported.first?.id,id)
        XCTAssertEqual(e.advancedBrushState.imported.first?.settings,edit);XCTAssertEqual(e.advancedBrushState.collections.count,2)
        XCTAssertFalse(e.importAdvancedBrushes(Data("{\"kind\":\"fake\"}".utf8)))
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
        XCTAssertTrue(e.selectTool("pencil.mechanical"));XCTAssertNil(e.brush.advancedBrush)
        XCTAssertTrue(e.begin(points[0]));e.append(points[2]);XCTAssertTrue(e.end());XCTAssertNil(e.document.activeLayer.objects.last?.advancedBrush);XCTAssertNil(e.document.activeLayer.objects.last?.points.last?.elapsedMs)
        let legacy=try DrawingDocumentCodec.encode(old)
        XCTAssertFalse(String(decoding:legacy,as:UTF8.self).contains("advancedBrush"));XCTAssertEqual(try DrawingDocumentCodec.decode(legacy),old)
    }
    func testInvalidSettingsAndOversizedPackNotDestructive(){
        var e=DrawingEngine();XCTAssertTrue(e.selectAdvancedBrush("advanced.soft-round"));let before=e.document
        var bad=base;bad.spacing=0;XCTAssertFalse(e.updateAdvancedBrushSettings(bad))
        bad=base;bad.pressureCurve=[0.1,0.8,0.4,1];XCTAssertFalse(e.updateAdvancedBrushSettings(bad))
        bad=base;bad.grainStrength=Double.nan;XCTAssertFalse(e.updateAdvancedBrushSettings(bad))
        XCTAssertFalse(e.importAdvancedBrushes(Data(repeating:32,count:AdvancedBrushCodec.maximumPackBytes+1)))
        XCTAssertEqual(e.document,before)
    }
}
