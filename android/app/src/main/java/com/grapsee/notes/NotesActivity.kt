package com.grapsee.notes

import android.app.Application
import android.os.Bundle
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import java.util.UUID
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class NotesActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Preserve real Android navigation controls while the Home backdrop extends behind them.
        if (android.os.Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        val model = ViewModelProvider(this)[NotesModel::class.java]
        val picker=registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val noteId=model.pendingAttachment
            model.pendingAttachment=null
            if(uri!=null && noteId!=null) {
                try {
                    contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    var name=uri.lastPathSegment ?: "Attachment"
                    var size=0L
                    contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE),null,null,null)?.use { c->
                        if(c.moveToFirst()) {
                            val i=c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            val j=c.getColumnIndex(OpenableColumns.SIZE)
                            if(i>=0&&!c.isNull(i))name=c.getString(i)
                            if(j>=0&&!c.isNull(j))size=c.getLong(j).coerceAtLeast(0)
                        }
                    }
                    model.addAttachment(noteId,NoteAttachment(
                        UUID.randomUUID().toString(),name.ifBlank{"Attachment"},contentResolver.getType(uri)?.ifBlank{"application/octet-stream"}?:"application/octet-stream",size,uri.toString()))
                } catch (_:Exception) {
                    model.discardUnusedGrant(uri.toString())
                    Toast.makeText(this,"Couldn't keep this attachment.",Toast.LENGTH_SHORT).show()
                }
            }
        }
        setContent {
            val palette = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xffa1cfbb))
                          else lightColorScheme(primary = Color(0xff285f4d))
            MaterialTheme(colorScheme = palette) { NotesScreen(model,
                onPickAttachment=pick@{ id->
                    if(model.pendingAttachment!=null||model.busy||!model.readable||model.notes.none{it.id==id})return@pick
                    model.pendingAttachment=id
                    try { picker.launch(arrayOf("*/*")) } catch(_:Exception) {
                        model.pendingAttachment=null
                        Toast.makeText(this,"No document picker is available.",Toast.LENGTH_SHORT).show()
                    }
                },
                onOpenAttachment={ attachment->
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(attachment.uri),attachment.mime)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                    } catch(_:Exception) { Toast.makeText(this,"No app can open this attachment.",Toast.LENGTH_SHORT).show() }
                }) }
        }
    }
}

sealed interface ExpandedDestination {
    data object CreateFolder:ExpandedDestination
    data object Search:ExpandedDestination
    data object Tags:ExpandedDestination
    data class Collection(val id:String):ExpandedDestination
    data object Favorites:ExpandedDestination
    data object More:ExpandedDestination
    data class Folder(val id:String):ExpandedDestination
    data class Detail(val id:String):ExpandedDestination
    fun saveValue():String=when(this){
        CreateFolder->"createFolder";Search->"search";Tags->"tags";Favorites->"favorites";More->"more"
        is Collection->"collection:"+id
        is Detail->"detail:"+id
        is Folder->"folder:"+id
    }
    companion object {
        fun restoreValue(value:String):ExpandedDestination?=when {
            value=="createFolder"->CreateFolder
            value=="search"->Search
            value=="tags"->Tags
            value=="favorites"->Favorites
            value=="more"->More
            value.startsWith("collection:")&&value.length>11->Collection(value.substringAfter(':'))
            value.startsWith("detail:")&&value.length>7->Detail(value.substringAfter(':'))
            value.startsWith("folder:")&&value.length>7->Folder(value.substringAfter(':'))
            else->null
        }
    }
}

data class Draft(val original: Note?, val title: String, val body: String, val folderId: String? = original?.folderId,
    val newTags:List<String> = emptyList(), val newFavorite:Boolean=false,val newArchived:Boolean=false,val needsAttachment:Boolean=false,val newPinned:Boolean=false,val checklist:Boolean=false) {
    private val initialBody get()=original?.body ?: if(checklist) "- [ ] " else ""
    val changed get() = title != original?.title.orEmpty() || body != initialBody || folderId != original?.folderId
    val valid get() = title.isNotBlank() || (body.isNotBlank()&&(!checklist||body.trim()!="- [ ]"))
}

