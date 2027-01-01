package com.grapsee.notes
import org.json.JSONObject
import org.junit.Test
import org.junit.Assert.*
import java.nio.file.Files

class PaperDeskChecklistIdentityTest{
    @Test fun sharedPairedFixturesMatchEveryCanonicalHashAndRejectEveryInvalidOwnership(){
        val source=requireNotNull(javaClass.getResourceAsStream("/paper/ordinary-checklist-fixtures-v1.json")).use{strictLocalJsonObject(it.readBytes())}
        val good=source.getJSONArray("scenarios");assertEquals(11,good.length())
        for(i in 0 until good.length()){val q=good.getJSONObject(i);val body=q.getString("body")
            val input=JSONObject();if(!q.isNull("rows"))input.put("checklistRows",JSONObject().put("version",1).put("rows",q.getJSONArray("rows")))
            val rows=PaperChecklistRows.read(input,true,body,true)
            val n=Note(q.getString("note"),q.getString("title"),body,q.getLong("at"),archived=q.getInt("active")==0,checklist=true,checklistRows=rows)
            assertEquals(q.getString("name"),q.getString("revision"),paperDeskNoteRevision(n))
            if(!q.isNull("identitySHA"))assertEquals(q.getString("identitySHA"),rows?.canonicalSHA())
        }
        val bad=source.getJSONArray("invalid");assertEquals(7,bad.length());for(i in 0 until bad.length()){val q=bad.getJSONObject(i)
            assertTrue(runCatching{PaperChecklistRows.read(JSONObject().put("checklistRows",JSONObject().put("version",1).put("rows",q.getJSONArray("rows"))),true,q.getString("body"),true)}.isFailure)}
    }
    @Test fun sourceCodecsRequireConditionalVersionAndSparseOldDataRemainsOld(){
        val dir=Files.createTempDirectory("desk-rows-proof");val file=dir.resolve("book.json");val book=Notebook(file)
        val d=Draft(null,"Actual note","- [ ] Same\nIntro\n- [ ] Same",checklist=true)
        val plain=book.commitDraft(book.snapshot(),d);val a=plain.notes.single();assertFalse(String(Files.readAllBytes(file)).contains("checklistRows"))
        val linked=book.linkOrdinaryRows(plain,a);val n=linked.notes.single();assertEquals(2,n.checklistRows!!.rows.size)
        assertEquals(13,JSONObject(String(Files.readAllBytes(file))).getInt("version"));assertEquals(linked,Notebook(file).snapshot())
        val cp=DraftCheckpointCodec.encodeDraftObject(Draft(n,n.title,n.body));assertEquals(11,cp.getInt("version"))
        assertEquals(n.checklistRows,DraftCheckpointCodec.decodeDraftObject(cp).first.checklistRows)
        assertTrue(runCatching{DraftCheckpointCodec.decodeDraftObject(JSONObject(cp.toString()).put("version",10))}.isFailure)
        val raw=JSONObject(String(Files.readAllBytes(file)));raw.put("version",12);Files.write(file,strictLocalJsonBytes(raw));assertTrue(runCatching{book.snapshot()}.isFailure)
    }
    @Test fun duplicateLabelsKeepExplicitOrderAndUnknownDatesThroughTogglesRemovalsAndUndo(){
        val d=Draft(null,"Rows","- [ ] Same\n- [ ] Same",checklist=true)
        val m=PaperChecklistRows.fresh(d.body,false)!!;val prior=d.copy(checklistRows=m)
        val moved=paperRowsEdit(prior,prior,"move",0,1)
        assertEquals(m.rows.reversed(),moved.checklistRows?.rows);assertEquals(prior.body,moved.body)
        val toggle=paperRowsEdit(moved,moved.copy(body="- [x] Same\n- [ ] Same"),"toggle",0,at=1798790400000L)
        assertEquals(m.rows[1].id,toggle.checklistRows!!.rows[0].id);assertEquals(1798790400000L,toggle.checklistRows.rows[0].completedAt)
        val rem=paperRowsEdit(toggle,toggle.copy(body="- [ ] Same"),"remove",0);assertEquals(m.rows.first().id,rem.checklistRows!!.rows.single().id)
        assertTrue(m.rows.all{it.createdAt==null&&it.completedAt==null})
        val copy1=toggle.checklistRows.copied("00000000-0000-0000-0000-000000000102")
        assertEquals(copy1,toggle.checklistRows.copied("00000000-0000-0000-0000-000000000102"))
        assertTrue(copy1.rows.none{r->toggle.checklistRows.rows.any{it.id==r.id}||r.completedAt!=null||r.createdAt!=null})
    }
    @Test fun syntheticVersionUpgradeWithNoIdentityIsRejectedAcrossNotebookDraftMediaAndJournal(){
        val dir=Files.createTempDirectory("minimal-version-proof");val file=dir.resolve("book.json");val book=Notebook(file)
        val d=Draft(null,"Real","- [ ] Once",checklist=true);book.commitDraft(book.snapshot(),d)
        val upgraded=JSONObject(String(Files.readAllBytes(file))).put("version",13);Files.write(file,strictLocalJsonBytes(upgraded))
        assertTrue(runCatching{book.snapshot()}.isFailure)
        val explicit=DraftCheckpointCodec.encodeDraftObject(d).put("version",11)
        assertTrue(runCatching{DraftCheckpointCodec.decodeDraftObject(explicit)}.isFailure)
        val ticket=MediaHandoffTicket(java.util.UUID.randomUUID().toString(),d.draftId,"picker")
        val media=DraftCheckpointCodec.encodeDraftObject(d,ticket).put("version",11)
        assertTrue(runCatching{DraftCheckpointCodec.decodeDraftObject(media)}.isFailure)
        val path=dir.resolve("j.json");val store=ActiveDraftRecoveryStore(path)
        store.writeExpected(null,ActiveDraftRecovery(java.util.UUID.randomUUID().toString(),1,d))
        val journal=JSONObject(String(Files.readAllBytes(path))).put("version",3)
        Files.write(path,strictLocalJsonBytes(journal));assertTrue(runCatching{store.load()}.isFailure)
    }
    @Test fun sharedActualTitleAndVisibleBodyUnicodeTagBoundaries(){
        val j=requireNotNull(javaClass.getResourceAsStream("/paper/desk-tags-v1.json")).use{strictLocalJsonObject(it.readBytes())}
        val a=j.getJSONArray("cases")
        for(i in 0 until a.length()){val v=a.getJSONObject(i);val n=Note("00000000-0000-0000-0000-000000000001",v.getString("title"),v.getString("body"),17)
            val expected=v.getJSONArray("tags");assertEquals(List(expected.length()){expected.getString(it)},paperDeskTags(n.title+"\n"+paperDeskVisibleBody(n)))}
    }
    @Test fun receiptIsSensitiveToTitleCheckboxAndIdentityButNotUnrelatedViewing(){
        val n=Note("f706a405-6463-47e7-a5b1-e0239695fad0","বাংলা","- [ ] Item",42,checklist=true)
        assertEquals(paperDeskNoteRevision(n),paperDeskNoteRevision(n.copy(viewed=77)))
        assertNotEquals(paperDeskNoteRevision(n),paperDeskNoteRevision(n.copy(title="Other")))
        assertNotEquals(paperDeskNoteRevision(n),paperDeskNoteRevision(n.copy(body="- [x] Item")))
        assertNotEquals(paperDeskNoteRevision(n),paperDeskNoteRevision(n.copy(checklistRows=PaperChecklistRows.migrate(n))))
        assertEquals(listOf("#hello","#কাজ"),paperDeskTags("body#unrelated #Hello #কাজ #HELLO"))
    }
}
