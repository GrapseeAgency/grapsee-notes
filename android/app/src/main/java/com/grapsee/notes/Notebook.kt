package com.grapsee.notes

import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.attribute.BasicFileAttributes
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.WRITE
import java.nio.file.StandardOpenOption.READ
import java.text.Normalizer
import java.util.Locale
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

data class Note(val id: String, val title: String, val body: String, val updated: Long, val folderId: String? = null,
    val pinned:Boolean=false, val favorite:Boolean=false, val archived:Boolean=false,
    val tags:List<String> = emptyList(), val attachments:List<NoteAttachment> = emptyList(), val viewed:Long?=null,val artIndex:Int?=null,val created:Long=updated,val checklist:Boolean=false,val committedDraftId:String?=null,val richVersion:Int?=null,val runs:List<RichRun> = emptyList(),
    // Exact ambiguous legacy bytes retained on first explicit rich migration only.
    val legacyTextSource:String?=null,
    val themeIndex:Int?=null,val paperColor:String?=null,val penColor:String?=null,val customCover:CustomNoteCover?=null,
    val paperCoverIndex:Int?=null,val checklistDueAt:Long?=null,
    val archivedAt:Long?=null,val hideCover:Boolean?=null,
    val stickers:List<NoteStickerPlacement> = emptyList(),
    val templatePresentation:PaperTemplatePresentation?=null,val documentVisuals:PaperDocumentVisuals=PaperDocumentVisuals(),val checklistRows:PaperChecklistRows?=null) {
    val rich get()=richVersion==1
    val displayTitle get() = title.trim().ifEmpty { "Untitled note" }
}
const val noteAppearanceCount=20
/** Highest notebook schema understood by this reader; writer remains conditional. */
internal const val notebookReadSchemaVersion=13
/** Stable explicit Paper cover choices: p5 thumbnail, p6, p7. Not automatic identities. */
const val paperNoteCoverCount=13
const val paperFolderIllustrationCount=9
private val noteColorPattern=Regex("^#[0-9A-F]{6}$")
fun validNoteColor(value:String):Boolean=noteColorPattern.matches(value)
fun canonicalNoteColor(value:String):String?=value.uppercase(Locale.ROOT).takeIf(::validNoteColor)
fun validNoteAppearance(artIndex:Int?,themeIndex:Int?,paperColor:String?,penColor:String?,customCover:CustomNoteCover?=null,paperCoverIndex:Int?=null,hideCover:Boolean?=null):Boolean =
    (artIndex==null||artIndex in 0 until noteAppearanceCount)&&
    (themeIndex==null||themeIndex in 0 until noteAppearanceCount)&&
    (paperColor==null||validNoteColor(paperColor))&&(penColor==null||validNoteColor(penColor))&&
    (customCover==null||artIndex==null&&customCover.isValid)&&
    (paperCoverIndex==null||paperCoverIndex in 0 until paperNoteCoverCount&&artIndex==null&&customCover==null)&&
    (hideCover==null||hideCover==true&&artIndex==null&&customCover==null&&paperCoverIndex==null)

/** Search and share use displayed content, not the checklist storage escape.
 * Legacy notes remain byte-for-byte as saved until an explicit rich migration. */
fun visibleNoteBody(note:Note,includeTaskState:Boolean=false):String =
    if(note.rich&&note.checklist)note.body.split('\n').joinToString("\n"){line->
        checklistTask(line)?.let{task->
            (if(includeTaskState)if(task.checked)"☑ " else "☐ " else "")+task.text
        }?:checklistProseText(line)
    }else note.body

/** Hidden hyperlink targets are real user metadata, not display markup.
 * Search includes them and deliberate plain-text sharing preserves them. */
private fun noteLinkTargets(note:Note):List<String> = if(!note.rich)emptyList()else note.runs
    .asSequence().filter{it.key=="link"&&validRichLink(it.value)}
    .sortedWith(compareBy<RichRun>{it.start}.thenBy{it.end})
    .map{it.value}.distinct().toList()
fun searchableNoteText(note:Note):String =
    (listOf(visibleNoteBody(note))+noteLinkTargets(note)).joinToString("\n")
fun plainShareNoteBody(note:Note):String{
    val visible=visibleNoteBody(note,includeTaskState=true)
    val hidden=noteLinkTargets(note).filterNot{visible.contains(it)}
    return if(hidden.isEmpty())visible else listOf(visible,"Links:\n"+hidden.joinToString("\n")).filter{it.isNotEmpty()}.joinToString("\n\n")
}

/** Automatic preserves existing UUID-based thumbnails; explicit choices 0..9. */
fun noteArtworkIndex(note:Note):Int=note.artIndex?:Math.floorMod(note.id.hashCode(),8)

data class NoteFolder(val id: String, val name: String, val art: Int,
    val color:Int=0, val icon:Int=0, val description:String="", val cover:Int=-1,
    val paperIllustration:Int?=null,val pinned:Boolean=false,val parentId:String?=null,
    val customCover:CustomNoteCover?=null,val catalogArtworkID:String?=null,val catalogArtworkSHA256:String?=null) {
    val hasPaperMetadata get()=paperIllustration!=null||pinned||parentId!=null||customCover!=null
    val hasCatalogArtwork get()=catalogArtworkID!=null||catalogArtworkSHA256!=null
    internal val validCatalogArtwork:Boolean by lazy(LazyThreadSafetyMode.SYNCHRONIZED){
        val image=customCover
        if(!hasCatalogArtwork)true else if(catalogArtworkID?.matches(Regex("[a-z0-9][a-z0-9:_-]{0,127}"))!=true ||
            catalogArtworkSHA256?.matches(Regex("[0-9a-f]{64}"))!=true || paperIllustration!=null || image==null || !image.isValid)false
        else image.bytes().let{paperAssetSha256(it)==catalogArtworkSHA256&&validPaperAlphaPng(it,image.width,image.height)}
    }
}

/** Only immediate children, pinned first. Sorting does not mutate durable order. */
fun orderedChildFolders(folders:List<NoteFolder>,parentId:String?=null,alphabetical:Boolean=false):List<NoteFolder> {
    val children=folders.filter{it.parentId==parentId}
    return if(alphabetical)children.sortedWith(compareByDescending<NoteFolder>{it.pinned}.thenBy{key(it.name)})
    else children.sortedByDescending{it.pinned}
}

/** Iterative traversal: corrupted/cyclic inputs cannot recurse indefinitely. */
fun folderDescendantIds(folders:List<NoteFolder>,rootId:String):Set<String> {
    val grouped=folders.groupBy{it.parentId}
    val seen=linkedSetOf(rootId)
    val pending=java.util.ArrayDeque<String>()
    pending.add(rootId)
    while(pending.isNotEmpty()){
        for(child in grouped[pending.removeFirst()].orEmpty())if(seen.add(child.id))pending.add(child.id)
    }
    seen.remove(rootId)
    return seen
}
enum class NoteAttachmentKind { FILE, IMAGE, SCAN, AUDIO, DRAWING }
data class NoteAttachment(val id:String,val name:String,val mime:String,val size:Long,val uri:String,
    val addedAt:Long?=null,val sourceKind:NoteAttachmentKind?=null) {
    /** Unknown old metadata stays nil; filename is never scan provenance. */
    val hasPaperMetadata get()=addedAt!=null||sourceKind!=null
}
internal fun noteAttachmentJson(a:NoteAttachment):JSONObject=JSONObject().put("id",a.id).put("name",a.name)
    .put("mime",a.mime).put("size",a.size).put("uri",a.uri).apply{
        a.addedAt?.let{put("addedAt",it)};a.sourceKind?.let{put("sourceKind",it.name)}
    }
internal fun readNoteAttachment(a:JSONObject,allowPaperMetadata:Boolean):NoteAttachment{
    if(!allowPaperMetadata&&(a.has("addedAt")||a.has("sourceKind")))throw InvalidNotebook()
    val kind=if(a.isNull("sourceKind"))null else NoteAttachmentKind.entries.firstOrNull{it.name==a.string("sourceKind")}?:throw InvalidNotebook()
    return NoteAttachment(a.string("id"),a.string("name"),a.string("mime"),a.long("size"),a.string("uri"),
        if(a.isNull("addedAt"))null else a.long("addedAt"),kind)
}
data class NoteTag(val id:String,val name:String,val color:Int=0,val pinned:Boolean=false)
enum class PaperCollectionRuleKind { TAG, ATTACHMENT, CHECKLIST, LOCATION, EDITED_WITHIN_DAYS }
data class PaperCollectionRule(val kind:PaperCollectionRuleKind,val value:String)
data class NoteCollection(val id:String,val name:String,val description:String="",val tagIds:List<String> = emptyList(),val requireAll:Boolean=false,val hasAttachments:Boolean=false,
    val rules:List<PaperCollectionRule>?=null) {
    /** Real initial tags on a deliberate New note from this collection; no invented attachment/task. */
    val initialTagIds:List<String> get()=rules?.filter{it.kind==PaperCollectionRuleKind.TAG}?.map{it.value}?.distinct()?:tagIds
}
private fun validPaperRules(rules:List<PaperCollectionRule>,snapshot:NotebookSnapshot):Boolean =
    rules.size<=20&&rules.distinct().size==rules.size&&rules.all{rule->when(rule.kind){
        PaperCollectionRuleKind.TAG -> snapshot.tags.any{it.id==rule.value}
        PaperCollectionRuleKind.ATTACHMENT -> rule.value in setOf("has","none")
        PaperCollectionRuleKind.CHECKLIST -> rule.value in setOf("open","complete","any")
        PaperCollectionRuleKind.LOCATION -> rule.value in setOf("active","all","archived","unfiled")||
            rule.value.startsWith("folder:")&&snapshot.folders.any{it.id==rule.value.removePrefix("folder:")}
        PaperCollectionRuleKind.EDITED_WITHIN_DAYS -> rule.value.toIntOrNull()?.let{it in 1..3650&&it.toString()==rule.value}==true
    }}