class NotesModel(app: Application, private val savedState:SavedStateHandle) : AndroidViewModel(app) {
    private val book = Notebook(app.filesDir.toPath().resolve("notes-v1.json"))
    var notes by mutableStateOf<List<Note>>(emptyList()); private set
    var folders by mutableStateOf<List<NoteFolder>>(emptyList()); private set
    var tags by mutableStateOf<List<NoteTag>>(emptyList()); private set
    var collections by mutableStateOf<List<NoteCollection>>(emptyList()); private set
    var recentSearches by mutableStateOf<List<String>>(emptyList()); private set
    fun snapshot()=NotebookSnapshot(notes,folders,tags,collections,recentSearches)
    private fun publish(s:NotebookSnapshot) {
        val removedUris=unreferencedAttachmentUris(notes,s.notes)
        notes=s.notes; folders=s.folders; tags=s.tags; collections=s.collections; recentSearches=s.recentSearches
        removedUris.forEach { releaseIfUnused(it) }
    }
    private fun releaseIfUnused(uri:String){
        if(notes.any{n->n.attachments.any{it.uri==uri}}||pendingAttachments.any{it.second.uri==uri})return
        try{getApplication<Application>().contentResolver.releasePersistableUriPermission(Uri.parse(uri),Intent.FLAG_GRANT_READ_URI_PERMISSION)}
        catch(_:Exception){/* Grant already missing or revoked; never delete provider data. */}
    }
    fun discardUnusedGrant(uri:String){if(readable)releaseIfUnused(uri)}
    fun addAttachment(noteId:String,attachment:NoteAttachment){
        if(!attachment.uri.startsWith("content://")||attachment.name.isBlank()||attachment.mime.isBlank()||attachment.size<0) {
            discardUnusedGrant(attachment.uri);error="This attachment is not available.";return
        }
        pendingAttachments.add(noteId to attachment)
        flushPending()
    }
    var pendingAttachment:String?
        get()=savedState["notes.pendingAttachment"]
        set(value){savedState["notes.pendingAttachment"]=value}
    private var expandedStack by mutableStateOf(savedState.get<ArrayList<String>>("notes.expanded")?.mapNotNull { ExpandedDestination.restoreValue(it) }?:emptyList())
    val expandedDestination get()=expandedStack.lastOrNull()
    private fun setExpanded(stack:List<ExpandedDestination>){
        expandedStack=stack; savedState["notes.expanded"]=ArrayList(stack.map { it.saveValue() })
        if(pendingEdit!=null && (stack.lastOrNull() as? ExpandedDestination.Detail)?.id!=pendingEdit)pendingEdit=null
    }
    fun showExpanded(d:ExpandedDestination){
        if(draft!=null||expandedDestination==d)return
        setExpanded(expandedStack+d)
        if(d is ExpandedDestination.Detail) {
            pendingViewed.add(d.id)
            flushPending()
        }
    }
    fun expandedBack(){if(expandedStack.isNotEmpty())setExpanded(expandedStack.dropLast(1))}
    // One idempotent selection replaces the root and stack together. Nested
    // search results use a pushed destination, not a root-tab reset.
    fun root(root:String){
        if(draft!=null)return
        val selected=selectNotesRoot(root,destination,expandedStack,folders.map { it.id }.toSet())?:return
        if(selected.base!=destination){
            destination=selected.base
            savedState["notes.destination"]=destination.savedValue()
        }
        if(selected.stack!=expandedStack)setExpanded(selected.stack)
        listOpen=false
    }
    private var destination by mutableStateOf(NotesDestination.restore(savedState.get<String>("notes.destination")))
    val foldersOpen get() = destination != NotesDestination.Home || expandedDestination is ExpandedDestination.Folder
    val activeFolder get() = (expandedDestination as? ExpandedDestination.Folder)?.id ?: (destination as? NotesDestination.Folder)?.id
    private fun navigate(event:NotesNavigation) {
        val next=destination.navigate(event)
        if(next!=destination) {
            savedState["notes.destination"]=next.savedValue()
            destination=next
        }
    }
    fun showFolders() { root("folders") }
    fun showNotes() { root("notes") }
    fun showFolder(id:String) {
        if(draft==null && readable && folders.any { it.id==id } && expandedDestination==null)navigate(NotesNavigation.OpenFolder(id))
    }
    fun backFromFolders() {
        if(draft!=null)return
        if(expandedDestination is ExpandedDestination.Folder)expandedBack()
        else if(expandedDestination==null&&foldersOpen)navigate(NotesNavigation.Back)
    }
    var busy by mutableStateOf(false); private set
    var readable by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var draft by mutableStateOf<Draft?>(null); private set
    var conflict by mutableStateOf(false); private set
    private var searchText by mutableStateOf(savedState.get<String>("notes.query")?:"")
    var query:String
        get()=searchText
        set(value){searchText=value;savedState["notes.query"]=value}
    var listOpen by mutableStateOf(false)

