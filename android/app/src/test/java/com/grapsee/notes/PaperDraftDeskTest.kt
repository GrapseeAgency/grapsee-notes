package com.grapsee.notes

import java.nio.file.Files
import java.nio.file.Path
import java.util.UUID
import org.junit.Assert.*
import org.junit.Test

class PaperDraftDeskTest{
    private val empty=NotebookSnapshot(emptyList(),emptyList())
    private fun draft(body:String="Actual draft body")=Draft(null,"Synthetic title",body)
    private fun fixture(block:(DraftFileStore,DraftFileStore,Path,Path,Path)->Unit){
        val dir=Files.createTempDirectory("paper-draft-desk")
        try{
            val explicit=dir.resolve("explicit.json");val media=dir.resolve("media.json")
            block(DraftFileStore(explicit),DraftFileStore(media),explicit,media,dir)
        }finally{Files.walk(dir).use{it.sorted(Comparator.reverseOrder()).forEach(Files::deleteIfExists)}}
    }
    @Test fun genuineEmptySlotsPermitNewWithoutCreatingAnything(){
        fixture{e,m,ep,mp,_->
            val actual=e.inspectDraftDesk(m)
            assertEquals(DraftDeskCheckpoint.Missing,actual.explicit);assertEquals(DraftDeskCheckpoint.Missing,actual.media)
            assertTrue(observeDraftDesk(actual,empty).canStartNew)
            assertFalse(observeDraftDesk(actual,null).canStartNew)
            assertFalse(Files.exists(ep));assertFalse(Files.exists(mp))
        }
    }
    @Test fun actualDistinctMediaMustBeReviewedBeforeExplicitResumeAndNeverMerge(){
        fixture{e,m,ep,mp,_->
            val a=draft("Explicit saved body");val b=draft("Independent media body")
            val ticket=MediaHandoffTicket(UUID.randomUUID().toString(),b.draftId,"picker")
            val record=MediaHandoffRecord(b,ticket)
            e.writeExpected(null,a);m.writeHandoffExpected(null,record)
            val eb=Files.readAllBytes(ep);val mb=Files.readAllBytes(mp)
            val actual=e.inspectDraftDesk(m)
            assertEquals(listOf(DraftDeskSource.Explicit,DraftDeskSource.Media),actual.choices.map{it.source})
            assertEquals(a,actual.explicit.available());assertEquals(record,actual.media.available())
            assertEquals(ticket,actual.choice(DraftDeskSource.Media)?.mediaTicket)
            assertFalse(observeDraftDesk(actual,empty).canResumeExplicit(DraftDeskSource.Explicit))
            assertFalse(observeDraftDesk(actual,empty).canStartNew)
            assertArrayEquals(eb,Files.readAllBytes(ep));assertArrayEquals(mb,Files.readAllBytes(mp))
        }
    }
    @Test fun exactDuplicateMediaMayBeReviewedButDifferentLaterSameIdBlocks(){
        fixture{e,m,ep,mp,_->
            val a=draft()
            val ticket=MediaHandoffTicket(UUID.randomUUID().toString(),a.draftId,"picker")
            e.writeExpected(null,a);m.writeHandoffExpected(null,MediaHandoffRecord(a,ticket))
            val before=observeDraftDesk(e.inspectDraftDesk(m),empty);assertTrue(before.canResumeExplicit(DraftDeskSource.Explicit))
            val bytes=Files.readAllBytes(ep);val old=requireNotNull(m.loadHandoff())
            val shown=DraftDeskRead.Ready(before);val owner=Any()
            val later=old.copy(draft=a.copy(body="New ordinary text under same draft ID"))
            m.writeHandoffExpected(old,later)
            val after=observeDraftDesk(e.inspectDraftDesk(m),empty)
            assertFalse(after.canResumeExplicit(DraftDeskSource.Explicit))
            assertFalse(draftDeskRequestCurrent(shown,shown,owner,owner,true,DraftDeskSource.Explicit,DraftDeskSource.Explicit,after))
            assertArrayEquals(bytes,Files.readAllBytes(ep));assertEquals(later,m.loadHandoff());assertTrue(Files.exists(mp))
        }
    }
    @Test fun actualCommittedCopyIsNotAnotherUnsavedDraftAndNoReadRemovesBytes(){
        fixture{e,m,ep,mp,dir->
            val a=draft("Actually committed body");e.writeExpected(null,a)
            m.writeHandoffExpected(null,MediaHandoffRecord(a,MediaHandoffTicket(UUID.randomUUID().toString(),a.draftId,"picker")))
            val store=Notebook(dir.resolve("notes.json"))
            val durable=store.commitDraft(store.snapshot(),a)
            val original=Files.readAllBytes(dir.resolve("notes.json"));val eb=Files.readAllBytes(ep);val mb=Files.readAllBytes(mp)
            val actual=observeDraftDesk(e.inspectDraftDesk(m),durable)
            assertEquals(setOf(DraftDeskSource.Explicit,DraftDeskSource.Media),actual.alreadyCommitted)
            assertFalse(actual.canStartNew);assertFalse(actual.canResumeExplicit(DraftDeskSource.Explicit))
            assertArrayEquals(original,Files.readAllBytes(dir.resolve("notes.json")));assertArrayEquals(eb,Files.readAllBytes(ep));assertArrayEquals(mb,Files.readAllBytes(mp))
        }
    }
    @Test fun actualUnreadableExplicitIsNotAbsenceAndValidMediaStillVisible(){
        fixture{e,m,ep,mp,_->
            val corrupted="not a valid checkpoint".toByteArray();Files.write(ep,corrupted)
            val b=draft();val r=MediaHandoffRecord(b,MediaHandoffTicket(UUID.randomUUID().toString(),b.draftId,"picker"))
            m.writeHandoffExpected(null,r);val bytes=Files.readAllBytes(mp)
            val observed=observeDraftDesk(e.inspectDraftDesk(m),empty)
            assertTrue(observed.needsAttention);assertEquals(DraftDeskCheckpoint.Unreadable,observed.snapshot.explicit)
            assertEquals(r,observed.snapshot.media.available());assertFalse(observed.canStartNew);assertFalse(observed.canResumeExplicit(DraftDeskSource.Explicit))
            assertArrayEquals(corrupted,Files.readAllBytes(ep));assertArrayEquals(bytes,Files.readAllBytes(mp))
        }
    }
    @Test fun initialUnownedReadActuallyObservesLaterOwnerAndCurrentReceipt(){
        val scope=DraftDeskObservableOwner();val config=DraftDeskObservableOwner();val route=Any();val other=Any()
        val receipt=androidx.compose.runtime.mutableStateOf<DraftDeskRead>(DraftDeskRead.Idle)
        val ready=DraftDeskRead.Ready(observeDraftDesk(DraftDeskSnapshot(DraftDeskCheckpoint.Missing,DraftDeskCheckpoint.Missing),empty))
        val observer=androidx.compose.runtime.snapshots.SnapshotStateObserver{it()}
        val readToken=Any();val configToken=Any();var readInvalidations=0;var configInvalidations=0
        fun read()=if(scope.matches(route,route))receipt.value else DraftDeskRead.Idle
        observer.start()
        try{
            observer.observeReads(readToken,{readInvalidations++}){assertSame(DraftDeskRead.Idle,read())}
            observer.observeReads(configToken,{configInvalidations++}){assertFalse(config.matches(route,route))}
            scope.value=route;receipt.value=ready;config.value=route
            androidx.compose.runtime.snapshots.Snapshot.sendApplyNotifications()
            assertTrue("An actual initially unowned native read must invalidate",readInvalidations>0)
            assertTrue(configInvalidations>0)
            observer.observeReads(readToken,{readInvalidations++}){assertSame(ready,read());assertTrue(ready.observation.canStartNew)}
            assertTrue(config.matches(route,route))
            val before=readInvalidations;receipt.value=DraftDeskRead.Loading
            androidx.compose.runtime.snapshots.Snapshot.sendApplyNotifications()
            assertTrue("The actual current receipt remains observed",readInvalidations>before)
            scope.value=other;config.value=other
            androidx.compose.runtime.snapshots.Snapshot.sendApplyNotifications()
            assertSame(DraftDeskRead.Idle,read());assertFalse(config.matches(route,route));assertFalse(scope.matches(other,route))
        }finally{observer.stop();observer.clear()}
    }

