package com.grapsee.notes

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

private fun AdvancedStudioPresetLibrary.summary():String{
    val b=brushes;val t=tools
    return "${b.custom.size+b.imported.size} saved brushes · ${b.collections.size} collections · ${t.vectorPresets.size} vectors · ${t.effectPresets.size} effects · ${t.toolSets.size} tool sets · ${t.layoutPresets.size} layouts · ${t.shortcuts?.size?:0} shortcuts · ${b.favorites.size+(t.favorites?.size?:0)} favorites"
}
@Composable private fun SavedLibraryPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,library:AdvancedStudioPresetLibrary,tag:String){
    var expanded by rememberSaveable(tag){mutableStateOf(false)};var page by remember(library){mutableIntStateOf(0)}
    val entries=remember(library){val b=library.brushes;val t=library.tools
        (b.custom+b.imported).map{Triple("Brush",it.name,StudioGlyph.Brush)}+b.collections.map{Triple("Collection",it.name,StudioGlyph.Layers)}+
        t.vectorPresets.map{Triple("Vector",it.name,StudioGlyph.Vector)}+t.effectPresets.map{Triple("Effect",it.name,StudioGlyph.Effects)}+
        t.toolSets.map{Triple("Tool set",it.name,StudioGlyph.Grid)}+t.layoutPresets.map{Triple("Layout",it.name,StudioGlyph.Layers)}}
    if(entries.isEmpty())return
    AdvButton(p,m,if(expanded)"Hide contents"else"Preview contents","$tag-preview",{expanded=!expanded},Modifier.fillMaxWidth(),StudioGlyph.Eye)
    if(expanded){
        AdvText("${page*6+1}–${minOf(page*6+6,entries.size)} of ${entries.size}",p,m,16,muted=true)
        entries.drop(page*6).take(6).forEach{(type,name,icon)->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            StudioGlyphView(icon,p.olive,Modifier.size(m.d(24,16f)));AdvText("$type · $name",p,m,16,Modifier.weight(1f),maxLines=2)}}
        if(entries.size>6)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvButton(p,m,"Previous","$tag-prev",{page--},Modifier.weight(1f),StudioGlyph.Back,enabled=page>0)
            AdvButton(p,m,"Next","$tag-next",{page++},Modifier.weight(1f),StudioGlyph.Chevron,enabled=(page+1)*6<entries.size)}
    }
}
@Composable internal fun AdvancedPresetDeviceDialog(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,engine:DrawingEngine,onMutation:()->Unit,close:()->Unit){
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val store=remember(context.applicationContext){AdvancedPresetDeviceFile(File(context.noBackupFilesDir,"advanced-presets/device.gslibrary"))}
    var snapshot by remember{mutableStateOf<AdvancedPresetDeviceFile.Snapshot?>(null)}
    var busy by remember{mutableStateOf(false)};var message by remember{mutableStateOf<String?>(null)}
    var imported by remember{mutableStateOf<AdvancedStudioPresetLibrary?>(null)}
    var confirm by remember{mutableStateOf<String?>(null)}
    var pendingExport by rememberSaveable{mutableStateOf<String?>(null)}
    val full=Modifier.fillMaxWidth()
    fun work(block:suspend ()->Unit){
        if(busy)return;busy=true
        scope.launch{try{block()}catch(e:CancellationException){throw e}
            catch(e:Exception){message=e.message?: "Could not change the device library."}
            finally{busy=false}}
    }
    LaunchedEffect(store){try{snapshot=withContext(Dispatchers.IO){store.read()}}catch(e:CancellationException){throw e}catch(e:Exception){message=e.message}}
    fun persist(kind:String,replace:Boolean){
        val expected=snapshot?:return;val current=engine.document;val pack=imported
        work{
            val after=withContext(Dispatchers.IO){
                val candidate=if(kind=="drawing")DrawingEngine(current).captureAdvancedStudioPresetLibrary() else requireNotNull(pack){"Choose a library file first."}
                store.change(expected.revision){previous->if(replace)candidate else requireNotNull(previous){"The existing file must be recovered or explicitly replaced."}.merging(candidate)}
            }
            snapshot=after;confirm=null
            if(kind=="file")imported=null
            message=if(expected.revision==after.revision)"Device library was already up to date." else "Saved on this device. "+after.library!!.summary()
        }
    }
    fun loadIntoDrawing(library:AdvancedStudioPresetLibrary){
        val origin=engine.document;val oldBrushes=engine.advancedBrushState;val oldTools=engine.advancedToolPresetState
        work{
            message="Checking presets against this drawing…"
            val prepared=withContext(Dispatchers.Default){AdvancedStudioPresetInstall.prepare(origin,library)}
            engine.clearReportedError()
            if(engine.applyAdvancedStudioPresetInstall(prepared)){
                if(engine.advancedBrushState==oldBrushes&&engine.advancedToolPresetState==oldTools)message="These saved presets are already in this drawing."
                else{onMutation();message="Merged into this drawing. Your active brush, tool and layout were kept."}
            }else message=engine.lastError?:"The drawing changed. Nothing was installed; try again."
        }
    }
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null)work{
        val library=withContext(Dispatchers.IO){val data=context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(AdvancedStudioPresetLibrary.MAX_BYTES)}?:error("Cannot open selected file.")
            AdvancedStudioPresetLibrary.decode(data)}
        imported=library;confirm=null;message="File decoded. Choose where to merge it; nothing has changed yet."
    }}
    val exporter=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")){uri->
        val revision=pendingExport;pendingExport=null
        if(uri!=null&&revision!=null)work{withContext(Dispatchers.IO){
            val actual=store.read();require(actual.revision==revision){"Device library changed while choosing a destination. Export it again."}
            val data=requireNotNull(actual.library){"The library cannot be read."}.encoded()
            context.contentResolver.openOutputStream(uri,"wt")?.use{it.write(data)}?:error("Cannot write to this destination.")
        };message="Exported the saved device library."}
    }
    AdvDialog(p,m,"This device · Preset Library","advanced-device-presets",{if(!busy)close()}){
        AdvText("Reuse saved presets across drawings on this device. Nothing syncs automatically.",p,m,17,full,muted=true,maxLines=3)
        val current=snapshot
        if(current==null)AdvText("Reading device library…",p,m,17)
        else {
            val local=current.library
            if(local==null)AdvText("Unreadable library: "+current.problem,p,m,17,full,maxLines=3)
            else AdvText(if(current.revision==AdvancedPresetDeviceFile.ABSENT)"No saved device library yet." else local.summary(),p,m,18,full,strong=true,maxLines=4)
            if(local!=null)SavedLibraryPreview(p,m,local,"advanced-device-presets-local")
            AdvButton(p,m,"Merge this drawing’s saved presets into device library","advanced-device-presets-save",{persist("drawing",false)},full,StudioGlyph.Plus,enabled=!busy&&local!=null)
            AdvButton(p,m,"Load device presets into this drawing","advanced-device-presets-load",{if(local!=null)loadIntoDrawing(local)},full,StudioGlyph.Layers,enabled=!busy&&local!=null&&current.revision!=AdvancedPresetDeviceFile.ABSENT)
            AdvButton(p,m,"Replace library with this drawing…","advanced-device-presets-replace",{confirm="drawing"},full,StudioGlyph.Duplicate,enabled=!busy)
            AdvButton(p,m,"Export .gslibrary","advanced-device-presets-export",{pendingExport=current.revision;exporter.launch("Grapsee-Studio.gslibrary")},full,StudioGlyph.Export,enabled=!busy&&local!=null&&current.revision!=AdvancedPresetDeviceFile.ABSENT)
            AdvButton(p,m,"Clear device library…","advanced-device-presets-clear",{confirm="clear"},full,StudioGlyph.Trash,enabled=!busy&&current.revision!=AdvancedPresetDeviceFile.ABSENT,danger=true)
        }
        AdvButton(p,m,"Refresh device library","advanced-device-presets-refresh",{work{snapshot=withContext(Dispatchers.IO){store.read()};confirm=null;message="Refreshed."}},full,StudioGlyph.Rotate,enabled=!busy)
        AdvButton(p,m,"Open .gslibrary file…","advanced-device-presets-import",{picker.launch(arrayOf("*/*"))},full,StudioGlyph.Import,enabled=!busy)
        imported?.let{pack->
            AdvSectionTitle(p,m,"Selected file")
            AdvText(pack.summary(),p,m,16,full,maxLines=4);SavedLibraryPreview(p,m,pack,"advanced-device-presets-picked")
            AdvButton(p,m,"Merge file into device library","advanced-device-presets-file-merge",{persist("file",false)},full,StudioGlyph.Plus,enabled=!busy&&current?.library!=null)
            AdvButton(p,m,"Merge file into this drawing","advanced-device-presets-file-load",{loadIntoDrawing(pack)},full,StudioGlyph.Layers,enabled=!busy)
            AdvButton(p,m,"Replace device library with file…","advanced-device-presets-file-replace",{confirm="file"},full,StudioGlyph.Duplicate,enabled=!busy&&current!=null)
            AdvButton(p,m,"Discard selected file","advanced-device-presets-file-discard",{imported=null;confirm=null;message=null},full,StudioGlyph.Close,enabled=!busy)
        }
        if(confirm!=null&&current!=null)AdvDialog(p,m,if(confirm=="clear")"Clear device library?"else"Replace device library?",
            "advanced-device-presets-confirmation",{confirm=null}){
            AdvText(if(confirm=="clear")"Clear the device copy? Presets already in drawings stay intact."
                else "Replace all presets in the device library? Existing drawings are not changed.",p,m,18,full,strong=true,maxLines=3)
            AdvButton(p,m,"Confirm","advanced-device-presets-confirm",{val action=confirm;confirm=null
                if(action=="clear")work{snapshot=withContext(Dispatchers.IO){store.clear(current.revision)};message="Device library cleared. Drawings were not changed."}
                else if(action!=null)persist(action,true)
            },full,StudioGlyph.Check,enabled=!busy,danger=true)
            AdvButton(p,m,"Keep existing library","advanced-device-presets-cancel",{confirm=null},full,StudioGlyph.Close)
        }
        message?.let{AdvText(it,p,m,17,full,maxLines=5)}
    }
}
