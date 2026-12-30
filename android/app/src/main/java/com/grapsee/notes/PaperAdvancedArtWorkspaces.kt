package com.grapsee.notes

import android.content.Context
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.roundToInt
import java.util.Base64

/** Original/edited previews differ by the actual active-layer effect stack
 * only. All other artwork, layer graph, masks and document paper are kept. */
internal fun paperEffectDocument(doc:DrawingDocument,stack:AdvancedEffectStack?):DrawingDocument {
    val layer=doc.activeLayer
    val frame=doc.activeFrame.copy(layers=doc.activeFrame.layers.map{if(it.id==layer.id)it.copy(advancedImageEffects=stack)else it})
    return doc.copy(frames=doc.frames.map{if(it.id==frame.id)frame else it})
}
/** Render receipts identify the actual immutable source instance and the
 * exact pending effect stack (null is the genuine original without effects). */
internal class PaperEffectComparisonRequest(val document:DrawingDocument,val stack:AdvancedEffectStack?){
    override fun equals(other:Any?)=other is PaperEffectComparisonRequest&&document===other.document&&stack==other.stack
    override fun hashCode()=31*System.identityHashCode(document)+(stack?.hashCode()?:0)
}
internal data class PaperEffectComparisonFrame<T>(val image:T?,val failure:String?=null)
internal data class PaperEffectComparisonState<T>(val original:T?,val edited:T?,val failure:String?=null){
    val ready get()=original!=null&&edited!=null
}
internal fun <T> paperCurrentEffectComparison(
    original:PaperCurrentReceipt<PaperEffectComparisonRequest,PaperEffectComparisonFrame<T>>?,
    edited:PaperCurrentReceipt<PaperEffectComparisonRequest,PaperEffectComparisonFrame<T>>?,
    originalRequest:PaperEffectComparisonRequest,editedRequest:PaperEffectComparisonRequest,attempt:Int
):PaperEffectComparisonState<T>{
    val a=original?.currentFor(originalRequest,attempt);val b=edited?.currentFor(editedRequest,attempt)
    // Never display one current half with an earlier source or edit. Only a
    // current actual failure can present the real Retry affordance.
    return if(a?.image!=null&&b?.image!=null)PaperEffectComparisonState(a.image,b.image)
    else PaperEffectComparisonState(null,null,a?.failure?:b?.failure)
}
@Composable private fun rememberPaperEffectComparisonFrame(request:PaperEffectComparisonRequest,attempt:Int):
    PaperCurrentReceipt<PaperEffectComparisonRequest,PaperEffectComparisonFrame<ImageBitmap>>?{
    val receipt by produceState<PaperCurrentReceipt<PaperEffectComparisonRequest,PaperEffectComparisonFrame<ImageBitmap>>?>(null,request,attempt){
        val result=try{PaperEffectComparisonFrame(withContext(Dispatchers.Default){
            DrawingRaster.render(paperEffectDocument(request.document,request.stack),maxDimension=1024).asImageBitmap()
        })}catch(e:kotlinx.coroutines.CancellationException){throw e}
        catch(_:OutOfMemoryError){PaperEffectComparisonFrame<ImageBitmap>(null,"Not enough memory to render this comparison.")}
        catch(_:Exception){PaperEffectComparisonFrame<ImageBitmap>(null,"Could not render the artwork comparison.")}
        value=PaperCurrentReceipt(request,attempt,result)
    }
    return receipt
}
@Composable internal fun PaperEffectComparison(p:GrapseePaperPalette,regular:Boolean,document:DrawingDocument,draft:AdvancedEffectStack,zoom:Float,modifier:Modifier=Modifier){
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    var split by rememberSaveable(document.id,document.activeLayerId){mutableFloatStateOf(.5f)}
    var attempt by remember(document.id,document.activeFrameId,document.activeLayerId){mutableIntStateOf(0)}
    val originalRequest=PaperEffectComparisonRequest(document,null)
    val editedRequest=PaperEffectComparisonRequest(document,draft)
    val liveOriginalRequest by rememberUpdatedState(originalRequest)
    val liveEditedRequest by rememberUpdatedState(editedRequest)
    val shownAttempt=attempt
    val originalReceipt=rememberPaperEffectComparisonFrame(originalRequest,attempt)
    val editedReceipt=rememberPaperEffectComparisonFrame(editedRequest,attempt)
    val comparison=paperCurrentEffectComparison(originalReceipt,editedReceipt,originalRequest,editedRequest,attempt)
    val raw=comparison.original;val changed=comparison.edited
        BoxWithConstraints(modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
        .clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("paper-effect-before-after")){
        val containerWidth=maxWidth
        Canvas(Modifier.fillMaxSize().testTag("paper-effect-comparison-slider").semantics{
            contentDescription=if(comparison.ready)"Compare actual original and edited artwork" else if(comparison.failure!=null)"Artwork comparison unavailable" else "Rendering actual artwork comparison";progressBarRangeInfo=ProgressBarRangeInfo(split,0f..1f)
            setProgress{split=it.coerceIn(0f,1f);true}
        }.pointerInput(Unit){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=false)
                fun move(x:Float){split=(x/size.width.coerceAtLeast(1)).coerceIn(.02f,.98f)}
                move(down.position.x);down.consume()
                while(true){val e=awaitPointerEvent();val t=e.changes.firstOrNull{it.id==down.id}?:break
                    if(!t.pressed||e.changes.any{it.id!=down.id&&it.pressed})break
                    move(t.position.x);t.consume()
                }
            }
        }){
            val a=raw;val b=changed
            if(a!=null&&b!=null){
                val factor=minOf(size.width/a.width,size.height/a.height)*zoom.coerceIn(.25f,4f)
                val w=(a.width*factor).roundToInt().coerceAtLeast(1);val h=(a.height*factor).roundToInt().coerceAtLeast(1)
                val offset=IntOffset(((size.width-w)/2).roundToInt(),((size.height-h)/2).roundToInt())
                val dest=IntSize(w,h)
                drawImage(b,dstOffset=offset,dstSize=dest)
                clipRect(right=size.width*split){drawImage(a,dstOffset=offset,dstSize=dest)}
                drawLine(Color.White,Offset(size.width*split,0f),Offset(size.width*split,size.height),1.6.dp.toPx())
            }
        }
        if(raw==null||changed==null){
            val failure=comparison.failure
            if(failure==null)PaperText("Rendering the actual artwork…",p,13f,color=p.secondary,modifier=Modifier.align(Alignment.Center))
            else Column(Modifier.align(Alignment.Center).padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally){
                PaperText(failure,p,13f,color=p.destructive)
                PaperTextAction(p,"Retry comparison","paper-effect-comparison-retry"){
                    if(liveOriginalRequest==originalRequest&&liveEditedRequest==editedRequest&&attempt==shownAttempt)attempt++
                }
            }
        }else{
            listOf("Original" to Alignment.TopStart,"Edited" to Alignment.TopEnd).forEach{(label,alignment)->
                Box(Modifier.align(alignment).padding(16.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xc0181434))
                    .padding(horizontal=12.dp,vertical=5.dp)){PaperText(label,p,11.5f,true,color=Color.White)}
            }
            Box(Modifier.align(Alignment.CenterStart).offset(x=(containerWidth*split-24.dp).coerceIn((-24).dp,containerWidth-24.dp)).size(48.dp),
                contentAlignment=Alignment.Center){
                Box(Modifier.size(28.dp).clip(CircleShape).background(Color.White),contentAlignment=Alignment.Center){
                    GrapseePaperIcon("ChevronsLeftRight",null,Modifier.size(14.dp),tint=Color(0xff181434))
                }
            }
        }
    }
}

