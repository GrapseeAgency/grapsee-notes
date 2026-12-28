import XCTest
@testable import NotesCore

final class AdvancedStudioPresetLibraryTests:XCTestCase{
    private func source()throws->(DrawingEngine,String){
        var source=DrawingEngine(document:DrawingDocument(width:1024,height:640))
        XCTAssertTrue(source.selectAdvancedBrush("advanced.studio-pencil"))
        var b=source.advancedBrushState.selectedProfile.settings;b.size=31
        XCTAssertTrue(source.updateAdvancedBrushSettings(b));XCTAssertTrue(source.saveAdvancedBrush("বসন্তের কালি"))
        let id=source.advancedBrushState.selectedId
        XCTAssertTrue(source.createAdvancedBrushCollection("Ink shelf",brushIds:[id,"advanced.studio-pencil"]))
        XCTAssertTrue(source.toggleAdvancedToolPresetFavorite(id));XCTAssertTrue(source.setAdvancedToolPresetTags(id,tags:["বাংলা","Ink"]));XCTAssertTrue(source.setAdvancedToolPresetShortcut(id,key:"k"))
        XCTAssertTrue(source.saveAdvancedToolSet("Geometry",toolIds:["shape.rectangle","shape.ellipse"]))
        b=source.advancedBrushState.selectedProfile.settings;b.size=50;XCTAssertTrue(source.updateAdvancedBrushSettings(b))
        return(source,id)
    }
    func testActualNamedDefinitionsTransferAcrossDrawingsWithStableLinksAndNoArtworkHistoryMutation()throws{
        let (source,id)=try source(),library=source.captureAdvancedStudioPresetLibrary()
        XCTAssertNil(library.brushes.draftSettings);XCTAssertTrue(library.brushes.recent.isEmpty)
        XCTAssertEqual(library.brushes.custom.first?.settings.size,31)
        let recovered=try AdvancedStudioPresetLibrary.decode(library.encoded());XCTAssertEqual(library,recovered)
        var target=DrawingEngine(document:DrawingDocument(width:2560,height:1600));XCTAssertTrue(target.selectAdvancedBrush("advanced.studio-pencil"))
        let current=target.advancedBrushState,beforeArtwork=target.document.frames;XCTAssertFalse(target.canUndo)
        XCTAssertTrue(target.installAdvancedStudioPresetLibrary(recovered));XCTAssertEqual(beforeArtwork,target.document.frames);XCTAssertFalse(target.canUndo)
        XCTAssertEqual(current.selectedId,target.advancedBrushState.selectedId);XCTAssertEqual(current.draftSettings,target.advancedBrushState.draftSettings)
        XCTAssertEqual(id,target.advancedBrushState.custom.first?.id);XCTAssertEqual(["বাংলা","Ink"],target.advancedToolPresetTags(id))
        XCTAssertTrue(target.isAdvancedToolPresetFavorite(id));XCTAssertEqual(id,target.advancedToolPresetState.shortcuts?["k"])
        XCTAssertTrue(target.advancedBrushState.collections.first?.brushIds.contains(id)==true)
        XCTAssertTrue(target.applyAdvancedShortcut("k"));XCTAssertEqual(target.advancedBrushState.selectedProfile.settings.size,31)
        XCTAssertTrue(target.installAdvancedStudioPresetLibrary(recovered));XCTAssertEqual(target.advancedBrushState.custom.count,1)
    }
    func testConflictingSavedRecordOrShortcutLeavesBothLibrariesAndDestinationUnchanged()throws{
        let (source,id)=try source(),library=source.captureAdvancedStudioPresetLibrary()
        var brushes=library.brushes;brushes.custom[0].name="Different"
        let conflicting=AdvancedStudioPresetLibrary(brushes:brushes,tools:library.tools)
        XCTAssertThrowsError(try library.merging(conflicting))
        var target=DrawingEngine();XCTAssertTrue(target.setAdvancedToolPresetShortcut("advanced.studio-pencil",key:"k"));let before=target.document
        XCTAssertFalse(target.installAdvancedStudioPresetLibrary(library));XCTAssertEqual(before,target.document)
        XCTAssertTrue(target.setAdvancedToolPresetShortcut("advanced.studio-pencil",key:nil));XCTAssertTrue(target.installAdvancedStudioPresetLibrary(library))
        XCTAssertEqual(id,target.advancedBrushState.custom.first?.id)
        let installed=target.document;XCTAssertFalse(target.installAdvancedStudioPresetLibrary(conflicting));XCTAssertEqual(installed,target.document)
    }
    func testMalformedNestedValuesMissingTargetAndOversizedPackRejected()throws{
        let (source,id)=try source(),library=source.captureAdvancedStudioPresetLibrary()
        var root=try XCTUnwrap(JSONSerialization.jsonObject(with:library.encoded()) as? [String:Any])
        var b=try XCTUnwrap(root["brushes"] as? [String:Any]),custom=try XCTUnwrap(b["custom"] as? [[String:Any]]),settings=try XCTUnwrap(custom[0]["settings"] as? [String:Any])
        settings["size"]="31";custom[0]["settings"]=settings;b["custom"]=custom;root["brushes"]=b
        XCTAssertThrowsError(try AdvancedStudioPresetLibrary.decode(JSONSerialization.data(withJSONObject:root)))
        var brushes=library.brushes;brushes.custom=[];brushes.favorites=[];brushes.collections=[]
        let missing=AdvancedStudioPresetLibrary(brushes:brushes,tools:library.tools)
        XCTAssertFalse(missing.isValid);XCTAssertThrowsError(try missing.encoded())
        XCTAssertThrowsError(try AdvancedStudioPresetLibrary.decode(Data(repeating:0,count:AdvancedStudioPresetLibrary.maxBytes+1)))
        var tools=library.tools;tools.tags=[id:["same","SAME"]];XCTAssertFalse(AdvancedStudioPresetLibrary(brushes:library.brushes,tools:tools).isValid)
    }
    func testPreparedLibraryRejectsStaleSourceAndCommitsWithoutOrphaningArtworkUndo()throws{
        let (source,id)=try source(),library=source.captureAdvancedStudioPresetLibrary()
        var target=DrawingEngine();let stale=try AdvancedStudioPresetInstall.prepare(document:target.document,library:library)
        XCTAssertTrue(target.addLayer("Artist change"));let art=target.document
        XCTAssertFalse(target.applyAdvancedStudioPresetInstall(stale));XCTAssertEqual(art,target.document)
        let current=try AdvancedStudioPresetInstall.prepare(document:target.document,library:library);XCTAssertTrue(target.applyAdvancedStudioPresetInstall(current))
        XCTAssertEqual(id,target.advancedBrushState.custom.first?.id);XCTAssertFalse(target.applyAdvancedStudioPresetInstall(current))
        XCTAssertTrue(target.undo());XCTAssertEqual(target.document.activeFrame.layers.count,1);XCTAssertEqual(id,target.advancedBrushState.custom.first?.id)
    }
}
