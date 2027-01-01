package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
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
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first

internal enum class ExpandedGlyph { Search, Bell, Check, Scan, Draw, Book, Folder, FolderFilled, Person, Briefcase, Tag, Collection, Archive, Home, HomeFilled, More, Add, Arrow, Note, Dots, Diamond, Bloom, Back, Star, Pin, Clock, Share, Help, Filter, Sort, Monitor, Heart, ImageIcon, Location, Mountain, Cap, Phone, FolderPlus, Tick, ImageOff, StarFilled, PinFilled, TagFilled, Adjust, Palette, Feather, Pencil, ListGlyph, CalendarCheck, Paperclip, GridTable, Callout, Trash, Close }

@Composable
internal fun ExpandedIcon(glyph: ExpandedGlyph, color: Color, modifier: Modifier = Modifier) {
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
                ExpandedGlyph.Tick -> polygon(8f to 23f,20f to 35f,41f to 12f)
                ExpandedGlyph.ImageOff -> {square(5f,6f,38f,36f);polygon(7f to 35f,17f to 23f,25f to 31f,33f to 22f,41f to 35f);line(4f,44f,44f,4f)}
                ExpandedGlyph.Scan -> {polygon(4f to 15f,4f to 4f,15f to 4f);polygon(33f to 4f,44f to 4f,44f to 15f);polygon(4f to 33f,4f to 44f,15f to 44f);polygon(33f to 44f,44f to 44f,44f to 33f);line(12f,24f,36f,24f)}
                ExpandedGlyph.Draw -> { val p=Path().apply {moveTo(3f,24f);cubicTo(28f,1f,42f,0f,26f,24f);cubicTo(6f,53f,29f,47f,45f,26f)};drawPath(p,color,style=stroke)}
                ExpandedGlyph.Book -> {val p=Path().apply{moveTo(24f,13f);quadraticBezierTo(13f,2f,4f,7f);lineTo(4f,39f);quadraticBezierTo(15f,36f,24f,42f);quadraticBezierTo(34f,36f,44f,39f);lineTo(44f,7f);quadraticBezierTo(34f,2f,24f,13f);close()};drawPath(p,color,style=stroke);line(24f,13f,24f,41f)}
                ExpandedGlyph.Folder -> {val p=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(p,color,style=stroke)}
                ExpandedGlyph.FolderPlus -> {
                    val p=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(18f,7f);lineTo(24f,14f);lineTo(39f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,25f);moveTo(31f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);lineTo(4f,12f)}
                    drawPath(p,color,style=stroke);line(37f,29f,37f,46f);line(28.5f,37.5f,45.5f,37.5f)
                }
                ExpandedGlyph.FolderFilled -> {val path=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(path,color)}
                ExpandedGlyph.Person -> {drawCircle(color,9f,Offset(24f,12f),style=stroke);drawArc(color,180f,180f,false,Offset(7f,24f),Size(34f,33f),style=stroke)}
                ExpandedGlyph.Briefcase -> {square(4f,14f,40f,30f,5f);square(16f,5f,16f,9f,3f);line(4f,24f,44f,24f);square(20f,21f,8f,8f,2f)}
                ExpandedGlyph.Tag -> {polygon(4f to 29f,28f to 5f,43f to 5f,43f to 20f,19f to 44f,close=true);drawCircle(color,3f,Offset(34f,14f))}
                ExpandedGlyph.TagFilled -> {val path=Path().apply{moveTo(4f,29f);lineTo(28f,5f);lineTo(43f,5f);lineTo(43f,20f);lineTo(19f,44f);close();addOval(Rect(30f,10f,38f,18f));fillType=androidx.compose.ui.graphics.PathFillType.EvenOdd};drawPath(path,color)}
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
                ExpandedGlyph.Star,ExpandedGlyph.StarFilled -> {val path=Path();for(i in 0..9){val a=-Math.PI/2+i*Math.PI/5;val r=if(i%2==0)21.0 else 9.0;val x=(24+r*kotlin.math.cos(a)).toFloat();val y=(24+r*kotlin.math.sin(a)).toFloat();if(i==0)path.moveTo(x,y)else path.lineTo(x,y)};path.close();if(glyph==ExpandedGlyph.StarFilled)drawPath(path,color)else drawPath(path,color,style=stroke)}
                ExpandedGlyph.Pin,ExpandedGlyph.PinFilled -> {val path=Path().apply{moveTo(19f,5f);lineTo(39f,25f);lineTo(31f,29f);lineTo(27f,37f);lineTo(10f,20f);lineTo(19f,16f);close()};if(glyph==ExpandedGlyph.PinFilled)drawPath(path,color)else drawPath(path,color,style=stroke);line(18f,30f,5f,43f)}
                ExpandedGlyph.Adjust -> {line(5f,15f,43f,15f);line(5f,33f,43f,33f);drawCircle(color,5f,Offset(17f,15f));drawCircle(color,5f,Offset(32f,33f))}
                ExpandedGlyph.Palette -> {val p=Path().apply{moveTo(27f,5f);cubicTo(46f,4f,48f,18f,38f,24f);cubicTo(31f,28f,33f,35f,27f,41f);cubicTo(17f,48f,4f,37f,4f,24f);cubicTo(4f,13f,13f,5f,27f,5f);close()};drawPath(p,color,style=stroke);for(pos in listOf(Offset(16f,16f),Offset(26f,12f),Offset(36f,16f),Offset(12f,26f)))drawCircle(color,2.7f,pos)}
                ExpandedGlyph.Feather -> {val p=Path().apply{moveTo(7f,41f);cubicTo(6f,21f,22f,4f,43f,4f);cubicTo(36f,22f,23f,38f,7f,41f);close()};drawPath(p,color,style=stroke);line(4f,45f,37f,10f);line(14f,30f,13f,20f);line(23f,21f,34f,22f);line(30f,13f,30f,7f)}
                ExpandedGlyph.Pencil -> {polygon(6f to 34f,6f to 43f,15f to 42f,40f to 17f,31f to 8f,close=true);polygon(31f to 8f,36f to 3f,45f to 12f,40f to 17f);line(6f,34f,15f,42f)}
                ExpandedGlyph.ListGlyph -> {line(8f,12f,40f,12f);line(8f,24f,40f,24f);line(8f,36f,40f,36f)}
                ExpandedGlyph.CalendarCheck -> {square(4f,8f,40f,36f,5f);line(4f,19f,44f,19f);line(13f,4f,13f,13f);line(35f,4f,35f,13f);polygon(13f to 30f,21f to 36f,35f to 23f)}
                ExpandedGlyph.Paperclip -> {val p=Path().apply{moveTo(24f,14f);lineTo(12f,29f);cubicTo(6f,38f,16f,44f,23f,36f);lineTo(39f,15f);cubicTo(47f,4f,32f,-1f,24f,9f);lineTo(6f,34f);cubicTo(-3f,46f,12f,54f,22f,43f)};drawPath(p,color,style=stroke)}
                ExpandedGlyph.Callout -> {
                    val bulb=Path().apply{
                        moveTo(18f,34f);lineTo(18f,29f)
                        cubicTo(12f,25f,10f,21f,10f,16f)
                        cubicTo(10f,8f,16f,3f,24f,3f)
                        cubicTo(32f,3f,38f,8f,38f,16f)
                        cubicTo(38f,21f,36f,25f,30f,29f)
                        lineTo(30f,34f);close()
                    }
                    drawPath(bulb,color,style=stroke);line(18f,40f,30f,40f);line(21f,45f,27f,45f)
                }
                ExpandedGlyph.GridTable -> {square(4f,5f,40f,38f,3f);line(4f,17f,44f,17f);line(4f,30f,44f,30f);line(17f,5f,17f,43f);line(30f,5f,30f,43f)}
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
                ExpandedGlyph.Trash -> {line(7f,12f,41f,12f);line(17f,7f,31f,7f);polygon(11f to 12f,14f to 42f,34f to 42f,37f to 12f);line(20f,19f,20f,35f);line(28f,19f,28f,35f)}
                ExpandedGlyph.Close -> {line(10f,10f,38f,38f);line(38f,10f,10f,38f)}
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

private class ExpandedStyle(val width:Dp,val dark:Boolean,val compact:Boolean=false,val appearance:NoteWritingColors?=null,val personalizedPaper:Boolean=false) {
    fun d(n:Int)=width*(n/934f)
    fun t(n:Int)=(width.value*n/934f).sp
    fun target(n:Int)=if(compact)maxOf(d(n),44.dp)else d(n)
    val railHeight get()=if(compact)maxOf(d(137),68.dp)else d(137)
    val saveFaceHeight get()=maxOf(d(74),32.dp)
    val saveHeight get()=maxOf(saveFaceHeight,48.dp)
    val ink=appearance?.takeIf{personalizedPaper}?.ink?:if(dark)Color(0xfff8e8d0)else Color(0xff343021)
    val muted=appearance?.takeIf{personalizedPaper}?.muted?:if(dark)Color(0xffd1c5b9)else Color(0xff5f5648)
    val gold=appearance?.takeIf{personalizedPaper}?.accent?:if(dark)Color(0xffffd28d)else Color(0xff9b7844)
    val edge=appearance?.takeIf{personalizedPaper}?.edge?:if(dark)Color(0xff8c795d)else Color(0xffcfb88a)
    val bg=appearance?.takeIf{personalizedPaper}?.background?:if(dark)Color(0xff101b28)else Color(0xfffaf1e5)
    val panel=appearance?.takeIf{personalizedPaper}?.panel?:if(dark)Color(0xe61a2732)else Color(0xeafdf5ea)
    val selected=if(dark)Color(0xff443a29)else Color(0xff6e7337)
    val selectedText=Color(0xffffeed0)
    val pen=appearance?.pen?:ink
}
/** Explicit note personalization belongs only to this note. Other cards,
 * scene art, selected rail and inherited legacy notes remain unchanged. */
@Composable
private fun noteExpandedStyle(base:ExpandedStyle,m:NotesModel,note:Note):ExpandedStyle{
    val theme=m.noteTheme(note.themeIndex)
    val customPaper=theme!=null||note.paperColor!=null
    if(!customPaper&&note.penColor==null)return base
    return remember(base.width,base.dark,base.compact,theme,note.checklist,note.paperColor,note.penColor){
        val colors=noteWritingColors(theme,base.dark,note.checklist,note.paperColor,note.penColor)
        ExpandedStyle(base.width,base.dark,base.compact,colors,customPaper)
    }
}
@Composable
private fun ExpText(s:ExpandedStyle, text:String, size:Int=27, serif:Boolean=false, color:Color=s.ink, bold:Boolean=false, max:Int=Int.MAX_VALUE, modifier:Modifier=Modifier) {
    Text(text,modifier,color=color,fontSize=s.t(size),fontFamily=if(serif)FontFamily.Serif else FontFamily.SansSerif,
        fontWeight=if(bold)FontWeight.Bold else FontWeight.Normal,letterSpacing=0.sp,lineHeight=s.t((size*1.25f).toInt()),maxLines=max,overflow=TextOverflow.Ellipsis)
}
private fun Modifier.expPlate(s:ExpandedStyle,selected:Boolean=false,r:Int=24):Modifier {
    val shape=RoundedCornerShape(s.d(r))
    return clip(shape).background(if(selected)s.selected else s.panel).border(s.d(if(selected)3 else 1),s.edge,shape)
}
private enum class ExpFinish(val x:Int,val y:Int,val w:Int,val h:Int) { Rail(0,0,820,138), RailSelected(0,142,196,112), Selected(200,142,216,76), Chip(420,142,190,74), Floating(614,142,132,132), Back(0,278,70,70), Search(74,278,70,70), Options(148,278,70,70) }
@Composable
private fun Modifier.expChrome(s:ExpandedStyle,kind:ExpFinish):Modifier {
    if(s.personalizedPaper){
        val selected=kind==ExpFinish.Selected||kind==ExpFinish.RailSelected||kind==ExpFinish.Floating
        val shape=RoundedCornerShape(50)
        return clip(shape).background(if(selected)s.selected else s.panel).border(s.d(if(selected)2 else 1),s.edge,shape)
    }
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
private fun ExpArt(s:ExpandedStyle,kind:String,modifier:Modifier,scale:ContentScale=ContentScale.FillBounds,actualTag:String?=null) {
    val coverIndex=kind.takeIf{it.startsWith("expand_thumb_")}?.substringAfter("expand_thumb_")?.toIntOrNull()
    if(coverIndex!=null&&coverIndex in 10..19&&scale==ContentScale.Crop){NoteCoverImage(coverIndex,s.dark,modifier,actualTag=actualTag);return}
    val context=androidx.compose.ui.platform.LocalContext.current
    val prefix=if(s.dark)"dark_" else "light_"
    val resource=remember(kind,s.dark) { context.resources.getIdentifier(prefix+kind,"drawable",context.packageName) }
    if(resource!=0)Image(painterResource(resource),null,modifier.then(if(actualTag==null)Modifier else Modifier.testTag(actualTag)),contentScale=scale)
}
@Composable
private fun ExpNoteArtwork(s:ExpandedStyle,note:Note,modifier:Modifier,actualTag:String?=null){
    val custom=note.customCover
    if(note.hideCover==true)Spacer(modifier.testTag("paper-note-cover-hidden-${note.id}"))
    else if(custom!=null)CustomNoteCoverImage(custom,s.dark,modifier,actualTag=actualTag)
    else if(note.paperCoverIndex!=null)PaperNoteArt(note,s.dark,GrapseePaperPalette(s.dark),modifier.then(if(actualTag==null)Modifier else Modifier.testTag(actualTag)),false)
    else ExpArt(s,"expand_thumb_"+noteArtworkIndex(note),modifier,ContentScale.Crop,actualTag=actualTag)
}
@Composable
private fun ExpScene(s:ExpandedStyle,kind:String,modifier:Modifier) {
    val context=androidx.compose.ui.platform.LocalContext.current
    val prefix=if(s.dark)"dark_" else "light_"
    val resource=remember(kind,s.dark) { context.resources.getIdentifier(prefix+"expanded_"+(if(kind=="more")"tags" else kind)+"_scene","drawable",context.packageName).takeIf{it!=0} ?: context.resources.getIdentifier(prefix+"folders_scene","drawable",context.packageName) }
    val bitmap=ImageBitmap.imageResource(resource)
    Canvas(modifier){
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val src=intArrayOf(0,(bitmap.height*500f/1684).roundToInt(),(bitmap.height*1100f/1684).roundToInt(),(bitmap.height*1480f/1684).roundToInt(),bitmap.height)
            val widthScale=w/934.0;val fit=minOf(widthScale,h/1684.0)
            val lift=minOf(42*fit,(h-1684*widthScale).coerceAtLeast(0.0)*.24)
            val dst=intArrayOf(0,(500*fit).roundToInt(),(h-584*fit-lift).roundToInt(),(h-204*fit-lift).roundToInt(),h)
            for(i in 0..3)if(dst[i+1]>dst[i] && src[i+1]>src[i])drawImage(bitmap,srcOffset=IntOffset(0,src[i]),srcSize=IntSize(bitmap.width,src[i+1]-src[i]),dstOffset=IntOffset(0,dst[i]),dstSize=IntSize(w,dst[i+1]-dst[i]),filterQuality=FilterQuality.High)
        }
    }
}
@Composable
private fun ExpButton(s:ExpandedStyle,label:String,icon:ExpandedGlyph?=null,selected:Boolean=false,modifier:Modifier=Modifier,enabled:Boolean=true,action:()->Unit) {
    Row(modifier.heightIn(min=s.target(65)).expChrome(s,if(selected)ExpFinish.Selected else ExpFinish.Chip).clickable(enabled=enabled,role=Role.Button,onClick=action).semantics{this.selected=selected;if(!enabled)disabled()}.padding(horizontal=s.d(13),vertical=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(7),Alignment.CenterHorizontally)){
        val color=if(selected)s.selectedText else s.ink
        if(icon!=null)ExpandedIcon(icon,color,Modifier.size(s.d(30)))
        ExpText(s,label,23,color=color,max=if(s.compact)2 else 1)
    }
}
/** App-owned compact action face separated from the real accessible hit
 * rectangle. All action glyphs describe the action, not merely decoration. */
