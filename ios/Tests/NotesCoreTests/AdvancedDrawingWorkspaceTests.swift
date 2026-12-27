import Foundation
import XCTest
@testable import NotesCore

final class AdvancedDrawingWorkspaceTests:XCTestCase {
    func testAllEighteenExactLandscapeWorkspaceRoutesAreUniqueAndBounded(){
        let ids=["brush-library","brush-editor","colour-studio","layers","selection","shapes","vector-paths","transform",
            "guides","canvas-paper","typography","materials","effects","diagrams","stylus","animation","import-export","presets"]
        XCTAssertEqual(AdvancedDrawingPage.allCases.map{$0.id},ids)
        for p in AdvancedDrawingPage.allCases{XCTAssertEqual(AdvancedDrawingPage(rawValue:p.id),p)}
        XCTAssertNil(AdvancedDrawingPage(rawValue:"invented"))
        XCTAssertEqual(AdvancedDrawingPage.forCategory("materials"),.materials)
        XCTAssertEqual(AdvancedDrawingPage.forCategory("pencils"),.brushLibrary)
        XCTAssertEqual(AdvancedDrawingPage.allCases.filter{$0.modern}.map{$0.id},Array(ids.suffix(4)))
        let categories=AdvancedDrawingPage.allCases.flatMap{$0.categoryIds}
        XCTAssertEqual(categories.count,Set(categories).count)
    }
    func testExactSrgbAndHsbConversionsWithInvalidInputRejection()throws{
        XCTAssertEqual(AdvancedColourMath.fromHSB(hue:0,saturation:1,brightness:1),"#FF0000")
        XCTAssertEqual(AdvancedColourMath.fromHSB(hue:120,saturation:1,brightness:1),"#00FF00")
        XCTAssertEqual(AdvancedColourMath.fromHSB(hue:240,saturation:1,brightness:1),"#0000FF")
        XCTAssertEqual(AdvancedColourMath.fromHSB(hue:360,saturation:1,brightness:1),"#FF0000")
        XCTAssertEqual(AdvancedColourMath.fromHSB(hue:120,saturation:0,brightness:0.5),"#808080")
        XCTAssertEqual(AdvancedColourMath.fromHex("e29c3a"),AdvancedRgb(red:226,green:156,blue:58))
        XCTAssertNil(AdvancedColourMath.fromRGB(red:256,green:0,blue:0));XCTAssertNil(AdvancedColourMath.fromHex("#GG0000"))
        XCTAssertNil(AdvancedColourMath.fromHSB(hue:.nan,saturation:1,brightness:1))
        for r in stride(from:0,through:255,by:17){for g in stride(from:0,through:255,by:51){for b in stride(from:0,through:255,by:85){
            let s=try XCTUnwrap(AdvancedColourMath.fromRGB(red:r,green:g,blue:b))
            let h=try XCTUnwrap(AdvancedColourMath.toHSB(s))
            XCTAssertEqual(s,AdvancedColourMath.fromHSB(hue:h.hue,saturation:h.saturation,brightness:h.brightness))
        }}}
    }
    func testGenuineHarmoniesAndDeterministicDistinctStyleVariants(){
        let seed="#E29C3A"
        let modes=AdvancedColourMath.harmonyModes.map{AdvancedColourMath.harmony(hex:seed,mode:$0,variant:2)}
        XCTAssertTrue(modes.allSatisfy{$0.count==5&&$0.contains(seed)&&Set($0).count==5})
        XCTAssertEqual(Set(modes).count,5)
        XCTAssertTrue(AdvancedColourMath.harmony(hex:seed,mode:"no-such-mode").isEmpty)
        let styles=AdvancedColourMath.generatorStyles.map{AdvancedColourMath.generatedPalette(seedHex:seed,style:$0,variant:2)}
        XCTAssertTrue(styles.allSatisfy{$0.count==5&&Set($0).count==5});XCTAssertEqual(Set(styles).count,6)
        for style in AdvancedColourMath.generatorStyles{
            let a=AdvancedColourMath.generatedPalette(seedHex:seed,style:style,variant:1)
            XCTAssertEqual(a,AdvancedColourMath.generatedPalette(seedHex:seed,style:style,variant:1))
            XCTAssertNotEqual(a,AdvancedColourMath.generatedPalette(seedHex:seed,style:style,variant:3))
        }
        XCTAssertTrue(AdvancedColourMath.libraryPalettes.allSatisfy{$0.isValid})
    }
    func testActualSavedPaletteAndRecentStateRoundTripAndBounds()throws{
        let empty=AdvancedColourState()
        XCTAssertTrue(empty.savedPalettes.isEmpty&&empty.recentColors.isEmpty)
        let state=try XCTUnwrap(empty.adding(name:"নিজস্ব রঙ",colors:["e29c3a","#657D5A"],id:"local-bengali"))
            .recording("#E29C3A").recording("#657D5A").recording("e29c3a")
        XCTAssertEqual(state.recentColors,["#E29C3A","#657D5A"]);XCTAssertEqual(state.activePaletteId,"local-bengali")
        XCTAssertTrue(state.isValid)
        let decoded=try JSONDecoder().decode(AdvancedColourState.self,from:JSONEncoder().encode(state))
        XCTAssertEqual(decoded,state)
        XCTAssertNil(state.adding(name:"duplicate colors",colors:["#123456","#123456"]))
        XCTAssertNil(state.adding(name:"bad",colors:["#123456","not color"]))
        let removed=try XCTUnwrap(decoded.removing("local-bengali"))
        XCTAssertTrue(removed.savedPalettes.isEmpty);XCTAssertNil(removed.activePaletteId)
        var recents=empty
        for i in 0...30{recents=recents.recording(try XCTUnwrap(AdvancedColourMath.fromRGB(red:i,green:50,blue:100)))}
        XCTAssertEqual(recents.recentColors.count,24);XCTAssertEqual(recents.recentColors.first,"#1E3264");XCTAssertTrue(recents.isValid)
    }
    func testActualPrintDimensionsRejectUnsupportedLargeCanvasWithoutResampling(){
        XCTAssertEqual(AdvancedPaperPresets.fromId("a4",dpi:300),AdvancedPaperDimensions(width:3508,height:2480))
        XCTAssertNil(AdvancedPaperPresets.fromId("a3",dpi:300))
        XCTAssertEqual(AdvancedPaperPresets.fromId("a3",dpi:150),AdvancedPaperDimensions(width:2480,height:1754))
        XCTAssertEqual(AdvancedPaperPresets.fromId("16:9",dpi:300),AdvancedPaperDimensions(width:1920,height:1080))
        XCTAssertNil(AdvancedPaperPresets.fromId("custom",dpi:300))
        XCTAssertNil(AdvancedPaperPresets.fromMillimetres(width:.infinity,height:210,dpi:300))
    }
    func testEightDistinctActualMaterialsAreRepeatableOpaqueAndBounded()throws{
        var tiles=[[UInt32]]()
        for surface in AdvancedPaperSurface.allCases{
            let a=try XCTUnwrap(AdvancedPaperTexture.tileArgb(surfaceId:surface.id,backgroundHex:"#D6C3A0",side:64))
            let b=try XCTUnwrap(AdvancedPaperTexture.tileArgb(surfaceId:surface.id,backgroundHex:"#D6C3A0",side:64))
            XCTAssertEqual(a,b);XCTAssertEqual(a.count,4096);XCTAssertTrue(a.allSatisfy{$0>>24==255});tiles.append(a)
        }
        XCTAssertTrue(tiles[0].allSatisfy{$0==0xFFD6C3A0});XCTAssertTrue(tiles.dropFirst().allSatisfy{Set($0).count>5})
        XCTAssertEqual(Set(tiles).count,8)
        XCTAssertNil(AdvancedPaperTexture.tileArgb(surfaceId:"fake",backgroundHex:"#D6C3A0"))
        XCTAssertNil(AdvancedPaperTexture.tileArgb(surfaceId:"linen",backgroundHex:"invalid"))
        XCTAssertNil(AdvancedPaperTexture.tileArgb(surfaceId:"linen",backgroundHex:"#D6C3A0",side:1024))
    }
}