fun paperCollectionPreview(snapshot:NotebookSnapshot,rules:List<PaperCollectionRule>,requireAll:Boolean,now:Long=System.currentTimeMillis()):List<Note> {
    if(!validPaperRules(rules,snapshot))return emptyList()
    val explicitLocation=rules.any{it.kind==PaperCollectionRuleKind.LOCATION}
    fun matches(note:Note,rule:PaperCollectionRule):Boolean=when(rule.kind){
        PaperCollectionRuleKind.TAG -> rule.value in note.tags
        PaperCollectionRuleKind.ATTACHMENT -> if(rule.value=="has")note.attachments.isNotEmpty() else note.attachments.isEmpty()
        PaperCollectionRuleKind.CHECKLIST -> {
            val tasks=if(note.rich&&!note.checklist)emptyList()else note.body.lineSequence().mapNotNull(::checklistTask).filter{it.text.isNotBlank()}.toList()
            when(rule.value){
                "open"->tasks.any{!it.checked}
                "complete"->tasks.isNotEmpty()&&tasks.all{it.checked}
                else->tasks.isNotEmpty()
            }
        }
        PaperCollectionRuleKind.LOCATION -> when(rule.value){
            "active"->!note.archived
            "all"->true
            "archived"->note.archived
            "unfiled"->note.folderId==null
            else->note.folderId==rule.value.removePrefix("folder:")
        }
        PaperCollectionRuleKind.EDITED_WITHIN_DAYS -> {
            val end=java.time.Instant.ofEpochMilli(now)
            val start=end.minus(rule.value.toLong(),java.time.temporal.ChronoUnit.DAYS)
            val stamp=java.time.Instant.ofEpochMilli(note.updated)
            !stamp.isBefore(start)&&!stamp.isAfter(end)
        }
    }
    return snapshot.notes.filter{note->
        (explicitLocation||!note.archived)&&(rules.isEmpty()||
            (if(requireAll)rules.all{matches(note,it)}else rules.any{matches(note,it)}))
    }.sortedWith(compareByDescending<Note>{it.updated}.thenBy{it.id})
}
/** Full original record survives trash; expiry is information, not an auto-purge action. */
data class DeletedNote(val note:Note,val deletedAt:Long) {
    val id get()=note.id
    fun eligibleForPermanentDelete(now:Long=System.currentTimeMillis()):Boolean =
        !java.time.Instant.ofEpochMilli(now).isBefore(java.time.Instant.ofEpochMilli(deletedAt).plus(java.time.Duration.ofDays(30)))
}
data class NoteRevision(val id:String,val note:Note,val capturedAt:Long) {
    val noteId get()=note.id
}
data class NotebookSnapshot(val notes: List<Note>, val folders: List<NoteFolder>,
    val tags:List<NoteTag> = emptyList(), val collections:List<NoteCollection> = emptyList(),
    val recentSearches:List<String> = emptyList(),
    val deletedNotes:List<DeletedNote> = emptyList(),val revisions:List<NoteRevision> = emptyList())
data class NotebookSearchResult(val notes:List<Note>, val folders:List<NoteFolder>, val tags:List<NoteTag>, val collections:List<NoteCollection>)

private fun key(s:String)=Normalizer.normalize(s.trim(),Normalizer.Form.NFC).lowercase(Locale.ROOT)
val smartCollections=listOf(
    NoteCollection("today","Today","Notes created or updated today"),
    NoteCollection("favorites","Favorites","Your pinned and starred notes"),
    NoteCollection("recent","Recent","Recently viewed and updated notes"),
    NoteCollection("archived","Archived","Your archived notes")
)
fun collectionNotes(snapshot:NotebookSnapshot,id:String,now:Long=System.currentTimeMillis()):List<Note> {
    val active=snapshot.notes.filterNot { it.archived }
    val result=when(id) {
        "today" -> { val today=java.time.Instant.ofEpochMilli(now).atZone(java.time.ZoneId.systemDefault()).toLocalDate()
            active.filter {java.time.Instant.ofEpochMilli(it.updated).atZone(java.time.ZoneId.systemDefault()).toLocalDate()==today} }
        "favorites" -> active.filter { it.favorite || it.pinned }
        "recent" -> {
            val beginning=java.time.Instant.ofEpochMilli(now).atZone(java.time.ZoneId.systemDefault())
                .minusDays(7).toInstant().toEpochMilli()
            active.filter { maxOf(it.updated,it.viewed?:it.updated) in beginning..now }
        }
        "archived" -> snapshot.notes.filter {it.archived}
        else -> snapshot.collections.firstOrNull {it.id==id}?.let { c ->
            c.rules?.let{paperCollectionPreview(snapshot,it,c.requireAll,now)}?:
                active.filter {n -> (!c.hasAttachments||n.attachments.isNotEmpty()) && (if (c.tagIds.isEmpty()) true else if(c.requireAll) c.tagIds.all {it in n.tags} else c.tagIds.any {it in n.tags}) }
        } ?: emptyList()
    }
    return result.sortedWith(compareByDescending<Note>{if(id=="recent")maxOf(it.updated,it.viewed?:Long.MIN_VALUE) else it.updated}.thenBy {it.id})
}
fun searchNotebook(snapshot:NotebookSnapshot,query:String):NotebookSearchResult {
    val term=key(query); fun match(s:String)=key(s).contains(term)
    val tagIds=snapshot.tags.filter {match(it.name)}.map {it.id}.toSet()
    val notes=snapshot.notes.filter { !it.archived && (match(it.title)||match(searchableNoteText(it))||it.tags.any {id->id in tagIds}) }
        .sortedWith(compareByDescending<Note>{it.updated}.thenBy {it.id})
    return NotebookSearchResult(notes,snapshot.folders.filter {match(it.name)||match(it.description)},
        snapshot.tags.filter {match(it.name)},(smartCollections+snapshot.collections).filter {match(it.name)||match(it.description)})
}
private fun draftLegacySource(draft:Draft):String? = draft.legacyTextSource?:draft.original?.let{old->
    old.legacyTextSource?:if(!old.rich&&draft.rich){
        val projected=richEditorDraft(Draft(old,old.title,old.body))
        old.body.takeIf{projected.body!=it||projected.checklist!=old.checklist}
    }else null
}
/** A replay is idempotent only when the same identity represents the exact
 * same user content. Two editors can hold different text under one draft ID. */
fun committedDraftMatches(note:Note,draft:Draft):Boolean =
    note.committedDraftId==draft.draftId&&
        (note.id==draft.draftId||note.id==draft.original?.id)&&
        note.title==draft.title&&note.body==draft.body&&note.folderId==draft.folderId&&
        note.pinned==draft.pinned&&note.favorite==draft.favorite&&note.archived==(draft.original?.archived?:draft.newArchived)&&
        note.tags==draft.tags&&note.attachments==draft.attachments&&note.stickers==draft.stickers&&note.templatePresentation==draft.templatePresentation&&note.documentVisuals==draft.documentVisuals&&note.checklistRows==(if(draft.original!=null&&note.id==draft.draftId&&note.id!=draft.original.id)draft.checklistRows?.copied(draft.draftId)else draft.checklistRows)&&note.artIndex==draft.artIndex&&note.customCover==draft.customCover&&note.paperCoverIndex==draft.paperCoverIndex&&note.checklistDueAt==draft.checklistDueAt&&note.hideCover==draft.hideCover&&
        note.themeIndex==draft.themeIndex&&note.paperColor==draft.paperColor&&note.penColor==draft.penColor&&
        note.checklist==draft.checklist&&note.richVersion==draft.richVersion&&note.runs==draft.runs&&
        note.legacyTextSource==draftLegacySource(draft)

/** Current editor and every undo/redo snapshot may still own an actual
 * URI even when another Activity has unlinked its persisted note. */
internal fun liveEditorAttachmentUris(active:Draft?,undo:List<Draft>,redo:List<Draft>):Set<String> =
    (listOfNotNull(active)+undo+redo).flatMap{it.attachments+it.original?.attachments.orEmpty()}.map{it.uri}.toSet()

/** Protect only actual live, unsaved media references across Activity
 * instances. Durable notebook/draft references are checked separately on IO.
 * The lock covers the final grant acquire/release, not disk parsing. */