    @Test fun currentRenderedReadRouteSelectionAndPrivacyAreNotReusable(){
        val d=draft();val snapshot=DraftDeskSnapshot(DraftDeskCheckpoint.Available(d),DraftDeskCheckpoint.Missing)
        val actual=observeDraftDesk(snapshot,empty);val a=DraftDeskRead.Ready(actual);val b=DraftDeskRead.Ready(actual);val owner=Any()
        assertTrue(draftDeskRequestCurrent(a,a,owner,owner,true,DraftDeskSource.Explicit,DraftDeskSource.Explicit,actual))
        assertFalse(draftDeskRequestCurrent(a,b,owner,owner,true,DraftDeskSource.Explicit,DraftDeskSource.Explicit,actual))
        assertFalse(draftDeskRequestCurrent(a,a,owner,Any(),true,DraftDeskSource.Explicit,DraftDeskSource.Explicit,actual))
        assertFalse(draftDeskRequestCurrent(a,a,owner,owner,false,DraftDeskSource.Explicit,DraftDeskSource.Explicit,actual))
        assertFalse(draftDeskRequestCurrent(a,a,owner,owner,true,DraftDeskSource.Explicit,DraftDeskSource.Media,actual))
        assertFalse(draftDeskRequestCurrent(a,a,owner,owner,true,DraftDeskSource.Explicit,DraftDeskSource.Explicit,observeDraftDesk(snapshot,null)))
        assertFalse(draftDeskPreviewEnabled(null));assertFalse(draftDeskPreviewEnabled("true"));assertFalse(draftDeskPreviewEnabled(1))
        assertTrue(draftDeskPreviewEnabled(true))
    }
    @Test fun actualVisibleWordsUnicodeCharactersAndBoundedUnbrokenPreview(){
        val body="A e\u0301 👩‍👩‍👧‍👦"
        val measured=draftDeskMetrics(draft(body))
        assertEquals(2,measured.words);assertEquals(5,measured.characters);assertEquals(body,measured.preview)
        assertEquals(2,draftDeskMetrics(draft("বাংলা বসন্ত")).words)
        assertEquals(1,draftDeskMetrics(draft("東京")).words)
        assertEquals(2,draftDeskMetrics(draft("猫。犬")).words)
        assertEquals(0,draftDeskMetrics(draft("🪴 !!!")).words)
        assertEquals(4,draftDeskMetrics(draft("Blue paper\nCafé garden")).words)
        val checklist=draft("- [ ] one\n- [x] two\nক্"+"ষ").copy(checklist=true)
        val checklistMetrics=draftDeskMetrics(checklist)
        assertEquals("one\ntwo\nক্ষ",draftDeskVisibleBody(checklist));assertEquals(3,checklistMetrics.words);assertEquals(9,checklistMetrics.characters)
        val long=draft("a".repeat(159)+"👩‍👩‍👧‍👦"+"b")
        val metric=draftDeskMetrics(long);assertEquals(161,metric.characters);assertEquals("a".repeat(159)+"…",metric.preview)
        val giant=draft("a"+"\u0301".repeat(200));assertEquals(1,draftDeskMetrics(giant).characters);assertEquals("",draftDeskMetrics(giant).preview)
    }
    @Test fun actualRouteStorageRoundtripAndOriginalThemeFallback(){
        assertEquals(ExpandedDestination.DraftDesk,ExpandedDestination.restoreValue(ExpandedDestination.DraftDesk.saveValue()))
        assertTrue(useNativePaperExpandedRoute(true,ExpandedDestination.DraftDesk))
        assertTrue(useNativePaperExpandedRoute(false,ExpandedDestination.DraftDesk))
    }
}
