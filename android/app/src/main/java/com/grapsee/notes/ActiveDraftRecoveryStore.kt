package com.grapsee.notes

import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.WRITE
import java.util.UUID
import org.json.JSONObject

internal const val ACTIVE_DRAFT_RECOVERY_MAX_BYTES=64*1024*1024

/** One private recovery slot, never a committed note and never an explicit
 * saved draft/media checkpoint. A live session owns monotonic writes only. */
internal data class ActiveDraftRecovery(
    val sessionId:String,
    val sequence:Long,
    val draft:Draft,
    val explicitBaseFingerprint:String?=null,
    val mediaBaseToken:String?=null,
    val mediaBaseFingerprint:String?=null
) {
    /** A legacy token-only record cannot prove which same-token media bytes
     * were current. Keep it readable for explicit recovery/discard but never
     * let it masquerade as an exact current checkpoint. */
    val hasExactMediaBase:Boolean get()=(mediaBaseToken==null)==(mediaBaseFingerprint==null)
    fun matchesCheckpointBase(base:ActiveDraftCheckpointBase):Boolean=hasExactMediaBase&&
        explicitBaseFingerprint==base.explicitFingerprint&&mediaBaseToken==base.mediaToken&&
        mediaBaseFingerprint==base.mediaFingerprint
    fun baseStatus(snapshot:NotebookSnapshot):ActiveDraftRecoveryBaseStatus {
        if(snapshot.notes.any{committedDraftMatches(it,draft)})return ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED
        val original=draft.original
        val target=original?.id?:draft.draftId
        val current=snapshot.notes.firstOrNull{it.id==target}
        val folderExists=draft.folderId==null||snapshot.folders.any{it.id==draft.folderId}
        val tagsExist=draft.tags.distinct().size==draft.tags.size&&draft.tags.all{id->snapshot.tags.any{it.id==id}}
        if(!folderExists||!tagsExist||snapshot.deletedNotes.any{it.id==target})return ActiveDraftRecoveryBaseStatus.CONFLICT
        if(original==null)return if(current==null)ActiveDraftRecoveryBaseStatus.EDITABLE else ActiveDraftRecoveryBaseStatus.CONFLICT
        return if(current?.copy(viewed=original.viewed)==original)ActiveDraftRecoveryBaseStatus.EDITABLE else ActiveDraftRecoveryBaseStatus.CONFLICT
    }
}
/** Exact current on-disk identities observed together under the real explicit
 * and media writer lock. A token is not a fingerprint of replacement bytes. */
internal data class ActiveDraftCheckpointBase(val explicitFingerprint:String?,val mediaToken:String?,val mediaFingerprint:String?) {
    init{require((mediaToken==null)==(mediaFingerprint==null))}
}
internal enum class ActiveDraftRecoveryBaseStatus { EDITABLE, CONFLICT, ALREADY_COMMITTED }
internal class ActiveDraftRecoveryChanged:IOException("Active recovery copy changed; existing content was kept")

/** Journal writes are serialized with claims/removals. An older async writer
 * cannot overwrite a newer sequence, another editor, explicit Save Draft,
 * or an interrupted media checkpoint. No magic "restore on launch" mutation. */
