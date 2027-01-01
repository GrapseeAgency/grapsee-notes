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
import java.security.MessageDigest
import org.json.JSONArray
import org.json.JSONObject

/** Highest checkpoint schema understood by this reader; no new fields are forced. */
internal const val draftReadSchemaVersion=11

data class Draft(val original:Note?, val title:String, val body:String, val folderId:String?=original?.folderId,
    val newTags:List<String> = emptyList(), val newFavorite:Boolean=false, val newArchived:Boolean=false,
    val needsAttachment:Boolean=false, val newPinned:Boolean=false, val checklist:Boolean=original?.checklist?:false,
    val initialFolderId:String?=folderId, val tags:List<String> = original?.tags?:newTags,
    val favorite:Boolean=original?.favorite?:newFavorite, val pinned:Boolean=original?.pinned?:newPinned,
    val attachments:List<NoteAttachment> = original?.attachments?:emptyList(),val artIndex:Int?=original?.artIndex,
    val draftId:String=UUID.randomUUID().toString(), val created:Long=original?.created?:System.currentTimeMillis(),
    val modified:Long=original?.updated?:created,val initialChecklist:Boolean=checklist,
    val richVersion:Int?=if(original==null)1 else original.richVersion,val runs:List<RichRun> = original?.runs?:emptyList(),
    val initialRichBody:String?=null,val initialRuns:List<RichRun> = original?.runs?:emptyList(),val legacyTextSource:String?=original?.legacyTextSource,
    val themeIndex:Int?=original?.themeIndex,val paperColor:String?=original?.paperColor,val penColor:String?=original?.penColor,
    val customCover:CustomNoteCover?=original?.customCover,val paperCoverIndex:Int?=original?.paperCoverIndex,
    val checklistDueAt:Long?=original?.checklistDueAt,val hideCover:Boolean?=original?.hideCover,
    val stickers:List<NoteStickerPlacement> = original?.stickers.orEmpty(),
    val templatePresentation:PaperTemplatePresentation?=original?.templatePresentation,
    val documentVisuals:PaperDocumentVisuals=original?.documentVisuals?:PaperDocumentVisuals(),val checklistRows:PaperChecklistRows?=original?.checklistRows) {
    val rich get()=richVersion==1
    private val initialBody get()=initialRichBody ?: original?.body ?: if(initialChecklist) "- [ ] " else ""
    val changed get() = title!=original?.title.orEmpty() || body!=initialBody || folderId!=initialFolderId ||
        tags!=(original?.tags?:newTags)||favorite!=(original?.favorite?:newFavorite)||pinned!=(original?.pinned?:newPinned)||
        attachments!=(original?.attachments?:emptyList<NoteAttachment>())||stickers!=original?.stickers.orEmpty()||templatePresentation!=original?.templatePresentation||checklistRows!=original?.checklistRows||documentVisuals!=(original?.documentVisuals?:PaperDocumentVisuals())||artIndex!=original?.artIndex||customCover!=original?.customCover||paperCoverIndex!=original?.paperCoverIndex||checklistDueAt!=original?.checklistDueAt||hideCover!=original?.hideCover||checklist!=initialChecklist||runs!=initialRuns||
        themeIndex!=original?.themeIndex||paperColor!=original?.paperColor||penColor!=original?.penColor
    val hasWrittenContent get()=title.isNotBlank()||body.lineSequence().any{
        if(checklist&&checklistTask(it)!=null)checklistTask(it)!!.text.isNotBlank() else it.isNotBlank()
    }
    val valid get()=(checklistRows?.valid(body,checklist,templatePresentation?.layoutAttached==true)!=false)&&runCatching{documentVisuals.checked()}.isSuccess&&(templatePresentation?.isValid(body)!=false)&&validNoteStickers(stickers)&&(hasWrittenContent||attachments.isNotEmpty()||customCover?.isValid==true||(original!=null&&hideCover==true)||stickers.isNotEmpty()||!documentVisuals.empty)
}
const val noteSaveEmptyMessage="Add a title, write something, attach a file, apply your own cover, or add a sticker before saving."
const val openingLeadNeedsWordMessage="Type a word first, then apply Opening lead."
enum class DraftSaveDecision { EMPTY, UNCHANGED, COMMIT }
/** Tiny model-owned user intent; never stores note contents or publishes automatically. */
internal data class AcceptedDraftSave(val draftId:String,val asDraft:Boolean){
    fun belongsTo(draft:Draft?)=draft?.draftId==draftId
}
internal fun acceptDraftSave(current:Draft?,existing:AcceptedDraftSave?,runningOperation:String?,asDraft:Boolean):AcceptedDraftSave?{
    if(current==null||existing!=null||runningOperation in setOf("create-note","save-note","save-draft","discard-draft","delete-note"))return null
    return AcceptedDraftSave(current.draftId,asDraft)
}
fun draftSaveDecision(draft:Draft,conflict:Boolean):DraftSaveDecision=when{
    !draft.valid->DraftSaveDecision.EMPTY
    !draft.changed&&!conflict->DraftSaveDecision.UNCHANGED
    else->DraftSaveDecision.COMMIT
}
/** Actual editable built-in content, not a screenshot or a fake note. */
data class NoteTemplate(val id:String,val title:String,val description:String,val noteTitle:String,val body:String,
    val checklist:Boolean,val runs:List<RichRun> = emptyList())
