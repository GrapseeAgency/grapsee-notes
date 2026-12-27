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
import androidx.compose.ui.geometry.Size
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
import kotlin.math.abs
import kotlin.math.roundToInt

private data class ActualImageSource(val width:Int,val height:Int,val bitmap:Bitmap)
@Composable internal fun AdvancedImageOperationDialog(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,operation:String,close:()->Unit){
    val doc=s.document;val images=doc.activeLayer.objects.filter{it.kind=="image"&&it.imageBase64!=null&&it.shape!="region-cut"&&it.objectVisible!=false}
    var chosenId by remember{mutableStateOf(images.firstOrNull{it.id in s.engine.selection}?.id?:images.firstOrNull()?.id)}
    val chosen=images.find{it.id==chosenId}
    val source by produceState<Result<ActualImageSource>?>(null,chosen?.id,chosen?.imageBase64){
        value=if(chosen==null)null else withContext(Dispatchers.Default){
            try{
                val (w,h)=AdvancedImageMedia.dimensions(doc,chosen.id)
                val bytes=Base64.getDecoder().decode(chosen.imageBase64)
                val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:error("Could not decode source image.")
                Result.success(ActualImageSource(w,h,bitmap))
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){Result.failure(e)}catch(e:OutOfMemoryError){Result.failure(e)}
        }
    }
    val actual=source?.getOrNull()
    var crop by remember(actual){mutableStateOf(actual?.let{GeometryRect(it.width*.1,it.height*.1,it.width*.8,it.height*.8)}?:GeometryRect(0.0,0.0,1.0,1.0))}
    var center by remember(actual){mutableStateOf(actual?.let{GeometryPoint(it.width/2.0,it.height/2.0)}?:GeometryPoint(0.0,0.0))}
    var radius by remember(actual){mutableDoubleStateOf(actual?.let{minOf(it.width,it.height)*.25}?:24.0)}
    var strength by remember{mutableDoubleStateOf(.5)}
    var result by remember(actual){mutableStateOf<AdvancedImageOperationResult?>(null)}
    var preview by remember(actual){mutableStateOf<Bitmap?>(null)}
    var busy by remember{mutableStateOf(false)};var message by remember{mutableStateOf<String?>(null)}
    val scope=rememberCoroutineScope()
    fun invalidate(){result=null;preview=null}
    val title=when(operation){"restore"->"Learned Denoise Restore";"upscale"->"Upscale 2×";"remove"->"Repair selected area";else->geometryLabel(operation)}
    AdvDialog(p,m,title,"advanced-image-operation-$operation",{if(!busy)close()}){
        if(images.isEmpty()){
            AdvText("Choose or import an actual editable image on this layer first.",p,m,19,maxLines=3,muted=true)
            AdvButton(p,m,"Import image","advanced-image-operation-import",{close();s.onPageChange(AdvancedDrawingPage.ImportExport)},Modifier.fillMaxWidth(),StudioGlyph.Import)
        }else{
            if(images.size>1){AdvSectionTitle(p,m,"Source image")
                images.forEachIndexed{index,obj->AdvButton(p,m,obj.advancedAssetName?:"Image ${index+1}","advanced-image-operation-source-${obj.id}",{chosenId=obj.id;invalidate()},
                    Modifier.fillMaxWidth(),StudioGlyph.Select,chosen=obj.id==chosenId,enabled=!busy)}
            }
            if(actual==null)AdvText(source?.exceptionOrNull()?.message?.take(160)?:"Loading actual source pixels…",p,m,17,muted=true,maxLines=4)
            else{
                val w=actual.width;val h=actual.height;val cropMode=operation=="crop";val local=operation=="dodge"||operation=="burn"
                val selection=s.engine.rasterSelection
                if(operation=="remove"&&selection==null){
                    AdvText("Select the actual pixels to repair in Selection & Masking. The repair algorithm only uses that bounded selection.",p,m,17,maxLines=4,muted=true)
                    AdvButton(p,m,"Select actual pixels","advanced-image-operation-select",{close();s.onPageChange(AdvancedDrawingPage.Selection)},Modifier.fillMaxWidth(),StudioGlyph.Select)
                }
                Box(Modifier.fillMaxWidth().heightIn(max=m.height*.38f).aspectRatio((w.toFloat()/h).coerceIn(.36f,3.0f)).advPanel(p,m.radius)){
                    Image((preview?:actual.bitmap).asImageBitmap(),if(preview==null)"Actual source pixels"else"Computed real image operation preview",
                        Modifier.fillMaxSize().testTag("advanced-image-operation-preview"),contentScale=ContentScale.FillBounds)
                    if(preview==null&&(cropMode||local))Canvas(Modifier.fillMaxSize().testTag("advanced-image-operation-controls").pointerInput(chosenId,operation,w,h,busy){
                        if(busy)return@pointerInput
                        var first=Offset.Zero
                        detectDragGestures(onDragStart={at->first=at;invalidate();if(local)center=GeometryPoint((at.x/size.width*w).toDouble().coerceIn(0.0,w.toDouble()),(at.y/size.height*h).toDouble().coerceIn(0.0,h.toDouble()))}){change,_->
                            change.consume()
                            val x=(change.position.x/size.width*w).toDouble().coerceIn(0.0,w.toDouble());val y=(change.position.y/size.height*h).toDouble().coerceIn(0.0,h.toDouble())
                            if(cropMode){
                                val ax=(first.x/size.width*w).toDouble().coerceIn(0.0,w.toDouble());val ay=(first.y/size.height*h).toDouble().coerceIn(0.0,h.toDouble())
                                crop=GeometryRect(minOf(ax,x),minOf(ay,y),abs(x-ax).coerceAtLeast(1.0),abs(y-ay).coerceAtLeast(1.0))
                            }else center=GeometryPoint(x,y)
                        }
                    }){
                        if(cropMode)drawRect(p.gold,Offset((crop.x/w*size.width).toFloat(),(crop.y/h*size.height).toFloat()),
                            Size((crop.width/w*size.width).toFloat(),(crop.height/h*size.height).toFloat()),style=Stroke(1.7.dp.toPx()))
                        else drawCircle(p.gold,(radius/w*size.width).toFloat(),Offset((center.x/w*size.width).toFloat(),(center.y/h*size.height).toFloat()),style=Stroke(1.5.dp.toPx()))
                    }
                }
                if(cropMode){
                    AdvText("Drag a crop region or enter source-pixel dimensions.",p,m,17,maxLines=3)
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,crop.x,0.0..(w-1).toDouble(),"X","advanced-image-crop-x",{crop=crop.copy(x=it,width=crop.width.coerceAtMost(w-it));invalidate()},Modifier.weight(1f))
                        AdvNumber(p,m,crop.y,0.0..(h-1).toDouble(),"Y","advanced-image-crop-y",{crop=crop.copy(y=it,height=crop.height.coerceAtMost(h-it));invalidate()},Modifier.weight(1f))
                    }
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,crop.width,1.0..w.toDouble(),"Width","advanced-image-crop-width",{crop=crop.copy(width=it.coerceAtMost(w-crop.x));invalidate()},Modifier.weight(1f))
                        AdvNumber(p,m,crop.height,1.0..h.toDouble(),"Height","advanced-image-crop-height",{crop=crop.copy(height=it.coerceAtMost(h-crop.y));invalidate()},Modifier.weight(1f))
                    }
                }
                if(local){
                    AdvText("Drag the local brush centre; the actual radius and strength affect only those pixels.",p,m,17,maxLines=3)
                    AdvSlider(p,m,"Radius","advanced-image-operation-radius",radius,1.0..2048.0,{radius=it;invalidate()},format={"${it.roundToInt()} px"})
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,center.x,0.0..w.toDouble(),"Centre X","advanced-image-operation-x",{center=center.copy(x=it);invalidate()},Modifier.weight(1f))
                        AdvNumber(p,m,center.y,0.0..h.toDouble(),"Centre Y","advanced-image-operation-y",{center=center.copy(y=it);invalidate()},Modifier.weight(1f))
                    }
                }
                if(operation in setOf("restore","dodge","burn"))AdvSlider(p,m,"Strength","advanced-image-operation-strength",strength,0.0..1.0,{strength=it;invalidate()})
                if(operation=="upscale")AdvText("Actual image: $w × $h → ${w*2} × ${h*2} px. The original placement remains unchanged.",p,m,17,maxLines=3)
                val enabled=chosen!=null&&!busy&&(operation!="remove"||selection!=null)
                AdvButton(p,m,if(busy)"Computing actual pixels…"else"Preview","advanced-image-operation-compute",{
                    val snapshot=s.document;val target=chosen?.id?:return@AdvButton;val mask=s.engine.rasterSelection;val bounds=crop;val c=center;val r=radius;val a=strength
                    busy=true;message=null
                    scope.launch{
                        try{
                            val computed=withContext(Dispatchers.Default){
                                val output=AdvancedImageMedia.prepare(snapshot,target,operation,if(cropMode)bounds else null,mask,if(local)c else null,r,a)
                                val bytes=Base64.getDecoder().decode(output.pngBase64)
                                output to (BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:error("Could not decode operation preview."))
                            }
                            require(s.document==snapshot&&s.engine.rasterSelection===mask&&chosenId==target&&crop==bounds&&center==c&&radius==r&&strength==a){"The drawing or controls changed. Preview again."}
                            result=computed.first;preview=computed.second
                        }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){message=e.message?.take(170)?:"Image operation failed."}
                        catch(_:OutOfMemoryError){message="Not enough memory for this operation. Your original image is unchanged."}
                        finally{busy=false}
                    }
                },Modifier.fillMaxWidth(),StudioGlyph.Eye,enabled=enabled)
                AdvButton(p,m,"Apply image edit","advanced-image-operation-apply",{
                    val value=result;if(value!=null&&s.perform{s.engine.commitAdvancedImageOperation(value)})close()
                },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=result!=null&&!busy)
                message?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
            }
        }
    }
}