    // A view opened while another atomic write is active still counts.
    // Coalesce repeated IDs and drain against the freshly published snapshot.
    private val pendingViewed=linkedSetOf<String>().apply {
        (expandedDestination as? ExpandedDestination.Detail)?.id?.let { add(it) }
    }
    private var pendingEdit:String?=null
    private val pendingAttachments=mutableListOf<Pair<String,NoteAttachment>>()
    init { reload() }

    private fun flushPending(){
        if(busy||!readable||draft!=null)return
        // A picker may return while a search/view write is in progress.
        // Commit its URI metadata against the latest complete notebook.
        while(pendingAttachments.isNotEmpty()){
            val item=pendingAttachments.first()
            val note=notes.firstOrNull{it.id==item.first}
            if(note==null){
                pendingAttachments.removeAt(0); releaseIfUnused(item.second.uri);continue
            }
            val expected=snapshot()
            perform {
                val next=withContext(Dispatchers.IO){book.updateNoteMetadata(expected,note.id,attachments=note.attachments+item.second)}
                pendingAttachments.removeAt(0)
                publish(next)
            }
            return
        }
        while(pendingViewed.isNotEmpty()){
            val id=pendingViewed.first()
            if(notes.none{it.id==id}){pendingViewed.remove(id);continue}
            val expected=snapshot()
            perform {
                val next=withContext(Dispatchers.IO){book.markViewed(expected,id)}
                publish(next)
                pendingViewed.remove(id)
            }
            return
        }
        val edit=pendingEdit?:return
        pendingEdit=null
        if((expandedDestination as? ExpandedDestination.Detail)?.id==edit){
            notes.firstOrNull{it.id==edit}?.let{open(it)}
        }
    }

    private fun perform(action: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = null
        viewModelScope.launch {
            try { action() }
            catch (e: CancellationException) { throw e }
            catch (_: NotebookChanged) {
                readable = false
                error = "The notebook changed. Reload it before saving. Your draft is still here."
            }
            catch (_: IllegalArgumentException) {
                error = "This change is not valid. Check the name, fields or selection and try again."
            }
            catch (_: Exception) {
                readable = false
                error = if (draft == null) "Couldn't open this notebook. Its contents haven't been replaced."
                        else "Couldn't save the change. Your draft is still here. Reload the notebook to try again."
            }
            finally { busy = false; flushPending() }
        }
    }

    fun reload() = perform {
        val fresh = withContext(Dispatchers.IO) { book.snapshot() }
        publish(fresh)
        // A restored folder might have been removed in a newer notebook.
        // Recover to the real folder list, never an unexpected Home redirect.
        val nested=expandedDestination as? ExpandedDestination.Folder
        if(nested!=null && fresh.folders.none{it.id==nested.id}) expandedBack()
        val baseFolder=destination as? NotesDestination.Folder
        if(baseFolder!=null&&fresh.folders.none{it.id==baseFolder.id})navigate(NotesNavigation.FoldersTab)
        val original = draft?.original
        conflict = original != null && fresh.notes.firstOrNull { it.id == original.id } != original
        readable = true
    }