fun validNoteTemplate(template:NoteTemplate):Boolean =
    template.id.matches(Regex("[a-z0-9-]{1,64}"))&&template.title.isNotBlank()&&template.description.isNotBlank()&&
    template.noteTitle.isNotBlank()&&template.body.length<=100000&&validRichRuns(template.body,template.runs)
/** One reversible draft change. Existing metadata and attachments are never
 * replaced; written title/body require deliberately confirmed replacement. */
fun applyNoteTemplate(draft:Draft,template:NoteTemplate,replaceConfirmed:Boolean=false):Draft?{
    if(!validNoteTemplate(template)||draft.hasWrittenContent&&!replaceConfirmed)return null
    // Only seed untouched new drafts. A deliberate removal is a cover choice too.
    val seedCover = draft.original == null && !draft.hasWrittenContent && draft.hideCover != true &&
        draft.customCover == null && draft.artIndex == null && draft.paperCoverIndex == null
    val cover = if (seedCover) when (template.id) {
        "paper-weekly-planner" -> 5 // Mountain journal
        "paper-meeting-notes" -> 6 // Daisy notebook
        "paper-habit-tracker" -> 8 // Cherries
        else -> null
    } else draft.paperCoverIndex
    return draft.copy(paperCoverIndex=cover,title=template.noteTitle,body=template.body,checklist=template.checklist,
        runs=template.runs.toList(),richVersion=1,templatePresentation=null,checklistRows=null)
}
/** Legacy raw markup is projected only when an editor is truly opened.
 * The original remains the exact saved object for optimistic conflict checks. */
