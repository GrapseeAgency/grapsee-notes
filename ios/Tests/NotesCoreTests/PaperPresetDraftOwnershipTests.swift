import XCTest
@testable import NotesCore

final class PaperPresetDraftOwnershipTests:XCTestCase{
    private func savedBrushes()throws->(DrawingEngine,AdvancedBrushProfile,AdvancedBrushProfile){
        var e=DrawingEngine()
        XCTAssertTrue(e.selectAdvancedBrush("advanced.studio-pencil"))
        XCTAssertTrue(e.saveAdvancedBrush("Exact first saved",asNew:true,includeColor:true))
        let first=e.advancedBrushState.savedSelectedProfile
        XCTAssertTrue(e.selectAdvancedBrush("advanced.ink-brush"))
        XCTAssertTrue(e.saveAdvancedBrush("Exact second saved",asNew:true,includeColor:false))
        return(e,first,e.advancedBrushState.savedSelectedProfile)
    }
    func testPendingDraftAndDiscardNeverMutateRealEngineOrSavedProfiles()throws{
        var (e,first,second)=try savedBrushes()
        let before=e.document,profiles=e.advancedBrushState.allProfiles
        var draft=PaperBrushPresetDraft(saved:first,profiles:profiles)
        let oldOwner=draft.incarnation
        XCTAssertFalse(draft.dirty)
        XCTAssertTrue(draft.edit(owner:oldOwner,profiles:profiles){$0.settings.size=71;$0.settings.opacity=0.43})
        XCTAssertTrue(draft.dirty);XCTAssertEqual(e.document,before)
        XCTAssertEqual(e.advancedBrushState.allProfiles,profiles)
        var discarded=try XCTUnwrap(draft.discarding(profiles:profiles))
        XCTAssertFalse(discarded.dirty);XCTAssertEqual(discarded.values.settings,first.settings)
        XCTAssertNotEqual(discarded.incarnation,oldOwner)
        XCTAssertFalse(discarded.edit(owner:oldOwner,profiles:profiles){$0.settings.size=25})
        XCTAssertFalse(discarded.apply(owner:oldOwner,to:&e));XCTAssertEqual(e.document,before)
        let fresh=discarded.reowning();XCTAssertNotEqual(fresh.incarnation,discarded.incarnation)
        XCTAssertEqual(fresh.values,discarded.values)
        let next=PaperBrushPresetDraft(saved:second,profiles:profiles)
        XCTAssertNotEqual(next.incarnation,discarded.incarnation)
        XCTAssertFalse(next.apply(owner:oldOwner,to:&e));XCTAssertEqual(e.document,before)
    }
    func testExplicitUseAppliesRealSourceAndKeepsSavedRecordAndExactColor()throws{
        var (e,first,second)=try savedBrushes()
        XCTAssertTrue(e.setAdvancedForeground("#112233"))
        let before=e.document,profiles=e.advancedBrushState.allProfiles
        var draft=PaperBrushPresetDraft(saved:first,profiles:profiles)
        let owner=draft.incarnation
        XCTAssertTrue(draft.edit(owner:owner,profiles:profiles){$0.source=second;$0.settings=second.settings;$0.settings.size=79;$0.settings.opacity=0.42;$0.includeColour=false})
        XCTAssertTrue(draft.dirty);XCTAssertEqual(e.document,before)
        XCTAssertTrue(draft.apply(owner:owner,to:&e))
        XCTAssertEqual(e.brush.toolId,second.baseToolId);XCTAssertEqual(e.brush.size,79);XCTAssertEqual(e.brush.opacity,0.42,accuracy:1e-9);XCTAssertEqual(e.brush.color,"#112233")
        XCTAssertEqual(e.advancedBrushState.allProfiles,profiles)
        var accepted=try XCTUnwrap(draft.accepting(owner:owner,profiles:e.advancedBrushState.allProfiles))
        XCTAssertFalse(accepted.dirty);XCTAssertNotEqual(accepted.incarnation,owner)
        XCTAssertFalse(accepted.edit(owner:owner,profiles:profiles){$0.settings.size=5})
        let current=e.document
        XCTAssertFalse(accepted.apply(owner:owner,to:&e));XCTAssertEqual(e.document,current)
        XCTAssertEqual(accepted.values,draft.values)
        XCTAssertTrue(e.saveAdvancedBrush("Actual new copy",asNew:true,includeColor:false))
        XCTAssertEqual(e.advancedBrushState.savedSelectedProfile.settings,accepted.values.settings)
        XCTAssertEqual(e.advancedBrushState.allProfiles.first{$0.id==first.id},first)
        XCTAssertEqual(e.advancedBrushState.allProfiles.first{$0.id==second.id},second)
        XCTAssertEqual(try DrawingDocumentCodec.decode(DrawingDocumentCodec.encode(e.document)),e.document)
    }
    func testActualSameIdSourceOrSavedVersionChangeRejectsOldOwnerWithoutMutation()throws{
        var (e,first,second)=try savedBrushes()
        var draft=PaperBrushPresetDraft(saved:first,profiles:e.advancedBrushState.allProfiles)
        let owner=draft.incarnation
        XCTAssertTrue(draft.edit(owner:owner,profiles:e.advancedBrushState.allProfiles){$0.source=second;$0.settings=second.settings})
        XCTAssertTrue(e.selectAdvancedBrush(second.id))
        var updated=second.settings;updated.size=88
        XCTAssertTrue(e.updateAdvancedBrushSettings(updated));XCTAssertTrue(e.saveAdvancedBrush(second.name,asNew:false))
        var current=e.document
        XCTAssertFalse(draft.matchesSource(e.advancedBrushState.allProfiles));XCTAssertFalse(draft.apply(owner:owner,to:&e));XCTAssertEqual(e.document,current)
        XCTAssertFalse(draft.edit(owner:owner,profiles:e.advancedBrushState.allProfiles){$0.settings.size=23})
        XCTAssertTrue(e.selectAdvancedBrush(first.id));updated=first.settings;updated.size=93
        XCTAssertTrue(e.updateAdvancedBrushSettings(updated));XCTAssertTrue(e.saveAdvancedBrush(first.name,asNew:false))
        current=e.document
        XCTAssertFalse(draft.matchesSaved(e.advancedBrushState.allProfiles));XCTAssertFalse(draft.apply(owner:owner,to:&e));XCTAssertEqual(e.document,current)
        let fresh=try XCTUnwrap(draft.discarding(profiles:e.advancedBrushState.allProfiles))
        XCTAssertFalse(fresh.dirty);XCTAssertEqual(fresh.saved.settings.size,93);XCTAssertNotEqual(fresh.incarnation,owner)
    }
}