@Composable
private fun ExpOverlayHeading(s:ExpandedStyle,title:String,glyph:ExpandedGlyph){
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
        Box(Modifier.size(42.dp).expPlate(s,r=18),contentAlignment=Alignment.Center){
            ExpandedIcon(glyph,s.gold,Modifier.size(25.dp))
        }
        Text(title,Modifier.weight(1f),color=s.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.SemiBold,fontSize=21.sp)
    }
}
/** A genuine native compact material face, independent of the accessible
 * hit bounds. Press changes the actual face; no painted button/glyph atlas. */
private fun Modifier.expActionFace(s:ExpandedStyle,primary:Boolean,pressed:Boolean=false,destructive:Boolean=false,enabled:Boolean=true):Modifier{
    val shape=RoundedCornerShape(50)
    val colors=when{
        primary&&enabled&&!destructive->if(s.dark)
            listOf(Color(0xff625037),Color(0xff392e23)) else listOf(Color(0xff69733e),Color(0xff454d29))
        else->if(s.dark)listOf(s.panel,s.bg)else listOf(s.panel,Color(0xffefe3d1))
    }.let{if(pressed)it.reversed()else it}
    return clip(shape).background(Brush.verticalGradient(colors)).border(
        1.dp,(if(destructive)Color(0xffb96a62)else s.gold).copy(alpha=if(enabled).80f else .42f),shape)
}
@Composable
private fun ExpOverlayAction(s:ExpandedStyle,label:String,glyph:ExpandedGlyph,modifier:Modifier=Modifier,
    primary:Boolean=true,enabled:Boolean=true,destructive:Boolean=false,action:()->Unit){
    val interaction=remember{MutableInteractionSource()}
    val pressed by interaction.collectIsPressedAsState()
    val fg=if(destructive)MaterialTheme.colorScheme.error else if(primary&&enabled)s.selectedText else s.ink
    Box(modifier.heightIn(min=48.dp).widthIn(min=if(primary)102.dp else 74.dp)
        .clickable(interactionSource=interaction,indication=null,enabled=enabled,role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        Row(Modifier.widthIn(min=if(primary)102.dp else 74.dp).heightIn(min=34.dp)
            .expActionFace(s,primary,pressed,destructive,enabled).padding(horizontal=12.dp,vertical=5.dp),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp,Alignment.CenterHorizontally)){
            ExpandedIcon(glyph,fg.copy(alpha=if(enabled)1f else .48f),Modifier.size(20.dp))
            Text(label,color=fg.copy(alpha=if(enabled)1f else .48f),fontSize=14.sp,fontWeight=FontWeight.SemiBold)
        }
    }
}
@Composable
private fun ExpDropdown(s:ExpandedStyle,expanded:Boolean,onDismiss:()->Unit,content:@Composable ColumnScope.()->Unit){
    DropdownMenu(expanded,onDismiss,shape=RoundedCornerShape(18.dp),containerColor=s.bg,
        tonalElevation=0.dp,shadowElevation=8.dp,border=BorderStroke(1.dp,s.edge),content=content)
}
@Composable
private fun ExpMenuAction(s:ExpandedStyle,label:String,glyph:ExpandedGlyph,modifier:Modifier=Modifier,
    enabled:Boolean=true,selected:Boolean?=null,destructive:Boolean=false,action:()->Unit){
    val color=if(destructive)MaterialTheme.colorScheme.error else s.gold
    DropdownMenuItem(text={Text(label,color=s.ink.copy(alpha=if(enabled)1f else .46f))},onClick=action,
        modifier=modifier.then(if(selected!=null)Modifier.semantics{this.selected=selected}else Modifier),enabled=enabled,
        leadingIcon={ExpandedIcon(glyph,color.copy(alpha=if(enabled)1f else .46f),Modifier.size(22.dp))},
        trailingIcon=if(selected==true){{ExpandedIcon(ExpandedGlyph.Tick,s.gold,Modifier.size(18.dp))}}else null)
}
@Composable
private fun ExpManagementRow(s:ExpandedStyle,label:String,glyph:ExpandedGlyph,iconColor:Color=s.gold,actions:@Composable RowScope.()->Unit){
    Column(Modifier.fillMaxWidth().padding(vertical=4.dp).expPlate(s,r=18).padding(10.dp)){
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            ExpandedIcon(glyph,iconColor,Modifier.size(22.dp))
            Text(label,color=s.ink,fontWeight=FontWeight.Medium,modifier=Modifier.weight(1f))
        }
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End,verticalAlignment=Alignment.CenterVertically,content=actions)
    }
}
@Composable
private fun ExpCircle(s:ExpandedStyle,label:String,icon:ExpandedGlyph,tag:String="",enabled:Boolean=true,active:Boolean?=null,action:()->Unit){
    // Small reference ornament and single vector glyph inside a genuinely
    // tappable native target. Never rely on a painted crop for navigation.
    val interaction=remember{MutableInteractionSource()}
    val pressed by interaction.collectIsPressedAsState()
    val faceSize=s.d(70).coerceIn(32.dp,46.dp)
    Box(Modifier.size(maxOf(48.dp,faceSize)).clickable(interactionSource=interaction,indication=null,enabled=enabled,role=Role.Button,onClick=action)
        .semantics{contentDescription=label;active?.let{selected=it}}.then(if(tag.isBlank())Modifier else Modifier.testTag(tag)),contentAlignment=Alignment.Center){
        Box(Modifier.size(faceSize).expActionFace(s,active==true,pressed,enabled=enabled),contentAlignment=Alignment.Center){
            ExpandedIcon(if(icon==ExpandedGlyph.Star&&active==true)ExpandedGlyph.StarFilled else icon,
                (if(active==true)s.selectedText else s.ink).copy(alpha=if(enabled)1f else .48f),Modifier.size(21.dp)
                    .then(if(tag.isEmpty())Modifier else Modifier.testTag("$tag-glyph")))
        }
    }
}
@Composable
private fun ExpNotification(s:ExpandedStyle,onOpen:()->Unit){
    // Same Original-theme Bell, now opens the genuine private reminders.
    // Never imply existing device-local reminders do not exist.
    ExpCircle(s,"Notifications",ExpandedGlyph.Bell,"expanded-notifications",action=onOpen)
}
/** The retained reader's real parent must not clip its existing 48dp
 * controls to the smaller reference ornament height. Other Legacy headers
 * preserve their existing layout until independently measured. */
