package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import kotlin.math.roundToInt

private enum class ExpandedGlyph { Search, Bell, Check, Scan, Draw, Book, Folder, FolderFilled, Person, Briefcase, Tag, Collection, Archive, Home, HomeFilled, More, Add, Arrow, Note, Dots, Diamond, Bloom, Back, Star, Pin, Clock, Share, Help, Filter, Sort, Monitor, Heart, ImageIcon, Location, Mountain, Cap, Phone }

@Composable
private fun ExpandedIcon(glyph: ExpandedGlyph, color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier) {
        scale(size.width/48f, size.height/48f, pivot = Offset.Zero) {
            val stroke = Stroke(3.4f, cap = StrokeCap.Round, join = StrokeJoin.Round)
            fun line(x: Float,y: Float,xx: Float,yy: Float) = drawLine(color,Offset(x,y),Offset(xx,yy),3.4f,StrokeCap.Round)
            fun polygon(vararg points: Pair<Float,Float>, close: Boolean = false) {
                val p = Path(); points.firstOrNull()?.let { p.moveTo(it.first,it.second) }
                points.drop(1).forEach { p.lineTo(it.first,it.second) }; if(close)p.close()
                drawPath(p,color,style=stroke)
            }
            fun square(x:Float,y:Float,w:Float,h:Float,r:Float=4f) =
                drawRoundRect(color, Offset(x,y), Size(w,h),CornerRadius(r),style=stroke)
            when(glyph) {
                ExpandedGlyph.Search -> { drawCircle(color,12.4f,Offset(20f,20f),style=Stroke(4.1f,cap=StrokeCap.Round));drawLine(color,Offset(29f,29f),Offset(42f,42f),4.1f,StrokeCap.Round) }
                ExpandedGlyph.Bell -> {
                    val p=Path().apply { moveTo(8f,34f); cubicTo(13f,27f,13f,23f,13f,17f); cubicTo(13f,3f,35f,3f,35f,17f); cubicTo(35f,25f,35f,28f,40f,34f);close() }
                    drawPath(p,color,style=Stroke(3.8f,cap=StrokeCap.Round,join=StrokeJoin.Round));drawArc(color,0f,180f,false,Offset(20f,33f),Size(8f,9f),style=Stroke(3.8f,cap=StrokeCap.Round))
                }
                ExpandedGlyph.Check -> {square(4f,4f,40f,40f,7f);polygon(13f to 23f,21f to 31f,35f to 15f)}
                ExpandedGlyph.Scan -> {polygon(4f to 15f,4f to 4f,15f to 4f);polygon(33f to 4f,44f to 4f,44f to 15f);polygon(4f to 33f,4f to 44f,15f to 44f);polygon(33f to 44f,44f to 44f,44f to 33f);line(12f,24f,36f,24f)}
                ExpandedGlyph.Draw -> { val p=Path().apply {moveTo(3f,24f);cubicTo(28f,1f,42f,0f,26f,24f);cubicTo(6f,53f,29f,47f,45f,26f)};drawPath(p,color,style=stroke)}
                ExpandedGlyph.Book -> {val p=Path().apply{moveTo(24f,13f);quadraticBezierTo(13f,2f,4f,7f);lineTo(4f,39f);quadraticBezierTo(15f,36f,24f,42f);quadraticBezierTo(34f,36f,44f,39f);lineTo(44f,7f);quadraticBezierTo(34f,2f,24f,13f);close()};drawPath(p,color,style=stroke);line(24f,13f,24f,41f)}
                ExpandedGlyph.Folder -> {val p=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(p,color,style=stroke)}
                ExpandedGlyph.FolderFilled -> {val path=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(path,color)}
                ExpandedGlyph.Person -> {drawCircle(color,9f,Offset(24f,12f),style=stroke);drawArc(color,180f,180f,false,Offset(7f,24f),Size(34f,33f),style=stroke)}
                ExpandedGlyph.Briefcase -> {square(4f,14f,40f,30f,5f);square(16f,5f,16f,9f,3f);line(4f,24f,44f,24f);square(20f,21f,8f,8f,2f)}
                ExpandedGlyph.Tag -> {polygon(4f to 29f,28f to 5f,43f to 5f,43f to 20f,19f to 44f,close=true);drawCircle(color,3f,Offset(34f,14f))}
                ExpandedGlyph.Collection -> {polygon(4f to 18f,24f to 6f,44f to 18f,24f to 31f,close=true);polygon(4f to 30f,24f to 43f,44f to 30f)}
                ExpandedGlyph.Archive -> {square(5f,5f,38f,10f,2f);square(9f,15f,30f,28f,3f);line(19f,24f,29f,24f)}
                ExpandedGlyph.Home -> {polygon(4f to 21f,24f to 4f,44f to 21f,44f to 43f,31f to 43f,31f to 29f,17f to 29f,17f to 43f,4f to 43f,close=true)}
                ExpandedGlyph.HomeFilled -> {
                    val p=Path().apply { moveTo(4f,20f);lineTo(24f,3f);lineTo(44f,20f);lineTo(44f,43f);lineTo(31f,43f);lineTo(31f,29f);lineTo(17f,29f);lineTo(17f,43f);lineTo(4f,43f);close() }
                    drawPath(p,color)
                }
                ExpandedGlyph.More -> for(y in listOf(5f,27f)) for(x in listOf(5f,27f)) square(x,y,16f,16f,4f)
                ExpandedGlyph.Add -> {drawLine(color,Offset(24f,4f),Offset(24f,44f),4.4f,StrokeCap.Round);drawLine(color,Offset(4f,24f),Offset(44f,24f),4.4f,StrokeCap.Round)}
                ExpandedGlyph.Arrow -> {line(4f,24f,43f,24f);polygon(31f to 12f,43f to 24f,31f to 36f)}
                ExpandedGlyph.Back -> {line(44f,24f,5f,24f);polygon(17f to 12f,5f to 24f,17f to 36f)}
                ExpandedGlyph.Note -> {polygon(11f to 4f,30f to 4f,39f to 13f,39f to 44f,11f to 44f,close=true);polygon(30f to 4f,30f to 13f,39f to 13f);line(17f,23f,33f,23f);line(17f,32f,33f,32f)}
                ExpandedGlyph.Dots -> listOf(9f,24f,39f).forEach { drawCircle(color,3.7f,Offset(it,24f)) }
                ExpandedGlyph.Diamond -> polygon(24f to 5f,43f to 24f,24f to 43f,5f to 24f,close=true)
                ExpandedGlyph.Star -> {val path=Path();for(i in 0..9){val a=-Math.PI/2+i*Math.PI/5;val r=if(i%2==0)21.0 else 9.0;val x=(24+r*kotlin.math.cos(a)).toFloat();val y=(24+r*kotlin.math.sin(a)).toFloat();if(i==0)path.moveTo(x,y)else path.lineTo(x,y)};path.close();drawPath(path,color,style=stroke)}
                ExpandedGlyph.Pin -> {polygon(19f to 5f,39f to 25f,31f to 29f,27f to 37f,10f to 20f,19f to 16f,19f to 5f);line(18f,30f,5f,43f)}
                ExpandedGlyph.Clock -> {drawCircle(color,19f,Offset(24f,24f),style=stroke);line(24f,11f,24f,24f);line(24f,24f,32f,30f)}
                ExpandedGlyph.Share -> {polygon(16f to 18f,8f to 18f,8f to 43f,40f to 43f,40f to 18f,32f to 18f);line(24f,29f,24f,4f);polygon(15f to 13f,24f to 4f,33f to 13f)}
                ExpandedGlyph.Help -> {drawCircle(color,20f,Offset(24f,24f),style=stroke);val path=Path().apply{moveTo(17f,17f);cubicTo(17f,7f,34f,8f,32f,18f);cubicTo(31f,23f,24f,23f,24f,29f)};drawPath(path,color,style=stroke);drawCircle(color,2f,Offset(24f,36f))}
                ExpandedGlyph.Filter -> {polygon(4f to 7f,44f to 7f,29f to 26f,29f to 39f,19f to 44f,19f to 26f,close=true)}
                ExpandedGlyph.Sort -> {line(12f,6f,12f,41f);polygon(4f to 15f,12f to 6f,20f to 15f);line(36f,6f,36f,41f);polygon(28f to 32f,36f to 41f,44f to 32f)}
                ExpandedGlyph.Monitor -> {square(4f,5f,40f,31f);line(24f,36f,24f,43f);line(13f,43f,35f,43f)}
                ExpandedGlyph.Heart -> {val p=Path().apply{moveTo(24f,42f);cubicTo(1f,28f,0f,9f,14f,7f);cubicTo(20f,7f,24f,14f,24f,14f);cubicTo(24f,14f,29f,7f,34f,7f);cubicTo(48f,9f,47f,28f,24f,42f);close()};drawPath(p,color,style=stroke)}
                ExpandedGlyph.ImageIcon -> {square(4f,5f,40f,38f);drawCircle(color,4f,Offset(33f,15f),style=stroke);polygon(7f to 36f,18f to 22f,26f to 32f,33f to 24f,42f to 36f)}
                ExpandedGlyph.Location -> {val p=Path().apply{moveTo(24f,44f);cubicTo(10f,27f,6f,20f,12f,10f);cubicTo(19f,-1f,36f,3f,39f,14f);cubicTo(42f,25f,30f,37f,24f,44f);close()};drawPath(p,color,style=stroke);drawCircle(color,6f,Offset(24f,16f),style=stroke)}
                ExpandedGlyph.Mountain -> {polygon(3f to 39f,16f to 8f,27f to 31f,35f to 17f,45f to 39f,close=true);polygon(11f to 21f,16f to 8f,22f to 21f)}
                ExpandedGlyph.Cap -> {polygon(3f to 15f,24f to 5f,45f to 15f,24f to 27f,close=true);polygon(10f to 22f,10f to 34f,24f to 41f,38f to 34f,38f to 22f);line(45f,15f,45f,36f)}
                ExpandedGlyph.Phone -> {square(11f,3f,26f,42f,5f);line(20f,38f,28f,38f)}
                ExpandedGlyph.Bloom -> for((x,y) in listOf(24f to 9f,9f to 24f,39f to 24f,24f to 39f)) {
                    val petal=Path().apply {
                        moveTo(x,y-8f);quadraticBezierTo(x+9f,y-2f,x+7f,y+4f)
                        quadraticBezierTo(x+1f,y+10f,x-5f,y+5f);quadraticBezierTo(x-10f,y,x,y-8f);close()
                    }
                    drawPath(petal,Brush.linearGradient(listOf(Color(0xffffd47a),color),start=Offset(x-8,y-8),end=Offset(x+8,y+8)))
                }
            }
        }
    }
}

