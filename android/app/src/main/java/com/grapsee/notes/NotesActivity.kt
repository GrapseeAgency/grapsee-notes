package com.grapsee.notes

import android.app.Application
import android.os.Bundle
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
        setContent {
            val palette = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xffa1cfbb))
                          else lightColorScheme(primary = Color(0xff285f4d))
            MaterialTheme(colorScheme = palette) { NotesScreen(model) }
        }
    }
}

data class Draft(val original: Note?, val title: String, val body: String, val folderId: String? = original?.folderId) {
    val changed get() = title != original?.title.orEmpty() || body != original?.body.orEmpty() || folderId != original?.folderId
    val valid get() = title.isNotBlank() || body.isNotBlank()
}

class NotesModel(app: Application, private val savedState:SavedStateHandle) : AndroidViewModel(app) {
    private val book = Notebook(app.filesDir.toPath().resolve("notes-v1.json"))
    var notes by mutableStateOf<List<Note>>(emptyList()); private set
    var folders by mutableStateOf<List<NoteFolder>>(emptyList()); private set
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
    var query by mutableStateOf("")
    var listOpen by mutableStateOf(false)

    init { reload() }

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
            catch (_: Exception) {
                readable = false
                error = if (draft == null) "Couldn't open this notebook. Its contents haven't been replaced."
                        else "Couldn't save the change. Your draft is still here. Reload the notebook to try again."
            }
            finally { busy = false }
        }
    }

    fun reload() = perform {
        val fresh = withContext(Dispatchers.IO) { book.snapshot() }
        notes = fresh.notes
        folders = fresh.folders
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
        if (busy || !readable) return
        draft = Draft(note, note?.title.orEmpty(), note?.body.orEmpty(), if (note == null) newFolder else note.folderId)
        conflict = false; error = null
    }
    fun changeTitle(s: String) { if (!busy) draft = draft?.copy(title = s) }
    fun changeBody(s: String) { if (!busy) draft = draft?.copy(body = s) }
    fun changeFolder(id: String?) { if (!busy && (id == null || folders.any { it.id == id })) draft = draft?.copy(folderId = id) }
    fun createFolder(name: String) {
        if (!readable || name.trim().isEmpty() || name.trim().length > 120 || folders.any { it.name.equals(name.trim(), true) }) return
        val expected = NotebookSnapshot(notes, folders)
        perform {
            val next = withContext(Dispatchers.IO) { book.createFolder(expected, name) }
            notes = next.notes; folders = next.folders
        }
    }
    fun close() { if (!busy) { draft = null; conflict = false; if (readable) error = null } }

    fun save() {
        val d = draft ?: return
        if (!readable || !d.valid || !d.changed && !conflict) return
        val snapshot = notes
        val id = if (conflict) null else d.original?.id
        perform {
            notes = withContext(Dispatchers.IO) { book.save(snapshot, id, d.title, d.body, d.folderId) }
            draft = null; conflict = false
        }
    }

    fun delete() {
        val id = draft?.original?.id ?: return
        if (!readable || conflict) return
        val snapshot = notes
        perform {
            notes = withContext(Dispatchers.IO) { book.remove(snapshot, id) }
            draft = null
        }
    }
}

@Composable
private fun Notice(text: String) {
    Text(text, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun NotesScreen(m: NotesModel) {
    var confirmation by rememberSaveable { mutableStateOf("") }
    val d = m.draft
    val homeScroll = rememberScrollState()
    val resultScroll = rememberLazyListState()
    // Read current model state at the actual Back/Cancel event. A just-edited
    // draft must never be discarded by a callback captured before recomposition.
    val close = { if (m.draft?.changed == true) confirmation = "discard" else m.close() }
    BackHandler(enabled = d != null) { if (!m.busy) close() }
    Surface(Modifier.fillMaxSize()) {
        if (d == null) {
            if (m.foldersOpen) NotesFolders(m) else NotesHome(m, homeScroll, resultScroll, onOpen = { m.open(it) }, onDelete = { note ->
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