internal fun legacyReaderActionRowMinimumHeight(referenceHeight:Dp):Dp=maxOf(48.dp,referenceHeight)
@Composable
private fun ExpHeader(s:ExpandedStyle,title:String,subtitle:String,onBack:()->Unit,titleSize:Int=58,titleWidth:Int=810,titleIndent:Int=0,titleIcon:ExpandedGlyph?=null,titleIconGap:Int=12,trailingSpace:Int=14,titleColor:Color=s.ink,fullReaderActionRow:Boolean=false,actions:@Composable RowScope.()->Unit={}){
    Column(Modifier.fillMaxWidth()){
        Row(Modifier.fillMaxWidth().then(when{
            fullReaderActionRow->Modifier.heightIn(min=legacyReaderActionRowMinimumHeight(s.d(68)))
            s.compact->Modifier.heightIn(min=s.target(68))
            else->Modifier.height(s.d(68))
        }),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
            ExpCircle(s,"Back",ExpandedGlyph.Back,"expanded-back",action=onBack)
            ExpArt(s,"leaf",Modifier.size(s.d(57)),ContentScale.Fit)
            ExpText(s,"Grapsee Notes",28,true,max=if(s.compact)2 else 1,modifier=Modifier.weight(1f).testTag("expanded-brand"))
            if(!s.compact)actions()
        }
        if(s.compact)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.End),verticalAlignment=Alignment.CenterVertically,content=actions)
        Spacer(Modifier.height(s.d(10)))
        Column(Modifier.padding(start=s.d(titleIndent)).widthIn(max=s.d(titleWidth))){
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(titleIconGap))){
                if(titleIcon!=null)ExpandedIcon(titleIcon,s.gold,Modifier.size(s.d(53)))
                ExpText(s,title,titleSize,true,color=titleColor,bold=true,max=if(s.compact)Int.MAX_VALUE else 2,modifier=Modifier.weight(1f,fill=false).testTag("expanded-heading"))
            }
            if(subtitle.isNotBlank())ExpText(s,subtitle,23,color=s.muted,max=2)
            Spacer(Modifier.height(s.d(15)))
            Box(Modifier.width(s.d(85)).height(s.d(3)).background(s.gold,RoundedCornerShape(s.d(2))))
            Spacer(Modifier.height(s.d(trailingSpace)))
        }
    }
}
@Composable
private fun ExpRail(s:ExpandedStyle,selected:String,onRoot:(String)->Unit,modifier:Modifier=Modifier,height:Dp=s.railHeight){
    Row(modifier.fillMaxWidth().height(height).testTag("expanded-rail").expChrome(s,ExpFinish.Rail).padding(horizontal=s.d(20),vertical=s.d(12)),horizontalArrangement=Arrangement.SpaceEvenly,verticalAlignment=Alignment.CenterVertically){
        listOf("Notes" to ExpandedGlyph.Home,"Folders" to ExpandedGlyph.Folder,"Tags" to ExpandedGlyph.Tag,"More" to ExpandedGlyph.More).forEach{(label,icon)->
            val current=label.lowercase()==selected
            Column(Modifier.weight(1f).fillMaxHeight().then(if(current)Modifier.expChrome(s,ExpFinish.RailSelected) else Modifier).clickable(role=Role.Tab){onRoot(label.lowercase())}.semantics{contentDescription=label;this.selected=current}.testTag("tab-"+label.lowercase()),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                ExpandedIcon(if(current)when(label){"Notes"->ExpandedGlyph.HomeFilled;"Folders"->ExpandedGlyph.FolderFilled;"Tags"->ExpandedGlyph.TagFilled;else->icon}else icon,if(current)Color(0xffffdf9d) else s.ink,Modifier.size(s.d(43)))
                ExpText(s,label,23,serif=s.dark,color=if(current)s.selectedText else s.ink)
            }
        }
    }
}
@Composable
private fun ExpSection(s:ExpandedStyle,title:String,icon:ExpandedGlyph,action:String?=null,actionTag:String="",actionEnabled:Boolean=true,onClick:()->Unit={}){
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(9)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(32)));ExpText(s,title,30,true,bold=true,modifier=Modifier.weight(1f))
        if(action!=null)ExpText(s,action,23,color=s.ink,modifier=Modifier.then(if(actionTag.isBlank())Modifier else Modifier.testTag(actionTag)).clickable(enabled=actionEnabled,onClick=onClick).padding(s.d(6)))
    }
}
@Composable
private fun ExpField(s:ExpandedStyle,value:String,onValue:(String)->Unit,hint:String,modifier:Modifier=Modifier,single:Boolean=true,counter:String?=null,sprig:Boolean=false,enabled:Boolean=true,minimumEditorHit:Dp=0.dp) {
    val shape=RoundedCornerShape(s.d(14))
    // Folder forms need a real editable target, not a larger decorative
    // plate. Keep the minimum inside the counter/side padding as well as
    // the actual text decoration so the native editor itself measures 48dp.
    val editorHit=if(minimumEditorHit>0.dp)Modifier.heightIn(min=minimumEditorHit)else Modifier
    val focus=androidx.compose.ui.platform.LocalFocusManager.current
    val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    Box(Modifier.fillMaxWidth().heightIn(min=if(s.compact)maxOf(s.d(if(single)68 else 100),if(single)48.dp else 72.dp)else s.d(if(single)68 else 100)).clip(shape).background(s.panel).border(s.d(1),s.edge,shape).padding(horizontal=s.d(21),vertical=s.d(8)),contentAlignment=if(single)Alignment.CenterStart else Alignment.TopStart){
        if(sprig)ExpArt(s,"expand_description_sprig",Modifier.align(Alignment.BottomEnd).offset(x=s.d(15),y=s.d(4)).size(s.d(76),s.d(83)),ContentScale.Fit)
        BasicTextField(value,{if(enabled)onValue(it)},enabled=enabled,modifier=modifier.fillMaxWidth().heightIn(min=s.d(if(single)48 else 72)).padding(end=if(sprig)s.d(76)else 0.dp,bottom=if(counter!=null)s.d(22)else 0.dp).then(editorHit),singleLine=single,textStyle=TextStyle(fontSize=s.t(25),color=s.ink,lineHeight=s.t(31)),cursorBrush=SolidColor(s.gold),keyboardOptions=KeyboardOptions(imeAction=if(single)ImeAction.Done else ImeAction.Default),keyboardActions=KeyboardActions(onDone={focus.clearFocus();keyboard?.hide()}),decorationBox={inner->
            Box(Modifier.fillMaxWidth().then(editorHit),contentAlignment=Alignment.CenterStart){if(value.isEmpty())ExpText(s,hint,23,color=s.muted);inner()}
        })
        if(counter!=null)ExpText(s,counter,18,color=s.muted,modifier=Modifier.align(Alignment.BottomEnd).padding(end=if(sprig)s.d(76)else 0.dp))
    }
}
private val expColors=listOf(Color(0xff777844),Color(0xff9eaa91),Color(0xff8ca5ac),Color(0xffc28e72),Color(0xffd4aa6a),Color(0xffa49aaf),Color(0xffd7a59b))
private val expIcons=listOf(ExpandedGlyph.Folder,ExpandedGlyph.Book,ExpandedGlyph.Feather,ExpandedGlyph.Monitor,ExpandedGlyph.Collection,ExpandedGlyph.Bloom,ExpandedGlyph.Location,ExpandedGlyph.Star,ExpandedGlyph.Mountain,ExpandedGlyph.ImageIcon,ExpandedGlyph.Cap,ExpandedGlyph.Briefcase,ExpandedGlyph.Heart,ExpandedGlyph.Dots)
@Composable
internal fun ExpandedFolderChoiceIcon(index:Int,color:Color,modifier:Modifier=Modifier){
    ExpandedIcon(expIcons[index.coerceIn(expIcons.indices)],color,modifier)
}
@Composable
private fun ExpCreate(s:ExpandedStyle,m:NotesModel,onBack:()->Unit,modifier:Modifier=Modifier){
    var name by rememberSaveable{mutableStateOf("")};var color by rememberSaveable{mutableIntStateOf(0)};var icon by rememberSaveable{mutableIntStateOf(0)};var description by rememberSaveable{mutableStateOf("")};var cover by rememberSaveable{mutableIntStateOf(0)};var pending by rememberSaveable{mutableStateOf<ArrayList<String>?>(null)}
    var validation by rememberSaveable{mutableStateOf<String?>(null)}
    val nameFocus=remember{FocusRequester()}
    LaunchedEffect(m.busy,m.folders,pending,m.lastMutation){val request=pending
        if(!m.busy&&request!=null){
            val failed=m.lastMutation?.let{it.sequence.toString()==request.getOrNull(5)&&it.state==NotesMutationState.FAILED}==true
            val matches=m.folders.any{f->f.name==request[0]&&f.color.toString()==request[1]&&f.icon.toString()==request[2]&&f.description==request[3]&&f.cover.toString()==request[4]}
            if(matches&&!failed)onBack()
            else validation=m.error?:"Folder was not saved. Your choices are still here."
            pending=null
        }
    }
    var help by remember{mutableStateOf(false)}
    val valid=name.trim().isNotEmpty()&&m.snapshot().folders.none{it.name.equals(name.trim(),true)}
    val focus=androidx.compose.ui.platform.LocalFocusManager.current
    val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    val clearIme={focus.clearFocus();keyboard?.hide();Unit}
    var folderNameFocused by remember{mutableStateOf(false)}
    var folderDescriptionFocused by remember{mutableStateOf(false)}
    val dismissFolderIme=folderFormImeBackAction({folderNameFocused||folderDescriptionFocused},clearIme)
    // A real Back delivered while this form's own keyboard is still visible
    // dismisses the keyboard instead of losing the unsaved folder choices.
    // The established Back callback remains unchanged after a clean IME hide.
    BackHandler{if(!dismissFolderIme()&&pending==null&&!m.busy)onBack()}
    val imeOpen=WindowInsets.ime.getBottom(LocalDensity.current)>0
    val footerBottom=if(imeOpen)s.d(12)else maxOf(s.d(76),WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()+s.d(12))
    Column(modifier.testTag("expanded-create-folder")){
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=s.d(60))) {
    ExpHeader(s,"Create Folder","Set up a new folder to organise your notes.",{if(pending==null&&!m.busy)onBack()},titleSize=65,titleWidth=683,titleIndent=84,trailingSpace=0){ExpCircle(s,"Help",ExpandedGlyph.Help){help=true}}
    if(help)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={help=false},title={ExpOverlayHeading(s,"Create Folder",ExpandedGlyph.FolderPlus)},text={Text("Choose a unique name, colour, icon and optional cover, then save. Notes can be assigned to the folder from their editor.")},confirmButton={ExpOverlayAction(s,"Done",ExpandedGlyph.Tick){help=false}})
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
    ExpSection(s,"Folder Name *",ExpandedGlyph.Folder)
    Box(Modifier.padding(start=s.d(55))){ExpField(s,name,{if(pending==null){name=it.takeCompleteGraphemes(120);validation=null}},"e.g. Reading, Projects, Ideas...",Modifier.onFocusChanged{folderNameFocused=it.isFocused}.focusRequester(nameFocus).testTag("create-folder-name"),enabled=pending==null,minimumEditorHit=48.dp)}
    Spacer(Modifier.height(s.d(18)))
    ExpSection(s,"Folder Colour",ExpandedGlyph.Palette)
    val colourColumns=if(s.compact)4 else 7
    expColors.indices.toList().chunked(colourColumns).forEach{indices->
        Row(Modifier.fillMaxWidth().padding(start=if(s.compact)0.dp else s.d(55),bottom=if(s.compact)6.dp else 0.dp),horizontalArrangement=Arrangement.SpaceBetween){
            indices.forEach{i->val c=expColors[i];Box(Modifier.size(s.target(78)).testTag("folder-color-"+i).clip(RoundedCornerShape(s.d(16))).background(c).then(if(i==color)Modifier.border(s.d(4),s.gold,RoundedCornerShape(s.d(16)))else Modifier).clickable(enabled=pending==null,role=Role.Button){if(pending==null){color=i;clearIme()}}.semantics{contentDescription="Folder colour "+i;selected=i==color},contentAlignment=Alignment.Center){
                if(i==color)ExpandedIcon(ExpandedGlyph.Tick,Color.White,Modifier.size(s.d(35)))
            }}
            if(s.compact)repeat(colourColumns-indices.size){Spacer(Modifier.size(s.target(78)))}
        }
    }
    Spacer(Modifier.height(s.d(23)))
    ExpSection(s,"Folder Icon",ExpandedGlyph.Collection)
    val iconColumns=if(s.compact)4 else 7
    expIcons.indices.toList().chunked(iconColumns).forEach{indices->
        Row(Modifier.fillMaxWidth().padding(start=if(s.compact)0.dp else s.d(55),bottom=s.d(8)),horizontalArrangement=Arrangement.SpaceBetween){
            indices.forEach{index->val g=expIcons[index];Box(Modifier.size(s.target(86),s.target(78)).testTag("folder-icon-"+index).expPlate(s,index==icon,20).clickable(enabled=pending==null,role=Role.Button){if(pending==null){icon=index;clearIme()}}.semantics{contentDescription="Folder icon "+g.name;selected=index==icon},contentAlignment=Alignment.Center){ExpandedIcon(g,if(icon==index)s.selectedText else s.ink,Modifier.size(s.d(37))) }}
            if(s.compact)repeat(iconColumns-indices.size){Spacer(Modifier.size(s.target(86),s.target(78)))}
        }
    }
    Spacer(Modifier.height(s.d(22)))
    ExpSection(s,"Description (Optional)",ExpandedGlyph.Note)
    Box(Modifier.padding(start=s.d(55))){ExpField(s,description,{if(pending==null)description=it.takeCompleteGraphemes(160)},"Add a short description for this folder...",Modifier.onFocusChanged{folderDescriptionFocused=it.isFocused}.testTag("create-folder-description"),single=false,counter="${description.length} / 160",sprig=true,enabled=pending==null,minimumEditorHit=48.dp)}
    Spacer(Modifier.height(s.d(24)))
    ExpSection(s,"Cover Artwork (Optional)",ExpandedGlyph.ImageIcon)
    val coverColumns=if(s.compact)3 else 5
    Column(Modifier.fillMaxWidth().padding(start=if(s.compact)0.dp else s.d(44)).testTag("create-folder-cover"),verticalArrangement=Arrangement.spacedBy(if(s.compact)6.dp else 0.dp)){
        (-1..3).toList().chunked(coverColumns).forEach{choices->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(11))){
                choices.forEach{i->Box(Modifier.weight(1f).height(s.target(135)).testTag("folder-cover-"+i).expPlate(s,cover==i,16).clickable(enabled=pending==null,role=Role.Button){if(pending==null){cover=i;clearIme()}}.semantics{contentDescription=if(i==-1)"No cover artwork" else "Cover artwork "+(i+1);selected=cover==i},contentAlignment=Alignment.Center){
                    if(i==-1)Column(horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(s.d(7))){ExpandedIcon(ExpandedGlyph.ImageOff,if(cover<0)s.selectedText else s.gold,Modifier.size(s.d(33)));ExpText(s,"None",24,color=if(cover<0)s.selectedText else s.ink)}
                    else{ExpArt(s,"expand_cover_"+i,Modifier.fillMaxSize(),ContentScale.Crop);if(cover==i)Box(Modifier.align(Alignment.TopEnd).padding(s.d(5)).size(s.d(32)).clip(CircleShape).background(s.selected).border(s.d(1),s.gold,CircleShape),contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.Tick,s.selectedText,Modifier.size(s.d(19)))}}
                }}
                repeat(coverColumns-choices.size){Spacer(Modifier.weight(1f))}
            }
        }
    }
    if(name.isNotBlank()&&!valid&&pending==null)ExpText(s,"Choose a unique folder name.",23,color=s.muted)
    m.error?.let{ExpText(s,it,24,color=s.gold)}
    Spacer(Modifier.height(s.d(10)))
    }
    }
    Column(Modifier.fillMaxWidth().padding(start=s.d(72),end=s.d(72),bottom=footerBottom)){
        validation?.let{message->
            Text(message,Modifier.fillMaxWidth().padding(horizontal=5.dp,vertical=4.dp)
                .testTag("folder-save-feedback").semantics{liveRegion=LiveRegionMode.Polite},
                color=MaterialTheme.colorScheme.error,fontSize=13.sp,textAlign=TextAlign.Center)
        }
        val saveInteraction=remember{MutableInteractionSource()}
        val savePressed by saveInteraction.collectIsPressedAsState()
        Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("save-folder")
            .clickable(interactionSource=saveInteraction,indication=null,enabled=pending==null,role=Role.Button){
                when{
                    name.isBlank()->{validation="Enter a folder name to save.";nameFocus.requestFocus();keyboard?.show()}
                    !valid->{validation="Choose a unique folder name.";nameFocus.requestFocus();keyboard?.show()}
                    !m.readable->{validation=m.error?:"Notebook unavailable. Try again."}
                    m.busy->{validation="Please wait for the notebook to finish, then tap Save again."}
                    else->{
                        validation=null;clearIme()
                        val request=arrayListOf(name.trim(),color.toString(),icon.toString(),description.trim(),cover.toString())
                        pending=request
                        m.createFolder(request[0],request[1].toInt(),request[2].toInt(),request[3],request[4].toInt())
                        pending=ArrayList(request).apply{add(m.lastMutation?.sequence?.toString().orEmpty())}
                    }
                }
            },contentAlignment=Alignment.Center){
            Row(Modifier.fillMaxWidth().heightIn(min=s.saveFaceHeight).testTag("save-folder-face")
                .expActionFace(s,true,savePressed).padding(horizontal=s.d(29),vertical=4.dp),
                verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=if(s.compact)Arrangement.Center else Arrangement.SpaceBetween){
                if(!s.compact)ExpArt(s,"expand_save_sprig_left",Modifier.size(s.d(57),minOf(s.d(39),18.dp)),ContentScale.Fit)
                Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    if(pending!=null)CircularProgressIndicator(Modifier.size(17.dp),color=s.selectedText,strokeWidth=2.dp)
                    else ExpandedIcon(ExpandedGlyph.Tick,s.selectedText,Modifier.size(19.dp).testTag("save-folder-glyph"))
                    Text(if(pending!=null)"Saving…" else "Save Folder",color=s.selectedText,
                        fontFamily=FontFamily.Serif,fontWeight=FontWeight.SemiBold,fontSize=maxOf(14f,s.t(28).value).sp)
                }
                if(!s.compact)ExpArt(s,"expand_save_sprig_right",Modifier.size(s.d(57),minOf(s.d(39),18.dp)),ContentScale.Fit)
            }
        }
    }
    }
}
private fun Modifier.alignForCounter()=this.fillMaxWidth().padding(top=2.dp)
private fun expAttachmentSize(size:Long):String=when{size<1024L->"$size B";size<1024L*1024->(size/1024L).toString()+" KB";else->String.format(java.util.Locale.getDefault(),"%.1f MB",size/(1024.0*1024.0))}
private fun expTime(stamp:Long)=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(Date(stamp))
@Composable
private fun ExpNoteRow(base:ExpandedStyle,n:Note,snap:NotebookSnapshot,m:NotesModel,onOpen:()->Unit,index:Int,pinAction:Boolean?=null,collectionStyle:Boolean=false,searchStyle:Boolean=false){
    val s=noteExpandedStyle(base,m,n)
    var menu by remember{mutableStateOf(false)}
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)).expPlate(s,false,23).clickable(role=Role.Button,onClick=onOpen).semantics{contentDescription="Note "+n.displayTitle}.padding(s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
        ExpNoteArtwork(s,n,Modifier.size(s.d(if(collectionStyle)186 else 177),s.d(if(searchStyle)100 else 112)).clip(RoundedCornerShape(s.d(16))))
        Column(Modifier.weight(1f)){
            ExpText(s,n.displayTitle,27,true,color=s.pen,bold=true,max=1)
            val excerpt=remember(n.body,n.richVersion,n.checklist){expandedNoteExcerpt(n)}
            ExpText(s,excerpt,21,color=if(n.penColor!=null)s.pen else s.muted,max=2)
            val tags=snap.tags.filter{it.id in n.tags}
            val tagChips:@Composable RowScope.()->Unit={tags.take(2).forEach{tag->ExpText(s,tag.name,18,color=s.ink,max=1,modifier=Modifier.weight(1f,fill=false).clip(RoundedCornerShape(s.d(12))).background(s.gold.copy(alpha=.13f)).padding(horizontal=s.d(8),vertical=s.d(2)))};if(tags.size>2)ExpText(s,"+"+(tags.size-2),18,color=s.gold,max=1)}
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(8))){
                ExpandedIcon(if(searchStyle)ExpandedGlyph.Folder else ExpandedGlyph.Note,s.gold,Modifier.size(s.d(23)))
                val today=Calendar.getInstance();val noteDate=Calendar.getInstance().apply{timeInMillis=n.updated}
                val dayLabel=if(today.get(Calendar.YEAR)==noteDate.get(Calendar.YEAR)&&today.get(Calendar.DAY_OF_YEAR)==noteDate.get(Calendar.DAY_OF_YEAR))"Today" else DateFormat.getDateInstance(DateFormat.SHORT).format(Date(n.updated))
                ExpText(s,if(searchStyle)(snap.folders.firstOrNull{it.id==n.folderId}?.name?:"Notes")+" · "+dayLabel else dayLabel,18,color=s.muted,max=1)
                if(collectionStyle&&!s.compact)tagChips()
            }
            if(!searchStyle&&tags.isNotEmpty()&&(!collectionStyle||s.compact))Row(horizontalArrangement=Arrangement.spacedBy(s.d(6)),verticalAlignment=Alignment.CenterVertically,content=tagChips)
        }
        Row(Modifier.align(Alignment.Top).padding(top=s.d(6)),horizontalArrangement=Arrangement.spacedBy(s.d(18)),verticalAlignment=Alignment.CenterVertically){
            val controlsPin=pinAction?:n.pinned
            val checked=if(controlsPin)n.pinned else n.favorite
            if(!collectionStyle&&(!searchStyle||n.pinned||n.favorite))ExpandedIcon(if(controlsPin){if(checked)ExpandedGlyph.PinFilled else ExpandedGlyph.Pin}else{if(checked)ExpandedGlyph.StarFilled else ExpandedGlyph.Star},if(checked)s.gold else s.muted,Modifier.size(s.d(34)).clickable(enabled=m.readable&&!m.busy){if(controlsPin)m.setNoteMetadata(n.id,pinned=!n.pinned)else m.setNoteMetadata(n.id,favorite=!n.favorite)}.semantics{selected=checked;contentDescription=if(controlsPin){if(checked)"Unpin" else "Pin"}else{if(checked)"Remove favorite" else "Add favorite"}})
            Box{
                ExpandedIcon(ExpandedGlyph.Dots,s.ink,Modifier.size(s.d(36)).clickable{menu=true}.semantics{contentDescription="Note options"})
                ExpDropdown(s,menu,{menu=false}){
                    ExpMenuAction(s,if(n.pinned)"Unpin" else "Pin",if(n.pinned)ExpandedGlyph.PinFilled else ExpandedGlyph.Pin,enabled=!m.busy){m.setNoteMetadata(n.id,pinned=!n.pinned);menu=false}
                    ExpMenuAction(s,if(n.favorite)"Remove favorite" else "Favorite",if(n.favorite)ExpandedGlyph.StarFilled else ExpandedGlyph.Star,enabled=!m.busy){m.setNoteMetadata(n.id,favorite=!n.favorite);menu=false}
                    ExpMenuAction(s,if(n.archived)"Restore from archive" else "Archive",ExpandedGlyph.Archive,enabled=!m.busy){m.setNoteMetadata(n.id,archived=!n.archived);menu=false}
                    ExpMenuAction(s,"Edit note",ExpandedGlyph.Pencil){menu=false;m.open(n)}
                }
            }
        }
    }
}
/** Save the actual visible list anchor per query/filter. A pending async
 * projection deliberately renders no stale cards, so its short header must
 * not overwrite the saved scroll position when returning from Note Detail. */
@Composable
internal fun rememberProjectionScroll(scopeKey:String,expectedCount:Int?):LazyListState{
    val state=rememberLazyListState()
    var savedKey by rememberSaveable{mutableStateOf(scopeKey)}
    var savedIndex by rememberSaveable{mutableIntStateOf(0)}
    var savedOffset by rememberSaveable{mutableIntStateOf(0)}
    val latestReady by rememberUpdatedState(expectedCount!=null)
    val latestKey by rememberUpdatedState(scopeKey)
    LaunchedEffect(scopeKey,expectedCount){
        if(savedKey!=scopeKey){
            savedKey=scopeKey;savedIndex=0;savedOffset=0
        }
        val count=expectedCount?:return@LaunchedEffect
        // A frame callback alone precedes layout and can still expose the
        // shorter pending list. Restore only after the actual lazy measure
        // reports the complete matching card set.
        snapshotFlow{state.layoutInfo.totalItemsCount}.first{it==count}
        if(count>0)state.scrollToItem(savedIndex.coerceIn(0,count-1),savedOffset)
        snapshotFlow{state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset}.collect{(index,offset)->
            if(latestReady&&latestKey==savedKey){savedIndex=index;savedOffset=offset}
        }
    }
    return state
}
/** Match inputs isolate unrelated durable history from async UI result work. */
internal fun searchMatchingSnapshot(snapshot:NotebookSnapshot):NotebookSnapshot =
    if(snapshot.recentSearches.isEmpty())snapshot else snapshot.copy(recentSearches=emptyList())
