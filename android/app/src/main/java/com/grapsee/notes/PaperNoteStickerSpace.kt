package com.grapsee.notes

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateRotation
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private val stickerDecodeLanes=Semaphore(2)
private sealed interface StickerRasterReceipt {data object Loading:StickerRasterReceipt;data object Failed:StickerRasterReceipt;data class Ready(val image:ImageBitmap):StickerRasterReceipt}
@Composable private fun StickerPlacedRaster(placement:NoteStickerPlacement,p:GrapseePaperPalette,modifier:Modifier,sample:Int){
    val art=placement.art
    val receipt=remember(art,sample){mutableStateOf<StickerRasterReceipt>(StickerRasterReceipt.Loading)}
    LaunchedEffect(art,sample){
        receipt.value=try{withContext(Dispatchers.IO){stickerDecodeLanes.withPermit{
            val bytes=art.bytes();val options=BitmapFactory.Options().apply{inSampleSize=sample}
            val raster=BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)?:throw IllegalArgumentException("Invalid sticker")
            StickerRasterReceipt.Ready(raster.asImageBitmap())
        }}}catch(e:CancellationException){throw e}catch(_:Exception){StickerRasterReceipt.Failed}
    }
    Box(modifier,contentAlignment=Alignment.Center){when(val state=receipt.value){
        StickerRasterReceipt.Loading->CircularProgressIndicator(Modifier.size(15.dp),color=p.action,strokeWidth=1.5.dp)
        StickerRasterReceipt.Failed->PaperText("Artwork unavailable",p,10f,color=p.destructive,maxLines=2)
        is StickerRasterReceipt.Ready->Image(state.image,art.title,Modifier.fillMaxSize().testTag("paper-note-sticker-image-${placement.id}"),contentScale=ContentScale.FillBounds)
    }}
}

/** Genuine transparent ordinary-note body-width space. Existing writing is
 * never overlaid or intercepted. Only explicit edit mode owns touch gestures. */
@OptIn(ExperimentalFoundationApi::class)
@Composable internal fun PaperNoteStickerSpace(
    stickers:List<NoteStickerPlacement>,p:GrapseePaperPalette,modifier:Modifier=Modifier,
    edit:PaperStickerEditRequest?=null,shownDraft:Draft?=null,selectedId:String?=null,revealToken:Long=0L,
    onSelect:(String)->Unit={},onCommit:(PaperStickerEditRequest,Draft,NoteStickerPlacement,NoteStickerPlacement)->Boolean={_,_,_,_->false},
){
    if(stickers.isEmpty())return
    val selectedCurrent by rememberUpdatedState(onSelect);val commitCurrent by rememberUpdatedState(onCommit)
    var localPreview by remember(edit,shownDraft){mutableStateOf<NoteStickerPlacement?>(null)}
    BoxWithConstraints(modifier.fillMaxWidth().testTag("paper-note-sticker-space")){
        val bodyWidth=maxWidth;val density=LocalDensity.current;val bodyPx=with(density){bodyWidth.toPx()}
        val displayed=stickers.map{if(it.id==localPreview?.id)localPreview!! else it}
        val regionHeight=paperStickerRegionHeight(displayed)
        val gestures=if(edit!=null&&shownDraft!=null&&bodyPx>0)Modifier.pointerInput(edit,shownDraft,bodyPx){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=false)
                if(down.isConsumed)return@awaitEachGesture
                val original=paperStickerHitAt(stickers,down.position.x/bodyPx.toDouble(),down.position.y/bodyPx.toDouble())?:return@awaitEachGesture
                // The actual entered edit mode intentionally claims touches on
                // the selected artwork. Touches outside it still scroll the note.
                selectedCurrent(original.id);down.consume()
                var pan=Offset.Zero;var zoom=1.0;var rotation=0.0;var next=original;var cancelled=false
                try{
                    while(true){
                        val event=awaitPointerEvent()
                        if(event.changes.any{it.isConsumed}){cancelled=true;break}
                        if(event.changes.none{it.pressed})break
                        val delta=event.calculatePan();val factor=event.calculateZoom().toDouble();val angle=event.calculateRotation().toDouble()
                        if(delta.x.isFinite()&&delta.y.isFinite()&&factor.isFinite()&&factor>0&&angle.isFinite()){
                            pan+=delta;zoom*=factor;rotation+=angle
                            original.moved(original.centerX+pan.x/bodyPx,original.centerY+pan.y/bodyPx,original.width*zoom,original.rotationDegrees+rotation)?.let{next=it;localPreview=it}
                        }
                        event.changes.forEach{if(it.position!=it.previousPosition)it.consume()}
                    }
                    if(!cancelled&&next!=original)commitCurrent(edit,shownDraft,original,next)
                }finally{localPreview=null}
            }
        }else Modifier
        Box(Modifier.fillMaxWidth().height((bodyWidth.value*regionHeight.toFloat()).dp).then(gestures)){
            val sample=if(bodyPx<180f)2 else 1
            displayed.forEach{placement->key(placement.id){
                val x=placement.centerX-placement.halfExtentX;val y=placement.centerY-placement.halfExtentY
                val w=bodyWidth.value*(placement.halfExtentX*2).toFloat();val h=bodyWidth.value*(placement.halfExtentY*2).toFloat()
                val bring=remember{BringIntoViewRequester()}
                val selected=edit!=null&&selectedId==placement.id
                LaunchedEffect(revealToken,selected){if(revealToken>0&&selected){withFrameNanos{};bring.bringIntoView()}}
                Box(Modifier.offset{IntOffset((x*bodyPx).roundToInt(),(y*bodyPx).roundToInt())}.size(w.dp,h.dp).bringIntoViewRequester(bring)
                    .testTag("paper-note-sticker-placement-${placement.id}")
                    .semantics{if(edit!=null)this.selected=selected},contentAlignment=Alignment.Center){
                    StickerPlacedRaster(placement,p,Modifier.requiredSize((bodyWidth.value*placement.width.toFloat()).dp,(bodyWidth.value*placement.height.toFloat()).dp)
                        .graphicsLayer{rotationZ=placement.rotationDegrees.toFloat()}.then(if(selected)Modifier.border(1.dp,p.action,RoundedCornerShape(3.dp))else Modifier),sample)
                }
            }}
        }
    }
}

