package com.grapsee.notes
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import org.json.JSONObject
import kotlin.math.*

private data class Slot(val role:String,val align:String,val x:Float,val y:Float,val w:Float,val font:Float,val ink:Color)
private data class Graphic(val type:String,val x:Float,val y:Float,val w:Float,val h:Float,val ink:Color)
private data class FaceGeometry(val w:Float,val h:Float,val slots:List<Slot>,val graph:Graphic?)
private fun rgb(v:String)=Color(android.graphics.Color.parseColor(v))
private object DeskGeometry{
    @Volatile var all:Map<String,FaceGeometry>?=null
    fun get(c:Context,id:String):FaceGeometry=synchronized(this){
        if(all==null){val b=c.assets.open("desk-records/slots-v1.json").use{it.readBytes()}
            require(paperAssetSha256(b)=="21f3e36aaab74172cb77c7c38458f5d80b901ec79812954bc39fe112eb511cad")
            val entries=strictLocalJsonObject(b).getJSONArray("entries");require(entries.length()==40)
            all=buildMap{for(i in 0 until entries.length()){val row=entries.getJSONObject(i);val jr=row.getJSONObject("original")
               val fr=row.getJSONArray("frame");val w=fr.getDouble(0).toFloat();val h=fr.getDouble(1).toFloat()
               var graph:Graphic?=null;val ink=rgb(jr.getString("ink"))
               val slots=when{
                 jr.has("textSlots")->{val a=jr.getJSONArray("textSlots");List(a.length()){j->val v=a.getJSONObject(j);val pos=v.getJSONArray("anchor")
                    Slot(listOf("title","value","detail","action").getOrElse(j){"detail"},v.getString("align"),pos.getDouble(0).toFloat(),pos.getDouble(1).toFloat(),v.getDouble("maxWidth").toFloat(),v.getDouble("fontSize").toFloat(),rgb(v.getString("colour")))}}
                 jr.has("slots")->{val a=jr.getJSONArray("slots");jr.optJSONObject("graphic")?.let{g->
                       graph=Graphic(g.getString("type"),g.getDouble("x").toFloat(),g.getDouble("y").toFloat(),
                          (if(g.has("r"))g.getDouble("r")else g.getDouble("w")).toFloat(),
                          (if(g.has("r"))g.getDouble("r")else g.getDouble("h")).toFloat(),rgb(g.getString("colour")))}
                    List(a.length()){j->val v=a.getJSONObject(j);Slot(v.getString("role"),v.getString("align"),v.getDouble("x").toFloat(),
                         v.getDouble("y").toFloat(),v.getDouble("width").toFloat(),v.getDouble("size").toFloat(),ink)}}
                 else->{val ys=jr.getJSONArray("ys");val widths=jr.getJSONArray("width");val sizes=jr.getJSONArray("size")
                      List(ys.length()){j->Slot(listOf("value","title","detail")[j],"center",w/2,ys.getDouble(j).toFloat(),widths.getDouble(j).toFloat(),sizes.getDouble(j).toFloat(),ink)}}
               }
               put(row.getString("id"),FaceGeometry(w,h,slots,graph))
            }}
        };return requireNotNull(all?.get(id))
    }
}
private fun deskVerb(action:String)=when(action){
    "edit-book"->"Choose book";"reading-log"->"Reading log";"edit-event"->"Edit events";"edit-focus"->"Focus controls";"edit-stopwatch"->"Stopwatch controls"
    "edit-gratitude"->"Write gratitude";"edit-mood"->"Edit mood";"check-habit"->"Edit habit";"edit-water"->"Log water";"edit-rows"->"Row counter"
    "edit-writing-goal"->"Writing goal";"study-card"->"Study deck";"select-note"->"Choose note";"show-hashtag"->"Browse tags";"choose-idea"->"Choose idea"
    "classify-note"->"Classify notes";"new-note"->"Create note";"all-active-notes"->"Open notes";"task-list","edit-task"->"Manage tasks";else->"Open"
}
@Composable internal fun PaperDeskRecordFace(row:PaperStyleRow,art:Bitmap,p:GrapseePaperPalette,frame:PaperDeskFrame,enabled:Boolean,open:()->Unit){
    val c=LocalContext.current.applicationContext
    var failed by remember(row.id){mutableStateOf(false)}
    val g by produceState<FaceGeometry?>(null,row.id){try{value=withContext(Dispatchers.IO){DeskGeometry.get(c,row.id)}}catch(e:CancellationException){throw e}catch(_:Exception){failed=true}}
    val gr=g?:run{if(failed)Text("This widget’s artwork layout couldn’t be opened.");return}
    BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(gr.w/gr.h).clickable(enabled=enabled,onClick=open)){
        Image(remember(art){art.asImageBitmap()},row.title,Modifier.fillMaxSize(),contentScale=ContentScale.Fit,filterQuality=FilterQuality.High)
        gr.graph?.let{v->val values=frame.series
            if(values.isNotEmpty())Canvas(Modifier.fillMaxSize()){
               val sx=size.width/gr.w;val sy=size.height/gr.h;val x=v.x*sx;val y=v.y*sy;val w=v.w*sx;val h=v.h*sy
               when(v.type){
                 "arc"->{val fraction=values.first().coerceIn(0.0,1.0).toFloat()
                    if(fraction>0)drawArc(v.ink,-90f,fraction*360,false,Offset(x-w,y-h),Size(w*2,h*2),style=Stroke(max(1f,4f*sx)))}
                 "bar"->{val fraction=values.first().coerceIn(0.0,1.0).toFloat();if(fraction>0)drawRect(v.ink,Offset(x,y),Size(w*fraction,h))}
                 "bars"->{val peak=max(1.0,values.maxOrNull()?:1.0);val step=w/values.size;values.forEachIndexed{n,vv->
                      val hh=h*(vv/peak).coerceIn(0.0,1.0).toFloat();if(hh>0)drawRect(v.ink,Offset(x+step*n,y+h-hh),Size(step*.74f,hh))}}
                 "dots"->{val step=w/values.size;val radius=min(step*.34f,h/2);values.forEachIndexed{n,vv->
                      val center=Offset(x+step*(n+.5f),y+h/2);if(vv>0)drawCircle(v.ink,radius,center)else drawCircle(v.ink.copy(alpha=.5f),radius,center,style=Stroke(max(.9f,sx)))}}
               }
            }
        }
        for(s in gr.slots){
            val x=when(s.align){"center"->s.x-s.w/2;"right"->s.x-s.w;else->s.x}.coerceIn(0f,(gr.w-s.w).coerceAtLeast(0f))
            val font=maxWidth.value*s.font/gr.w;val height=font*1.46f
            val text=when(s.role){"title","heading"->frame.heading;"value","metric"->frame.metric;"detail"->frame.detail;"action"->deskVerb(frame.action);else->""}
            Box(Modifier.offset(maxWidth*(x/gr.w),maxHeight*(s.y/gr.h)-height.dp/2).width(maxWidth*(s.w/gr.w)).height(height.dp),contentAlignment=Alignment.Center){
                Text(text,Modifier.fillMaxWidth(),style=GrapseePaperTypography.style(font,s.role=="value"||s.role=="title"),
                    color=s.ink,textAlign=when(s.align){"center"->TextAlign.Center;"right"->TextAlign.Right;else->TextAlign.Left},
                    maxLines=1,softWrap=false,overflow=TextOverflow.Ellipsis)
            }
        }
    }
    // Screen reader / large type companion preserves the actual metric and full detail.
    PaperText(frame.heading,p,17f,true);PaperText(frame.metric+" · "+frame.detail,p,15f)
    PaperTextAction(p,deskVerb(frame.action),"desk-record-open",enabled,open)
}
