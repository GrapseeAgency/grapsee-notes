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

private data class HomePalette(
    val dark: Boolean, val base: Color, val ink: Color, val secondary: Color,
    val gold: Color, val goldEdge: Color, val surface: Color, val edge: Color,
    val selectedStart: Color, val selectedEnd: Color, val selectedInk: Color
)
private fun homePalette(dark: Boolean) = if (dark) HomePalette(
    true, Color(0xff111e2b), Color(0xfffdf1dc), Color(0xffe9e1d7),
    Color(0xffffce83), Color(0xff977447), Color(0xff192532), Color(0xff64625d),
    Color(0xfff5ddb3), Color(0xffa98462), Color(0xff18140c)
) else HomePalette(
    false, Color(0xfff8eee5), Color(0xff201d15), Color(0xff262622),
    Color(0xff74520e), Color(0xffd99825), Color(0xfffff7ef), Color(0xfffffcf7),
    Color(0xffaaa777), Color(0xff51592c), Color(0xfffff9df)
)

/** The artboards use 934 logical reference units across. Width scales artwork,
 * but accessible text and touch targets retain platform minimums. */
private class HomeMeasure(val width: Dp, val canvasHeight: Dp = width * (1455f / 934f)) {
    fun d(px: Int) = width * (px / 934f)
    fun type(px: Int) = (width.value * (px / 934f)).sp
}
@Composable
private fun HomeText(
    text:String,color:Color,fontSize:TextUnit,modifier:Modifier=Modifier,
    fontFamily:FontFamily?=null,fontWeight:FontWeight?=null,
    lineHeight:TextUnit=(fontSize.value*1.16f).sp,textAlign:TextAlign?=null,
    maxLines:Int=Int.MAX_VALUE,overflow:TextOverflow=TextOverflow.Clip
) {
    Text(text=text,modifier=modifier,color=color,fontSize=fontSize,fontFamily=fontFamily,
        fontWeight=fontWeight,lineHeight=lineHeight,letterSpacing=0.sp,
        textAlign=textAlign,maxLines=maxLines,overflow=overflow,
        style=TextStyle(background=Color.Transparent,letterSpacing=0.sp,lineHeight=lineHeight))
}

private enum class HomeGlyph { Search, Bell, Check, Scan, Draw, Book, Folder, FolderFilled, Person, Briefcase, Tag, Collection, Archive, Home, HomeFilled, More, Add, Arrow, Note, Dots, Diamond, Bloom, Back }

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
                HomeGlyph.Search -> { drawCircle(color,12.4f,Offset(20f,20f),style=Stroke(4.1f,cap=StrokeCap.Round));drawLine(color,Offset(29f,29f),Offset(42f,42f),4.1f,StrokeCap.Round) }
                HomeGlyph.Bell -> {
                    val p=Path().apply { moveTo(8f,34f); cubicTo(13f,27f,13f,23f,13f,17f); cubicTo(13f,3f,35f,3f,35f,17f); cubicTo(35f,25f,35f,28f,40f,34f);close() }
                    drawPath(p,color,style=Stroke(3.8f,cap=StrokeCap.Round,join=StrokeJoin.Round));drawArc(color,0f,180f,false,Offset(20f,33f),Size(8f,9f),style=Stroke(3.8f,cap=StrokeCap.Round))
                }
                HomeGlyph.Check -> {square(4f,4f,40f,40f,7f);polygon(13f to 23f,21f to 31f,35f to 15f)}
                HomeGlyph.Scan -> {polygon(4f to 15f,4f to 4f,15f to 4f);polygon(33f to 4f,44f to 4f,44f to 15f);polygon(4f to 33f,4f to 44f,15f to 44f);polygon(33f to 44f,44f to 44f,44f to 33f);line(12f,24f,36f,24f)}
                HomeGlyph.Draw -> { val p=Path().apply {moveTo(3f,24f);cubicTo(28f,1f,42f,0f,26f,24f);cubicTo(6f,53f,29f,47f,45f,26f)};drawPath(p,color,style=stroke)}
                HomeGlyph.Book -> {val p=Path().apply{moveTo(24f,13f);quadraticBezierTo(13f,2f,4f,7f);lineTo(4f,39f);quadraticBezierTo(15f,36f,24f,42f);quadraticBezierTo(34f,36f,44f,39f);lineTo(44f,7f);quadraticBezierTo(34f,2f,24f,13f);close()};drawPath(p,color,style=stroke);line(24f,13f,24f,41f)}
                HomeGlyph.Folder -> {val p=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(p,color,style=stroke)}
                HomeGlyph.FolderFilled -> {val path=Path().apply{moveTo(4f,12f);quadraticBezierTo(4f,7f,9f,7f);lineTo(19f,7f);lineTo(25f,14f);lineTo(40f,14f);quadraticBezierTo(44f,14f,44f,19f);lineTo(44f,38f);quadraticBezierTo(44f,42f,39f,42f);lineTo(9f,42f);quadraticBezierTo(4f,42f,4f,37f);close()};drawPath(path,color)}
                HomeGlyph.Person -> {drawCircle(color,9f,Offset(24f,12f),style=stroke);drawArc(color,180f,180f,false,Offset(7f,24f),Size(34f,33f),style=stroke)}
                HomeGlyph.Briefcase -> {square(4f,14f,40f,30f,5f);square(16f,5f,16f,9f,3f);line(4f,24f,44f,24f);square(20f,21f,8f,8f,2f)}
                HomeGlyph.Tag -> {polygon(4f to 29f,28f to 5f,43f to 5f,43f to 20f,19f to 44f,close=true);drawCircle(color,3f,Offset(34f,14f))}
                HomeGlyph.Collection -> {polygon(4f to 18f,24f to 6f,44f to 18f,24f to 31f,close=true);polygon(4f to 30f,24f to 43f,44f to 30f)}
                HomeGlyph.Archive -> {square(5f,5f,38f,10f,2f);square(9f,15f,30f,28f,3f);line(19f,24f,29f,24f)}
                HomeGlyph.Home -> {polygon(4f to 21f,24f to 4f,44f to 21f,44f to 43f,31f to 43f,31f to 29f,17f to 29f,17f to 43f,4f to 43f,close=true)}
                HomeGlyph.HomeFilled -> {
                    val p=Path().apply { moveTo(4f,20f);lineTo(24f,3f);lineTo(44f,20f);lineTo(44f,43f);lineTo(31f,43f);lineTo(31f,29f);lineTo(17f,29f);lineTo(17f,43f);lineTo(4f,43f);close() }
                    drawPath(p,color)
                }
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
    "scene_main" -> if (dark) R.drawable.dark_scene_main else R.drawable.light_scene_main
    "scene_footer" -> if (dark) R.drawable.dark_scene_footer else R.drawable.light_scene_footer
    "blossom" -> if (dark) R.drawable.dark_compose_blossom else R.drawable.light_compose_blossom
    "leaf" -> if (dark) R.drawable.dark_leaf else R.drawable.light_leaf
    "compose_leaf" -> if (dark) R.drawable.dark_compose_leaf else R.drawable.light_compose_leaf
    "thumb" -> if(dark) listOf(R.drawable.dark_thumb1,R.drawable.dark_thumb2,R.drawable.dark_thumb3)[index-1]
               else listOf(R.drawable.light_thumb1,R.drawable.light_thumb2,R.drawable.light_thumb3)[index-1]
    else -> error("Unknown Home artwork kind: $kind")
}