@Composable
private fun ExpSearch(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit,modifier:Modifier){
    val query=m.query;val focus=androidx.compose.ui.platform.LocalFocusManager.current;val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current;val releaseSearchFocus={focus.clearFocus();keyboard?.hide();Unit};var filter by rememberSaveable{mutableIntStateOf(0)};var searchOptions by remember{mutableStateOf(false)};var titleSort by rememberSaveable{mutableStateOf(false)}
    // Saving a query updates recentSearches asynchronously. That is not a
    // change to the matching records, so it must not invalidate the same
    // query's ready results, blank the lazy list, or clamp the result anchor.
    val matchingInput=remember(snap.notes,snap.folders,snap.tags,snap.collections){searchMatchingSnapshot(snap)}
    data class SearchProjection(val query:String,val snapshot:NotebookSnapshot,val titleSort:Boolean,val result:NotebookSearchResult,val folderCounts:Map<String,Int>,val tagCounts:Map<String,Int>)
    val projection by produceState<SearchProjection?>(null,query,titleSort,matchingInput){
        value=null
        if(query.isNotBlank())delay(60)
        value=withContext(Dispatchers.Default){
            val raw=searchNotebook(matchingInput,query)
            val sorted=if(titleSort)raw.copy(notes=raw.notes.sortedBy{it.displayTitle.lowercase()},folders=raw.folders.sortedBy{it.name.lowercase()},
                tags=raw.tags.sortedBy{it.name.lowercase()},collections=raw.collections.sortedBy{it.name.lowercase()})else raw
            val folders=matchingInput.notes.asSequence().filterNot{it.archived}.mapNotNull{it.folderId}.groupingBy{it}.eachCount()
            val tags=matchingInput.notes.asSequence().filterNot{it.archived}.flatMap{it.tags.asSequence()}.groupingBy{it}.eachCount()
            SearchProjection(query,matchingInput,titleSort,sorted,folders,tags)
        }
    }
    val ready=projection?.takeIf{it.query==query&&it.snapshot==matchingInput&&it.titleSort==titleSort}
    val result=ready?.result
    val notes=if(filter==0||filter==1)result?.notes.orEmpty()else emptyList()
    val folders=if(filter==2||(filter==0&&query.isNotBlank()))result?.folders.orEmpty()else emptyList()
    val tags=if(filter==3||(filter==0&&query.isNotBlank()))result?.tags.orEmpty()else emptyList()
    val collections=if(filter==4||(filter==0&&query.isNotBlank()))result?.collections.orEmpty()else emptyList()
    val folderCounts=ready?.folderCounts.orEmpty()
    val tagCounts=ready?.tagCounts.orEmpty()
    val resultCount=notes.size+folders.size+tags.size+collections.size
    val resultScroll=rememberProjectionScroll("$filter:$titleSort:"+query.length+":"+query,
        if(result!=null)3+resultCount.coerceAtLeast(1)else null)
    var explicitSubmit by rememberSaveable{mutableStateOf<String?>(null)}
    val imeOpen=WindowInsets.ime.getBottom(LocalDensity.current)>0
    val submit={
        if(query.isNotBlank()){
            m.recordSearch(query.trim())
            explicitSubmit=query
        }
        releaseSearchFocus()
    }
    // Typing preserves the approved header and live results. An explicit
    // submit may reveal the actual result below it only when the first row
    // is not already substantially visible after the IME has closed.
    LaunchedEffect(explicitSubmit,ready?.query,resultCount,filter,imeOpen){
        val submitted=explicitSubmit?:return@LaunchedEffect
        if(submitted!=query){explicitSubmit=null;return@LaunchedEffect}
        if(ready==null||imeOpen)return@LaunchedEffect
        snapshotFlow{resultScroll.layoutInfo.totalItemsCount}.first{it==3+resultCount.coerceAtLeast(1)}
        // The restoration coroutine and viewport measurement must settle
        // before deciding whether the result is genuinely visible.
        withFrameNanos{}
        withFrameNanos{}
        val layout=resultScroll.layoutInfo
        val first=layout.visibleItemsInfo.firstOrNull{it.index==2}
        val visible=first?.let{(minOf(it.offset+it.size,layout.viewportEndOffset)-maxOf(it.offset,layout.viewportStartOffset)).coerceAtLeast(0)}?:0
        if(first==null||visible<first.size*.65f)resultScroll.animateScrollToItem(1)
        explicitSubmit=null
    }
    LazyColumn(modifier=modifier,state=resultScroll){
        item("search-header"){Column{
            ExpHeader(s,"Search","Find notes, folders, tags and more.",onBack,titleSize=65,titleWidth=510,titleIndent=38){ExpCircle(s,"Filter results",ExpandedGlyph.Adjust){releaseSearchFocus();searchOptions=true}}
            Spacer(Modifier.height(s.d(16)))
            Row(Modifier.fillMaxWidth().heightIn(min=s.target(96)).testTag("search-pill").expChrome(s,ExpFinish.Chip).padding(horizontal=s.d(35)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
                ExpandedIcon(ExpandedGlyph.Search,s.ink,Modifier.size(s.d(43)))
                BasicTextField(query,{m.query=it},Modifier.weight(1f).testTag("search-input"),singleLine=true,textStyle=TextStyle(fontSize=s.t(28),color=s.ink),cursorBrush=SolidColor(s.gold),keyboardOptions=KeyboardOptions(imeAction=ImeAction.Search),keyboardActions=KeyboardActions(onSearch={submit()}),decorationBox={inner->Box{if(query.isEmpty())ExpText(s,"Search your notes...",27,color=s.muted);inner()}})
                Box(Modifier.size(maxOf(s.d(58),48.dp)).testTag("search-submit").clickable(role=Role.Button){submit()}.semantics{contentDescription="Search"},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.Scan,s.ink,Modifier.size(s.d(45)))}
            }
            Spacer(Modifier.height(s.d(30)))
            val labels=listOf("All","Notes","Folders","Tags","Collections")
            val glyphs=listOf(null,ExpandedGlyph.Note,ExpandedGlyph.Folder,ExpandedGlyph.Tag,ExpandedGlyph.Collection)
            val weights=listOf(.68f,.96f,1.12f,.90f,1.40f)
            Column(Modifier.fillMaxWidth().testTag("search-pills"),verticalArrangement=Arrangement.spacedBy(if(s.compact)6.dp else 0.dp)){
                labels.indices.toList().chunked(if(s.compact)3 else 5).forEach{indices->
                    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(8))){
                        indices.forEach{i->val label=labels[i]
                            Row(Modifier.weight(if(s.compact)1f else weights[i]).heightIn(min=s.target(70)).testTag("search-filter-"+label.lowercase()).expChrome(s,if(i==filter)ExpFinish.Selected else ExpFinish.Chip).clickable(role=Role.Button){filter=i}.semantics{selected=i==filter}.padding(horizontal=s.d(5)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(6),Alignment.CenterHorizontally)){
                                glyphs[i]?.let{ExpandedIcon(it,if(i==filter)s.selectedText else s.ink,Modifier.size(s.d(29)))}
                                ExpText(s,label,22,color=if(i==filter)s.selectedText else s.ink,max=if(s.compact)2 else 1)
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(s.d(36)))
            ExpSection(s,"Recent Searches",ExpandedGlyph.Clock,"Clear","search-clear-history",actionEnabled=snap.recentSearches.isNotEmpty()&&!m.busy){m.clearSearches()}
            Spacer(Modifier.height(s.d(15)))
            if(snap.recentSearches.isEmpty())ExpText(s,"No recent searches",24,color=s.muted)else
                Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(s.d(10))){
                    snap.recentSearches.take(8).forEach{term->ExpButton(s,term,ExpandedGlyph.Search){m.query=term;m.recordSearch(term)}}
                }
        }}
        item("search-results-heading"){Column(Modifier.testTag(if(result==null)"search-results-loading" else "search-results-ready")){
            Spacer(Modifier.height(s.d(38)))
            ExpSection(s,if(result==null)"Searching…" else "Results ("+(notes.size+folders.size+tags.size+collections.size)+")",ExpandedGlyph.Note)
            Spacer(Modifier.height(s.d(12)))
        }}
        itemsIndexed(notes,key={_,n->"search-note-"+n.id}){i,n->
            Column(Modifier.fillMaxWidth().drawBehind{drawLine(s.gold,Offset(s.d(6).toPx(),0f),Offset(s.d(6).toPx(),size.height),s.d(1).toPx())}.padding(start=s.d(36))){
                ExpNoteRow(s,n,snap,m,{if(query.isNotBlank())m.recordSearch(query.trim());releaseSearchFocus();onNavigate(ExpandedDestination.Detail(n.id))},i,searchStyle=true)
            }
        }
        items(folders,key={"search-folder-"+it.id}){f->ExpSimpleRow(s,f.name,"${folderCounts[f.id]?:0} notes",ExpandedGlyph.Folder,tag="search-folder-"+f.id){releaseSearchFocus();onRoot("folder:"+f.id)}}
        items(tags,key={"search-tag-"+it.id}){t->ExpSimpleRow(s,t.name,"${tagCounts[t.id]?:0} notes",ExpandedGlyph.Tag){releaseSearchFocus();onNavigate(ExpandedDestination.Collection("tag:"+t.id))}}
        items(collections,key={"search-collection-"+it.id}){c->ExpSimpleRow(s,c.name,c.description,ExpandedGlyph.Collection){releaseSearchFocus();onNavigate(if(c.id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(c.id))}}
        if(result!=null&&notes.isEmpty()&&folders.isEmpty()&&tags.isEmpty()&&collections.isEmpty())item("search-empty"){ExpText(s,"No matching results.",26,color=s.muted)}
        item("search-tail"){Spacer(Modifier.height(s.d(166)))}
    }
    if(searchOptions)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={searchOptions=false},title={ExpOverlayHeading(s,"Search options",ExpandedGlyph.Filter)},text={Column{
        listOf("All" to ExpandedGlyph.Search,"Notes" to ExpandedGlyph.Note,"Folders" to ExpandedGlyph.Folder,"Tags" to ExpandedGlyph.Tag,"Collections" to ExpandedGlyph.Collection).forEachIndexed{i,(label,glyph)->
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).selectable(filter==i,role=Role.RadioButton,onClick={filter=i}),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                RadioButton(filter==i,onClick=null);ExpandedIcon(glyph,s.gold,Modifier.size(22.dp));Text(label,color=s.ink)
            }
        }
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).toggleable(titleSort,role=Role.Checkbox,onValueChange={titleSort=it}),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            Checkbox(titleSort,onCheckedChange=null);ExpandedIcon(ExpandedGlyph.Sort,s.gold,Modifier.size(22.dp));Text("Sort notes by title",color=s.ink)
        }
    }},confirmButton={ExpOverlayAction(s,"Done",ExpandedGlyph.Tick){searchOptions=false}})}
