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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.platform.LocalDensity
import java.text.DateFormat
import java.util.Calendar
import java.util.Date

private data class HomePalette(
    val dark: Boolean, val base: Color, val ink: Color, val secondary: Color,
    val gold: Color, val goldEdge: Color, val surface: Color, val edge: Color,
    val selectedStart: Color, val selectedEnd: Color, val selectedInk: Color
)
private fun homePalette(dark: Boolean) = if (dark) HomePalette(
    true, Color(0xff101c29), Color(0xfffdf1dc), Color(0xffe9e1d7),
    Color(0xffffce83), Color(0xff977447), Color(0xff192532), Color(0xff64625d),
    Color(0xfff5ddb3), Color(0xffa98462), Color(0xff18140c)
) else HomePalette(
    false, Color(0xfff8eee4), Color(0xff201d15), Color(0xff262622),
    Color(0xff74520e), Color(0xffd99825), Color(0xfffff7ef), Color(0xfffffcf7),
    Color(0xffaaa777), Color(0xff51592c), Color(0xfffff9df)
)

/** The artboards use 934 logical reference units across. Width scales artwork,
 * but accessible text and touch targets retain platform minimums. */
private class HomeMeasure(val width: Dp, val canvasHeight: Dp = width * (1455f / 934f)) {
    fun d(px: Int) = width * (px / 934f)
    fun h(px: Int) = canvasHeight * (px / 1455f)
    fun type(px: Int) = (width.value * (px / 934f)).sp
}
private enum class HomeGlyph { Search, Bell, Check, Scan, Draw, Book, Folder, Tag, Collection, Archive, Home, More, Add, Arrow, Note, Dots, Diamond, Bloom, Back }