internal fun richEditorDraft(d:Draft):Draft {
    if(d.rich)return d
    val original=d.original
    val originalBody=original?.body?:if(d.initialChecklist)"- [ ] " else ""
    val originalChecklist=d.initialChecklist||originalBody.lineSequence().any{checklistTask(it)!=null}
    val checklist=d.checklist||d.body.lineSequence().any{checklistTask(it)!=null}
    val initial=if(original?.rich==true)RichText(original.body,original.runs)else importLegacyRich(originalBody,originalChecklist)
    val projected=importLegacyRich(d.body,checklist)
    // A recovered v1 draft may have no original note. Its ambiguous raw
    // body is still user text, and must survive an explicit migration.
    val source=d.legacyTextSource?:original?.legacyTextSource?:
        original?.body?.takeIf{!original.rich&&(initial.text!=it||originalChecklist!=original.checklist)}?:
        d.body.takeIf{projected.text!=it||checklist!=d.checklist}
    return d.copy(body=projected.text,runs=projected.runs,richVersion=1,checklist=checklist,
        initialChecklist=originalChecklist,initialRichBody=initial.text,initialRuns=initial.runs,legacyTextSource=source)
}
data class DraftTask(val checked:Boolean,val text:String)
// Exactly one structural separator belongs to a marker. Additional user
// spaces after it are text and must survive display/edit/share.
private val taskPattern=Regex("""^(\s*(?:[-*+] |\d+[.)] )\[)([ xX])(\][ \t]?)(.*)$""")
fun checklistTask(line:String):DraftTask?=taskPattern.matchEntire(line.trimEnd('\r'))?.let{DraftTask(it.groupValues[2]!=" ",it.groupValues[4])}
fun checklistTaskTextOffset(line:String):Int?=taskPattern.matchEntire(line.trimEnd('\r'))?.let{it.groupValues[1].length+it.groupValues[2].length+it.groupValues[3].length}
fun draftChecklistLines(body:String):List<Pair<Int,DraftTask>> = body.split('\n').mapIndexedNotNull {i,line->checklistTask(line)?.let{i to it}}
internal fun checklistLiteralNeedsEscape(line:String):Boolean=checklistTask(line.dropWhile{it=='\\'})!=null
internal fun encodeChecklistProse(line:String):String=if(checklistLiteralNeedsEscape(line))"\\"+line else line
/** Map a checklist prose line to visible text, not a structural task marker. */
fun checklistProseOffset(line:String):Int=if(line.startsWith("\\")&&checklistLiteralNeedsEscape(line))1 else 0
fun checklistProseText(line:String):String=line.drop(checklistProseOffset(line))
fun draftChecklistIntro(body:String):String=body.split('\n').filter{checklistTask(it)==null}.joinToString("\n"){checklistProseText(it)}
internal fun changeChecklistIntro(body:String,intro:String):String {
    val tasks=body.split('\n').filter{checklistTask(it)!=null}
    return listOf(intro.trimEnd('\n')).filter{it.isNotEmpty()}.plus(tasks).joinToString("\n")
}
internal fun changeChecklistLine(body:String,index:Int,action:(DraftTask)->DraftTask?):String {
    val rows=body.split('\n').toMutableList()
    if(index !in rows.indices)return body
    val task=checklistTask(rows[index])?:return body
    val next=action(task)
    if(next==null)rows.removeAt(index) else {
        val suffix=if(rows[index].endsWith('\r'))"\r" else ""
        rows[index]="- ["+(if(next.checked)"x" else " ")+"] "+next.text.replace("\n"," ").replace("\r"," ")+suffix
    }
    return rows.joinToString("\n")
}
internal fun moveChecklistLine(body:String,index:Int,direction:Int):String {
    val rows=body.split('\n').toMutableList()
    val indices=rows.indices.filter{checklistTask(rows[it])!=null}
    val p=indices.indexOf(index);if(p<0)return body
    val other=indices.getOrNull(p+if(direction<0)-1 else 1)?:return body
    val old=rows[index];rows[index]=rows[other];rows[other]=old
    return rows.joinToString("\n")
}
/** One transient native picker/camera request. The opaque UUID plus draft
 * identity prevents a delayed result from attaching to another editor. */
internal data class MediaHandoffTicket(val token:String,val draftId:String,val kind:String,val selectionStart:Int=-1,val selectionEnd:Int=-1,val expectedSavedFingerprint:String?=null){
    init{
        require(UUID.fromString(token).toString()==token&&UUID.fromString(draftId).toString()==draftId)
        require(kind=="picker"||kind=="scan"||kind=="cover")
        require(selectionStart>=-1&&selectionEnd>=-1)
        require(expectedSavedFingerprint==null||expectedSavedFingerprint.matches(Regex("[0-9a-f]{64}")))
    }
    fun encode():ArrayList<String> = arrayListOf(token,draftId,kind,selectionStart.toString(),selectionEnd.toString(),expectedSavedFingerprint.orEmpty())
    companion object {
        fun decode(fields:List<String>?):MediaHandoffTicket?=runCatching{
            require(fields?.size==5||fields?.size==6);val values=fields!!
            MediaHandoffTicket(values[0],values[1],values[2],values[3].toInt(),values[4].toInt(),values.getOrNull(5)?.takeIf{it.isNotEmpty()})
        }.getOrNull()
    }
}
internal data class MediaHandoffRecord(val draft:Draft,val ticket:MediaHandoffTicket)

/** Merge only the exact recorded result; never redirect an old callback to
 * the current note and never append the same result twice. */
internal fun mergeHandoffAttachment(record:MediaHandoffRecord,ticket:MediaHandoffTicket,attachment:NoteAttachment?):Draft? {
    if(record.ticket!=ticket||record.draft.draftId!=ticket.draftId)return null
    if(ticket.kind=="cover")return if(attachment==null)record.draft else null
    val d=record.draft
    if(attachment==null||d.attachments.any{it.id==attachment.id})return d
    require(attachment.id.isNotBlank()&&attachment.uri.startsWith("content://")&&attachment.name.isNotBlank()&&attachment.mime.isNotBlank()&&attachment.size>=0)
    return d.copy(attachments=d.attachments+attachment)
}

private fun JSONObject.draftString(key:String):String=get(key) as? String?:throw InvalidNotebook()
private fun JSONObject.draftInt(key:String):Int=get(key) as? Int?:throw InvalidNotebook()
private fun JSONObject.draftBool(key:String):Boolean=get(key) as? Boolean?:throw InvalidNotebook()
private fun JSONObject.draftLong(key:String):Long=when(val v=get(key)){is Int->v.toLong();is Long->v;else->throw InvalidNotebook()}
private fun JSONArray.draftString(index:Int):String=get(index) as? String?:throw InvalidNotebook()