private class ExpandedStyle(val width: Dp,val dark:Boolean) {
    fun d(n:Int)=width*(n/934f)
    fun t(n:Int)=(width.value*n/934f).sp
    val ink=if(dark)Color(0xfff8e8d0)else Color(0xff3c3f26)
    val muted=if(dark)Color(0xffd1c5b9)else Color(0xff68614f)
    val gold=if(dark)Color(0xffffd28d)else Color(0xff9b7844)
    val edge=if(dark)Color(0xff8c795d)else Color(0xffcfb88a)
    val bg=if(dark)Color(0xff101b28)else Color(0xfffaf1e5)
    val panel=if(dark)Color(0xe61a2732)else Color(0xeafdf5ea)
    val selected=if(dark)Color(0xff443a29)else Color(0xff6e7337)
    val selectedText=Color(0xffffeed0)
}
@Composable
private fun ExpText(s:ExpandedStyle, text:String, size:Int=27, serif:Boolean=false, color:Color=s.ink, bold:Boolean=false, max:Int=Int.MAX_VALUE, modifier:Modifier=Modifier) {
    Text(text,modifier,color=color,fontSize=s.t(size),fontFamily=if(serif)FontFamily.Serif else FontFamily.SansSerif,
        fontWeight=if(bold)FontWeight.Medium else FontWeight.Normal,lineHeight=s.t((size*1.25f).toInt()),maxLines=max,overflow=TextOverflow.Ellipsis)
}
private fun Modifier.expPlate(s:ExpandedStyle,selected:Boolean=false,r:Int=24):Modifier {
    val shape=RoundedCornerShape(s.d(r))
    return clip(shape).background(if(selected)s.selected else s.panel).border(s.d(if(selected)3 else 1),s.edge,shape)
}
private enum class ExpFinish(val x:Int,val y:Int,val w:Int,val h:Int) { Rail(0,0,820,138), RailSelected(0,142,196,112), Selected(200,142,216,76), Chip(420,142,190,74), Floating(614,142,132,132) }
@Composable
private fun Modifier.expChrome(s:ExpandedStyle,kind:ExpFinish):Modifier {
    val atlas=ImageBitmap.imageResource(if(s.dark)R.drawable.dark_folder_finishes else R.drawable.light_folder_finishes)
    return drawBehind {
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val active=kind!=ExpFinish.Chip
            if(active||!s.dark){val q=s.d(1).toPx();for(i in 7 downTo 1){
                val spread=q*i;drawRoundRect((if(s.dark&&active)Color(0xffffbb59)else Color(0xff4b350f)).copy(alpha=.014f),topLeft=Offset(-spread,q*3-spread),size=Size(size.width+2*spread,size.height+2*spread),cornerRadius=CornerRadius(size.height/2+spread))
            }}
            // Keep the reference material's round ends round even on the
            // wide Search/Save capsules. Stretch only their blank center band.
            val sourceEnd=minOf(kind.w/2,kind.h/2)
            val destinationEnd=minOf(w/2,h/2)
            if(kind.w<=kind.h || w<=h || sourceEnd==0 || destinationEnd==0){
                drawImage(atlas,srcOffset=IntOffset(kind.x,kind.y),srcSize=IntSize(kind.w,kind.h),dstSize=IntSize(w,h),filterQuality=FilterQuality.High)
            } else {
                val src=intArrayOf(0,sourceEnd,kind.w-sourceEnd,kind.w)
                val dst=intArrayOf(0,destinationEnd,w-destinationEnd,w)
                for(i in 0..2)if(src[i+1]>src[i]&&dst[i+1]>dst[i]){
                    drawImage(atlas,srcOffset=IntOffset(kind.x+src[i],kind.y),srcSize=IntSize(src[i+1]-src[i],kind.h),dstOffset=IntOffset(dst[i],0),dstSize=IntSize(dst[i+1]-dst[i],h),filterQuality=FilterQuality.High)
                }
            }
        }
    }
}
@Composable
private fun ExpArt(s:ExpandedStyle,kind:String,modifier:Modifier,scale:ContentScale=ContentScale.FillBounds) {
    val context=androidx.compose.ui.platform.LocalContext.current
    val prefix=if(s.dark)"dark_" else "light_"
    val resource=remember(kind,s.dark) { context.resources.getIdentifier(prefix+kind,"drawable",context.packageName) }
    if(resource!=0)Image(painterResource(resource),null,modifier,contentScale=scale)
}
@Composable
private fun ExpScene(s:ExpandedStyle,kind:String,modifier:Modifier) {
    val context=androidx.compose.ui.platform.LocalContext.current
    val prefix=if(s.dark)"dark_" else "light_"
    val resource=remember(kind,s.dark) { context.resources.getIdentifier(prefix+"expanded_"+(if(kind=="more")"favorites" else kind)+"_scene","drawable",context.packageName).takeIf{it!=0} ?: context.resources.getIdentifier(prefix+"folders_scene","drawable",context.packageName) }
    val bitmap=ImageBitmap.imageResource(resource)
    Canvas(modifier){
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val src=intArrayOf(0,(bitmap.height*330f/1684).roundToInt(),(bitmap.height*1180f/1684).roundToInt(),(bitmap.height*1480f/1684).roundToInt(),bitmap.height)
            val dst=folderSceneBands(w,h)
            for(i in 0..3)if(dst[i+1]>dst[i] && src[i+1]>src[i])drawImage(bitmap,srcOffset=IntOffset(0,src[i]),srcSize=IntSize(bitmap.width,src[i+1]-src[i]),dstOffset=IntOffset(0,dst[i]),dstSize=IntSize(w,dst[i+1]-dst[i]),filterQuality=FilterQuality.High)
        }
    }
}
@Composable
private fun ExpButton(s:ExpandedStyle,label:String,icon:ExpandedGlyph?=null,selected:Boolean=false,modifier:Modifier=Modifier,enabled:Boolean=true,action:()->Unit) {
    Row(modifier.heightIn(min=s.d(65)).expChrome(s,if(selected)ExpFinish.Selected else ExpFinish.Chip).clickable(enabled=enabled,role=Role.Button,onClick=action).semantics{if(!enabled)disabled()}.padding(horizontal=s.d(13),vertical=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(7),Alignment.CenterHorizontally)){
        val color=if(selected)s.selectedText else s.ink
        if(icon!=null)ExpandedIcon(icon,color,Modifier.size(s.d(30)))
        ExpText(s,label,23,color=color,max=1)
    }
}
@Composable
private fun ExpCircle(s:ExpandedStyle,label:String,icon:ExpandedGlyph,tag:String="",enabled:Boolean=true,active:Boolean=false,action:()->Unit){
    Box(Modifier.size(s.d(62)).expPlate(s,false,48).clickable(enabled=enabled,role=Role.Button,onClick=action).semantics{contentDescription=label;if(active)selected=true}.then(if(tag.isBlank())Modifier else Modifier.testTag(tag)),contentAlignment=Alignment.Center){
        ExpandedIcon(icon,if(active)s.gold else s.ink,Modifier.size(s.d(31)))
    }
}
@Composable
private fun ExpNotification(s:ExpandedStyle){
    var explanation by remember{mutableStateOf(false)}
    ExpCircle(s,"Notifications",ExpandedGlyph.Bell,"expanded-notifications"){explanation=true}
    if(explanation)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={explanation=false},title={Text("Notifications")},text={Text("Notes notifications are not available in this version. No reminders have been scheduled.")},confirmButton={TextButton(onClick={explanation=false}){Text("OK")}})
}
@Composable
private fun ExpHeader(s:ExpandedStyle,title:String,subtitle:String,onBack:()->Unit,titleSize:Int=58,titleWidth:Int=810,titleIndent:Int=0,titleIcon:ExpandedGlyph?=null,trailingSpace:Int=14,actions:@Composable RowScope.()->Unit={}){
    Column(Modifier.fillMaxWidth()){
        Row(Modifier.fillMaxWidth().height(s.d(68)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
            ExpCircle(s,"Back",ExpandedGlyph.Back,"expanded-back",action=onBack)
            ExpArt(s,"leaf",Modifier.size(s.d(57)),ContentScale.Fit)
            ExpText(s,"Grapsee Notes",28,true,modifier=Modifier.weight(1f).testTag("expanded-brand"))
            actions()
        }
        Spacer(Modifier.height(s.d(10)))
        Column(Modifier.padding(start=s.d(titleIndent)).widthIn(max=s.d(titleWidth))){
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
                if(titleIcon!=null)ExpandedIcon(titleIcon,s.gold,Modifier.size(s.d(53)))
                ExpText(s,title,titleSize,true,bold=true,max=2,modifier=Modifier.weight(1f,fill=false).testTag("expanded-heading"))
            }
            if(subtitle.isNotBlank())ExpText(s,subtitle,23,color=s.muted,max=2)
            Spacer(Modifier.height(s.d(15)))
            Box(Modifier.width(s.d(85)).height(s.d(3)).background(s.gold,RoundedCornerShape(s.d(2))))
            Spacer(Modifier.height(s.d(trailingSpace)))
        }
    }
}
@Composable
private fun ExpRail(s:ExpandedStyle,selected:String,onRoot:(String)->Unit,modifier:Modifier=Modifier){
    Row(modifier.fillMaxWidth().height(s.d(137)).testTag("expanded-rail").expChrome(s,ExpFinish.Rail).padding(horizontal=s.d(20),vertical=s.d(12)),horizontalArrangement=Arrangement.SpaceEvenly,verticalAlignment=Alignment.CenterVertically){
        listOf("Notes" to ExpandedGlyph.Home,"Folders" to ExpandedGlyph.Folder,"Tags" to ExpandedGlyph.Tag,"More" to ExpandedGlyph.More).forEach{(label,icon)->
            val current=label.lowercase()==selected
            Column(Modifier.weight(1f).height(s.d(110)).then(if(current)Modifier.expChrome(s,ExpFinish.RailSelected) else Modifier).clickable(role=Role.Tab){onRoot(label.lowercase())}.semantics{contentDescription=label;this.selected=current}.testTag("tab-"+label.lowercase()),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                ExpandedIcon(if(current&&label=="Notes")ExpandedGlyph.HomeFilled else icon,if(current)Color(0xffffdf9d) else s.ink,Modifier.size(s.d(43)))
                ExpText(s,label,23,serif=s.dark,color=if(current)s.selectedText else s.ink)
            }
        }
    }
}
@Composable
private fun ExpSection(s:ExpandedStyle,title:String,icon:ExpandedGlyph,action:String?=null,actionTag:String="",onClick:()->Unit={}){
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(9)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(32)));ExpText(s,title,30,true,bold=true,modifier=Modifier.weight(1f))
        if(action!=null)ExpText(s,action,23,color=s.ink,modifier=Modifier.then(if(actionTag.isBlank())Modifier else Modifier.testTag(actionTag)).clickable(onClick=onClick).padding(s.d(6)))
    }
}
@Composable
private fun ExpField(s:ExpandedStyle,value:String,onValue:(String)->Unit,hint:String,modifier:Modifier=Modifier,single:Boolean=true,counter:String?=null) {
    val shape=RoundedCornerShape(s.d(14))
    val focus=androidx.compose.ui.platform.LocalFocusManager.current
    val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    Box(Modifier.fillMaxWidth().heightIn(min=s.d(if(single)68 else 100)).clip(shape).background(s.panel).border(s.d(1),s.edge,shape).padding(horizontal=s.d(21),vertical=s.d(8)),contentAlignment=if(single)Alignment.CenterStart else Alignment.TopStart){
        BasicTextField(value,onValue,modifier=modifier.fillMaxWidth().heightIn(min=s.d(if(single)48 else 72)),singleLine=single,textStyle=TextStyle(fontSize=s.t(25),color=s.ink,lineHeight=s.t(31)),cursorBrush=SolidColor(s.gold),keyboardOptions=KeyboardOptions(imeAction=if(single)ImeAction.Done else ImeAction.Default),keyboardActions=KeyboardActions(onDone={focus.clearFocus();keyboard?.hide()}),decorationBox={inner->
            Box(Modifier.fillMaxWidth(),contentAlignment=Alignment.CenterStart){if(value.isEmpty())ExpText(s,hint,23,color=s.muted);inner()}
        })
        if(counter!=null)ExpText(s,counter,18,color=s.muted,modifier=Modifier.align(Alignment.BottomEnd))
    }
}
private val expColors=listOf(Color(0xff777844),Color(0xff9eaa91),Color(0xff8ca5ac),Color(0xffc28e72),Color(0xffd4aa6a),Color(0xffa49aaf),Color(0xffd7a59b))
private val expIcons=listOf(ExpandedGlyph.Folder,ExpandedGlyph.Book,ExpandedGlyph.Draw,ExpandedGlyph.Monitor,ExpandedGlyph.Collection,ExpandedGlyph.Bloom,ExpandedGlyph.Location,ExpandedGlyph.Star,ExpandedGlyph.Mountain,ExpandedGlyph.ImageIcon,ExpandedGlyph.Cap,ExpandedGlyph.Briefcase,ExpandedGlyph.Heart,ExpandedGlyph.Dots)
@Composable
internal fun ExpandedFolderChoiceIcon(index:Int,color:Color,modifier:Modifier=Modifier){
    ExpandedIcon(expIcons[index.coerceIn(expIcons.indices)],color,modifier)
}
@Composable
private fun ExpCreate(s:ExpandedStyle,m:NotesModel,onBack:()->Unit,modifier:Modifier=Modifier){
    var name by rememberSaveable{mutableStateOf("")};var color by rememberSaveable{mutableIntStateOf(0)};var icon by rememberSaveable{mutableIntStateOf(0)};var description by rememberSaveable{mutableStateOf("")};var cover by rememberSaveable{mutableIntStateOf(0)};var pending by rememberSaveable{mutableStateOf<String?>(null)}
    LaunchedEffect(m.busy,m.folders,pending){ if(!m.busy && pending!=null){if(m.folders.any{it.name.equals(pending,true)})onBack();pending=null} }
    var help by remember{mutableStateOf(false)}
    val valid=name.trim().isNotEmpty()&&m.snapshot().folders.none{it.name.equals(name.trim(),true)}
    val focus=androidx.compose.ui.platform.LocalFocusManager.current
    val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    val clearIme={focus.clearFocus();keyboard?.hide();Unit}
    val imeOpen=WindowInsets.ime.getBottom(LocalDensity.current)>0
    val footerBottom=if(imeOpen)s.d(12)else maxOf(s.d(76),WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()+s.d(12))
    Box(modifier.testTag("expanded-create-folder")){
    Column(Modifier.fillMaxSize().padding(bottom=footerBottom+s.d(118)).verticalScroll(rememberScrollState()).padding(horizontal=s.d(60))) {
    ExpHeader(s,"Create Folder","Set up a new folder to organise your notes.",onBack,titleSize=65,titleWidth=683,titleIndent=84,trailingSpace=0){ExpCircle(s,"Help",ExpandedGlyph.Help){help=true}}
    if(help)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={help=false},title={Text("Create Folder")},text={Text("Choose a unique name, colour, icon and optional cover, then save. Notes can be assigned to the folder from their editor.")},confirmButton={TextButton(onClick={help=false}){Text("Done")}})
    Box(Modifier.fillMaxWidth().height(s.d(220)).testTag("create-folder-hero"),contentAlignment=Alignment.Center){
        if(color==0&&icon==0&&cover==0)ExpArt(s,"expand_create_hero",Modifier.size(s.d(378),s.d(226)),ContentScale.Fit)
        else Box(Modifier.size(s.d(240),s.d(190)),contentAlignment=Alignment.Center){
            Canvas(Modifier.fillMaxSize()){
                val w=size.width;val h=size.height;val tint=expColors[color]
                val outline=Path().apply{moveTo(w*.06f,h*.16f);quadraticBezierTo(w*.06f,h*.06f,w*.14f,h*.06f);lineTo(w*.38f,h*.06f);lineTo(w*.48f,h*.24f);lineTo(w*.91f,h*.24f);quadraticBezierTo(w*.97f,h*.24f,w*.97f,h*.34f);lineTo(w*.97f,h*.89f);quadraticBezierTo(w*.97f,h*.97f,w*.89f,h*.97f);lineTo(w*.13f,h*.97f);quadraticBezierTo(w*.06f,h*.97f,w*.06f,h*.89f);close()}
                drawPath(outline,Brush.verticalGradient(listOf(tint.copy(alpha=.75f),tint)));drawPath(outline,s.gold,style=Stroke(s.d(3).toPx()))
            }
            if(cover>=0)ExpArt(s,"expand_cover_"+cover,Modifier.align(Alignment.BottomCenter).padding(bottom=s.d(15)).size(s.d(205),s.d(105)).clip(RoundedCornerShape(s.d(13))),ContentScale.Crop)
            Box(Modifier.align(if(cover>=0)Alignment.BottomEnd else Alignment.Center).padding(s.d(20)).size(s.d(65)).clip(CircleShape).background(expColors[color]),contentAlignment=Alignment.Center){ExpandedIcon(expIcons[icon],s.selectedText,Modifier.size(s.d(45)))}
        }
    }
    Column(Modifier.padding(horizontal=s.d(20))) {
    Spacer(Modifier.height(s.d(12)))
    ExpSection(s,"Folder Name *",ExpandedGlyph.Folder)
    Box(Modifier.padding(start=s.d(55))){ExpField(s,name,{name=it.take(120)},"e.g. Reading, Projects, Ideas...",Modifier.testTag("create-folder-name"))}
    Spacer(Modifier.height(s.d(24)))
    ExpSection(s,"Folder Colour",ExpandedGlyph.Bloom)
    Row(Modifier.fillMaxWidth().padding(start=s.d(55)),horizontalArrangement=Arrangement.SpaceBetween){
        expColors.forEachIndexed{i,c->Box(Modifier.size(s.d(72)).testTag("folder-color-"+i).clip(RoundedCornerShape(s.d(16))).background(c).then(if(i==color)Modifier.border(s.d(4),s.gold,RoundedCornerShape(s.d(16)))else Modifier).clickable{color=i;clearIme()}.semantics{contentDescription="Folder colour "+i;selected=i==color},contentAlignment=Alignment.Center){
            if(i==color)ExpandedIcon(ExpandedGlyph.Check,Color.White,Modifier.size(s.d(35)))
        }}
    }
    Spacer(Modifier.height(s.d(23)))
    ExpSection(s,"Folder Icon",ExpandedGlyph.Collection)
    expIcons.chunked(7).forEachIndexed{r,items->
        Row(Modifier.fillMaxWidth().padding(start=s.d(55),bottom=s.d(8)),horizontalArrangement=Arrangement.SpaceBetween){
            items.forEachIndexed{c,g->val index=r*7+c;Box(Modifier.size(s.d(86),s.d(78)).testTag("folder-icon-"+index).expPlate(s,index==icon,20).clickable{icon=index;clearIme()}.semantics{contentDescription="Folder icon "+g.name;selected=index==icon},contentAlignment=Alignment.Center){ExpandedIcon(g,if(icon==index)s.selectedText else s.ink,Modifier.size(s.d(37)))}}
        }
    }
    Spacer(Modifier.height(s.d(22)))
    ExpSection(s,"Description (Optional)",ExpandedGlyph.Note)
    Box(Modifier.padding(start=s.d(55))){ExpField(s,description,{description=it.take(160)},"Add a short description for this folder...",Modifier.testTag("create-folder-description"),single=false,counter="${description.length} / 160")}
    Spacer(Modifier.height(s.d(24)))
    ExpSection(s,"Cover Artwork (Optional)",ExpandedGlyph.Scan)
    Row(Modifier.fillMaxWidth().padding(start=s.d(44)).testTag("create-folder-cover"),horizontalArrangement=Arrangement.spacedBy(s.d(11))){
        Box(Modifier.weight(1f).height(s.d(126)).testTag("folder-cover--1").expPlate(s,cover<0,16).clickable{cover=-1;clearIme()},contentAlignment=Alignment.Center){ExpText(s,"None",24,color=if(cover<0)s.selectedText else s.ink)}
        (0..3).forEach{i->Box(Modifier.weight(1f).height(s.d(126)).testTag("folder-cover-"+i).expPlate(s,cover==i,16).clickable{cover=i;clearIme()}.semantics{contentDescription="Cover artwork "+(i+1);selected=cover==i}){
            ExpArt(s,"expand_cover_"+i,Modifier.fillMaxSize(),ContentScale.Crop)
            if(cover==i)ExpandedIcon(ExpandedGlyph.Check,s.gold,Modifier.align(Alignment.TopEnd).size(s.d(34)))
        }}
    }
    if(name.isNotBlank()&&!valid&&pending==null)ExpText(s,"Choose a unique folder name.",23,color=s.muted)
    m.error?.let{ExpText(s,it,24,color=s.gold)}
    Spacer(Modifier.height(s.d(10)))
    }
    }
    Row(Modifier.align(Alignment.BottomCenter).padding(start=s.d(90),end=s.d(90),bottom=footerBottom).fillMaxWidth().height(s.d(104)).testTag("save-folder").expChrome(s,ExpFinish.Selected).clickable(enabled=valid&&!m.busy){clearIme();pending=name.trim();m.createFolder(name.trim(),color,icon,description.trim(),cover)}.padding(horizontal=s.d(35)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween){ ExpandedIcon(ExpandedGlyph.Bloom,s.gold,Modifier.size(s.d(44)));Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){ExpandedIcon(ExpandedGlyph.Folder,s.selectedText,Modifier.size(s.d(45)));ExpText(s,"Save Folder",34,true,color=s.selectedText)};ExpandedIcon(ExpandedGlyph.Bloom,s.gold,Modifier.size(s.d(44))) }
    }
}
private fun Modifier.alignForCounter()=this.fillMaxWidth().padding(top=2.dp)
private fun expTime(stamp:Long)=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(Date(stamp))
@Composable
private fun ExpNoteRow(s:ExpandedStyle,n:Note,snap:NotebookSnapshot,m:NotesModel,onOpen:()->Unit,index:Int){
    var menu by remember{mutableStateOf(false)}
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)).expPlate(s,false,23).clickable(role=Role.Button,onClick=onOpen).semantics{contentDescription="Note "+n.displayTitle}.padding(s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
        ExpArt(s,"expand_thumb_"+(index%8),Modifier.size(s.d(177),s.d(112)).clip(RoundedCornerShape(s.d(16))),ContentScale.Crop)
        Column(Modifier.weight(1f)){
            ExpText(s,n.displayTitle,27,true,bold=true,max=1)
            val excerpt=n.body.lineSequence().filterNot{it.isBlank()||it.trimStart().startsWith("#")}.joinToString(" "){it.trim().removePrefix("- ").removePrefix("* ")}
            ExpText(s,excerpt,21,color=s.muted,max=2)
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(8))){
                ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(23)));ExpText(s,expTime(n.updated),18,color=s.muted,max=1)
            }
            val tags=snap.tags.filter{it.id in n.tags}
            if(tags.isNotEmpty())Row(horizontalArrangement=Arrangement.spacedBy(s.d(6))){tags.take(2).forEach{tag->ExpText(s,tag.name,18,color=s.ink,max=1,modifier=Modifier.weight(1f,fill=false).clip(RoundedCornerShape(s.d(12))).background(s.gold.copy(alpha=.13f)).padding(horizontal=s.d(8),vertical=s.d(2)))}}
        }
        Column(horizontalAlignment=Alignment.CenterHorizontally){
            ExpandedIcon(if(n.pinned)ExpandedGlyph.Pin else ExpandedGlyph.Star,if(n.pinned||n.favorite)s.gold else s.muted,Modifier.size(s.d(34)).clickable{if(!m.busy){if(n.pinned)m.setNoteMetadata(n.id,pinned=false)else m.setNoteMetadata(n.id,favorite=!n.favorite)}}.semantics{contentDescription=if(n.pinned)"Unpin" else if(n.favorite)"Remove favorite" else "Add favorite"})
            Box{
                ExpandedIcon(ExpandedGlyph.Dots,s.ink,Modifier.size(s.d(36)).clickable{menu=true}.semantics{contentDescription="Note options"})
                DropdownMenu(menu,{menu=false}){
                    DropdownMenuItem(enabled=!m.busy,text={Text(if(n.pinned)"Unpin" else "Pin")},onClick={m.setNoteMetadata(n.id,pinned=!n.pinned);menu=false})
                    DropdownMenuItem(enabled=!m.busy,text={Text(if(n.favorite)"Remove favorite" else "Favorite")},onClick={m.setNoteMetadata(n.id,favorite=!n.favorite);menu=false})
                    DropdownMenuItem(enabled=!m.busy,text={Text(if(n.archived)"Restore from archive" else "Archive")},onClick={m.setNoteMetadata(n.id,archived=!n.archived);menu=false})
                    DropdownMenuItem(text={Text("Edit note")},onClick={menu=false;m.open(n)})
                }
            }
        }
    }
}
@Composable
private fun ExpSearch(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit){
    val query=m.query;var filter by rememberSaveable{mutableIntStateOf(0)};var searchOptions by remember{mutableStateOf(false)};var titleSort by rememberSaveable{mutableStateOf(false)}
    ExpHeader(s,"Search","Find notes, folders, tags and more.",onBack,titleSize=65,titleWidth=510,titleIndent=30){ExpCircle(s,"Filter results",ExpandedGlyph.Filter){searchOptions=true}}
    Spacer(Modifier.height(s.d(35)))
    val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    Row(Modifier.fillMaxWidth().height(s.d(96)).testTag("search-pill").expChrome(s,ExpFinish.Chip).padding(horizontal=s.d(35)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
        ExpandedIcon(ExpandedGlyph.Search,s.ink,Modifier.size(s.d(43)))
        BasicTextField(query,{m.query=it},Modifier.weight(1f).testTag("search-input"),singleLine=true,textStyle=TextStyle(fontSize=s.t(28),color=s.ink),cursorBrush=SolidColor(s.gold),keyboardOptions=KeyboardOptions(imeAction=ImeAction.Search),keyboardActions=KeyboardActions(onSearch={if(query.isNotBlank())m.recordSearch(query.trim());keyboard?.hide()}),decorationBox={inner->Box{if(query.isEmpty())ExpText(s,"Search your notes...",27,color=s.muted);inner()}})
        Box(Modifier.size(s.d(58)).testTag("search-submit").clickable(role=Role.Button){if(query.isNotBlank())m.recordSearch(query.trim());keyboard?.hide()}.semantics{contentDescription="Search"},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.Scan,s.ink,Modifier.size(s.d(45)))}
    }
    Spacer(Modifier.height(s.d(30)))
    Row(Modifier.fillMaxWidth().testTag("search-pills"),horizontalArrangement=Arrangement.spacedBy(s.d(8))){
        val labels=listOf("All","Notes","Folders","Tags","Collections")
        val glyphs=listOf(null,ExpandedGlyph.Note,ExpandedGlyph.Folder,ExpandedGlyph.Tag,ExpandedGlyph.Collection)
        val weights=listOf(.68f,.96f,1.12f,.90f,1.40f)
        labels.forEachIndexed{i,label->
            Row(Modifier.weight(weights[i]).height(s.d(70)).testTag("search-filter-"+label.lowercase()).expChrome(s,if(i==filter)ExpFinish.Selected else ExpFinish.Chip).clickable(role=Role.Button){filter=i}.semantics{selected=i==filter}.padding(horizontal=s.d(5)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(6),Alignment.CenterHorizontally)){
                glyphs[i]?.let{ExpandedIcon(it,if(i==filter)s.selectedText else s.ink,Modifier.size(s.d(29)))}
                ExpText(s,label,22,color=if(i==filter)s.selectedText else s.ink,max=1)
            }
        }
    }
    Spacer(Modifier.height(s.d(17)))
    ExpSection(s,"Recent Searches",ExpandedGlyph.Search,"Clear","search-clear-history"){m.clearSearches()}
    if(snap.recentSearches.isEmpty())ExpText(s,"No recent searches",24,color=s.muted)else
        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(s.d(10))){
            snap.recentSearches.take(8).forEach{term->ExpButton(s,term,ExpandedGlyph.Search){m.query=term;m.recordSearch(term)}}
        }
    val result=searchNotebook(snap,query)
    val notes=if(filter==0||filter==1)result.notes.let{if(titleSort)it.sortedBy{n->n.displayTitle.lowercase()}else it} else emptyList()
    val folders=if(filter==0||filter==2)result.folders else emptyList()
    val tags=if(filter==0||filter==3)result.tags else emptyList()
    val collections=if(filter==0||filter==4)result.collections else emptyList()
    ExpSection(s,"Results (${notes.size+folders.size+tags.size+collections.size})",ExpandedGlyph.Note)
    notes.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{if(query.isNotBlank())m.recordSearch(query.trim());onNavigate(ExpandedDestination.Detail(n.id))},i)}
    folders.forEach{f->ExpSimpleRow(s,f.name,"${snap.notes.count{it.folderId==f.id&&!it.archived}} notes",ExpandedGlyph.Folder,tag="search-folder-"+f.id){onRoot("folder:"+f.id)}}
    tags.forEach{t->ExpSimpleRow(s,t.name,"${snap.notes.count{t.id in it.tags&&!it.archived}} notes",ExpandedGlyph.Tag){onNavigate(ExpandedDestination.Collection("tag:"+t.id))}}
    collections.forEach{c->ExpSimpleRow(s,c.name,c.description,ExpandedGlyph.Collection){onNavigate(ExpandedDestination.Collection(c.id))}}
    if(notes.isEmpty()&&folders.isEmpty()&&tags.isEmpty()&&collections.isEmpty())ExpText(s,"No matching results.",26,color=s.muted)
    if(searchOptions)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={searchOptions=false},title={Text("Search options")},text={Column{listOf("All","Notes","Folders","Tags","Collections").forEachIndexed{i,label->Row(Modifier.fillMaxWidth().clickable{filter=i},verticalAlignment=Alignment.CenterVertically){RadioButton(filter==i,{filter=i});Text(label)}};Row(Modifier.fillMaxWidth().clickable{titleSort=!titleSort},verticalAlignment=Alignment.CenterVertically){Checkbox(titleSort,{titleSort=it});Text("Sort notes by title")}}},confirmButton={TextButton(onClick={searchOptions=false}){Text("Done")}})
}
@Composable
private fun ExpSimpleRow(s:ExpandedStyle,title:String,subtitle:String,icon:ExpandedGlyph,thumb:Int=0,tag:String="",enabled:Boolean=true,onClick:()->Unit){
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(12)).expPlate(s,false,24).then(if(tag.isBlank())Modifier else Modifier.testTag(tag)).clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(s.d(14)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
        if(thumb>0)ExpArt(s,"expand_thumb_"+(thumb-1),Modifier.size(s.d(179),s.d(106)).clip(RoundedCornerShape(s.d(12))),ContentScale.Crop)
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(38)))
        Column(Modifier.weight(1f)){ExpText(s,title,31,true,bold=true);ExpText(s,subtitle,22,color=s.muted,max=2)}
        ExpText(s,"›",43,color=s.gold)
    }
}
@Composable
private fun ExpSmartCard(s:ExpandedStyle,title:String,description:String,count:Int,glyph:ExpandedGlyph,art:Int,tag:String,onClick:()->Unit){
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)).height(s.d(122)).expPlate(s,false,22).testTag(tag).clickable(role=Role.Button,onClick=onClick).padding(s.d(10)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
        ExpArt(s,"expand_thumb_"+art,Modifier.size(s.d(179),s.d(104)).clip(RoundedCornerShape(s.d(15))),ContentScale.Crop)
        ExpandedIcon(glyph,s.gold,Modifier.size(s.d(39)))
        Column(Modifier.weight(1f)){
            ExpText(s,title,30,true,bold=true,max=1);ExpText(s,description,21,color=s.muted,max=1)
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(8))){ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(21)));ExpText(s,"$count notes",20,color=s.muted)}
        }
        ExpText(s,"›",40,color=s.gold,modifier=Modifier.padding(end=s.d(12)))
    }
}
private val expSmart=listOf(Triple("today","Today","Notes created or edited today"),Triple("favorites","Favorites","Your pinned and starred notes"),Triple("recent","Recent","Recently viewed and updated notes"),Triple("archived","Archived","Your archived notes and collections"))
@Composable
private fun ExpTags(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    var adding by remember{mutableStateOf(false)};var editing by remember{mutableStateOf(false)};var manageTags by remember{mutableStateOf(false)};var manageCollections by remember{mutableStateOf(false)};var editingTag by remember{mutableStateOf<NoteTag?>(null)};var selectedCollection by remember{mutableStateOf<NoteCollection?>(null)};var removingTag by remember{mutableStateOf<NoteTag?>(null)};var removingCollection by remember{mutableStateOf<NoteCollection?>(null)}
    ExpHeader(s,"Tags & Smart Collections","Organise with tags and automatic collections.",onBack,titleSize=44,titleWidth=810){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s)}
    ExpSection(s,"My Tags (${snap.tags.size})",ExpandedGlyph.Tag,"Manage →","manage-tags"){manageTags=true}
    Column(Modifier.fillMaxWidth().testTag("tags-grid")){
        val tiles:List<NoteTag?> = snap.tags.map{it}+listOf(null)
        tiles.chunked(4).forEach{chunk->Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)),horizontalArrangement=Arrangement.spacedBy(s.d(11))){
            chunk.forEach{tag->
                if(tag==null)ExpButton(s,"Add Tag",ExpandedGlyph.Add,modifier=Modifier.weight(1f).testTag("add-tag")){editingTag=null;adding=true}
                else{
                    val tint=expColors[tag.color.coerceIn(0,6)]
                    Row(Modifier.weight(1f).height(s.d(68)).clip(RoundedCornerShape(s.d(35))).background(tint.copy(alpha=if(s.dark).43f else .37f)).border(s.d(1),tint,RoundedCornerShape(s.d(35))).clickable{onNavigate(ExpandedDestination.Collection("tag:"+tag.id))}.padding(horizontal=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(6),Alignment.CenterHorizontally)){
                        ExpandedIcon(ExpandedGlyph.Tag,s.ink,Modifier.size(s.d(27)));ExpText(s,tag.name,23,max=1)
                    }
                }
            };repeat(4-chunk.size){Spacer(Modifier.weight(1f))}
        }}
    }
    Spacer(Modifier.height(s.d(11)))
    ExpSection(s,"Smart Collections",ExpandedGlyph.Collection,"Manage →","manage-collections"){manageCollections=true}
    expSmart.forEachIndexed{i,(id,title,desc)->
        val art=if(s.dark)listOf(0,5,3,2)[i] else listOf(5,6,0,2)[i]
        ExpSmartCard(s,title,desc,collectionNotes(snap,id).size,listOf(ExpandedGlyph.Check,ExpandedGlyph.Star,ExpandedGlyph.Clock,ExpandedGlyph.Archive)[i],art,"collection-"+id){onNavigate(if(id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(id))}
    }
    snap.collections.forEach{c->ExpSmartCard(s,c.name,c.description,collectionNotes(snap,c.id).size,ExpandedGlyph.Collection,0,"collection-"+c.id){onNavigate(ExpandedDestination.Collection(c.id))}}
    ExpButton(s,"Add Collection",ExpandedGlyph.Add,modifier=Modifier.testTag("add-collection")){selectedCollection=null;editing=true}
    if(adding)ExpTagDialog(s,m,snap,editingTag){adding=false;editingTag=null}
    if(editing)ExpCollectionDialog(s,m,snap,selectedCollection){editing=false;selectedCollection=null}
    if(manageTags)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={manageTags=false},title={Text("Manage Tags")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        snap.tags.forEach{t->Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){Box(Modifier.size(18.dp).background(expColors[t.color.coerceIn(0,6)],CircleShape));Text(t.name,Modifier.padding(start=8.dp).weight(1f));TextButton(onClick={editingTag=t;manageTags=false;adding=true},modifier=Modifier.testTag("edit-tag-"+t.id)){Text("Edit")};TextButton(onClick={removingTag=t},modifier=Modifier.testTag("delete-tag-"+t.id)){Text("Delete")}}}
        TextButton(onClick={editingTag=null;manageTags=false;adding=true}){Text("Add Tag")}
    }},confirmButton={TextButton(onClick={manageTags=false}){Text("Done")}})
    if(manageCollections)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={manageCollections=false},title={Text("Manage Collections")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        snap.collections.forEach{c->Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){Text(c.name,Modifier.weight(1f));TextButton(onClick={selectedCollection=c;manageCollections=false;editing=true},modifier=Modifier.testTag("edit-collection-"+c.id)){Text("Edit")};TextButton(onClick={removingCollection=c},modifier=Modifier.testTag("delete-collection-"+c.id)){Text("Delete")}}}
        TextButton(onClick={selectedCollection=null;manageCollections=false;editing=true}){Text("Add Collection")}
    }},confirmButton={TextButton(onClick={manageCollections=false}){Text("Done")}})
    removingTag?.let{t->AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={removingTag=null},title={Text("Delete tag?")},text={Text("Remove “"+t.name+"” from tags, notes and collection rules. Notes are kept.")},confirmButton={TextButton(onClick={m.deleteTag(t.id);removingTag=null},enabled=!m.busy,modifier=Modifier.testTag("confirm-delete-tag")){Text("Delete")}},dismissButton={TextButton(onClick={removingTag=null}){Text("Cancel")}})}
    removingCollection?.let{c->AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={removingCollection=null},title={Text("Delete collection?")},text={Text("Remove “"+c.name+"”. Notes are kept.")},confirmButton={TextButton(onClick={m.deleteCollection(c.id);removingCollection=null},enabled=!m.busy,modifier=Modifier.testTag("confirm-delete-collection")){Text("Delete")}},dismissButton={TextButton(onClick={removingCollection=null}){Text("Cancel")}})}
}
@Composable
private fun ExpTagDialog(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,tag:NoteTag?,close:()->Unit){
    var name by remember{mutableStateOf(tag?.name.orEmpty())};var color by remember{mutableIntStateOf(tag?.color?:0)};var submitted by remember{mutableStateOf(false)}
    LaunchedEffect(m.busy,snap.tags,submitted){if(submitted&&!m.busy){val stored=snap.tags.firstOrNull{it.name==name.trim()&&it.color==color&&(tag==null||it.id==tag.id)};if(stored!=null)close()else submitted=false}}
    AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest=close,title={Text(if(tag==null)"Add Tag" else "Edit Tag")},text={Column{
        ExpField(s,name,{name=it.take(60)},"Tag name",Modifier.testTag("tag-name"));Spacer(Modifier.height(12.dp))
        Row(horizontalArrangement=Arrangement.spacedBy(5.dp)){expColors.forEachIndexed{i,c->Box(Modifier.size(28.dp).testTag("tag-color-"+i).background(c,CircleShape).clickable{color=i}.then(if(color==i)Modifier.border(2.dp,s.gold,CircleShape)else Modifier).semantics{contentDescription="Tag colour "+i;selected=color==i})}}
        m.error?.let{Text(it,color=MaterialTheme.colorScheme.error)}
    }},confirmButton={TextButton(onClick={submitted=true;if(tag==null)m.createTag(name.trim(),color)else m.updateTag(tag.id,name.trim(),color)},enabled=!submitted&&!m.busy&&name.isNotBlank()&&snap.tags.none{it.id!=tag?.id&&it.name.equals(name.trim(),true)},modifier=Modifier.testTag("save-tag")){Text("Save")}},dismissButton={TextButton(onClick=close){Text("Cancel")}})
}
@Composable
private fun ExpCollectionDialog(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,collection:NoteCollection?,close:()->Unit){
    var name by remember{mutableStateOf(collection?.name.orEmpty())};var description by remember{mutableStateOf(collection?.description.orEmpty())};var ids by remember{mutableStateOf(collection?.tagIds.orEmpty().toSet())};var all by remember{mutableStateOf(collection?.requireAll?:false)};var hasAttachments by remember{mutableStateOf(collection?.hasAttachments?:false)};var submitted by remember{mutableStateOf(false)};var confirmRemove by remember{mutableStateOf(false)}
    LaunchedEffect(m.busy,snap.collections,submitted){if(submitted&&!m.busy){val stored=snap.collections.firstOrNull{it.name==name.trim()&&it.description==description.trim()&&it.tagIds.toSet()==ids&&it.requireAll==all&&it.hasAttachments==hasAttachments&&(collection==null||it.id==collection.id)};if(stored!=null)close()else submitted=false}}
    AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest=close,title={Text(if(collection==null)"Add Collection" else "Edit Collection")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        ExpField(s,name,{name=it.take(80)},"Collection name",Modifier.testTag("collection-name"));ExpField(s,description,{description=it.take(160)},"Description",single=false)
        Text("Matching tags");snap.tags.forEach{t->Row(verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in ids,{ids=if(it)ids+t.id else ids-t.id},modifier=Modifier.testTag("collection-tag-"+t.name));Text(t.name)}}
        Row(verticalAlignment=Alignment.CenterVertically){Checkbox(all,{all=it},modifier=Modifier.testTag("collection-require-all"));Text("Require every selected tag")}
        Row(verticalAlignment=Alignment.CenterVertically){Checkbox(hasAttachments,{hasAttachments=it},modifier=Modifier.testTag("collection-has-attachments"));Text("Has attachments")}
        if(collection!=null)TextButton(onClick={confirmRemove=true},modifier=Modifier.testTag("delete-collection")){Text("Delete collection",color=MaterialTheme.colorScheme.error)}
        m.error?.let{Text(it,color=MaterialTheme.colorScheme.error)}
    }},confirmButton={TextButton(onClick={submitted=true;m.saveCollection(collection?.id,name.trim(),description.trim(),ids.toList(),all,hasAttachments)},enabled=!submitted&&name.isNotBlank()&&snap.collections.none{it.id!=collection?.id&&it.name.equals(name.trim(),true)}&&!m.busy,modifier=Modifier.testTag("save-collection")){Text("Save")}},dismissButton={TextButton(onClick=close){Text("Cancel")}})
    if(confirmRemove&&collection!=null)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={confirmRemove=false},title={Text("Delete collection?")},text={Text("The collection is removed. Notes are kept.")},confirmButton={TextButton(onClick={m.deleteCollection(collection.id);confirmRemove=false;close()},enabled=!m.busy,modifier=Modifier.testTag("confirm-delete-collection")){Text("Delete")}},dismissButton={TextButton(onClick={confirmRemove=false}){Text("Cancel")}})
}
@Composable
private fun ExpCollection(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val custom=snap.collections.firstOrNull{it.id==id};val tag=snap.tags.firstOrNull{"tag:"+it.id==id}
    val smart=expSmart.firstOrNull{it.first==id};if(custom==null&&tag==null&&smart==null){ExpHeader(s,"Collection unavailable","This collection or tag no longer exists.",onBack);return};val title=custom?.name?:tag?.name?:smart?.second?:"Collection"
    val notes=if(tag!=null)snap.notes.filter{tag.id in it.tags&&!it.archived} else collectionNotes(snap,id)
    var filter by remember{mutableStateOf(false)};var sorting by remember{mutableStateOf(false)};var nameSort by remember{mutableStateOf(false)};var grid by remember{mutableStateOf(false)};var edit by remember{mutableStateOf(false)};var query by remember{mutableStateOf("")}
    ExpHeader(s,title,custom?.description?:smart?.third?:"Notes with this tag.",onBack,titleSize=56,titleWidth=590,titleIcon=ExpandedGlyph.Collection){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s)}
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(10)),verticalAlignment=Alignment.CenterVertically){
        ExpText(s,"${notes.size} Notes",23,modifier=Modifier.expPlate(s,false,25).padding(s.d(13)))
        val last=notes.maxOfOrNull{it.updated}
        if(last!=null){val now=Calendar.getInstance();val updated=Calendar.getInstance().apply{timeInMillis=last};val sameDay=now.get(Calendar.YEAR)==updated.get(Calendar.YEAR)&&now.get(Calendar.DAY_OF_YEAR)==updated.get(Calendar.DAY_OF_YEAR);ExpText(s,if(sameDay)"Updated Today" else "Updated "+DateFormat.getDateInstance(DateFormat.SHORT).format(Date(last)),21,max=1,modifier=Modifier.expPlate(s,false,25).padding(s.d(12)))}
        Spacer(Modifier.weight(1f));if(custom!=null)ExpButton(s,"Edit Collection",ExpandedGlyph.Draw){edit=true}
    }
    Spacer(Modifier.height(s.d(18)))
    Row(Modifier.fillMaxWidth().testTag("collection-rules").expPlate(s,false,24).padding(s.d(20)),horizontalArrangement=Arrangement.spacedBy(s.d(18)),verticalAlignment=Alignment.CenterVertically){
        ExpandedIcon(ExpandedGlyph.Tag,s.gold,Modifier.size(s.d(42)));Column(Modifier.weight(1f)){ExpText(s,"Collection Type",23,bold=true);ExpText(s,"Smart Collection",24,true)}
        Box(Modifier.width(s.d(1)).height(s.d(55)).background(s.edge));ExpandedIcon(ExpandedGlyph.Bloom,s.gold,Modifier.size(s.d(35)));Column(Modifier.weight(1.5f)){ExpText(s,"Matching Rules",24,bold=true);ExpText(s,if(custom!=null)snap.tags.filter{it.id in custom.tagIds}.joinToString(if(custom.requireAll)" + " else " or "){it.name}.ifBlank{"All active notes"}+(if(custom.hasAttachments)" · Has attachments" else "")else smart?.third?:"Tag: "+tag?.name,21)}
    }
    Spacer(Modifier.height(s.d(12)))
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpButton(s,"Add Note",ExpandedGlyph.Draw,true,Modifier.weight(1f).testTag("collection-add-note"),enabled=m.readable&&!m.busy){m.openInCollection(id)}
        ExpButton(s,"Filter",ExpandedGlyph.Filter,filter,Modifier.weight(1f).testTag("collection-filter")){filter=!filter}
        Box(Modifier.weight(1f)){ExpButton(s,"Sort",ExpandedGlyph.Sort,modifier=Modifier.fillMaxWidth().testTag("collection-sort")){sorting=true};DropdownMenu(sorting,{sorting=false}){DropdownMenuItem(text={Text("Recently updated")},onClick={nameSort=false;sorting=false});DropdownMenuItem(text={Text("Title")},onClick={nameSort=true;sorting=false})}}
    }
    if(filter)ExpField(s,query,{query=it},"Filter collection...",Modifier.testTag("collection-filter-input"))
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(18)),verticalAlignment=Alignment.CenterVertically){ExpText(s,"Notes in this Collection",32,true,bold=true,modifier=Modifier.weight(1f));Row(horizontalArrangement=Arrangement.spacedBy(s.d(5))){Box(Modifier.size(s.d(72),s.d(47)).expChrome(s,if(!grid)ExpFinish.Selected else ExpFinish.Chip).clickable{grid=false}.semantics{contentDescription="List view"},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.Note,if(!grid)s.selectedText else s.ink,Modifier.size(s.d(28)))};Box(Modifier.size(s.d(55),s.d(47)).testTag("collection-grid").expChrome(s,if(grid)ExpFinish.Selected else ExpFinish.Chip).clickable{grid=true}.semantics{contentDescription="Grid view"},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.More,if(grid)s.selectedText else s.ink,Modifier.size(s.d(25)))}}}
    val visible=notes.filter{query.isBlank()||it.displayTitle.contains(query,true)||it.body.contains(query,true)}.let{if(nameSort)it.sortedBy{n->n.displayTitle.lowercase()}else it}
    if(grid)visible.chunked(2).forEachIndexed{r,list->Row(horizontalArrangement=Arrangement.spacedBy(s.d(8))){list.forEachIndexed{i,n->Column(Modifier.weight(1f).expPlate(s,false,20).clickable{onNavigate(ExpandedDestination.Detail(n.id))}.padding(s.d(12))){ExpArt(s,"expand_thumb_"+((r*2+i)%8),Modifier.fillMaxWidth().height(s.d(105)),ContentScale.Crop);ExpText(s,n.displayTitle,27,true,max=2);ExpText(s,n.body,22,max=2)}};if(list.size==1)Spacer(Modifier.weight(1f))}}else visible.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)}
    if(visible.isEmpty())ExpText(s,"No notes in this collection yet.",24,color=s.muted)
    if(edit)ExpCollectionDialog(s,m,snap,custom){edit=false}
}
@Composable
private fun ExpCountHeading(s:ExpandedStyle,title:String,count:Int,glyph:ExpandedGlyph){
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(16)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(10))){
        ExpandedIcon(glyph,s.gold,Modifier.size(s.d(37)));ExpText(s,title,34,true,bold=true);Box(Modifier.weight(1f).height(s.d(1)).background(s.edge.copy(alpha=.5f)));ExpText(s,"$count Notes",23,color=s.muted)
    }
}
@Composable
private fun ExpFavorites(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,filter:Int,onFilter:(Int)->Unit){
    var explicitFilter by rememberSaveable{mutableStateOf(false)};var sort by rememberSaveable{mutableStateOf(false)};var menu by remember{mutableStateOf(false)}
    ExpHeader(s,"Pinned & Favorite Notes","Your most important and loved notes, in one place.",onBack,titleSize=45,titleWidth=750,titleIcon=ExpandedGlyph.Star){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s)}
    Row(Modifier.fillMaxWidth().testTag("favorites-filter"),horizontalArrangement=Arrangement.spacedBy(s.d(8))){listOf("Pinned","Favorites","All").forEachIndexed{i,v->ExpButton(s,v,listOf(ExpandedGlyph.Pin,ExpandedGlyph.Star,ExpandedGlyph.More)[i],selected=filter==i,modifier=Modifier.weight(if(i==2).75f else 1f).testTag("favorites-filter-"+v.lowercase())){onFilter(i);explicitFilter=true}}
        Box{ExpButton(s,"Sort",ExpandedGlyph.Sort){menu=true};DropdownMenu(menu,{menu=false}){DropdownMenuItem(text={Text("Recent")},onClick={sort=false;menu=false});DropdownMenuItem(text={Text("Name")},onClick={sort=true;menu=false})}}
    }
    val notes=snap.notes.filter{!it.archived}.let{if(sort)it.sortedBy{n->n.displayTitle.lowercase()}else it.sortedByDescending{n->n.updated}}
    if(filter!=1){val pinned=notes.filter{it.pinned};ExpCountHeading(s,"Pinned Notes",pinned.size,ExpandedGlyph.Pin);pinned.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)};if(pinned.isEmpty())ExpText(s,"Pin notes to keep them here.",24,color=s.muted)}
    if(!explicitFilter||filter!=0){val favorites=notes.filter{it.favorite};ExpCountHeading(s,"Favorite Notes",favorites.size,ExpandedGlyph.Star);favorites.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)};if(favorites.isEmpty())ExpText(s,"No favorite notes yet.",24,color=s.muted)}
}
@Composable
private fun ExpDetail(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val note=snap.notes.firstOrNull{it.id==id}
    if(note==null){ExpHeader(s,"Note Details","This note is no longer available.",onBack);return}
    var menu by remember{mutableStateOf(false)};var tags by remember{mutableStateOf(false)};var confirmDelete by remember{mutableStateOf(false)};var removingAttachment by remember{mutableStateOf<NoteAttachment?>(null)}
    ExpHeader(s,note.displayTitle,"",onBack,titleSize=47,titleWidth=488){
        ExpCircle(s,"Edit note",ExpandedGlyph.Draw,"detail-edit"){m.open(note)}
        ExpCircle(s,"Share note",ExpandedGlyph.Share,"detail-share"){m.shareNote(id)}
        ExpCircle(s,if(note.favorite)"Remove favorite" else "Favorite",ExpandedGlyph.Star,"detail-favorite",enabled=!m.busy,active=note.favorite){m.setNoteMetadata(id,favorite=!note.favorite)}
        Box{ExpCircle(s,"Note options",ExpandedGlyph.Dots,"detail-options"){menu=true};DropdownMenu(menu,{menu=false}){
            DropdownMenuItem(enabled=!m.busy,modifier=Modifier.testTag("detail-pin"),text={Text(if(note.pinned)"Unpin" else "Pin")},onClick={m.setNoteMetadata(id,pinned=!note.pinned);menu=false})
            DropdownMenuItem(enabled=!m.busy,text={Text(if(note.archived)"Restore" else "Archive")},onClick={m.setNoteMetadata(id,archived=!note.archived);menu=false})
            DropdownMenuItem(text={Text("Edit tags")},onClick={tags=true;menu=false})
            DropdownMenuItem(enabled=!m.busy,text={Text("Delete")},onClick={confirmDelete=true;menu=false})
        }}
    }
    val selected=snap.tags.filter{it.id in note.tags}
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(10))){selected.take(3).forEach{ExpButton(s,it.name,ExpandedGlyph.Tag){tags=true}};ExpButton(s,"Tags",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-tags")){tags=true}}
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
        ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(25)))
        ExpText(s,expTime(note.updated)+"  ·  "+note.body.trim().split(Regex("\\s+")).count{it.isNotBlank()}+" words",21,color=s.muted,modifier=Modifier.weight(1f))
    }
    Column(Modifier.fillMaxWidth().testTag("detail-body").expPlate(s,false,26).padding(s.d(24))){
        var headingIndex=0
        if(note.body.isBlank())ExpText(s,"This note has no body.",27,color=s.muted)
        else note.body.split("\n").forEachIndexed{lineIndex,line->
            val trimmed=line.trim()
            if(trimmed.startsWith("# " )||trimmed.startsWith("## ")){
                val sectionIcon=listOf(ExpandedGlyph.Draw,ExpandedGlyph.Book,ExpandedGlyph.Bloom)[headingIndex%3];headingIndex++
                Row(Modifier.fillMaxWidth().padding(top=s.d(13),bottom=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(16))){ExpandedIcon(sectionIcon,s.gold,Modifier.size(s.d(39)));ExpText(s,trimmed.trimStart('#').trim(),34,true,bold=true)}
            } else if(trimmed.startsWith("- [x] ",true)||trimmed.startsWith("- [ ] ")){
                Row(Modifier.padding(start=s.d(54),bottom=s.d(4)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
                    val checked=trimmed[3].lowercaseChar()=='x'
                    Box(Modifier.size(s.d(32)).testTag("detail-check-"+lineIndex).toggleable(value=checked,enabled=!m.busy,role=Role.Checkbox,onValueChange={m.toggleChecklist(id,lineIndex)}).clip(RoundedCornerShape(s.d(5))).background(if(checked)s.selected else Color.Transparent).border(s.d(2),s.edge,RoundedCornerShape(s.d(5))),contentAlignment=Alignment.Center){if(checked)ExpandedIcon(ExpandedGlyph.Check,s.selectedText,Modifier.size(s.d(23)))}
                    ExpText(s,trimmed.drop(6),24)
                }
            } else if(trimmed.startsWith("- ")||trimmed.startsWith("* ")){
                Row(Modifier.padding(start=s.d(54),bottom=s.d(5)),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(s.d(10))){ExpText(s,"•",24,color=s.gold);ExpText(s,trimmed.drop(2),24,modifier=Modifier.weight(1f))}
            } else if(trimmed.startsWith(">")){
                Row(Modifier.fillMaxWidth().padding(top=s.d(13),bottom=s.d(8)).clip(RoundedCornerShape(s.d(14))).background(s.gold.copy(alpha=.10f)).border(s.d(1),s.edge,RoundedCornerShape(s.d(14))).padding(s.d(17)),horizontalArrangement=Arrangement.spacedBy(s.d(14)),verticalAlignment=Alignment.CenterVertically){ExpandedIcon(ExpandedGlyph.Draw,s.gold,Modifier.size(s.d(38)));ExpText(s,trimmed.removePrefix(">").trim(),26,true,modifier=Modifier.weight(1f))}
            } else if(trimmed.isNotEmpty()) ExpText(s,line,25,modifier=Modifier.padding(start=if(headingIndex>0)s.d(54)else 0.dp,bottom=s.d(7))) else Spacer(Modifier.height(s.d(14)))
        }
    }
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(9)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(32)));ExpText(s,"Attachments",30,true,bold=true,modifier=Modifier.weight(1f));ExpText(s,"${note.attachments.size} files",23,color=s.muted)
    }
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(13))){
        note.attachments.take(3).forEach{a->Column(Modifier.weight(1f).heightIn(min=s.d(119)).expPlate(s,false,16).clickable{onOpenAttachment(a)}.padding(s.d(14))){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(34)));Spacer(Modifier.weight(1f));ExpText(s,"×",31,color=s.gold,modifier=Modifier.testTag("detail-attachment-remove-"+a.id).clickable{removingAttachment=a}.semantics{contentDescription="Remove attachment "+a.name})};ExpText(s,a.name,23,bold=true,max=2);ExpText(s,(a.size/1024).toString()+" KB",20,color=s.muted)
        }}
        if(note.attachments.size<3)Column(Modifier.weight(1f).heightIn(min=s.d(119)).expPlate(s,false,16).testTag("detail-add-attachment").clickable(enabled=m.readable&&!m.busy){onPickAttachment(id)}.padding(s.d(14)),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){ExpandedIcon(ExpandedGlyph.Add,s.gold,Modifier.size(s.d(34)));ExpText(s,"Add attachment",22,true)}
        repeat((2-note.attachments.size).coerceAtLeast(0)){Spacer(Modifier.weight(1f))}
    }
    if(note.attachments.size>=3)ExpButton(s,"Add attachment",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-add-attachment"),enabled=m.readable&&!m.busy){onPickAttachment(id)}
    note.attachments.drop(3).forEach{a->Row(verticalAlignment=Alignment.CenterVertically){Column(Modifier.weight(1f)){ExpSimpleRow(s,a.name,(a.size/1024).toString()+" KB",ExpandedGlyph.Note){onOpenAttachment(a)}};ExpButton(s,"Remove",modifier=Modifier.testTag("detail-attachment-remove-"+a.id)){removingAttachment=a}}}
    removingAttachment?.let{a->AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={removingAttachment=null},title={Text("Remove attachment?")},text={Text("This removes the attachment from this note. The original file is kept.")},confirmButton={TextButton(onClick={m.removeAttachment(id,a.id);removingAttachment=null},enabled=!m.busy,modifier=Modifier.testTag("confirm-remove-attachment")){Text("Remove")}},dismissButton={TextButton(onClick={removingAttachment=null}){Text("Cancel")}})}
    if(tags){var chosen by remember{mutableStateOf(note.tags.toSet())};AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={tags=false},title={Text("Note tags")},text={Column(Modifier.verticalScroll(rememberScrollState())){snap.tags.forEach{t->Row(verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in chosen,{chosen=if(it)chosen+t.id else chosen-t.id},modifier=Modifier.testTag("note-tag-"+t.name));Text(t.name)}};if(snap.tags.isEmpty())Text("Create tags in Tags & Smart Collections.")}},confirmButton={TextButton(onClick={m.setNoteMetadata(id,tags=chosen.toList());tags=false},enabled=!m.busy,modifier=Modifier.testTag("save-note-tags")){Text("Save")}},dismissButton={TextButton(onClick={tags=false}){Text("Cancel")}})}
    if(confirmDelete)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={confirmDelete=false},title={Text("Delete note?")},text={Text("This permanently removes the note.")},confirmButton={TextButton(enabled=!m.busy,onClick={m.removeNote(id);confirmDelete=false;onBack()}){Text("Delete")}},dismissButton={TextButton(onClick={confirmDelete=false}){Text("Cancel")}})
}
@Composable
private fun ExpMore(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit){
    val active=snap.notes.filter{!it.archived}
    ExpHeader(s,"More","Your notebook, organised in one place.",onBack,titleSize=62,titleWidth=690){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)}}
    Spacer(Modifier.height(s.d(35)))
    ExpSection(s,"Your notebook",ExpandedGlyph.Note)
    ExpSimpleRow(s,"New Note","Capture a thought in your notebook.",ExpandedGlyph.Draw,tag="more-new-note",enabled=m.readable&&!m.busy){m.open(null)}
    ExpSimpleRow(s,"Folders","${snap.folders.size} folders",ExpandedGlyph.Folder,tag="more-folders"){onRoot("folders")}
    ExpSimpleRow(s,"Create Folder","Create a folder for your notes.",ExpandedGlyph.Add,tag="more-create-folder"){onNavigate(ExpandedDestination.CreateFolder)}
    ExpSimpleRow(s,"Search","Find your notes, folders and tags.",ExpandedGlyph.Search,tag="more-search"){onNavigate(ExpandedDestination.Search)}
    Spacer(Modifier.height(s.d(20)))
    ExpSection(s,"Collections",ExpandedGlyph.Collection)
    ExpSimpleRow(s,"Pinned & Favorite Notes","${active.count{it.pinned||it.favorite}} notes",ExpandedGlyph.Star,tag="more-favorites"){onNavigate(ExpandedDestination.Favorites)}
    ExpSimpleRow(s,"Tags & Smart Collections","${snap.tags.size} tags · ${snap.collections.size} custom collections",ExpandedGlyph.Tag,tag="more-tags"){onNavigate(ExpandedDestination.Tags)}
    ExpSimpleRow(s,"Archived Notes","${snap.notes.count{it.archived}} notes",ExpandedGlyph.Archive,tag="more-archive"){onNavigate(ExpandedDestination.Collection("archived"))}
}
@Composable
fun ExpandedNotesPage(m:NotesModel,destination:ExpandedDestination,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val dark=isSystemInDarkTheme();val snap=m.snapshot()
    var favoriteFilter by rememberSaveable(destination){mutableIntStateOf(0)}
    var favoriteAddChoice by remember(destination){mutableStateOf(false)}
    val kind=when(destination){ExpandedDestination.CreateFolder->"create";ExpandedDestination.Search->"search";ExpandedDestination.Tags->"tags";is ExpandedDestination.Collection->"collection";ExpandedDestination.Favorites->"favorites";ExpandedDestination.More->"more";is ExpandedDestination.Detail->"detail";else->"search"}
    Box(Modifier.fillMaxSize(),contentAlignment=Alignment.TopCenter){
        BoxWithConstraints(Modifier.widthIn(max=570.dp).fillMaxSize()){
            val s=ExpandedStyle(maxWidth,dark)
            ExpScene(s,kind,Modifier.matchParentSize())
            key(destination){
            if(kind=="create") {
                ExpCreate(s,m,onBack,Modifier.fillMaxSize().statusBarsPadding().imePadding())
            } else Column(Modifier.fillMaxSize().statusBarsPadding().imePadding().padding(horizontal=s.d(if(kind=="collection"||kind=="favorites"||kind=="detail")44 else 60)).padding(top=s.d(14),bottom=s.d(215)).verticalScroll(rememberScrollState()).testTag("expanded-"+if(kind=="create")"create-folder" else kind)){
                when(destination){
                    ExpandedDestination.CreateFolder->Unit
                    ExpandedDestination.Search->ExpSearch(s,m,snap,onBack,onNavigate,onRoot)
                    ExpandedDestination.Tags->ExpTags(s,m,snap,onBack,onNavigate)
                    is ExpandedDestination.Collection->ExpCollection(s,m,snap,destination.id,onBack,onNavigate)
                    ExpandedDestination.Favorites->ExpFavorites(s,m,snap,onBack,onNavigate,favoriteFilter){favoriteFilter=it}
                    ExpandedDestination.More->ExpMore(s,m,snap,onBack,onNavigate,onRoot)
                    is ExpandedDestination.Detail->ExpDetail(s,m,snap,destination.id,onBack,onPickAttachment,onOpenAttachment)
                    else->Unit
                }
                Spacer(Modifier.height(s.d(if(kind=="create")12 else 166)))
            }
            }
            if(kind!="create"){
                ExpRail(s,when(kind){"tags","collection"->"tags";"more"->"more";else->"notes"},onRoot,Modifier.align(Alignment.BottomCenter).padding(start=s.d(57),end=s.d(57),bottom=maxOf(s.d(72),WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()+s.d(12))))
                if(kind=="favorites")Box(Modifier.align(Alignment.BottomEnd).padding(end=s.d(70),bottom=s.d(214)).size(s.d(132)).testTag("favorite-add").expChrome(s,ExpFinish.Floating).clickable(role=Role.Button,enabled=!m.busy){when(favoriteFilter){0->m.openInCollection("pinned");1->m.openInCollection("favorites");else->favoriteAddChoice=true}}.semantics{contentDescription=when(favoriteFilter){0->"New pinned note";1->"New favorite note";else->"New pinned or favorite note"}})
                if(kind=="favorites"&&favoriteAddChoice)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={favoriteAddChoice=false},title={Text("New note")},text={Column(verticalArrangement=Arrangement.spacedBy(8.dp)){ExpButton(s,"New pinned note",ExpandedGlyph.Pin,modifier=Modifier.fillMaxWidth().testTag("favorite-add-pinned")){favoriteAddChoice=false;m.openInCollection("pinned")};ExpButton(s,"New favorite note",ExpandedGlyph.Star,modifier=Modifier.fillMaxWidth().testTag("favorite-add-starred")){favoriteAddChoice=false;m.openInCollection("favorites")}}},confirmButton={TextButton(onClick={favoriteAddChoice=false}){Text("Cancel")}})
            }
        }
    }
}
