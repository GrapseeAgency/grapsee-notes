package com.grapsee.notes

import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.util.Locale
import java.io.FilterInputStream
import java.io.InputStream
import java.util.concurrent.atomic.AtomicLong

internal sealed interface PaperAssetSelection {
    data class Sticker(val art:NoteStickerArt):PaperAssetSelection
    data class Cover(val cover:CustomNoteCover):PaperAssetSelection
}

private sealed interface PaperAssetCatalogRead {
    data object Loading:PaperAssetCatalogRead
    data class Failed(val message:String):PaperAssetCatalogRead
    class Ready(val store:PaperAssetCatalogStore,val snapshot:PaperAssetCatalogSnapshot):PaperAssetCatalogRead {
        // Ready instances are built while opening/refreshing the store on IO.
        val categoriesByRole = listOf("sticker","folder","cover").associateWith { role ->
            snapshot.items.asSequence().filter { role in it.roles }.map { it.category }.distinct().sorted().toList()
        }
    }
}
private val paperCatalogPreviewLanes=Semaphore(2)
private sealed interface PaperCatalogPreview {data object Loading:PaperCatalogPreview;data object Failed:PaperCatalogPreview;data class Ready(val bitmap:ImageBitmap):PaperCatalogPreview}

/** One currently composed authenticated item, two bounded background lanes.
 * A replaced row never renders an old asset's pixels under its new name. */
@Composable private fun PaperCatalogArt(store:PaperAssetCatalogStore,entry:PaperAssetEntry,p:GrapseePaperPalette,modifier:Modifier){
    val receipt=remember(store,entry){mutableStateOf<PaperCatalogPreview>(PaperCatalogPreview.Loading)}
    LaunchedEffect(store,entry){
        receipt.value=try{
            withContext(Dispatchers.IO){paperCatalogPreviewLanes.withPermit{
                val bytes=store.load(entry)
                val options=BitmapFactory.Options().apply{inSampleSize=if(maxOf(entry.width,entry.height)>384)2 else 1}
                val actual=BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)?:throw IllegalArgumentException("Invalid artwork")
                PaperCatalogPreview.Ready(actual.asImageBitmap())
            }}
        }catch(e:CancellationException){throw e}catch(_:Exception){PaperCatalogPreview.Failed}
    }
    Box(modifier,contentAlignment=Alignment.Center){when(val state=receipt.value){
        PaperCatalogPreview.Loading->CircularProgressIndicator(Modifier.size(22.dp),color=p.action,strokeWidth=2.dp)
        PaperCatalogPreview.Failed->PaperText("Artwork unavailable",p,11f,color=p.secondary,maxLines=2)
        is PaperCatalogPreview.Ready->Image(state.bitmap,entry.title,Modifier.fillMaxSize().testTag("paper-asset-image-${entry.id}"),contentScale=ContentScale.Fit)
    }}
}
private fun assetCategoryTitle(category:String)=when(category){
    "winter-kittens"->"Winter kittens";"marine"->"Marine";"stationery"->"Stationery";"illustrated-folders"->"Illustrated folders";"notebook-covers"->"Notebook covers"
    else->category.split('-','_').joinToString(" "){it.replaceFirstChar{c->c.titlecase(Locale.ROOT)}}
}
private fun assetPickerTitle(role:String)=when(role){"sticker"->"Stickers";"folder"->"Folder artwork";else->"Notebook covers"}
private data class AssetPackFileInfo(val name:String?,val size:Long?)
private fun actualAssetPackFileInfo(context:android.content.Context,uri:Uri):AssetPackFileInfo?=context.contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE),null,null,null)?.use{c->
    if(c.moveToFirst())AssetPackFileInfo(c.getColumnIndex(OpenableColumns.DISPLAY_NAME).takeIf{it>=0}?.let{c.getString(it)},
        c.getColumnIndex(OpenableColumns.SIZE).takeIf{it>=0&&!c.isNull(it)}?.let{c.getLong(it)}?.takeIf{it>0})else null
}
/** Counts only bytes actually read by the strict real pack parser. A provider
 * length is display-only, never authority for validation or installation. */