@Composable
private fun ExpSimpleRow(s:ExpandedStyle,title:String,subtitle:String,icon:ExpandedGlyph,thumb:Int=0,tag:String="",enabled:Boolean=true,onClick:()->Unit){
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(12)).heightIn(min=48.dp).expPlate(s,false,24).then(if(tag.isBlank())Modifier else Modifier.testTag(tag)).clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(s.d(14)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
        if(thumb>0)ExpArt(s,"expand_thumb_"+(thumb-1),Modifier.size(s.d(179),s.d(106)).clip(RoundedCornerShape(s.d(12))),ContentScale.Crop)
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(38)))
        Column(Modifier.weight(1f)){ExpText(s,title,31,true,bold=true);ExpText(s,subtitle,22,color=s.muted,max=2)}
        ExpText(s,"›",43,color=s.gold)
    }
}
@Composable
private fun ExpSmartCard(s:ExpandedStyle,title:String,description:String,count:Int,glyph:ExpandedGlyph,art:Int,tag:String,smartArt:String?=null,onClick:()->Unit){
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)).then(if(s.compact)Modifier.heightIn(min=s.target(122))else Modifier.height(s.d(122))).expPlate(s,false,22).testTag(tag).clickable(role=Role.Button,onClick=onClick).padding(s.d(10)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
        ExpArt(s,if(smartArt!=null)"expand_smart_"+smartArt else "expand_thumb_"+art,Modifier.size(s.d(176),s.d(104)).clip(RoundedCornerShape(s.d(15))),ContentScale.Crop)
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
    var adding by remember{mutableStateOf(false)};var editing by remember{mutableStateOf(false)};var manageTags by remember{mutableStateOf(false)};var manageCollections by remember{mutableStateOf(false)};var editingTag by remember{mutableStateOf<NoteTag?>(null)};var selectedCollection by remember{mutableStateOf<NoteCollection?>(null)};var removingTag by remember{mutableStateOf<NoteTag?>(null)};var removingCollection by remember{mutableStateOf<NoteCollection?>(null)};var removeTagPending by remember{mutableStateOf(false)};var removeCollectionPending by remember{mutableStateOf(false)}
    LaunchedEffect(m.busy,snap.tags,removeTagPending){if(removeTagPending&&!m.busy){if(snap.tags.none{it.id==removingTag?.id})removingTag=null;removeTagPending=false}}
    LaunchedEffect(m.busy,snap.collections,removeCollectionPending){if(removeCollectionPending&&!m.busy){if(snap.collections.none{it.id==removingCollection?.id})removingCollection=null;removeCollectionPending=false}}
    var highlightedTag by rememberSaveable{mutableStateOf<String?>(null)}
    ExpHeader(s,"Tags & Smart Collections","Organise with tags and automatic collections.",onBack,titleSize=44,titleWidth=810,titleIndent=24){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s){onNavigate(ExpandedDestination.Notifications)}}
    Spacer(Modifier.height(s.d(36)))
    ExpSection(s,"My Tags (${snap.tags.size})",ExpandedGlyph.Tag,"Manage →","manage-tags"){manageTags=true}
    Spacer(Modifier.height(s.d(10)))
    Column(Modifier.fillMaxWidth().testTag("tags-grid")){
        val tiles:List<NoteTag?> = snap.tags.map{it}+listOf(null)
        val tagColumns=if(s.compact)2 else 4
        tiles.chunked(tagColumns).forEach{chunk->Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)),horizontalArrangement=Arrangement.spacedBy(s.d(11))){
            chunk.forEach{tag->
                if(tag==null)ExpButton(s,"Add Tag",ExpandedGlyph.Add,modifier=Modifier.weight(1f).testTag("add-tag")){editingTag=null;adding=true}
                else{
                    val tint=expColors[tag.color.coerceIn(0,6)]
                    Row(Modifier.weight(1f).heightIn(min=s.target(68)).clip(RoundedCornerShape(s.d(35))).background(if(highlightedTag==tag.id)s.selected else tint.copy(alpha=if(s.dark).43f else .37f)).border(s.d(1),tint,RoundedCornerShape(s.d(35))).testTag("tag-chip-"+tag.id).clickable{highlightedTag=tag.id;onNavigate(ExpandedDestination.Collection("tag:"+tag.id))}.semantics{selected=highlightedTag==tag.id}.padding(horizontal=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(6),Alignment.CenterHorizontally)){
                        ExpandedIcon(ExpandedGlyph.Tag,s.ink,Modifier.size(s.d(27)));ExpText(s,tag.name,23,max=1)
                    }
                }
            };repeat(tagColumns-chunk.size){Spacer(Modifier.weight(1f))}
        }}
    }
    Spacer(Modifier.height(s.d(42)))
    ExpSection(s,"Smart Collections",ExpandedGlyph.Collection,"Manage →","manage-collections"){manageCollections=true}
    Spacer(Modifier.height(s.d(6)))
    expSmart.forEachIndexed{i,(id,title,desc)->
        val art=if(s.dark)listOf(0,5,3,2)[i] else listOf(5,6,0,2)[i]
        ExpSmartCard(s,title,desc,collectionNotes(snap,id).size,listOf(ExpandedGlyph.CalendarCheck,ExpandedGlyph.Star,ExpandedGlyph.Clock,ExpandedGlyph.Archive)[i],art,"collection-"+id,smartArt=id){onNavigate(if(id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(id))}
    }
    snap.collections.forEach{c->ExpSmartCard(s,c.name,c.description,collectionNotes(snap,c.id).size,ExpandedGlyph.Collection,0,"collection-"+c.id){onNavigate(ExpandedDestination.Collection(c.id))}}
    if(adding)ExpTagDialog(s,m,snap,editingTag){adding=false;editingTag=null}
    if(editing)ExpCollectionDialog(s,m,snap,selectedCollection){editing=false;selectedCollection=null}
    if(manageTags)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={manageTags=false},title={ExpOverlayHeading(s,"Manage Tags",ExpandedGlyph.Tag)},text={Column(Modifier.verticalScroll(rememberScrollState())){
        snap.tags.forEach{t->ExpManagementRow(s,t.name,ExpandedGlyph.Tag,expColors[t.color.coerceIn(0,6)]){
            ExpOverlayAction(s,"Edit",ExpandedGlyph.Pencil,Modifier.testTag("edit-tag-"+t.id),primary=false){editingTag=t;manageTags=false;adding=true}
            ExpOverlayAction(s,"Delete",ExpandedGlyph.Trash,Modifier.testTag("delete-tag-"+t.id),primary=false,destructive=true){removingTag=t}
        }}
        ExpOverlayAction(s,"Add Tag",ExpandedGlyph.Add){editingTag=null;manageTags=false;adding=true}
    }},confirmButton={ExpOverlayAction(s,"Done",ExpandedGlyph.Tick){manageTags=false}})
    if(manageCollections)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={manageCollections=false},title={ExpOverlayHeading(s,"Manage Collections",ExpandedGlyph.Collection)},text={Column(Modifier.verticalScroll(rememberScrollState())){
        snap.collections.forEach{c->ExpManagementRow(s,c.name,ExpandedGlyph.Collection){
            ExpOverlayAction(s,"Edit",ExpandedGlyph.Pencil,Modifier.testTag("edit-collection-"+c.id),primary=false){selectedCollection=c;manageCollections=false;editing=true}
            ExpOverlayAction(s,"Delete",ExpandedGlyph.Trash,Modifier.testTag("delete-collection-"+c.id),primary=false,destructive=true){removingCollection=c}
        }}
        ExpOverlayAction(s,"Add Collection",ExpandedGlyph.Collection,Modifier.testTag("add-collection")){selectedCollection=null;manageCollections=false;editing=true}
    }},confirmButton={ExpOverlayAction(s,"Done",ExpandedGlyph.Tick){manageCollections=false}})
    removingTag?.let{t->AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(!removeTagPending)removingTag=null},title={ExpOverlayHeading(s,"Delete tag?",ExpandedGlyph.Trash)},text={Text("Remove “"+t.name+"” from tags, notes and collection rules. Notes are kept.")},confirmButton={ExpOverlayAction(s,if(removeTagPending)"Removing…" else "Delete",ExpandedGlyph.Trash,Modifier.testTag("confirm-delete-tag"),enabled=m.readable&&!m.busy&&!removeTagPending,destructive=true){removeTagPending=true;m.deleteTag(t.id)}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=!removeTagPending){removingTag=null}})}
    removingCollection?.let{c->AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(!removeCollectionPending)removingCollection=null},title={ExpOverlayHeading(s,"Delete collection?",ExpandedGlyph.Trash)},text={Text("Remove “"+c.name+"”. Notes are kept.")},confirmButton={ExpOverlayAction(s,if(removeCollectionPending)"Removing…" else "Delete",ExpandedGlyph.Trash,Modifier.testTag("confirm-delete-collection"),enabled=m.readable&&!m.busy&&!removeCollectionPending,destructive=true){removeCollectionPending=true;m.deleteCollection(c.id)}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=!removeCollectionPending){removingCollection=null}})}
}
private data class TagSavePayload(val id:String?,val name:String,val colour:Int,val sequence:Long?=null){
    fun matches(tag:NoteTag)=tag.name==name&&tag.color==colour&&(id==null||tag.id==id)
}
private data class CollectionSavePayload(val id:String?,val name:String,val description:String,val tags:Set<String>,val requireAll:Boolean,val attachments:Boolean,val sequence:Long?=null){
    fun matches(collection:NoteCollection)=collection.name==name&&collection.description==description&&collection.tagIds.toSet()==tags&&collection.requireAll==requireAll&&collection.hasAttachments==attachments&&(id==null||collection.id==id)
}
@Composable
private fun ExpTagDialog(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,tag:NoteTag?,close:()->Unit){
    var name by remember{mutableStateOf(tag?.name.orEmpty())}
    var color by remember{mutableIntStateOf(tag?.color?:0)}
    var pending by remember{mutableStateOf<TagSavePayload?>(null)}
    var validation by remember{mutableStateOf<String?>(null)}
    val submitted=pending!=null
    LaunchedEffect(m.busy,snap.tags,pending,m.lastMutation){
        val request=pending
        if(request!=null&&!m.busy){
            val failed=m.lastMutation?.let{it.sequence==request.sequence&&it.state==NotesMutationState.FAILED}==true
            if(!failed&&snap.tags.any(request::matches))close()
            else validation=m.error?:"Tag was not saved. Your choices are still here."
            pending=null
        }
    }
    AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(!submitted)close()},title={ExpOverlayHeading(s,if(tag==null)"Add Tag" else "Edit Tag",if(tag==null)ExpandedGlyph.Add else ExpandedGlyph.Tag)},text={Column{
        ExpField(s,name,{if(pending==null){name=it.takeCompleteGraphemes(60);validation=null}},"Tag name",Modifier.testTag("tag-name"),enabled=!submitted)
        Spacer(Modifier.height(8.dp))
        ExpOverlayHeading(s,"Tag colour",ExpandedGlyph.Palette)
        expColors.indices.toList().chunked(4).forEach{choices->
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){
                choices.forEach{i->
                    Box(Modifier.size(48.dp).testTag("tag-color-"+i).clickable(enabled=!submitted,role=Role.Button){if(pending==null)color=i}
                        .semantics{contentDescription="Tag colour "+i;selected=color==i},contentAlignment=Alignment.Center){
                        Box(Modifier.size(31.dp).background(expColors[i],CircleShape).then(if(color==i)Modifier.border(2.dp,s.gold,CircleShape)else Modifier),contentAlignment=Alignment.Center){
                            if(color==i)ExpandedIcon(ExpandedGlyph.Tick,Color.White,Modifier.size(17.dp))
                        }
                    }
                }
            }
        }
        (validation?:m.error)?.let{Text(it,color=MaterialTheme.colorScheme.error,modifier=Modifier.testTag("tag-save-feedback").semantics{liveRegion=LiveRegionMode.Polite})}
    }},confirmButton={ExpOverlayAction(s,if(submitted)"Saving…" else "Save",ExpandedGlyph.Tick,Modifier.testTag("save-tag"),enabled=!submitted){
        when{
            name.isBlank()->validation="Enter a tag name."
            snap.tags.any{it.id!=tag?.id&&it.name.equals(name.trim(),true)}->validation="Choose a unique tag name."
            !m.readable||m.busy->validation=m.error?:"Notebook busy. Try again."
            else->{
                validation=null
                val request=TagSavePayload(tag?.id,name.trim(),color)
                pending=request
                if(request.id==null)m.createTag(request.name,request.colour)else m.updateTag(request.id,request.name,request.colour)
                pending=request.copy(sequence=m.lastMutation?.sequence)
            }
        }
    }},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=!submitted,action=close)})
}
@Composable
private fun ExpCollectionDialog(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,collection:NoteCollection?,close:()->Unit){
    var name by remember{mutableStateOf(collection?.name.orEmpty())}
    var description by remember{mutableStateOf(collection?.description.orEmpty())}
    var ids by remember{mutableStateOf(collection?.tagIds.orEmpty().toSet())}
    var all by remember{mutableStateOf(collection?.requireAll?:false)}
    var hasAttachments by remember{mutableStateOf(collection?.hasAttachments?:false)}
    var pending by remember{mutableStateOf<CollectionSavePayload?>(null)}
    var confirmRemove by remember{mutableStateOf(false)}
    var removePending by remember{mutableStateOf(false)}
    var validation by remember{mutableStateOf<String?>(null)}
    val submitted=pending!=null
    val editable=!submitted&&!removePending
    LaunchedEffect(m.busy,snap.collections,removePending){if(removePending&&!m.busy){if(snap.collections.none{it.id==collection?.id}){confirmRemove=false;close()}else validation=m.error?:"Collection was not removed.";removePending=false}}
    LaunchedEffect(m.busy,snap.collections,pending,m.lastMutation){
        val request=pending
        if(request!=null&&!m.busy){
            val failed=m.lastMutation?.let{it.sequence==request.sequence&&it.state==NotesMutationState.FAILED}==true
            if(!failed&&snap.collections.any(request::matches))close()
            else validation=m.error?:"Collection was not saved. Your choices are still here."
            pending=null
        }
    }
    AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(editable)close()},title={ExpOverlayHeading(s,if(collection==null)"Add Collection" else "Edit Collection",ExpandedGlyph.Collection)},text={Column(Modifier.verticalScroll(rememberScrollState())){
        ExpField(s,name,{if(pending==null&&!removePending){name=it.takeCompleteGraphemes(80);validation=null}},"Collection name",Modifier.testTag("collection-name"),enabled=editable)
        Spacer(Modifier.height(8.dp))
        ExpField(s,description,{if(pending==null&&!removePending)description=it.takeCompleteGraphemes(160)},"Description",Modifier.testTag("collection-description"),single=false,enabled=editable)
        Spacer(Modifier.height(8.dp))
        ExpOverlayHeading(s,"Matching tags",ExpandedGlyph.Tag)
        snap.tags.forEach{t->Row(Modifier.fillMaxWidth().heightIn(min=48.dp)
            .testTag("collection-tag-"+t.name).toggleable(value=t.id in ids,enabled=editable,role=Role.Checkbox,onValueChange={checked->if(pending==null&&!removePending)ids=if(checked)ids+t.id else ids-t.id}),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            Checkbox(t.id in ids,onCheckedChange=null,enabled=editable)
            ExpandedIcon(ExpandedGlyph.Tag,expColors[t.color.coerceIn(0,6)],Modifier.size(20.dp))
            Text(t.name,color=s.ink)
        }}
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("collection-require-all").toggleable(all,enabled=editable,role=Role.Checkbox,onValueChange={if(pending==null&&!removePending)all=it}),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            Checkbox(all,onCheckedChange=null,enabled=editable);ExpandedIcon(ExpandedGlyph.Filter,s.gold,Modifier.size(20.dp));Text("Require every selected tag",color=s.ink)
        }
        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("collection-has-attachments").toggleable(hasAttachments,enabled=editable,role=Role.Checkbox,onValueChange={if(pending==null&&!removePending)hasAttachments=it}),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            Checkbox(hasAttachments,onCheckedChange=null,enabled=editable);ExpandedIcon(ExpandedGlyph.Paperclip,s.gold,Modifier.size(20.dp));Text("Has attachments",color=s.ink)
        }
        if(collection!=null)ExpOverlayAction(s,"Delete collection",ExpandedGlyph.Trash,Modifier.testTag("delete-collection"),primary=false,enabled=editable,destructive=true){confirmRemove=true}
        (validation?:m.error)?.let{Text(it,color=MaterialTheme.colorScheme.error,modifier=Modifier.testTag("collection-save-feedback").semantics{liveRegion=LiveRegionMode.Polite})}
    }},confirmButton={ExpOverlayAction(s,if(submitted)"Saving…" else "Save",ExpandedGlyph.Tick,Modifier.testTag("save-collection"),enabled=editable){
        when{
            name.isBlank()->validation="Enter a collection name."
            snap.collections.any{it.id!=collection?.id&&it.name.equals(name.trim(),true)}->validation="Choose a unique collection name."
            !m.readable||m.busy->validation=m.error?:"Notebook busy. Try again."
            else->{
                validation=null
                val request=CollectionSavePayload(collection?.id,name.trim(),description.trim(),ids.toSet(),all,hasAttachments)
                pending=request
                m.saveCollection(request.id,request.name,request.description,request.tags.toList(),request.requireAll,request.attachments)
                pending=request.copy(sequence=m.lastMutation?.sequence)
            }
        }
    }},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=editable,action=close)})
    if(confirmRemove&&collection!=null)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(!removePending)confirmRemove=false},title={ExpOverlayHeading(s,"Delete collection?",ExpandedGlyph.Trash)},text={Text("The collection is removed. Notes are kept.")},confirmButton={ExpOverlayAction(s,if(removePending)"Removing…" else "Delete",ExpandedGlyph.Trash,Modifier.testTag("confirm-delete-collection"),enabled=m.readable&&!m.busy&&!removePending,destructive=true){removePending=true;m.deleteCollection(collection.id)}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=!removePending){confirmRemove=false}})
}
@Composable
private fun ExpCollection(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,modifier:Modifier){
    val custom=snap.collections.firstOrNull{it.id==id};val tag=snap.tags.firstOrNull{"tag:"+it.id==id}
    val smart=expSmart.firstOrNull{it.first==id};if(custom==null&&tag==null&&smart==null){Column(modifier){ExpHeader(s,"Collection unavailable","This collection or tag no longer exists.",onBack)};return};val title=custom?.name?:tag?.name?:smart?.second?:"Collection"
    val focus=androidx.compose.ui.platform.LocalFocusManager.current;val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    val notes=remember(snap,id,tag){if(tag!=null)snap.notes.filter{tag.id in it.tags&&!it.archived}.sortedByDescending{it.updated} else collectionNotes(snap,id)}
    var filter by rememberSaveable{mutableStateOf(false)};var sorting by remember{mutableStateOf(false)};var sortMode by rememberSaveable{mutableIntStateOf(0)};var grid by rememberSaveable{mutableStateOf(false)};var edit by remember{mutableStateOf(false)};var query by rememberSaveable{mutableStateOf("")}
    data class FilterProjection(val query:String,val notes:List<Note>,val sort:Int,val result:List<Note>)
    val projected by produceState<FilterProjection?>(null,notes,query,sortMode){
        value=null
        if(query.isNotBlank())delay(60)
        val found=withContext(Dispatchers.Default){notes.filter{query.isBlank()||it.displayTitle.contains(query,true)||searchableNoteText(it).contains(query,true)}.let{when(sortMode){1->it.sortedByDescending{n->n.updated};2->it.sortedBy{n->n.displayTitle.lowercase()};else->it}}}
        value=FilterProjection(query,notes,sortMode,found)
    }
    val ready=projected?.takeIf{it.query==query&&it.notes==notes&&it.sort==sortMode}
    val visible=ready?.result.orEmpty()
    val gridRows=remember(visible){visible.chunked(2)}
    val collectionScroll=rememberProjectionScroll("$sortMode:$grid:"+query.length+":"+query,
        if(ready!=null)2+(if(grid)gridRows.size else visible.size).coerceAtLeast(1)else null)
    LazyColumn(modifier=modifier,state=collectionScroll){
        item("collection-header"){Column(Modifier.testTag(if(ready==null)"collection-results-loading" else "collection-results-ready")){
            ExpHeader(s,title,custom?.description?:smart?.third?:"Notes with this tag.",onBack,titleSize=56,titleWidth=590,titleIndent=18,titleIcon=ExpandedGlyph.Collection,titleIconGap=39){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s){onNavigate(ExpandedDestination.Notifications)}}
            Spacer(Modifier.height(s.d(24)))
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(10)),verticalAlignment=Alignment.CenterVertically){
                ExpText(s,"${notes.size} Notes",23,modifier=Modifier.expPlate(s,false,25).padding(s.d(13)))
                val last=notes.maxOfOrNull{it.updated}
                if(last!=null){val now=Calendar.getInstance();val updated=Calendar.getInstance().apply{timeInMillis=last};val sameDay=now.get(Calendar.YEAR)==updated.get(Calendar.YEAR)&&now.get(Calendar.DAY_OF_YEAR)==updated.get(Calendar.DAY_OF_YEAR);ExpText(s,if(sameDay)"Updated Today" else "Updated "+DateFormat.getDateInstance(DateFormat.SHORT).format(Date(last)),21,max=1,modifier=Modifier.expPlate(s,false,25).padding(s.d(12)))}
                Spacer(Modifier.weight(1f));if(custom!=null)ExpButton(s,"Edit Collection",ExpandedGlyph.Pencil){edit=true}
            }
            Spacer(Modifier.height(s.d(18)))
            Row(Modifier.fillMaxWidth().testTag("collection-rules").expPlate(s,false,24).padding(s.d(20)),horizontalArrangement=Arrangement.spacedBy(s.d(18)),verticalAlignment=Alignment.CenterVertically){
                ExpandedIcon(ExpandedGlyph.Tag,s.gold,Modifier.size(s.d(42)));Column(Modifier.weight(1f)){ExpText(s,"Collection Type",23,bold=true);ExpText(s,"Smart Collection",24,true)}
                Box(Modifier.width(s.d(1)).height(s.d(55)).background(s.edge));ExpandedIcon(ExpandedGlyph.Bloom,s.gold,Modifier.size(s.d(35)));Column(Modifier.weight(1.5f)){ExpText(s,"Matching Rules",24,bold=true);ExpText(s,if(custom!=null)snap.tags.filter{it.id in custom.tagIds}.joinToString(if(custom.requireAll)" + " else " or "){it.name}.ifBlank{"All active notes"}+(if(custom.hasAttachments)" · Has attachments" else "")else smart?.third?:"Tag: "+tag?.name,21)}
            }
            Spacer(Modifier.height(s.d(24)))
            if(s.compact)ExpButton(s,"Add Note",ExpandedGlyph.Feather,true,Modifier.fillMaxWidth().testTag("collection-add-note"),enabled=m.readable&&!m.busy){m.openInCollection(id)}
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(12))){
                if(!s.compact)ExpButton(s,"Add Note",ExpandedGlyph.Feather,true,Modifier.weight(1f).testTag("collection-add-note"),enabled=m.readable&&!m.busy){m.openInCollection(id)}
                ExpButton(s,"Filter",ExpandedGlyph.Filter,filter,Modifier.weight(1f).testTag("collection-filter")){filter=!filter;if(!filter){query="";focus.clearFocus();keyboard?.hide()}}
                Box(Modifier.weight(1f)){ExpButton(s,"Sort",ExpandedGlyph.Sort,modifier=Modifier.fillMaxWidth().testTag("collection-sort")){sorting=true};ExpDropdown(s,sorting,{sorting=false}){ExpMenuAction(s,"Collection order",ExpandedGlyph.ListGlyph,selected=sortMode==0){sortMode=0;sorting=false};ExpMenuAction(s,"Recently updated",ExpandedGlyph.Clock,selected=sortMode==1){sortMode=1;sorting=false};ExpMenuAction(s,"Title",ExpandedGlyph.Note,selected=sortMode==2){sortMode=2;sorting=false}}}
            }
            if(filter)ExpField(s,query,{query=it},"Filter collection...",Modifier.testTag("collection-filter-input"))
            Spacer(Modifier.height(s.d(15)))
            Row(Modifier.fillMaxWidth().padding(vertical=s.d(18)),verticalAlignment=Alignment.CenterVertically){ExpText(s,"Notes in this Collection",32,true,bold=true,modifier=Modifier.weight(1f));Row(horizontalArrangement=Arrangement.spacedBy(s.d(5))){Box(Modifier.size(s.d(72),s.d(47)).expChrome(s,if(!grid)ExpFinish.Selected else ExpFinish.Chip).clickable{grid=false}.testTag("collection-list").semantics{contentDescription="List view";selected=!grid},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.ListGlyph,if(!grid)s.selectedText else s.ink,Modifier.size(s.d(28)))};Box(Modifier.size(s.d(55),s.d(47)).testTag("collection-grid").expChrome(s,if(grid)ExpFinish.Selected else ExpFinish.Chip).clickable{grid=true}.semantics{contentDescription="Grid view";selected=grid},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.More,if(grid)s.selectedText else s.ink,Modifier.size(s.d(25)))}}}
        }}
        if(grid){
            items(gridRows,key={"collection-grid-"+it.first().id}){list->
                Row(horizontalArrangement=Arrangement.spacedBy(s.d(8))){list.forEach{n->
                    val noteStyle=noteExpandedStyle(s,m,n)
                    Column(Modifier.weight(1f).expPlate(noteStyle,false,20).clickable{onNavigate(ExpandedDestination.Detail(n.id))}.padding(s.d(12))){
                        ExpNoteArtwork(noteStyle,n,Modifier.fillMaxWidth().height(s.d(105)))
                        ExpText(noteStyle,n.displayTitle,27,true,color=noteStyle.pen,max=2)
                        ExpText(noteStyle,remember(n.body,n.richVersion,n.checklist){expandedNoteExcerpt(n)},22,color=if(n.penColor!=null)noteStyle.pen else noteStyle.ink,max=2)
                    }
                };if(list.size==1)Spacer(Modifier.weight(1f))}
            }
        }else itemsIndexed(visible,key={_,n->"collection-note-"+n.id}){i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i,collectionStyle=true)}
        if(visible.isEmpty())item("collection-empty"){ExpText(s,if(ready==null)"Filtering…" else "No notes in this collection yet.",24,color=s.muted)}
        item("collection-tail"){Spacer(Modifier.height(s.d(166)))}
    }
    if(edit)ExpCollectionDialog(s,m,snap,custom){edit=false}
}
@Composable
private fun ExpCountHeading(s:ExpandedStyle,title:String,count:Int,glyph:ExpandedGlyph){
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(16)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(10))){
        ExpandedIcon(glyph,s.gold,Modifier.size(s.d(37)));ExpText(s,title,34,true,bold=true);Box(Modifier.weight(1f).height(s.d(1)).background(s.edge.copy(alpha=.5f)));ExpText(s,"$count Notes",23,color=s.muted)
    }
}
@Composable
private fun ExpFavorites(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,filter:Int,onFilter:(Int)->Unit,modifier:Modifier){
    var sort by rememberSaveable{mutableStateOf(false)};var menu by remember{mutableStateOf(false)}
    val sortButton:@Composable ()->Unit={
        Box{ExpButton(s,"Sort",ExpandedGlyph.Sort){menu=true};ExpDropdown(s,menu,{menu=false}){ExpMenuAction(s,"Recent",ExpandedGlyph.Clock,selected=!sort){sort=false;menu=false};ExpMenuAction(s,"Name",ExpandedGlyph.Note,selected=sort){sort=true;menu=false}}}
    }
    val notes=remember(snap.notes,sort){snap.notes.filter{!it.archived}.let{if(sort)it.sortedBy{n->n.displayTitle.lowercase()}else it.sortedByDescending{n->n.updated}}}
    val pinned=remember(notes,filter){if(filter==0)notes.filter{it.pinned}else emptyList()}
    val favorites=remember(notes,filter){if(filter!=2)notes.filter{it.favorite&&(filter!=0||!it.pinned)}else emptyList()}
    val all=remember(notes,filter){if(filter==2)notes.filter{it.pinned||it.favorite}else emptyList()}
    val favoritesCount=2+when(filter){0->2+pinned.size.coerceAtLeast(1)+favorites.size.coerceAtLeast(1);1->1+favorites.size.coerceAtLeast(1);else->1+all.size.coerceAtLeast(1)}
    val favoritesScroll=rememberProjectionScroll("$filter:$sort",favoritesCount)
    LazyColumn(modifier=modifier,state=favoritesScroll){
        item("favorites-header"){Column{
            ExpHeader(s,"Pinned & Favorite Notes","Your most important and loved notes, in one place.",onBack,titleSize=45,titleWidth=750,titleIndent=10,titleIcon=ExpandedGlyph.Star){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)};ExpNotification(s){onNavigate(ExpandedDestination.Notifications)}}
            Spacer(Modifier.height(s.d(17)))
            Row(Modifier.fillMaxWidth().testTag("favorites-filter"),horizontalArrangement=Arrangement.spacedBy(s.d(8))){
                listOf("Pinned","Favorites","All").forEachIndexed{i,v->ExpButton(s,v,listOf(ExpandedGlyph.Pin,ExpandedGlyph.Star,ExpandedGlyph.More)[i],selected=filter==i,modifier=Modifier.weight(if(i==2).75f else 1f).testTag("favorites-filter-"+v.lowercase()).semantics{stateDescription=when(i){0->"Pinned first, grouped with favorites";1->"Favorites only";else->"All pinned or favorite notes"}}){onFilter(i)}}
                if(!s.compact)sortButton()
            }
            if(s.compact)Row(Modifier.fillMaxWidth().padding(top=6.dp),horizontalArrangement=Arrangement.End){sortButton()}
            Spacer(Modifier.height(s.d(12)))
        }}
        if(filter==0){
            item("pinned-heading"){ExpCountHeading(s,"Pinned Notes",pinned.size,ExpandedGlyph.PinFilled)}
            itemsIndexed(pinned,key={_,n->"pinned-"+n.id}){i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i,pinAction=true)}
            if(pinned.isEmpty())item("pinned-empty"){ExpText(s,"Pin notes to keep them here.",24,color=s.muted)}
        }
        if(filter!=2){
            item("favorites-heading"){ExpCountHeading(s,"Favorite Notes",favorites.size,ExpandedGlyph.Star)}
            itemsIndexed(favorites,key={_,n->"favorite-"+n.id}){i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i,pinAction=false)}
            if(favorites.isEmpty())item("favorites-empty"){ExpText(s,if(filter==0&&notes.any{it.favorite&&it.pinned})"Your starred notes are included above." else "No favorite notes yet.",24,color=s.muted)}
        }else{
            item("all-heading"){ExpCountHeading(s,"All Pinned & Starred",all.size,ExpandedGlyph.Star)}
            itemsIndexed(all,key={_,n->"both-"+n.id}){i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)}
            if(all.isEmpty())item("both-empty"){ExpText(s,"Pin or favorite a note to keep it here.",24,color=s.muted)}
        }
        item("favorites-tail"){Spacer(Modifier.height(s.d(166)))}
    }
}
@Composable
private fun ExpDetail(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val note=snap.notes.firstOrNull{it.id==id}
    if(note==null){ExpHeader(s,"Note Details","This note is no longer available.",onBack,fullReaderActionRow=true);return}
    var menu by remember{mutableStateOf(false)};var tags by remember{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    var tagPending by remember{mutableStateOf<Set<String>?>(null)}
    LaunchedEffect(m.busy,tagPending,note.tags){if(tagPending!=null&&!m.busy){if(note.tags.toSet()==tagPending)tags=false;tagPending=null}}
    ExpHeader(s,note.displayTitle,"",onBack,titleSize=47,titleWidth=488,titleIndent=10,titleColor=s.pen,fullReaderActionRow=true){
        ExpCircle(s,"Edit note",ExpandedGlyph.Pencil,"detail-edit"){m.open(note)}
        ExpCircle(s,"Share note",ExpandedGlyph.Share,"detail-share"){m.shareNote(id)}
        ExpCircle(s,if(note.favorite)"Remove favorite" else "Favorite",ExpandedGlyph.Star,"detail-favorite",enabled=!m.busy,active=note.favorite){m.setNoteMetadata(id,favorite=!note.favorite)}
        Box{ExpCircle(s,"Note options",ExpandedGlyph.Dots,"detail-options"){menu=true};ExpDropdown(s,menu,{menu=false}){
            ExpMenuAction(s,if(note.pinned)"Unpin" else "Pin",if(note.pinned)ExpandedGlyph.PinFilled else ExpandedGlyph.Pin,Modifier.testTag("detail-pin"),enabled=!m.busy){m.setNoteMetadata(id,pinned=!note.pinned);menu=false}
            ExpMenuAction(s,if(note.archived)"Restore" else "Archive",ExpandedGlyph.Archive,Modifier.testTag(if(note.archived)"detail-restore" else "detail-archive"),enabled=!m.busy){m.setNoteMetadata(id,archived=!note.archived);menu=false}
            ExpMenuAction(s,"Edit tags",ExpandedGlyph.Tag){tags=true;menu=false}
            ExpMenuAction(s,"Delete",ExpandedGlyph.Trash,Modifier.testTag("detail-delete"),enabled=!m.busy,destructive=true){m.requestPageNoteDelete(note,destructiveOwner);menu=false}
        }}
    }
    val selected=snap.tags.filter{it.id in note.tags}
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(s.d(10))){selected.forEachIndexed{i,t->ExpText(s,t.name,23,modifier=Modifier.heightIn(min=s.d(44)).expPlate(s,false,22).then(if(i==0)Modifier.testTag("detail-tags")else Modifier).clickable{tags=true}.padding(horizontal=s.d(16),vertical=s.d(7)))};if(selected.isEmpty())ExpButton(s,"Tags",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-tags")){tags=true}}
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
        ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(25)))
        ExpText(s,expTime(note.updated)+"  ·  "+expandedNoteWordCount(note)+" words",21,color=s.muted,modifier=Modifier.weight(1f))
    }
    // Explicit cover choices are visible on the actual detail, not assigned
    // by list-position. The old default detail remains exactly as accepted.
    if(note.artIndex!=null||note.paperCoverIndex!=null||note.customCover!=null){
        val index=note.artIndex
        val key=if(note.customCover!=null)"custom" else index.toString()
        val label=if(note.customCover!=null)"Your custom cover" else m.noteCatalog?.covers?.firstOrNull{it.index==index}?.title ?: "Selected cover"
        Row(Modifier.fillMaxWidth().padding(bottom=s.d(14)).expPlate(s,false,18).clickable(role=Role.Button,enabled=!m.busy){m.open(note)}
            .semantics{contentDescription="Note cover: $label. Edit note to change."}.testTag("detail-cover-$key").padding(s.d(9)),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(14))){
            ExpNoteArtwork(s,note,Modifier.size(s.d(188),s.d(110)).clip(RoundedCornerShape(s.d(14))),actualTag="detail-cover-art-$key")
            Column(Modifier.weight(1f)){ExpText(s,label,26,true,bold=true,max=2);ExpText(s,"Note cover · Edit",20,color=s.muted)}
            ExpandedIcon(ExpandedGlyph.Pencil,s.gold,Modifier.size(s.d(28)))
        }
    }
    Column(Modifier.fillMaxWidth().testTag("detail-body").expPlate(s,false,26).padding(s.d(24))){
        var headingIndex=0
        if(note.body.isBlank()&&!(note.richVersion==1&&note.runs.any{it.key=="callout"&&it.value=="true"}))ExpText(s,"This note has no body.",27,color=s.muted)
        else if(note.richVersion == 1) {
            val lines=remember(note.body,note.runs){projectReadOnlyRichLines(note.body,note.runs)}
            val numbers=WriterListCounter()
            lines.forEach { line ->
                val block=richLineStyles(line.runs,line.start,line.end)
                val level=block["indent"]?.toIntOrNull()?.coerceIn(0,4)?:0
                val kind=block["list"]
                val orderedNumber=numbers.next(if(kind=="numbered"||kind=="ordered")"numbered" else null,level)
                val heading=block["heading"]!=null
                if(heading&&headingIndex>0)Box(Modifier.fillMaxWidth().padding(start=s.d(54),top=s.d(5),bottom=s.d(3)).height(s.d(1)).background(s.edge.copy(alpha=.68f)))
                val glyph=if(heading)listOf(ExpandedGlyph.Feather,ExpandedGlyph.Book,ExpandedGlyph.Bloom)[headingIndex++%3]else null
                ExpRichDocumentLine(s,note,line.text,line.index,line.start,block,orderedNumber,m,line.runs,glyph,!heading&&headingIndex>0)
            }
        } else note.body.split("\n").forEachIndexed{lineIndex,line->
            val trimmed=line.trim()
            if(Regex("^#{1,6}\\s+").containsMatchIn(trimmed)){
                val sectionIcon=listOf(ExpandedGlyph.Feather,ExpandedGlyph.Book,ExpandedGlyph.Bloom)[headingIndex%3];headingIndex++
                Row(Modifier.fillMaxWidth().padding(top=s.d(13),bottom=s.d(8)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(16))){ExpandedIcon(sectionIcon,s.gold,Modifier.size(s.d(39)));ExpText(s,trimmed.trimStart('#').trim(),34,true,bold=true)}
            } else if(trimmed.startsWith("- [x] ",true)||trimmed.startsWith("- [ ] ")){
                Row(Modifier.padding(start=s.d(54),bottom=s.d(4)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9))){
                    val checked=trimmed[3].lowercaseChar()=='x'
                    Box(Modifier.size(s.d(32)).testTag("detail-check-"+lineIndex).toggleable(value=checked,enabled=!m.busy,role=Role.Checkbox,onValueChange={m.toggleChecklist(id,lineIndex,note)}).clip(RoundedCornerShape(s.d(5))).background(if(checked)s.selected else Color.Transparent).border(s.d(2),s.edge,RoundedCornerShape(s.d(5))),contentAlignment=Alignment.Center){if(checked)ExpandedIcon(ExpandedGlyph.Tick,s.selectedText,Modifier.size(s.d(23)))}
                    ExpRichText(s,trimmed.drop(6),22)
                }
            } else if(Regex("^\\d+[.)]\\s+").containsMatchIn(trimmed)){
                val number=trimmed.substringBefore(" ");Row(Modifier.padding(start=s.d(54),bottom=s.d(5)),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(s.d(10))){ExpText(s,number,24,color=s.gold);ExpRichText(s,trimmed.substringAfter(" "),22,modifier=Modifier.weight(1f))}
            } else if(trimmed.startsWith("- ")||trimmed.startsWith("* ")){
                Row(Modifier.padding(start=s.d(54),bottom=s.d(5)),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(s.d(10))){ExpText(s,"•",24,color=s.gold);ExpRichText(s,trimmed.drop(2),22,modifier=Modifier.weight(1f))}
            } else if(trimmed.startsWith(">")){
                Row(Modifier.fillMaxWidth().padding(top=s.d(13),bottom=s.d(8)).clip(RoundedCornerShape(s.d(14))).background(s.gold.copy(alpha=.10f)).border(s.d(1),s.edge,RoundedCornerShape(s.d(14))).padding(s.d(17)),horizontalArrangement=Arrangement.spacedBy(s.d(14)),verticalAlignment=Alignment.CenterVertically){ExpandedIcon(ExpandedGlyph.Draw,s.gold,Modifier.size(s.d(38)));ExpText(s,trimmed.removePrefix(">").trim(),26,true,modifier=Modifier.weight(1f))}
            } else if(trimmed.isNotEmpty()) ExpRichText(s,line,23,modifier=Modifier.padding(start=if(headingIndex>0)s.d(54)else 0.dp,bottom=s.d(7))) else Spacer(Modifier.height(s.d(14)))
        }
    }
    if(note.stickers.isNotEmpty()){
        Spacer(Modifier.height(12.dp));PaperNoteStickerSpace(note.stickers,GrapseePaperPalette(notesDarkTheme()),Modifier.fillMaxWidth())
    }
    Spacer(Modifier.height(s.d(24)));Box(Modifier.fillMaxWidth().height(s.d(1)).background(s.edge))
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(9)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpandedIcon(ExpandedGlyph.Paperclip,s.gold,Modifier.size(s.d(32)));ExpText(s,"Attachments",30,true,bold=true,modifier=Modifier.weight(1f));ExpText(s,"${note.attachments.size} files",23,color=s.muted)
    }
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(13))){
        note.attachments.take(3).forEach{a->val drawing=isDrawingNoteAttachment(a);Column(Modifier.weight(1f).heightIn(min=s.d(119)).expPlate(s,false,16).then(if(drawing)Modifier.testTag("detail-drawing-"+a.id).semantics{contentDescription="Open drawing "+a.name}else Modifier).clickable{onOpenAttachment(a)}.padding(s.d(14))){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){ExpandedIcon(if(drawing)ExpandedGlyph.Draw else if(a.mime.contains("csv",true)||a.name.endsWith(".csv",true))ExpandedGlyph.GridTable else ExpandedGlyph.Note,if(a.mime=="application/pdf"||a.name.endsWith(".pdf",true))Color(0xffc87a60)else if(a.mime.startsWith("text/"))Color(0xff8e9a61)else s.gold,Modifier.size(s.d(34)));Spacer(Modifier.weight(1f));Box(Modifier.size(48.dp).testTag("detail-attachment-remove-"+a.id).clickable(enabled=m.readable&&!m.busy,role=Role.Button){m.requestReaderRemoval(note,a,destructiveOwner,paper=false)}.semantics{contentDescription="Remove attachment "+a.name},contentAlignment=Alignment.Center){ExpText(s,"×",31,color=s.gold)}};ExpText(s,a.name,23,bold=true,max=2);if(drawing)ExpText(s,"Editable drawing",20,color=s.muted)else ExpText(s,expAttachmentSize(a.size),20,color=s.muted)
        }}
        if(note.attachments.size<3)Column(Modifier.weight(1f).heightIn(min=s.d(119)).expPlate(s,false,16).testTag("detail-add-attachment").clickable(enabled=m.readable&&!m.busy){onPickAttachment(id)}.padding(s.d(14)),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){ExpandedIcon(ExpandedGlyph.Add,s.gold,Modifier.size(s.d(34)));ExpText(s,"Add attachment",22,true)}
        repeat((2-note.attachments.size).coerceAtLeast(0)){Spacer(Modifier.weight(1f))}
    }
    if(note.attachments.size>=3)ExpButton(s,"Add attachment",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-add-attachment"),enabled=m.readable&&!m.busy){onPickAttachment(id)}
    note.attachments.drop(3).forEach{a->Row(verticalAlignment=Alignment.CenterVertically){Column(Modifier.weight(1f).then(if(isDrawingNoteAttachment(a))Modifier.testTag("detail-drawing-"+a.id).semantics{contentDescription="Open drawing "+a.name}else Modifier)){ExpSimpleRow(s,a.name,if(isDrawingNoteAttachment(a))"Editable drawing"else expAttachmentSize(a.size),if(isDrawingNoteAttachment(a))ExpandedGlyph.Draw else ExpandedGlyph.Note){onOpenAttachment(a)}};ExpButton(s,"Remove",modifier=Modifier.testTag("detail-attachment-remove-"+a.id)){m.requestReaderRemoval(note,a,destructiveOwner,paper=false)}}}
    m.readerRemovalFor(destructiveOwner,id)?.let{request->
        val pending=m.readerRemovalPending;val current=request.target.matches(m.snapshot())
        AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={m.dismissReaderRemoval(request)},title={ExpOverlayHeading(s,"Remove attachment?",ExpandedGlyph.Paperclip)},text={Column{Text(request.target.attachment.name);Text("This removes the attachment from this note. The original file is kept.");if((!current&&!pending)||m.readerRemovalError!=null)Text(m.readerRemovalError?:"The attachment or notebook changed. Cancel and review the file.",color=MaterialTheme.colorScheme.error)}},confirmButton={ExpOverlayAction(s,if(pending)"Removing…" else "Remove",ExpandedGlyph.Trash,Modifier.testTag("confirm-remove-attachment"),enabled=m.canConfirmReaderRemoval(request),destructive=true){m.confirmReaderRemoval(request)}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,Modifier.testTag("cancel-remove-attachment"),primary=false,enabled=!pending){m.dismissReaderRemoval(request)}})
    }
    if(tags){var chosen by remember{mutableStateOf(note.tags.toSet())};AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={if(tagPending==null)tags=false},title={ExpOverlayHeading(s,"Note tags",ExpandedGlyph.Tag)},text={Column(Modifier.verticalScroll(rememberScrollState())){snap.tags.forEach{t->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("note-tag-"+t.name).toggleable(t.id in chosen,enabled=tagPending==null,role=Role.Checkbox,onValueChange={if(tagPending==null)chosen=if(it)chosen+t.id else chosen-t.id}),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){Checkbox(t.id in chosen,onCheckedChange=null,enabled=tagPending==null);ExpandedIcon(ExpandedGlyph.Tag,expColors[t.color.coerceIn(0,6)],Modifier.size(22.dp));Text(t.name,color=s.ink)}};if(snap.tags.isEmpty())Text("Create tags in Tags & Smart Collections.")}},confirmButton={ExpOverlayAction(s,if(tagPending==null)"Save" else "Saving…",ExpandedGlyph.Tick,Modifier.testTag("save-note-tags"),enabled=m.readable&&!m.busy&&tagPending==null){if(chosen==note.tags.toSet())tags=false else {tagPending=chosen;m.setNoteMetadata(id,tags=chosen.toList())}}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false,enabled=tagPending==null){tags=false}})}
    m.pageNoteDeleteFor(destructiveOwner)?.let{request->
        val pending=m.pageNoteDeletePending;val current=m.notes.firstOrNull{it.id==request.note.id}==request.note
        AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={m.dismissPageNoteDelete(request)},title={ExpOverlayHeading(s,"Delete note?",ExpandedGlyph.Trash)},text={Column{Text("This moves the note to Recently deleted. You can restore it and its attachments there.");if(!current&&!pending)Text("This note changed. Cancel and review it again.",color=MaterialTheme.colorScheme.error);m.error?.let{Text(it,color=MaterialTheme.colorScheme.error)}}},confirmButton={ExpOverlayAction(s,if(pending)"Deleting…" else "Delete",ExpandedGlyph.Trash,Modifier.testTag("confirm-delete-note"),enabled=m.canConfirmPageNoteDelete(request),destructive=true){m.confirmPageNoteDelete(request)}},dismissButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,Modifier.testTag("cancel-delete-note"),primary=false,enabled=!pending){m.dismissPageNoteDelete(request)}})
    }
}
@Composable
private fun ExpMore(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit){
    val active=snap.notes.filter{!it.archived}
    ExpHeader(s,"More","Your notebook, organised in one place.",onBack,titleSize=62,titleWidth=690){ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)}}
    Spacer(Modifier.height(s.d(35)))
    ExpSection(s,"Your notebook",ExpandedGlyph.Note)
    ExpSimpleRow(s,"New Note","Capture a thought in your notebook.",ExpandedGlyph.Draw,tag="more-new-note",enabled=m.readable&&!m.busy){m.open(null)}
    ExpSimpleRow(s,"Folders","${snap.folders.size} folders",ExpandedGlyph.Folder,tag="more-folders"){onNavigate(ExpandedDestination.FolderLibrary)}
    ExpSimpleRow(s,"Create Folder","Create a folder for your notes.",ExpandedGlyph.Add,tag="more-create-folder"){onNavigate(ExpandedDestination.CreateFolder)}
    ExpSimpleRow(s,"All notes","${active.size} notes",ExpandedGlyph.Note,tag="more-all-notes"){onNavigate(ExpandedDestination.AllNotes)}
    ExpSimpleRow(s,"Search","Find your notes, folders and tags.",ExpandedGlyph.Search,tag="more-search"){onNavigate(ExpandedDestination.Search)}
    Spacer(Modifier.height(s.d(20)))
    ExpSection(s,"Collections",ExpandedGlyph.Collection)
    ExpSimpleRow(s,"Templates","Choose or create your templates",ExpandedGlyph.Note,tag="more-templates"){onNavigate(ExpandedDestination.Templates)};ExpSimpleRow(s,"Attachments","${snap.notes.sumOf{it.attachments.size}} files",ExpandedGlyph.Paperclip,tag="more-attachments"){onNavigate(ExpandedDestination.Attachments)}
    ExpSimpleRow(s,"Pinned & Favorite Notes","${active.count{it.pinned||it.favorite}} notes",ExpandedGlyph.Star,tag="more-favorites"){onNavigate(ExpandedDestination.Favorites)}
    ExpSimpleRow(s,"Tags & Smart Collections","${snap.tags.size} tags · ${snap.collections.size} custom collections",ExpandedGlyph.Tag,tag="more-tags"){onNavigate(ExpandedDestination.Tags)}
    ExpSimpleRow(s,"Archived Notes","${snap.notes.count{it.archived}} notes",ExpandedGlyph.Archive,tag="more-archive"){onNavigate(ExpandedDestination.Archive)}
    ExpSimpleRow(s,"Notifications","Local note reminders",ExpandedGlyph.Bell,tag="more-notifications"){onNavigate(ExpandedDestination.Notifications)}
    ExpSimpleRow(s,"Recently Deleted","${snap.deletedNotes.size} notes",ExpandedGlyph.Trash,tag="more-bin"){onNavigate(ExpandedDestination.Bin)}
    ExpSimpleRow(s,"Settings","Appearance and local preferences",ExpandedGlyph.Adjust,tag="more-settings"){onNavigate(ExpandedDestination.Settings)}
    ExpSimpleRow(s,"Draft widget","Your actual saved draft",ExpandedGlyph.Note,tag="paper-more-draft-desk"){onNavigate(ExpandedDestination.DraftDesk)}
}
/** Original routes retain their established implementation; every real
 * new-only destination has a native fallback after style/restored route changes. */
