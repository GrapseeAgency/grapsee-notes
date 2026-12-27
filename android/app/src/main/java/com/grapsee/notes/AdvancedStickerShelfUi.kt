package com.grapsee.notes
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@Composable internal fun EditableStickerShelf(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val shelf=remember(context.applicationContext){AdvancedStickerShelf(File(context.filesDir,"editable-stickers-v1"))}
    var open by rememberSaveable{mutableStateOf(false)};var name by rememberSaveable{mutableStateOf("")}
    var version by remember{mutableIntStateOf(0)};var busy by remember{mutableStateOf(false)}
    var selected by rememberSaveable{mutableStateOf<String?>(null)};var confirm by remember{mutableStateOf(false)}
    var list by remember{mutableStateOf(emptyList<AdvancedStickerShelf.Entry>())};var loaded by remember{mutableStateOf<Pair<String,AdvancedSticker>?>(null)}
    var feedback by remember{mutableStateOf<String?>(null)};var exportId by rememberSaveable{mutableStateOf<String?>(null)}
    var x by rememberSaveable{mutableDoubleStateOf(.5)};var y by rememberSaveable{mutableDoubleStateOf(.5)};var scale by rememberSaveable{mutableDoubleStateOf(1.0)}
    LaunchedEffect(open,version){if(open)try{list=withContext(Dispatchers.IO){shelf.list()};if(list.none{it.id==selected})selected=list.firstOrNull()?.id}catch(ex:Exception){feedback=ex.message}}
    LaunchedEffect(open,selected,version){loaded=null;confirm=false;val id=selected;if(open&&id!=null)try{loaded=id to withContext(Dispatchers.IO){shelf.load(id)}}catch(ex:kotlinx.coroutines.CancellationException){throw ex}catch(ex:Exception){feedback=ex.message}}
    fun work(action:suspend ()->Unit){if(busy)return;busy=true;scope.launch{try{action()}catch(ex:kotlinx.coroutines.CancellationException){throw ex}catch(ex:Exception){feedback=ex.message?:"Sticker operation failed."}finally{busy=false}}}
    val import=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null)work{
        val item=withContext(Dispatchers.IO){val bytes=context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(AdvancedStickerShelf.MAX_FILE)}?:error("Cannot read sticker.");shelf.add(AdvancedSticker.decode(bytes))}
        selected=item.id;version++;feedback="Imported editable sticker: "+item.name
    }}
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")){uri->
        val id=exportId;exportId=null
        if(uri!=null&&id!=null)work{withContext(Dispatchers.IO){val bytes=shelf.load(id).encode()
            context.contentResolver.openOutputStream(uri,"wt")?.use{it.write(bytes)}?:error("Cannot write selected file.")};feedback="Exported editable sticker."}
    }
    AdvButton(p,m,"Editable sticker shelf","advanced-material-editable-stickers",{open=true;feedback=null},Modifier.fillMaxWidth(),StudioGlyph.Stamp)
    if(open)AdvDialog(p,m,"Editable sticker shelf","advanced-sticker-shelf",{open=false}){
        AdvText("Select objects on the active layer, name them, and save them as reusable editable artwork.",p,m,16,muted=true,maxLines=3)
        AdvField(p,m,name,{name=it.take(64)},"advanced-sticker-name",Modifier.fillMaxWidth(),"Sticker name")
        Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvButton(p,m,"Save selection","advanced-sticker-capture",{
                val doc=s.document;val ids=s.engine.selection.toList();val title=name.trim()
                work{val item=withContext(Dispatchers.IO){val copy=DrawingEngine(doc)
                    ids.forEach{require(copy.selectAdvancedObject(it,true)){"Selection is not available."}}
                    shelf.add(AdvancedSticker.capture(copy,title))}
                    name="";selected=item.id;version++;feedback="Saved editable sticker: "+item.name}
            },Modifier.weight(1f),StudioGlyph.Plus,enabled=!busy&&name.isNotBlank()&&s.engine.selection.isNotEmpty(),compact=true)
            AdvButton(p,m,"Import .gsticker","advanced-sticker-import",{import.launch(arrayOf("*/*"))},Modifier.weight(1f),StudioGlyph.Import,enabled=!busy,compact=true)
        }
        list.forEach{entry->AdvButton(p,m,entry.name,"advanced-sticker-item-"+entry.id,{selected=entry.id},Modifier.fillMaxWidth(),StudioGlyph.Stamp,chosen=selected==entry.id,compact=true)}
        val current=loaded?.takeIf{it.first==selected}?.second
        if(current!=null){
            AdvancedArtworkThumb(p,m,current.previewArtwork,Modifier.fillMaxWidth().height(m.d(108,56f)),"advanced-sticker-preview")
            AdvSlider(p,m,"Insert X","advanced-sticker-x",x,0.0..1.0,{x=it});AdvSlider(p,m,"Insert Y","advanced-sticker-y",y,0.0..1.0,{y=it})
            AdvSlider(p,m,"Scale","advanced-sticker-scale",scale,.1..2.0,{scale=it})
            Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvButton(p,m,"Insert","advanced-sticker-insert",{if(s.perform{current.insert(s.engine,DrawingPoint(x,y),scale)})feedback="Inserted editable objects. Undo removes this placement." else feedback=s.engine.lastError?:"Could not place sticker here."},Modifier.weight(1f),StudioGlyph.Plus,enabled=!busy,compact=true)
                AdvButton(p,m,"Export","advanced-sticker-export",{exportId=selected;export.launch(current.name.replace(Regex("[^A-Za-z0-9._ -]"),"_").take(64)+".gsticker")},Modifier.weight(1f),StudioGlyph.Export,enabled=!busy,compact=true)
                AdvButton(p,m,"Remove","advanced-sticker-remove",{confirm=true},Modifier.weight(1f),StudioGlyph.Trash,enabled=!busy,compact=true)
            }
            if(confirm)AdvButton(p,m,"Confirm removal from this shelf","advanced-sticker-confirm-remove",{
                val id=selected; if(id!=null)work{withContext(Dispatchers.IO){check(shelf.remove(id))};selected=null;version++;feedback="Removed from shelf. Placed artwork was not changed."}
            },Modifier.fillMaxWidth(),StudioGlyph.Trash)
        }
        if(busy)AdvText("Working…",p,m,15)
        feedback?.let{AdvText(it,p,m,16,maxLines=3)}
    }
}
