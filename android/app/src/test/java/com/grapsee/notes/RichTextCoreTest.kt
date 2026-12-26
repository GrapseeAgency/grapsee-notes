package com.grapsee.notes

import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RichTextCoreTest {
    @get:Rule val temp=TemporaryFolder()
    private fun book()=Notebook(temp.root.toPath().resolve("notes.json"))

    @Test fun eachCatalogCommandProducesRealStyleOrClearsIt(){
        assertTrue(richCommands.size>=200)
        assertEquals(richCommands.size,richCommands.map{it.id}.distinct().size)
        richCommands.forEach{command->
            val old="Literal ** text"
            val initial=if(command.key=="clear")listOf(RichRun(0,old.length,"bold","true"))else emptyList()
            val result=applyRichCommandCore(old,initial,emptyMap(),command.id,0,old.length)!!
            assertEquals(command.id,old,result.text)
            assertTrue(command.id,validRichRuns(result.text,result.runs))
            if(command.key=="clear")assertTrue(result.runs.isEmpty())
            else assertTrue(command.id,result.runs.any{it.key==command.key&&it.value==command.value})
        }
    }

    @Test fun slashCommitIsOneActualPlainTextChangeAndTypingStyle(){
        val phrase="Hello /bold"
        val result=applyRichCommandCore(phrase,emptyList(),emptyMap(),"bold",phrase.length,phrase.length,6,phrase.length)!!
        assertEquals("Hello ",result.text)
        assertEquals(6,result.selectionStart)
        assertEquals("true",result.pending["bold"])
        val insertion=replaceRichText(result.text,"Hello বাংলা",result.runs,result.pending)
        assertEquals("Hello বাংলা",insertion.text)
        assertEquals(listOf(RichRun(6,insertion.text.length,"bold","true")),insertion.runs)
        // Slash remains literal unless command is selected.
        assertNull(applyRichCommandCore(phrase,emptyList(),emptyMap(),"unknown",0,0,6,phrase.length))
    }

    @Test fun overlappingStylesAndEditsPreserveUnicodeBoundaries(){
        val text="A🌙 café"
        val bold=applyRichCommandCore(text,emptyList(),emptyMap(),"bold",1,3)!!
        assertEquals(listOf(RichRun(1,3,"bold","true")),bold.runs)
        val mixed=applyRichCommandCore(text,bold.runs,emptyMap(),"italic",1,text.length)!!
        assertTrue(validRichRuns(text,mixed.runs))
        val changed=replaceRichText(text,"X"+text,mixed.runs)
        assertTrue(validRichRuns(changed.text,changed.runs))
        assertTrue(changed.runs.contains(RichRun(2,4,"bold","true")))
        val off=applyRichCommandCore(changed.text,changed.runs,emptyMap(),"clear-formatting",2,4)!!
        assertFalse(off.runs.any{it.key=="bold"})
        assertTrue(off.runs.any{it.key=="italic"&&it.end>4})
    }

    @Test fun styleBoundariesFollowNativeGraphemesIncludingFlagsAndBengaliConjuncts(){
        val clusters=listOf("e\u0301","ক্ষ","কি","👩‍💻","🇧🇩","👍🏽")
        clusters.forEach{cluster->
            val text="A"+cluster+"B"
            val start=1;val end=1+cluster.length
            for(i in start+1 until end){
                assertFalse("partial "+cluster+" at "+i,validRichRuns(text,listOf(RichRun(start,i,"bold","true"))))
                assertEquals(end to end,richSelectionBounds(text,i,i))
                val selection=applyRichCommandCore(text,emptyList(),emptyMap(),"bold",start,i)!!
                assertEquals(text,selection.text)
                assertEquals(listOf(RichRun(start,end,"bold","true")),selection.runs)
                assertEquals(start,selection.selectionStart);assertEquals(end,selection.selectionEnd)
                val caret=applyRichCommandCore(text,emptyList(),emptyMap(),"italic",i,i)!!
                assertTrue(caret.runs.isEmpty());assertEquals("true",caret.pending["italic"])
            }
        }
        assertFalse(validRichRuns("abc",listOf(RichRun(0,3,"size","012"))))
        assertFalse(validRichRuns("abc",listOf(RichRun(0,3,"heading","01"))))
        assertFalse(validRichRuns("abc",listOf(RichRun(0,3,"heading","+1"))))
    }

    @Test fun typingCombiningAccentAndJoinerPreservesWholeClusterStyle(){
        val old="Xa"
        val changed=replaceRichText(old,"Xa\u0301",listOf(RichRun(1,2,"bold","true")))
        assertEquals("Xa\u0301",changed.text)
        assertEquals(listOf(RichRun(1,3,"bold","true")),changed.runs)
        assertTrue(validRichRuns(changed.text,changed.runs))
        val emoji="X👩"
        val joined=replaceRichText(emoji,"X👩‍💻",listOf(RichRun(1,emoji.length,"italic","true")))
        assertEquals("X👩‍💻",joined.text)
        assertEquals(listOf(RichRun(1,joined.text.length,"italic","true")),joined.runs)
        assertTrue(validRichRuns(joined.text,joined.runs))
        val legacy=importLegacyRich("X**e**\u0301")
        assertEquals("Xe\u0301",legacy.text)
        assertEquals(listOf(RichRun(1,3,"bold","true")),legacy.runs)
    }

    @Test fun plainRichAndLegacyProjectionAreDistinctAndDurablyRoundTrip(){
        val n=book()
        val legacy=n.saveSnapshot(n.snapshot(),null,"Legacy","## Heading\n**bold**")
        val original=legacy.notes.single()
        val draft=richEditorDraft(Draft(original,original.title,original.body))
        assertFalse(draft.changed)
        assertEquals("Heading\nbold",draft.body)
        assertEquals("## Heading\n**bold**",n.snapshot().notes.single().body)
        assertTrue(draft.runs.any{it.key=="heading"})
        assertTrue(draft.runs.any{it.key=="bold"})
        val altered=draft.copy(title="Changed")
        val saved=n.commitDraft(legacy,altered)
        assertTrue(saved.notes.single().rich)
        assertEquals(altered.runs,n.snapshot().notes.single().runs)
        assertEquals(original.body,n.snapshot().notes.single().legacyTextSource)
        val literal=Draft(null,"Literal","**not bold**")
        val two=n.commitDraft(saved,literal)
        val actual=two.notes.first{it.id==literal.draftId}
        assertTrue(actual.rich);assertEquals("**not bold**",actual.body);assertTrue(actual.runs.isEmpty())
        assertNull(actual.legacyTextSource)
        assertThrows(IllegalArgumentException::class.java){n.toggleChecklist(two,actual.id,0)}
        val reopened=richEditorDraft(Draft(actual,actual.title,actual.body))
        assertEquals(actual.body,reopened.body);assertFalse(reopened.changed)
    }

    @Test fun ambiguousLegacySourceSurvivesCheckpointMetadataAndLaterEdit(){
        val n=book()
        val raw="## Literal?\n**possibly literal**\n- [ ] task"
        val old=n.saveSnapshot(n.snapshot(),null,"Old",raw)
        val original=old.notes.single()
        val d=richEditorDraft(Draft(original,original.title,original.body))
        val checkpoint=DraftFileStore(temp.root.toPath().resolve("draft.json"))
        checkpoint.write(d.copy(title="Migrated"))
        assertEquals(raw,checkpoint.load()!!.original!!.body)
        val migrated=n.commitDraft(old,checkpoint.load()!!)
        val first=migrated.notes.single()
        assertTrue(first.rich);assertTrue(first.checklist)
        assertEquals(raw,first.legacyTextSource)
        val meta=n.updateNoteMetadata(migrated,first.id,favorite=true)
        val reopened=meta.notes.single()
        assertEquals(raw,reopened.legacyTextSource)
        val second=richEditorDraft(Draft(reopened,reopened.title,reopened.body)).copy(title="Second save")
        checkpoint.write(second)
        assertEquals(raw,checkpoint.load()!!.original!!.legacyTextSource)
        val saved=n.commitDraft(meta,checkpoint.load()!!)
        assertEquals(raw,n.snapshot().notes.single().legacyTextSource)
        assertEquals("Second save",saved.notes.single().title)
    }

    @Test fun literalChecklistProseSearchAndShareNeverLeakInternalEscape(){
        val n=book()
        val literal="- [ ] literal"
        val encoded=changeRichChecklistIntro("- [ ] Actual",emptyList(),literal,emptyMap())
        val draft=Draft(null,"Tasks",encoded.text,checklist=true,runs=encoded.runs)
        val saved=n.commitDraft(n.snapshot(),draft)
        val note=saved.notes.single()
        assertEquals(literal+"\nActual",visibleNoteBody(note))
        assertEquals(literal+"\n☐ Actual",visibleNoteBody(note,includeTaskState=true))
        assertEquals(listOf(note),searchNotebook(saved,literal).notes)
        assertEquals(listOf(note),searchNotes(saved.notes,literal))
        assertTrue(searchNotebook(saved,"\\- [ ] literal").notes.isEmpty())
        assertNull(note.legacyTextSource)
        assertThrows(IllegalArgumentException::class.java){n.toggleChecklist(saved,note.id,0)}
        assertEquals(saved,n.snapshot())
        val toggled=n.toggleChecklist(saved,note.id,1)
        assertEquals(literal+"\n☑ Actual",visibleNoteBody(toggled.notes.single(),includeTaskState=true))
        val ordinary=Draft(null,"Text","- [ ] literal task-like prose")
        val ordinarySaved=n.commitDraft(toggled,ordinary)
        assertThrows(IllegalArgumentException::class.java){n.toggleChecklist(ordinarySaved,ordinary.draftId,0)}
        assertEquals(ordinarySaved,n.snapshot())
    }

    @Test fun legacyNotebookVersionsReadWithoutRewriteAndNewWritesFailClosedOnDowngrade(){
        val path=temp.root.toPath().resolve("notes.json")
        val n=book()
        val id="7d55b946-8e77-4ae1-b2c0-7b355b287a29"
        val plain=JSONObject().put("id",id).put("title","Legacy").put("body","**literal**").put("updatedAt",12)
        val folders=org.json.JSONArray().put(JSONObject().put("id","personal").put("name","Personal").put("art",0))
        val rows=org.json.JSONArray().put(plain)
        for(version in 1..3){
            val root=JSONObject().put("version",version).put("notes",rows)
            if(version>=2)root.put("folders",folders)
            if(version==3){
                plain.put("pinned",false).put("favorite",false).put("archived",false)
                    .put("tags",org.json.JSONArray()).put("attachments",org.json.JSONArray())
                folders.getJSONObject(0).put("color",0).put("icon",0).put("description","").put("cover",-1)
                root.put("tags",org.json.JSONArray()).put("collections",org.json.JSONArray()).put("recentSearches",org.json.JSONArray())
            }
            val bytes=root.toString().toByteArray()
            Files.write(path,bytes)
            assertEquals("**literal**",n.snapshot().notes.single().body)
            assertFalse(n.snapshot().notes.single().rich)
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        val original=n.snapshot()
        val old=original.notes.single()
        val migrated=n.commitDraft(original,richEditorDraft(Draft(old,old.title,old.body)).copy(title="New"))
        val file=JSONObject(String(Files.readAllBytes(path)))
        assertEquals(4,file.getInt("version"))
        assertTrue(migrated.notes.single().rich)
        assertEquals(migrated,n.snapshot())
        for(badVersion in listOf(3,5)){
            val bytes=file.put("version",badVersion).toString().toByteArray()
            Files.write(path,bytes)
            assertThrows(InvalidNotebook::class.java){n.snapshot()}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        file.put("version",4).getJSONArray("notes").getJSONObject(0).remove("runs")
        val incomplete=file.toString().toByteArray()
        Files.write(path,incomplete)
        assertThrows(InvalidNotebook::class.java){n.snapshot()}
        assertArrayEquals(incomplete,Files.readAllBytes(path))
    }

    @Test fun oldDraftCheckpointReadsUnchangedAndNewDraftVersionProtectsStyles(){
        val path=temp.root.toPath().resolve("draft.json")
        val store=DraftFileStore(path)
        val styled=Draft(null,"Draft","Text",runs=listOf(RichRun(0,4,"bold","true")))
        store.write(styled)
        val file=JSONObject(String(Files.readAllBytes(path)))
        assertEquals(2,file.getInt("version"))
        assertEquals(styled,store.load())
        for(badVersion in listOf(1,3)){
            val bytes=file.put("version",badVersion).toString().toByteArray()
            Files.write(path,bytes)
            assertThrows(IllegalArgumentException::class.java){store.load()}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        file.put("version",1)
        listOf("richVersion","runs","initialRichBody","initialRuns").forEach{file.remove(it)}
        val bytes=file.put("body","**legacy draft**").toString().toByteArray()
        Files.write(path,bytes)
        val legacy=store.load()!!
        assertFalse(legacy.rich)
        assertEquals("**legacy draft**",legacy.body)
        assertArrayEquals(bytes,Files.readAllBytes(path))
        store.write(richEditorDraft(legacy))
        assertEquals(2,JSONObject(String(Files.readAllBytes(path))).getInt("version"))
        assertEquals("legacy draft",store.load()!!.body)
        val incomplete=JSONObject(String(Files.readAllBytes(path))).apply{remove("runs")}.toString().toByteArray()
        Files.write(path,incomplete)
        assertThrows(IllegalArgumentException::class.java){store.load()}
        assertArrayEquals(incomplete,Files.readAllBytes(path))
    }

    @Test fun checkpointRichStylesRecoverAndCommitExactlyOnce(){
        val n=book()
        val initial=n.snapshot()
        val style=RichRun(0,4,"color","#BFDBFE")
        val draft=Draft(null,"New","Text",runs=listOf(style))
        val store=DraftFileStore(temp.root.toPath().resolve("draft.json"))
        store.write(draft);assertEquals(draft,store.load())
        assertTrue(n.snapshot().notes.isEmpty())
        val saved=n.commitDraft(initial,store.load()!!)
        assertEquals(listOf(style),saved.notes.single().runs)
        assertEquals(saved,n.commitDraft(initial,store.load()!!))
        assertEquals(1,n.snapshot().notes.size)
    }

    @Test fun checklistReorderMovesRunsAndPreservesProse(){
        val body="Intro\n- [ ] One\nMiddle\n- [x] Two\n- [ ] Three"
        val one=body.indexOf("One");val two=body.indexOf("Two")
        val runs=listOf(RichRun(one,one+3,"bold","true"),RichRun(two,two+3,"italic","true"))
        val moved=moveRichChecklistTo(body,runs,1,4)
        assertEquals("Intro\n- [x] Two\nMiddle\n- [ ] Three\n- [ ] One",moved.text)
        assertTrue(moved.runs.contains(RichRun(moved.text.indexOf("One"),moved.text.indexOf("One")+3,"bold","true")))
        assertTrue(moved.runs.contains(RichRun(moved.text.indexOf("Two"),moved.text.indexOf("Two")+3,"italic","true")))
        assertTrue(validRichRuns(moved.text,moved.runs))
        val changed=changeRichChecklistIntro(moved.text,moved.runs,"New intro",emptyMap())
        assertTrue(changed.runs.contains(RichRun(changed.text.indexOf("One"),changed.text.indexOf("One")+3,"bold","true")))
    }

    @Test fun literalChecklistIntroDoesNotAccidentallyBecomeARealTask(){
        val literal="- [ ] prose"
        val initial="- [ ] Real"
        val changed=changeRichChecklistIntro(initial,emptyList(),literal,emptyMap())
        assertEquals(literal,draftChecklistIntro(changed.text))
        assertEquals(listOf("Real"),draftChecklistLines(changed.text).map{it.second.text})
        assertEquals(1,checklistProseOffset(changed.text.substringBefore('\n')))
    }

    @Test fun invalidRunsRejectedWithoutReplacingNotebook(){
        val n=book()
        val initial=n.snapshot()
        val bad=Draft(null,"Bad","🌙",runs=listOf(RichRun(0,1,"bold","true")))
        assertThrows(IllegalArgumentException::class.java){n.commitDraft(initial,bad)}
        assertEquals(initial,n.snapshot())
        assertFalse(validRichRuns("abc",listOf(RichRun(0,3,"color","#bad"))))
    }
}