internal fun useNativePaperExpandedRoute(paper:Boolean,destination:ExpandedDestination):Boolean=paper||
    destination is ExpandedDestination.FolderAppearance||destination is ExpandedDestination.CreateTag||destination is ExpandedDestination.CreateCollection||
    destination==ExpandedDestination.CollectionsLibrary||destination is ExpandedDestination.MoveNote||
    destination==ExpandedDestination.Attachments||destination is ExpandedDestination.AttachmentPreview||
    destination==ExpandedDestination.Templates||destination is ExpandedDestination.ShareNote||
    destination==ExpandedDestination.AllNotes||destination==ExpandedDestination.Create||
    destination==ExpandedDestination.Settings||destination==ExpandedDestination.Appearance||destination==ExpandedDestination.DraftDesk||
    destination==ExpandedDestination.Bin||destination is ExpandedDestination.History||
    destination==ExpandedDestination.Archive||destination==ExpandedDestination.Notifications||destination is ExpandedDestination.Reminder
@Composable
fun ExpandedNotesPage(m:NotesModel,destination:ExpandedDestination,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit,onScan:()->Unit={}){
    if(useNativePaperExpandedRoute(LocalGrapseePaper.current,destination)){
        when(destination){
            ExpandedDestination.CreateFolder->{PaperCreateFolder(m,onBack);return}
            is ExpandedDestination.FolderAppearance->{PaperFolderAppearance(m,destination.id,onBack);return}
            ExpandedDestination.Search->{PaperSearchPage(m,onBack,onNavigate,onRoot);return}
            ExpandedDestination.Tags->{PaperTagsPage(m,onNavigate);return}
            is ExpandedDestination.CreateTag->{PaperEditTag(m,destination.id,onBack);return}
            is ExpandedDestination.CreateCollection->{PaperEditCollection(m,destination.id,onBack);return}
            ExpandedDestination.CollectionsLibrary->{PaperCollectionsLibrary(m,onBack,onNavigate);return}
            ExpandedDestination.More->{PaperMorePage(m,onNavigate);return}
            ExpandedDestination.DraftDesk->{PaperDraftDeskPage(m,onBack);return}
            ExpandedDestination.AllNotes->{PaperAllNotesPage(m,onNavigate);return}
            ExpandedDestination.Archive->{PaperArchivePage(m,onBack,onNavigate);return}
            ExpandedDestination.Bin->{PaperBinPage(m,onBack);return}
            is ExpandedDestination.History->{PaperVersionHistory(m,destination.noteId,onBack);return}
            ExpandedDestination.Settings->{PaperSettingsPage(m,onBack,onNavigate);return}
            ExpandedDestination.Appearance->{PaperAppearancePage(m,onBack);return}
            ExpandedDestination.Notifications->{PaperNotificationsPage(m,onBack,onNavigate);return}
            is ExpandedDestination.Reminder->{PaperSavedReminderPage(GrapseePaperPalette(notesDarkTheme()),m,destination.noteId,onBack);return}
            ExpandedDestination.Create->{PaperCreatePage(m,onBack,onNavigate,onScan);return}
            ExpandedDestination.Attachments->{PaperAttachmentsPage(m,onBack,onOpenAttachment);return}
            is ExpandedDestination.AttachmentPreview->{PaperAttachmentPreview(m,destination.noteId,destination.attachmentId,onBack,onOpenAttachment,sort=destination.sort);return}
            ExpandedDestination.Templates->{val catalog=m.noteCatalog;val p=GrapseePaperPalette(notesDarkTheme());val originPage=m.visiblePageStateKey;if(catalog!=null)PaperTemplateLibrary(m,catalog,p,onBack,draft=null,onUse={template,_,prepared->m.beginPaperTemplate(template,originPage,prepared)},fullDialog=false)else PaperPortraitPage(p,"paper-templates-loading"){PaperPageHeader(p,"Templates",onBack);PaperText(m.noteCatalogError?:"Opening templates…",p,14f)};return}
            is ExpandedDestination.ShareNote->{PaperShareNotePage(m,destination.id,onBack);return}
            is ExpandedDestination.Collection->{if(destination.id.startsWith("tag:"))PaperTagDetail(m,destination.id.substringAfter(':'),onBack,onNavigate)else PaperCollectionDetail(m,destination.id,onBack,onNavigate);return}
            ExpandedDestination.Favorites->{PaperFavoritesPage(m,onBack,onNavigate);return}
            is ExpandedDestination.Detail->{PaperNoteDetail(m,destination.id,onBack,onNavigate,onPickAttachment,onOpenAttachment);return}
            is ExpandedDestination.MoveNote->{PaperMoveNote(m,destination.id,onBack);return}
            else->Unit
        }
    }
    val dark=notesDarkTheme();val snap=m.snapshot()
    val kind=when(destination){ExpandedDestination.CreateFolder->"create";ExpandedDestination.Search->"search";ExpandedDestination.Tags->"tags";is ExpandedDestination.Collection->"collection";ExpandedDestination.Favorites->"favorites";ExpandedDestination.More->"more";is ExpandedDestination.Detail->"detail";else->"search"}
    Box(Modifier.fillMaxSize(),contentAlignment=Alignment.TopCenter){
        BoxWithConstraints(Modifier.widthIn(max=570.dp).fillMaxSize()){
            val s=ExpandedStyle(maxWidth,dark,compact=maxWidth<300.dp||LocalDensity.current.fontScale>1.3f)
            val imeVisible=WindowInsets.ime.getBottom(LocalDensity.current)>0
            val routeFocus=LocalFocusManager.current
            val routeKeyboard=LocalSoftwareKeyboardController.current
            // A read-only page must never retain the departed editor's IME.
            // The actual dark Collection capture showed a keyboard covering
            // the entire lower screen after Save. This is entry-scoped only:
            // a deliberate later filter/dialog/search field keeps its keyboard.
            LaunchedEffect(destination) {
                if(kind!="create"&&kind!="search"){
                    routeFocus.clearFocus(force=true)
                    routeKeyboard?.hide()
                }
            }
            val railGeometry=when(kind){"search"->Triple(if(dark)141 else 144,if(dark)90 else 85,57);"tags"->Triple(if(dark)138 else 147,if(dark)92 else 103,55);"collection"->Triple(if(dark)130 else 127,if(dark)53 else 50,44);"favorites"->Triple(if(dark)116 else 121,if(dark)66 else 38,if(dark)44 else 38);"detail"->Triple(if(dark)126 else 125,if(dark)53 else 51,44);"more"->Triple(137,64,57);else->Triple(137,72,57)}
            val railHeight=if(s.compact)maxOf(s.d(railGeometry.first),68.dp)else s.d(railGeometry.first)
            val railBottom=maxOf(s.d(railGeometry.second),WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()+s.d(8))
            val railReserve=if(imeVisible)s.d(12) else railBottom+railHeight+s.d(6)
            val detailStyle=(destination as? ExpandedDestination.Detail)?.let{dest->snap.notes.firstOrNull{it.id==dest.id}?.let{noteExpandedStyle(s,m,it)}}?:s
            if(detailStyle.personalizedPaper)Box(Modifier.matchParentSize().background(detailStyle.bg).testTag("detail-personalized-paper"))
            else ExpScene(s,kind,Modifier.matchParentSize())
            var favoriteFilter by rememberSaveable{mutableIntStateOf(0)}
            var favoriteAddChoice by remember{mutableStateOf(false)}
            val pageModifier=Modifier.fillMaxSize().statusBarsPadding().imePadding().padding(horizontal=s.d(if(kind=="collection"||kind=="favorites"||kind=="detail")44 else 60)).padding(bottom=railReserve).testTag("expanded-"+kind)
            when(destination){
                ExpandedDestination.CreateFolder->ExpCreate(s,m,onBack,Modifier.fillMaxSize().statusBarsPadding().imePadding())
                ExpandedDestination.Search->ExpSearch(s,m,snap,onBack,onNavigate,onRoot,pageModifier)
                is ExpandedDestination.Collection->ExpCollection(s,m,snap,destination.id,onBack,onNavigate,pageModifier)
                ExpandedDestination.Favorites->ExpFavorites(s,m,snap,onBack,onNavigate,favoriteFilter,{favoriteFilter=it},pageModifier)
                else->Column(pageModifier.verticalScroll(rememberScrollState())){
                    when(destination){
                        ExpandedDestination.Tags->ExpTags(s,m,snap,onBack,onNavigate)
                        ExpandedDestination.More->ExpMore(s,m,snap,onBack,onNavigate,onRoot)
                        is ExpandedDestination.Detail->ExpDetail(detailStyle,m,snap,destination.id,onBack,onPickAttachment,onOpenAttachment)
                        else->Unit
                    }
                    Spacer(Modifier.height(s.d(166)))
                }
            }
            if(kind!="create"&&!imeVisible){
                ExpRail(s,when(kind){"tags","collection"->"tags";"more"->"more";else->"notes"},onRoot,Modifier.align(Alignment.BottomCenter).padding(start=s.d(railGeometry.third),end=s.d(railGeometry.third),bottom=railBottom),railHeight)
                if(kind=="favorites"){
                    val interaction=remember{MutableInteractionSource()}
                    val pressed by interaction.collectIsPressedAsState()
                    Box(Modifier.align(Alignment.BottomEnd).padding(end=s.d(70),bottom=railBottom+railHeight+s.d(5))
                        .size(maxOf(48.dp,s.d(132))).testTag("favorite-add")
                        .clickable(interactionSource=interaction,indication=null,role=Role.Button,enabled=!m.busy){when(favoriteFilter){0->m.openInCollection("pinned");1->m.openInCollection("favorites");else->favoriteAddChoice=true}}
                        .semantics{contentDescription=when(favoriteFilter){0->"New pinned note";1->"New favorite note";else->"New pinned or favorite note"}},contentAlignment=Alignment.Center){
                        Box(Modifier.fillMaxSize().expActionFace(s,true,pressed,enabled=!m.busy),contentAlignment=Alignment.Center){
                            ExpandedIcon(ExpandedGlyph.Add,s.selectedText,Modifier.size(27.dp).testTag("favorite-add-glyph"))
                        }
                    }
                }
                if(kind=="favorites"&&favoriteAddChoice)AlertDialog(containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.muted,shape=RoundedCornerShape(s.d(31)),onDismissRequest={favoriteAddChoice=false},title={ExpOverlayHeading(s,"New note",ExpandedGlyph.Note)},text={Column(verticalArrangement=Arrangement.spacedBy(8.dp)){ExpButton(s,"New pinned note",ExpandedGlyph.Pin,modifier=Modifier.fillMaxWidth().testTag("favorite-add-pinned")){favoriteAddChoice=false;m.openInCollection("pinned")};ExpButton(s,"New favorite note",ExpandedGlyph.Star,modifier=Modifier.fillMaxWidth().testTag("favorite-add-starred")){favoriteAddChoice=false;m.openInCollection("favorites")}}},confirmButton={ExpOverlayAction(s,"Cancel",ExpandedGlyph.Close,primary=false){favoriteAddChoice=false}})
            }
        }
    }
}

