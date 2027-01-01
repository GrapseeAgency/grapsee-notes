package com.grapsee.notes
import java.io.File
import java.nio.file.Files
import java.time.YearMonth
import org.json.JSONObject
import org.junit.Rule
import org.junit.Test
import org.junit.Assert.*
import org.junit.rules.TemporaryFolder

class PaperStructuredTemplatePersistenceTest {
    @get:Rule val tmp=TemporaryFolder()
    private val recipes by lazy {
        val old=parseNotePersonalizationCatalog(File("src/main/assets/note-personalization.json").readText())
        loadPaperTemplateRecipes(File("src/main/assets/template-definitions-v1.json").readBytes(),old.templates+paperAdditionalTemplates)
    }
    @Test fun all25ApplyExactFrozenStructureAndRoundTripInProductionNotebookAndCheckpoint(){
        val file=tmp.root.toPath().resolve("notes.json");val store=Notebook(file)
        for((id,r) in recipes){
            val frozen=r.prepare(YearMonth.of(2028,2))!!
            val d=frozen.apply(Draft(null,"",""),false)!!
            assertEquals(id,d.templatePresentation!!.templateId)
            assertEquals(frozen.presentation,d.templatePresentation)
            val json=DraftCheckpointCodec.encodeDraftObject(d)
            assertEquals(10,json.getInt("version")); assertEquals(d,DraftCheckpointCodec.decodeDraftObject(json).first)
            val saved=store.commitDraft(store.snapshot(),d)
            assertTrue(saved.notes.any{it.committedDraftId==d.draftId&&it.templatePresentation==d.templatePresentation&&it.body==d.body&&it.runs==d.runs})
        }
        assertEquals(25,Notebook(file).snapshot().notes.size)
        assertEquals(12,JSONObject(file.toFile().readText()).getInt("version"))
    }
    @Test fun ratingsAreRealAndRestoredWithRevisionAndNoSilentSchemaDowngrade(){
        val file=tmp.root.toPath().resolve("notes.json");val store=Notebook(file)
        val d=recipes.getValue("paper-reading-log").prepare(YearMonth.of(2027,1))!!.apply(Draft(null,"",""),false)!!
        val shape=d.templatePresentation!!;assertTrue(shape.ratings.isEmpty())
        val row=shape.groups.first().id
        val s1=store.commitDraft(store.snapshot(),d)
        val orig=s1.notes.single()
        val s2=store.commitDraft(s1,Draft(orig,orig.title,orig.body,templatePresentation=shape.copy(ratings=mapOf(row to 4))))
        assertEquals(4,s2.notes.single().templatePresentation!!.ratings[row]);assertEquals(shape,s2.revisions.single().note.templatePresentation)
        val restored=store.restoreRevision(s2,orig.id,s2.revisions.single().id)
        assertEquals(shape,restored.notes.single().templatePresentation)
        val old=DraftCheckpointCodec.encodeDraftObject(d).put("version",9)
        assertTrue(runCatching{DraftCheckpointCodec.decodeDraftObject(old)}.isFailure)
        file.toFile().writeText(JSONObject(file.toFile().readText()).put("version",11).toString())
        assertTrue(runCatching{Notebook(file).snapshot()}.isFailure)
    }
    @Test fun conditionalVersionAndCoverChoicesAreKept(){
        val blank=Draft(null,"","")
        val weekly=recipes.getValue("paper-weekly-planner").prepare(YearMonth.of(2028,2))!!
        assertEquals(5,weekly.apply(blank,false)!!.paperCoverIndex)
        assertNull(weekly.apply(blank.copy(hideCover=true),false)!!.paperCoverIndex)
        assertEquals(3,weekly.apply(blank.copy(paperCoverIndex=3),false)!!.paperCoverIndex)
        assertNull(weekly.apply(blank.copy(body="Don't erase"),false))
        assertEquals(4,DraftCheckpointCodec.encodeDraftObject(blank).getInt("version"))
    }
}