internal class LiveAttachmentReferenceGuard {
    private val owners=java.util.IdentityHashMap<Any,Set<String>>()
    @Synchronized fun publish(owner:Any,uris:Set<String>){
        if(uris.isEmpty())owners.remove(owner)else owners[owner]=uris.toSet()
    }
    @Synchronized fun <T> claim(owner:Any,uri:String,acquire:()->T):T{
        owners[owner]=owners[owner].orEmpty()+uri
        return acquire()
    }
    @Synchronized fun forget(owner:Any){owners.remove(owner)}
    @Synchronized fun releaseIfUnreferenced(uri:String,release:()->Unit):Boolean{
        if(owners.values.any{uri in it})return false
        release();return true
    }
}
internal val liveAttachmentReferences=LiveAttachmentReferenceGuard()

/** Release only grants removed from the app's own persisted reference graph. */
fun unreferencedAttachmentUris(before:List<Note>,after:List<Note>):Set<String> =
    before.flatMap {it.attachments}.map {it.uri}.toSet() -
        after.flatMap {it.attachments}.map {it.uri}.toSet()

/** Durable reference graph includes reversible trash and every real historical revision.
 * Keep separately persisted draft/media and live editor guards in the caller too. */
fun NotebookSnapshot.referencedAttachmentUris():Set<String> =
    (notes.asSequence()+deletedNotes.asSequence().map{it.note}+revisions.asSequence().map{it.note})
        .flatMap{it.attachments.asSequence()}.map{it.uri}.toSet()
fun unreferencedAttachmentUris(before:NotebookSnapshot,after:NotebookSnapshot):Set<String> =
    before.referencedAttachmentUris()-after.referencedAttachmentUris()
/** Small metadata-only queue used by SavedStateHandle, not file bytes. A
 * picker-result replay after a committed write is identified by attachment ID. */
internal fun encodePendingAttachments(items:List<Pair<String,NoteAttachment>>):ArrayList<String> {
    val v2=items.any{it.second.hasPaperMetadata}
    val content=items.flatMap{(note,a)->
        val base=listOf(note,a.id,a.name,a.mime,a.size.toString(),a.uri)
        if(v2)base+listOf(a.addedAt?.toString().orEmpty(),a.sourceKind?.name.orEmpty())else base
    }
    return ArrayList(if(v2)listOf("paper-attachment-v2")+content else content)
}
internal fun decodePendingAttachments(fields:List<String>?):MutableList<Pair<String,NoteAttachment>> {
    val values=fields.orEmpty()
    val v2=values.firstOrNull()=="paper-attachment-v2"
    val width=if(v2)8 else 6
    return (if(v2)values.drop(1)else values).chunked(width).mapNotNull{row->
        if(row.size!=width||row[0].isBlank()||row[1].isBlank()||row[2].isBlank()||row[3].isBlank()||!row[5].startsWith("content://"))return@mapNotNull null
        val size=row[4].toLongOrNull()?.takeIf{it>=0}?:return@mapNotNull null
        val added=if(v2&&row[6].isNotEmpty())row[6].toLongOrNull()?:return@mapNotNull null else null
        val kind=if(v2&&row[7].isNotEmpty())NoteAttachmentKind.entries.firstOrNull{it.name==row[7]}?:return@mapNotNull null else null
        row[0] to NoteAttachment(row[1],row[2],row[3],size,row[5],added,kind)
    }.distinctBy{it.second.id}.toMutableList()
}

private fun JSONObject.string(k:String)=get(k) as? String ?: throw InvalidNotebook()
private fun JSONObject.integer(k:String)=get(k) as? Int ?: throw InvalidNotebook()
private fun JSONObject.boolean(k:String)=get(k) as? Boolean ?: throw InvalidNotebook()
private fun JSONObject.long(k:String):Long=when(val v=get(k)){is Long->v;is Int->v.toLong();else->throw InvalidNotebook()}
private fun JSONObject.objects(k:String):List<JSONObject> = (get(k) as? JSONArray ?: throw InvalidNotebook()).let { a -> List(a.length()){a.get(it) as? JSONObject ?: throw InvalidNotebook()} }
private fun JSONObject.strings(k:String):List<String> = (get(k) as? JSONArray ?: throw InvalidNotebook()).let {a->List(a.length()){a.get(it) as? String ?: throw InvalidNotebook()} }
private fun validName(s:String)=s.isNotBlank()&&s.length<=120
private fun validTags(ids:List<String>,all:List<NoteTag>)=ids.distinct().size==ids.size&&ids.all {id->all.any {it.id==id}}
private fun validAttachments(a:List<NoteAttachment>)=a.map{it.id}.distinct().size==a.size&&a.all {
    it.id.isNotBlank()&&it.name.isNotBlank()&&it.mime.isNotBlank()&&it.size>=0&&it.uri.startsWith("content://")
}
private fun validFolder(f:NoteFolder)=f.id.isNotBlank()&&validName(f.name)&&f.art in 0..5&&f.color in 0..31&&f.icon in 0..31&&f.description.length<=1000&&f.cover in -1..15&&
    (f.paperIllustration==null||f.paperIllustration in -1 until paperFolderIllustrationCount)&&
    (f.customCover==null||f.paperIllustration==null&&f.customCover.isValid)&&f.validCatalogArtwork
private fun validFolderGraph(folders:List<NoteFolder>):Boolean {
    val byId=folders.associateBy{it.id}
    if(byId.size!=folders.size)return false
    val finished=hashSetOf<String>()
    for(folder in folders){
        var cursor:String?=folder.id
        val path=hashSetOf<String>()
        while(cursor!=null&&cursor !in finished){
            if(!path.add(cursor))return false
            val node=byId[cursor]?:return false
            cursor=node.parentId
        }
        finished.addAll(path)
    }
    return true
}
private fun validHistoricalNote(note:Note):Boolean =
    runCatching{UUID.fromString(note.id).toString()==note.id}.getOrDefault(false)&&
    (note.title.isNotBlank()||note.body.isNotBlank()||note.attachments.isNotEmpty()||note.customCover?.isValid==true||note.stickers.isNotEmpty()||!note.documentVisuals.empty)&&
    (note.checklistRows?.valid(note.body,note.checklist,note.templatePresentation?.layoutAttached==true)!=false)&&runCatching{note.documentVisuals.checked()}.isSuccess&&validNoteStickers(note.stickers)&&(note.templatePresentation?.isValid(note.body)!=false)&&
    note.tags.distinct().size==note.tags.size&&note.tags.all{it.isNotBlank()}&&validAttachments(note.attachments)&&
    validNoteAppearance(note.artIndex,note.themeIndex,note.paperColor,note.penColor,note.customCover,note.paperCoverIndex,note.hideCover)&&
    (note.richVersion==null&&note.runs.isEmpty()&&note.legacyTextSource==null||note.richVersion==1&&validRichRuns(note.body,note.runs))&&
    (note.archived||note.archivedAt==null)

private fun validCatalog(snapshot:NotebookSnapshot):Boolean {
    val t=snapshot.tags; val c=snapshot.collections
    val noteIDs=snapshot.notes.map{it.id}+snapshot.deletedNotes.map{it.id}
    if(noteIDs.distinct().size!=noteIDs.size||
        !snapshot.deletedNotes.all{validHistoricalNote(it.note)}||
        snapshot.revisions.map{it.id}.distinct().size!=snapshot.revisions.size||
        !snapshot.revisions.all{it.id.isNotBlank()&&it.noteId in noteIDs&&validHistoricalNote(it.note)})return false
    return snapshot.folders.all(::validFolder)&&validFolderGraph(snapshot.folders)&&snapshot.folders.map{key(it.name)}.distinct().size==snapshot.folders.size&&
        t.map{it.id}.distinct().size==t.size&&t.map{key(it.name)}.distinct().size==t.size&&t.all {it.id.isNotBlank()&&validName(it.name)&&it.color in 0..31}&&
        c.map{it.id}.distinct().size==c.size&&c.map{key(it.name)}.distinct().size==c.size&&c.all {it.id.isNotBlank()&&smartCollections.none {s->s.id==it.id}&&validName(it.name)&&it.description.length<=1000&&validTags(it.tagIds,t)&&(it.rules?.let{rules->validPaperRules(rules,snapshot)}?:true)}&&
        snapshot.notes.all {validTags(it.tags,t)&&validHistoricalNote(it)&&
            (it.folderId==null||snapshot.folders.any{f->f.id==it.folderId})}&&
        snapshot.recentSearches.size<=20&&snapshot.recentSearches.all {it.isNotBlank()&&it.length<=200}&&snapshot.recentSearches.map(::key).distinct().size==snapshot.recentSearches.size
}
val starterFolders = listOf("Personal", "Work", "Study", "Projects", "Ideas", "Reading")
    .mapIndexed { index, name -> NoteFolder(name.lowercase(Locale.ROOT), name, index) }

fun searchNotes(notes: List<Note>, query: String): List<Note> {
    fun key(s: String) = Normalizer.normalize(s, Normalizer.Form.NFC).lowercase(Locale.ROOT)
    val term = key(query.trim())
    return notes.filter { term.isEmpty() || key(it.title).contains(term) || key(searchableNoteText(it)).contains(term) }
        .sortedWith(compareByDescending<Note> { it.updated }.thenBy { it.id })
}

class NotebookChanged : IOException("Notebook changed on disk")
class InvalidNotebook : IOException("Unreadable notebook")

internal const val MAX_PAPER_NOTEBOOK_EXPORT_BYTES=64*1024*1024

