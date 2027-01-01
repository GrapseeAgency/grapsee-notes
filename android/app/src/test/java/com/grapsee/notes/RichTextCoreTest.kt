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
        assertEquals(268,richCommands.size)
        assertEquals(richCommands.size,richCommands.map{it.id}.distinct().size)
        richCommands.forEach{command->
            val old="Literal ** text"
            val initial=when(command.id){
                "clear-formatting"->listOf(RichRun(0,old.length,"bold","true"))
                "indent-reset"->listOf(RichRun(0,old.length,"indent","3"))
                else->emptyList()
            }
            val result=applyRichCommandCore(old,initial,emptyMap(),command.id,0,old.length)!!
            assertEquals(command.id,old,result.text)
            assertTrue(command.id,validRichRuns(result.text,result.runs))
            if(command.key=="clear"||command.id=="indent-reset")assertTrue(result.runs.isEmpty())
            else assertTrue(command.id,result.runs.any{it.key==command.key&&it.value==command.value})
        }
    }

    @Test fun slashCommitIsOneActualPlainTextChangeAndTypingStyle(){
        val phrase="Hello /bold"
        val result=applyRichCommandCore(phrase,emptyList(),emptyMap(),"bold",phrase.length,phrase.length,6,phrase.length,"/bold")!!
        assertEquals("Hello ",result.text)
        assertEquals(6,result.selectionStart)
        assertEquals("true",result.pending["bold"])
        val insertion=replaceRichText(result.text,"Hello বাংলা",result.runs,result.pending)
        assertEquals("Hello বাংলা",insertion.text)
        assertEquals(listOf(RichRun(6,insertion.text.length,"bold","true")),insertion.runs)
        // Slash remains literal unless command is selected.
        assertNull(applyRichCommandCore(phrase,emptyList(),emptyMap(),"unknown",0,0,6,phrase.length,"/bold"))
    }

    @Test fun exactNativeReplacementDisambiguatesRepeatedCharacters(){
        val old="aaaa";val styled=listOf(RichRun(2,4,"bold","true"))
        val insert=replaceRichText(old,"aaaaa",styled,editStart=1,editEnd=1)
        assertEquals(listOf(RichRun(3,5,"bold","true")),insert.runs)
        val remove=replaceRichText(old,"aaa",styled,editStart=0,editEnd=1)
        assertEquals(listOf(RichRun(1,3,"bold","true")),remove.runs)
        val replace=replaceRichText("aabb","aacc",listOf(RichRun(2,4,"italic","true")),editStart=2,editEnd=4)
        assertEquals(listOf(RichRun(2,4,"italic","true")),replace.runs)
        val unproven=replaceRichText("abcd","abXcd",listOf(RichRun(2,4,"italic","true")),editStart=0,editEnd=0)
        assertEquals(listOf(RichRun(3,5,"italic","true")),unproven.runs)
    }

    @Test fun slashCommandsCannotConsumeMissingOrStaleTokens(){
        val text="A /italic rest"
        val a=2;val b=9
        assertNull(applyRichCommandCore(text,emptyList(),emptyMap(),"bold",b,b,a,b,"/bold"))
        assertNull(applyRichCommandCore(text,emptyList(),emptyMap(),"bold",b,b,a,b))
        assertNull(consumeRichSlashCore(text,emptyList(),a,b,"/bold"))
        assertNull(consumeRichSlashCore(text,emptyList(),a,b+1,"/italic"))
        val consumed=consumeRichSlashCore(text,emptyList(),a,b,"/italic")!!
        assertEquals("A  rest",consumed.text)
        assertEquals(a,consumed.selectionStart)
        val formatted=applyRichCommandCore(text,emptyList(),emptyMap(),"italic",b,b,a,b,"/italic")!!
        assertEquals(consumed.text,formatted.text)
        assertEquals("true",formatted.pending["italic"])
    }

    @Test fun paragraphStyleCommandsKeepDistinctKeysAndClearOnlySelectedBlock(){
        val body="First\nSecond"
        val list=applyRichCommandCore(body,emptyList(),emptyMap(),"numbered",0,5)!!
        val quote=applyRichCommandCore(body,list.runs,emptyMap(),"quote",2,2)!!
        assertTrue(quote.runs.contains(RichRun(0,6,"list","numbered")))
        assertTrue(quote.runs.contains(RichRun(0,6,"quote","true")))
        val second=applyRichCommandCore(body,quote.runs,emptyMap(),"align-center",6,12)!!
        val clear=applyRichCommandCore(body,second.runs,emptyMap(),"clear-formatting",1,4)!!
        assertEquals(listOf(RichRun(6,12,"align","center")),clear.runs)
    }

    @Test fun parameterizedLinksAreSafeActualPayloadsAndPersistWithoutMarkup(){
        val url="https://example.org/path?q=notes#reading"
        assertTrue(validRichLink(url));assertTrue(validRichLink("HTTP://example.org:8080"))
        val rejected=listOf("javascript:alert(1)","file:///tmp/a","https://","https://user:pass@example.org",
            "https://example.org:65536","https://example.org/a b","https://example.org/\n","https://example.org/"+ "x".repeat(2048))
        rejected.forEach{assertFalse(it.take(100),validRichLink(it))}
        val before="Selected text"
        val linked=applyRichLinkCore(before,emptyList(),emptyMap(),url,0,8)!!
        assertEquals(before,linked.text)
        assertEquals(listOf(RichRun(0,8,"link",url)),linked.runs)
        assertNull(applyRichLinkCore(before,emptyList(),emptyMap(),"javascript:alert(1)",0,8))
        val n=book()
        val saved=n.commitDraft(n.snapshot(),Draft(null,"Link",linked.text,runs=linked.runs))
        val reopened=n.snapshot().notes.single()
        assertEquals(linked.runs,reopened.runs)
        assertEquals(before,visibleNoteBody(reopened))
        val removed=applyRichLinkCore(reopened.body,reopened.runs,emptyMap(),null,4,4)!!
        assertEquals(before,removed.text);assertTrue(removed.runs.isEmpty())
        val clear=applyRichCommandCore(before,saved.notes.single().runs,emptyMap(),"clear-formatting",0,before.length)!!
        assertTrue(clear.runs.isEmpty())
    }

    @Test fun linkedTargetsAreSearchableAndDeliberateSharingPreservesOnlyHiddenTargets(){
        val n=book()
        val first="https://example.org"
        val second="https://second.example/path"
        val body="Open and More "+second
        val runs=listOf(RichRun(0,4,"link",first),RichRun(9,13,"link",first),
            RichRun(body.indexOf(second),body.length,"link",second))
        val saved=n.commitDraft(n.snapshot(),Draft(null,"Links",body,runs=runs))
        val note=saved.notes.single()
        assertEquals(body,visibleNoteBody(note))
        assertEquals(body+"\n\nLinks:\n"+first,plainShareNoteBody(note))
        assertEquals(body+"\n"+first+"\n"+second,searchableNoteText(note))
        assertEquals(listOf(note),searchNotebook(saved,"example.org").notes)
        assertEquals(listOf(note),searchNotes(saved.notes,"example.org"))
    }

    @Test fun slashLinkInsertsVisibleURLAtomicallyAndDoesNotExtendNextTyping(){
        val url="https://example.org"
        val body="See /link"
        assertNull(applyRichLinkCore(body,emptyList(),emptyMap(),url,body.length,body.length,4,body.length,"/other"))
        val link=applyRichLinkCore(body,emptyList(),emptyMap(),url,body.length,body.length,4,body.length,"/link")!!
        assertEquals("See "+url,link.text)
        assertEquals(listOf(RichRun(4,link.text.length,"link",url)),link.runs)
        assertEquals(link.text.length,link.selectionStart)
        val next=replaceRichText(link.text,link.text+" after",link.runs,link.pending,editStart=link.text.length,editEnd=link.text.length)
        assertEquals(listOf(RichRun(4,link.text.length,"link",url)),next.runs)
        val unlinked=applyRichLinkCore(link.text,link.runs,emptyMap(),null,link.text.length,link.text.length)!!
        assertEquals(link.text,unlinked.text);assertTrue(unlinked.runs.isEmpty())
    }

    @Test fun paragraphIndentAndCodeBlockAreIndependentDurableStylesWithRealReset(){
        val body="Code paragraph\nOther"
        val end=body.indexOf('\n')+1
        val indented=applyRichCommandCore(body,emptyList(),emptyMap(),"indent-3",2,2)!!
        assertEquals(listOf(RichRun(0,end,"indent","3")),indented.runs)
        val block=applyRichCommandCore(body,indented.runs,emptyMap(),"code-block",0,4)!!
        assertTrue(block.runs.contains(RichRun(0,end,"code-block","true")))
        assertTrue(block.runs.contains(RichRun(0,end,"indent","3")))
        val n=book();n.commitDraft(n.snapshot(),Draft(null,"Code",body,runs=block.runs))
        assertEquals(block.runs,n.snapshot().notes.single().runs)
        val reset=applyRichCommandCore(body,block.runs,emptyMap(),"indent-reset",2,3)!!
        assertEquals(listOf(RichRun(0,end,"code-block","true")),reset.runs)
        val toggled=applyRichCommandCore(body,reset.runs,emptyMap(),"code-block",1,1)!!
        assertTrue(toggled.runs.isEmpty())
        assertFalse(validRichRuns(body,listOf(RichRun(0,end,"indent","0"))))
        assertFalse(validRichRuns(body,listOf(RichRun(0,end,"indent","05"))))
        assertFalse(validRichRuns(body,listOf(RichRun(0,end,"code-block","false"))))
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
        for(version in 1..5){
            val root=JSONObject().put("version",version).put("notes",rows)
            if(version>=2)root.put("folders",folders)
            if(version>=3){
                plain.put("pinned",false).put("favorite",false).put("archived",false)
                    .put("tags",org.json.JSONArray()).put("attachments",org.json.JSONArray())
                folders.getJSONObject(0).put("color",0).put("icon",0).put("description","").put("cover",-1)
                root.put("tags",org.json.JSONArray()).put("collections",org.json.JSONArray()).put("recentSearches",org.json.JSONArray())
            }
            if(version>=4)plain.put("richVersion",JSONObject.NULL).put("runs",org.json.JSONArray())
            if(version==5)plain.put("themeIndex",JSONObject.NULL).put("paperColor",JSONObject.NULL).put("penColor",JSONObject.NULL)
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
        assertEquals(10,file.getInt("version")) // actual prior revision is new v10 metadata
        assertEquals(old,migrated.revisions.single().note)
        assertTrue(migrated.notes.single().rich)
        assertEquals(migrated,n.snapshot())
        // v12 still accepts older Paper content losslessly. v13 is conditional:
        // a claimed checklist-identity schema must contain an actual identity.
        val newest=file.put("version",12).toString().toByteArray()
        Files.write(path,newest)
        assertEquals(migrated,n.snapshot())
        assertArrayEquals(newest,Files.readAllBytes(path))
        // All destructive older-schema downgrades still fail; reject the
        // very next unknown schema and a far-future schema as well.
        for(badVersion in listOf(3,4,5,6,7,8,9,notebookReadSchemaVersion+1,Int.MAX_VALUE)){
            val bytes=file.put("version",badVersion).toString().toByteArray()
            Files.write(path,bytes)
            assertThrows(InvalidNotebook::class.java){n.snapshot()}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        file.put("version",notebookReadSchemaVersion).getJSONArray("notes").getJSONObject(0).remove("runs")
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
        assertEquals(4,file.getInt("version"))
        assertEquals(styled,store.load())
        // v10 accepts the older rich payload. v11 is reserved for real row identities.
        val newest=file.put("version",10).toString().toByteArray()
        Files.write(path,newest)
        assertEquals(styled,store.load())
        assertArrayEquals(newest,Files.readAllBytes(path))
        for(badVersion in listOf(1,2,3,draftReadSchemaVersion+1,Int.MAX_VALUE)){
            val bytes=file.put("version",badVersion).toString().toByteArray()
            Files.write(path,bytes)
            assertThrows(IllegalArgumentException::class.java){store.load()}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        file.put("version",3).remove("customCover")
        val oldV3=file.toString().toByteArray()
        Files.write(path,oldV3)
        assertEquals(styled,store.load())
        assertArrayEquals(oldV3,Files.readAllBytes(path))
        file.put("version",2)
        listOf("themeIndex","paperColor","penColor").forEach{file.remove(it)}
        val oldV2=file.toString().toByteArray()
        Files.write(path,oldV2)
        assertEquals(styled,store.load())
        assertArrayEquals(oldV2,Files.readAllBytes(path))
        file.put("version",1)
        listOf("richVersion","runs","initialRichBody","initialRuns").forEach{file.remove(it)}
        val bytes=file.put("body","**legacy draft**").toString().toByteArray()
        Files.write(path,bytes)
        val legacy=store.load()!!
        assertFalse(legacy.rich)
        assertEquals("**legacy draft**",legacy.body)
        assertArrayEquals(bytes,Files.readAllBytes(path))
        store.write(richEditorDraft(legacy))
        assertEquals(4,JSONObject(String(Files.readAllBytes(path))).getInt("version"))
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

    @Test fun mixedChecklistProseAndTaskWhitespaceSurviveEditingAndToggle(){
        val body="Intro\n- [ ]   One\nMiddle\n- [x] Two"
        assertEquals("  One",checklistTask("- [ ]   One")!!.text)
        assertEquals(6,checklistTaskTextOffset("- [ ]   One"))
        val start=body.indexOf("One")
        val styled=listOf(RichRun(start,start+3,"bold","true"))
        val changed=changeRichChecklistIntro(body,styled,"Intro\nChanged",emptyMap(),editStart=6,editEnd=12)
        assertEquals("Intro\n- [ ]   One\nChanged\n- [x] Two",changed.text)
        assertEquals("Intro\nChanged",draftChecklistIntro(changed.text))
        assertTrue(changed.runs.contains(RichRun(changed.text.indexOf("One"),changed.text.indexOf("One")+3,"bold","true")))
        val newline=changeRichChecklistIntro(changed.text,changed.runs,"Intro\nChanged\n",emptyMap())
        assertEquals("Intro\nChanged\n",draftChecklistIntro(newline.text))
        assertEquals(listOf("  One","Two"),draftChecklistLines(newline.text).map{it.second.text})
        val n=book();val d=Draft(null,"Checklist",newline.text,checklist=true,runs=newline.runs)
        val saved=n.commitDraft(n.snapshot(),d)
        val checked=n.toggleChecklist(saved,d.draftId,1).notes.single()
        assertEquals("  One",draftChecklistLines(checked.body).first().second.text)
        assertTrue(draftChecklistLines(checked.body).first().second.checked)
    }

    @Test fun migratedUnsavedV1DraftPreservesItsRawSourceAcrossRecoveryAndSave(){
        val n=book();val path=temp.root.toPath().resolve("draft.json");val store=DraftFileStore(path)
        val raw="## ambiguous heading?\n**literal or bold?**"
        val legacy=Draft(null,"Recovered",raw,richVersion=null)
        store.write(legacy)
        val file=JSONObject(String(Files.readAllBytes(path))).put("version",1)
        listOf("richVersion","runs","initialRichBody","initialRuns","themeIndex","paperColor","penColor","customCover").forEach{file.remove(it)}
        Files.write(path,file.toString().toByteArray())
        val projected=richEditorDraft(store.load()!!)
        assertEquals(raw,projected.legacyTextSource)
        assertEquals("ambiguous heading?\nliteral or bold?",projected.body)
        store.write(projected)
        assertEquals(raw,store.load()!!.legacyTextSource)
        val saved=n.commitDraft(n.snapshot(),store.load()!!)
        assertEquals(raw,saved.notes.single().legacyTextSource)
        assertEquals(raw,n.snapshot().notes.single().legacyTextSource)
    }

    @Test fun nativeMediaHandoffKeepsExactUnsavedDraftAndRejectsStaleResults(){
        val n=book()
        val path=temp.root.toPath().resolve("handoff-editor-draft.json")
        val handoff=DraftFileStore(path)
        val explicit=DraftFileStore(temp.root.toPath().resolve("saved-editor-draft.json"))
        val body="Title paragraph\n- [ ] A task"
        val original=Draft(null,"Unsaved",body,checklist=true,runs=listOf(RichRun(0,5,"bold","true")),favorite=true,artIndex=8)
        val token=MediaHandoffTicket(java.util.UUID.randomUUID().toString(),original.draftId,"picker",3,5)
        handoff.write(original,token)
        assertEquals(token,MediaHandoffTicket.decode(token.encode()))
        assertEquals(MediaHandoffRecord(original,token),handoff.loadHandoff())
        assertNull(explicit.load());assertTrue(n.snapshot().notes.isEmpty())
        val stale=token.copy(token=java.util.UUID.randomUUID().toString())
        val actual=NoteAttachment("media-id","Real.pdf","application/pdf",100,"content://real/document/1")
        assertNull(mergeHandoffAttachment(handoff.loadHandoff()!!,stale,actual))
        assertNull(mergeHandoffAttachment(handoff.loadHandoff()!!,token.copy(kind="scan"),actual))
        handoff.removeHandoff(stale)
        assertEquals(original,handoff.loadHandoff()!!.draft)
        val merged=mergeHandoffAttachment(handoff.loadHandoff()!!,token,actual)!!
        assertEquals(original.copy(attachments=listOf(actual)),merged)
        handoff.write(merged,token)
        assertEquals(merged,handoff.loadHandoff()!!.draft)
        assertEquals(merged,mergeHandoffAttachment(handoff.loadHandoff()!!,token,actual))
        // Explicit Save Draft remains independent; cleanup cannot remove it.
        explicit.write(merged)
        handoff.removeHandoff(token)
        assertNull(handoff.loadHandoff());assertEquals(merged,explicit.load())
        assertTrue(n.snapshot().notes.isEmpty())
    }

    @Test fun nativeMediaCancelRestoresDraftWithoutCreatingNoteOrExplicitCheckpoint(){
        val n=book();val path=temp.root.toPath().resolve("handoff-editor-draft.json")
        val handoff=DraftFileStore(path)
        val draft=Draft(null,"Writing","বাংলা 🌙",runs=listOf(RichRun(0,5,"italic","true")))
        val token=MediaHandoffTicket(java.util.UUID.randomUUID().toString(),draft.draftId,"scan")
        // A complete grapheme-safe style run from real text.
        val legal=richSelectionBounds(draft.body,0,5)
        val valid=draft.copy(runs=listOf(RichRun(legal.first,legal.second,"italic","true")))
        handoff.write(valid,token)
        assertEquals(valid,mergeHandoffAttachment(handoff.loadHandoff()!!,token,null))
        handoff.removeHandoff(token)
        assertNull(handoff.loadHandoff())
        assertTrue(n.snapshot().notes.isEmpty())
    }

    @Test fun malformedDraftBytesAndCoercedFieldsFailClosedInsteadOfChangingUserText(){
        val path=temp.root.toPath().resolve("draft.json");val store=DraftFileStore(path)
        store.write(Draft(null,"Title","body"))
        val good=Files.readAllBytes(path)
        val bodyOffset=String(good,Charsets.UTF_8).indexOf("\"body\"")
        assertTrue(bodyOffset>=0)
        // Corrupt known ASCII JSON key without changing the surrounding JSON
        // structure. A replacement decoder would accept the invalid bytes.
        val bad=good.copyOf();bad[bodyOffset+1]=0xC0.toByte()
        Files.write(path,bad)
        assertThrows(java.nio.charset.CharacterCodingException::class.java){store.load()}
        assertArrayEquals(bad,Files.readAllBytes(path))
        val trailing=good+" trailing".toByteArray()
        Files.write(path,trailing)
        assertThrows(InvalidNotebook::class.java){store.load()}
        assertArrayEquals(trailing,Files.readAllBytes(path))
        val coerced=JSONObject(String(good,Charsets.UTF_8)).put("body",123).toString().toByteArray()
        Files.write(path,coerced)
        assertThrows(InvalidNotebook::class.java){store.load()}
        assertArrayEquals(coerced,Files.readAllBytes(path))
    }

    @Test fun exactSavedDraftCasProtectsSameIdentityDifferentNewerContent(){
        val path=temp.root.toPath().resolve("draft.json")
        val a=DraftFileStore(path);val b=DraftFileStore(path)
        val initial=Draft(null,"Title","Original")
        a.writeExpected(null,initial)
        val digest=a.explicitFingerprint(initial)
        val newer=initial.copy(body="Newer text",modified=initial.modified+1)
        b.writeExpected(initial,newer)
        val bytes=Files.readAllBytes(path)
        assertNotEquals(digest,b.explicitFingerprint(newer))
        assertThrows(DraftCheckpointChanged::class.java){a.explicitFingerprint(initial)}
        assertThrows(DraftCheckpointChanged::class.java){a.writeExpected(initial,initial.copy(body="Stale text"))}
        assertThrows(DraftCheckpointChanged::class.java){a.removeExpected(initial)}
        assertThrows(DraftCheckpointChanged::class.java){a.discardUnreadableExpected()}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        assertEquals(newer,b.load())
        b.removeExpected(newer)
        assertNull(a.load())
    }

    @Test fun sameTicketHandoffCasAndDurableGrantCheckProtectNewerAttachment(){
        val path=temp.root.toPath().resolve("handoff.json")
        val a=DraftFileStore(path);val b=DraftFileStore(path)
        val explicit=DraftFileStore(temp.root.toPath().resolve("explicit.json"))
        val draft=Draft(null,"Draft","Body")
        val ticket=MediaHandoffTicket(java.util.UUID.randomUUID().toString(),draft.draftId,"picker")
        val record=MediaHandoffRecord(draft,ticket)
        a.writeHandoffExpected(null,record)
        val attachment=NoteAttachment("media","Real.pdf","application/pdf",10,"content://real/doc")
        val current=record.copy(draft=draft.copy(attachments=listOf(attachment)))
        b.writeHandoffExpected(record,current)
        val bytes=Files.readAllBytes(path)
        assertThrows(DraftCheckpointChanged::class.java){a.writeHandoffExpected(record,record)}
        assertThrows(DraftCheckpointChanged::class.java){a.removeHandoffExpected(record)}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        var released=false
        assertFalse(explicit.releaseIfUnreferenced(b,attachment.uri){released=true})
        assertFalse(released)
        explicit.writeExpected(null,current.draft)
        b.removeHandoffExpected(current)
        assertFalse(explicit.releaseIfUnreferenced(b,attachment.uri){released=true})
        assertFalse(released)
        explicit.removeExpected(current.draft)
        assertTrue(explicit.releaseIfUnreferenced(b,attachment.uri){released=true})
        assertTrue(released)
    }

    @Test fun sameDraftIdWithDifferentTextIsNotAnIdempotentCommit(){
        val n=book()
        val initial=n.snapshot()
        val old=Draft(null,"Title","First text")
        val committed=n.commitDraft(initial,old)
        assertTrue(committedDraftMatches(committed.notes.single(),old))
        val newer=old.copy(body="Newer unsaved text")
        assertFalse(committedDraftMatches(committed.notes.single(),newer))
        assertThrows(NotebookChanged::class.java){n.commitDraft(committed,newer)}
        assertEquals(committed,n.snapshot())
        assertEquals(committed,n.commitDraft(initial,old))
    }

    @Test fun liveMediaReferenceGuardProtectsNewlyClaimedAndOtherActiveOwners(){
        val guard=LiveAttachmentReferenceGuard()
        val first=Any();val second=Any();val uri="content://documents/shared"
        var claims=0;var releases=0
        guard.claim(first,uri){claims++}
        assertEquals(1,claims)
        assertFalse(guard.releaseIfUnreferenced(uri){releases++})
        guard.publish(second,setOf(uri))
        guard.publish(first,emptySet())
        assertFalse(guard.releaseIfUnreferenced(uri){releases++})
        guard.forget(second)
        assertTrue(guard.releaseIfUnreferenced(uri){releases++})
        assertEquals(1,releases)
        guard.claim(first,uri){claims++}
        assertFalse(guard.releaseIfUnreferenced(uri){releases++})
        guard.forget(first)
        assertTrue(guard.releaseIfUnreferenced(uri){releases++})
        assertEquals(2,releases)
    }

    @Test fun liveExistingNoteAttachmentAndUndoHistoryProtectAfterOtherWindowUnlinks(){
        val n=book()
        val attachment=NoteAttachment("attached","File.pdf","application/pdf",20,"content://documents/existing")
        val saved=n.commitDraft(n.snapshot(),Draft(null,"Note","Text",attachments=listOf(attachment)))
        val note=saved.notes.single()
        // This is an existing persisted attachment, not a new picker claim.
        val active=Draft(note,note.title,note.body)
        val guard=LiveAttachmentReferenceGuard();val editor=Any()
        guard.publish(editor,liveEditorAttachmentUris(active,emptyList(),emptyList()))
        val changed=n.removeAttachment(saved,note.id,attachment.id)
        assertTrue(changed.notes.single().attachments.isEmpty())
        var released=false
        assertFalse(guard.releaseIfUnreferenced(attachment.uri){released=true})
        val unlinked=active.copy(attachments=emptyList())
        guard.publish(editor,liveEditorAttachmentUris(unlinked,listOf(active),emptyList()))
        assertFalse(guard.releaseIfUnreferenced(attachment.uri){released=true})
        guard.publish(editor,liveEditorAttachmentUris(unlinked,emptyList(),listOf(active)))
        assertFalse(guard.releaseIfUnreferenced(attachment.uri){released=true})
        assertFalse(released)
        guard.publish(editor,liveEditorAttachmentUris(null,emptyList(),emptyList()))
        assertTrue(guard.releaseIfUnreferenced(attachment.uri){released=true})
        assertTrue(released)
    }

    @Test fun sharedCalloutIsAnActualPersistedIndependentParagraphStyle(){
        val body="A useful callout\nOther"
        val end=body.indexOf('\n')+1
        val callout=applyRichCommandCore(body,emptyList(),emptyMap(),"callout",2,2)!!
        assertEquals(body,callout.text)
        assertEquals(listOf(RichRun(0,end,"callout","true")),callout.runs)
        val n=book()
        n.commitDraft(n.snapshot(),Draft(null,"Callout",body,runs=callout.runs))
        assertEquals(callout.runs,n.snapshot().notes.single().runs)
        val toggled=applyRichCommandCore(body,callout.runs,emptyMap(),"callout",0,3)!!
        assertTrue(toggled.runs.isEmpty())
        val cleared=applyRichCommandCore(body,callout.runs,emptyMap(),"clear-formatting",0,3)!!
        assertTrue(cleared.runs.isEmpty())
        assertFalse(validRichRuns(body,listOf(RichRun(0,end,"callout","false"))))
    }

    @Test fun exactNativeEnterContinuesAndEmptyListOrQuoteExitsDurably(){
        val body="Item"
        val runs=listOf(RichRun(0,4,"list","bullet"),RichRun(0,4,"quote","true"))
        val continued=replaceRichWritingText(body,"Item\n",runs,emptyMap(),4,4,5,5)
        assertFalse(continued.intercepted)
        assertEquals("Item\n",continued.text)
        assertEquals("bullet",continued.pending["list"])
        assertEquals("true",continued.pending["quote"])
        val exit=replaceRichWritingText(continued.text,"Item\n\n",continued.runs,continued.pending,5,5,6,6)
        assertTrue(exit.intercepted);assertEquals("Item\n",exit.text)
        assertEquals(5,exit.selectionStart)
        assertEquals("",exit.pending["list"]);assertEquals("",exit.pending["quote"])
        assertTrue(exit.runs.all{it.end==4})
        // Opening a saved note resets pending typing state. The plain new
        // paragraph must remain plain rather than inherit previous marker.
        val reopened=replaceRichWritingText(exit.text,"Item\nPlain",exit.runs,emptyMap(),5,5,10,10)
        assertEquals("Item\nPlain",reopened.text)
        assertTrue(reopened.runs.all{it.end==4})
        val backspace=replaceRichWritingText(continued.text,"Item",continued.runs,continued.pending,4,5,4,4)
        assertTrue(backspace.intercepted);assertEquals("Item\n",backspace.text)
        assertEquals(5,backspace.selectionStart)
        val pasted=replaceRichWritingText(body,"Item\n\n",runs,emptyMap(),4,4,6,6)
        assertFalse(pasted.intercepted);assertEquals("Item\n\n",pasted.text)
        val unproven=replaceRichWritingText(continued.text,"Item\n\n",continued.runs,continued.pending)
        assertFalse(unproven.intercepted)
    }

    @Test fun structuralSlashActionsRemoveExactTokenAndKeepActualTaskAndProse(){
        val original="Intro /checklist"
        assertNull(convertRichWritingToChecklist(original,emptyList(),6,original.length,"/other"))
        val converted=convertRichWritingToChecklist(original,emptyList(),6,original.length,"/checklist")!!
        assertEquals("Intro \n- [ ] ",converted.text)
        assertEquals("Intro ",draftChecklistIntro(converted.text))
        assertEquals(1,draftChecklistLines(converted.text).size)
        val body="- [ ] First /paragraph\n- [x] Second"
        val slash=body.indexOf('/')
        val slashEnd=body.indexOf('\n')
        assertNull(insertRichChecklistParagraphAfter(body,emptyList(),1,slash,slashEnd,"/paragraph"))
        val added=insertRichChecklistParagraphAfter(body,emptyList(),0,slash,slashEnd,"/paragraph")!!
        assertEquals("- [ ] First \n\n- [x] Second",added.text)
        assertEquals(listOf("First ","Second"),draftChecklistLines(added.text).map{it.second.text})
        assertEquals(added.text.indexOf("\n\n")+1,added.selectionStart)
        assertNull(insertRichChecklistParagraphAfter(body,emptyList(),0,slash,slashEnd,"/stale"))
    }

    @Test fun slashParagraphOnNewEmptyTaskCreatesProseWithoutPhantomTask(){
        val body="- [ ] /insert-paragraph"
        val result=insertRichChecklistParagraphAfter(body,emptyList(),0,6,body.length,"/insert-paragraph")!!
        assertEquals("",result.text);assertEquals(0,result.selectionStart)
        assertTrue(draftChecklistLines(result.text).isEmpty())
        val mixed="Intro\n- [ ] /insert-paragraph\n- [ ] Real"
        val start=mixed.indexOf('/')
        val end=mixed.indexOf('\n',start)
        val next=insertRichChecklistParagraphAfter(mixed,emptyList(),1,start,end,"/insert-paragraph")!!
        assertEquals("Intro\n\n- [ ] Real",next.text)
        assertEquals(6,next.selectionStart)
        assertEquals(listOf("Real"),draftChecklistLines(next.text).map{it.second.text})
    }

    @Test fun headingAndBoldEnterStartActualPlainParagraphAndDoNotRewriteExistingSuffix(){
        val body="Heading"
        val styles=listOf(RichRun(0,7,"heading","2"),RichRun(0,7,"bold","true"),RichRun(0,7,"color","#BFDBFE"))
        val enter=replaceRichWritingText(body,"Heading\n",styles,emptyMap(),7,7,8,8)
        assertEquals("Heading\n",enter.text)
        assertTrue(enter.runs.all{it.end==7})
        assertTrue(enter.pending.values.all{it.isEmpty()})
        val typed=replaceRichWritingText(enter.text,enter.text+"Plain",enter.runs,enter.pending,8,8,13,13)
        assertEquals("Heading\nPlain",typed.text);assertTrue(typed.runs.all{it.end==7})
        val reopened=replaceRichWritingText(enter.text,enter.text+"Plain",enter.runs,emptyMap(),8,8,13,13)
        assertEquals(typed.runs,reopened.runs)
        val boldBody="Bold\nNext"
        val bold=listOf(RichRun(0,5,"bold","true"),RichRun(5,9,"italic","true"))
        val separated=replaceRichWritingText(boldBody,"Bold\n\nNext",bold,emptyMap(),4,4,5,5)
        assertEquals("Bold\n\nNext",separated.text)
        assertEquals(listOf(RichRun(0,4,"bold","true"),RichRun(6,10,"italic","true")),separated.runs)
        val middle=replaceRichWritingText(body,"Hea\nding",styles,emptyMap(),3,3,4,4)
        assertTrue(middle.runs.any{it.key=="heading"&&it.start==0&&it.end==8})
        assertTrue(validRichRuns(middle.text,middle.runs))
    }

    @Test fun calloutAndIndentExitEmptyButCodeBlockKeepsRealBlankLines(){
        val body="Callout"
        val runs=listOf(RichRun(0,7,"callout","true"),RichRun(0,7,"indent","2"))
        val end=replaceRichWritingText(body,"Callout\n",runs,emptyMap(),7,7,8,8)
        val exit=replaceRichWritingText(end.text,end.text+"\n",end.runs,end.pending,8,8,9,9)
        assertTrue(exit.intercepted);assertEquals("Callout\n",exit.text)
        assertTrue(exit.runs.all{it.end==7})
        assertEquals("",exit.pending["callout"]);assertEquals("",exit.pending["indent"])
        val code="Code"
        val codeRuns=listOf(RichRun(0,4,"code-block","true"))
        val first=replaceRichWritingText(code,"Code\n",codeRuns,emptyMap(),4,4,5,5)
        val second=replaceRichWritingText(first.text,"Code\n\n",first.runs,first.pending,5,5,6,6)
        assertFalse(second.intercepted);assertEquals("Code\n\n",second.text)
        assertEquals(listOf(RichRun(0,6,"code-block","true")),second.runs)
    }

    @Test fun nativeTaskEnterSplitsExactRawSelectionAndPreservesStyledSuffixAndOtherRows(){
        val body="- [ ] First ক্ষ tail\n- [x] Done\nProse"
        val caret=body.indexOf("tail")
        val runs=listOf(RichRun(caret,caret+4,"italic","true"))
        val split=enterRichChecklistTask(body,runs,0,caret,caret,"First ক্ষ tail")!!
        assertEquals("- [ ] First ক্ষ \n- [ ] tail\n- [x] Done\nProse",split.text)
        assertEquals(listOf("First ক্ষ ","tail","Done"),draftChecklistLines(split.text).map{it.second.text})
        assertEquals(split.text.indexOf("tail"),split.selectionStart)
        assertTrue(split.runs.contains(RichRun(split.text.indexOf("tail"),split.text.indexOf("tail")+4,"italic","true")))
        assertTrue(draftChecklistLines(split.text).last().second.checked)
        assertNull(enterRichChecklistTask(body,runs,0,caret,caret,"stale text"))
        assertNull(enterRichChecklistTask(body,runs,0,0,2))
        val selected=enterRichChecklistTask(body,runs,0,6,11,"First ক্ষ tail")!!
        assertEquals("- [ ] \n- [ ]  ক্ষ tail\n- [x] Done\nProse",selected.text)
    }

    @Test fun emptyTaskEnterExitsToPlainProseWithoutLosingAdjacentTasksOrDuplicates(){
        val body="Intro\n- [ ] \n- [x] Done"
        val offset=body.indexOf("- [ ] ")+6
        val exited=enterRichChecklistTask(body,emptyList(),1,offset,offset,"")!!
        assertEquals("Intro\n\n- [x] Done",exited.text)
        assertEquals(6,exited.selectionStart)
        assertEquals(listOf("Done"),draftChecklistLines(exited.text).map{it.second.text})
        val checked="- [x] "
        val kept=enterRichChecklistTask(checked,emptyList(),0,checked.length,checked.length,"")!!
        assertEquals("- [x] \n- [ ] ",kept.text)
        assertTrue(draftChecklistLines(kept.text).first().second.checked)
        val finalTask="- [ ] Real"
        val virtual=enterRichChecklistTask(finalTask,emptyList(),-1,0,0)!!
        assertEquals(finalTask+"\n",virtual.text)
        assertEquals(virtual.text.length,virtual.selectionStart)
        assertEquals(virtual,enterRichChecklistTask(virtual.text,virtual.runs,-1,0,0))
        assertEquals("",enterRichChecklistTask("",emptyList(),-1,0,0)!!.text)
        assertEquals("",enterRichChecklistTask("- [ ] ",emptyList(),-1,0,0)!!.text)
        assertEquals(finalTask+"\n",enterRichChecklistTask(finalTask+"\n- [ ] ",emptyList(),-1,0,0)!!.text)
    }

    @Test fun optimizedBoundaryAndLargeRunValidationRetainExactUnicodeAndOverlapRules(){
        val ascii="One\r\nTwo"
        assertFalse(validRichRuns(ascii,listOf(RichRun(0,4,"bold","true"))))
        assertEquals(5 to 5,richSelectionBounds(ascii,4,4))
        val mixed="A ক্ষ 👩‍💻 e\u0301"
        val cluster=mixed.indexOf("ক্ষ")
        assertFalse(validRichRuns(mixed,listOf(RichRun(cluster,cluster+1,"bold","true"))))
        val body="Text block\n".repeat(3000)
        val all=(0 until 3000).map{RichRun(it*11,it*11+4,"bold","true")}
        assertTrue(validRichRuns(body,all));assertTrue(validRichRuns(body,all.reversed()))
        assertFalse(validRichRuns(body,all+RichRun(2,5,"bold","true")))
        val inserted=replaceRichWritingText(body,body+"x",all,emptyMap(),body.length,body.length,body.length+1,body.length+1)
        assertEquals(body+"x",inserted.text);assertEquals(all,inserted.runs)
        assertTrue(validRichRuns(inserted.text,inserted.runs))
    }

    @Test fun mixedChecklistProseUsesPlainHeadingEnterAndProtectsActualTaskMarkers(){
        val body="- [ ] Task\nHeading\n- [x] Done"
        val start=body.indexOf("Heading")
        val end=start+7
        val styles=listOf(RichRun(start,end+1,"heading","2"),RichRun(start,end,"bold","true"))
        val inserted=body.replaceRange(end,end,"\n")
        val result=replaceRichChecklistProseText(body,inserted,styles,emptyMap(),end,end,end+1,end+1)!!
        assertEquals("- [ ] Task\nHeading\n\n- [x] Done",result.text)
        assertEquals(listOf("Task","Done"),draftChecklistLines(result.text).map{it.second.text})
        assertTrue(result.runs.all{it.end<=end})
        assertTrue(result.pending.values.all{it.isEmpty()})
        val literal="\\- [ ] literal\n- [ ] Real"
        val literalEnd=literal.indexOf('\n')
        val literalStyled=listOf(RichRun(1,literalEnd,"bold","true"))
        val literalNext=literal.replaceRange(literalEnd,literalEnd,"\n")
        val literalResult=replaceRichChecklistProseText(literal,literalNext,literalStyled,emptyMap(),literalEnd,literalEnd)!!
        assertEquals("- [ ] literal\n",draftChecklistIntro(literalResult.text))
        assertEquals(listOf("Real"),draftChecklistLines(literalResult.text).map{it.second.text})
        assertTrue(literalResult.runs.all{it.end<=literalEnd})
        assertNull(replaceRichChecklistProseText(body,body.replace("Task","Changed"),styles,emptyMap()))
        val prose="Text"
        assertNull(replaceRichChecklistProseText(prose,"- [ ] accidental",emptyList(),emptyMap()))
    }

    @Test fun emptySaveExplainsAndUnchangedExistingIsNotAnotherCommit(){
        val n=book();val initial=n.snapshot()
        val empty=Draft(null,"","")
        assertEquals(DraftSaveDecision.EMPTY,draftSaveDecision(empty,false))
        assertEquals(DraftSaveDecision.EMPTY,draftSaveDecision(empty.copy(themeIndex=19),false))
        assertEquals(DraftSaveDecision.EMPTY,draftSaveDecision(Draft(null,"","- [ ] ",checklist=true),false))
        assertTrue(noteSaveEmptyMessage.contains("before saving"))
        assertThrows(IllegalArgumentException::class.java){n.commitDraft(initial,empty)}
        assertEquals(initial,n.snapshot())
        val actual=empty.copy(title="Real")
        assertEquals(DraftSaveDecision.COMMIT,draftSaveDecision(actual,false))
        val saved=n.commitDraft(initial,actual)
        val note=saved.notes.single()
        val unchanged=Draft(note,note.title,note.body)
        assertEquals(DraftSaveDecision.UNCHANGED,draftSaveDecision(unchanged,false))
        assertEquals(DraftSaveDecision.COMMIT,draftSaveDecision(unchanged,true))
        assertEquals(saved,n.commitDraft(initial,actual)) // rapid/replayed Save cannot duplicate
        assertEquals(1,n.snapshot().notes.size)
    }

    @Test fun twentyAppearanceChoicesPersistThroughDraftHandoffCasAndActualNote(){
        val n=book();val initial=n.snapshot()
        val d=Draft(null,"Styled","Body",artIndex=19,themeIndex=18,paperColor="#123456",penColor="#FADBCD")
        assertTrue(d.changed);assertTrue(validNoteAppearance(d.artIndex,d.themeIndex,d.paperColor,d.penColor))
        assertEquals("#AABBCC",canonicalNoteColor("#aabbcc"))
        assertFalse(validNoteAppearance(20,0,null,null))
        assertFalse(validNoteAppearance(0,20,null,null))
        assertFalse(validNoteAppearance(0,0,"#abc",null))
        val explicit=DraftFileStore(temp.root.toPath().resolve("draft.json"))
        val handoff=DraftFileStore(temp.root.toPath().resolve("handoff.json"))
        explicit.writeExpected(null,d)
        val ticket=MediaHandoffTicket(java.util.UUID.randomUUID().toString(),d.draftId,"picker")
        val record=MediaHandoffRecord(d,ticket)
        handoff.writeHandoffExpected(null,record)
        assertEquals(d,explicit.load());assertEquals(record,handoff.loadHandoff())
        val saved=n.commitDraft(initial,d)
        val note=n.snapshot().notes.single()
        assertEquals(19,noteArtworkIndex(note));assertEquals(18,note.themeIndex)
        assertEquals("#123456",note.paperColor);assertEquals("#FADBCD",note.penColor)
        assertTrue(committedDraftMatches(note,d))
        assertFalse(committedDraftMatches(note,d.copy(penColor="#000000")))
        assertThrows(NotebookChanged::class.java){n.commitDraft(saved,d.copy(penColor="#000000"))}
        val metadata=n.updateNoteMetadata(saved,note.id,favorite=true)
        val updated=metadata.notes.single()
        assertEquals(note.themeIndex,updated.themeIndex);assertEquals(note.paperColor,updated.paperColor);assertEquals(note.penColor,updated.penColor)
        val reset=Draft(updated,updated.title,updated.body).copy(themeIndex=null,paperColor=null,penColor=null)
        assertTrue(reset.changed)
        val cleared=n.commitDraft(metadata,reset).notes.single()
        assertNull(cleared.themeIndex);assertNull(cleared.paperColor);assertNull(cleared.penColor)
        assertEquals(19,cleared.artIndex)
    }

    @Test fun editableTemplateRequiresConfirmationAndPreservesRealMetadata(){
        val attachment=NoteAttachment("attached","File.pdf","application/pdf",8,"content://real/file")
        val blank=Draft(null,"","- [ ] ",checklist=true,artIndex=17,themeIndex=6,
            paperColor="#F0E0D0",penColor="#211B19",favorite=true,attachments=listOf(attachment))
        val template=NoteTemplate("meeting-notes","Meeting Notes","Capture decisions","Meeting notes","Agenda\nDiscuss",false,
            listOf(RichRun(0,6,"heading","2")))
        val applied=applyNoteTemplate(blank,template)!!
        assertEquals("Meeting notes",applied.title);assertEquals("Agenda\nDiscuss",applied.body)
        assertEquals(template.runs,applied.runs);assertFalse(applied.checklist)
        assertEquals(blank.attachments,applied.attachments);assertEquals(blank.themeIndex,applied.themeIndex)
        assertEquals(blank.paperColor,applied.paperColor);assertEquals(blank.penColor,applied.penColor)
        assertEquals(blank.artIndex,applied.artIndex);assertTrue(applied.favorite)
        assertNull(applyNoteTemplate(applied,template))
        val checklist=NoteTemplate("packing-checklist","Packing","Prepare for a trip","Packing","- [ ] Passport",true)
        val confirmed=applyNoteTemplate(applied,checklist,replaceConfirmed=true)!!
        assertEquals(listOf("Passport"),draftChecklistLines(confirmed.body).map{it.second.text})
        assertTrue(confirmed.checklist);assertEquals(applied.attachments,confirmed.attachments)
        assertEquals(applied.themeIndex,confirmed.themeIndex)
        assertNull(applyNoteTemplate(blank,template.copy(runs=listOf(RichRun(0,100,"bold","true")))))
    }

    @Test fun openingLeadStylesOnlyRealFirstUnicodeWordAndNormalWritingFollows(){
        val body="✨ বাংলা notes"
        val applied=applyRichCommandCore(body,emptyList(),emptyMap(),"lead-word",0,body.length)!!
        val start=body.indexOf("বাংলা");val end=start+"বাংলা".length
        assertEquals(body,applied.text)
        assertEquals(listOf(RichRun(start,end,"lead-word","true")),applied.runs)
        assertFalse(validRichRuns(body,listOf(RichRun(start,body.length,"lead-word","true"))))
        val changed=replaceRichText(body,body.replace("বাংলা","বাংলা new"),applied.runs,editStart=end,editEnd=end)
        assertEquals(listOf(RichRun(start,end,"lead-word","true")),changed.runs)
        val toggled=applyRichCommandCore(body,applied.runs,emptyMap(),"lead-word",start,end)!!
        assertTrue(toggled.runs.isEmpty())
        val task="- [x] First task"
        val taskLead=applyRichCommandCore(task,emptyList(),emptyMap(),"lead-word",task.length,task.length,checklist=true)!!
        assertEquals(listOf(RichRun(6,11,"lead-word","true")),taskLead.runs)
        val literal="1. [ ] Text"
        val ordinary=applyRichCommandCore(literal,emptyList(),emptyMap(),"lead-word",0,literal.length)!!
        assertEquals(listOf(RichRun(0,1,"lead-word","true")),ordinary.runs)
        val n=book();val saved=n.commitDraft(n.snapshot(),Draft(null,"Lead",body,runs=applied.runs))
        assertEquals(applied.runs,n.snapshot().notes.single().runs)
        val cleared=applyRichCommandCore(body,saved.notes.single().runs,emptyMap(),"clear-formatting",start,start+1)!!
        assertTrue(cleared.runs.isEmpty())
    }

    @Test fun openingLeadWithoutActualWordPreservesLiteralSlashAndRequiresWriting(){
        assertEquals("Type a word first, then apply Opening lead.",openingLeadNeedsWordMessage)
        assertFalse(hasOpeningLeadWord("",false))
        assertFalse(hasOpeningLeadWord("✨ …",false))
        assertFalse(hasOpeningLeadWord("- [x] ",true))
        assertTrue(hasOpeningLeadWord("- [ ] বাংলা",true))
        val slash="/lead-word"
        assertNull(applyRichCommandCore(slash,emptyList(),emptyMap(),"lead-word",slash.length,slash.length,0,slash.length,slash))
        assertEquals("/lead-word",slash)
        assertTrue(hasOpeningLeadWord("বাংলা",false))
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