@Composable
private fun ExpRichText(s:ExpandedStyle,text:String,size:Int=23,modifier:Modifier=Modifier){
    Text(renderNoteInline(text),modifier,color=s.pen,fontSize=s.t(size),lineHeight=s.t((size*1.30).toInt()))
}

/** Newly authored rich documents are literal text plus typed run metadata.
 * Only old, unversioned notes are interpreted as legacy Markdown. Neither
 * literal leading # nor typed ** delimiters are ever stripped in rich text. */
internal fun expandedNoteExcerpt(note:Note):String = if(note.richVersion==1) {
    note.body.lineSequence().map { line ->
        if(note.checklist) checklistTask(line)?.text ?: checklistProseText(line) else line
    }.filter{it.isNotBlank()}.joinToString(" "){it.trim()}
} else note.body.lineSequence().filterNot{it.isBlank()||it.trimStart().startsWith("#")}.joinToString(" "){
    val line=it.trim()
    renderNoteInline(checklistTask(line)?.text ?: line.removePrefix("- ").removePrefix("* ").removePrefix("> ")).text
}
private fun expandedNoteWordCount(note:Note):Int=(if(note.richVersion==1&&note.checklist)
    note.body.lineSequence().joinToString(" "){checklistTask(it)?.text?:checklistProseText(it)} else note.body)
    .split(Regex("\\s+")).count{it.isNotBlank()}

