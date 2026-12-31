package com.grapsee.notes

import java.nio.file.Files
import java.util.UUID
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ActiveDraftRecoveryStoreTest {
    @get:Rule val temporary=TemporaryFolder()
    private val dir get()=temporary.root.toPath()
    private fun id()=UUID.randomUUID().toString()
    private fun journal(maximum:Int=ACTIVE_DRAFT_RECOVERY_MAX_BYTES)=ActiveDraftRecoveryStore(dir.resolve("editor-active-recovery.json"),maximum)
    private fun refused(action:()->Unit){try{action();fail("Expected exact recovery rejection")}catch(_:Exception){}}

    @Test fun activeJournalIsNotAnExplicitDraftMediaCheckpointOrCommittedNote(){
        val book=Notebook(dir.resolve("book.json"))
        val note=book.saveSnapshot(book.snapshot(),null,"Original","Saved")
        val explicitPath=dir.resolve("saved-draft.json");val mediaPath=dir.resolve("media.json")
        val explicit=DraftFileStore(explicitPath);val media=DraftFileStore(mediaPath)
        val savedDraft=Draft(null,"Existing explicit","Keep")
        explicit.writeExpected(null,savedDraft)
        val pending=MediaHandoffRecord(savedDraft,MediaHandoffTicket(id(),savedDraft.draftId,"picker"))
        media.writeHandoffExpected(null,pending)
        val eb=Files.readAllBytes(explicitPath);val mb=Files.readAllBytes(mediaPath)
        val nb=Files.readAllBytes(dir.resolve("book.json"))
        val store=journal()
        assertNull(store.load())
        val draft=Draft(note.notes.single(),"Unsaved","Actual changed বাংলা 🪴")
        val base=explicit.withActiveRecoveryBase(media,savedDraft,pending){it}
        val first=ActiveDraftRecovery(id(),1,draft,base.explicitFingerprint,base.mediaToken,base.mediaFingerprint)
        store.writeExpected(null,first)
        assertEquals(first,journal().load());assertEquals(ActiveDraftRecoveryBaseStatus.EDITABLE,first.baseStatus(book.snapshot()))
        assertArrayEquals(nb,Files.readAllBytes(dir.resolve("book.json")))
        assertArrayEquals(eb,Files.readAllBytes(explicitPath));assertArrayEquals(mb,Files.readAllBytes(mediaPath))
        val changed=first.copy(sequence=2,draft=draft.copy(body="Latest"))
        store.writeExpected(first,changed)
        assertEquals(changed,journal().load())
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=3))}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(null,ActiveDraftRecovery(id(),1,Draft(null,"Different","No")))}
        val claimed=journal().claimExpected(changed,id())
        assertEquals(changed.draft,claimed.draft);assertEquals(2L,claimed.sequence)
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.removeExpected(changed)}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(claimed,claimed.copy(sequence=2))}
        val latest=claimed.copy(sequence=3,draft=claimed.draft.copy(body="Final before actual Save"))
        store.writeExpected(claimed,latest)
        val committed=book.commitDraft(note,latest.draft)
        assertEquals(ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED,latest.baseStatus(committed))
        assertEquals(latest,journal().load())
        store.removeExpected(latest);assertNull(journal().load())
        assertEquals(committed,book.snapshot())
        assertArrayEquals(eb,Files.readAllBytes(explicitPath));assertArrayEquals(mb,Files.readAllBytes(mediaPath))
    }

    @Test fun actualOriginalBaseConflictAndViewOnlyReopenAreDifferent(){
        val book=Notebook(dir.resolve("book.json"));val initial=book.saveSnapshot(book.snapshot(),null,"Note","Original")
        val original=initial.notes.single()
        val entry=ActiveDraftRecovery(id(),1,Draft(original,"Changed","Unsaved"))
        val view=book.markViewed(initial,original.id,1234)
        assertEquals(ActiveDraftRecoveryBaseStatus.EDITABLE,entry.baseStatus(view))
        val changed=book.saveSnapshot(view,original.id,"Other writer","Changed")
        assertEquals(ActiveDraftRecoveryBaseStatus.CONFLICT,entry.baseStatus(changed))
        val store=journal();store.writeExpected(null,entry)
        assertEquals(entry,journal().load())
        assertThrows(NotebookChanged::class.java){book.commitDraft(changed,entry.draft)}
        val trash=book.moveToTrash(changed,original.id)
        assertEquals(ActiveDraftRecoveryBaseStatus.CONFLICT,entry.baseStatus(trash))
        assertEquals(entry,journal().load())
    }

    @Test fun failedOrOverLimitJournalWritePreservesLastCheckpointAndNoGrantIsReleased(){
        val path=dir.resolve("editor-active-recovery.json")
        val actual=NoteAttachment(id(),"Selected locally","image/png",24,"content://fixture/exact")
        val first=ActiveDraftRecovery(id(),1,Draft(null,"Keep","Actual",attachments=listOf(actual)))
        val store=journal(8192);store.writeExpected(null,first)
        val raw=Files.readAllBytes(path)
        refused{store.writeExpected(first,first.copy(sequence=2,draft=first.draft.copy(body="x".repeat(30_000))))}
        refused{store.writeExpected(first,first.copy(sequence=2,draft=first.draft.copy(title="bad "+0xd800.toChar())))}
        assertArrayEquals(raw,Files.readAllBytes(path));assertEquals(first,journal(8192).load())
        var released=0
        assertFalse(store.releaseIfUnreferenced(actual.uri){released++})
        assertEquals(0,released)
        assertTrue(store.releaseIfUnreferenced("content://fixture/unrelated"){released++})
        assertEquals(1,released)
        val corrupt=raw+byteArrayOf(0)
        Files.write(path,corrupt)
        refused{store.load()};refused{store.writeExpected(null,first)};refused{store.removeExpected(first)}
        assertFalse(store.releaseIfUnreferenced("content://fixture/unrelated"){released++})
        assertEquals(1,released);assertArrayEquals(corrupt,Files.readAllBytes(path))
        Files.write(path,raw)
        store.removeExpected(first)
        assertTrue(store.releaseIfUnreferenced(actual.uri){released++})
        assertEquals(2,released)
    }

    @Test fun activeJournalUsesExactCurrentStickerDraftCodecAndRetainsOriginalArt(){
        val art=NoteStickerArt.fromPng("fixture:rgba","Pixel test",java.util.Base64.getDecoder().decode(
            "iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="),2,3)
        val path=dir.resolve("book.json");val book=Notebook(path)
        val first=Draft(null,""," ").addSticker(art)!!
        val saved=book.commitDraft(book.snapshot(),first)
        val original=saved.notes.single();val editor=Draft(original,original.title,original.body)
        val placement=editor.stickers.single();val moved=placement.moved(.7,.8,.3,35.0)!!
        val changed=editor.replaceSticker(placement,moved)!!.addSticker(art)!!
        val store=journal();val journalPath=dir.resolve("editor-active-recovery.json")
        val record=ActiveDraftRecovery(id(),1,changed)
        val rawBook=Files.readAllBytes(path)
        store.writeExpected(null,record)
        assertEquals(record,journal().load())
        val json=strictLocalJsonObject(Files.readAllBytes(journalPath)).getJSONObject("draft")
        assertEquals(9,json.getInt("version"));assertTrue(json.has("stickerPlacements"));assertTrue(json.getJSONObject("original").has("stickerPlacements"))
        assertEquals(listOf(placement),record.draft.original!!.stickers)
        assertArrayEquals(art.bytes(),record.draft.stickers.first{it.id==placement.id}.art.bytes())
        assertArrayEquals(rawBook,Files.readAllBytes(path))
        assertEquals(ActiveDraftRecoveryBaseStatus.EDITABLE,record.baseStatus(book.snapshot()))
        val committed=book.commitDraft(saved,record.draft)
        assertEquals(changed.stickers,committed.notes.single().stickers)
        assertEquals(ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED,record.baseStatus(committed))
        store.removeExpected(record);assertNull(store.load());assertEquals(committed,book.snapshot())
    }

    @Test fun replacingActualMediaWithSameTicketCannotMasqueradeAsTheJournalBase(){
        val explicit=DraftFileStore(dir.resolve("saved-draft.json"));val mediaPath=dir.resolve("media.json")
        val media=DraftFileStore(mediaPath);val draft=Draft(null,"Existing","Text")
        val ticket=MediaHandoffTicket(id(),draft.draftId,"picker")
        val old=MediaHandoffRecord(draft,ticket);media.writeHandoffExpected(null,old)
        val base=explicit.withActiveRecoveryBase(media,null,old){it}
        val journal=journal();val record=ActiveDraftRecovery(id(),1,draft,base.explicitFingerprint,base.mediaToken,base.mediaFingerprint)
        journal.writeExpected(null,record);assertTrue(record.matchesCheckpointBase(base))
        val file=NoteAttachment(id(),"Selected image","image/png",24,"content://fixture/new")
        val next=old.copy(draft=draft.copy(attachments=listOf(file)))
        media.writeHandoffExpected(old,next)
        val newer=explicit.withActiveRecoveryBase(media,null,next){it}
        assertEquals(base.mediaToken,newer.mediaToken);assertNotEquals(base.mediaFingerprint,newer.mediaFingerprint)
        assertFalse(record.matchesCheckpointBase(newer));assertEquals(record,journal.load())
        assertThrows(DraftCheckpointChanged::class.java){explicit.withActiveRecoveryBase(media,null,old){fail("Stale media base")}}
        assertThrows(ActiveDraftRecoveryChanged::class.java){journal.writeExpected(record,record.copy(sequence=2,mediaBaseFingerprint=newer.mediaFingerprint))}
        assertEquals(next,media.loadHandoff());assertEquals(record,journal.load())
        // Legacy journal bytes are still readable, but a same-token-only record
        // cannot claim a current owner or overwrite the durable newer media.
        val journalPath=dir.resolve("editor-active-recovery.json")
        val legacy=strictLocalJsonObject(Files.readAllBytes(journalPath)).put("version",1).apply{remove("mediaBaseFingerprint")}
        Files.write(journalPath,strictLocalJsonBytes(legacy));val oldRecord=journal.load()!!
        assertEquals(ticket.token,oldRecord.mediaBaseToken);assertFalse(oldRecord.hasExactMediaBase)
        assertFalse(oldRecord.matchesCheckpointBase(newer));val unchanged=Files.readAllBytes(journalPath)
        assertThrows(ActiveDraftRecoveryChanged::class.java){journal.claimExpected(oldRecord,id())}
        assertArrayEquals(unchanged,Files.readAllBytes(journalPath));assertEquals(next,media.loadHandoff())
        journal.removeExpected(oldRecord);assertNull(journal.load());assertEquals(next,media.loadHandoff())
    }

    @Test fun activeJournalCannotSwitchSelectedIdentityOrBaseInsideOneSession(){
        val store=journal();val draft=Draft(null,"First","Content")
        val first=ActiveDraftRecovery(id(),1,draft,"a".repeat(64),id(),"b".repeat(64))
        store.writeExpected(null,first)
        val raw=Files.readAllBytes(dir.resolve("editor-active-recovery.json"))
        val another=Draft(null,"Other","Content")
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=2,draft=another))}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=2,explicitBaseFingerprint=null))}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=2,mediaBaseToken=null,mediaBaseFingerprint=null))}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=2,mediaBaseFingerprint="c".repeat(64)))}
        assertThrows(ActiveDraftRecoveryChanged::class.java){store.writeExpected(first,first.copy(sequence=2,sessionId=id()))}
        assertArrayEquals(raw,Files.readAllBytes(dir.resolve("editor-active-recovery.json")))
        store.removeExpected(first)
        assertNull(store.load())
    }
}