/** One app-private book; callers show a new snapshot only after an atomic write succeeds. */
class Notebook(
    private val file: Path,
    private val newId: () -> String = { UUID.randomUUID().toString() },
    private val now: () -> Long = System::currentTimeMillis
) {
    private companion object { val writerLock = Any() }

    internal var deskBeforeWrite:((Note?,Note,Boolean,Map<String,Any?>?)->Unit)?=null
    internal fun <T> withDeskExpected(expected:NotebookSnapshot,read:()->T):T=synchronized(writerLock){
        if(readLocked()!=expected)throw NotebookChanged();read()
    }
    internal fun linkOrdinaryRows(expected:NotebookSnapshot,n:Note):NotebookSnapshot=mutate(expected){src->
        require(n in src.notes&&!n.archived&&n.checklistRows==null)
        val tracked=requireNotNull(PaperChecklistRows.migrate(n)){"Only real ordinary checkbox rows can be linked"}
        src.copy(notes=src.notes.map{if(it==n)n.copy(checklistRows=tracked)else it})
    }
    internal fun setDeskTask(expected:NotebookSnapshot,n:Note,line:Int,stage:String,due:String?,rowId:String):NotebookSnapshot=synchronized(writerLock){
        val current=readLocked();if(current!=expected||n !in current.notes||n.archived)throw NotebookChanged()
        val raw=n.body.split('\n');require(line in raw.indices)
        val before=checklistTask(raw[line])?:throw NotebookChanged();require(before.checked!=(stage=="done"))
        val re=Regex("""^\s*(?:[-*+] |\d+[.)] )\[([ xX])\]""").find(raw[line])?:throw NotebookChanged()
        val replacement=raw[line].replaceRange(re.groups[1]!!.range,if(stage=="done")"x" else " ")
        val newBody=raw.toMutableList().apply{set(line,replacement)}.joinToString("\n")
        val stamp=now();val dd=Draft(n,n.title,n.body);val meta=if(n.templatePresentation?.layoutAttached==true)null else paperRowsEdit(dd,dd.copy(body=newBody),"toggle",line,at=stamp).checklistRows
        val nextNote=n.copy(updated=stamp,body=newBody,checklistRows=meta,runs=if(n.rich)replaceRichText(n.body,newBody,n.runs).runs else n.runs)
        val next=withHistory(current,current.copy(notes=current.notes.map{if(it.id==n.id)nextNote else it}))
        require(validCatalog(next));deskBeforeWrite?.invoke(n,nextNote,false,mapOf("id" to rowId,"line" to line,"stage" to stage,"due" to due,"zone" to java.time.ZoneId.systemDefault().id))
        writeLocked(next);next
    }

    fun read(): List<Note> = snapshot().notes
    fun snapshot(): NotebookSnapshot = synchronized(writerLock) { readLocked() }

    /** Exact validated file bytes, acquired under the same lock as writes.
     * No serializer, migration, source write or sidecar lookup is involved. */
    internal fun validatedExportBytes(expected:NotebookSnapshot,maximumBytes:Int=MAX_PAPER_NOTEBOOK_EXPORT_BYTES):ByteArray=synchronized(writerLock){
        require(maximumBytes in 1..MAX_PAPER_NOTEBOOK_EXPORT_BYTES)
        val attrs=Files.readAttributes(file,BasicFileAttributes::class.java,LinkOption.NOFOLLOW_LINKS)
        val size=attrs.size()
        if(!attrs.isRegularFile||size<=0L||size>maximumBytes.toLong())throw InvalidNotebook()
        val bytes=ByteArray(size.toInt())
        Files.newInputStream(file,READ,LinkOption.NOFOLLOW_LINKS).use{input->
            var offset=0
            while(offset<bytes.size){val n=input.read(bytes,offset,bytes.size-offset);if(n<=0)throw NotebookChanged();offset+=n}
            if(input.read()!=-1)throw NotebookChanged()
        }
        if(decodeNotebook(bytes)!=expected)throw NotebookChanged()
        bytes
    }

    private fun readLocked(): NotebookSnapshot {
        val bytes=readLocalRegularFile(file)?:return NotebookSnapshot(emptyList(),starterFolders)
        return decodeNotebook(bytes)
    }
    private fun decodeNotebook(bytes:ByteArray):NotebookSnapshot {
        val root=strictLocalJsonObject(bytes)
        // Android's JSONObject getters coerce strings; reject malformed known fields instead.
        val version = root.get("version") as? Int ?: throw InvalidNotebook()
        if (version !in 1..notebookReadSchemaVersion) throw InvalidNotebook()
        val documents=PaperVisualTable(root,version>=12)
        val hasCatalog=version>=3
        val stickerAssets=NotebookStickerAssets.read(root,version>=11)
        if(version<11){
            val declared=root.optJSONArray("folders")
            if(declared!=null&&(0 until declared.length()).any{index->
                declared.optJSONObject(index)?.let{it.has("catalogArtworkID")||it.has("catalogArtworkSHA256")}==true
            })throw InvalidNotebook()
        }
        val folders = if (version == 1) starterFolders else {
            val entries = root.get("folders") as? JSONArray ?: throw InvalidNotebook()
            List(entries.length()) { index ->
                val row = entries.get(index) as? JSONObject ?: throw InvalidNotebook()
                val id = row.get("id") as? String ?: throw InvalidNotebook()
                val name = row.get("name") as? String ?: throw InvalidNotebook()
                val art = row.get("art") as? Int ?: throw InvalidNotebook()
                if (id.isBlank() || name.isBlank() || name.length > 120 || art !in 0..5) throw InvalidNotebook()
                val paperKeys=listOf("paperIllustration","pinned","parentId","customCover")
                if(version<11&&(row.has("catalogArtworkID")||row.has("catalogArtworkSHA256")))throw InvalidNotebook()
                if(version<7&&paperKeys.any{row.has(it)})throw InvalidNotebook()
                if(hasCatalog) NoteFolder(id,name,art,row.integer("color"),row.integer("icon"),row.string("description"),row.integer("cover"),
                    if(row.isNull("paperIllustration"))null else row.integer("paperIllustration"),
                    if(row.has("pinned"))row.boolean("pinned")else false,
                    if(row.isNull("parentId"))null else row.string("parentId"),readCustomCover(row),
                    if(row.has("catalogArtworkID"))row.string("catalogArtworkID") else null,
                    if(row.has("catalogArtworkSHA256"))row.string("catalogArtworkSHA256") else null) else NoteFolder(id, name, art)
            }.also { list ->
                if (list.map { it.id }.toSet().size != list.size ||
                    list.map { it.name.lowercase(Locale.ROOT) }.toSet().size != list.size) throw InvalidNotebook()
            }
        }
        fun decodeNote(row:JSONObject):Note {
            // Never silently accept rich attributes under an old schema.
            if(version>=4){
                if(!row.has("richVersion")||!row.has("runs"))throw InvalidNotebook()
            }else if(row.has("richVersion")||row.has("runs")||row.has("legacyTextSource"))throw InvalidNotebook()
            val appearanceFields=listOf("themeIndex","paperColor","penColor")
            if(version>=5){
                if(!appearanceFields.all{row.has(it)})throw InvalidNotebook()
            }else{
                if(appearanceFields.any{row.has(it)})throw InvalidNotebook()
                if(!row.isNull("artIndex")&&row.integer("artIndex") !in 0..9)throw InvalidNotebook()
                if(richRunsFromJson(row).any{it.key=="lead-word"})throw InvalidNotebook()
            }
            if(version>=6){if(!row.has("customCover"))throw InvalidNotebook()}
            else if(row.has("customCover"))throw InvalidNotebook()
            if(version<7&&row.has("paperCoverIndex"))throw InvalidNotebook()
            if(version<8&&!row.isNull("paperCoverIndex")&&row.integer("paperCoverIndex")>=3)throw InvalidNotebook()
            if(version<9&&((!row.isNull("paperCoverIndex")&&row.integer("paperCoverIndex")>=5)||row.has("checklistDueAt")||row.has("hideCover")))throw InvalidNotebook()
            val id = row.get("id") as? String ?: throw InvalidNotebook()
            val title = row.get("title") as? String ?: throw InvalidNotebook()
            val body = row.get("body") as? String ?: throw InvalidNotebook()
            val stamp = row.get("updatedAt")
            val time = when (stamp) { is Long -> stamp; is Int -> stamp.toLong(); else -> throw InvalidNotebook() }
            val cover=readCustomCover(row)
            val stickers=readNoteStickers(row,version>=11,stickerAssets)
            val visuals=documents.read(row)
            if(row.has("checklistRows")&&version<13)throw InvalidNotebook()
            if (UUID.fromString(id).toString() != id ||
                (title.isBlank() && body.isBlank() && (!hasCatalog || row.objects("attachments").isEmpty()) && cover==null && stickers.isEmpty() && visuals.empty)) throw InvalidNotebook()
            val folder = if (version == 1 || row.isNull("folderId")) null else
                row.get("folderId") as? String ?: throw InvalidNotebook()
            if(version<10&&(row.has("archivedAt")||(!row.isNull("paperCoverIndex")&&row.integer("paperCoverIndex")>=10)))throw InvalidNotebook()
            return if(hasCatalog) Note(id,title,body,time,folder,row.boolean("pinned"),row.boolean("favorite"),row.boolean("archived"),row.strings("tags"),
                row.objects("attachments").map {a->readNoteAttachment(a,version>=9)},
                if(row.isNull("viewedAt"))null else row.long("viewedAt"),
                if(row.isNull("artIndex"))null else row.integer("artIndex"),
                if(row.isNull("createdAt"))time else row.long("createdAt"),
                if(row.has("checklist"))row.boolean("checklist") else false,
                if(row.isNull("committedDraftId"))null else row.string("committedDraftId"),
                if(row.isNull("richVersion"))null else row.integer("richVersion"),richRunsFromJson(row),
                if(row.isNull("legacyTextSource"))null else row.string("legacyTextSource"),
                if(row.isNull("themeIndex"))null else row.integer("themeIndex"),
                if(row.isNull("paperColor"))null else row.string("paperColor"),
                if(row.isNull("penColor"))null else row.string("penColor"),cover,
                if(row.isNull("paperCoverIndex"))null else row.integer("paperCoverIndex"),
                if(row.isNull("checklistDueAt"))null else row.long("checklistDueAt"),
                if(row.isNull("archivedAt"))null else row.long("archivedAt"),if(row.isNull("hideCover"))null else row.boolean("hideCover"),stickers,readTemplatePresentation(row,version>=12,body),visuals,PaperChecklistRows.read(row,version>=13,body,row.optBoolean("checklist"),row.optJSONObject("templatePresentation")?.optBoolean("layoutAttached")==true))
            else Note(id, title, body, time, folder)
        }
        val notes=root.objects("notes").map(::decodeNote)
        if(notes.map{it.id}.distinct().size!=notes.size||notes.any{n->n.folderId!=null&&folders.none{it.id==n.folderId}})throw InvalidNotebook()
        if(version<10&&(root.has("deletedNotes")||root.has("revisions")))throw InvalidNotebook()
        val deleted=if(!root.has("deletedNotes"))emptyList()else root.objects("deletedNotes").map{row->
            if(row.keys().asSequence().toSet()!=setOf("note","deletedAt"))throw InvalidNotebook()
            DeletedNote(decodeNote(row.get("note") as? JSONObject?:throw InvalidNotebook()),row.long("deletedAt"))
        }
        val revisions=if(!root.has("revisions"))emptyList()else root.objects("revisions").map{row->
            if(row.keys().asSequence().toSet()!=setOf("id","note","capturedAt"))throw InvalidNotebook()
            NoteRevision(row.string("id"),decodeNote(row.get("note") as? JSONObject?:throw InvalidNotebook()),row.long("capturedAt"))
        }
        val snapshot=if(hasCatalog) NotebookSnapshot(notes,folders,
            root.objects("tags").map{tag->
                if(version<8&&tag.has("pinned"))throw InvalidNotebook()
                NoteTag(tag.string("id"),tag.string("name"),tag.integer("color"),if(tag.has("pinned"))tag.boolean("pinned")else false)
            },
            root.objects("collections").map{c->
                if(version<8&&c.has("rules"))throw InvalidNotebook()
                NoteCollection(c.string("id"),c.string("name"),c.string("description"),c.strings("tagIds"),c.boolean("requireAll"),
                    if(c.has("hasAttachments"))c.boolean("hasAttachments") else false,
                    if(!c.has("rules"))null else c.objects("rules").map{r->
                        if(r.keys().asSequence().toSet()!=setOf("kind","value"))throw InvalidNotebook()
                        val kind=PaperCollectionRuleKind.entries.firstOrNull{it.name==r.string("kind")}?:throw InvalidNotebook()
                        PaperCollectionRule(kind,r.string("value"))
                    })
            },
            root.strings("recentSearches"),deleted,revisions) else NotebookSnapshot(notes,folders)
        require((version==13)==(notes.any{it.checklistRows!=null}||deleted.any{it.note.checklistRows!=null}||revisions.any{it.note.checklistRows!=null}))
        stickerAssets.requireAllReferenced();documents.finish()
        if(!validCatalog(snapshot)) throw InvalidNotebook()
        return snapshot
    }

    private fun editedNotes(document:NotebookSnapshot,id:String?,title:String,body:String,folderId:String?,
        newTags:List<String>,newFavorite:Boolean,newArchived:Boolean,newPinned:Boolean,
        newAttachments:List<NoteAttachment> = emptyList()):List<Note> {
        require(title.isNotBlank()||body.isNotBlank()||document.notes.any{it.id==id&&it.stickers.isNotEmpty()}){"Empty note"}
        require(folderId==null||document.folders.any{it.id==folderId})
        val before=document.notes
        if(id==null){
            val key=newId()
            require(UUID.fromString(key).toString()==key&&before.none{it.id==key})
            return before+Note(key,title,body,now(),folderId,pinned=newPinned,favorite=newFavorite,
                archived=newArchived,tags=newTags.toList(),attachments=newAttachments.toList(),archivedAt=if(newArchived)now()else null)
        }
        if(before.none{it.id==id})throw NotebookChanged()
        return before.map{if(it.id==id)it.copy(title=title,body=body,checklistRows=it.checklistRows.takeIf{_->it.body==body},templatePresentation=it.templatePresentation?.let{p->if(p.isValid(body))p else p.detached()},updated=now(),folderId=folderId,runs=if(it.rich)replaceRichText(it.body,body,it.runs).runs else emptyList())else it}
    }

    // Compatibility API; existing callers compare the note list as before.
    fun save(expected: List<Note>, id: String?, title: String, body: String,
             folderId: String? = expected.firstOrNull { it.id == id }?.folderId,
             newTags:List<String> = emptyList(), newFavorite:Boolean=false, newArchived:Boolean=false,newPinned:Boolean=false): List<Note> =
        synchronized(writerLock) {
            val document=readLocked()
            if(document.notes!=expected)throw NotebookChanged()
            val next=editedNotes(document,id,title,body,folderId,newTags,newFavorite,newArchived,newPinned)
            writeLocked(withHistory(document,document.copy(notes=next)))
            next
        }

    // The real editor compares the entire saved catalog, so concurrent folder,
    // tag or collection changes cannot leave it publishing a stale catalog.
    fun saveSnapshot(expected:NotebookSnapshot,id:String?,title:String,body:String,
        folderId:String?=expected.notes.firstOrNull{it.id==id}?.folderId,
        newTags:List<String> = emptyList(),newFavorite:Boolean=false,newArchived:Boolean=false,
        newPinned:Boolean=false,newAttachments:List<NoteAttachment> = emptyList()):NotebookSnapshot =
        mutate(expected){current->current.copy(notes=editedNotes(current,id,title,body,folderId,newTags,newFavorite,newArchived,newPinned,newAttachments))}

    fun commitDraft(expected:NotebookSnapshot,draft:Draft,copyAsNew:Boolean=false):NotebookSnapshot=synchronized(writerLock) {
        val current=readLocked()
        current.notes.firstOrNull{it.committedDraftId==draft.draftId}?.let{saved->
            if(committedDraftMatches(saved,draft))return@synchronized current
            throw NotebookChanged()
        }
        if(current!=expected)throw NotebookChanged()
        require(draft.valid)
        require(draft.folderId==null||current.folders.any{it.id==draft.folderId})
        val original=if(copyAsNew)null else draft.original
        if(original!=null&&current.notes.firstOrNull{it.id==original.id}?.let{it.copy(viewed=original.viewed)}!=original)throw NotebookChanged()
        val target=original?.id?:draft.draftId
        if(original==null&&current.notes.any{it.id==target})throw NotebookChanged()
        val source=draftLegacySource(draft)
        val saved=Note(target,draft.title,draft.body,now(),draft.folderId,
            pinned=draft.pinned,favorite=draft.favorite,archived=draft.original?.archived?:draft.newArchived,
            tags=draft.tags.toList(),attachments=draft.attachments.toList(),viewed=if(original!=null)current.notes.firstOrNull{it.id==target}?.viewed else null,
            artIndex=draft.artIndex,created=if(copyAsNew)now() else original?.created?:draft.created,checklist=draft.checklist,committedDraftId=draft.draftId,richVersion=draft.richVersion,runs=draft.runs.toList(),legacyTextSource=source,
            themeIndex=draft.themeIndex,paperColor=draft.paperColor,penColor=draft.penColor,customCover=draft.customCover,paperCoverIndex=draft.paperCoverIndex,checklistDueAt=draft.checklistDueAt,
            archivedAt=if(original!=null)original.archivedAt else if(draft.original?.archived?:draft.newArchived)now() else null,hideCover=draft.hideCover,stickers=draft.stickers.toList(),templatePresentation=draft.templatePresentation,documentVisuals=draft.documentVisuals,checklistRows=if(copyAsNew)draft.checklistRows?.copied(target)else draft.checklistRows)
        val next=withHistory(current,current.copy(notes=if(original==null)current.notes+saved else current.notes.map{if(it.id==target)saved else it}))
        require(validCatalog(next))
        deskBeforeWrite?.invoke(original,saved,true,null)
        writeLocked(next)
        next
    }
    /** Former delete entry points are now reversible; no attachment grants are dropped here. */
    fun remove(expected:List<Note>,id:String):List<Note> = synchronized(writerLock){
        val current=readLocked()
        if(current.notes!=expected)throw NotebookChanged()
        moveToTrash(current,id).notes
    }
    fun removeSnapshot(expected:NotebookSnapshot,id:String):NotebookSnapshot=moveToTrash(expected,id)

    fun moveToTrash(expected:NotebookSnapshot,id:String,expectedNote:Note?=null):NotebookSnapshot=mutate(expected){current->
        val note=current.notes.firstOrNull{it.id==id}?:throw NotebookChanged()
        if(expectedNote!=null&&note!=expectedNote)throw NotebookChanged()
        current.copy(notes=current.notes.filterNot{it.id==id},deletedNotes=listOf(DeletedNote(note,now()))+current.deletedNotes)
    }
    private fun validateSelected(current:NotebookSnapshot,selected:List<Note>){
        require(selected.isNotEmpty()&&selected.map{it.id}.distinct().size==selected.size)
        if(selected.any{n->current.notes.firstOrNull{it.id==n.id}!=n})throw NotebookChanged()
    }
    fun moveToTrashBatch(expected:NotebookSnapshot,selected:List<Note>):NotebookSnapshot=mutate(expected){current->
        validateSelected(current,selected)
        val ids=selected.map{it.id}.toSet();val time=now()
        current.copy(notes=current.notes.filterNot{it.id in ids},deletedNotes=selected.map{DeletedNote(it,time)}+current.deletedNotes)
    }
    fun restoreArchived(expected:NotebookSnapshot,selected:List<Note>):NotebookSnapshot=mutate(expected){current->
        validateSelected(current,selected);require(selected.all{it.archived})
        val ids=selected.map{it.id}.toSet()
        current.copy(notes=current.notes.map{if(it.id in ids)it.copy(archived=false,archivedAt=null)else it})
    }
    private fun restoredRecord(current:NotebookSnapshot,deleted:DeletedNote,remap:Boolean,folderId:String?,tagIds:List<String>?):Note{
        val note=deleted.note
        require(current.notes.none{it.id==note.id})
        if(!remap)require(folderId==null&&tagIds==null)
        val restored=if(remap)note.copy(folderId=folderId,tags=requireNotNull(tagIds).toList())else note
        require(restored.folderId==null||current.folders.any{it.id==restored.folderId}){"Choose an existing folder before restoring"}
        require(validTags(restored.tags,current.tags)){"Choose existing tags before restoring"}
        return restored
    }
    fun restoreDeleted(expected:NotebookSnapshot,id:String,remap:Boolean=false,folderId:String?=null,tagIds:List<String>?=null):NotebookSnapshot=mutate(expected){current->
        val deleted=current.deletedNotes.firstOrNull{it.id==id}?:throw NotebookChanged()
        val restored=restoredRecord(current,deleted,remap,folderId,tagIds)
        current.copy(notes=current.notes+restored,deletedNotes=current.deletedNotes.filterNot{it.id==id})
    }
    private fun validateDeletedSelected(current:NotebookSnapshot,selected:List<DeletedNote>){
        require(selected.isNotEmpty()&&selected.map{it.id}.distinct().size==selected.size)
        if(selected.any{d->current.deletedNotes.firstOrNull{it.id==d.id}!=d})throw NotebookChanged()
    }
    fun restoreDeletedBatch(expected:NotebookSnapshot,selected:List<DeletedNote>):NotebookSnapshot=mutate(expected){current->
        validateDeletedSelected(current,selected)
        val restored=selected.map{restoredRecord(current,it,false,null,null)}
        val ids=selected.map{it.id}.toSet()
        current.copy(notes=current.notes+restored,deletedNotes=current.deletedNotes.filterNot{it.id in ids})
    }
    fun permanentlyDeleteBatch(expected:NotebookSnapshot,selected:List<DeletedNote>):NotebookSnapshot=mutate(expected){current->
        validateDeletedSelected(current,selected)
        val ids=selected.map{it.id}.toSet()
        current.copy(deletedNotes=current.deletedNotes.filterNot{it.id in ids},revisions=current.revisions.filterNot{it.noteId in ids})
    }
    fun restoreAllDeleted(expected:NotebookSnapshot,expectedDeleted:List<DeletedNote>):NotebookSnapshot=mutate(expected){current->
        if(current.deletedNotes!=expectedDeleted)throw NotebookChanged()
        require(expectedDeleted.isNotEmpty())
        val restored=expectedDeleted.map{restoredRecord(current,it,false,null,null)}
        current.copy(notes=current.notes+restored,deletedNotes=emptyList())
    }
    /** Caller must have obtained explicit destructive confirmation for exact visible item. */
    fun permanentlyDelete(expected:NotebookSnapshot,id:String,expectedDeleted:DeletedNote?=null):NotebookSnapshot=mutate(expected){current->
        val row=current.deletedNotes.firstOrNull{it.id==id}?:throw NotebookChanged()
        if(expectedDeleted!=null&&row!=expectedDeleted)throw NotebookChanged()
        current.copy(deletedNotes=current.deletedNotes.filterNot{it.id==id},revisions=current.revisions.filterNot{it.noteId==id})
    }
    /** No partial purge, no implicit expiry; caller confirms entire exact snapshot. */
    fun permanentlyDeleteAll(expected:NotebookSnapshot,expectedDeleted:List<DeletedNote>):NotebookSnapshot=mutate(expected){current->
        if(current.deletedNotes!=expectedDeleted)throw NotebookChanged()
        require(expectedDeleted.isNotEmpty())
        val ids=expectedDeleted.map{it.id}.toSet()
        current.copy(deletedNotes=emptyList(),revisions=current.revisions.filterNot{it.noteId in ids})
    }
    fun restoreRevision(expected:NotebookSnapshot,noteId:String,revisionId:String,expectedNote:Note?=null):NotebookSnapshot=mutate(expected){current->
        val live=current.notes.firstOrNull{it.id==noteId}?:throw NotebookChanged()
        if(expectedNote!=null&&live!=expectedNote)throw NotebookChanged()
        val past=current.revisions.firstOrNull{it.id==revisionId&&it.noteId==noteId}?.note?:throw NotebookChanged()
        val next=live.copy(title=past.title,body=past.body,updated=now(),attachments=past.attachments,stickers=past.stickers,templatePresentation=past.templatePresentation,documentVisuals=past.documentVisuals,checklistRows=past.checklistRows,
            artIndex=past.artIndex,checklist=past.checklist,committedDraftId=null,richVersion=past.richVersion,
            runs=past.runs,legacyTextSource=past.legacyTextSource,themeIndex=past.themeIndex,paperColor=past.paperColor,
            penColor=past.penColor,customCover=past.customCover,paperCoverIndex=past.paperCoverIndex,checklistDueAt=past.checklistDueAt,hideCover=past.hideCover)
        if(sameRevisionContent(live,next))current else current.copy(notes=current.notes.map{if(it.id==noteId)next else it})
    }
    fun deleteRevision(expected:NotebookSnapshot,noteId:String,revisionId:String):NotebookSnapshot=mutate(expected){current->
        if(current.revisions.none{it.noteId==noteId&&it.id==revisionId})throw NotebookChanged()
        current.copy(revisions=current.revisions.filterNot{it.noteId==noteId&&it.id==revisionId})
    }
    private fun sameRevisionContent(a:Note,b:Note):Boolean =
        a.title==b.title&&a.body==b.body&&a.attachments==b.attachments&&a.stickers==b.stickers&&a.templatePresentation==b.templatePresentation&&a.documentVisuals==b.documentVisuals&&a.checklistRows==b.checklistRows&&a.artIndex==b.artIndex&&
        a.checklist==b.checklist&&a.richVersion==b.richVersion&&a.runs==b.runs&&a.legacyTextSource==b.legacyTextSource&&
        a.themeIndex==b.themeIndex&&a.paperColor==b.paperColor&&a.penColor==b.penColor&&a.customCover==b.customCover&&
        a.paperCoverIndex==b.paperCoverIndex&&a.checklistDueAt==b.checklistDueAt&&a.hideCover==b.hideCover

    private fun withHistory(before:NotebookSnapshot,after:NotebookSnapshot):NotebookSnapshot{
        val old=before.notes.associateBy{it.id}
        val changes=after.notes.mapNotNull{n->old[n.id]?.takeIf{!sameRevisionContent(it,n)}}
        if(changes.isEmpty())return after
        val time=now()
        return after.copy(revisions=changes.map{NoteRevision(UUID.randomUUID().toString(),it,time)}+after.revisions)
    }

    private fun mutate(expected:NotebookSnapshot,transform:(NotebookSnapshot)->NotebookSnapshot):NotebookSnapshot = synchronized(writerLock) {
        val current=readLocked()
        if(current!=expected) throw NotebookChanged()
        val next=withHistory(current,transform(current))
        require(validCatalog(next))
        if(next!=current)writeLocked(next)
        next
    }

    fun createFolder(expected: NotebookSnapshot, name: String, color:Int=0, icon:Int=0, description:String="", cover:Int=-1,
        paperIllustration:Int?=null,pinned:Boolean=false,parentId:String?=null,customCover:CustomNoteCover?=null,
        catalogArtworkID:String?=null,catalogArtworkSHA256:String?=null): NotebookSnapshot = mutate(expected) {current->
        val clean=name.trim()
        require(validName(clean)&&current.folders.none {key(it.name)==key(clean)})
        current.copy(folders=current.folders+NoteFolder(UUID.randomUUID().toString(),clean,current.folders.size%6,color,icon,description,cover,
            paperIllustration,pinned,parentId,customCover,catalogArtworkID,catalogArtworkSHA256))
    }

    /** An explicit full folder edit changes only that record; descendants and notes keep identity. */
    fun updateFolder(expected:NotebookSnapshot,id:String,name:String,color:Int,icon:Int,description:String,cover:Int,
        paperIllustration:Int?,pinned:Boolean,parentId:String?,customCover:CustomNoteCover?,
        catalogArtworkID:String?=expected.folders.firstOrNull{it.id==id&&it.customCover==customCover&&paperIllustration==null}?.catalogArtworkID,
        catalogArtworkSHA256:String?=expected.folders.firstOrNull{it.id==id&&it.customCover==customCover&&paperIllustration==null}?.catalogArtworkSHA256):NotebookSnapshot=mutate(expected){current->
        if(current.folders.none{it.id==id})throw NotebookChanged()
        val clean=name.trim()
        require(validName(clean)&&current.folders.none{it.id!=id&&key(it.name)==key(clean)})
        current.copy(folders=current.folders.map{f->if(f.id!=id)f else f.copy(name=clean,color=color,icon=icon,description=description,
            cover=cover,paperIllustration=paperIllustration,pinned=pinned,parentId=parentId,customCover=customCover,catalogArtworkID=catalogArtworkID,catalogArtworkSHA256=catalogArtworkSHA256)})
    }

    /** Appearance-only CAS: preserve exact historical name/description, hierarchy,
     * note membership and pin state. -1 explicitly hides Paper artwork; null
     * continues to mean the unchanged automatic choice. Older validators
     * reject -1 rather than silently interpreting it as a different preset. */
    fun updateFolderAppearance(expected:NotebookSnapshot,original:NoteFolder,color:Int,icon:Int,cover:Int,
        paperIllustration:Int?,customCover:CustomNoteCover?,
        catalogArtworkID:String?=original.catalogArtworkID.takeIf{original.customCover==customCover&&paperIllustration==null},
        catalogArtworkSHA256:String?=original.catalogArtworkSHA256.takeIf{original.customCover==customCover&&paperIllustration==null}):NotebookSnapshot=mutate(expected){current->
        if(current.folders.singleOrNull{it.id==original.id}!=original)throw NotebookChanged()
        val updated=original.copy(color=color,icon=icon,cover=cover,paperIllustration=paperIllustration,customCover=customCover,
            catalogArtworkID=catalogArtworkID,catalogArtworkSHA256=catalogArtworkSHA256)
        require(validFolder(updated))
        current.copy(folders=current.folders.map{if(it.id==original.id)updated else it})
    }

    /** No cascade or silent move: only an explicitly selected empty leaf may be removed. */
    fun deleteEmptyFolder(expected:NotebookSnapshot,id:String):NotebookSnapshot=mutate(expected){current->
        if(current.folders.none{it.id==id})throw NotebookChanged()
        require(current.folders.none{it.parentId==id}&&current.notes.none{it.folderId==id}){"Move child folders and notes before deleting"}
        require(current.collections.none{c->c.rules?.any{it.kind==PaperCollectionRuleKind.LOCATION&&it.value=="folder:$id"}==true}){"Remove the folder from collection rules before deleting"}
        current.copy(folders=current.folders.filterNot{it.id==id})
    }
    fun updateNoteMetadata(expected:NotebookSnapshot,id:String,pinned:Boolean?=null,favorite:Boolean?=null,archived:Boolean?=null,
        tags:List<String>?=null,attachments:List<NoteAttachment>?=null):NotebookSnapshot=mutate(expected){current->
        if(current.notes.none{it.id==id}) throw NotebookChanged()
        current.copy(notes=current.notes.map{n-> if(n.id!=id)n else n.copy(pinned=pinned?:n.pinned,favorite=favorite?:n.favorite,
            archived=archived?:n.archived,tags=tags?.toList()?:n.tags,attachments=attachments?.toList()?:n.attachments,
            archivedAt=if(archived==null||archived==n.archived)n.archivedAt else if(archived)now()else null)})
    }
    private fun assignedTag(notes:List<Note>,tagId:String,noteIds:List<String>?):List<Note>{
        if(noteIds==null)return notes
        val wanted=noteIds.toSet()
        require(wanted.size==noteIds.size&&wanted.all{id->notes.any{it.id==id}})
        return notes.map{note->
            val present=tagId in note.tags
            when {
                note.id in wanted&&!present -> note.copy(tags=note.tags+tagId)
                note.id !in wanted&&present -> note.copy(tags=note.tags.filterNot{it==tagId})
                else -> note
            }
        }
    }
    fun createTag(expected:NotebookSnapshot,name:String,color:Int=0,pinned:Boolean=false,noteIds:List<String>?=null):NotebookSnapshot=mutate(expected){current->
        val clean=name.trim()
        require(validName(clean)&&current.tags.none{key(it.name)==key(clean)})
        val tag=NoteTag(UUID.randomUUID().toString(),clean,color,pinned)
        current.copy(tags=current.tags+tag,notes=assignedTag(current.notes,tag.id,noteIds))
    }
    /** Moves the actual committed note without changing writing, cover, timestamps or unrelated metadata. */
    fun moveNote(expected:NotebookSnapshot,id:String,folderId:String?,expectedNote:Note?=null):NotebookSnapshot=mutate(expected){current->
        val note=current.notes.firstOrNull{it.id==id}?:throw NotebookChanged()
        if(expectedNote!=null&&note!=expectedNote)throw NotebookChanged()
        require(folderId==null||current.folders.any{it.id==folderId})
        current.copy(notes=current.notes.map{if(it.id==id)it.copy(folderId=folderId)else it})
    }
    fun saveCollection(expected:NotebookSnapshot,id:String?=null,name:String,description:String="",tagIds:List<String> = emptyList(),requireAll:Boolean=false,hasAttachments:Boolean=false,rules:List<PaperCollectionRule>?=null):NotebookSnapshot=mutate(expected){current->
        val clean=name.trim()
        require(validName(clean)&&current.collections.none{it.id!=id&&key(it.name)==key(clean)}&&smartCollections.none{key(it.name)==key(clean)})
        if(id!=null&&current.collections.none{it.id==id}) throw NotebookChanged()
        val savedRules=rules?.toList()?:current.collections.firstOrNull{it.id==id}?.rules
        val value=NoteCollection(id?:UUID.randomUUID().toString(),clean,description,tagIds.toList(),requireAll,hasAttachments,savedRules)
        current.copy(collections=if(id==null)current.collections+value else current.collections.map{if(it.id==id)value else it})
    }
    fun updateTag(expected:NotebookSnapshot,id:String,name:String,color:Int,pinned:Boolean?=null,noteIds:List<String>?=null):NotebookSnapshot=mutate(expected){current->
        val clean=name.trim()
        require(validName(clean)&&current.tags.none{it.id!=id&&key(it.name)==key(clean)})
        if(current.tags.none{it.id==id})throw NotebookChanged()
        current.copy(tags=current.tags.map{if(it.id==id)it.copy(name=clean,color=color,pinned=pinned?:it.pinned)else it},
            notes=assignedTag(current.notes,id,noteIds))
    }
    fun deleteTag(expected:NotebookSnapshot,id:String):NotebookSnapshot=mutate(expected){current->
        if(current.tags.none{it.id==id})throw NotebookChanged()
        current.copy(tags=current.tags.filterNot{it.id==id},
            notes=current.notes.map{n->n.copy(tags=n.tags.filterNot{it==id})},
            collections=current.collections.map{c->c.copy(tagIds=c.tagIds.filterNot{it==id},
                rules=c.rules?.filterNot{it.kind==PaperCollectionRuleKind.TAG&&it.value==id})})
    }
    fun deleteCollection(expected:NotebookSnapshot,id:String):NotebookSnapshot=mutate(expected){current->
        if(current.collections.none{it.id==id})throw NotebookChanged()
        current.copy(collections=current.collections.filterNot{it.id==id})
    }
    fun markViewed(expected:NotebookSnapshot,id:String,observedAt:Long=now()):NotebookSnapshot=mutate(expected){current->
        if(current.notes.none{it.id==id})throw NotebookChanged()
        current.copy(notes=current.notes.map{n->if(n.id==id)n.copy(viewed=maxOf(observedAt,n.viewed?:Long.MIN_VALUE)) else n})
    }
    fun toggleChecklist(expected:NotebookSnapshot,id:String,lineIndex:Int):NotebookSnapshot=mutate(expected){current->
        val note=current.notes.firstOrNull{it.id==id}?:throw NotebookChanged()
        require(!note.rich||note.checklist){"This text is not a checklist"}
        val lines=note.body.split('\n').toMutableList()
        require(lineIndex in lines.indices)
        val line=lines[lineIndex]
        val match=Regex("""^\s*(?:[-*+] |\d+[.)] )\[([ xX])\]""").find(line)?:throw IllegalArgumentException("Not a checklist item")
        val checkbox=match.groups[1]!!
        lines[lineIndex]=line.replaceRange(checkbox.range,if(checkbox.value==" ") "x" else " ")
        val newBody=lines.joinToString("\n");val stamp=now();val prior=Draft(note,note.title,note.body)
        val meta=paperRowsEdit(prior,prior.copy(body=newBody),"toggle",lineIndex,at=stamp).checklistRows
        val saved=note.copy(body=newBody,checklistRows=meta,updated=stamp,runs=if(note.rich)replaceRichText(note.body,newBody,note.runs).runs else emptyList())
        val task=(paperStructuredDeskTasks(saved)+paperOrdinaryDeskTasks(saved)).singleOrNull{it.line==lineIndex}
        deskBeforeWrite?.invoke(note,saved,false,task?.let{mapOf("id" to it.id,"stage" to if(it.checked)"done"else "unknown","keepDue" to true,"zone" to java.time.ZoneId.systemDefault().id)})
        current.copy(notes=current.notes.map{if(it.id==id)saved else it})
    }
    /** Explicit batch unlink of real note attachment references; no external provider byte deletion. */
    fun removeAttachments(expected:NotebookSnapshot,selected:List<Pair<String,String>>):NotebookSnapshot=mutate(expected){current->
        require(selected.isNotEmpty()&&selected.distinct().size==selected.size)
        val byNote=selected.groupBy({it.first},{it.second})
        if(byNote.any{(noteId,ids)->current.notes.firstOrNull{it.id==noteId}?.let{n->ids.any{id->n.attachments.none{it.id==id}}}!=false})throw NotebookChanged()
        current.copy(notes=current.notes.map{n->byNote[n.id]?.let{ids->n.copy(attachments=n.attachments.filterNot{it.id in ids})}?:n})
    }
    fun removeAttachment(expected:NotebookSnapshot,noteId:String,attachmentId:String):NotebookSnapshot=mutate(expected){current->
        val note=current.notes.firstOrNull{it.id==noteId}?:throw NotebookChanged()
        if(note.attachments.none{it.id==attachmentId})throw NotebookChanged()
        current.copy(notes=current.notes.map{n->if(n.id==noteId)n.copy(attachments=n.attachments.filterNot{it.id==attachmentId})else n})
    }
    fun recordSearch(expected:NotebookSnapshot,query:String):NotebookSnapshot=mutate(expected){current->
        val clean=query.trim().takeCompleteGraphemes(200)
        if(clean.isBlank())current else current.copy(recentSearches=(listOf(clean)+current.recentSearches.filterNot{key(it)==key(clean)}).take(20))
    }
    fun clearSearches(expected:NotebookSnapshot):NotebookSnapshot=mutate(expected){it.copy(recentSearches=emptyList())}

    private fun writeLocked(snapshot:NotebookSnapshot) {
        require(validCatalog(snapshot))
        fun encodeNote(n:Note):JSONObject {
            val attachments=JSONArray()
            n.attachments.forEach{a->attachments.put(noteAttachmentJson(a))}
            return JSONObject().put("id", n.id).put("title", n.title)
                .put("body", n.body).put("updatedAt", n.updated).put("folderId", n.folderId ?: JSONObject.NULL)
                .put("pinned",n.pinned).put("favorite",n.favorite).put("archived",n.archived)
                .put("tags",JSONArray(n.tags)).put("attachments",attachments).put("viewedAt",n.viewed?:JSONObject.NULL).put("artIndex",n.artIndex?:JSONObject.NULL)
                .put("createdAt",n.created).put("checklist",n.checklist).put("committedDraftId",n.committedDraftId?:JSONObject.NULL)
                .put("richVersion",n.richVersion?:JSONObject.NULL).put("runs",richRunsJson(n.runs))
                .put("themeIndex",n.themeIndex?:JSONObject.NULL).put("paperColor",n.paperColor?:JSONObject.NULL).put("penColor",n.penColor?:JSONObject.NULL)
                .put("customCover",customCoverJson(n.customCover))
                .apply{
                    n.legacyTextSource?.let{put("legacyTextSource",it)}
                    n.paperCoverIndex?.let{put("paperCoverIndex",it)}
                    n.checklistDueAt?.let{put("checklistDueAt",it)};n.hideCover?.let{put("hideCover",it)}
                    n.archivedAt?.let{put("archivedAt",it)}
                    writeTemplatePresentation(n.templatePresentation,n.body);n.documentVisuals.writeTo(this);writeRows(n.checklistRows,n.body,n.checklist,n.templatePresentation?.layoutAttached==true)
                    if(n.stickers.isNotEmpty())put("stickerPlacements",noteStickersJson(n.stickers,referencesOnly=true))
                }
        }
        val array=JSONArray().apply{snapshot.notes.forEach{put(encodeNote(it))}}
        val folderRows = JSONArray()
        snapshot.folders.forEach { f -> folderRows.put(JSONObject().put("id", f.id).put("name", f.name).put("art", f.art)
            .put("color",f.color).put("icon",f.icon).put("description",f.description).put("cover",f.cover)
            .apply{
                f.paperIllustration?.let{put("paperIllustration",it)}
                if(f.pinned)put("pinned",true)
                f.parentId?.let{put("parentId",it)}
                f.customCover?.let{put("customCover",customCoverJson(it))}
                f.catalogArtworkID?.let{put("catalogArtworkID",it)}
                f.catalogArtworkSHA256?.let{put("catalogArtworkSHA256",it)}
            }) }
        val tagRows=JSONArray()
        snapshot.tags.forEach{tagRows.put(JSONObject().put("id",it.id).put("name",it.name).put("color",it.color)
            .apply{if(it.pinned)put("pinned",true)})}
        val collectionRows=JSONArray()
        snapshot.collections.forEach{collectionRows.put(JSONObject().put("id",it.id).put("name",it.name).put("description",it.description)
            .put("tagIds",JSONArray(it.tagIds)).put("requireAll",it.requireAll).put("hasAttachments",it.hasAttachments)
            .apply{it.rules?.let{rules->put("rules",JSONArray().apply{
                rules.forEach{r->put(JSONObject().put("kind",r.kind.name).put("value",r.value))}
            })}})}
        // Keep old data at v6. An older binary must refuse new metadata rather than silently dropping it.
        val stickerTable=NotebookStickerAssets.encode(snapshot.notes+snapshot.deletedNotes.map{it.note}+snapshot.revisions.map{it.note})
        val visualTable=PaperVisualTable.encode((snapshot.notes+snapshot.deletedNotes.map{it.note}+snapshot.revisions.map{it.note}).map{it.documentVisuals})
        val version=when{
            (snapshot.notes+snapshot.deletedNotes.map{it.note}+snapshot.revisions.map{it.note}).any{it.checklistRows!=null}->13
            visualTable.length()>0->12
            (snapshot.notes+snapshot.deletedNotes.map{it.note}+snapshot.revisions.map{it.note}).any{it.templatePresentation!=null}->12
            snapshot.folders.any{it.hasCatalogArtwork}||(snapshot.notes+snapshot.deletedNotes.map{it.note}+snapshot.revisions.map{it.note}).any{it.stickers.isNotEmpty()}->11
            snapshot.deletedNotes.isNotEmpty()||snapshot.revisions.isNotEmpty()||snapshot.notes.any{it.archivedAt!=null||(it.paperCoverIndex?:-1)>=10}->10
            snapshot.notes.any{(it.paperCoverIndex?:-1)>=5||it.checklistDueAt!=null||it.hideCover!=null||it.attachments.any{a->a.hasPaperMetadata}}->9
            snapshot.tags.any{it.pinned}||snapshot.collections.any{it.rules!=null}||snapshot.notes.any{(it.paperCoverIndex?:-1)>=3}->8
            snapshot.folders.any{it.hasPaperMetadata}||snapshot.notes.any{it.paperCoverIndex!=null}->7
            else->6
        }
        val encoded = JSONObject().put("version", version).put("notes", array).put("folders", folderRows)
            .put("tags",tagRows).put("collections",collectionRows).put("recentSearches",JSONArray(snapshot.recentSearches))
            .apply{
                if(visualTable.length()>0)put("visualAssets",visualTable)
                if(stickerTable.length()>0)put("stickerAssets",stickerTable)
                if(snapshot.deletedNotes.isNotEmpty())put("deletedNotes",JSONArray().apply{
                    snapshot.deletedNotes.forEach{put(JSONObject().put("note",encodeNote(it.note)).put("deletedAt",it.deletedAt))}
                })
                if(snapshot.revisions.isNotEmpty())put("revisions",JSONArray().apply{
                    snapshot.revisions.forEach{put(JSONObject().put("id",it.id).put("note",encodeNote(it.note)).put("capturedAt",it.capturedAt))}
                })
            }
        val data=strictLocalJsonBytes(encoded)
        if(visualTable.length()>0&&data.size>MAX_PAPER_NOTEBOOK_EXPORT_BYTES)throw IOException("Visual artwork exceeds the portable notebook limit; no changes were saved.")
        // A mutation is published only if the exact encoded document can be
        // decoded back to every requested field, including historical notes.
        if(decodeNotebook(data)!=snapshot)throw InvalidNotebook()
        val dir = file.toAbsolutePath().parent
        Files.createDirectories(dir)
        val tmp = Files.createTempFile(dir, ".notes-", ".tmp")
        try {
            FileChannel.open(tmp, WRITE).use {
                val buffer = ByteBuffer.wrap(data)
                while (buffer.hasRemaining()) it.write(buffer)
                it.force(true)
            }
            Files.move(tmp, file, ATOMIC_MOVE, REPLACE_EXISTING)
        } finally { Files.deleteIfExists(tmp) }
    }
}