@Composable
private fun Glyph(glyph: HomeGlyph, color: Color, modifier: Modifier = Modifier) {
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
                HomeGlyph.Search -> { drawCircle(color,12.4f,Offset(20f,20f),style=stroke);line(29f,29f,42f,42f) }
                HomeGlyph.Bell -> {
                    val p=Path().apply { moveTo(8f,34f); cubicTo(13f,27f,13f,23f,13f,17f); cubicTo(13f,3f,35f,3f,35f,17f); cubicTo(35f,25f,35f,28f,40f,34f);close() }
                    drawPath(p,color,style=stroke);drawArc(color,0f,180f,false,Offset(20f,33f),Size(8f,9f),style=stroke)
                }
                HomeGlyph.Check -> {square(4f,4f,40f,40f,7f);polygon(13f to 23f,21f to 31f,35f to 15f)}
                HomeGlyph.Scan -> {polygon(4f to 15f,4f to 4f,15f to 4f);polygon(33f to 4f,44f to 4f,44f to 15f);polygon(4f to 33f,4f to 44f,15f to 44f);polygon(33f to 44f,44f to 44f,44f to 33f);line(12f,24f,36f,24f)}
                HomeGlyph.Draw -> { val p=Path().apply {moveTo(3f,24f);cubicTo(28f,1f,42f,0f,26f,24f);cubicTo(6f,53f,29f,47f,45f,26f)};drawPath(p,color,style=stroke)}
                HomeGlyph.Book -> {val p=Path().apply{moveTo(24f,13f);quadraticBezierTo(13f,2f,4f,7f);lineTo(4f,39f);quadraticBezierTo(15f,36f,24f,42f);quadraticBezierTo(34f,36f,44f,39f);lineTo(44f,7f);quadraticBezierTo(34f,2f,24f,13f);close()};drawPath(p,color,style=stroke);line(24f,13f,24f,41f)}
                HomeGlyph.Folder -> {val p=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(p,color,style=stroke)}
                HomeGlyph.Tag -> {polygon(4f to 29f,28f to 5f,43f to 5f,43f to 20f,19f to 44f,close=true);drawCircle(color,3f,Offset(34f,14f))}
                HomeGlyph.Collection -> {polygon(4f to 18f,24f to 6f,44f to 18f,24f to 31f,close=true);polygon(4f to 30f,24f to 43f,44f to 30f)}
                HomeGlyph.Archive -> {square(5f,5f,38f,10f,2f);square(9f,15f,30f,28f,3f);line(19f,24f,29f,24f)}
                HomeGlyph.Home -> {polygon(4f to 21f,24f to 4f,44f to 21f,44f to 43f,31f to 43f,31f to 29f,17f to 29f,17f to 43f,4f to 43f,close=true)}
                HomeGlyph.More -> for(y in listOf(5f,27f)) for(x in listOf(5f,27f)) square(x,y,16f,16f,4f)
                HomeGlyph.Add -> {drawLine(color,Offset(24f,4f),Offset(24f,44f),4.4f,StrokeCap.Round);drawLine(color,Offset(4f,24f),Offset(44f,24f),4.4f,StrokeCap.Round)}
                HomeGlyph.Arrow -> {line(4f,24f,43f,24f);polygon(31f to 12f,43f to 24f,31f to 36f)}
                HomeGlyph.Back -> {line(44f,24f,5f,24f);polygon(17f to 12f,5f to 24f,17f to 36f)}
                HomeGlyph.Note -> {polygon(11f to 4f,30f to 4f,39f to 13f,39f to 44f,11f to 44f,close=true);polygon(30f to 4f,30f to 13f,39f to 13f);line(17f,23f,33f,23f);line(17f,32f,33f,32f)}
                HomeGlyph.Dots -> listOf(9f,24f,39f).forEach { drawCircle(color,3.7f,Offset(it,24f)) }
                HomeGlyph.Diamond -> polygon(24f to 5f,43f to 24f,24f to 43f,5f to 24f,close=true)
                HomeGlyph.Bloom -> for((x,y) in listOf(24f to 9f,9f to 24f,39f to 24f,24f to 39f)) {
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

private fun art(dark: Boolean, kind: String, index: Int = 1): Int = when (kind) {
    "header" -> if (dark) R.drawable.dark_header else R.drawable.light_header
    "desk" -> if (dark) R.drawable.dark_desk else R.drawable.light_desk
    "middle" -> if (dark) R.drawable.dark_middle else R.drawable.light_middle
    "blossom" -> if (dark) R.drawable.dark_compose_blossom else R.drawable.light_compose_blossom
    "leaf" -> if (dark) R.drawable.dark_leaf else R.drawable.light_leaf
    "compose_leaf" -> if (dark) R.drawable.dark_compose_leaf else R.drawable.light_compose_leaf
    "thumb" -> if(dark) listOf(R.drawable.dark_thumb1,R.drawable.dark_thumb2,R.drawable.dark_thumb3)[index-1]
               else listOf(R.drawable.light_thumb1,R.drawable.light_thumb2,R.drawable.light_thumb3)[index-1]
    else -> if(dark) listOf(R.drawable.dark_landscape1,R.drawable.dark_landscape2,R.drawable.dark_landscape3,R.drawable.dark_landscape4)[index-1]
            else listOf(R.drawable.light_landscape1,R.drawable.light_landscape2,R.drawable.light_landscape3,R.drawable.light_landscape4)[index-1]
}

@Composable
private fun Artwork(p: HomePalette, kind: String, modifier: Modifier, index: Int = 1, scale: ContentScale = ContentScale.FillBounds) {
    Image(painterResource(art(p.dark,kind,index)), null, modifier, contentScale=scale)
}
private fun Modifier.homeAction(enabled:Boolean, label:String, click:()->Unit):Modifier =
    this.semantics { contentDescription = label; role = Role.Button; if(!enabled) { disabled(); stateDescription = "Not available yet" } }
        .clickable(enabled=enabled,role=Role.Button,onClick=click)

/** Positions independent native sections using the measured reference vertical anchors.
 * On compact or large-text layouts their intrinsic height wins and the whole page
 * remains scrollable. On tall phones the desk lands immediately above the fixed rail. */
@Composable
private fun ReferenceColumn(z:HomeMeasure,p:HomePalette,content:@Composable ()->Unit) {
    val anchors=if(p.dark) intArrayOf(0,325,520,584,978,1044) else intArrayOf(0,341,550,621,995,1053)
    Layout(content=content) { children,constraints ->
        val width=constraints.maxWidth
        val target=z.canvasHeight.roundToPx()
        val sizes=children.map { it.measure(Constraints(minWidth=width,maxWidth=width)) }
        val plan=homeSectionPlan(target,anchors,sizes.map { it.height }.toIntArray())
        layout(width,plan.height) {
            sizes.forEachIndexed { i,child -> child.placeRelative(0,plan.positions[i]) }
        }
    }
}

@Composable
fun NotesHome(m: NotesModel, homeScroll: ScrollState, resultScroll: LazyListState, onOpen: (Note?) -> Unit, onDelete: (Note) -> Unit) {
    val p = homePalette(isSystemInDarkTheme())
    val showList = { m.listOpen = true }
    val viewAll = { m.query = ""; m.listOpen = true }
    BackHandler(enabled=m.listOpen) { m.listOpen=false; m.query="" }
    Box(Modifier.fillMaxSize().background(
        Brush.verticalGradient(if(p.dark)listOf(Color(0xff0b1522),Color(0xff152333),Color(0xff102030),Color(0xff1f2b38))
        else listOf(Color(0xfff2e3d5),Color(0xfffff7ed),Color(0xfff4e5d3),Color(0xffe6d0b8)))), contentAlignment=Alignment.TopCenter) {
        BoxWithConstraints(Modifier.widthIn(max=570.dp).fillMaxWidth().fillMaxHeight()) {
            val width=maxWidth
            if(m.listOpen) {
                NotesSearch(m,p,HomeMeasure(width),resultScroll,onOpen,onDelete) { m.listOpen=false;m.query="" }
            } else {
                Column(Modifier.fillMaxSize()) {
                    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                        val z=HomeMeasure(width,maxOf(maxHeight,width*(1455f/934f)))
                        Box(Modifier.fillMaxWidth().verticalScroll(homeScroll)) {
                            // Decorative art only; every label, card, state and hit target below is native.
                            Artwork(p,"middle",Modifier.fillMaxWidth().height(z.h(if(p.dark)927 else 921))
                                .offset(y=z.h(if(p.dark)324 else 339)))
                            ReferenceColumn(z,p) {
                                Box(Modifier.fillMaxWidth().heightIn(min=z.h(if(p.dark)325 else 341))) {
                                    Artwork(p,"header",Modifier.fillMaxWidth().height(z.h(if(p.dark)324 else 339)))
                                    Column(Modifier.fillMaxWidth().statusBarsPadding().padding(start=z.d(94),end=z.d(61))) {
                                        Spacer(Modifier.height(z.h(if(p.dark)23 else 31)))
                                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top) {
                                            Artwork(p,"leaf",Modifier.width(z.d(83)).height(z.d(110)),scale=ContentScale.Fit)
                                            Spacer(Modifier.width(z.d(15)))
                                            Column(Modifier.weight(1f)) {
                                                Text("Grapsee",color=p.ink,fontSize=z.type(33),
                                                    lineHeight=z.type(36),fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif)
                                                Text("Notes",color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(72),
                                                    lineHeight=z.type(73),fontWeight=if(p.dark)FontWeight.Normal else FontWeight.Medium,
                                                    modifier=Modifier.semantics { heading() })
                                            }
                                            RoundAction(p,z,HomeGlyph.Search,"Search notes",true,showList)
                                            RoundAction(p,z,HomeGlyph.Bell,"Notifications",false,{})
                                        }
                                        Spacer(Modifier.height(z.h(14)))
                                        Text("Capture ideas, organise your thoughts,\nget things done.",fontSize=z.type(21),
                                            lineHeight=z.type(25),color=p.secondary)
                                        Spacer(Modifier.height(z.h(20)))
                                        Box(Modifier.width(z.d(62)).height(z.d(4)).background(
                                            Brush.horizontalGradient(listOf(p.goldEdge,p.gold)),RoundedCornerShape(4.dp)))
                                        Spacer(Modifier.height(z.h(8)))
                                    }
                                }
                                Row(Modifier.fillMaxWidth().padding(horizontal=z.d(91)),
                                    horizontalArrangement=Arrangement.spacedBy(z.d(if(p.dark)26 else 19)),verticalAlignment=Alignment.CenterVertically) {
                                    ActionCard(p,z,"New Note",null,m.readable && !m.busy,Modifier.weight(1.42f)){ onOpen(null) }
                                    ActionCard(p,z,"Checklist",HomeGlyph.Check,false,Modifier.weight(1f)){}
                                    ActionCard(p,z,"Scan",HomeGlyph.Scan,false,Modifier.weight(1f)){}
                                    ActionCard(p,z,"Draw",HomeGlyph.Draw,false,Modifier.weight(1f)){}
                                }
                                SectionTitle(p,z,HomeGlyph.Book,"Recent Notes",true,viewAll)
                                if(!m.readable) {
                                    Column(Modifier.fillMaxWidth().heightIn(min=z.h(350)).padding(horizontal=z.d(94))) {
                                        Text(if(m.busy) "Opening notebook…" else m.error ?: "Notes unavailable.",color=p.ink)
                                        if(!m.busy) TextButton(onClick=m::reload) { Text("Retry loading notes",color=p.gold) }
                                    }
                                } else {
                                    val recent=remember(m.notes){ searchNotes(m.notes,"").take(3) }
                                    if(recent.isEmpty()) {
                                        Row(Modifier.fillMaxWidth().heightIn(min=z.h(if(p.dark)365 else 348))
                                            .padding(start=z.d(90),end=z.d(66)),verticalAlignment=Alignment.CenterVertically) {
                                            Box(Modifier.width(z.d(39)).height(z.h(if(p.dark)340 else 325)),contentAlignment=Alignment.CenterStart) {
                                                Box(Modifier.padding(start=z.d(9)).width(1.dp).fillMaxHeight().background(
                                                    Brush.verticalGradient(listOf(Color.Transparent,p.goldEdge,p.goldEdge,Color.Transparent))))
                                                Glyph(HomeGlyph.Diamond,p.goldEdge,Modifier.size(z.d(20)).background(p.base))
                                            }
                                            Box(Modifier.weight(1f).heightIn(min=z.h(if(p.dark)350 else 335)).clip(RoundedCornerShape(z.d(29)))
                                                .materialPlate(p,z.d(29),Plate.Glass).padding(z.d(20)),contentAlignment=Alignment.Center) {
                                                // Quiet, decorative landscape from the supplied reference, not a fake note.
                                                Artwork(p,"landscape",Modifier.fillMaxWidth().height(z.h(140)).align(Alignment.BottomCenter),2,
                                                    scale=ContentScale.Crop)
                                                Column(horizontalAlignment=Alignment.CenterHorizontally) {
                                                    Glyph(HomeGlyph.Book,p.gold,Modifier.size(z.d(52)))
                                                    Spacer(Modifier.height(z.h(12)))
                                                    Text("No notes yet",color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(28),fontWeight=FontWeight.SemiBold)
                                                    Text("Write your first note.",color=p.secondary,fontSize=z.type(21),textAlign=TextAlign.Center)
                                                    Text("Create note",color=p.gold,fontSize=z.type(23),fontWeight=FontWeight.Medium,
                                                        modifier=Modifier.heightIn(min=48.dp).clickable(enabled=!m.busy,role=Role.Button){onOpen(null)}.padding(vertical=10.dp))
                                                }
                                            }
                                        }
                                    } else {
                                        Column(Modifier.fillMaxWidth().heightIn(min=z.h(if(p.dark)365 else 348)).padding(start=z.d(90),end=z.d(66))
                                            .drawBehind {
                                                val x=z.d(9).toPx()
                                                val actualHeight=minOf(size.height,z.h(110*recent.size+9*(recent.size-1)).toPx())
                                                drawLine(p.goldEdge,Offset(x,0f),Offset(x,actualHeight),1.dp.toPx())
                                            }, verticalArrangement=Arrangement.spacedBy(z.h(9))) {
                                            recent.forEachIndexed { slot,n -> NoteRow(n,p,z,{onOpen(n)},{onDelete(n)},timeline=true,artIndex=slot+1) }
                                        }
                                    }
                                }
                                SectionTitle(p,z,HomeGlyph.Bloom,"Quick Access",false,{})
                                Box(Modifier.fillMaxWidth().heightIn(min=z.h(if(p.dark)411 else 402))) {
                                    Row(Modifier.fillMaxWidth().padding(horizontal=z.d(80)),
                                        horizontalArrangement=Arrangement.spacedBy(z.d(17))) {
                                        listOf("Folders" to HomeGlyph.Folder,"Tags" to HomeGlyph.Tag,
                                            "Collections" to HomeGlyph.Collection,"Archive" to HomeGlyph.Archive).forEachIndexed { ix,(label,glyph) ->
                                            QuickArch(p,z,label,glyph,ix+1,Modifier.weight(1f))
                                        }
                                    }
                                    Artwork(p,"desk",Modifier.fillMaxWidth().height(z.d(if(p.dark)203 else 195)).align(Alignment.BottomCenter))
                                    Box(Modifier.align(Alignment.BottomEnd).padding(end=z.d(63),bottom=z.d(48))) {
                                        Box(Modifier.size(z.d(128).coerceAtLeast(48.dp)).shadow(6.dp,CircleShape)
                                            .clip(CircleShape).materialPlate(p,z.d(64),Plate.Floating)
                                            .homeAction(m.readable && !m.busy,"Create note"){onOpen(null)},
                                            contentAlignment=Alignment.Center) {
                                            Glyph(HomeGlyph.Add,if(p.dark)p.ink else p.selectedInk,Modifier.size(z.d(49)))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    BottomRail(p,HomeMeasure(width))
                }
            }
        }
    }
}

private enum class Plate { Primary, Floating, Selected, Glass, Rail, Round }
/** Native layered material, with color-ramped metal and inner reflected highlights.
 * No screenshot/card raster is used. */
private fun Modifier.materialPlate(p:HomePalette,radius:Dp,kind:Plate):Modifier = drawBehind {
    val r=radius.toPx()
    val cr=CornerRadius(r)
    val dark=p.dark
    val stops=when(kind) {
        Plate.Primary -> if(dark) listOf(Color(0xff8e755c),Color(0xfff5e7d3),Color(0xffe8d6b9),Color(0xffb89771),Color(0xfff5d59d))
            else listOf(Color(0xffd8d2a1),Color(0xff95915d),Color(0xff646c37),Color(0xff3e4923))
        Plate.Floating,Plate.Selected -> if(dark) listOf(Color(0xff725c43),Color(0xff2a2b2d),Color(0xff27282b),Color(0xff6b4b32))
            else listOf(Color(0xffe1d8a3),Color(0xff9a9b5c),Color(0xff66713b),Color(0xff454f29))
        Plate.Rail -> if(dark)listOf(Color(0xff2f2b29),Color(0xff111d29),Color(0xff121b26),Color(0xff292929))
            else listOf(Color(0xfffffdfa),Color(0xfff4e6d8),Color(0xfffff9f0))
        Plate.Round -> if(dark)listOf(Color(0xff303e4b),Color(0xff182330),Color(0xff212b35))
            else listOf(Color(0xfffff6e9),Color(0xfff2dfca))
        Plate.Glass -> if(dark)listOf(Color(0xff253241).copy(alpha=.78f),Color(0xff152330).copy(alpha=.87f),Color(0xff202b39).copy(alpha=.92f))
            else listOf(Color(0xfffffbf6).copy(alpha=.93f),Color(0xfff5e7d9).copy(alpha=.84f),Color(0xfffff7ef).copy(alpha=.9f))
    }
    drawRoundRect(Brush.linearGradient(stops,start=Offset.Zero,end=Offset(size.width,size.height)),cornerRadius=cr)
    if(kind==Plate.Primary || kind==Plate.Floating || kind==Plate.Selected) {
        val highlight=if(dark && kind!=Plate.Primary)Color(0xffffce8b) else Color(0xfffffff1)
        drawRoundRect(Brush.radialGradient(listOf(highlight.copy(alpha=if(kind==Plate.Primary).72f else .46f),Color.Transparent),
            center=Offset(size.width*0.12f,size.height*0.02f),radius=size.width*.77f),cornerRadius=cr)
        drawRoundRect(Brush.radialGradient(listOf(Color(0xffffc277).copy(alpha=if(dark).70f else .35f),Color.Transparent),
            center=Offset(size.width*.89f,size.height*.98f),radius=size.width*.55f),cornerRadius=cr)
    } else {
        drawRoundRect(Brush.radialGradient(listOf((if(dark)Color(0xffffdab0) else Color.White).copy(alpha=.12f),Color.Transparent),
            center=Offset(size.width*.08f,size.height*.03f),radius=size.width*.65f),cornerRadius=cr)
    }
    val accent=kind==Plate.Primary||kind==Plate.Floating||kind==Plate.Selected||kind==Plate.Rail
    val strokeWidth=if(accent)1.6.dp.toPx() else .65.dp.toPx()
    val rim=if(dark)listOf(Color(0xff936d3d),Color(0xffffe6b1),Color(0xff8b6944),Color(0xff4b3828),Color(0xffffce85))
        else listOf(Color(0xffc48a20),Color(0xfffffbea),Color(0xffe4ab36),Color(0xffa26a13),Color(0xfff9df8e))
    drawRoundRect(Brush.linearGradient(if(accent)rim else if(dark)listOf(Color(0xff927b5a),Color(0xff494c53),Color(0xff8b7251))
        else listOf(Color.White,Color(0xffebd8c5),Color.White),start=Offset.Zero,end=Offset(size.width,size.height)),
        topLeft=Offset(strokeWidth/2,strokeWidth/2),size=Size(size.width-strokeWidth,size.height-strokeWidth),
        cornerRadius=CornerRadius((r-strokeWidth/2).coerceAtLeast(0f)),style=Stroke(strokeWidth))
    if(accent) {
        val inset=if(kind==Plate.Rail)3.dp.toPx() else 3.5.dp.toPx()
        if(size.width>inset*2&&size.height>inset*2)drawRoundRect(
            Brush.linearGradient(listOf(Color(0xfffff7df).copy(alpha=.94f),Color(0xffc18e47).copy(alpha=.38f),Color(0xffffdc9f).copy(alpha=.82f)),
                start=Offset.Zero,end=Offset(size.width,size.height)),topLeft=Offset(inset,inset),
            size=Size(size.width-inset*2,size.height-inset*2),cornerRadius=CornerRadius((r-inset).coerceAtLeast(0f)),
            style=Stroke(.75.dp.toPx()))
    }
}

@Composable
private fun RoundAction(p:HomePalette,z:HomeMeasure,glyph:HomeGlyph,label:String,enabled:Boolean,action:()->Unit) {
    Box(Modifier.size(z.d(85).coerceAtLeast(48.dp)).homeAction(enabled,label,action),
        contentAlignment=Alignment.Center) {
        Box(Modifier.size(z.d(if(p.dark)66 else 76)).shadow(if(p.dark)1.dp else 4.dp,CircleShape)
            .clip(CircleShape).materialPlate(p,z.d(38),Plate.Round),contentAlignment=Alignment.Center) {
            Glyph(glyph,p.ink,Modifier.size(z.d(37)))
        }
    }
}

@Composable
private fun ActionCard(p:HomePalette,z:HomeMeasure,label:String,glyph:HomeGlyph?,enabled:Boolean,modifier:Modifier,action:()->Unit) {
    val primary=glyph==null
    val radius=z.d(if(primary)58 else 40)
    val shape=RoundedCornerShape(radius)
    val ink=if(primary)p.selectedInk else p.ink
    Box(modifier.heightIn(min=z.h(if(primary)if(p.dark)171 else 178 else if(p.dark)134 else 151))) {
        Column(Modifier.fillMaxWidth().heightIn(min=z.h(if(primary)if(p.dark)171 else 178 else if(p.dark)134 else 151))
            .shadow(if(primary)8.dp else if(p.dark)3.dp else 6.dp,shape,clip=false)
            .clip(shape).materialPlate(p,radius,if(primary)Plate.Primary else Plate.Glass)
            .homeAction(enabled,label,action).padding(horizontal=2.dp,vertical=z.d(16)),
            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
            if(primary) Artwork(p,"compose_leaf",Modifier.size(z.d(80)),scale=ContentScale.Fit)
            else Glyph(glyph!!,p.gold,Modifier.size(z.d(47)))
            Spacer(Modifier.height(z.d(if(primary)8 else 11)))
            Text(label,color=ink,fontSize=z.type(if(primary)29 else 23),
                fontFamily=if(p.dark||primary)FontFamily.Serif else FontFamily.SansSerif,
                textAlign=TextAlign.Center,fontWeight=if(primary)FontWeight.Medium else FontWeight.Medium,maxLines=2,overflow=TextOverflow.Ellipsis)
        }
        if(primary) Artwork(p,"blossom",Modifier.size(z.d(83)).align(if(p.dark)Alignment.TopStart else Alignment.TopEnd)
            .offset(x=z.d(if(p.dark)-14 else 12),y=-z.d(23)),scale=ContentScale.Fit)
    }
}

@Composable
private fun SectionTitle(p:HomePalette,z:HomeMeasure,glyph:HomeGlyph,label:String,viewAll:Boolean,action:()->Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min=z.h(45)).padding(horizontal=z.d(80)),verticalAlignment=Alignment.CenterVertically) {
        Glyph(glyph,p.gold,Modifier.size(z.d(43)))
        Spacer(Modifier.width(z.d(17)))
        Text(label,color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(35),
            fontWeight=FontWeight.SemiBold,modifier=Modifier.semantics { heading() })
        if(viewAll) {
            Spacer(Modifier.weight(1f))
            Row(Modifier.heightIn(min=48.dp).clickable(onClick=action).padding(start=8.dp),verticalAlignment=Alignment.CenterVertically) {
            Text("View All",color=p.ink,fontSize=z.type(22),fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif)
            Spacer(Modifier.width(z.d(12)));Glyph(HomeGlyph.Arrow,p.ink,Modifier.size(z.d(25)))
            }
        } else {
            Spacer(Modifier.width(z.d(26)))
            Box(Modifier.weight(1f).height(z.d(17)),contentAlignment=Alignment.CenterStart) {
                Box(Modifier.fillMaxWidth().height(1.dp).background(Brush.horizontalGradient(listOf(p.goldEdge,Color.Transparent))))
                if(!p.dark) Glyph(HomeGlyph.Diamond,p.goldEdge,Modifier.padding(start=z.d(96)).size(z.d(17)))
            }
        }
    }
}
private fun updatedLabel(stamp:Long):String {
    val value=Calendar.getInstance().apply { timeInMillis=stamp }
    val now=Calendar.getInstance()
    fun sameDay(a:Calendar,b:Calendar)=a.get(Calendar.YEAR)==b.get(Calendar.YEAR)&&a.get(Calendar.DAY_OF_YEAR)==b.get(Calendar.DAY_OF_YEAR)
    val day=when { sameDay(value,now)->"Today"
        sameDay(value,now.apply{add(Calendar.DAY_OF_YEAR,-1)})->"Yesterday"
        else->DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(stamp))
    }
    return "$day, ${DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(stamp))}"
}
@Composable
private fun NoteRow(n:Note,p:HomePalette,z:HomeMeasure,onOpen:()->Unit,onDelete:()->Unit,timeline:Boolean,artIndex:Int=1+Math.floorMod(n.id.hashCode(),3)) {
    val shape=RoundedCornerShape(z.d(29))
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        if(timeline) {
            Box(Modifier.width(z.d(38)).height(z.h(111)),contentAlignment=Alignment.CenterStart) {
                Box(Modifier.padding(start=z.d(9)).width(1.dp).fillMaxHeight().background(p.goldEdge))
                Glyph(HomeGlyph.Diamond,p.goldEdge,Modifier.size(z.d(20)).background(p.base))
            }
        }
        Row(Modifier.weight(1f).heightIn(min=z.h(110)).shadow(if(p.dark)1.dp else 5.dp,shape)
            .clip(shape).materialPlate(p,z.d(29),Plate.Glass),verticalAlignment=Alignment.CenterVertically) {
            Row(Modifier.weight(1f).clickable(role=Role.Button,onClick=onOpen)
                .padding(z.d(7)),verticalAlignment=Alignment.CenterVertically) {
                Artwork(p,"thumb",Modifier.width(z.d(158)).height(z.h(97).coerceAtMost(z.d(117))).clip(RoundedCornerShape(z.d(23))),
                    index=artIndex,scale=ContentScale.Crop)
                Column(Modifier.weight(1f).padding(start=z.d(18),end=z.d(4))) {
                    Text(n.displayTitle,color=p.ink,fontFamily=if(p.dark)FontFamily.SansSerif else FontFamily.Serif,fontWeight=FontWeight.SemiBold,
                        fontSize=z.type(26),maxLines=1,overflow=TextOverflow.Ellipsis)
                    if(n.body.isNotBlank()) Text(n.body,color=p.secondary,fontSize=z.type(20),maxLines=1,overflow=TextOverflow.Ellipsis)
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Glyph(HomeGlyph.Note,p.secondary,Modifier.size(z.d(19)))
                        Spacer(Modifier.width(z.d(12)))
                        Text(updatedLabel(n.updated),color=p.secondary,fontSize=z.type(19),maxLines=1,overflow=TextOverflow.Ellipsis)
                    }
                }
            }
            Box {
                IconButton(onClick={menu=true},modifier=Modifier.size(48.dp)) {
                    Glyph(HomeGlyph.Dots,p.ink,Modifier.size(z.d(29)).semantics { contentDescription="Actions for ${n.displayTitle}" })
                }
                DropdownMenu(expanded=menu,onDismissRequest={menu=false}) {
                    DropdownMenuItem(text={Text("Edit note")},onClick={menu=false;onOpen()})
                    DropdownMenuItem(text={Text("Delete note")},onClick={menu=false;onDelete()})
                }
            }
        }
    }
}

@Composable
private fun QuickArch(p:HomePalette,z:HomeMeasure,label:String,glyph:HomeGlyph,index:Int,modifier:Modifier) {
    val shape=RoundedCornerShape(topStartPercent=50,topEndPercent=50,bottomStartPercent=0,bottomEndPercent=0)
    Box(modifier.height(z.h(350)).clip(shape)
        .background(Brush.verticalGradient(if(p.dark)listOf(Color(0xff172736),Color(0xff2c3946),Color(0xff263744),Color.Transparent)
        else listOf(Color(0xfffff9f0),Color(0xfff2e4d2),Color(0xffead8bf),Color.Transparent)))
        .semantics { role=Role.Button;disabled();contentDescription=label;stateDescription="Not available yet" }) {
        Artwork(p,"landscape",Modifier.fillMaxWidth().height(z.h(150)).align(Alignment.TopCenter).offset(y=z.h(156)),index)
        Canvas(Modifier.matchParentSize()) {
            for(inset in listOf(1.dp.toPx(),4.dp.toPx())) {
                val half=(size.width-inset*2)/2
                if(half<=0)continue
                val path=Path().apply{
                    moveTo(inset,size.height);lineTo(inset,half+inset)
                    arcTo(Rect(inset,inset,size.width-inset,2*half+inset),180f,180f,false)
                    lineTo(size.width-inset,size.height)
                }
                drawPath(path,Brush.verticalGradient(listOf(p.goldEdge,p.goldEdge.copy(alpha=.72f),Color.Transparent)),style=Stroke(if(inset>1.dp.toPx()) .65.dp.toPx() else 1.dp.toPx()))
            }
        }
        Column(Modifier.fillMaxWidth().padding(top=z.h(42),start=1.dp,end=1.dp),horizontalAlignment=Alignment.CenterHorizontally) {
            Glyph(glyph,p.gold,Modifier.size(z.d(46)))
            Spacer(Modifier.height(z.h(10)))
            Text(label,color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(24),fontWeight=FontWeight.SemiBold,
                maxLines=2,overflow=TextOverflow.Ellipsis,textAlign=TextAlign.Center)
            Text("—",color=p.secondary,fontSize=z.type(22))
        }
    }
}
@Composable
private fun BottomRail(p:HomePalette,z:HomeMeasure) {
    val shape=RoundedCornerShape(50)
    Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal=z.d(58),vertical=z.d(4))
        .shadow(if(p.dark)4.dp else 8.dp,shape).clip(shape)
        .materialPlate(p,z.d(75),Plate.Rail).padding(horizontal=z.d(36),vertical=z.d(14)),
        horizontalArrangement=Arrangement.spacedBy(z.d(12))) {
        listOf("Notes" to HomeGlyph.Home,"Folders" to HomeGlyph.Folder,"Tags" to HomeGlyph.Tag,"More" to HomeGlyph.More)
            .forEachIndexed { index,(title,glyph)->
                val selected=index==0
                val item=RoundedCornerShape(z.d(45))
                val ink=if(selected && !p.dark)p.selectedInk else p.ink
                Column(Modifier.weight(1f).heightIn(min=z.d(103)).clip(item)
                    .then(if(selected)Modifier.materialPlate(p,z.d(45),Plate.Selected) else Modifier)
                    .semantics { role=Role.Tab;this.selected=selected;contentDescription=title
                        if(!selected){disabled();stateDescription="Not available yet"} }.padding(z.d(5)),
                    horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
                    Glyph(glyph,if(selected && p.dark)p.gold else ink,Modifier.size(z.d(43)))
                    Spacer(Modifier.height(z.d(8)))
                    Text(title,color=ink,fontSize=z.type(23),fontWeight=if(selected)FontWeight.Medium else FontWeight.Normal,
                        fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif,maxLines=1)
                }
            }
    }
}

