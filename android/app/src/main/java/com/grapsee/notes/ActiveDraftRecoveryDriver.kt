package com.grapsee.notes

import java.util.UUID

/** Synchronous, serialized actual private-store operations. The editor calls
 * these off-main after capturing its exact current draft and checkpoints.
 * This never mutates the notebook or presents a draft on its own. */
internal enum class ActiveRecoveryWriteState { DURABLE, UNCHANGED, OCCUPIED, CHANGED, FAILED }
internal data class ActiveRecoveryWrite(val state:ActiveRecoveryWriteState,val record:ActiveDraftRecovery?=null)
internal data class ActiveRecoveryMediaCancel(
    val write:ActiveRecoveryWrite,val mediaKnown:Boolean,val media:MediaHandoffRecord?
)

internal class ActiveDraftRecoveryDriver private constructor(
    private val store:ActiveDraftRecoveryStore,
    private val explicit:DraftFileStore,
    private val handoff:DraftFileStore,
    private val draftId:String,
    private var sessionId:String,
    private var owned:ActiveDraftRecovery?
){
    constructor(store:ActiveDraftRecoveryStore,explicit:DraftFileStore,handoff:DraftFileStore,draftId:String):
        this(store,explicit,handoff,draftId,UUID.randomUUID().toString(),null)

    @Synchronized fun ownedRecord():ActiveDraftRecovery?=owned
    private fun stateForFailure(e:Exception)=if(e is ActiveDraftRecoveryChanged||e is DraftCheckpointChanged)
        ActiveRecoveryWriteState.CHANGED else ActiveRecoveryWriteState.FAILED
    private fun failure(e:Exception)=ActiveRecoveryWrite(stateForFailure(e),owned)
    private fun occupied():ActiveRecoveryWrite? {
        val current=store.load()
        return if(current!=owned)ActiveRecoveryWrite(if(current!=null)ActiveRecoveryWriteState.OCCUPIED else ActiveRecoveryWriteState.CHANGED,owned)else null
    }
    private fun sameDraft(latest:Draft)=latest.draftId==draftId&&(owned==null||owned?.draft?.original==latest.original)
    private fun nextRecord(latest:Draft,base:ActiveDraftCheckpointBase):ActiveDraftRecovery {
        val sequence=owned?.sequence?:0L
        if(sequence==Long.MAX_VALUE)throw ActiveDraftRecoveryChanged()
        return ActiveDraftRecovery(sessionId,sequence+1,latest,base.explicitFingerprint,base.mediaToken,base.mediaFingerprint)
    }
    /** Caller holds DraftFileStore writer lock, then journal lock inside each
     * actual store operation. Never call a DraftFileStore from a journal lock. */
    private fun writeAtBase(latest:Draft,base:ActiveDraftCheckpointBase,keepUnchanged:Boolean=false,alreadySaved:Boolean=false):ActiveRecoveryWrite {
        if(!sameDraft(latest))return ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,owned)
        occupied()?.let{return it}
        val old=owned
        // An untouched editor or an exact current explicit saved copy needs
        // no redundant new journal. Once a real owned journal exists, Undo
        // back to either baseline is itself the latest exact editor state
        // and must replace rather than resurrect old edits. Foreign slot
        // ownership has already been checked above.
        if(old==null&&(!latest.changed||alreadySaved)&&!keepUnchanged)return ActiveRecoveryWrite(ActiveRecoveryWriteState.UNCHANGED)
        if(old!=null&&!old.matchesCheckpointBase(base))return ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,old)
        if(old!=null&&old.draft==latest)return ActiveRecoveryWrite(ActiveRecoveryWriteState.DURABLE,old)
        val next=nextRecord(latest,base)
        store.writeExpected(old,next);owned=next
        return ActiveRecoveryWrite(ActiveRecoveryWriteState.DURABLE,next)
    }
    @Synchronized fun checkpoint(latest:Draft,expectedExplicit:Draft?,expectedMedia:MediaHandoffRecord?):ActiveRecoveryWrite=try{
        explicit.withActiveRecoveryBase(handoff,expectedExplicit,expectedMedia){base->
            // The actual explicit and absent-media raw base was verified
            // under the shared real checkpoint writer lock. A fresh editor
            // opening those exact bytes has not made a new unsaved edit.
            writeAtBase(latest,base,alreadySaved=expectedMedia==null&&expectedExplicit==latest)
        }
    }catch(e:Exception){failure(e)}

    /** An exact, current durable media copy is the bridge permitting a fresh
     * journal session after a real media transition. An older unrelated
     * recovery copy, different explicit base, or unknown bytes are never evicted. */
    private fun rotateThroughBridge(latest:Draft,base:ActiveDraftCheckpointBase,keepUnchanged:Boolean=false):ActiveRecoveryWrite {
        if(!sameDraft(latest))return ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,owned)
        occupied()?.let{return it}
        val old=owned
        if(old==null||old.matchesCheckpointBase(base))return writeAtBase(latest,base,keepUnchanged)
        if(old.explicitBaseFingerprint!=base.explicitFingerprint||!old.hasExactMediaBase)
            return ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,old)
        store.removeExpected(old)
        // A crash or failed write here cannot lose the exact newest draft:
        // the caller verified the bridge before retiring this owned session.
        owned=null;sessionId=UUID.randomUUID().toString()
        return writeAtBase(latest,base,keepUnchanged=true)
    }
    @Synchronized fun afterDurableMedia(latest:Draft,expectedExplicit:Draft?,expectedMedia:MediaHandoffRecord):ActiveRecoveryWrite=try{
        explicit.withActiveRecoveryBase(handoff,expectedExplicit,expectedMedia){base->
            if(expectedMedia.draft!=latest||expectedMedia.ticket.draftId!=draftId||!sameDraft(latest))
                ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,owned)
            else rotateThroughBridge(latest,base)
        }
    }catch(e:Exception){failure(e)}

    /** Actual canceled media remains on disk unless the exact latest draft
     * is independently durable in an owned journal for the absent-media base.
     * If a write fails or an earlier editor owns the slot, retain the exact
     * latest current media checkpoint instead of deleting the last durable copy. */
    @Synchronized fun cancelMedia(latest:Draft,expectedExplicit:Draft?,expectedMedia:MediaHandoffRecord):ActiveRecoveryMediaCancel {
        return try{
            explicit.withActiveRecoveryBase(handoff,expectedExplicit,expectedMedia){currentBase->
                if(!sameDraft(latest)||expectedMedia.ticket.draftId!=draftId||
                    expectedMedia.draft.original!=latest.original)
                    return@withActiveRecoveryBase ActiveRecoveryMediaCancel(ActiveRecoveryWrite(ActiveRecoveryWriteState.CHANGED,owned),true,expectedMedia)
                val postRemoval=ActiveDraftCheckpointBase(currentBase.explicitFingerprint,null,null)
                var bridge=expectedMedia
                try{
                    // Another exact same-ID claimant may depend on the
                    // current media bytes. Never rewrite that base as a
                    // bridge for this older editor, even if the ticket matches.
                    val actualJournal=store.load()
                    if(actualJournal!=owned&&actualJournal?.draft?.draftId==draftId)
                        return@withActiveRecoveryBase ActiveRecoveryMediaCancel(ActiveRecoveryWrite(ActiveRecoveryWriteState.OCCUPIED,owned),true,bridge)
                    // The real current media record is the bridge, not a
                    // hypothetical in-memory snapshot. Preserve any late edits.
                    if(bridge.draft!=latest){
                        val updated=bridge.copy(draft=latest)
                        handoff.writeHandoffExpected(bridge,updated);bridge=updated
                    }
                    val write=rotateThroughBridge(latest,postRemoval)
                    if(write.state==ActiveRecoveryWriteState.UNCHANGED&&owned==null&&bridge.draft==latest){
                        // The exact current picker owner has no unsaved edit;
                        // do not invent an empty recovery journal on Cancel.
                        handoff.removeHandoffExpected(bridge)
                        return@withActiveRecoveryBase ActiveRecoveryMediaCancel(write,true,null)
                    }
                    if(write.state!=ActiveRecoveryWriteState.DURABLE||write.record?.draft!=latest||
                        store.load()!=write.record||!write.record.matchesCheckpointBase(postRemoval))
                        ActiveRecoveryMediaCancel(write,true,bridge)
                    else{
                        handoff.removeHandoffExpected(bridge)
                        ActiveRecoveryMediaCancel(write,true,null)
                    }
                }catch(e:Exception){
                    // Do not infer successful deletion after an exception.
                    val actual=runCatching{handoff.loadHandoff()}
                    ActiveRecoveryMediaCancel(failure(e),actual.isSuccess,actual.getOrNull())
                }
            }
        }catch(e:Exception){ActiveRecoveryMediaCancel(failure(e),false,null)}
    }

    /** Only invoke after actual user-confirmed discard or actual durable Save
     * / Save Draft success. Never remove a different or unowned journal. */
    @Synchronized fun finishOwned():Boolean {
        val old=owned?:return true
        return try{store.removeExpected(old);owned=null;true}catch(_:Exception){false}
    }
    /** A late durable-base conflict after claiming only relinquishes this
     * in-memory authority. The exact newly claimed recovery bytes stay. */
    @Synchronized fun relinquish(){owned=null;sessionId=UUID.randomUUID().toString()}

    companion object {
        /** Deliberate, exact Resume. The model must still reread the notebook
         * and both checkpoint bases after this claim before opening its editor. */
        fun claim(store:ActiveDraftRecoveryStore,explicit:DraftFileStore,handoff:DraftFileStore,
            shown:ActiveDraftRecovery,expectedExplicit:Draft?,expectedMedia:MediaHandoffRecord?,
            durableBook:NotebookSnapshot):ActiveDraftRecoveryDriver=explicit.withActiveRecoveryBase(handoff,expectedExplicit,expectedMedia){base->
                if(!shown.matchesCheckpointBase(base)||shown.baseStatus(durableBook)!=ActiveDraftRecoveryBaseStatus.EDITABLE)
                    throw ActiveDraftRecoveryChanged()
                val claimed=store.claimExpected(shown,UUID.randomUUID().toString())
                ActiveDraftRecoveryDriver(store,explicit,handoff,claimed.draft.draftId,claimed.sessionId,claimed)
            }
    }
}