/** Session-only placement choices survive the real Canvas/Brushes route
 * round trip without editing stored artwork or calling a drawing tool. */
internal data class PaperStampChoices(val key:String,val size:Double,val opacity:Double,val rotateToStroke:Boolean)
internal object PaperStampChoiceMemory{
    private val choices=java.util.WeakHashMap<DrawingEngine,PaperStampChoices>()
    @Synchronized fun current(engine:DrawingEngine):PaperStampChoices=
        choices[engine]?:PaperStampChoices("k6",engine.brush.size,engine.brush.opacity,false)
    @Synchronized fun remember(engine:DrawingEngine,value:PaperStampChoices){
        require(paperCatStamps.any{it.key==value.key}&&value.size.isFinite()&&value.size in .5..512.0&&
            value.opacity.isFinite()&&value.opacity in 0.0..1.0)
        choices[engine]=value
    }
}
internal fun paperStampNavigationBlocked(paper:Boolean,placementActive:Boolean):Boolean=
    paper&&placementActive
/** Same guard is used by actual route and history callbacks, and keeps the
 * operation owner in place while the current asset is being inserted. */
internal fun withPaperStampNavigation(paper:Boolean,placementActive:Boolean,onBlocked:()->Unit,action:()->Unit):Boolean{
    // Placement ownership is authoritative regardless of the composed tab.
    if(paperStampNavigationBlocked(paper,placementActive)){onBlocked();return false}
    action();return true
}
internal data class PaperCatStamp(val key:String,val name:String,val width:Int,val height:Int)
internal val paperCatStamps=listOf(PaperCatStamp("k0","Folder cat",274,244),PaperCatStamp("k1","Magnifier cat",300,186),
    PaperCatStamp("k2","Tag cat",317,240),PaperCatStamp("k3","Star cat",243,231),PaperCatStamp("k6","Artist cat",319,231),
    PaperCatStamp("k7","Letter cat",270,221),PaperCatStamp("k5","Gift cat",314,206),PaperCatStamp("k8","Moon cat",287,263))
