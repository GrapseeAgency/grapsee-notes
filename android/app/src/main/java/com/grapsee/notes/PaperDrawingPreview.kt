package com.grapsee.notes

import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.os.SystemClock
import android.util.Log
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** A displayed preview is a result of one exact immutable source, not merely
 * a reused document/scene ID or a structurally equal replacement object. */
internal class PaperPreviewOwner(val document:DrawingDocument,val timeline:AdvancedAnimationState,val sceneId:String){
    override fun equals(other:Any?)=other is PaperPreviewOwner&&document===other.document&&timeline===other.timeline&&sceneId==other.sceneId
    override fun hashCode()=31*(31*System.identityHashCode(document)+System.identityHashCode(timeline))+sceneId.hashCode()
}
/** The still export callback can target a real isolated asset snapshot, not
 * necessarily the engine's entire document. Keep that exact identity, actual
 * active frame and the same transparency option as the existing exporter. */
internal class PaperStaticExportPreviewSource(val document:DrawingDocument,val frameId:String,val transparent:Boolean){
    override fun equals(other:Any?)=other is PaperStaticExportPreviewSource&&document===other.document&&frameId==other.frameId&&transparent==other.transparent
    override fun hashCode()=31*(31*System.identityHashCode(document)+frameId.hashCode())+transparent.hashCode()
}
internal data class PaperPreviewRequest(val owner:PaperPreviewOwner,val timeMs:Int,val onion:Boolean,
    val transferFormat:String?=null,val staticExport:PaperStaticExportPreviewSource?=null)
internal data class PaperCurrentReceipt<K,T>(val request:K,val attempt:Int,val value:T){
    fun currentFor(current:K,currentAttempt:Int):T?=
        value.takeIf{request==current&&attempt==currentAttempt}
}
internal typealias PaperPreviewReceipt<T> = PaperCurrentReceipt<PaperPreviewRequest,T>
internal class PaperThumbnailRequest(val document:DrawingDocument,val frameId:String){
    override fun equals(other:Any?)=other is PaperThumbnailRequest&&document===other.document&&frameId==other.frameId
    override fun hashCode()=31*System.identityHashCode(document)+frameId.hashCode()
}
internal data class PaperCodecRequest(val width:Int,val height:Int,val fps:Int)
internal data class PaperCodecCheck(val formats:List<String>?)
internal data class PaperTransferSelection(val format:String,val maximum:Int,val fps:Int,val range:String)
internal data class PaperEvaluatedPreview(val bitmap:Bitmap?,val error:String?,val retry:()->Unit)

/** Debuggable app only, bounded per real workspace owner. Never log note,
 * document/scene/frame IDs, artwork, path, text, or exception messages. */
internal class PaperPreviewDiagnostics(private val enabled:Boolean,private val route:String){
    private val emitted=AtomicInteger()
    fun record(event:String,started:Long){
        if(enabled&&emitted.getAndIncrement()<64)
            Log.d("PaperDrawingPreview","$route $event elapsedMs=${(SystemClock.elapsedRealtime()-started).coerceAtLeast(0)}")
    }
}
@Composable internal fun rememberPaperPreviewDiagnostics(engine:DrawingEngine,route:String):PaperPreviewDiagnostics{
    val context=LocalContext.current
    val enabled=context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE !=0
    return remember(engine,route,enabled){PaperPreviewDiagnostics(enabled,route)}
}

/** Serial, real worker render. A canceled native bitmap must never publish
 * stale pixels to the current Compose viewport. Do not recycle a bitmap
 * already handed to a live Image; only discard an unpresented result. */
internal suspend fun renderPaperPreviewBitmap(gate:Mutex,render:()->Bitmap):Bitmap=gate.withLock{
    withContext(Dispatchers.Default){
        val image=render()
        try{currentCoroutineContext().ensureActive();image}
        catch(e:CancellationException){image.recycle();throw e}
    }
}

/** Static animation and transfer previews use the same current-only receipt.
 * A changed source/playhead/onion/scene or retry has no accepted bitmap until
 * the real native worker returns the exact new result. */
@Composable internal fun rememberPaperEvaluatedPreview(engine:DrawingEngine,request:PaperPreviewRequest,enabled:Boolean,gate:Mutex,
    diagnostics:PaperPreviewDiagnostics):PaperEvaluatedPreview{
    var attempt by remember(engine){mutableIntStateOf(0)}
    var rendered by remember(engine){mutableStateOf<PaperPreviewReceipt<Bitmap>?>(null)}
    var failure by remember(engine){mutableStateOf<PaperPreviewReceipt<String>?>(null)}
    val liveRequest by rememberUpdatedState(request);val liveEnabled by rememberUpdatedState(enabled)
    LaunchedEffect(engine,request,enabled,attempt){
        if(!enabled)return@LaunchedEffect
        val expectedAttempt=attempt
        val started=SystemClock.elapsedRealtime()
        fun current()=liveEnabled&&liveRequest==request&&expectedAttempt==attempt&&engine.document===request.owner.document
        diagnostics.record("static queued",started)
        try{
            val bitmap=renderPaperPreviewBitmap(gate){
                diagnostics.record("static worker start",started)
                val still=request.staticExport
                val bitmap=if(still!=null){
                    require(still.document.activeFrameId==still.frameId)
                    // Match AdvancedImportExportMedia's actual export source,
                    // without mutating the engine, timeline or editing frame.
                    val source=if((still.document.transparentPaper==true)==still.transparent)still.document else still.document.copy(transparentPaper=still.transparent)
                    DrawingRaster.render(source,still.frameId,768)
                }else DrawingRaster.renderAdvancedAnimation(request.owner.document,request.owner.timeline,request.owner.sceneId,request.timeMs,768,request.onion)
                bitmap.also{diagnostics.record("static worker complete",started)}
            }
            if(current()){
                rendered=PaperPreviewReceipt(request,expectedAttempt,bitmap);failure=null
                diagnostics.record("static accepted",started)
            }else{
                bitmap.recycle();diagnostics.record("static stale rejected",started)
            }
        }catch(e:CancellationException){diagnostics.record("static canceled",started);throw e}
        catch(_:OutOfMemoryError){
            diagnostics.record("static memory error",started)
            if(current()){rendered=null;failure=PaperPreviewReceipt(request,expectedAttempt,"Not enough memory for this preview.")}
        }catch(_:Exception){
            diagnostics.record("static render error",started)
            if(current()){rendered=null;failure=PaperPreviewReceipt(request,expectedAttempt,"Could not render this preview.")}
        }
    }
    val current=enabled&&engine.document===request.owner.document
    return PaperEvaluatedPreview(
        if(current)rendered?.currentFor(request,attempt)else null,
        if(current)failure?.currentFor(request,attempt)else null,
        {if(liveEnabled&&engine.document===liveRequest.owner.document){attempt++;rendered=null;failure=null}}
    )
}