@Composable
private fun NotesSearch(m:NotesModel,p:HomePalette,z:HomeMeasure,resultScroll:LazyListState,onOpen:(Note?)->Unit,onDelete:(Note)->Unit,back:()->Unit) {
    Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding().padding(horizontal=20.dp,vertical=12.dp)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            IconButton(onClick=back){Glyph(HomeGlyph.Back,p.gold,Modifier.size(25.dp).semantics{contentDescription="Back to notes"})}
            Text("All notes",style=MaterialTheme.typography.headlineMedium,color=p.ink,modifier=Modifier.weight(1f).semantics{heading()})
            IconButton(onClick={onOpen(null)},enabled=m.readable && !m.busy){Glyph(HomeGlyph.Add,p.gold,Modifier.size(25.dp).semantics{contentDescription="New note"})}
        }
        OutlinedTextField(m.query,{m.query=it},label={Text("Search notes")},singleLine=true,modifier=Modifier.fillMaxWidth())
        Spacer(Modifier.height(12.dp))
        if(!m.readable) {
            Text(if(m.busy)"Opening notebook…" else m.error ?: "Notes unavailable.",color=p.ink)
            if(!m.busy)TextButton(onClick=m::reload){Text("Retry loading notes")}
        } else {
            val visible=remember(m.notes,m.query){searchNotes(m.notes,m.query)}
            if(visible.isEmpty()) Text(if(m.query.isBlank())"No notes yet." else "No matching notes.",color=p.secondary)
            LazyColumn(Modifier.fillMaxWidth().weight(1f),state=resultScroll,verticalArrangement=Arrangement.spacedBy(8.dp)) {
                items(visible,key={it.id}){note->NoteRow(note,p,z,{onOpen(note)},{onDelete(note)},false)}
            }
        }
    }
}