/** Integration owns the exact handover raster assets. Dynamic lookup is
 * intentional to keep this native module independent of asset staging order.
 * Missing assets are explicitly unavailable, never replaced with a drawing. */
internal fun paperCatResource(context:Context,stamp:PaperCatStamp):Int =
    context.resources.getIdentifier("paper_${stamp.key}","drawable",context.packageName)
internal fun paperCatStampMark(doc:DrawingDocument,stamp:PaperCatStamp,png:ByteArray,size:Double,opacity:Double,rotateToStroke:Boolean):DrawingObject{
    require(size.isFinite()&&size in .5..512.0&&opacity.isFinite()&&opacity in 0.0..1.0)
    val fitted=minOf(size/maxOf(stamp.width,stamp.height),doc.width.toDouble()/stamp.width,doc.height.toDouble()/stamp.height)
    val width=stamp.width*fitted/doc.width;val height=stamp.height*fitted/doc.height
    val latest=doc.activeLayer.objects.asReversed().firstOrNull{it.kind=="stroke"&&it.points.size>=2}
    val angle=if(rotateToStroke&&latest!=null){
        val end=latest.points.last();val prev=latest.points.dropLast(1).asReversed().firstOrNull{it.x!=end.x||it.y!=end.y}
        if(prev==null)0.0 else atan2((end.y-prev.y)*doc.height,(end.x-prev.x)*doc.width)*180.0/PI
    }else 0.0
    return DrawingObject(kind="image",toolId="import.image",points=listOf(DrawingPoint(.5-width/2,.5-height/2),DrawingPoint(.5+width/2,.5+height/2)),
        size=size,opacity=opacity,rotation=angle,imageBase64=Base64.getEncoder().encodeToString(png),advancedAssetName=stamp.name,advancedAssetKind="png")
}
@Composable internal fun PaperCatStampSheet(p:GrapseePaperPalette,regular:Boolean,selectedKey:String,zoom:Float,enabled:Boolean=true,onPick:(PaperCatStamp)->Unit){
    val context=LocalContext.current
    var search by rememberSaveable{mutableStateOf(false)}
    var query by rememberSaveable{mutableStateOf("")}
    val found=paperCatStamps.filter{query.isBlank()||it.name.contains(query,true)}
    Box(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
        .clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("paper-cat-sticker-sheet")){
        Column(Modifier.fillMaxSize().padding(horizontal=if(regular)17.dp else 10.dp,vertical=7.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                if(search)BasicTextField(query,{query=it.take(80)},Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-sticker-search"),
                    textStyle=GrapseePaperTypography.style(14f).copy(color=p.text),cursorBrush=SolidColor(p.action),singleLine=true,enabled=enabled)
                else PaperText("Notebook stickers",p,17f,true,Modifier.weight(1f),maxLines=2)
                PaperIconButton(if(search)"X"else"Search",if(search)"Close sticker search"else"Search stickers",p,size=18.dp,
                    modifier=Modifier.testTag("paper-sticker-search-toggle"),enabled=enabled){search=!search;if(!search)query=""}
            }
            Box(Modifier.fillMaxWidth().height(.7.dp).background(p.divider))
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()){
                val columns=if(maxWidth>=380.dp)4 else if(maxWidth>=240.dp)3 else 2
                val rows=((found.size+columns-1)/columns).coerceAtLeast(1)
                val slotHeight=((maxHeight-6.dp)/rows).coerceAtLeast(88.dp)
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(4.dp)){
                    if(found.isEmpty())PaperText("No matching stickers",p,13f,color=p.secondary)
                    found.chunked(columns).forEach{row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            row.forEach{stamp->
                                val res=remember(context,stamp){paperCatResource(context,stamp)}
                                val chosen=selectedKey==stamp.key
                                val shape=RoundedCornerShape(13.dp)
                                Box(Modifier.weight(1f).height(slotHeight).clip(shape).background(if(chosen)p.tint else Color.Transparent)
                                    .then(if(chosen)Modifier.border(1.4.dp,p.action,shape)else Modifier)
                                    .testTag("paper-sticker-${stamp.key}").semantics{contentDescription=stamp.name;selected=chosen}
                                    .clickable(enabled=res!=0&&enabled,role=Role.Button){onPick(stamp)},contentAlignment=Alignment.Center){
                                    if(res!=0)Image(painterResource(res),null,Modifier.fillMaxSize().padding(8.dp).graphicsLayer(scaleX=zoom,scaleY=zoom),contentScale=ContentScale.Fit)
                                    else PaperText("Asset unavailable",p,11f,color=p.secondary,maxLines=2)
                                }
                            }
                            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                        }
                    }
                }
            }
        }
    }
}
