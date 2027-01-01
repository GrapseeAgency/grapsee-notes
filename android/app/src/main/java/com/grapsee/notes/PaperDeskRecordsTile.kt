package com.grapsee.notes
import android.graphics.Bitmap
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.*

@Composable internal fun PaperDeskRecordsTile(m:NotesModel,p:GrapseePaperPalette,row:PaperStyleRow,art:Bitmap,selected:String?,
    ownerOK:()->Boolean,select:(String)->Boolean,remove:()->Unit){
    val context=LocalContext.current.applicationContext;val db=remember(context){PaperDeskDatabase.get(context)}
    var epoch by remember(row.id){mutableIntStateOf(0)};var open by remember(row.id){mutableStateOf(false)}
    var problem by remember(row.id){mutableStateOf<String?>(null)}
    val book=if(m.readable)m.snapshot()else null
    var tick by remember(row.id){mutableIntStateOf(0)}
    LaunchedEffect(row.id){while(true){delay(if(row.purpose?.contains("timer")==true||row.id in setOf("paper02:w01-09","paper03:w02-08","paper03:w02-11"))1000 else 30000);tick++}}
    var synchronizedBook by remember{mutableStateOf<NotebookSnapshot?>(null)}
    LaunchedEffect(book,epoch){synchronizedBook=null;if(book!=null)try{
        withContext(Dispatchers.IO){m.withExactDeskNotebook(book){m.deskBridge.enable();m.deskBridge.reconcile(book)}}
        synchronizedBook=book;problem=null
    }catch(e:CancellationException){throw e}catch(_:Exception){problem="The local desk could not read this notebook safely. Your notes are unchanged."}}
    val model by produceState<PaperDeskFrame?>(null,row.id,selected,m.paperDraftDeskShowPreview,epoch,tick,synchronizedBook){
        if(book==null||synchronizedBook!=book){value=null;return@produceState}
        try{value=withContext(Dispatchers.IO){db.face(row.id,selected,m.paperDraftDeskShowPreview)}}
        catch(e:CancellationException){throw e}catch(_:Exception){value=null;problem="This record is unavailable. No sample values are shown."}
    }
    problem?.let{PaperText(it,p,14f);PaperTextAction(p,"Refresh desk","desk-record-retry",ownerOK()){epoch++}}
    val frame=model
    if(frame!=null&&synchronizedBook==book){
        PaperDeskRecordFace(row,art,p,frame,ownerOK()){open=true}
        if(open)PaperDeskRecordManager(m,p,db,frame,ownerOK,select,{open=false},{epoch++},::paperDeskNoteRevision,
            editTask={item,stage,due,deskRevision->if(ownerOK()&&book!=null){
                val n=book.notes.singleOrNull{it.id==item["note"]&&paperDeskNoteRevision(it)==item["rev"]}
                if(n!=null){m.applyDeskTask(book,n,requireNotNull(item["id"]),stage,due,deskRevision);open=false;epoch++}
            }},backup={PaperDeskBackupControls(m,db,frame.revision,ownerOK){open=false;epoch++}})
    }else if(problem==null)PaperText("Reading local desk records…",p,14f)
    PaperTextAction(p,"Remove widget","desk-record-remove",ownerOK(),remove)
}