@Composable internal fun PaperStickerEditorSection(m:NotesModel,d:Draft,p:GrapseePaperPalette,owner:Any,selectedId:String?,revealToken:Long,onSelect:(String?)->Unit,onAdd:()->Unit){
    val request=m.paperStickerEditFor(d.draftId)
    val editable=!m.busy&&!m.saveRequested&&!m.isRecordingVoice
    if(d.stickers.isEmpty()&&request==null)return
    val selected=d.stickers.firstOrNull{it.id==selectedId}
    Column(Modifier.fillMaxWidth().testTag("paper-editor-stickers"),verticalArrangement=Arrangement.spacedBy(6.dp)){
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
            PaperText("Sticker space",p,16f,true,Modifier.weight(1f))
            if(request==null)PaperTextAction(p,"Edit stickers","paper-sticker-edit",editable){if(m.beginPaperStickerEdit(d,owner)!=null)onSelect(d.stickers.firstOrNull()?.id)}
            else PaperTextAction(p,"Done","paper-sticker-done",editable){if(m.endPaperStickerEdit(request))onSelect(null)}
        }
        if(request!=null){
            PaperTextAction(p,"Add sticker","paper-sticker-add",editable,onAdd)
            if(d.stickers.isNotEmpty())LazyRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                items(d.stickers,key={it.id}){item->Box(Modifier.heightIn(min=48.dp).widthIn(min=64.dp,max=150.dp).clip(RoundedCornerShape(12.dp)).background(if(selectedId==item.id)p.tint else p.fill)
                    .testTag("paper-sticker-select-${item.id}").semantics{this.selected=selectedId==item.id}.clickable(enabled=editable,role=Role.Button){if(m.paperStickerEditFor(d.draftId)===request&&m.draft===d)onSelect(item.id)}.padding(horizontal=9.dp),contentAlignment=Alignment.Center){PaperText(item.art.title,p,12.5f,true,color=if(selectedId==item.id)p.action else p.text,maxLines=2)}}
            }
            if(selected!=null){
                val actions=listOf(
                    StickerStep("Move left","left",x=-.035),StickerStep("Move right","right",x=.035),StickerStep("Move up","up",y=-.035),StickerStep("Move down","down",y=.035),
                    StickerStep("Smaller","smaller",scale=.88),StickerStep("Larger","larger",scale=1.12),StickerStep("Rotate left","rotate-left",angle=-15.0),StickerStep("Rotate right","rotate-right",angle=15.0))
                val cols=if(LocalConfiguration.current.screenWidthDp<196)1 else 2
                actions.chunked(cols).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                    row.forEach{action->val next=selected.moved(selected.centerX+action.x,selected.centerY+action.y,selected.width*action.scale,selected.rotationDegrees+action.angle)
                        Box(Modifier.weight(1f).heightIn(min=48.dp).clip(RoundedCornerShape(10.dp)).background(p.fill).testTag("paper-sticker-${action.tag}")
                            .clickable(enabled=editable&&next!=null&&next!=selected,role=Role.Button){if(next!=null)m.replacePaperSticker(request,d,selected,next)}.padding(horizontal=8.dp),contentAlignment=Alignment.Center){PaperText(action.title,p,12.5f,true,maxLines=2)}}
                    repeat(cols-row.size){Spacer(Modifier.weight(1f))}
                }}
                PaperTextAction(p,"Remove selected sticker","paper-sticker-remove",editable){if(m.removePaperSticker(request,d,selected))onSelect(null)}
            }else if(d.stickers.isNotEmpty())PaperText("Select a sticker to move, resize, rotate or remove it.",p,12.5f,color=p.secondary,maxLines=3)
            else PaperText("No stickers in this note. Add artwork or choose Done.",p,12.5f,color=p.secondary,maxLines=3)
        }
        PaperNoteStickerSpace(d.stickers,p,edit=request?.takeIf{editable},shownDraft=d,selectedId=selectedId,revealToken=revealToken,onSelect={id->if(m.paperStickerEditFor(d.draftId)===request&&m.draft===d)onSelect(id)},onCommit=m::replacePaperSticker)
    }
}
private data class StickerStep(val title:String,val tag:String,val x:Double=0.0,val y:Double=0.0,val scale:Double=1.0,val angle:Double=0.0)
