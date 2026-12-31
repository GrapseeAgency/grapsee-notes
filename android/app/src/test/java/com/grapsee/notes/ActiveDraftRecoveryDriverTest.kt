package com.grapsee.notes

import java.nio.file.Files
import java.util.UUID
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ActiveDraftRecoveryDriverTest {
    @get:Rule val temporary=TemporaryFolder()
    private val dir get()=temporary.root.toPath()
    private fun id()=UUID.randomUUID().toString()
    private val explicit get()=DraftFileStore(dir.resolve("explicit.json"))
    private val media get()=DraftFileStore(dir.resolve("media.json"))
    private fun store(limit:Int=ACTIVE_DRAFT_RECOVERY_MAX_BYTES)=ActiveDraftRecoveryStore(dir.resolve("recovery.json"),limit)
    private fun driver(draft:Draft,limit:Int=ACTIVE_DRAFT_RECOVERY_MAX_BYTES)=ActiveDraftRecoveryDriver(store(limit),explicit,media,draft.draftId)
    private fun makeMedia(draft:Draft)=MediaHandoffRecord(draft,MediaHandoffTicket(id(),draft.draftId,"picker"))

    @Test fun freshExactActiveRecoveryReadCannotReuseDeskReviewActionKey() {
        val a=Draft(null,"Actual interrupted writing","Latest")
        val stored=driver(a).checkpoint(a,null,null).record!!
        val previous=ActiveRecoveryRead.Available(stored,ActiveDraftRecoveryBaseStatus.EDITABLE,true,true)
        val reread=previous.copy()
        assertEquals(previous,reread);assertNotSame(previous,reread)
        val owner=Any();val desk=DraftDeskRead.Ready(DraftDeskObservation(
            DraftDeskSnapshot(DraftDeskCheckpoint.Missing,DraftDeskCheckpoint.Missing),true,emptySet()))
        val shown=DraftDeskActionIncarnation(owner,desk,null,previous)
        assertEquals(shown,DraftDeskActionIncarnation(owner,desk,null,previous))
        assertNotEquals(shown,DraftDeskActionIncarnation(owner,desk,null,reread))
        assertNotEquals(shown,DraftDeskActionIncarnation(owner,desk,null,ActiveRecoveryRead.Missing))
        assertEquals(stored,store().load())
    }

    @Test fun actualComposeActiveReadRetainsFreshEqualRecordReferenceForCurrentModal() {
        val draft=Draft(null,"Real interrupted writing","Exact latest text")
        val record=driver(draft).checkpoint(draft,null,null).record!!
        val raw=Files.readAllBytes(dir.resolve("recovery.json"))
        val state=activeRecoveryReadState()
        assertSame(ActiveRecoveryRead.Loading,state.value)
        val old=ActiveRecoveryRead.Available(record,ActiveDraftRecoveryBaseStatus.EDITABLE,true,true)
        state.value=old
        val previous=ActiveRecoveryPrompt(state.value)
        // A real reread of unchanged durable bytes creates equal metadata
        // and a different actual reference: this is precisely the Desk
        // Review -> new current modal authorization path.
        val reread=ActiveRecoveryRead.Available(store().load()!!,ActiveDraftRecoveryBaseStatus.EDITABLE,true,true)
        assertEquals(old,reread);assertNotSame(old,reread);assertNotSame(old.record,reread.record)
        // Actual Compose default structural policy reproduces the former
        // live no-op: it keeps the old equal-read identity.
        val former=androidx.compose.runtime.mutableStateOf<ActiveRecoveryRead>(old)
        former.value=reread
        assertSame(old,former.value);assertNotSame(ActiveRecoveryPrompt(reread).shown,former.value)
        state.value=reread
        val current=ActiveRecoveryPrompt(reread)
        assertSame(reread,state.value);assertSame(current.shown,state.value)
        assertNotSame(previous.shown,state.value)
        assertTrue(reread.canResume)
        assertArrayEquals(raw,Files.readAllBytes(dir.resolve("recovery.json")))
        // A separately displayed already-committed record is also a new
        // exact request; it must remain review/discard only, never Resume.
        val committed=reread.copy(notebookStatus=ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED)
        state.value=committed
        val committedReread=committed.copy()
        assertEquals(committed,committedReread);assertNotSame(committed,committedReread)
        state.value=committedReread
        val review=ActiveRecoveryPrompt(committedReread)
        assertSame(review.shown,state.value);assertNotSame(committed,state.value);assertFalse(committedReread.canResume)
        assertArrayEquals(raw,Files.readAllBytes(dir.resolve("recovery.json")))
    }

    @Test fun closingAndReopeningSameExactSavedCheckpointHasNewModalOwner() {
        val scope=SavedCheckpointReviewScope();val route=Any()
        assertFalse(scope.visible);assertNull(scope.token)
        scope.setVisible(true);val first=scope.token!!
        assertTrue(scope.matches(first,route,route));scope.setVisible(true);assertSame(first,scope.token)
        scope.setVisible(false);assertFalse(scope.visible);assertFalse(scope.matches(first,route,route))
        scope.setVisible(true);val current=scope.token!!
        assertNotSame(first,current);assertFalse(scope.matches(first,route,route))
        assertFalse(scope.matches(current,route,Any()));assertTrue(scope.matches(current,route,route))
    }

    @Test fun actualCommittedDuplicateCopiesNeverResumeAsUnsavedAndRemainByteExact() {
        val book=Notebook(dir.resolve("book.json"))
        val a=Draft(null,"Saved note","Exact portable writing")
        explicit.writeExpected(null,a)
        val pending=makeMedia(a);media.writeHandoffExpected(null,pending)
        val owner=driver(a);val journal=owner.checkpoint(a,a,pending).record!!
        val actual=book.commitDraft(book.snapshot(),a)
        val paths=listOf("book.json","explicit.json","media.json","recovery.json")
        val before=paths.associateWith{Files.readAllBytes(dir.resolve(it))}
        val observed=explicit.inspectDraftDesk(media)
        val both=savedCheckpointResumeSelection(actual.notes,observed.explicit.available(),observed.media.available(),false,false)
        assertTrue(both.needsReview);assertTrue(both.explicitCommitted);assertTrue(both.mediaCommitted)
        assertTrue(both.discardTargetsCommitted);assertNull(both.resume)
        assertEquals(ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED,journal.baseStatus(actual))
        paths.forEach{assertArrayEquals(before.getValue(it),Files.readAllBytes(dir.resolve(it)))}
        val newer=pending.copy(draft=a.copy(body="Actual separately interrupted writing"))
        media.writeHandoffExpected(pending,newer)
        val distinct=savedCheckpointResumeSelection(book.snapshot().notes,explicit.load(),media.loadHandoff(),false,false)
        assertTrue(distinct.explicitCommitted);assertFalse(distinct.mediaCommitted)
        assertEquals(newer.draft,distinct.resume);assertTrue(distinct.discardTargetsCommitted)
        val unreadable=savedCheckpointResumeSelection(book.snapshot().notes,explicit.load(),media.loadHandoff(),false,true)
        assertTrue(unreadable.explicitCommitted);assertTrue(unreadable.mediaUnreadable);assertNull(unreadable.resume)
        assertEquals(a,explicit.load());assertEquals(newer,media.loadHandoff());assertEquals(journal,store().load())
        assertArrayEquals(before.getValue("book.json"),Files.readAllBytes(dir.resolve("book.json")))
        assertArrayEquals(before.getValue("explicit.json"),Files.readAllBytes(dir.resolve("explicit.json")))
        assertArrayEquals(before.getValue("recovery.json"),Files.readAllBytes(dir.resolve("recovery.json")))
    }

    @Test fun ordinaryLatestAndEarlierUnresolvedSlotNeverOverwrite() {
        val a=Draft(null,"A","Start");val owner=driver(a)
        val first=owner.checkpoint(a,null,null);assertEquals(ActiveRecoveryWriteState.DURABLE,first.state)
        val next=a.copy(body="Latest")
        val latest=owner.checkpoint(next,null,null);assertEquals(next,latest.record!!.draft)
        assertEquals(first.record!!.sequence+1,latest.record.sequence)
        assertEquals(latest,owner.checkpoint(next,null,null))
        val b=Draft(null,"B","Different");val other=driver(b)
        val raw=Files.readAllBytes(dir.resolve("recovery.json"))
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,other.checkpoint(b,null,null).state)
        assertTrue(other.finishOwned());assertArrayEquals(raw,Files.readAllBytes(dir.resolve("recovery.json")))
        assertTrue(owner.finishOwned());assertNull(store().load())
    }

    @Test fun exactOrdinarySavedDraftReopenNeedsNoRedundantJournalButRealEditsRemainProtected() {
        val saved=Draft(null,"Actual saved title","Actual durable writing")
        assertTrue(saved.changed) // Relative to a blank notebook note, not the exact saved copy.
        explicit.writeExpected(null,saved)
        val savedRaw=Files.readAllBytes(dir.resolve("explicit.json"))
        val savedFingerprint=explicit.explicitFingerprint(saved)
        val owner=driver(saved)
        assertEquals(ActiveRecoveryWriteState.UNCHANGED,owner.checkpoint(saved,saved,null).state)
        assertNull(store().load());assertNull(owner.ownedRecord());assertNull(media.loadHandoff())
        assertArrayEquals(savedRaw,Files.readAllBytes(dir.resolve("explicit.json")))

        val latest=saved.copy(body="New actual unsaved writing")
        val protected=owner.checkpoint(latest,saved,null).record!!
        assertEquals(latest,protected.draft);assertEquals(savedFingerprint,protected.explicitBaseFingerprint)
        assertEquals(protected,store().load())
        val undone=owner.checkpoint(saved,saved,null).record!!
        assertEquals(protected.sessionId,undone.sessionId);assertEquals(protected.sequence+1,undone.sequence)
        assertEquals(saved,undone.draft);assertEquals(undone,store().load())

        val journalRaw=Files.readAllBytes(dir.resolve("recovery.json"))
        val newerEditor=driver(saved)
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,newerEditor.checkpoint(saved,saved,null).state)
        assertNull(newerEditor.ownedRecord());assertTrue(newerEditor.finishOwned())
        assertArrayEquals(journalRaw,Files.readAllBytes(dir.resolve("recovery.json")))
        assertTrue(owner.finishOwned());assertNull(store().load())
        val actualReplacement=saved.copy(body="Other exact checkpoint")
        explicit.writeExpected(saved,actualReplacement)
        val replacementRaw=Files.readAllBytes(dir.resolve("explicit.json"))
        assertEquals(ActiveRecoveryWriteState.CHANGED,newerEditor.checkpoint(saved,saved,null).state)
        assertNull(store().load());assertArrayEquals(replacementRaw,Files.readAllBytes(dir.resolve("explicit.json")))
        assertEquals(actualReplacement,explicit.load())
    }

    @Test fun untouchedOrdinaryEditorNeverCreatesJournalAndUndoBaselineReplacesOlderContent() {
        val untouched=Draft(null,"","");val owner=driver(untouched)
        assertEquals(ActiveRecoveryWriteState.UNCHANGED,owner.checkpoint(untouched,null,null).state)
        assertNull(store().load())
        val pending=makeMedia(untouched);media.writeHandoffExpected(null,pending)
        assertEquals(ActiveRecoveryWriteState.UNCHANGED,owner.afterDurableMedia(untouched,null,pending).state)
        val canceled=owner.cancelMedia(untouched,null,pending)
        assertEquals(ActiveRecoveryWriteState.UNCHANGED,canceled.write.state);assertNull(canceled.media)
        assertNull(media.loadHandoff());assertNull(store().load())
        val edited=untouched.copy(body="Actual changed text")
        val first=owner.checkpoint(edited,null,null).record!!
        val undone=owner.checkpoint(untouched,null,null).record!!
        assertEquals(first.sessionId,undone.sessionId);assertEquals(first.sequence+1,undone.sequence)
        assertEquals(untouched,undone.draft);assertEquals(undone,store().load())
    }

    @Test fun realSameTokenMediaRewritesRotateOnlyThroughExactDurableBridge() {
        val a=Draft(null,"A","Start");val owner=driver(a)
        val first=owner.checkpoint(a,null,null).record!!
        val picked=a.copy(body="Before picker");val firstMedia=makeMedia(picked);media.writeHandoffExpected(null,firstMedia)
        assertEquals(ActiveRecoveryWriteState.CHANGED,owner.checkpoint(picked,null,firstMedia).state)
        val moved=owner.afterDurableMedia(picked,null,firstMedia).record!!
        assertNotEquals(first.sessionId,moved.sessionId);assertEquals(firstMedia.ticket.token,moved.mediaBaseToken)
        val file=NoteAttachment(id(),"Selected local","image/png",24,"content://fixture/actual")
        val withFile=picked.copy(attachments=listOf(file));val secondMedia=firstMedia.copy(draft=withFile)
        media.writeHandoffExpected(firstMedia,secondMedia)
        assertEquals(ActiveRecoveryWriteState.CHANGED,owner.afterDurableMedia(picked,null,secondMedia).state)
        val secured=owner.afterDurableMedia(withFile,null,secondMedia).record!!
        assertEquals(moved.mediaBaseToken,secured.mediaBaseToken);assertNotEquals(moved.mediaBaseFingerprint,secured.mediaBaseFingerprint)
        assertEquals(secondMedia,media.loadHandoff());assertEquals(secured,store().load())
        assertThrows(ActiveDraftRecoveryChanged::class.java){store().removeExpected(first)}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store().removeExpected(moved)}
    }

    @Test fun cancelPersistsLatestThenClearsExactCurrentMedia() {
        val a=Draft(null,"A","Start");val owner=driver(a)
        owner.checkpoint(a,null,null)
        val pending=makeMedia(a);media.writeHandoffExpected(null,pending)
        val previous=owner.afterDurableMedia(a,null,pending).record!!
        val latest=a.copy(body="Latest ordinary edits after return")
        val result=owner.cancelMedia(latest,null,pending)
        assertEquals(ActiveRecoveryWriteState.DURABLE,result.write.state);assertTrue(result.mediaKnown);assertNull(result.media)
        assertNull(media.loadHandoff());assertEquals(latest,store().load()!!.draft)
        assertNull(store().load()!!.mediaBaseToken);assertNull(store().load()!!.mediaBaseFingerprint)
        assertNotEquals(previous.sessionId,store().load()!!.sessionId)
    }

    @Test fun canceledMediaRetainedWhenIndependentJournalSlotOccupiedOrWriteFails() {
        val a=Draft(null,"A","Earlier");val earlier=driver(a);val saved=earlier.checkpoint(a,null,null).record!!
        val aRaw=Files.readAllBytes(dir.resolve("recovery.json"))
        val b=Draft(null,"B","Picker");val other=driver(b);val pending=makeMedia(b);media.writeHandoffExpected(null,pending)
        val latest=b.copy(body="Latest B")
        val blocked=other.cancelMedia(latest,null,pending)
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,blocked.write.state);assertEquals(latest,blocked.media!!.draft)
        assertEquals(blocked.media,media.loadHandoff());assertArrayEquals(aRaw,Files.readAllBytes(dir.resolve("recovery.json")))
        // The real ordinary debounce after Cancel rereads the exact retained
        // B media and finds earlier A occupied. Its truthful kept status must
        // not regress merely because later live edits have not yet been saved.
        val kept=requireNotNull(blocked.media);val rawMedia=Files.readAllBytes(dir.resolve("media.json"))
        val settled=other.checkpoint(latest,null,kept)
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,settled.state)
        assertTrue(verifiedOccupiedMediaKept(settled,latest,kept))
        val later=latest.copy(body="Actual later B typing")
        val waiting=other.checkpoint(later,null,kept)
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,waiting.state)
        assertTrue(verifiedOccupiedMediaKept(waiting,later,kept))
        assertFalse(verifiedOccupiedMediaKept(waiting,a,kept))
        assertFalse(verifiedOccupiedMediaKept(waiting,later,null))
        val actualChanged=other.checkpoint(later,null,pending)
        assertEquals(ActiveRecoveryWriteState.CHANGED,actualChanged.state)
        assertFalse(verifiedOccupiedMediaKept(actualChanged,later,pending))
        assertFalse(verifiedOccupiedMediaKept(ActiveRecoveryWrite(ActiveRecoveryWriteState.FAILED),later,kept))
        assertArrayEquals(rawMedia,Files.readAllBytes(dir.resolve("media.json")))
        assertArrayEquals(aRaw,Files.readAllBytes(dir.resolve("recovery.json")))
        assertEquals(saved,store().load());assertTrue(earlier.finishOwned());media.removeHandoffExpected(blocked.media)
        val limited=driver(b,4096);val old=limited.checkpoint(b,null,null);assertEquals(ActiveRecoveryWriteState.DURABLE,old.state)
        media.writeHandoffExpected(null,pending);limited.afterDurableMedia(b,null,pending)
        val tooLarge=b.copy(body="x".repeat(30_000))
        val failed=limited.cancelMedia(tooLarge,null,pending)
        assertEquals(ActiveRecoveryWriteState.FAILED,failed.write.state);assertTrue(failed.mediaKnown)
        assertEquals(tooLarge,failed.media!!.draft);assertEquals(failed.media,media.loadHandoff())
    }

    @Test fun newerSameIdJournalClaimProtectsItsActualMediaBaseFromOlderEditor() {
        val book=Notebook(dir.resolve("book.json"));val a=Draft(null,"A","Actual writing");val older=driver(a)
        val pending=makeMedia(a);media.writeHandoffExpected(null,pending)
        val first=older.afterDurableMedia(a,null,pending).record!!
        val newer=ActiveDraftRecoveryDriver.claim(store(),explicit,media,first,null,pending,book.snapshot())
        val claimed=newer.ownedRecord()!!
        val rawMedia=Files.readAllBytes(dir.resolve("media.json"));val rawJournal=Files.readAllBytes(dir.resolve("recovery.json"))
        assertThrows(ActiveDraftRecoveryChanged::class.java){
            explicit.guardActiveRecoveryMutation(store(),first,setOf(a.draftId),true){media.removeHandoffExpected(pending)}
        }
        val stale=older.cancelMedia(a.copy(body="Late older editor text"),null,pending)
        assertEquals(ActiveRecoveryWriteState.OCCUPIED,stale.write.state);assertEquals(pending,stale.media)
        assertArrayEquals(rawMedia,Files.readAllBytes(dir.resolve("media.json")))
        assertArrayEquals(rawJournal,Files.readAllBytes(dir.resolve("recovery.json")));assertEquals(claimed,store().load())
        val unrelated=Draft(null,"B","Unrelated new note")
        explicit.guardActiveRecoveryMutation(store(),null,setOf(unrelated.draftId),false){explicit.writeExpected(null,unrelated)}
        assertEquals(unrelated,explicit.load());assertEquals(pending,media.loadHandoff());assertEquals(claimed,store().load())
        Files.write(dir.resolve("recovery.json"),byteArrayOf(0))
        assertThrows(ActiveDraftRecoveryChanged::class.java){
            explicit.guardActiveRecoveryMutation(store(),null,setOf(a.draftId),true){media.removeHandoffExpected(pending)}
        }
        assertEquals(pending,media.loadHandoff());assertArrayEquals(byteArrayOf(0),Files.readAllBytes(dir.resolve("recovery.json")))
    }

    @Test fun postClaimRelinquishPreservesActualClaimAndRejectsOldOwner() {
        val book=Notebook(dir.resolve("book.json"));val a=Draft(null,"A","Latest");val owner=driver(a)
        val old=owner.checkpoint(a,null,null).record!!
        val resumed=ActiveDraftRecoveryDriver.claim(store(),explicit,media,old,null,null,book.snapshot())
        val claimed=resumed.ownedRecord()!!;assertNotEquals(old.sessionId,claimed.sessionId)
        assertEquals(a,claimed.draft);assertFalse(owner.finishOwned())
        resumed.relinquish();assertEquals(claimed,store().load())
        assertTrue(resumed.finishOwned());assertEquals(claimed,store().load())
    }
}