    fun open(note: Note?, newFolder: String? = if(expandedDestination==null||expandedDestination is ExpandedDestination.Folder)activeFolder else null) {
        if(!readable)return
        if(busy){
            // Preserve a real Edit tap while a history or viewed stamp write
            // finishes, but never open an editor after the user leaves Detail.
            if(note!=null&&(expandedDestination as? ExpandedDestination.Detail)?.id==note.id)pendingEdit=note.id
            return
        }
        val latest=if(note==null)null else (notes.firstOrNull{it.id==note.id}?:return)
        val assigned=if(latest==null)newFolder?.takeIf { id->folders.any { it.id==id } } else latest.folderId
        draft = Draft(latest, latest?.title.orEmpty(), latest?.body.orEmpty(), assigned)
        conflict = false; error = null
    }
    fun openChecklist(){
        if(busy||!readable||draft!=null)return
        draft=Draft(null,"","- [ ] ",null,checklist=true)
        conflict=false;error=null
    }
    fun openInCollection(id:String) {
        if(busy||!readable)return
        val custom=collections.firstOrNull{it.id==id}
        val known=id=="pinned"||smartCollections.any{it.id==id}||custom!=null||tags.any{"tag:"+it.id==id}
        if(!known)return
        val assigned=when {
            id.startsWith("tag:")->tags.filter{"tag:"+it.id==id}.map{it.id}
            custom!=null->if(custom.requireAll)custom.tagIds else custom.tagIds.take(1)
            else->emptyList()
        }
        draft=Draft(null,"","",null,assigned,id=="favorites",id=="archived",custom?.hasAttachments==true,id=="pinned")
        conflict=false;error=null
    }
    fun changeTitle(s: String) { if (!busy) draft = draft?.copy(title = s) }
    fun changeBody(s: String) { if (!busy) draft = draft?.copy(body = s) }
    fun changeFolder(id: String?) { if (!busy && (id == null || folders.any { it.id == id })) draft = draft?.copy(folderId = id) }
    private fun mutate(operation:(NotebookSnapshot)->NotebookSnapshot){
        if(!readable||busy)return
        val expected=snapshot()
        perform { publish(withContext(Dispatchers.IO){operation(expected)}) }
    }
    fun createFolder(name:String,color:Int=0,icon:Int=0,description:String="",cover:Int=-1) {
        if(!readable||busy||name.trim().isEmpty()||name.trim().length>120||folders.any{it.name.equals(name.trim(),true)})return
        mutate {book.createFolder(it,name,color,icon,description,cover)}
    }
    fun setNoteMetadata(id:String,pinned:Boolean?=null,favorite:Boolean?=null,archived:Boolean?=null,tags:List<String>?=null,attachments:List<NoteAttachment>?=null) {
        if(notes.none{it.id==id})return
        mutate{book.updateNoteMetadata(it,id,pinned,favorite,archived,tags,attachments)}
    }
    fun createTag(name:String,color:Int=0){
        if(name.isBlank()||tags.any{it.name.equals(name.trim(),true)})return
        mutate{book.createTag(it,name,color)}
    }
    fun saveCollection(id:String?=null,name:String,description:String="",tagIds:List<String> = emptyList(),requireAll:Boolean=false,hasAttachments:Boolean=false){
        if(name.isBlank())return
        mutate{book.saveCollection(it,id,name,description,tagIds,requireAll,hasAttachments)}
    }
    fun updateTag(id:String,name:String,color:Int) {
        if(name.isBlank()||tags.none{it.id==id})return
        mutate{book.updateTag(it,id,name,color)}
    }
    fun deleteTag(id:String) {
        if(tags.none{it.id==id})return
        mutate{book.deleteTag(it,id)}
    }
    fun deleteCollection(id:String) {
        if(collections.none{it.id==id})return
        mutate{book.deleteCollection(it,id)}
    }
    fun toggleChecklist(id:String,lineIndex:Int) {
        if(notes.none{it.id==id})return
        mutate{book.toggleChecklist(it,id,lineIndex)}
    }
    fun removeAttachment(noteId:String,attachmentId:String) {
        if(notes.none{n->n.id==noteId&&n.attachments.any{it.id==attachmentId}})return
        mutate{book.removeAttachment(it,noteId,attachmentId)}
    }
    fun shareNote(id:String) {
        val note=notes.firstOrNull{it.id==id}?:return
        val context=getApplication<Application>()
        val send=Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_SUBJECT,note.displayTitle)
            .putExtra(Intent.EXTRA_TEXT,listOf(note.title,note.body).filter{it.isNotBlank()}.joinToString("\n\n"))
        try {
            context.startActivity(Intent.createChooser(send,"Share note").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch(_:Exception){Toast.makeText(context,"No sharing app is available.",Toast.LENGTH_SHORT).show()}
    }
    fun recordSearch(query:String){
        val clean=query.trim()
        if(clean.isNotEmpty()&&!recentSearches.firstOrNull().equals(clean,true))mutate{book.recordSearch(it,clean)}
    }
    fun clearSearches(){mutate{book.clearSearches(it)}}
    fun removeNote(id:String){
        if(!readable||busy||notes.none{it.id==id})return
        val expected=notes
        perform{
            publish(snapshot().copy(notes=withContext(Dispatchers.IO){book.remove(expected,id)}))
            if(expandedDestination==ExpandedDestination.Detail(id))expandedBack()
        }
    }
    fun close() { if (!busy) { draft = null; conflict = false; if (readable) error = null; flushPending() } }

    fun save() {
        val d = draft ?: return
        if (!readable || !d.valid || !d.changed && !conflict) return
        val snapshot = notes
        val id = if (conflict) null else d.original?.id
        perform {
            val next = withContext(Dispatchers.IO) { book.save(snapshot, id, d.title, d.body, d.folderId, d.newTags, d.newFavorite, d.newArchived, d.newPinned) }
            publish(this@NotesModel.snapshot().copy(notes=next))
            draft = null; conflict = false
            // An attachment-required collection cannot match a file-free note.
            // Open the newly saved real note so its user can attach a file.
            if(id==null && d.needsAttachment){
                val created=next.singleOrNull { n -> snapshot.none { it.id==n.id } }
                if(created!=null)showExpanded(ExpandedDestination.Detail(created.id))
            }
        }
    }

    fun delete() {
        val id = draft?.original?.id ?: return
        if (!readable || conflict) return
        val snapshot = notes
        perform {
            publish(this@NotesModel.snapshot().copy(notes=withContext(Dispatchers.IO) { book.remove(snapshot, id) }))
            draft = null
            if(expandedDestination==ExpandedDestination.Detail(id))expandedBack()
        }
    }
}

@Composable
private fun Notice(text: String) {
    Text(text, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun NotesScreen(m: NotesModel,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit) {
    var confirmation by rememberSaveable { mutableStateOf("") }
    var directDeleteId by rememberSaveable { mutableStateOf<String?>(null) }
    val d = m.draft
    val dark=isSystemInDarkTheme()
    val editorBackground=if(dark)Color(0xff101d2b)else Color(0xfff8eee3)
    val editorSurface=if(dark)Color(0xff1b2936)else Color(0xfffff9f1)
    val editorInk=if(dark)Color(0xfff2e5ce)else Color(0xff413727)
    val editorAccent=if(dark)Color(0xffd7ad62)else Color(0xff777943)
    val editorOnAccent=if(dark)Color(0xff172131)else Color.White
    val editorScheme=if(dark)darkColorScheme(primary=editorAccent,onPrimary=editorOnAccent,background=editorBackground,surface=editorSurface,onSurface=editorInk,onSurfaceVariant=editorInk,outline=Color(0xff706044))else lightColorScheme(primary=editorAccent,onPrimary=editorOnAccent,background=editorBackground,surface=editorSurface,onSurface=editorInk,onSurfaceVariant=editorInk,outline=Color(0xffbcaa87))
    val homeScroll = rememberScrollState()
    val resultScroll = rememberLazyListState()
    // Read current model state at the actual Back/Cancel event. A just-edited
    // draft must never be discarded by a callback captured before recomposition.
    val close = { if (m.draft?.changed == true) confirmation = "discard" else m.close() }
    BackHandler(enabled = d != null) { if (!m.busy) close() }
    BackHandler(enabled=d==null&&m.expandedDestination!=null){m.expandedBack()}
    Surface(Modifier.fillMaxSize()) {
        if (d == null) {
            val expanded=m.expandedDestination
            if(expanded is ExpandedDestination.Folder) NotesFolders(m)
            else if(expanded!=null) ExpandedNotesPage(m,expanded,
                {if(m.expandedDestination==expanded)m.expandedBack()},
                {if(m.expandedDestination==expanded)m.showExpanded(it)},
                {if(m.expandedDestination==expanded)m.root(it)},
                {if(m.expandedDestination==expanded)onPickAttachment(it)},
                {if(m.expandedDestination==expanded)onOpenAttachment(it)})
            else if (m.foldersOpen) NotesFolders(m) else NotesHome(m, homeScroll, resultScroll, onOpen = {
                if(it==null)m.open(null) else m.showExpanded(ExpandedDestination.Detail(it.id))
            }, onDelete = { note ->
                if(m.readable&&!m.busy&&m.notes.any{it.id==note.id})directDeleteId=note.id
            })
        } else {
            MaterialTheme(colorScheme=editorScheme) {
            Column(Modifier.fillMaxSize().background(editorBackground).safeDrawingPadding().imePadding().verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (d.original == null) "New note" else "Edit note", fontFamily=FontFamily.Serif,fontSize=34.sp,fontWeight=FontWeight.Bold,color=editorInk,
                    modifier = Modifier.semantics { heading() })
                if(d.checklist)Text("Enter checklist items after [ ]. Add a new line with - [ ] for another item.",color=editorInk)
                OutlinedTextField(d.title, m::changeTitle, enabled = !m.busy, label = { Text("Title") },
                    modifier = Modifier.fillMaxWidth(), maxLines = 3,shape=RoundedCornerShape(15.dp),colors=OutlinedTextFieldDefaults.colors(focusedContainerColor=editorSurface,unfocusedContainerColor=editorSurface))
                OutlinedTextField(d.body, m::changeBody, enabled = !m.busy, label = { Text("Body") },
                    modifier = Modifier.fillMaxWidth(), minLines = 5,shape=RoundedCornerShape(15.dp),colors=OutlinedTextFieldDefaults.colors(focusedContainerColor=editorSurface,unfocusedContainerColor=editorSurface))
                var chooseFolder by remember { mutableStateOf(false) }
                Box {
                    OutlinedButton(onClick = { chooseFolder = true }, enabled = m.readable && !m.busy) {
                        Text("Folder: " + (m.folders.firstOrNull { it.id == d.folderId }?.name ?: "Unfiled"))
                    }
                    DropdownMenu(expanded = chooseFolder, onDismissRequest = { chooseFolder = false }) {
                        DropdownMenuItem(text = { Text("Unfiled") }, onClick = { m.changeFolder(null); chooseFolder = false })
                        m.folders.forEach { folder ->
                            DropdownMenuItem(text = { Text(folder.name) }, onClick = { m.changeFolder(folder.id); chooseFolder = false })
                        }
                    }
                }
                m.error?.let { Notice(it) }
                if (!m.readable && !m.busy) TextButton(onClick = m::reload) { Text("Reload notebook") }
                if (m.conflict) Notice("The saved note changed. Save this draft as a new note to keep both versions.")
                Button(onClick = m::save, modifier=Modifier.fillMaxWidth().heightIn(min=52.dp),shape=RoundedCornerShape(26.dp),enabled = m.readable && !m.busy && d.valid && (d.changed || m.conflict)) {
                    Text(if (m.conflict) "Save as new note" else "Save")
                }
                TextButton(onClick = close, enabled = !m.busy) { Text("Cancel") }
                if (d.original != null) TextButton(onClick = { confirmation = "delete" },
                    enabled = m.readable && !m.busy && !m.conflict) { Text("Delete note", color = MaterialTheme.colorScheme.error) }
            }
            }
        }
    }
    directDeleteId?.let { id->
        val note=m.notes.firstOrNull{it.id==id}
        if(note!=null) MaterialTheme(colorScheme=editorScheme) {
            AlertDialog(onDismissRequest={directDeleteId=null},shape=RoundedCornerShape(22.dp),containerColor=editorSurface,
                title={Text("Delete this note?",fontFamily=FontFamily.Serif)},text={Text("Remove “"+note.displayTitle+"” from your notebook?")},
                confirmButton={TextButton(enabled=m.readable&&!m.busy,onClick={m.removeNote(id);directDeleteId=null}){Text("Delete")}},
                dismissButton={TextButton(onClick={directDeleteId=null}){Text("Cancel")}})
        }
    }
    if (confirmation.isNotEmpty() && d != null) {
        MaterialTheme(colorScheme=editorScheme){
        val deleting = confirmation == "delete"
        AlertDialog(onDismissRequest = { confirmation = "" },containerColor=editorSurface,shape=RoundedCornerShape(22.dp),
            title = { Text(if (deleting) "Delete this note?" else "Discard changes?") },
            text = { Text(if (deleting) "This removes this note from your notebook." else "Your edits haven't been saved.") },
            confirmButton = { TextButton(onClick = {
                confirmation = ""
                if (deleting) m.delete() else m.close()
            }) { Text(if (deleting) "Delete" else "Discard") } },
            dismissButton = { TextButton(onClick = { confirmation = "" }) { Text("Keep editing") } })
        }
    }
}