/** Explicit Save Draft checkpoint, private and atomic. Original Note retains
 * conflict comparison, and draftId makes final commit idempotent. */
internal class DraftCheckpointChanged : IOException("Draft checkpoint changed on disk")
internal class DraftFileStore(private val path:Path){
    // Same app process may have multiple Activity/ViewModel instances.
    private companion object { val writerLock=Any() }
    private fun loadExplicitLocked():Draft?=loadRecord()?.let{(draft,ticket)->
        if(ticket!=null)throw InvalidNotebook()
        draft
    }
    private fun loadHandoffLocked():MediaHandoffRecord?=loadRecord()?.let{(draft,ticket)->
        MediaHandoffRecord(draft,ticket?:throw InvalidNotebook())
    }
    fun load():Draft?=synchronized(writerLock){loadExplicitLocked()}
    fun loadHandoff():MediaHandoffRecord?=synchronized(writerLock){loadHandoffLocked()}
    /** Both actual checkpoint slots are read under their existing shared
     * writer lock. No claim, merge, provider operation or file write. */
    internal fun inspectDraftDesk(handoff:DraftFileStore):DraftDeskSnapshot=synchronized(writerLock){
        val explicit=try{loadExplicitLocked()?.let{DraftDeskCheckpoint.Available(it)}?:DraftDeskCheckpoint.Missing}
            catch(_:Exception){DraftDeskCheckpoint.Unreadable}
        val media=try{handoff.loadHandoffLocked()?.let{DraftDeskCheckpoint.Available(it)}?:DraftDeskCheckpoint.Missing}
            catch(_:Exception){DraftDeskCheckpoint.Unreadable}
        DraftDeskSnapshot(explicit,media)
    }
    /** Observe both exact current persisted owners under their shared actual
     * writer lock. A media ticket can retain its token when attachment data
     * changes; bind raw bytes, not a token-only identity. Journal operations
     * called here must not acquire a DraftFileStore lock from the reverse order. */
    internal fun <T> withActiveRecoveryBase(handoff:DraftFileStore,expectedExplicit:Draft?,
        expectedMedia:MediaHandoffRecord?,action:(ActiveDraftCheckpointBase)->T):T=synchronized(writerLock){
        if(loadExplicitLocked()!=expectedExplicit||handoff.loadHandoffLocked()!=expectedMedia)throw DraftCheckpointChanged()
        fun fingerprint(store:DraftFileStore,present:Boolean):String?=if(!present)null else
            MessageDigest.getInstance("SHA-256").digest(readLocalRegularFile(store.path)?:throw DraftCheckpointChanged())
                .joinToString(""){(it.toInt() and 0xff).toString(16).padStart(2,'0')}
        action(ActiveDraftCheckpointBase(fingerprint(this,expectedExplicit!=null),expectedMedia?.ticket?.token,
            fingerprint(handoff,expectedMedia!=null)))
    }
    /** An exact current journal owned by another editor may depend on the
     * actual explicit/media base. Protect that same-ID source under this
     * store's real shared writer lock; unrelated known editors remain usable.
     * Unknown journal bytes can never justify replacing an existing base. */
    internal fun <T> guardActiveRecoveryMutation(journal:ActiveDraftRecoveryStore,owned:ActiveDraftRecovery?,
        affectedDraftIds:Set<String>,replacingExistingBase:Boolean,action:()->T):T=synchronized(writerLock){
        val current=try{journal.load()}catch(_:Exception){
            if(replacingExistingBase)throw ActiveDraftRecoveryChanged() else null
        }
        if(current!=null&&(affectedDraftIds.isEmpty()||current.draft.draftId in affectedDraftIds)&&current!=owned)throw ActiveDraftRecoveryChanged()
        action()
    }
    fun explicitFingerprint(expected:Draft?):String?=synchronized(writerLock){
        if(loadExplicitLocked()!=expected)throw DraftCheckpointChanged()
        if(expected==null)null else MessageDigest.getInstance("SHA-256").digest(readLocalRegularFile(path)?:throw DraftCheckpointChanged())
            .joinToString(""){(it.toInt() and 0xff).toString(16).padStart(2,'0')}
    }
    fun writeExpected(expected:Draft?,next:Draft)=synchronized(writerLock){
        if(loadExplicitLocked()!=expected)throw DraftCheckpointChanged()
        writeLocked(next)
    }
    fun removeExpected(expected:Draft)=synchronized(writerLock){
        if(loadExplicitLocked()!=expected)throw DraftCheckpointChanged()
        Files.deleteIfExists(path)
    }
    fun writeHandoffExpected(expected:MediaHandoffRecord?,next:MediaHandoffRecord)=synchronized(writerLock){
        if(loadHandoffLocked()!=expected)throw DraftCheckpointChanged()
        writeLocked(next.draft,next.ticket)
    }
    fun removeHandoffExpected(expected:MediaHandoffRecord)=synchronized(writerLock){
        if(loadHandoffLocked()!=expected)throw DraftCheckpointChanged()
        Files.deleteIfExists(path)
    }
    /** A confirmed discard of a corrupt checkpoint cannot delete a valid
     * replacement made after the confirmation was displayed. */
    fun discardUnreadableExpected()=synchronized(writerLock){
        val unreadable=try{loadRecord();false}catch(_:Exception){true}
        if(!unreadable){if(Files.exists(path))throw DraftCheckpointChanged() else return@synchronized false}
        Files.deleteIfExists(path)
    }
    private fun loadRecord():Pair<Draft,MediaHandoffTicket?>?{
        val bytes=readLocalRegularFile(path)?:return null
        return DraftCheckpointCodec.decodeDraftRecord(bytes)
    }
    // Compatibility fixture helper. Actual editor writes use exact CAS above.
    fun write(d:Draft,handoff:MediaHandoffTicket?=null)=synchronized(writerLock){writeLocked(d,handoff)}
    private fun writeLocked(d:Draft,handoff:MediaHandoffTicket?=null){
        val bytes=DraftCheckpointCodec.encodeDraftRecord(d,handoff)
        Files.createDirectories(path.parent)
        val tmp=Files.createTempFile(path.parent,".draft-",".tmp")
        try{
            FileChannel.open(tmp,WRITE).use{channel->val buffer=ByteBuffer.wrap(bytes);while(buffer.hasRemaining())channel.write(buffer);channel.force(true)}
            Files.move(tmp,path,REPLACE_EXISTING,ATOMIC_MOVE)
        }finally{Files.deleteIfExists(tmp)}
    }
    fun remove(id:String)=synchronized(writerLock){val existing=loadExplicitLocked();if(existing?.draftId==id)Files.deleteIfExists(path)else false}
    fun removeHandoff(ticket:MediaHandoffTicket)=synchronized(writerLock){
        val existing=loadHandoffLocked()
        if(existing?.ticket==ticket&&existing.draft.draftId==ticket.draftId)Files.deleteIfExists(path)else false
    }
    /** Keep the check and known-grant release in the same critical section
     * as checkpoint writes. If either store is corrupt/unreadable, fail shut. */
    fun releaseIfUnreferenced(other:DraftFileStore,uri:String,release:()->Unit):Boolean=synchronized(writerLock){
        val clear=try{
            val here=loadRecord()?.first;val there=other.loadRecord()?.first
            fun holds(d:Draft?)=d?.let{(it.attachments+it.original?.attachments.orEmpty()).any{a->a.uri==uri}}==true
            !holds(here)&&!holds(there)
        }catch(_:Exception){false}
        if(clear)release()
        clear
    }
}