@Composable
private fun Artwork(p: HomePalette, kind: String, modifier: Modifier, index: Int = 1, scale: ContentScale = ContentScale.FillBounds) {
    Image(painterResource(art(p.dark,kind,index)), null, modifier, contentScale=scale)
}
private fun Modifier.homeAction(enabled:Boolean, label:String, click:()->Unit):Modifier =
    if(enabled) this.semantics { contentDescription=label;role=Role.Button }.clickable(role=Role.Button,onClick=click)
    else this.semantics { contentDescription=label; role=Role.Button;disabled();stateDescription="Not available yet" }

/** One continuous UI-free illustration beneath every native element.
 * Adjacent, full-width source bands tile with exactly shared boundaries. No
 * separate background color, image matte, opaque deck, or blur is rendered. */
@Composable
private fun SceneBackdrop(p:HomePalette, modifier:Modifier) {
    val scene=ImageBitmap.imageResource(art(p.dark,"scene_main"))
    Canvas(modifier) {
        val w=size.width.roundToInt()
        val h=size.height.roundToInt()
        if(w>0 && h>0) {
            val bands=homeSceneBands(w,h)
            val source=intArrayOf(0,520,1190,1300,1455)
            val destination=intArrayOf(0,bands[0],bands[1],bands[2],h)
            for(i in 0 until 4) {
                val dh=destination[i+1]-destination[i]
                if(dh>0) drawImage(scene,srcOffset=IntOffset(0,source[i]),
                    srcSize=IntSize(scene.width,source[i+1]-source[i]),
                    dstOffset=IntOffset(0,destination[i]),
                    dstSize=IntSize(w,dh),filterQuality=FilterQuality.Medium)
            }
        }
    }
}

/** Content-driven reference gaps. Intrinsic note row count and native text sizes
 * determine Quick Access position; only the ornamental deck consumes surplus.
 * On compact or large-type layouts the whole canvas scrolls naturally. */
