package com.grapsee.notes
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import java.io.ByteArrayOutputStream

/** Explicitly separate from the notebook export. No silent cloud, attachment
 * or SQLite download, no writable target until the owner selects a document. */
@Composable internal fun PaperDeskBackupControls(m:NotesModel,store:PaperDeskDatabase,revision:Long,ownerOK:()->Boolean,changed:()->Unit){
    val context=LocalContext.current.applicationContext;val io=remember(context){PaperDeskPortable(context)}
    val scope=rememberCoroutineScope();var busy by remember{mutableStateOf(false)};var message by remember{mutableStateOf<String?>(null)}
    var proposal by remember{mutableStateOf<PaperDeskPortable.Proposal?>(null)};var expected by remember{mutableStateOf<NotebookSnapshot?>(null)}
    var rev by remember{mutableLongStateOf(-1L)}
    fun owners(b:NotebookSnapshot)=paperDeskOwners(b).mapValues{paperDeskNoteRevision(it.value)}
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")){uri->
        val book=expected;if(uri!=null&&book!=null&&ownerOK()&&m.readable&&m.snapshot()==book){
            busy=true;scope.launch{try{val bytes=withContext(Dispatchers.IO){require(store.currentRevision()==rev);io.export(store,paperDeskOwners(book)).also{require(store.currentRevision()==rev)}}
                if(!ownerOK()||m.snapshot()!=book)throw PaperDeskStale()
                withContext(Dispatchers.IO){requireNotNull(context.contentResolver.openOutputStream(uri,"wt")).use{it.write(bytes);it.flush()}}
                message="Desk records exported. Keep your matching notebook backup with this file."
            }catch(e:CancellationException){throw e}catch(_:Exception){message="The desk export did not finish."}finally{busy=false}}}}
    val pick=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        val book=expected;if(uri!=null&&book!=null&&ownerOK()&&m.readable&&m.snapshot()==book){busy=true;scope.launch{try{
            val candidate=withContext(Dispatchers.IO){val bytes=requireNotNull(context.contentResolver.openInputStream(uri)).use{src->
                val out=ByteArrayOutputStream();val buf=ByteArray(32768);while(true){val n=src.read(buf);if(n<0)break;require(n>0&&out.size()+n<=64*1024*1024);out.write(buf,0,n)};out.toByteArray()}
                io.prepare(store,bytes,owners(book),rev,paperDeskOwners(book))}
            if(ownerOK()&&m.snapshot()==book)proposal=candidate else throw PaperDeskStale()
        }catch(e:CancellationException){throw e}catch(_:Exception){message="This archive cannot be restored to the current notebook. Nothing changed."}finally{busy=false}}}}
    Spacer(Modifier.height(18.dp));Text("Local desk backup",style=MaterialTheme.typography.titleMedium)
    Text("Export your desk records separately. To restore, first restore the matching notebook. Restoring replaces desk records only.")
    Row{TextButton({if(ownerOK()){expected=m.snapshot();rev=revision;export.launch("Grapsee-Desk-Records.json")}},enabled=!busy&&m.readable){Text("Export desk")}
        TextButton({if(ownerOK()){proposal=null;expected=m.snapshot();rev=revision;pick.launch(arrayOf("application/json","text/plain","application/octet-stream"))}},enabled=!busy&&m.readable){Text("Choose archive")}}
    proposal?.let{v->Text("Replace local desk records with "+v.rows+" validated records? This cannot be undone.")
        Row{TextButton({proposal=null},enabled=!busy){Text("Keep current")};TextButton({
            val b=expected;if(b!=null&&ownerOK()&&m.snapshot()==b){busy=true;scope.launch{try{
                withContext(Dispatchers.IO){m.withExactDeskNotebook(b){io.apply(store,v,owners(b),paperDeskOwners(b))}}
                proposal=null;message="Desk records restored.";changed()
            }catch(e:CancellationException){throw e}catch(_:Exception){message="The desk or notebook changed. No records were replaced."}finally{busy=false}}}
        },enabled=!busy){Text("Replace desk records")}}}
    message?.let{Text(it)}
}
