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
                    val note=model.notes.firstOrNull {it.id==noteId}
                    if(note!=null) model.setNoteMetadata(noteId,attachments=note.attachments+NoteAttachment(
                        UUID.randomUUID().toString(),name,contentResolver.getType(uri)?:"application/octet-stream",size,uri.toString()))
                } catch (_:Exception) {
                    Toast.makeText(this,"Couldn't keep this attachment.",Toast.LENGTH_SHORT).show()
                }
            }
        }
        setContent {
            val palette = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xffa1cfbb))
                          else lightColorScheme(primary = Color(0xff285f4d))
            MaterialTheme(colorScheme = palette) { NotesScreen(model,
                onPickAttachment={ id->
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
    data class Detail(val id:String):ExpandedDestination
}

data class Draft(val original: Note?, val title: String, val body: String, val folderId: String? = original?.folderId,
    val newTags:List<String> = emptyList(), val newFavorite:Boolean=false,val newArchived:Boolean=false,val needsAttachment:Boolean=false) {
    val changed get() = title != original?.title.orEmpty() || body != original?.body.orEmpty() || folderId != original?.folderId
    val valid get() = title.isNotBlank() || body.isNotBlank()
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
        notes=s.notes; folders=s.folders; tags=s.tags; collections=s.collections; recentSearches=s.recentSearches
    }
    var pendingAttachment:String?
        get()=savedState["notes.pendingAttachment"]
        set(value){savedState["notes.pendingAttachment"]=value}
    private fun encode(d:ExpandedDestination):String=when(d){
        ExpandedDestination.CreateFolder->"createFolder"
        ExpandedDestination.Search->"search"
        ExpandedDestination.Tags->"tags"
        ExpandedDestination.Favorites->"favorites"
        is ExpandedDestination.Collection->"collection:"+d.id
        is ExpandedDestination.Detail->"detail:"+d.id
    }
    private fun decode(s:String):ExpandedDestination?=when {
        s=="createFolder"->ExpandedDestination.CreateFolder
        s=="search"->ExpandedDestination.Search
        s=="tags"->ExpandedDestination.Tags
        s=="favorites"->ExpandedDestination.Favorites
        s.startsWith("collection:")->ExpandedDestination.Collection(s.substringAfter(':'))
        s.startsWith("detail:")->ExpandedDestination.Detail(s.substringAfter(':'))
        else->null
    }
    private var expandedStack by mutableStateOf(savedState.get<ArrayList<String>>("notes.expanded")?.mapNotNull(::decode)?:emptyList())
    val expandedDestination get()=expandedStack.lastOrNull()
    private fun setExpanded(stack:List<ExpandedDestination>){
        expandedStack=stack; savedState["notes.expanded"]=ArrayList(stack.map(::encode))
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
    fun root(root:String){
        if(draft!=null)return
        setExpanded(emptyList())
        when {
            root=="notes"->{showNotes();listOpen=false;query=""}
            root=="folders"->showFolders()
            root=="tags"->{showNotes();showExpanded(ExpandedDestination.Tags)}
            root=="more"->{showNotes();showExpanded(ExpandedDestination.Favorites)}
            root.startsWith("folder:")->{showFolders();showFolder(root.substringAfter(':'))}
        }
    }
    private var destination by mutableStateOf(NotesDestination.restore(savedState.get<String>("notes.destination")))
    val foldersOpen get() = destination != NotesDestination.Home
    val activeFolder get() = (destination as? NotesDestination.Folder)?.id
    private fun navigate(event:NotesNavigation) {
        val next=destination.navigate(event)
        if(next!=destination) {
            savedState["notes.destination"]=next.savedValue()
            destination=next
        }
    }
    fun showFolders() {
        if(draft!=null) return
        listOpen=false
        query=""
        navigate(NotesNavigation.FoldersTab)
    }
    fun showNotes() {
        if(draft==null && foldersOpen) navigate(NotesNavigation.NotesTab)
    }
    fun showFolder(id:String) {
        if(draft==null && readable && folders.any { it.id==id }) navigate(NotesNavigation.OpenFolder(id))
    }
    fun backFromFolders() {
        if(draft==null && foldersOpen) navigate(NotesNavigation.Back)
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
    init { reload() }

    private fun flushPending(){
        if(busy||!readable||draft!=null)return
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
        if(activeFolder?.let { id -> fresh.folders.none { it.id==id } } == true) {
            navigate(NotesNavigation.FoldersTab)
        }
        val original = draft?.original
        conflict = original != null && fresh.notes.firstOrNull { it.id == original.id } != original
        readable = true
    }

    fun open(note: Note?, newFolder: String? = activeFolder) {
        if(!readable)return
        if(busy){
            // Preserve a real Edit tap while a history or viewed stamp write
            // finishes, but never open an editor after the user leaves Detail.
            if(note!=null&&(expandedDestination as? ExpandedDestination.Detail)?.id==note.id)pendingEdit=note.id
            return
        }
        draft = Draft(note, note?.title.orEmpty(), note?.body.orEmpty(), if (note == null) newFolder else note.folderId)
        conflict = false; error = null
    }
    fun openInCollection(id:String) {
        if(busy||!readable)return
        val custom=collections.firstOrNull{it.id==id}
        val assigned=when {
            id.startsWith("tag:")->tags.filter{"tag:"+it.id==id}.map{it.id}
            custom!=null->if(custom.requireAll)custom.tagIds else custom.tagIds.take(1)
            else->emptyList()
        }
        draft=Draft(null,"","",null,assigned,id=="favorites",id=="archived",custom?.hasAttachments==true)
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
            notes=withContext(Dispatchers.IO){book.remove(expected,id)}
            if(expandedDestination==ExpandedDestination.Detail(id))expandedBack()
        }
    }
    fun close() { if (!busy) { draft = null; conflict = false; if (readable) error = null } }

    fun save() {
        val d = draft ?: return
        if (!readable || !d.valid || !d.changed && !conflict) return
        val snapshot = notes
        val id = if (conflict) null else d.original?.id
        perform {
            val next = withContext(Dispatchers.IO) { book.save(snapshot, id, d.title, d.body, d.folderId, d.newTags, d.newFavorite, d.newArchived) }
            notes=next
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
            notes = withContext(Dispatchers.IO) { book.remove(snapshot, id) }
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
    val d = m.draft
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
            if(expanded!=null) ExpandedNotesPage(m,expanded,m::expandedBack,m::showExpanded,m::root,onPickAttachment,onOpenAttachment)
            else if (m.foldersOpen) NotesFolders(m) else NotesHome(m, homeScroll, resultScroll, onOpen = {
                if(it==null)m.open(null) else m.showExpanded(ExpandedDestination.Detail(it.id))
            }, onDelete = { note ->
                m.open(note)
                if (m.draft?.original?.id == note.id) confirmation = "delete"
            })
        } else {
            Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding().verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (d.original == null) "New note" else "Edit note", style = MaterialTheme.typography.headlineMedium,
                    modifier = Modifier.semantics { heading() })
                OutlinedTextField(d.title, m::changeTitle, enabled = !m.busy, label = { Text("Title") },
                    modifier = Modifier.fillMaxWidth(), maxLines = 3)
                OutlinedTextField(d.body, m::changeBody, enabled = !m.busy, label = { Text("Body") },
                    modifier = Modifier.fillMaxWidth(), minLines = 5)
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
                Button(onClick = m::save, enabled = m.readable && !m.busy && d.valid && (d.changed || m.conflict)) {
                    Text(if (m.conflict) "Save as new note" else "Save")
                }
                TextButton(onClick = close, enabled = !m.busy) { Text("Cancel") }
                if (d.original != null) TextButton(onClick = { confirmation = "delete" },
                    enabled = m.readable && !m.busy && !m.conflict) { Text("Delete note", color = MaterialTheme.colorScheme.error) }
            }
        }
    }
    if (confirmation.isNotEmpty() && d != null) {
        val deleting = confirmation == "delete"
        AlertDialog(onDismissRequest = { confirmation = "" },
            title = { Text(if (deleting) "Delete this note?" else "Discard changes?") },
            text = { Text(if (deleting) "This removes this note from your notebook." else "Your edits haven't been saved.") },
            confirmButton = { TextButton(onClick = {
                confirmation = ""
                if (deleting) m.delete() else m.close()
            }) { Text(if (deleting) "Delete" else "Discard") } },
            dismissButton = { TextButton(onClick = { confirmation = "" }) { Text("Keep editing") } })
    }
}