internal class ActiveDraftRecoveryStore(
    private val path:Path,
    private val maximumBytes:Int=ACTIVE_DRAFT_RECOVERY_MAX_BYTES
) {
    init{require(maximumBytes in 1..ACTIVE_DRAFT_RECOVERY_MAX_BYTES)}
    companion object{private val lock=Any()}

    private fun canonicalUUID(s:String)=runCatching{UUID.fromString(s).toString()==s}.getOrDefault(false)
    private fun validate(record:ActiveDraftRecovery,allowLegacyIncomplete:Boolean=false) {
        require(canonicalUUID(record.sessionId)&&record.sequence>0&&canonicalUUID(record.draft.draftId))
        require(record.explicitBaseFingerprint?.matches(Regex("[0-9a-f]{64}"))!=false)
        require(record.mediaBaseToken==null||canonicalUUID(record.mediaBaseToken))
        require(record.mediaBaseFingerprint?.matches(Regex("[0-9a-f]{64}"))!=false)
        require(record.hasExactMediaBase||(allowLegacyIncomplete&&record.mediaBaseToken!=null&&record.mediaBaseFingerprint==null))
    }

    private fun decode(bytes:ByteArray):ActiveDraftRecovery {
        val o=strictLocalJsonObject(bytes)
        val keys=setOf("version","sessionId","sequence","draft","explicitBaseFingerprint","mediaBaseToken")
        val version=o.get("version") as? Int?:throw InvalidNotebook()
        if(version !in 1..3||o.keys().asSequence().toSet()!=(if(version>=2)keys+"mediaBaseFingerprint" else keys))throw InvalidNotebook()
        fun text(k:String)=o.get(k) as? String?:throw InvalidNotebook()
        fun optional(k:String)=if(o.isNull(k))null else text(k)
        val sequence=when(val n=o.get("sequence")){is Int->n.toLong();is Long->n;else->throw InvalidNotebook()}
        val (draft,ticket)=DraftCheckpointCodec.decodeDraftObject(o.get("draft") as? JSONObject?:throw InvalidNotebook())
        if(ticket!=null||(version==3)!=(draft.checklistRows!=null||draft.original?.checklistRows!=null))throw InvalidNotebook()
        return ActiveDraftRecovery(text("sessionId"),sequence,draft,optional("explicitBaseFingerprint"),optional("mediaBaseToken"),
            if(version>=2)optional("mediaBaseFingerprint")else null).also{validate(it,allowLegacyIncomplete=version==1)}
    }
    private fun readLocked():ActiveDraftRecovery?=readLocalRegularFile(path,maximumBytes)?.let(::decode)
    fun load():ActiveDraftRecovery?=synchronized(lock){readLocked()}

    /** Obvious lower bound avoids generating a second huge JSON allocation.
     * Exact serialized length still decides the independent recovery cap. */
    private fun preflight(draft:Draft){
        var remaining=maximumBytes
        fun text(value:String?){
            val count=value?.length?:0
            if(count>remaining)throw InvalidNotebook()
            remaining-=count
        }
        fun attachments(values:List<NoteAttachment>){values.forEach{a->text(a.name);text(a.mime);text(a.uri)}}
        fun stickers(values:List<NoteStickerPlacement>){values.forEach{placement->
            text(placement.id);text(placement.art.catalogId);text(placement.art.title)
            text(placement.art.sha256);text(placement.art.data)
        }}
        fun note(value:Note){text(value.title);text(value.body);text(value.legacyTextSource);text(value.customCover?.data)
            attachments(value.attachments);stickers(value.stickers);value.runs.forEach{r->text(r.key);text(r.value)}}
        text(draft.title);text(draft.body);text(draft.initialRichBody);text(draft.legacyTextSource);text(draft.customCover?.data)
        attachments(draft.attachments);stickers(draft.stickers);draft.runs.forEach{r->text(r.key);text(r.value)}
        draft.initialRuns.forEach{r->text(r.key);text(r.value)}
        draft.original?.let(::note)
    }

    private fun replaceLocked(value:ActiveDraftRecovery) {
        validate(value)
        preflight(value.draft)
        val encoded=JSONObject().put("version",if(value.draft.checklistRows!=null||value.draft.original?.checklistRows!=null)3 else 2).put("sessionId",value.sessionId).put("sequence",value.sequence)
            .put("draft",DraftCheckpointCodec.encodeDraftObject(value.draft))
            .put("explicitBaseFingerprint",value.explicitBaseFingerprint?:JSONObject.NULL)
            .put("mediaBaseToken",value.mediaBaseToken?:JSONObject.NULL)
            .put("mediaBaseFingerprint",value.mediaBaseFingerprint?:JSONObject.NULL)
        val bytes=strictLocalJsonBytes(encoded)
        if(bytes.size>maximumBytes||decode(bytes)!=value)throw InvalidNotebook()
        val parent=path.toAbsolutePath().parent
        Files.createDirectories(parent)
        val tmp=Files.createTempFile(parent,".active-draft-",".tmp")
        try{
            FileChannel.open(tmp,WRITE).use{channel->
                val buffer=ByteBuffer.wrap(bytes);while(buffer.hasRemaining())channel.write(buffer)
                channel.force(true)
            }
            Files.move(tmp,path,ATOMIC_MOVE,REPLACE_EXISTING)
        }finally{Files.deleteIfExists(tmp)}
    }

    fun writeExpected(expected:ActiveDraftRecovery?,next:ActiveDraftRecovery)=synchronized(lock){
        if(readLocked()!=expected)throw ActiveDraftRecoveryChanged()
        validate(next)
        if(expected!=null){
            if(next.sessionId!=expected.sessionId||next.sequence<=expected.sequence||
                next.draft.draftId!=expected.draft.draftId||next.draft.original!=expected.draft.original||
                next.explicitBaseFingerprint!=expected.explicitBaseFingerprint||next.mediaBaseToken!=expected.mediaBaseToken||
                next.mediaBaseFingerprint!=expected.mediaBaseFingerprint||!expected.hasExactMediaBase)throw ActiveDraftRecoveryChanged()
        }
        replaceLocked(next)
    }

    /** Deliberate Resume transfers authority to a fresh editor session while
     * preserving exact previous content and sequence; an old writer loses CAS. */
    fun claimExpected(expected:ActiveDraftRecovery,newSessionId:String):ActiveDraftRecovery=synchronized(lock){
        if(readLocked()!=expected||newSessionId==expected.sessionId||!expected.hasExactMediaBase)throw ActiveDraftRecoveryChanged()
        val next=expected.copy(sessionId=newSessionId)
        replaceLocked(next)
        next
    }

    /** Only the exact record acknowledged by actual Save, explicit Save Draft
     * or user's confirmed Discard may go away. No automatic eviction. */
    fun removeExpected(expected:ActiveDraftRecovery)=synchronized(lock){
        if(readLocked()!=expected||!Files.deleteIfExists(path))throw ActiveDraftRecoveryChanged()
    }

    /** Keep the exact persisted content-provider grant while a journal or its
     * original base references it. An unreadable journal fails closed. This
     * participates after notebook + explicit/media locks, never the reverse. */
    fun releaseIfUnreferenced(uri:String,onRelease:()->Unit):Boolean=synchronized(lock){
        val clear=try{
            val draft=readLocked()?.draft
            draft==null||(draft.attachments+draft.original?.attachments.orEmpty()).none{it.uri==uri}
        }catch(_:Exception){false}
        if(clear)onRelease()
        clear
    }
}