internal data class ReadOnlyRichLine(val index:Int,val start:Int,val end:Int,val text:String,val runs:List<RichRun>)
/** One monotonic sweep over persisted rich runs; avoid scanning the entire
 * document's attributes for every paragraph. Absolute UTF16 starts are kept
 * for links, literal task/prose mapping and native selected read-only text. */
internal fun projectReadOnlyRichLines(body:String,runs:List<RichRun>):List<ReadOnlyRichLine>{
    val sorted=runs.sortedBy{it.start};val active=ArrayList<RichRun>()
    val result=ArrayList<ReadOnlyRichLine>();var offset=0;var cursor=0
    body.split('\n').forEachIndexed{index,text->
        val end=(offset+text.length+1).coerceAtMost(body.length)
        active.removeAll{it.end<=offset}
        while(cursor<sorted.size&&sorted[cursor].start<end){
            val r=sorted[cursor++];if(r.end>offset)active.add(r)
        }
        result+=ReadOnlyRichLine(index,offset,end,text,if(offset<end)active.filter{it.start<end&&it.end>offset}else emptyList())
        offset+=text.length+1
    }
    return result
}
private fun richLineStyles(runs:List<RichRun>,start:Int,end:Int):Map<String,String> =
    runs.filter { it.start<end&&it.end>start }.associate { it.key to it.value }
/** Exact visible rich projection, shared by the read-only native task row
 * and source-level regression checks. An actual completed task is struck in
 * Detail just as in the editor, while explicit underline and other marks remain. */
internal data class ExpandedRichLineContent(val task:DraftTask?,val text:AnnotatedString,val baseDecoration:TextDecoration?,val callout:Boolean)
internal fun expandedRichLineContent(note:Note,line:String,sourceStart:Int,linkColor:Color=Color(0xff8c6d36),baseSize:TextUnit=16.sp,lineRuns:List<RichRun> = note.runs,openLink:((String)->Unit)?=null):ExpandedRichLineContent {
    val task=if(note.checklist)checklistTask(line)else null
    val visible=task?.text?:if(note.checklist)checklistProseText(line)else line
    val hiddenPrefix=if(task!=null)line.length-(if(line.endsWith('\r'))1 else 0)-visible.length else if(note.checklist)checklistProseOffset(line)else 0
    val decoration=if(task?.checked==true)TextDecoration.LineThrough else null
    val callout=richLineStyles(lineRuns,sourceStart,(sourceStart+line.length+1).coerceAtMost(note.body.length))["callout"]=="true"
    // Detail owns a single outer callout panel/glyph; don't draw a second
    // paragraph gutter within the actual selectable text.
    val styled=styledWriting(visible,sourceStart+hiddenPrefix,lineRuns.filter{it.key!="list"&&it.key!="quote"&&it.key!="indent"&&it.key!="callout"},baseSize,decoration,
        linkColor=linkColor,interactiveLinks=openLink!=null,openLink=openLink)
    return ExpandedRichLineContent(task,styled.value,decoration,callout)
}
@Composable
private fun ExpRichDocumentLine(s:ExpandedStyle,note:Note,line:String,index:Int,sourceStart:Int,block:Map<String,String>,number:Int,m:NotesModel,lineRuns:List<RichRun>,headingGlyph:ExpandedGlyph?,sectionIndent:Boolean){
    if(line.isEmpty()&&block["callout"]!="true"){Spacer(Modifier.height(10.dp));return}
    val uriHandler=LocalUriHandler.current
    val context=LocalContext.current
    // The supplied 934px Details artboards use approximately 23px body
    // text, not the 36px writer nominal size. Explicit saved font-size runs
    // are still absolute user styles; only the default reference scale changes.
    val baseSize=s.t(23)
    val content=expandedRichLineContent(note,line,sourceStart,if(s.personalizedPaper)s.gold else if(s.dark)Color(0xffccae68)else Color(0xff8c6d36),baseSize,lineRuns){url->
        // Real explicit read-only link tap, never a preview fetch or automatic launch.
        if(validRichLink(url))try{uriHandler.openUri(url)}catch(_:Exception){
            android.widget.Toast.makeText(context,"No app can open this link.",android.widget.Toast.LENGTH_SHORT).show()
        }
    }
    val task=content.task
    val heading=block["heading"]?.toIntOrNull()?.coerceIn(1,6)
    val align=when(block["align"]){"center"->TextAlign.Center;"right"->TextAlign.Right;"justify"->TextAlign.Justify;else->TextAlign.Start}
    val quoted=block["quote"]=="true"
    val codeBlock=block["code-block"]=="true"
    val callout=content.callout
    val indent=block["indent"]?.toIntOrNull()?.coerceIn(0,4)?:0
    val nominalIndent=with(LocalDensity.current){72.sp.toDp()}
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        // Scale every level proportionally in a compact/large-type card,
        // rather than collapsing several deeper levels to one indentation.
        val indentSpace=minOf(nominalIndent,maxWidth*.25f)*(indent/4f)
        val sectionSpace=if(sectionIndent&&!callout&&!quoted)minOf(s.d(54),maxWidth*.18f)else 0.dp
        Row(Modifier.fillMaxWidth().padding(start=indentSpace+sectionSpace,top=s.d(if(heading!=null)7 else 2),bottom=s.d(4))
            .then(when{
                callout->Modifier.testTag("detail-callout-"+index).semantics{stateDescription="Callout"}.clip(RoundedCornerShape(8.dp))
                    .background(writerCalloutColor).border(1.dp,s.gold.copy(alpha=.52f),RoundedCornerShape(8.dp)).padding(8.dp)
                codeBlock->Modifier.clip(RoundedCornerShape(8.dp)).background(writerCodeBlockColor).padding(vertical=6.dp)
                quoted->Modifier.clip(RoundedCornerShape(8.dp)).background(s.gold.copy(alpha=.10f)).padding(8.dp);else->Modifier}),
            verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(s.d(if(headingGlyph!=null)16 else 9))) {
            if(headingGlyph!=null)ExpandedIcon(headingGlyph,s.gold,Modifier.size(s.d(39)))
            if(callout)ExpandedIcon(ExpandedGlyph.Callout,s.gold,Modifier.size(maxOf(s.d(36),16.dp)).padding(top=s.d(2)))
            if(task!=null)Box(Modifier.size(s.target(36)).testTag("detail-check-"+index)
                .toggleable(value=task.checked,enabled=!m.busy,role=Role.Checkbox,onValueChange={m.toggleChecklist(note.id,index,note)}),contentAlignment=Alignment.Center){
                Box(Modifier.size(s.d(28)).clip(RoundedCornerShape(s.d(5))).background(if(task.checked)s.selected else Color.Transparent)
                    .border(s.d(2),s.edge,RoundedCornerShape(s.d(5))),contentAlignment=Alignment.Center){if(task.checked)ExpandedIcon(ExpandedGlyph.Tick,s.selectedText,Modifier.size(s.d(21)))}
            }
            // Distinct valid paragraph styles may coexist on any real row.
            // A quote never silently suppresses a user's actual list marker.
            if(quoted)Box(Modifier.width(s.d(3)).height(s.d(31)).background(s.gold))
            if(block["list"]=="bullet")Text("•",color=s.gold,fontSize=s.t(24))
            else if(number>0)Text("$number.",color=s.gold,fontSize=s.t(24))
            SelectionContainer(Modifier.weight(1f).then(if(callout&&codeBlock)
                Modifier.clip(RoundedCornerShape(5.dp)).background(writerCodeBlockColor).padding(vertical=3.dp) else Modifier)) {
                Text(content.text,Modifier.fillMaxWidth().then(if(callout&&content.text.text.isEmpty())Modifier.heightIn(min=18.dp)else Modifier),color=if(task?.checked==true)s.muted else s.pen,
                    fontSize=baseSize,fontFamily=if(heading!=null||quoted)FontFamily.Serif else FontFamily.SansSerif,
                    fontStyle=if(quoted&&!codeBlock)FontStyle.Italic else FontStyle.Normal,textAlign=align,textDecoration=content.baseDecoration)
            }
        }
    }
}
