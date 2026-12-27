import XCTest
@testable import NotesCore
final class AdvancedMaterialEffectsTests:XCTestCase{
    let w=48,h=40
    private func fixture()->[UInt32]{(0..<w*h).map{i in let x=i%w,y=i/w,a:UInt32=x==0 ? 0:x==1 ? 96:255;let r=UInt32(min(235,30+4*x)),g=UInt32(min(240,30+5*y)),b=UInt32(25+(x*17+y*11)%210);return (a<<24)|(r<<16)|(g<<8)|b}}
    func testActualLibraryDistinctTextureAndControlResponse()throws{
        let ps=AdvancedMaterialCatalog.profiles;XCTAssertEqual(ps.count,40);XCTAssertEqual(Set(ps.map{$0.category}).count,8)
        let previews=try ps.map{try XCTUnwrap(AdvancedMaterialEffects.materialPreview(materialId:$0.id,size:48)).pixels};XCTAssertEqual(Set(previews).count,40)
        let f=fixture(),original=AdvancedMaterialOverlay()
        func image(_ o:AdvancedMaterialOverlay)->[UInt32]{var p=f;XCTAssertTrue(AdvancedMaterialEffects.applyMaterial(pixels:&p,width:w,height:h,overlay:o));return p}
        var zero=original;zero.strength=0;XCTAssertEqual(image(zero),f)
        let base=image(original);XCTAssertNotEqual(base,f);XCTAssertTrue(base.indices.allSatisfy{base[$0]>>24==f[$0]>>24})
        let changes:[(inout AdvancedMaterialOverlay)->Void]=[{$0.strength=0.1},{$0.scale=2},{$0.grain=0.9},{$0.roughness=0.1},{$0.height=0.9},{$0.detail=0.1},{$0.blendMode="screen"}]
        for change in changes{var o=original;change(&o);XCTAssertNotEqual(image(o),base)}
        var bad=original;bad.scale=0;var p=f;XCTAssertFalse(AdvancedMaterialEffects.applyMaterial(pixels:&p,width:w,height:h,overlay:bad))
    }
    func testRealAdjustmentsEffectsPreserveAlphaZeroAmount(){
        let f=fixture();var p=f;XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&p,width:w,height:h,stack:.init()));XCTAssertEqual(p,f)
        let adjustment=AdvancedImageAdjustments(exposure:0.8,contrast:0.2,highlights:-0.1,shadows:0.4,saturation:0.15,temperature:0.25,tint:-0.1,clarity:0.4,detail:0.3)
        XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&p,width:w,height:h,stack:.init(adjustments:adjustment)));XCTAssertNotEqual(p,f);XCTAssertTrue(p.indices.allSatisfy{p[$0]>>24==f[$0]>>24})
        var outputs=Set<[UInt32]>()
        for e in AdvancedImageCatalog.effects{var x=f;XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&x,width:w,height:h,stack:.init(effects:[.init(effectId:e.id)])),e.id);XCTAssertTrue(x.indices.allSatisfy{x[$0]>>24==f[$0]>>24},e.id);XCTAssertNotEqual(x,f,e.id);outputs.insert(x)
            var zero=f;XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&zero,width:w,height:h,stack:.init(effects:[.init(effectId:e.id,amount:0)])));XCTAssertEqual(zero,f)}
        XCTAssertEqual(outputs.count,28)}
    func testOrderedStackPersistence()throws{
        let f=fixture(),a=AdvancedEffectStack(adjustments:.init(exposure:0.3,contrast:0.18),effects:[.init(effectId:"grain",amount:0.4),.init(effectId:"warm",amount:0.8)])
        var b=a;b.effects.reverse();var x=f,y=f
        XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&x,width:w,height:h,stack:a));XCTAssertTrue(AdvancedMaterialEffects.applyEffects(pixels:&y,width:w,height:h,stack:b));XCTAssertNotEqual(x,y)
        XCTAssertEqual(try JSONDecoder().decode(AdvancedEffectStack.self,from:JSONEncoder().encode(a)),a)
        let m=AdvancedMaterialOverlay(materialId:"wood",strength:0.4,scale:1.5,blendMode:"overlay");XCTAssertEqual(try JSONDecoder().decode(AdvancedMaterialOverlay.self,from:JSONEncoder().encode(m)),m)
        XCTAssertFalse(AdvancedEffectStack(effects:Array(repeating:.init(effectId:"warm"),count:13)).isValid);XCTAssertFalse(AdvancedImageEffect(effectId:"fake").isValid);XCTAssertFalse(AdvancedImageAdjustments(exposure:4).isValid)
    }
    func testActualUpscalePremultipliedAndRepairSelectedOnly()throws{
        let red:UInt32=0xffff0000,up=try XCTUnwrap(AdvancedMaterialEffects.upscale2x(pixels:[red,0x000000ff],width:2,height:1))
        XCTAssertEqual(up.width,4);XCTAssertEqual(up.height,2);XCTAssertEqual(up.pixels[0],red);XCTAssertEqual(up.pixels[3],0)
        for p in up.pixels where p>>24>0{XCTAssertEqual(p&0xffffff,0xff0000)}
        let base:UInt32=0xff637c9a;var original=Array(repeating:base,count:100),mask=Array(repeating:0,count:100);original[44]=0xfff00000;mask[44]=255
        let repair=try XCTUnwrap(AdvancedMaterialEffects.removeSelected(pixels:original,width:10,height:10,mask:mask));XCTAssertEqual(repair.pixels,Array(repeating:base,count:100));XCTAssertEqual(original[44],0xfff00000)
        XCTAssertNil(AdvancedMaterialEffects.removeSelected(pixels:original,width:10,height:10,mask:Array(repeating:255,count:100)))
        mask[44]=128;let q=try XCTUnwrap(AdvancedMaterialEffects.removeSelected(pixels:original,width:10,height:10,mask:mask));XCTAssertNotEqual(q.pixels[44],base);XCTAssertNotEqual(q.pixels[44],original[44]);XCTAssertTrue(q.pixels.indices.filter{$0 != 44}.allSatisfy{q.pixels[$0]==original[$0]})}
    func testCustomPngIntegrityAndActualTexturePixels()throws{
        // independently generated 1×1 RGBA PNG with correct CRCs.
        let good="iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNQcEj4DwADBAHAgChw2gAAAABJRU5ErkJggg=="
        let m=AdvancedMaterialImage(name:"Custom",width:1,height:1,pngBase64:good);XCTAssertTrue(m.isValid)
        var bad=m;bad.width=2;XCTAssertFalse(bad.isValid);var data=try XCTUnwrap(Data(base64Encoded:good));data[data.count-1]&+=1;bad=m;bad.pngBase64=data.base64EncodedString();XCTAssertFalse(bad.isValid)
        let o=AdvancedMaterialOverlay(materialId:"custom",customImage:m);let f=fixture();var p=f
        XCTAssertFalse(AdvancedMaterialEffects.applyMaterial(pixels:&p,width:w,height:h,overlay:o));XCTAssertTrue(AdvancedMaterialEffects.applyMaterial(pixels:&p,width:w,height:h,overlay:o,customPixels:[0xff204060]));XCTAssertNotEqual(p,f)
        XCTAssertEqual(try JSONDecoder().decode(AdvancedMaterialOverlay.self,from:JSONEncoder().encode(o)),o)}
}