/** The exact explicit-draft/media codec also protects active editor recovery.
 * No additional draft schema, invented fields, or lossy conversion. */
internal object DraftCheckpointCodec {
    fun decodeDraftRecord(bytes:ByteArray):Pair<Draft,MediaHandoffTicket?> = decodeDraftObject(strictLocalJsonObject(bytes))

    fun decodeDraftObject(o:JSONObject):Pair<Draft,MediaHandoffTicket?>{
        val version=o.get("version") as? Int?:throw InvalidNotebook()
        require(version in 1..draftReadSchemaVersion)
        val documents=PaperVisualTable(o,version>=10)
        fun requiresRichFields(value:JSONObject,editor:Boolean){
            val keys=if(editor)listOf("richVersion","runs","initialRichBody","initialRuns")else listOf("richVersion","runs")
            if(version>=2)require(keys.all{value.has(it)})
            else require(keys.none{value.has(it)}&&!value.has("legacyTextSource"))
            val appearance=listOf("themeIndex","paperColor","penColor")
            if(version>=3)require(appearance.all{value.has(it)})
            else{
                require(appearance.none{value.has(it)})
                if(!value.isNull("art"))require(value.draftInt("art") in 0..9)
                require(richRunsFromJson(value).none{it.key=="lead-word"})
                if(editor&&value.has("initialRuns"))require(richRunsFromJson(value,"initialRuns").none{it.key=="lead-word"})
            }
            if(version>=4)require(value.has("customCover")) else require(!value.has("customCover"))
            if(version<5)require(!value.has("paperCoverIndex"))
            if(version<6&&!value.isNull("paperCoverIndex"))require(value.draftInt("paperCoverIndex")<3)
            if(version<7)require(!value.has("checklistDueAt")&&!value.has("hideCover")&&(value.isNull("paperCoverIndex")||value.draftInt("paperCoverIndex")<5))
            if(version<8)require(!value.has("archivedAt")&&(value.isNull("paperCoverIndex")||value.draftInt("paperCoverIndex")<10))
            if(editor)require(!value.has("archivedAt"))
        }
        requiresRichFields(o,true)
        val savedId=o.draftString("draftId")
        require(UUID.fromString(savedId).toString()==savedId)
        fun str(name:String):String?=if(o.isNull(name))null else o.draftString(name)
        fun list(name:String)=o.getJSONArray(name).let{a->List(a.length()){a.draftString(it)}}
        fun readAttachments(a:JSONArray)=List(a.length()){i->readNoteAttachment(a.getJSONObject(i),version>=7)}
        val original=if(o.isNull("original"))null else o.getJSONObject("original").let{v->
            requiresRichFields(v,false)
            val t=v.getJSONArray("tags")
            Note(v.draftString("id"),v.draftString("title"),v.draftString("body"),v.draftLong("updated"),if(v.isNull("folder"))null else v.draftString("folder"),
                v.draftBool("pinned"),v.draftBool("favorite"),v.draftBool("archived"),List(t.length()){t.draftString(it)},readAttachments(v.getJSONArray("attachments")),
                if(v.isNull("viewed"))null else v.draftLong("viewed"),if(v.isNull("art"))null else v.draftInt("art"),v.draftLong("created"),v.draftBool("checklist"),
                if(v.isNull("commit"))null else v.draftString("commit"),
                if(v.isNull("richVersion"))null else (v.get("richVersion") as? Int?:throw InvalidNotebook()),richRunsFromJson(v),
                if(v.isNull("legacyTextSource"))null else v.draftString("legacyTextSource"),
                if(v.isNull("themeIndex"))null else v.draftInt("themeIndex"),if(v.isNull("paperColor"))null else v.draftString("paperColor"),
                if(v.isNull("penColor"))null else v.draftString("penColor"),readCustomCover(v),if(v.isNull("paperCoverIndex"))null else v.draftInt("paperCoverIndex"),if(v.isNull("checklistDueAt"))null else v.draftLong("checklistDueAt"),if(v.isNull("archivedAt"))null else v.draftLong("archivedAt"),if(v.isNull("hideCover"))null else (v.get("hideCover") as? Boolean?:throw InvalidNotebook()),readNoteStickers(v,version>=9),readTemplatePresentation(v,version>=10,v.draftString("body")),documents.read(v),PaperChecklistRows.read(v,version>=11,v.draftString("body"),v.draftBool("checklist"),v.optJSONObject("templatePresentation")?.optBoolean("layoutAttached")==true))
        }
        val draft=Draft(original,o.draftString("title"),o.draftString("body"),str("folder"),list("newTags"),
            o.draftBool("newFavorite"),o.draftBool("newArchived"),o.draftBool("needsAttachment"),o.draftBool("newPinned"),
            o.draftBool("checklist"),str("initialFolder"),list("tags"),o.draftBool("favorite"),o.draftBool("pinned"),
            readAttachments(o.getJSONArray("attachments")),if(o.isNull("art"))null else o.draftInt("art"),savedId,o.draftLong("created"),o.draftLong("modified"),o.draftBool("initialChecklist"),
            if(o.isNull("richVersion"))null else (o.get("richVersion") as? Int?:throw InvalidNotebook()),richRunsFromJson(o),str("initialRichBody"),
            if(o.has("initialRuns"))richRunsFromJson(o,"initialRuns")else original?.runs?:emptyList(),str("legacyTextSource"),
            if(o.isNull("themeIndex"))null else o.draftInt("themeIndex"),str("paperColor"),str("penColor"),readCustomCover(o),if(o.isNull("paperCoverIndex"))null else o.draftInt("paperCoverIndex"),if(o.isNull("checklistDueAt"))null else o.draftLong("checklistDueAt"),if(o.isNull("hideCover"))null else (o.get("hideCover") as? Boolean?:throw InvalidNotebook()),readNoteStickers(o,version>=9),readTemplatePresentation(o,version>=10,o.draftString("body")),documents.read(o),PaperChecklistRows.read(o,version>=11,o.draftString("body"),o.draftBool("checklist"),o.optJSONObject("templatePresentation")?.optBoolean("layoutAttached")==true))
        require((version==11)==(draft.checklistRows!=null||original?.checklistRows!=null))
        documents.finish()
        require(validNoteAppearance(draft.artIndex,draft.themeIndex,draft.paperColor,draft.penColor,draft.customCover,draft.paperCoverIndex,draft.hideCover))
        if(original!=null)require(validNoteAppearance(original.artIndex,original.themeIndex,original.paperColor,original.penColor,original.customCover,original.paperCoverIndex,original.hideCover)&&
            (original.archived||original.archivedAt==null))
        require((draft.richVersion==null&&draft.runs.isEmpty()&&draft.legacyTextSource==null)||(draft.richVersion==1&&validRichRuns(draft.body,draft.runs)))
        require(validRichRuns(draft.initialRichBody?:draft.original?.body?:if(draft.initialChecklist)"- [ ] " else "",draft.initialRuns))
        if(original!=null) require((original.richVersion==null&&original.runs.isEmpty()&&original.legacyTextSource==null)||(original.richVersion==1&&validRichRuns(original.body,original.runs)))
        require(draft.attachments.all{it.uri.startsWith("content://")&&it.size>=0})
        val ticket=if(o.isNull("mediaHandoff"))null else o.getJSONArray("mediaHandoff").let{a->
            MediaHandoffTicket.decode(List(a.length()){a.draftString(it)})?:throw InvalidNotebook()
        }
        require(ticket==null||version>=2&&ticket.draftId==draft.draftId&&validHandoffSelection(ticket,draft.body)&&
            (ticket.kind!="cover"||version>=4))
        return draft to ticket
    }
    private fun validHandoffSelection(ticket:MediaHandoffTicket,text:String):Boolean =
        (ticket.selectionStart==-1&&ticket.selectionEnd==-1)||
            (ticket.selectionStart in 0..text.length&&ticket.selectionEnd in ticket.selectionStart..text.length)
    fun encodeDraftObject(d:Draft,handoff:MediaHandoffTicket?=null):JSONObject{
        require(handoff==null||handoff.draftId==d.draftId&&validHandoffSelection(handoff,d.body))
        require(validNoteAppearance(d.artIndex,d.themeIndex,d.paperColor,d.penColor,d.customCover,d.paperCoverIndex,d.hideCover))
        d.original?.let{require(validNoteAppearance(it.artIndex,it.themeIndex,it.paperColor,it.penColor,it.customCover,it.paperCoverIndex,it.hideCover)&&(it.archived||it.archivedAt==null))}
        require((d.richVersion==null&&d.runs.isEmpty()&&d.legacyTextSource==null)||(d.richVersion==1&&validRichRuns(d.body,d.runs)))
        require(validRichRuns(d.initialRichBody?:d.original?.body?:if(d.initialChecklist)"- [ ] " else "",d.initialRuns))
        require(validNoteStickers(d.stickers)&&validNoteStickers(d.original?.stickers.orEmpty()))
        fun attachments(items:List<NoteAttachment>)=JSONArray().apply{items.forEach{put(noteAttachmentJson(it))}}
        val original=d.original?.let {n->JSONObject().put("id",n.id).put("title",n.title).put("body",n.body).put("updated",n.updated)
            .put("folder",n.folderId?:JSONObject.NULL).put("pinned",n.pinned).put("favorite",n.favorite).put("archived",n.archived)
            .put("tags",JSONArray(n.tags)).put("attachments",attachments(n.attachments)).put("viewed",n.viewed?:JSONObject.NULL)
            .put("art",n.artIndex?:JSONObject.NULL).put("created",n.created).put("checklist",n.checklist).put("commit",n.committedDraftId?:JSONObject.NULL)
            .put("richVersion",n.richVersion?:JSONObject.NULL).put("runs",richRunsJson(n.runs))
            .put("themeIndex",n.themeIndex?:JSONObject.NULL).put("paperColor",n.paperColor?:JSONObject.NULL).put("penColor",n.penColor?:JSONObject.NULL)
            .put("customCover",customCoverJson(n.customCover))
            .apply{writeTemplatePresentation(n.templatePresentation,n.body);n.documentVisuals.writeTo(this);writeRows(n.checklistRows,n.body,n.checklist,n.templatePresentation?.layoutAttached==true);n.legacyTextSource?.let{put("legacyTextSource",it)}; n.paperCoverIndex?.let{put("paperCoverIndex",it)}; n.checklistDueAt?.let{put("checklistDueAt",it)};n.hideCover?.let{put("hideCover",it)};n.archivedAt?.let{put("archivedAt",it)};if(n.stickers.isNotEmpty())put("stickerPlacements",noteStickersJson(n.stickers))}}
        // Older editors must reject this checkpoint instead of dropping its styling.
        val visuals=PaperVisualTable.encode(listOfNotNull(d.documentVisuals,d.original?.documentVisuals))
        val version=when{
            d.checklistRows!=null||d.original?.checklistRows!=null->11
            visuals.length()>0->10
            d.templatePresentation!=null||d.original?.templatePresentation!=null->10
            d.stickers.isNotEmpty()||d.original?.stickers?.isNotEmpty()==true->9
            d.original?.archivedAt!=null||(d.paperCoverIndex?:-1)>=10||(d.original?.paperCoverIndex?:-1)>=10->8
            (d.paperCoverIndex?:-1)>=5||(d.original?.paperCoverIndex?:-1)>=5||d.checklistDueAt!=null||d.original?.checklistDueAt!=null||d.hideCover!=null||d.original?.hideCover!=null||
                d.attachments.any{it.hasPaperMetadata}||d.original?.attachments?.any{it.hasPaperMetadata}==true->7
            (d.paperCoverIndex?:-1)>=3||(d.original?.paperCoverIndex?:-1)>=3->6
            d.paperCoverIndex!=null||d.original?.paperCoverIndex!=null->5
            else->4
        }
        val o=JSONObject().put("version",version).put("draftId",d.draftId).put("original",original?:JSONObject.NULL)
            .put("title",d.title).put("body",d.body).put("folder",d.folderId?:JSONObject.NULL).put("initialFolder",d.initialFolderId?:JSONObject.NULL)
            .put("newTags",JSONArray(d.newTags)).put("newFavorite",d.newFavorite).put("newArchived",d.newArchived).put("newPinned",d.newPinned)
            .put("needsAttachment",d.needsAttachment).put("checklist",d.checklist).put("initialChecklist",d.initialChecklist).put("tags",JSONArray(d.tags))
            .put("favorite",d.favorite).put("pinned",d.pinned).put("attachments",attachments(d.attachments)).put("art",d.artIndex?:JSONObject.NULL)
            .put("created",d.created).put("modified",d.modified).put("richVersion",d.richVersion?:JSONObject.NULL)
            .put("runs",richRunsJson(d.runs)).put("initialRichBody",d.initialRichBody?:JSONObject.NULL).put("initialRuns",richRunsJson(d.initialRuns))
            .put("themeIndex",d.themeIndex?:JSONObject.NULL).put("paperColor",d.paperColor?:JSONObject.NULL).put("penColor",d.penColor?:JSONObject.NULL)
            .put("customCover",customCoverJson(d.customCover))
            .apply{writeTemplatePresentation(d.templatePresentation,d.body);d.documentVisuals.writeTo(this);writeRows(d.checklistRows,d.body,d.checklist,d.templatePresentation?.layoutAttached==true);if(visuals.length()>0)put("visualAssets",visuals);d.legacyTextSource?.let{put("legacyTextSource",it)}
                d.paperCoverIndex?.let{put("paperCoverIndex",it)}
                d.checklistDueAt?.let{put("checklistDueAt",it)};d.hideCover?.let{put("hideCover",it)}
                if(d.stickers.isNotEmpty())put("stickerPlacements",noteStickersJson(d.stickers))
                handoff?.let{put("mediaHandoff",JSONArray(it.encode()))}}
        return o
    }

    fun encodeDraftRecord(d:Draft,handoff:MediaHandoffTicket?=null):ByteArray {
        val bytes=strictLocalJsonBytes(encodeDraftObject(d,handoff))
        if((!d.documentVisuals.empty||d.original?.documentVisuals?.empty==false)&&bytes.size>MAX_PAPER_NOTEBOOK_EXPORT_BYTES)throw InvalidNotebook()
        if(decodeDraftRecord(bytes)!=(d to handoff))throw InvalidNotebook()
        return bytes
    }
}
