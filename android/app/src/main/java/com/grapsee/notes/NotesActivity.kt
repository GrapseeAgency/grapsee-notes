package com.grapsee.notes

import android.app.Application
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
        val model = ViewModelProvider(this)[NotesModel::class.java]
        setContent {
            val palette = if (isSystemInDarkTheme()) darkColorScheme(primary = Color(0xffa1cfbb))
                          else lightColorScheme(primary = Color(0xff285f4d))
            MaterialTheme(colorScheme = palette) { NotesScreen(model) }
        }
    }
}

data class Draft(val original: Note?, val title: String, val body: String) {
    val changed get() = title != original?.title.orEmpty() || body != original?.body.orEmpty()
    val valid get() = title.isNotBlank() || body.isNotBlank()
}

class NotesModel(app: Application) : AndroidViewModel(app) {
    private val book = Notebook(app.filesDir.toPath().resolve("notes-v1.json"))
    var notes by mutableStateOf<List<Note>>(emptyList()); private set
    var busy by mutableStateOf(false); private set
    var readable by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var draft by mutableStateOf<Draft?>(null); private set
    var conflict by mutableStateOf(false); private set
    var query by mutableStateOf("")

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
        val fresh = withContext(Dispatchers.IO) { book.read() }
        notes = fresh
        val original = draft?.original
        conflict = original != null && fresh.firstOrNull { it.id == original.id } != original
        readable = true
    }

    fun open(note: Note?) {
        if (busy || !readable) return
        draft = Draft(note, note?.title.orEmpty(), note?.body.orEmpty())
        conflict = false; error = null
    }
    fun changeTitle(s: String) { if (!busy) draft = draft?.copy(title = s) }
    fun changeBody(s: String) { if (!busy) draft = draft?.copy(body = s) }
    fun close() { if (!busy) { draft = null; conflict = false; if (readable) error = null } }

    fun save() {
        val d = draft ?: return
        if (!readable || !d.valid || !d.changed && !conflict) return
        val snapshot = notes
        val id = if (conflict) null else d.original?.id
        perform {
            notes = withContext(Dispatchers.IO) { book.save(snapshot, id, d.title, d.body) }
            draft = null; conflict = false; query = ""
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
    val close = { if (d?.changed == true) confirmation = "discard" else m.close() }
    BackHandler(enabled = d != null) { if (!m.busy) close() }
    Surface(Modifier.fillMaxSize()) {
        if (d == null) {
            Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding()
                .padding(horizontal = 20.dp, vertical = 12.dp)) {
                Text("Grapsee Notes", style = MaterialTheme.typography.headlineMedium,
                    modifier = Modifier.semantics { heading() })
                Spacer(Modifier.height(12.dp))
                if (!m.readable) {
                    if (m.busy) Notice("Opening notebook…")
                    else {
                        Notice(m.error ?: "Notes unavailable.")
                        TextButton(onClick = m::reload) { Text("Retry loading notes") }
                    }
                } else {
                    Button(onClick = { m.open(null) }) { Text("New note") }
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = m.query, onValueChange = { m.query = it },
                        label = { Text("Search notes") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    val visible = remember(m.notes, m.query) { searchNotes(m.notes, m.query) }
                    if (visible.isEmpty()) {
                        Notice(if (m.query.isBlank()) "No notes yet. Write your first note." else "No matching notes.")
                    }
                    LazyColumn {
                        items(visible, key = { it.id }) { note ->
                            Column(Modifier.fillMaxWidth().clickable(role = Role.Button) { m.open(note) }
                                .padding(vertical = 14.dp)) {
                                Text(note.displayTitle, style = MaterialTheme.typography.titleMedium,
                                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                                if (note.body.isNotBlank()) Text(note.body, maxLines = 2,
                                    overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            HorizontalDivider()
                        }
                    }
                }
            }
        } else {
            Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding().verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (d.original == null) "New note" else "Edit note", style = MaterialTheme.typography.headlineMedium,
                    modifier = Modifier.semantics { heading() })
                OutlinedTextField(d.title, m::changeTitle, enabled = !m.busy, label = { Text("Title") },
                    modifier = Modifier.fillMaxWidth(), maxLines = 3)
                OutlinedTextField(d.body, m::changeBody, enabled = !m.busy, label = { Text("Body") },
                    modifier = Modifier.fillMaxWidth(), minLines = 5)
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
