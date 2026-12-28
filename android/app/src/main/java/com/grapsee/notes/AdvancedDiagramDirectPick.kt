package com.grapsee.notes

import androidx.compose.runtime.*
import kotlinx.coroutines.*
import kotlin.math.hypot

/** Projection follows the same capped offscreen pixels as the renderer, independent of pan, rotation or zoom. */
internal class DiagramPointerProjection(val graph:GeometryDiagramGraph,val style:AdvancedDiagramStyle,val w:Int,val h:Int,val paperWidth:Int){
    val complete=CompletableDeferred<DiagramHitMap?>()
    var ready:DiagramHitMap? by mutableStateOf(null); private set
    fun xy(point:DrawingPoint)=GeometryPoint(point.x*w,point.y*h)
    suspend fun prepare(cache:DiagramRouteCache){
        try{
            val prepared=withContext(Dispatchers.Default){
                val physical=AdvancedDiagramState.physical(graph,w,h)
                cache.prepareHitMap(physical,w,h,style,w.toDouble()/paperWidth)
            }
            ready=prepared;complete.complete(prepared)
        }catch(ce:CancellationException){complete.cancel(ce);throw ce}
        catch(_:IllegalArgumentException){complete.complete(null)}
    }
}

@Composable internal fun rememberDiagramProjection(enabled:Boolean,doc:DrawingDocument,w:Int,h:Int):DiagramPointerProjection?{
    val layer=doc.activeLayer;val frame=doc.activeFrame
    val visible=enabled&&layer.opacity>0&&AdvancedLayerTree.visible(layer,frame)&&!AdvancedLayerTree.locked(layer,frame)&&
        AdvancedLayerTree.ancestors(layer.folderId,frame.layerFolders.orEmpty()).none{it.opacity<=0}
    val graph=if(visible)layer.advancedDiagramGraph else null;val style=layer.advancedDiagramStyle?:AdvancedDiagramStyle()
    val cache=remember{DiagramRouteCache()}
    val projection=remember(enabled,doc.id,doc.activeFrameId,doc.activeLayerId,graph,style,w,h,doc.width){graph?.let{DiagramPointerProjection(it,style,w,h,doc.width)}}
    LaunchedEffect(projection){projection?.prepare(cache)}
    return projection
}
internal class DiagramDeferredPress(val projection:DiagramPointerProjection,val doc:DrawingDocument,val start:DrawingPoint,val serial:Long,
    private val screenX:Float,private val screenY:Float,private val allowedMovement:Float){
    var moved=false; private set
    fun sample(x:Float,y:Float){if(hypot(x-screenX,y-screenY)>allowedMovement)moved=true}
}
internal class DiagramPointerState{
    var serial=0L
    var pending:DiagramDeferredPress?=null
    fun interrupt(){serial++;pending=null}
}

/** Selection chrome only. Coordinates follow the rendered Bézier, never serialized into artwork. */
internal fun drawDiagramConnectorHalo(canvas:android.graphics.Canvas,paper:android.graphics.RectF,projection:DiagramPointerProjection,
    id:String,density:Float){
    val route=projection.ready?.pathFor(id)?:return
    val nodes=route.nodes;if(nodes.size<2||paper.isEmpty)return
    fun x(v:Double)=paper.left+(v/projection.w*paper.width()).toFloat()
    fun y(v:Double)=paper.top+(v/projection.h*paper.height()).toFloat()
    val path=android.graphics.Path();val first=nodes.first().point;path.moveTo(x(first.x),y(first.y))
    for(i in 1 until nodes.size){val a=nodes[i-1];val b=nodes[i]
        if(a.outgoing==null&&b.incoming==null)path.lineTo(x(b.point.x),y(b.point.y))
        else{val p=a.outgoing?:a.point;val q=b.incoming?:b.point;path.cubicTo(x(p.x),y(p.y),x(q.x),y(q.y),x(b.point.x),y(b.point.y))}
    }
    val ink=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{style=android.graphics.Paint.Style.STROKE;strokeCap=android.graphics.Paint.Cap.ROUND;strokeJoin=android.graphics.Paint.Join.ROUND}
    val saved=canvas.save()
    try{
        canvas.clipRect(paper);ink.color=0x5F8577FA;ink.strokeWidth=5.5f*density;canvas.drawPath(path,ink)
        ink.color=0xFFFBF6FF.toInt();ink.strokeWidth=1.35f*density;ink.pathEffect=android.graphics.DashPathEffect(floatArrayOf(3f*density,4f*density),0f);canvas.drawPath(path,ink)
    }finally{canvas.restoreToCount(saved)}
}