private class CountedAssetPackInput(input:InputStream,private val count:AtomicLong):FilterInputStream(input){
    override fun read():Int=super.read().also{if(it>=0)count.incrementAndGet()}
    override fun read(bytes:ByteArray,offset:Int,length:Int):Int=super.read(bytes,offset,length).also{if(it>0)count.addAndGet(it.toLong())}
}

/** Actual install diagnostics are explicitly opted into only by a disposable
 * debug emulator native test. No persistent preference, file, identities,
 * filename, URI, user text, artwork or exception message is ever logged. */
internal object PaperAssetPackNativeDiagnostics {
    private val active=java.util.concurrent.atomic.AtomicReference<Any?>(null)
    private fun supported(context:android.content.Context)=
        context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE!=0&&
        android.os.Build.HARDWARE in setOf("ranchu","goldfish")
    fun begin(context:android.content.Context):Any{
        check(supported(context))
        return Any().also{check(active.compareAndSet(null,it))}
    }
    fun end(token:Any){active.compareAndSet(token,null)}
    internal fun session(context:android.content.Context):Session?=
        active.get()?.takeIf{supported(context)}?.let{Session(it)}
    internal class Session(private val token:Any){
        private val order=java.util.concurrent.atomic.AtomicInteger(0)
        private val requests=java.util.concurrent.atomic.AtomicInteger(0)
        fun nextRequest()=requests.incrementAndGet()
        fun record(request:Int,event:String){
            if(active.get()===token){
                val sequence=order.incrementAndGet()
                if(sequence<=192)android.util.Log.i("PaperAssetPackDebug","request=$request step=$sequence $event")
            }
        }
    }
}
private fun assetPackDiagnosticReason(error:Exception):String=when(error){
    is SecurityException->"PERMISSION"
    is java.io.FileNotFoundException->"UNAVAILABLE"
    is java.io.EOFException->"INCOMPLETE"
    is java.io.IOException->"IO"
    is IllegalArgumentException->"INVALID"
    else->"OTHER"
}

/** A genuine role-filtered local catalog. Opening/cancelling this page never
 * changes the note/folder; only the caller's exact current selected-action
 * commits. Pack install/remove are separately explicit catalog operations. */
