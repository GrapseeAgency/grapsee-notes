package com.grapsee.notes

import androidx.compose.foundation.layout.*
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext

/** Equality deliberately uses the immutable source document owner, not an
 * equal copy of its content. A stale computation can never enable Apply. */
internal class PaperCanvasDimensionRequest(val source:DrawingDocument,val width:Int,val height:Int,val dpi:Int){
    fun matches(doc:DrawingDocument,w:Int,h:Int,dpi:Int)=source===doc&&width==w&&height==h&&this.dpi==dpi
    override fun equals(other:Any?)=other is PaperCanvasDimensionRequest&&matches(other.source,other.width,other.height,other.dpi)
    override fun hashCode()=(((System.identityHashCode(source)*31+width)*31+height)*31+dpi)
}
internal data class PaperCanvasDimensionOutcome(val request:PaperCanvasDimensionRequest,val candidate:DrawingDocument?)
/** One serialized latest-only worker. collectLatest cancels and joins the
 * previous computation; intermediate actual inputs cannot queue validations
 * or publish an old document. All full validation still runs in the same engine. */
internal suspend fun collectPaperCanvasDimensionCandidates(requests:Flow<PaperCanvasDimensionRequest?>,
    dispatcher:CoroutineDispatcher=Dispatchers.Default,onResult:(PaperCanvasDimensionOutcome?)->Unit){
    requests.collectLatest{request->
        onResult(null)
        if(request!=null){
            delay(45)
            val candidate=withContext(dispatcher){paperCanvasDimensionCandidate(request.source,request.width,request.height,request.dpi)}
            onResult(PaperCanvasDimensionOutcome(request,candidate))
        }
    }
}
@Composable internal fun rememberPaperCanvasDimensionOutcome(engine:DrawingEngine,request:PaperCanvasDimensionRequest?):PaperCanvasDimensionOutcome?{
    val latest by rememberUpdatedState(request)
    var result by remember(engine){mutableStateOf<PaperCanvasDimensionOutcome?>(null)}
    LaunchedEffect(engine){
        collectPaperCanvasDimensionCandidates(snapshotFlow{latest}){outcome->
            if(outcome==null||outcome.request==latest)result=outcome
        }
    }
    return result?.takeIf{it.request==request}
}
private class StaticPreviewExit(val source:DrawingDocument,val action:()->Unit)
/** A dirty explicit Apply/Discard may immediately perform real Undo/Redo.
 * Both actual engine changes can coalesce into one Compose frame, leaving
 * the final owner equal to the original observed model. Synchronize only
 * the completed local preview to the final live owner, after the action. */
internal fun completePaperStaticPreviewAction(action:()->Unit,currentOwner:()->DrawingDocument,synchronize:(DrawingDocument)->Unit){
    try{action()}finally{synchronize(currentOwner())}
}
/** Only actual Paper static workspaces use this guard. A preview is neither
 * silently applied nor silently discarded when navigating away. */
@Composable internal fun rememberPaperStaticPreviewGuard(p:GrapseePaperPalette,source:DrawingDocument,
    currentOwner:()->DrawingDocument,isDirty:()->Boolean,canApply:Boolean,apply:()->Boolean,discard:()->Unit,
    synchronize:(DrawingDocument)->Unit={}):((()->Unit)->Unit){
    var exit by remember{mutableStateOf<StaticPreviewExit?>(null)}
    var failure by remember{mutableStateOf(false)}
    exit?.let{pending->
        val current=pending.source===source&&pending.source===currentOwner()
        fun finish(){exit=null;failure=false;completePaperStaticPreviewAction(pending.action,currentOwner,synchronize)}
        PaperPopupTheme(p){AlertDialog(onDismissRequest={exit=null;failure=false},modifier=Modifier.testTag("paper-static-preview-navigation"),
            title={PaperText("Unapplied preview changes",p,19f,true)},text={Column(Modifier.fillMaxWidth()){
                PaperText(if(current)"Apply commits this preview before continuing and may clear redo history. Discard removes only this preview before continuing. Stay here keeps editing."else"The drawing changed while this choice was open. Stay here and review the current preview.",p,13.5f,color=p.secondary,maxLines=6)
                if(failure)PaperText("The current preview could not be applied. Your changes are kept.",p,13f,color=p.destructive,maxLines=4)
                PaperTextAction(p,"Apply & continue","paper-static-preview-apply",current&&canApply){
                    if(pending.source===currentOwner()&&apply())finish()else failure=true
                }
                PaperTextAction(p,"Discard preview","paper-static-preview-discard",current){
                    if(pending.source===currentOwner()){discard();finish()}else failure=true
                }
            }},confirmButton={PaperTextAction(p,"Stay here","paper-static-preview-stay"){exit=null;failure=false}})}
    }
    return {action->
        if(exit==null){
            if(isDirty()){failure=false;exit=StaticPreviewExit(source,action)}else action()
        }
    }
}
