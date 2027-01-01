package com.grapsee.notes

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** Actual scoped native reader/config incarnation is observable even when the
 * first render has no current owner. Returning Idle cannot prevent Compose
 * from observing a subsequent genuine owner and its current receipt. */
internal class DraftDeskObservableOwner {
    var value by mutableStateOf<Any?>(null)
    fun matches(shown:Any,live:Any):Boolean=value===shown&&shown===live
}

/** One exact private durable checkpoint source. An unreadable file is never
 * absence, and a valid counterpart remains independently visible. */
internal sealed interface DraftDeskCheckpoint<out T>{
    data object Missing:DraftDeskCheckpoint<Nothing>
    data object Unreadable:DraftDeskCheckpoint<Nothing>
    data class Available<T>(val value:T):DraftDeskCheckpoint<T>
}
internal fun <T> DraftDeskCheckpoint<T>.available():T?=when(this){is DraftDeskCheckpoint.Available->value;else->null}
internal enum class DraftDeskSource { Explicit, Media }
internal data class DraftDeskChoice(val source:DraftDeskSource,val draft:Draft,val mediaTicket:MediaHandoffTicket?=null)
internal data class DraftDeskSnapshot(val explicit:DraftDeskCheckpoint<Draft>,val media:DraftDeskCheckpoint<MediaHandoffRecord>){
    val needsAttention get()=explicit==DraftDeskCheckpoint.Unreadable||media==DraftDeskCheckpoint.Unreadable
    val canStartNew get()=explicit==DraftDeskCheckpoint.Missing&&media==DraftDeskCheckpoint.Missing
    val choices get()=listOfNotNull(
        explicit.available()?.let{DraftDeskChoice(DraftDeskSource.Explicit,it)},
        media.available()?.let{DraftDeskChoice(DraftDeskSource.Media,it.draft,it.ticket)}
    )
    fun choice(source:DraftDeskSource?)=choices.firstOrNull{it.source==source}
    fun canResumeExplicit(source:DraftDeskSource?)=!needsAttention&&source==DraftDeskSource.Explicit&&explicit.available()!=null&&
        (media==DraftDeskCheckpoint.Missing||media.available()?.draft==explicit.available())
}
internal data class DraftDeskObservation(val snapshot:DraftDeskSnapshot,val notebookReadable:Boolean,val alreadyCommitted:Set<DraftDeskSource>){
    val canStartNew get()=notebookReadable&&snapshot.canStartNew
    val needsAttention get()=!notebookReadable||snapshot.needsAttention
    fun canResumeExplicit(source:DraftDeskSource?)=notebookReadable&&DraftDeskSource.Explicit !in alreadyCommitted&&snapshot.canResumeExplicit(source)
}
internal fun observeDraftDesk(snapshot:DraftDeskSnapshot,durable:NotebookSnapshot?):DraftDeskObservation=
    DraftDeskObservation(snapshot,durable!=null,snapshot.choices.filter{choice->
        durable?.notes?.any{committedDraftMatches(it,choice.draft)}==true
    }.map{it.source}.toSet())
internal sealed interface DraftDeskRead{
    data object Idle:DraftDeskRead
    data object Loading:DraftDeskRead
    /** Reference identity is one actual rendered immutable read, even if a
     * subsequent refresh happens to load equal bytes. */
    class Ready(val observation:DraftDeskObservation):DraftDeskRead{
        val snapshot get()=observation.snapshot
    }
}
/** Native clickable modifier nodes must belong to the actual displayed read.
 * Compose can otherwise update a retained node's onClick while an earlier
 * accessibility action still references that exact node. Use true owner/read
 * identity, including the actual rendered source, as its composition key. */
internal class DraftDeskActionIncarnation(
    private val owner:Any,private val read:DraftDeskRead,private val source:DraftDeskSource?,
    private val activeRecovery:ActiveRecoveryRead?=null
){
    override fun equals(other:Any?):Boolean=other is DraftDeskActionIncarnation&&
        owner===other.owner&&read===other.read&&source==other.source&&activeRecovery===other.activeRecovery
    override fun hashCode():Int=31*(31*(31*System.identityHashCode(owner)+System.identityHashCode(read))+(source?.hashCode()?:0))+System.identityHashCode(activeRecovery)
}

internal fun draftDeskRequestCurrent(shown:DraftDeskRead.Ready,active:DraftDeskRead,shownOwner:Any,liveOwner:Any,
    routeCurrent:Boolean,shownSource:DraftDeskSource?,selectedSource:DraftDeskSource?,actual:DraftDeskObservation)=
    shown===active&&shownOwner===liveOwner&&routeCurrent&&shownSource==selectedSource&&shown.observation==actual
internal fun draftDeskPreviewEnabled(value:Any?)=value==true

internal data class DraftDeskMetrics(val words:Int,val characters:Int,val preview:String)
internal fun draftDeskVisibleBody(draft:Draft):String=if(draft.rich&&draft.checklist)
    draft.body.lineSequence().joinToString("\n"){line->checklistTask(line)?.text?:checklistProseText(line)}
    else draft.body
/** Native word segmentation, counting only Unicode word-like spans with
 * letters or numbers. Standalone emoji/punctuation are not words. Native
 * dictionaries can legitimately segment ambiguous languages differently. */
internal fun actualDeskWordCount(text:String):Int{
    val native=java.text.BreakIterator.getWordInstance(java.util.Locale.ROOT)
    native.setText(text)
    var count=0;var start=native.first();var end=native.next()
    while(end!=java.text.BreakIterator.DONE){
        var i=start;var word=false
        while(i<end&&!word){
            val cp=Character.codePointAt(text,i);i+=Character.charCount(cp)
            val category=Character.getType(cp)
            word=Character.isLetterOrDigit(cp)||category==Character.LETTER_NUMBER.toInt()||category==Character.OTHER_NUMBER.toInt()
        }
        if(word)count++
        start=end;end=native.next()
    }
    return count
}
/** Displayed body counts, not rich run markup or synthetic hardcoded
 * examples. Preview is complete graphemes only and must be opted in by UI. */
internal fun draftDeskMetrics(draft:Draft):DraftDeskMetrics{
    val visible=draftDeskVisibleBody(draft)
    val (characters,previewEnd)=richGraphemeDeskSummary(visible,160)
    return DraftDeskMetrics(actualDeskWordCount(visible),characters,
        visible.substring(0,previewEnd)+(if(previewEnd<visible.length&&previewEnd>0)"…"else""))
}