@Composable internal fun PaperAssetCatalogPicker(
    role:String,p:GrapseePaperPalette,onBack:()->Unit,ownerCurrent:()->Boolean,
    onSelected:suspend (PaperAssetEntry,PaperAssetSelection)->String?
){
    require(role in setOf("sticker","folder","cover"))
    val context=LocalContext.current.applicationContext;val scope=rememberCoroutineScope()
    val diagnostic=remember(context){PaperAssetPackNativeDiagnostics.session(context)}
    val currentOwner by rememberUpdatedState(ownerCurrent);val selectCurrent by rememberUpdatedState(onSelected);val backCurrent by rememberUpdatedState(onBack)
    var read by remember{mutableStateOf<PaperAssetCatalogRead>(PaperAssetCatalogRead.Loading)}
    var generation by remember{mutableIntStateOf(0)};var live by remember{mutableStateOf(true)}
    var category by remember{mutableStateOf<String?>(null)};var query by remember{mutableStateOf("")}
    var packsOpen by remember{mutableStateOf(false)};var viewEpoch by remember{mutableLongStateOf(0L)};var pageEpoch by remember{mutableLongStateOf(0L)};var status by remember{mutableStateOf<String?>(null)}
    var selectedEntry by remember{mutableStateOf<PaperAssetEntry?>(null)};var selectedEpoch by remember{mutableLongStateOf(-1L)}
    var busy by remember{mutableStateOf<String?>(null)};var pickerOwner by remember{mutableStateOf<Any?>(null)}
    val installRead=remember{AtomicLong(0L)};val installSize=remember{AtomicLong(-1L)}
    var installing by remember{mutableStateOf(false)};var installProgress by remember{mutableStateOf<Pair<Long,Long?>?>(null)}
    LaunchedEffect(installing){while(installing){installProgress=installRead.get() to installSize.get().takeIf{it>0};delay(180)}}
    var remove by remember{mutableStateOf<Pair<PaperAssetCatalogRead.Ready,PaperAssetPackStatus>?>(null)}
    DisposableEffect(Unit){onDispose{live=false;pickerOwner=null;remove=null}}
    LaunchedEffect(generation){
        read=PaperAssetCatalogRead.Loading
        read=try{withContext(Dispatchers.IO){val store=PaperAssetCatalogStore.open(context);PaperAssetCatalogRead.Ready(store,store.snapshot())}}
        catch(e:CancellationException){throw e}catch(_:Exception){PaperAssetCatalogRead.Failed("The local artwork catalog could not be opened. Retry.")}
    }
    fun isCurrent(ready:PaperAssetCatalogRead.Ready)=live&&read===ready&&currentOwner()
    fun canBrowse(ready:PaperAssetCatalogRead.Ready,shownEpoch:Long)=isCurrent(ready)&&shownEpoch==viewEpoch&&busy==null&&pickerOwner==null&&remove==null
    fun dismiss(){if(!live||busy!=null||pickerOwner!=null)return;if(remove!=null)remove=null else if(packsOpen){packsOpen=false;viewEpoch++;pageEpoch++;status=null}else backCurrent()}
    BackHandler{dismiss()}
    val pick=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        val owner=pickerOwner;pickerOwner=null
        val ready=read as? PaperAssetCatalogRead.Ready
        val request=diagnostic?.nextRequest()?:0
        if(uri!=null&&owner!=null&&ready!=null&&isCurrent(ready)&&busy==null){
            diagnostic?.record(request,"RESULT_ACCEPTED")
            busy="Validating and installing asset pack…";status=null;installRead.set(0L);installSize.set(-1L);installProgress=0L to null;installing=true
            scope.launch{
                var phase="METADATA"
                try{
                    val installed=withContext(Dispatchers.IO){
                        diagnostic?.record(request,"METADATA_QUERY")
                        val file=actualAssetPackFileInfo(context,uri)
                        phase="EXTENSION"
                        require(file?.name?.endsWith(".gpaperpack",ignoreCase=true)==true){"Choose a .gpaperpack file."}
                        diagnostic?.record(request,"EXTENSION_ACCEPTED")
                        installSize.set(file?.size?:-1L)
                        phase="STREAM_OPEN"
                        val input=context.contentResolver.openInputStream(uri)?:throw IllegalArgumentException("The selected file could not be opened.")
                        diagnostic?.record(request,"STREAM_OPENED")
                        phase="PARSER"
                        CountedAssetPackInput(input,installRead).use{stream->
                            if(diagnostic==null)ready.store.install(stream)
                            else ready.store.installWithNativeDiagnostic(stream){actual->
                                if(actual!=PaperAssetPackInstallPhase.STAGING_CLEANUP)phase=actual.name
                                diagnostic.record(request,"STORE_"+actual.name)
                            }
                        }
                    }
                    phase="REFRESH"
                    diagnostic?.record(request,"REFRESH_STARTED")
                    val next=try{withContext(Dispatchers.IO){PaperAssetCatalogRead.Ready(ready.store,ready.store.snapshot())}}
                        catch(e:CancellationException){throw e}catch(e:Exception){diagnostic?.record(request,"REFRESH_FAILED "+assetPackDiagnosticReason(e));null}
                    if(isCurrent(ready)){
                        if(next==null){read=PaperAssetCatalogRead.Failed("Pack installation completed, but the catalog could not be refreshed. Retry.")}
                        else{read=next;category=null;viewEpoch++;pageEpoch++;selectedEntry=null;val confirmed=next.snapshot.packs.any{it==installed&&it.installed&&it.problem==null}
                            status=if(confirmed)"Asset pack installed. Its actual artwork is now available."else"Pack installation returned, but its current catalog status could not be confirmed. Review packs."
                            diagnostic?.record(request,if(confirmed)"CURRENT_RECEIPT_CONFIRMED"else"CURRENT_RECEIPT_UNCONFIRMED")
                        }
                    }else diagnostic?.record(request,"CURRENT_OWNER_CHANGED")
                }catch(e:CancellationException){diagnostic?.record(request,"CANCELLED");throw e}catch(e:Exception){
                    diagnostic?.record(request,"FAILED "+phase+" "+assetPackDiagnosticReason(e))
                    if(isCurrent(ready))status="Couldn't install this .gpaperpack. Choose a valid pack, check available storage, or refresh the catalog to see its current status."
                }finally{if(live){busy=null;installing=false;installProgress=null}}
            }
        }else diagnostic?.record(request,if(uri==null)"RESULT_CANCELLED"else"RESULT_REJECTED_OWNER")
    }
    // Selection and Apply consume the exact ranked result that the user saw;
    // never recheck via literal substring matching (which drops alias hits).
    val searchOwner=read as? PaperAssetCatalogRead.Ready
    val currentQuery=query;val currentCategory=category;val currentEpoch=viewEpoch
    val matches=remember(searchOwner,role,currentQuery,currentCategory,currentEpoch,packsOpen){
        mutableStateOf<Pair<List<PaperAssetEntry>,Map<String,PaperAssetEntry>>?>(null)
    }
    LaunchedEffect(matches){
        if(searchOwner!=null&&!packsOpen){
            val computed=withContext(Dispatchers.Default){
                val found=searchOwner.snapshot.search(currentQuery,role,currentCategory)
                found to found.associateBy{it.id}
            }
            if(isCurrent(searchOwner)&&currentEpoch==viewEpoch&&currentQuery==query&&currentCategory==category&&!packsOpen)matches.value=computed
        }
    }
    fun exactResult(entry:PaperAssetEntry)=matches.value?.second?.get(entry.id)==entry
    fun choose(ready:PaperAssetCatalogRead.Ready,entry:PaperAssetEntry,shownEpoch:Long){
        if(!canBrowse(ready,shownEpoch)||packsOpen||selectedEntry!=entry||selectedEpoch!=shownEpoch||!exactResult(entry)||role !in entry.roles||category?.let{it!=entry.category}==true)return
        busy="Opening ${entry.title}…";status=null
        scope.launch{
            try{
                val selection=withContext(Dispatchers.IO){if(role=="sticker")PaperAssetSelection.Sticker(ready.store.loadSticker(entry))else PaperAssetSelection.Cover(ready.store.loadCover(entry))}
                if(isCurrent(ready))status=selectCurrent(entry,selection)
            }catch(e:CancellationException){throw e}catch(_:Exception){if(isCurrent(ready))status="This artwork cannot be read or verified. Your note or folder is unchanged."}
            finally{if(live)busy=null}
        }
    }
    PaperPortraitPage(p,"paper-asset-catalog-$role"){
        val shownEpoch=viewEpoch;val shownPage=pageEpoch
        PaperPageHeader(p,if(packsOpen)"Library details"else assetPickerTitle(role),::dismiss,backEnabled=busy==null&&pickerOwner==null){
            val ready=read as? PaperAssetCatalogRead.Ready
            if(!packsOpen&&ready!=null)PaperTextAction(p,"Details","paper-asset-packs-open",canBrowse(ready,shownEpoch)){if(canBrowse(ready,shownEpoch)&&!packsOpen){packsOpen=true;viewEpoch++;pageEpoch++;status=null}}
        }
        when(val state=read){
            PaperAssetCatalogRead.Loading->Column(Modifier.weight(1f).fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){CircularProgressIndicator(color=p.action);Spacer(Modifier.height(10.dp));PaperText("Opening local artwork…",p,14f)}
            is PaperAssetCatalogRead.Failed->Column(Modifier.weight(1f).fillMaxWidth().padding(22.dp),verticalArrangement=Arrangement.spacedBy(10.dp)){
                PaperText(state.message,p,14f,color=p.destructive);PaperPrimary(p,"Retry","paper-asset-catalog-retry",currentOwner()){generation++}
            }
            is PaperAssetCatalogRead.Ready->if(packsOpen){
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
                    Spacer(Modifier.height(10.dp));PaperText("Artwork sources",p,18f,true)
                    PaperPrimary(p,"Import additional artwork","paper-asset-install",canBrowse(state,shownEpoch)&&packsOpen,icon="Plus"){
                        if(!canBrowse(state,shownEpoch)||!packsOpen)return@PaperPrimary
                        // Providers can mislabel a genuine pack as an image or another MIME type.
                        // Only a user-selected .gpaperpack name and the strict pack parser permit installation.
                        pickerOwner=Any();try{pick.launch(arrayOf("*/*"))}catch(_:Exception){pickerOwner=null;status="File picker unavailable."}
                    }
                    PaperText("Built-in artwork is ready to use directly. Additional local collections can be imported here; saved notes keep their own artwork copies.",p,12.5f,color=p.secondary,maxLines=5)
                    PaperTextAction(p,"Refresh library","paper-asset-packs-refresh",canBrowse(state,shownEpoch)&&packsOpen){if(canBrowse(state,shownEpoch)&&packsOpen){generation++;viewEpoch++;pageEpoch++;status=null}}
                    state.snapshot.packs.forEach{pack->PaperAssetPackRow(pack,p,canBrowse(state,shownEpoch)&&packsOpen){if(canBrowse(state,shownEpoch)&&packsOpen&&pack.installed&&!pack.bundled)remove=state to pack}}
                }
            }else{
                val categories=state.categoriesByRole[role].orEmpty()
                if(state.store.missingDeliveryPacks()>0)PaperText("Some artwork is unavailable in this installation. Only verified artwork is shown.",p,12f,color=p.secondary,modifier=Modifier.padding(horizontal=22.dp))
                PaperInputField(p,query,{if(isCurrent(state)&&shownPage==pageEpoch&&!packsOpen&&busy==null&&pickerOwner==null&&remove==null&&query!=it){query=it;viewEpoch++}},"Search artwork","paper-asset-search","Search",Modifier.padding(horizontal=22.dp),enabled=canBrowse(state,shownEpoch)&&!packsOpen)
                LazyRow(Modifier.fillMaxWidth().padding(vertical=8.dp),contentPadding=PaddingValues(horizontal=22.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    item{PaperAssetCategoryChip(p,"All",category==null,"paper-asset-category-all",canBrowse(state,shownEpoch)){if(canBrowse(state,shownEpoch)&&!packsOpen&&category!=null){category=null;viewEpoch++}}}
                    items(categories,key={it}){c->PaperAssetCategoryChip(p,assetCategoryTitle(c),category==c,"paper-asset-category-$c",canBrowse(state,shownEpoch)){if(canBrowse(state,shownEpoch)&&!packsOpen&&category!=c){category=c;viewEpoch++}}}
                }
                val filtered=matches.value?.first
                if(filtered==null)Column(Modifier.weight(1f).fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){CircularProgressIndicator(color=p.action);PaperText("Finding artwork…",p,13f)}
                else{
                PaperText("${filtered.size} available ${if(filtered.size==1)"artwork"else"artworks"}",p,12.5f,color=p.secondary,modifier=Modifier.padding(horizontal=22.dp))
                if(filtered.isEmpty())Column(Modifier.weight(1f).fillMaxWidth().padding(22.dp),verticalArrangement=Arrangement.spacedBy(8.dp)){
                    PaperText("No matching local artwork.",p,14f);PaperTextAction(p,"Retry library","paper-asset-empty-packs",canBrowse(state,shownEpoch)){if(canBrowse(state,shownEpoch)&&!packsOpen){generation++;viewEpoch++;pageEpoch++}}
                }else LazyVerticalGrid(GridCells.Adaptive(116.dp),Modifier.weight(1f).fillMaxWidth().testTag("paper-asset-grid"),contentPadding=PaddingValues(horizontal=18.dp,vertical=10.dp),horizontalArrangement=Arrangement.spacedBy(8.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
                    items(filtered,key={it.id}){entry->
                        val chosen=selectedEpoch==shownEpoch&&selectedEntry==entry
                        Column(Modifier.fillMaxWidth().heightIn(min=112.dp).clip(RoundedCornerShape(12.dp)).background(if(chosen)p.tint else p.surface).border(if(chosen)2.dp else 1.dp,if(chosen)p.action else p.divider,RoundedCornerShape(12.dp))
                            .testTag("paper-asset-item-${entry.id}").semantics{selected=chosen}.clickable(enabled=canBrowse(state,shownEpoch),role=Role.Button){if(canBrowse(state,shownEpoch)&&!packsOpen&&exactResult(entry)&&category?.let{it!=entry.category}!=true){selectedEntry=entry;selectedEpoch=shownEpoch}}.padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally){
                            PaperCatalogArt(state.store,entry,p,Modifier.fillMaxWidth().aspectRatio(1f));Spacer(Modifier.height(4.dp));PaperText(entry.title,p,13f,true,maxLines=3)
                            if(chosen)PaperText("Selected",p,12f,true,color=p.action)
                        }
                    }
                }
                }
            }
        }
        val ready=read as? PaperAssetCatalogRead.Ready
        if(!packsOpen&&ready!=null){
            val selected=selectedEntry?.takeIf{selectedEpoch==shownEpoch&&exactResult(it)&&role in it.roles&&category?.let{c->c!=it.category}!=true}
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp,vertical=8.dp),verticalArrangement=Arrangement.spacedBy(4.dp)){
                selected?.let{PaperText(it.title,p,13f,true,maxLines=2)}
                val confirm:@Composable ()->Unit={PaperPrimary(p,if(role=="sticker")"Insert sticker"else"Use artwork","paper-asset-confirm-selection",selected!=null&&canBrowse(ready,shownEpoch),icon="Check"){
                    if(selected!=null)choose(ready,selected,shownEpoch)
                }}
                val cancel:@Composable ()->Unit={PaperTextAction(p,"Cancel","paper-asset-cancel-selection",busy==null&&pickerOwner==null&&remove==null){dismiss()}}
                BoxWithConstraints(Modifier.fillMaxWidth()){
                    if(maxWidth>=240.dp&&androidx.compose.ui.platform.LocalDensity.current.fontScale<=1.3f){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalAlignment=Alignment.CenterVertically){Box(Modifier.weight(1f)){confirm()};cancel()}
                    }else Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally){confirm();cancel()}
                }
            }
        }
        busy?.let{PaperText(it,p,13f,true,modifier=Modifier.padding(horizontal=22.dp,vertical=8.dp),color=p.action,maxLines=4)}
        installProgress?.let{(readBytes,declared)->if(installing){
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp,vertical=4.dp),verticalArrangement=Arrangement.spacedBy(6.dp)){
                val total=declared?.takeIf{readBytes<=it}
                if(total!=null)LinearProgressIndicator(progress=(readBytes.toDouble()/total).toFloat().coerceIn(0f,1f),modifier=Modifier.fillMaxWidth().testTag("paper-asset-install-progress"),color=p.action)
                else LinearProgressIndicator(modifier=Modifier.fillMaxWidth().testTag("paper-asset-install-progress"),color=p.action)
                PaperText(if(total!=null)"Read ${readBytes/1024} of ${total/1024} KiB"else"Read ${readBytes/1024} KiB",p,12.5f,color=p.secondary,modifier=Modifier.testTag("paper-asset-install-bytes"))
            }
        }}
        status?.let{PaperText(it,p,13f,modifier=Modifier.padding(horizontal=22.dp,vertical=8.dp),color=p.secondary,maxLines=5)}
    }
    remove?.let{request->PaperPopupTheme(p){AlertDialog(onDismissRequest={if(remove===request&&busy==null)remove=null},title={PaperText("Remove asset pack?",p,20f,true)},text={PaperText("Remove ${request.second.title} from the catalog? Artwork already placed in notes or saved as covers remains with those records.",p,14f,maxLines=8)},
        confirmButton={TextButton(modifier=Modifier.heightIn(min=48.dp).testTag("paper-asset-remove-confirm"),enabled=remove===request&&busy==null&&isCurrent(request.first),onClick={
            if(remove!==request||!isCurrent(request.first)||busy!=null)return@TextButton
            remove=null;busy="Removing asset pack…";status=null
            scope.launch{
                try{
                    val removed=withContext(Dispatchers.IO){request.first.store.remove(request.second)}
                    val next=try{withContext(Dispatchers.IO){PaperAssetCatalogRead.Ready(request.first.store,request.first.store.snapshot())}}catch(e:CancellationException){throw e}catch(_:Exception){null}
                    if(isCurrent(request.first)){
                        if(next==null)read=PaperAssetCatalogRead.Failed("Could not refresh pack status after removal. Retry.")
                        else{read=next;category=null;viewEpoch++;pageEpoch++;selectedEntry=null;status=if(removed&&next.snapshot.packs.none{it.id==request.second.id&&it.installed})"Asset pack removed. Saved artwork is unchanged."else"The selected pack was not confirmed removed. Review its current status."}
                    }
                }catch(e:CancellationException){throw e}catch(_:Exception){if(isCurrent(request.first)){status="Pack removal or cleanup could not finish. Refresh to see its actual catalog status.";generation++}}
                finally{if(live)busy=null}
            }
        }){PaperText("Remove",p,14f,true,color=p.destructive)}},dismissButton={TextButton(modifier=Modifier.heightIn(min=48.dp).testTag("paper-asset-remove-cancel"),onClick={if(remove===request)remove=null}){PaperText("Cancel",p,14f)}})}}
}
@Composable private fun PaperAssetCategoryChip(p:GrapseePaperPalette,label:String,chosen:Boolean,tag:String,enabled:Boolean,onClick:()->Unit){
    Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).clip(RoundedCornerShape(16.dp)).background(if(chosen)p.tint else p.fill).testTag(tag).semantics{selected=chosen}.clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(horizontal=12.dp),contentAlignment=Alignment.Center){PaperText(label,p,13f,true,color=if(chosen)p.action else p.text,maxLines=2)}
}

@Composable private fun PaperAssetPackRow(pack:PaperAssetPackStatus,p:GrapseePaperPalette,enabled:Boolean,onRemove:()->Unit){
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(p.surface).padding(12.dp).testTag("paper-asset-pack-${pack.id}"),verticalArrangement=Arrangement.spacedBy(4.dp)){
        PaperText(pack.title,p,15f,true,maxLines=3)
        PaperText(when{pack.problem!=null->pack.problem;pack.bundled->"Built in · ${pack.entryCount} artworks";pack.installed->"Installed · ${pack.entryCount} artworks";else->"Not installed · ${pack.entryCount} artworks in pack"},p,12.5f,color=if(pack.problem!=null)p.destructive else p.secondary,maxLines=4)
        if(pack.installed&&!pack.bundled)PaperTextAction(p,"Remove pack","paper-asset-pack-remove-${pack.id}",enabled,onRemove)
    }
}
