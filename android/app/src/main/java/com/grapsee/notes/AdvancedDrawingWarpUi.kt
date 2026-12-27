package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Base64
import kotlin.math.hypot
import kotlin.math.roundToInt

private data class WarpSource(val width:Int,val height:Int,val bitmap:Bitmap)
@Composable internal fun AdvancedRasterWarpDialog(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,mode:String,close:()->Unit){
    val selected=s.document.activeLayer.objects.singleOrNull{it.id in s.engine.selection&&it.kind=="image"&&it.shape!="region-cut"}
    val snapshot=s.document
    val scope=rememberCoroutineScope()
    var message by remember{mutableStateOf<String?>(null)}
    val source by produceState<Result<WarpSource>?>(null,selected?.id,selected?.imageBase64){
        if(selected!=null)value=withContext(Dispatchers.Default){
            try{
                val (w,h)=AdvancedRasterWarpMedia.dimensions(snapshot,selected.id)
                val data=Base64.getDecoder().decode(selected.imageBase64)
                val bitmap=BitmapFactory.decodeByteArray(data,0,data.size)?:error("Image could not be decoded")
                Result.success(WarpSource(w,h,bitmap))
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){Result.failure(e)}catch(e:OutOfMemoryError){Result.failure(e)}
        }
    }
    val realSource=source?.getOrNull()
    var columns by remember{mutableIntStateOf(3)};var rows by remember{mutableIntStateOf(3)}
    val points=remember(realSource,mode,columns,rows){mutableStateListOf<GeometryPoint>().apply{
        realSource?.let{src->
            if(mode=="mesh"){for(y in 0 until rows)for(x in 0 until columns)add(GeometryPoint(src.width*x.toDouble()/(columns-1),src.height*y.toDouble()/(rows-1)))}
            else addAll(listOf(GeometryPoint(0.0,0.0),GeometryPoint(src.width.toDouble(),0.0),GeometryPoint(src.width.toDouble(),src.height.toDouble()),GeometryPoint(0.0,src.height.toDouble())))
        }
    }}
    var center by remember(realSource){mutableStateOf(realSource?.let{GeometryPoint(it.width/2.0,it.height/2.0)}?:GeometryPoint(0.0,0.0))}
    var delta by remember{mutableStateOf(GeometryPoint(0.0,0.0))}
    var radius by remember(realSource){mutableDoubleStateOf(realSource?.let{minOf(it.width,it.height)*.25}?:24.0)}
    var strength by remember{mutableDoubleStateOf(.7)}
    var selectedPoint by remember{mutableIntStateOf(0)}
    var result by remember{mutableStateOf<AdvancedRasterWarpResult?>(null)}
    var preview by remember{mutableStateOf<Bitmap?>(null)}
    var busy by remember{mutableStateOf(false)}
    fun clearPreview(){result=null;preview=null}
    AdvDialog(p,m,when(mode){"mesh"->"Mesh Warp";"liquify"->"Liquify";else->geometryLabel(mode)},"advanced-warp-dialog-$mode",{if(!busy)close()}){
        if(selected==null){AdvText("Select one real editable image or lift a pixel region first. Vector paths remain editable in the vector warp tool.",p,m,18,maxLines=4,muted=true)
            AdvButton(p,m,"Select pixels","advanced-warp-select-pixels",{close();s.onPageChange(AdvancedDrawingPage.Selection)},Modifier.fillMaxWidth(),StudioGlyph.Select)
        }else if(realSource==null){AdvText(source?.exceptionOrNull()?.message?.take(180)?:"Loading actual image. Warp supports a source up to 2048 pixels per side and a 2 MiB editable result.",p,m,16,maxLines=4,muted=true)}
        else{
            val w=realSource.width;val h=realSource.height
            if(mode=="mesh"){
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvNumber(p,m,columns.toDouble(),2.0..8.0,"Columns","advanced-warp-columns",{columns=it.roundToInt();selectedPoint=0;clearPreview()},Modifier.weight(1f))
                    AdvNumber(p,m,rows.toDouble(),2.0..8.0,"Rows","advanced-warp-rows",{rows=it.roundToInt();selectedPoint=0;clearPreview()},Modifier.weight(1f))
                }
            }
            AdvText(if(mode=="liquify")"Drag on the image to set a real local liquify displacement."else"Drag the actual control points or enter their local image coordinates.",p,m,17,maxLines=3)
            Box(Modifier.fillMaxWidth().heightIn(max=m.height*.40f).aspectRatio((w.toFloat()/h).coerceIn(.35f,3.0f)).advPanel(p,m.radius).testTag("advanced-warp-source")){
                Image((preview?:realSource.bitmap).asImageBitmap(),if(preview==null)"Actual source image"else"Actual computed warp preview",Modifier.fillMaxSize(),contentScale=ContentScale.FillBounds)
                Canvas(Modifier.fillMaxSize().testTag("advanced-warp-controls").pointerInput(mode,w,h,points.size,busy){
                    if(busy)return@pointerInput
                    var active=0
                    var start=Offset.Zero
                    detectDragGestures(onDragStart={at->
                        start=at
                        if(mode=="liquify"){center=GeometryPoint((at.x/size.width*w).toDouble().coerceIn(0.0,w.toDouble()),(at.y/size.height*h).toDouble().coerceIn(0.0,h.toDouble()));delta=GeometryPoint(0.0,0.0)}
                        else if(points.isNotEmpty()){
                            active=points.indices.minByOrNull{i->hypot((points[i].x/w*size.width-at.x),(points[i].y/h*size.height-at.y))}?:0
                            selectedPoint=active
                        }
                        clearPreview()
                    }){change,drag->
                        change.consume()
                        if(mode=="liquify"){
                            delta=GeometryPoint((change.position.x-start.x)/size.width*w.toDouble(),(change.position.y-start.y)/size.height*h.toDouble())
                        }else if(active in points.indices){
                            points[active]=GeometryPoint((points[active].x+drag.x/size.width*w).coerceIn(0.0,w.toDouble()),
                                (points[active].y+drag.y/size.height*h).coerceIn(0.0,h.toDouble()))
                        }
                    }
                }){
                    fun at(point:GeometryPoint)=Offset((point.x/w*size.width).toFloat(),(point.y/h*size.height).toFloat())
                    if(mode=="liquify"){
                        val a=at(center);val b=at(center+delta)
                        drawCircle(p.gold,(radius/w*size.width).toFloat(),a,style=Stroke(1.3.dp.toPx()))
                        drawLine(p.gold,a,b,2.dp.toPx());drawCircle(p.olive,4.dp.toPx(),a);drawCircle(p.gold,5.dp.toPx(),b)
                    }else{
                        if(mode=="mesh"){for(y in 0 until rows)for(x in 0 until columns){
                            val i=y*columns+x
                            if(x+1<columns)drawLine(p.gold,at(points[i]),at(points[i+1]),1.4.dp.toPx())
                            if(y+1<rows)drawLine(p.gold,at(points[i]),at(points[i+columns]),1.4.dp.toPx())
                        }}else if(points.size==4)for(i in points.indices)drawLine(p.gold,at(points[i]),at(points[(i+1)%points.size]),1.6.dp.toPx())
                        points.forEachIndexed{i,point->drawCircle(if(i==selectedPoint)p.olive else p.gold,if(i==selectedPoint)6.dp.toPx()else 4.dp.toPx(),at(point))}
                    }
                }
            }
            if(mode=="liquify"){
                AdvSlider(p,m,"Radius","advanced-warp-radius",radius,1.0..maxOf(w,h).toDouble(),{radius=it;clearPreview()},format={"${it.roundToInt()} px"})
                AdvSlider(p,m,"Strength","advanced-warp-strength",strength,0.0..1.0,{strength=it;clearPreview()})
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvNumber(p,m,delta.x,-w.toDouble()..w.toDouble(),"ΔX","advanced-warp-delta-x",{delta=delta.copy(x=it);clearPreview()},Modifier.weight(1f))
                    AdvNumber(p,m,delta.y,-h.toDouble()..h.toDouble(),"ΔY","advanced-warp-delta-y",{delta=delta.copy(y=it);clearPreview()},Modifier.weight(1f))
                }
            }else if(points.isNotEmpty()){
                val index=selectedPoint.coerceIn(0,points.lastIndex);val point=points[index]
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvButton(p,m,"Prev","advanced-warp-prev",{selectedPoint=(index-1).coerceAtLeast(0)},Modifier.weight(1f),enabled=index>0,compact=true)
                    AdvText("Point ${index+1}/${points.size}",p,m,17)
                    AdvButton(p,m,"Next","advanced-warp-next",{selectedPoint=(index+1).coerceAtMost(points.lastIndex)},Modifier.weight(1f),enabled=index<points.lastIndex,compact=true)
                }
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvNumber(p,m,point.x,0.0..w.toDouble(),"X","advanced-warp-point-x",{points[index]=point.copy(x=it);clearPreview()},Modifier.weight(1f))
                    AdvNumber(p,m,point.y,0.0..h.toDouble(),"Y","advanced-warp-point-y",{points[index]=point.copy(y=it);clearPreview()},Modifier.weight(1f))
                }
            }
            AdvButton(p,m,if(busy)"Computing actual pixels…"else"Preview warp","advanced-warp-preview",{
                val objectId=selected.id;val before=s.document;val ps=points.toList();val c=center;val d=delta;val r=radius;val a=strength;val nx=columns;val ny=rows
                busy=true;message=null
                scope.launch{
                    try{
                        val pair=withContext(Dispatchers.Default){
                            val value=AdvancedRasterWarpMedia.prepare(before,objectId,mode,if(mode=="liquify")emptyList()else ps,nx,ny,c,d,r,a)
                            val bytes=Base64.getDecoder().decode(value.pngBase64)
                            value to (BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:error("Warp preview could not be decoded"))
                        }
                        require(s.document==before&&ps==points.toList()&&c==center&&d==delta&&r==radius&&a==strength&&nx==columns&&ny==rows){"Controls changed. Preview again."}
                        result=pair.first;preview=pair.second
                    }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){message=e.message?.take(160)?:"Could not prepare warp."}
                    catch(_:OutOfMemoryError){message="Not enough memory. Your original image is unchanged."}
                    finally{busy=false}
                }
            },Modifier.fillMaxWidth(),StudioGlyph.Eye,enabled=!busy)
            AdvButton(p,m,"Apply Warp","advanced-warp-apply",{
                val actual=result;if(actual!=null&&s.perform{s.engine.commitAdvancedRasterWarp(actual)})close()
            },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=result!=null&&!busy)
            message?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
        }
    }
}