@Composable
private fun ReferenceColumn(z:HomeMeasure,p:HomePalette,content:@Composable ()->Unit) {
    Layout(content=content) { children,constraints ->
        val width=constraints.maxWidth
        val target=z.canvasHeight.roundToPx()
        require(children.size==6)
        val body=children.take(5).map { it.measure(Constraints(minWidth=width,maxWidth=width)) }
        val plan=homeSectionPlan(width,target,p.dark,body.map { it.height }.toIntArray())
        val deck=children[5].measure(Constraints(minWidth=width,maxWidth=width,minHeight=plan.deckHeight))
        layout(width,maxOf(plan.height,plan.positions[5]+deck.height)) {
            body.forEachIndexed { index,child->child.placeRelative(0,plan.positions[index]) }
            deck.placeRelative(0,plan.positions[5])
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
                            SceneBackdrop(p,Modifier.matchParentSize())
                            ReferenceColumn(z,p) {
                                Box(Modifier.fillMaxWidth()) {
                                    val accessible=LocalDensity.current.fontScale>1.40f
                                    Column(Modifier.fillMaxWidth().statusBarsPadding().padding(start=z.d(94),end=z.d(61))) {
                                        Spacer(Modifier.height(z.d(if(p.dark)4 else 10)))
                                        Row(Modifier.fillMaxWidth().padding(end=if(accessible)0.dp else z.d(if(p.dark)245 else 265)),
                                            verticalAlignment=Alignment.Top) {
                                            Artwork(p,"leaf",Modifier.width(z.d(if(p.dark)67 else 83)).height(z.d(if(p.dark)94 else 110)),scale=ContentScale.Fit)
                                            Spacer(Modifier.width(z.d(15)))
                                            Column(Modifier.weight(1f)) {
                                                HomeText("Grapsee",color=p.ink,fontSize=z.type(33),
                                                    lineHeight=z.type(36),fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif)
                                                HomeText("Notes",color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(if(p.dark)68 else 71),
                                                    lineHeight=z.type(73),fontWeight=FontWeight.Normal,
                                                    modifier=Modifier.semantics { heading() })
                                            }
                                        }
                                        if(accessible) Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End) {
                                            RoundAction(p,z,HomeGlyph.Search,"Search notes",true,showList)
                                            RoundAction(p,z,HomeGlyph.Bell,"Notifications",false,{})
                                        }
                                        Spacer(Modifier.height(z.d(14)))
                                        HomeText("Capture ideas, organise your thoughts,\nget things done.",fontSize=z.type(21),
                                            lineHeight=z.type(25),color=p.secondary)
                                        Spacer(Modifier.height(z.d(20)))
                                        Box(Modifier.width(z.d(62)).height(z.d(4)).background(
                                            Brush.horizontalGradient(listOf(p.goldEdge,p.gold)),RoundedCornerShape(4.dp)))
                                        Spacer(Modifier.height(z.d(8)))
                                    }
                                    if(!accessible) {
                                        val hit=z.d(85).coerceAtLeast(48.dp)
                                        val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
                                        val y=(z.d(if(p.dark)115 else 135)-hit/2).coerceAtLeast(safeTop)
                                        RoundAction(p,z,HomeGlyph.Search,"Search notes",true,showList,
                                            Modifier.offset(x=z.d(if(p.dark)761 else 717)-hit/2,y=y))
                                        RoundAction(p,z,HomeGlyph.Bell,"Notifications",false,{},
                                            Modifier.offset(x=z.d(if(p.dark)838 else 820)-hit/2,y=y))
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
                                    Column(Modifier.fillMaxWidth().padding(horizontal=z.d(94))) {
                                        HomeText(if(m.busy) "Opening notebook…" else m.error ?: "Notes unavailable.",color=p.ink,fontSize=z.type(21))
                                        if(!m.busy) TextButton(onClick=m::reload) { Text("Retry loading notes",color=p.gold) }
                                    }
                                } else {
                                    val recent=remember(m.notes){ searchNotes(m.notes,"").take(3) }
                                    if(recent.isEmpty()) {
                                        // A real empty notebook has one live entry point, never three fabricated notes.
                                        Column(Modifier.fillMaxWidth().padding(start=z.d(90),end=z.d(66))) {
                                            EmptyRecentRow(p,z,!m.busy) {onOpen(null)}
                                        }
                                    } else {
                                        Column(Modifier.fillMaxWidth().padding(start=z.d(90),end=z.d(66))
                                            .drawBehind {
                                                val x=z.d(9).toPx()
                                                val actualHeight=minOf(size.height,z.d(110*recent.size+9*(recent.size-1)).toPx())
                                                drawLine(p.goldEdge,Offset(x,0f),Offset(x,actualHeight),1.dp.toPx())
                                            }, verticalArrangement=Arrangement.spacedBy(z.d(9))) {
                                            recent.forEachIndexed { slot,n -> NoteRow(n,p,z,{onOpen(n)},{onDelete(n)},timeline=true,artIndex=slot+1) }
                                        }
                                    }
                                }
                                SectionTitle(p,z,HomeGlyph.Bloom,"Quick Access",false,{})
                                BoxWithConstraints(Modifier.fillMaxWidth().heightIn(min=z.d(392))) {
                                    // A tall/empty viewport must never turn these native
                                    // short arches into elongated placeholder columns.
                                    val archHeight=with(LocalDensity.current) {
                                        homeQuickArchHeight(z.width.roundToPx(),p.dark).toDp()
                                    }
                                    Row(Modifier.fillMaxWidth().padding(horizontal=z.d(80)),
                                        horizontalArrangement=Arrangement.spacedBy(z.d(17))) {
                                        listOf("Folders" to HomeGlyph.Folder,"Tags" to HomeGlyph.Tag,
                                            "Collections" to HomeGlyph.Collection,"Archive" to HomeGlyph.Archive).forEach { (label,glyph) ->
                                            QuickArch(p,z,label,glyph,archHeight,Modifier.weight(1f), if(label=="Folders") m.folders.size else null) { m.foldersOpen=true }
                                        }
                                    }
                                    Box(Modifier.align(Alignment.BottomEnd).padding(end=z.d(63),bottom=z.d(48))) {
                                        Box(Modifier.size(z.d(128).coerceAtLeast(48.dp))
                                            .homePlate(p,z.d(64),Plate.Floating,6.dp)
                                            .homeAction(m.readable && !m.busy,"Create note"){onOpen(null)},
                                            contentAlignment=Alignment.Center) {
                                            Glyph(HomeGlyph.Add,if(p.dark)p.ink else p.selectedInk,Modifier.size(z.d(49)))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    BottomRail(p,HomeMeasure(width),false,{ m.foldersOpen=true })
                }
            }
        }
    }
}

private enum class Plate { Primary, Floating, Selected, Glass, Rail, Round }
@Composable
private fun PlateBackground(p:HomePalette,radius:Dp,kind:Plate,modifier:Modifier) {
    Canvas(modifier) { paintPlate(p,radius,kind) }
}

/** Draw the intended button face and its soft border shadow in the same
 * canvas pass as the native children. Avoid elevation/clip graphics layers
 * around translucent faces: these can make rectangular descendant bounds
 * visible on the emulator compositor or on devices without hardware shadows. */
private fun Modifier.homePlate(p:HomePalette,radius:Dp,kind:Plate,shadow:Dp) =
    drawBehind {
        val r=radius.toPx()
        val depth=shadow.toPx()
        if(depth>0f) {
            for(step in 8 downTo 1) {
                val spread=depth*step/8f
                drawRoundRect(
                    color=(if(kind==Plate.Primary || kind==Plate.Floating) { if(p.dark) Color(0xffffbb67) else Color(0xffa77619) } else Color.Black).copy(alpha=if(kind==Plate.Primary || kind==Plate.Floating) .027f else if(p.dark).018f else .013f),
                    topLeft=Offset(-spread,depth*.42f-spread),
                    size=Size(size.width+spread*2,size.height+spread*2),
                    cornerRadius=CornerRadius(r+spread)
                )
            }
        }
        paintPlate(p,radius,kind)
    }

/** Sculpted native material: metallic outer bevel, inner reflected rim,
 * reference-sampled base and soft opposing highlights. No card/image controls. */
private fun DrawScope.paintPlate(p:HomePalette,radius:Dp,kind:Plate) {
    val r=radius.toPx()
    val dark=p.dark
    val accent=kind==Plate.Primary||kind==Plate.Floating
    val rail=kind==Plate.Rail
    val selected=kind==Plate.Selected
    val metal=if(dark) listOf(Color(0xff78532e),Color(0xffffe8b9),Color(0xff956239),Color(0xff4a321f),Color(0xffffd49a),Color(0xfffff2d4))
        else listOf(Color(0xffa36a0d),Color(0xfffff6c4),Color(0xffeeb84a),Color(0xff956010),Color(0xffffe69c),Color(0xfff0ae2e))
    fun rect(brush:Brush,inset:Float=0f) {
        if(size.width>inset*2&&size.height>inset*2)
            drawRoundRect(brush,topLeft=Offset(inset,inset),size=Size(size.width-inset*2,size.height-inset*2),
                cornerRadius=CornerRadius((r-inset).coerceAtLeast(0f)))
    }
    fun rim(brush:Brush,inset:Float,w:Float) {
        val d=inset+w/2
        if(size.width>d*2&&size.height>d*2)
            drawRoundRect(brush,topLeft=Offset(d,d),size=Size(size.width-2*d,size.height-2*d),
                cornerRadius=CornerRadius((r-d).coerceAtLeast(0f)),style=Stroke(w))
    }
    val diagonal=Brush.linearGradient(metal,start=Offset.Zero,end=Offset(size.width,size.height))
    val baseInset=if(accent)3.2.dp.toPx() else 0f
    if(accent) {
        // Filled, multistop metal bevel plus fine inner highlight; no heavy brown outline.
        rect(diagonal)
        rect(Brush.linearGradient(listOf(Color(0xfffbe7ac),Color(0xff81552b),Color(0xfffff3c9),Color(0xffbe8339)),
            start=Offset(0f,size.height),end=Offset(size.width,0f)),1.4.dp.toPx())
    }
    val stops=when(kind) {
        Plate.Primary -> if(dark) listOf(Color(0xffc7bcb8),Color(0xffa79a93),Color(0xffbda48d),Color(0xffe0c6a5),Color(0xffffedcb))
            else listOf(Color(0xffd4c184),Color(0xffa5a26c),Color(0xff85854e),Color(0xff666b33),Color(0xff575e2b))
        Plate.Floating -> if(dark) listOf(Color(0xffb28c60),Color(0xff66544a),Color(0xff38343a),Color(0xff6a4a32))
            else listOf(Color(0xffc9b875),Color(0xff9b9850),Color(0xff5e6b31),Color(0xff3e4a22))
        Plate.Selected -> if(dark) listOf(Color(0xff403934),Color(0xff292a2c),Color(0xff20262b),Color(0xff403329))
            else listOf(Color(0xffd4cc90),Color(0xffa8a767),Color(0xff848a46),Color(0xff747a36))
        Plate.Rail -> if(dark)listOf(Color(0xff29292b),Color(0xff17212d),Color(0xff131b26))
            else listOf(Color(0xfffff9f0),Color(0xfff7ebdc),Color(0xfffff8ef))
        Plate.Round -> if(dark)listOf(Color(0xff303c46).copy(alpha=.54f),Color(0xff202936).copy(alpha=.55f),Color(0xff27323d).copy(alpha=.50f))
            else listOf(Color(0xfffff9ef).copy(alpha=.82f),Color(0xfff3e2ce).copy(alpha=.75f),Color(0xfff8eddc).copy(alpha=.79f))
        Plate.Glass -> if(dark)listOf(Color(0xff273443).copy(alpha=.39f),Color(0xff152331).copy(alpha=.45f),Color(0xff111d2a).copy(alpha=.53f),Color(0xff202a36).copy(alpha=.43f))
            else listOf(Color(0xfffff7ee).copy(alpha=.98f),Color(0xfff8eee5).copy(alpha=.97f),Color(0xfffcf3eb).copy(alpha=.97f),Color(0xfff8ede4).copy(alpha=.96f))
    }
    rect(if(kind==Plate.Primary&&dark)Brush.verticalGradient(stops)
        else Brush.linearGradient(stops,start=Offset.Zero,end=Offset(size.width,size.height)),baseInset)
    val highlight=when {
        dark&&kind==Plate.Primary -> Color(0xfffff5df)
        dark -> Color(0xffffcb8b)
        kind==Plate.Primary||kind==Plate.Floating||selected -> Color(0xfffff1b5)
        else -> Color.White
    }
    rect(Brush.radialGradient(listOf(highlight.copy(alpha=when(kind){
        Plate.Primary->if(dark).52f else .62f;Plate.Floating->if(dark).85f else .67f;Plate.Selected->.19f;Plate.Glass->.12f;else->.24f
    }),Color.Transparent),center=Offset(size.width*.09f,size.height*.03f),radius=size.width*.63f),baseInset)
    if(accent||selected) {
        rect(Brush.radialGradient(listOf(Color(0xffffe1ad).copy(alpha=if(dark).94f else .48f),Color.Transparent),
            center=Offset(size.width*.88f,size.height*.99f),radius=size.width*.51f),baseInset)
        rect(Brush.radialGradient(listOf((if(dark)Color(0xff594540) else Color(0xff303a14)).copy(alpha=.24f),Color.Transparent),
            center=Offset(size.width*.86f,size.height*.13f),radius=size.width*.62f),baseInset)
    }
    if(accent){
        rim(diagonal,.32.dp.toPx(),1.2.dp.toPx())
        rim(Brush.linearGradient(listOf(Color(0xfffff6dd),Color(0xffc59c5e),Color(0xffffe0a8)),start=Offset.Zero,end=Offset(size.width,size.height)),
            baseInset+(.55.dp.toPx()),.85.dp.toPx())
        // Local white-gold glint along the lower bevel, not a uniform outline.
        rim(Brush.radialGradient(listOf(Color(0xfffffff1),Color(0xffffc975).copy(alpha=.7f),Color.Transparent),
            center=Offset(size.width*.86f,size.height*.98f),radius=size.width*.48f),baseInset*.43f,1.2.dp.toPx())
    } else if(rail) {
        rim(diagonal,.1.dp.toPx(),1.05.dp.toPx())
        rim(Brush.linearGradient(listOf(Color(0xfff8d39b).copy(alpha=.78f),Color(0xff87663c).copy(alpha=.36f),Color(0xffd5ac70).copy(alpha=.75f))),
            2.6.dp.toPx(),.65.dp.toPx())
    } else if(selected) {
        rim(Brush.linearGradient(if(dark)listOf(Color(0xff9a7650).copy(alpha=.62f),Color(0xff4c4033).copy(alpha=.18f),Color(0xffffc779))
            else listOf(Color(0xfffff7d4),Color(0xff918955),Color(0xffe4d38e))),0f,.85.dp.toPx())
    } else {
        rim(Brush.linearGradient(if(dark)listOf(Color(0xff9b855f).copy(alpha=.55f),Color(0xff58606a).copy(alpha=.61f),Color(0xff78654e).copy(alpha=.50f))
            else listOf(Color.White,Color(0xffebd8c5),Color.White)),0f,(if(dark) .65.dp else .9.dp).toPx())
    }
}

@Composable
private fun RoundAction(p:HomePalette,z:HomeMeasure,glyph:HomeGlyph,label:String,enabled:Boolean,action:()->Unit,modifier:Modifier=Modifier) {
    Box(modifier.size(z.d(85).coerceAtLeast(48.dp)).homeAction(enabled,label,action),
        contentAlignment=Alignment.Center) {
        Box(Modifier.size(z.d(if(p.dark)66 else 76)).homePlate(p,z.d(38),Plate.Round,if(p.dark)1.dp else 4.dp),contentAlignment=Alignment.Center) {
            Glyph(glyph,p.ink,Modifier.size(z.d(42)))
        }
    }
}

@Composable
private fun ActionCard(p:HomePalette,z:HomeMeasure,label:String,glyph:HomeGlyph?,enabled:Boolean,modifier:Modifier,action:()->Unit) {
    val primary=glyph==null
    val radius=z.d(if(primary)58 else 43)
    val ink=if(primary)p.selectedInk else p.ink
    val minHeight=z.d(if(primary)if(p.dark)171 else 178 else if(p.dark)134 else 151)
    Box(modifier.heightIn(min=minHeight)) {
        Box(Modifier.fillMaxWidth().heightIn(min=minHeight)
            .homePlate(p,radius,if(primary)Plate.Primary else Plate.Glass,
                if(primary)8.dp else if(p.dark)2.dp else 4.dp)
            .homeAction(enabled,label,action)) {
            Column(Modifier.fillMaxWidth().heightIn(min=minHeight).padding(horizontal=2.dp,vertical=z.d(11)),
                horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
                if(primary)Artwork(p,"compose_leaf",Modifier.width(z.d(72)).height(z.d(80)),scale=ContentScale.Fit)
                else Glyph(glyph!!,p.gold,Modifier.size(z.d(49)))
                Spacer(Modifier.height(z.d(if(primary)8 else 11)))
                HomeText(label,color=ink,fontSize=z.type(if(primary)29 else 23),
                    fontFamily=if(p.dark||primary)FontFamily.Serif else FontFamily.SansSerif,
                    textAlign=TextAlign.Center,fontWeight=FontWeight.Medium,maxLines=2,overflow=TextOverflow.Ellipsis)
            }
        }
        if(primary)Artwork(p,"blossom",Modifier.size(z.d(83)).align(if(p.dark)Alignment.TopStart else Alignment.TopEnd)
            .offset(x=z.d(if(p.dark)-14 else 12),y=-z.d(23)),scale=ContentScale.Fit)
    }
}

@Composable
private fun SectionTitle(p:HomePalette,z:HomeMeasure,glyph:HomeGlyph,label:String,viewAll:Boolean,action:()->Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min=z.d(49)).padding(horizontal=z.d(80)),verticalAlignment=Alignment.CenterVertically) {
        Glyph(glyph,p.gold,Modifier.size(z.d(43)))
        Spacer(Modifier.width(z.d(17)))
        HomeText(label,color=p.ink,fontFamily=FontFamily.Serif,fontSize=z.type(35),
            fontWeight=FontWeight.Medium,modifier=Modifier.semantics { heading() })
        if(viewAll) {
            Spacer(Modifier.weight(1f))
            Row(Modifier.heightIn(min=32.dp).clickable(onClick=action).padding(start=8.dp),verticalAlignment=Alignment.CenterVertically) {
            HomeText("View All",color=p.ink,fontSize=z.type(22),fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif)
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
private fun EmptyRecentRow(p:HomePalette,z:HomeMeasure,enabled:Boolean,create:()->Unit) {
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        Box(Modifier.width(z.d(38)).height(z.d(110)),contentAlignment=Alignment.CenterStart) {
            Box(Modifier.padding(start=z.d(9)).width(1.dp).fillMaxHeight().background(
                Brush.verticalGradient(listOf(Color.Transparent,p.goldEdge,Color.Transparent))))
            Glyph(HomeGlyph.Diamond,p.goldEdge,Modifier.size(z.d(18)))
        }
        Box(Modifier.weight(1f).heightIn(min=z.d(110))
            .homePlate(p,z.d(29),Plate.Glass,if(p.dark)1.dp else 3.dp)
            .homeAction(enabled,"Create your first note",create)) {
            Row(Modifier.fillMaxWidth().heightIn(min=z.d(110)).padding(z.d(7)),verticalAlignment=Alignment.CenterVertically) {
                val thumbShape=RoundedCornerShape(z.d(22))
                Box(Modifier.width(z.d(158)).height(z.d(97)).clip(thumbShape),contentAlignment=Alignment.Center) {
                    PlateBackground(p,z.d(22),Plate.Round,Modifier.matchParentSize())
                    Glyph(HomeGlyph.Book,p.gold,Modifier.size(z.d(46)))
                }
                Column(Modifier.weight(1f).padding(start=z.d(if(p.dark)32 else 22),end=z.d(6))) {
                    HomeText("No notes yet",color=p.ink,fontFamily=if(p.dark)FontFamily.SansSerif else FontFamily.Serif,
                        fontSize=z.type(27),fontWeight=FontWeight.SemiBold,lineHeight=z.type(31))
                    HomeText("Write your first note.",color=p.secondary,fontSize=z.type(21),lineHeight=z.type(24))
                }
                Glyph(HomeGlyph.Add,p.gold,Modifier.size(z.d(35)).padding(z.d(4)))
            }
        }
    }
}

@Composable
private fun NoteRow(n:Note,p:HomePalette,z:HomeMeasure,onOpen:()->Unit,onDelete:()->Unit,timeline:Boolean,artIndex:Int=1+Math.floorMod(n.id.hashCode(),3)) {
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        if(timeline) {
            Box(Modifier.width(z.d(38)).height(z.d(110)),contentAlignment=Alignment.CenterStart) {
                Box(Modifier.padding(start=z.d(9)).width(1.dp).fillMaxHeight().background(p.goldEdge))
                Glyph(HomeGlyph.Diamond,p.goldEdge,Modifier.size(z.d(18)))
            }
        }
        Box(Modifier.weight(1f).heightIn(min=z.d(110))
            .homePlate(p,z.d(29),Plate.Glass,if(p.dark)1.dp else 3.dp)) {
            Row(Modifier.fillMaxWidth().heightIn(min=z.d(110)),verticalAlignment=Alignment.CenterVertically) {
                Row(Modifier.weight(1f).clickable(role=Role.Button,onClick=onOpen)
                    .padding(z.d(7)),verticalAlignment=Alignment.CenterVertically) {
                    Artwork(p,"thumb",Modifier.width(z.d(158)).height(z.d(97)).clip(RoundedCornerShape(z.d(23))),
                        index=artIndex,scale=ContentScale.Crop)
                    Column(Modifier.weight(1f).padding(start=z.d(if(p.dark)32 else 22),end=z.d(4))) {
                        HomeText(n.displayTitle,color=p.ink,fontFamily=FontFamily.SansSerif,fontWeight=FontWeight.SemiBold,
                            fontSize=z.type(25),lineHeight=z.type(29),maxLines=1,overflow=TextOverflow.Ellipsis)
                        if(n.body.isNotBlank()) HomeText(n.body,color=p.secondary,fontSize=z.type(21),lineHeight=z.type(24),
                            maxLines=1,overflow=TextOverflow.Ellipsis)
                        Row(verticalAlignment=Alignment.CenterVertically) {
                            Glyph(HomeGlyph.Note,p.secondary,Modifier.size(z.d(20)))
                            Spacer(Modifier.width(z.d(8)))
                            HomeText(updatedLabel(n.updated),color=p.secondary,fontSize=z.type(20),lineHeight=z.type(23),
                                maxLines=1,overflow=TextOverflow.Ellipsis)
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
}

@Composable
private fun QuickArch(p:HomePalette,z:HomeMeasure,label:String,glyph:HomeGlyph,archHeight:Dp,modifier:Modifier,count:Int?=null,click:()->Unit={}) {
    val shape=RoundedCornerShape(topStartPercent=50,topEndPercent=50,bottomStartPercent=0,bottomEndPercent=0)
    // Only a delicate metallic outline and native content, directly over the
    // same uninterrupted panorama. No new cream/navy arch background, clipped
    // landscape image, opacity mask, or duplicated ornament strip.
    Box(modifier.heightIn(min=archHeight).clip(shape)
        .homeAction(count!=null,label,click)) {
        Canvas(Modifier.matchParentSize()) {
            for(inset in listOf(1.dp.toPx(),4.dp.toPx())) {
                val half=(size.width-inset*2)/2
                if(half<=0)continue
                val path=Path().apply{
                    moveTo(inset,size.height);lineTo(inset,half+inset)
                    arcTo(Rect(inset,inset,size.width-inset,2*half+inset),180f,180f,false)
                    lineTo(size.width-inset,size.height)
                }
                drawPath(path,Brush.verticalGradient(0f to p.goldEdge,.52f to p.goldEdge.copy(alpha=.76f),.88f to p.goldEdge.copy(alpha=.28f),1f to Color.Transparent),style=Stroke(if(inset>1.dp.toPx()) .65.dp.toPx() else 1.dp.toPx()))
            }
        }
        Column(Modifier.fillMaxWidth().padding(top=z.d(42),start=1.dp,end=1.dp),horizontalAlignment=Alignment.CenterHorizontally) {
            Glyph(glyph,p.gold,Modifier.size(z.d(46)))
            Spacer(Modifier.height(z.d(10)))
            HomeText(label,color=p.ink,fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif,fontSize=z.type(23),lineHeight=z.type(28),fontWeight=FontWeight.Medium,
                maxLines=2,overflow=TextOverflow.Ellipsis,textAlign=TextAlign.Center)
            HomeText(count?.toString() ?: "—",color=p.secondary,fontSize=z.type(22),lineHeight=z.type(25))
        }
    }
}
@Composable
private fun BottomRail(p:HomePalette,z:HomeMeasure,folders:Boolean,onSwitch:()->Unit,drawArt:Boolean=true) {
    Box(Modifier.fillMaxWidth()) {
        if(drawArt) Artwork(p,"scene_footer",Modifier.matchParentSize())
        Box(Modifier.fillMaxWidth().navigationBarsPadding().padding(start=z.d(58),end=z.d(58),top=z.d(4),bottom=z.d(24))
            .homePlate(p,z.d(75),Plate.Rail,if(p.dark)4.dp else 8.dp)) {
            Row(Modifier.fillMaxWidth().padding(horizontal=z.d(36),vertical=z.d(16)),horizontalArrangement=Arrangement.spacedBy(z.d(12))) {
                listOf("Notes" to HomeGlyph.Home,"Folders" to HomeGlyph.Folder,"Tags" to HomeGlyph.Tag,"More" to HomeGlyph.More)
                    .forEachIndexed { index,(title,glyph)->
                        val selected=index==(if(folders)1 else 0)
                        val item=RoundedCornerShape(z.d(45))
                        val ink=if(selected && !p.dark)p.selectedInk else p.ink
                        Box(Modifier.weight(1f).heightIn(min=z.d(110)).clip(item).testTag("tab-${title.lowercase()}")
                            .semantics { role=Role.Tab;this.selected=selected;contentDescription=title
                                if(index>1){disabled();stateDescription="Not available yet"} }
                            .then(if(index<2 && !selected) Modifier.clickable(role=Role.Tab,onClick=onSwitch) else Modifier)) {
                            if(selected)PlateBackground(p,z.d(45),Plate.Selected,Modifier.matchParentSize())
                            Column(Modifier.fillMaxWidth().heightIn(min=z.d(110)).padding(z.d(5)),
                                horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
                                Glyph(if(selected && index==0 && !p.dark)HomeGlyph.HomeFilled else if(selected && index==1)HomeGlyph.FolderFilled else glyph,if(selected && (p.dark || index==1))Color(0xffffdf9d) else ink,Modifier.size(z.d(43)))
                                Spacer(Modifier.height(z.d(8)))
                                HomeText(title,color=ink,fontSize=z.type(23),lineHeight=z.type(27),
                                    fontWeight=if(selected)FontWeight.Medium else FontWeight.Normal,
                                    fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif,maxLines=1)
                            }
                        }
                    }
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

private fun folderArt(dark:Boolean,index:Int):Int = if(dark)
    listOf(R.drawable.dark_folder_0,R.drawable.dark_folder_1,R.drawable.dark_folder_2,
        R.drawable.dark_folder_3,R.drawable.dark_folder_4,R.drawable.dark_folder_5)[index]
    else listOf(R.drawable.light_folder_0,R.drawable.light_folder_1,R.drawable.light_folder_2,
        R.drawable.light_folder_3,R.drawable.light_folder_4,R.drawable.light_folder_5)[index]

@Composable
fun NotesFolders(m:NotesModel) {
    val p=homePalette(isSystemInDarkTheme())
    var filter by rememberSaveable { mutableStateOf("all") }
    var search by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var alphabetical by rememberSaveable { mutableStateOf(false) }
    var options by rememberSaveable { mutableStateOf(false) }
    var creating by rememberSaveable { mutableStateOf(false) }
    var name by rememberSaveable { mutableStateOf("") }
    val close = { m.activeFolder=null; m.foldersOpen=false }
    val back = { when { creating -> creating=false; m.activeFolder!=null -> m.activeFolder=null
        search -> {search=false;query=""}; else -> close() } }
    BackHandler { back() }
    Box(Modifier.fillMaxSize().background(p.base),contentAlignment=Alignment.TopCenter) {
        BoxWithConstraints(Modifier.widthIn(max=570.dp).fillMaxSize()) {
            val z=HomeMeasure(maxWidth)
            Image(painterResource(if(p.dark)R.drawable.dark_folders_scene else R.drawable.light_folders_scene),
                null,Modifier.matchParentSize(),contentScale=ContentScale.FillBounds)
            Column(Modifier.fillMaxSize()) {
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    val detail=m.folders.firstOrNull { it.id==m.activeFolder }
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                        .padding(bottom=z.d(245))) {
                        Box(Modifier.fillMaxWidth().heightIn(min=z.d(333)).statusBarsPadding()) {
                            RoundAction(p,z,HomeGlyph.Back,"Back",true,back,Modifier.align(Alignment.TopStart)
                                .padding(start=z.d(58),top=z.d(31)))
                            Row(Modifier.align(Alignment.TopEnd).padding(end=z.d(59),top=z.d(13)),
                                horizontalArrangement=Arrangement.spacedBy(z.d(12))) {
                                RoundAction(p,z,HomeGlyph.Search,if(detail==null)"Search folders" else "Search notes",true,{search=!search;query=""})
                                RoundAction(p,z,HomeGlyph.Dots,"Folder options",detail==null,{options=!options})
                            }
                            Column(Modifier.padding(start=z.d(86),end=z.d(70),top=z.d(33))) {
                                Row(Modifier.padding(start=z.d(73)),verticalAlignment=Alignment.CenterVertically) {
                                    Artwork(p,"leaf",Modifier.size(z.d(61)),scale=ContentScale.Fit)
                                    Spacer(Modifier.width(z.d(8)))
                                    HomeText("Grapsee Notes",p.ink,z.type(33),fontFamily=FontFamily.Serif)
                                }
                                HomeText(detail?.name ?: "Folders",p.ink,z.type(71),
                                    Modifier.padding(start=z.d(73)).semantics { heading() },fontFamily=FontFamily.Serif,
                                    maxLines=2,overflow=TextOverflow.Ellipsis)
                                HomeText(if(detail==null)"Organise your notes into meaningful spaces." else "Notes in this folder.",
                                    p.secondary,z.type(25))
                                Spacer(Modifier.height(z.d(16)))
                                Box(Modifier.width(z.d(110)).height(z.d(5)).background(
                                    Brush.horizontalGradient(listOf(p.goldEdge,p.gold,Color.Transparent)),RoundedCornerShape(4.dp)))
                            }
                        }
                        if(options && detail==null) Row(Modifier.fillMaxWidth().padding(horizontal=z.d(65)),verticalAlignment=Alignment.CenterVertically) {
                            TextButton(onClick={alphabetical=!alphabetical;options=false}) { Text(if(alphabetical)"Original order" else "Sort by name",color=p.ink) }
                            TextButton(onClick={options=false;creating=true}) { Text("New folder",color=p.ink) }
                        }
                        if(search) OutlinedTextField(query,{query=it},singleLine=true,label={Text(if(detail==null)"Find a folder" else "Search notes")},
                            modifier=Modifier.fillMaxWidth().padding(horizontal=z.d(66)))
                        if(!m.readable) {
                            Text(m.error ?: "Opening notebook…",Modifier.padding(24.dp),color=p.ink)
                            if(!m.busy) TextButton(onClick=m::reload){Text("Retry")}
                        } else if(detail!=null) {
                            val entries=searchNotes(m.notes.filter { it.folderId==detail.id },query)
                            if(entries.isEmpty()) Text("No notes in this folder yet.",Modifier.padding(24.dp),color=p.ink)
                            entries.forEach { note ->
                                Column(Modifier.fillMaxWidth().padding(horizontal=z.d(65),vertical=8.dp)
                                    .homeAction(true,note.displayTitle){ m.open(note) }.padding(8.dp)) {
                                    HomeText(note.displayTitle,p.ink,z.type(36),fontFamily=FontFamily.Serif)
                                    HomeText(note.body,p.secondary,z.type(24),maxLines=2,overflow=TextOverflow.Ellipsis)
                                }
                            }
                        } else {
                            Row(Modifier.fillMaxWidth().padding(horizontal=z.d(63)),
                                horizontalArrangement=Arrangement.spacedBy(z.d(15))) {
                                listOf("all" to "All Folders","personal" to "Personal","work" to "Work","study" to "Study").forEachIndexed { index,(id,label)->
                                    val selected=filter==id
                                    val shape=RoundedCornerShape(z.d(40))
                                    val ink=if(selected && !p.dark)p.selectedInk else p.ink
                                    Box(Modifier.weight(if(index==0)1.18f else 1f).heightIn(min=maxOf(44.dp,z.d(71)))
                                        .clip(shape).border(1.dp,p.goldEdge,shape)
                                        .homeAction(true,label){filter=id},contentAlignment=Alignment.Center) {
                                        if(selected) PlateBackground(p,z.d(40),Plate.Selected,Modifier.matchParentSize())
                                        Row(Modifier.padding(horizontal=z.d(8),vertical=z.d(7)),verticalAlignment=Alignment.CenterVertically,
                                            horizontalArrangement=Arrangement.spacedBy(z.d(8))) {
                                            Glyph(listOf(HomeGlyph.Folder,HomeGlyph.Person,HomeGlyph.Briefcase,HomeGlyph.Book)[index],if(p.dark)p.gold else ink,Modifier.size(z.d(34)))
                                            HomeText(label,ink,z.type(24),fontFamily=if(p.dark)FontFamily.Serif else FontFamily.SansSerif,maxLines=2)
                                        }
                                    }
                                }
                            }
                            Spacer(Modifier.height(z.d(35)))
                            val visible=m.folders.filter { (filter=="all" || it.id==filter) && it.name.contains(query.trim(),true) }
                            val rows=if(alphabetical)visible.sortedBy { it.name.lowercase() } else visible
                            if(rows.isEmpty()) Text("No matching folders.",Modifier.padding(24.dp),color=p.ink)
                            rows.forEach { folder ->
                                val count=m.notes.count { it.folderId==folder.id }
                                val shape=RoundedCornerShape(z.d(28))
                                Column(Modifier.fillMaxWidth().padding(horizontal=z.d(63))) {
                                    Row(Modifier.fillMaxWidth().heightIn(min=z.d(118)).then(if(p.dark)
                                        Modifier.clip(shape).background(Color(0xff15202d).copy(alpha=.63f)).border(1.dp,Color(0xff39414a),shape)
                                        else Modifier).homeAction(true,"Folder ${folder.name}, $count "+if(count==1)"note" else "notes"){m.activeFolder=folder.id;query="";search=false},
                                        verticalAlignment=Alignment.CenterVertically) {
                                        Image(painterResource(folderArt(p.dark,folder.art)),null,Modifier.padding(start=z.d(35))
                                            .width(z.d(132)).height(z.d(98)),contentScale=ContentScale.Fit)
                                        Spacer(Modifier.width(z.d(35)))
                                        Column(Modifier.weight(1f).padding(vertical=z.d(10))) {
                                            HomeText(folder.name,p.ink,z.type(36),fontFamily=FontFamily.Serif,fontWeight=FontWeight.Medium,maxLines=2,overflow=TextOverflow.Ellipsis)
                                            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(z.d(13))) {
                                                Glyph(HomeGlyph.Note,p.gold,Modifier.size(z.d(25)))
                                                HomeText("$count "+if(count==1)"note" else "notes",p.secondary,z.type(25))
                                            }
                                        }
                                        Canvas(Modifier.padding(end=z.d(29)).size(z.d(25))) {
                                            val w=size.width;val h=size.height
                                            drawLine(p.gold,Offset(w*.25f,h*.12f),Offset(w*.7f,h*.5f),3.1f,StrokeCap.Round)
                                            drawLine(p.gold,Offset(w*.7f,h*.5f),Offset(w*.25f,h*.88f),3.1f,StrokeCap.Round)
                                        }
                                    }
                                    if(!p.dark) HorizontalDivider(color=Color(0xffd6c6b2).copy(alpha=.6f),thickness=.7.dp)
                                    Spacer(Modifier.height(z.d(9)))
                                }
                            }
                        }
                    }
                    if(m.readable && !m.busy) Box(Modifier.align(Alignment.BottomEnd)
                        .padding(end=z.d(67),bottom=z.d(107)).size(maxOf(48.dp,z.d(132)))
                        .homePlate(p,z.d(66),Plate.Floating,6.dp)
                        .homeAction(true,if(detail==null)"Create folder" else "Create note") { if(detail==null) {name="";creating=true} else m.open(null,detail.id) },
                        contentAlignment=Alignment.Center) {
                        Glyph(HomeGlyph.Add,if(p.dark)p.ink else p.selectedInk,Modifier.size(z.d(49)))
                    }
                }
                BottomRail(p,z,true,close,false)
            }
            if(creating) Box(Modifier.matchParentSize(),contentAlignment=Alignment.BottomCenter) {
                Box(Modifier.matchParentSize().background(Color.Black.copy(alpha=.40f)).clickable { creating=false })
                val valid=name.trim().isNotEmpty() && name.trim().length<=120 && m.folders.none { it.name.equals(name.trim(),true) }
                Column(Modifier.fillMaxWidth().imePadding().navigationBarsPadding().padding(16.dp)
                    .clip(RoundedCornerShape(24.dp)).background(p.surface).padding(20.dp)) {
                    HomeText("New folder",p.ink,24.sp,fontFamily=FontFamily.Serif)
                    OutlinedTextField(name,{name=it},label={Text("Folder name")},singleLine=true,modifier=Modifier.fillMaxWidth())
                    if(name.isNotBlank() && !valid) Text("Choose a unique name up to 120 characters.",color=p.ink)
                    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End) {
                        TextButton(onClick={creating=false}) { Text("Cancel") }
                        Button(enabled=valid && !m.busy,onClick={m.createFolder(name); creating=false; filter="all";query=""}) { Text("Create") }
                    }
                }
            }
        }
    }
}
