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
import androidx.compose.foundation.horizontalScroll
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

private enum class ExpandedGlyph { Search, Bell, Check, Scan, Draw, Book, Folder, FolderFilled, Person, Briefcase, Tag, Collection, Archive, Home, HomeFilled, More, Add, Arrow, Note, Dots, Diamond, Bloom, Back }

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
    val resource=remember(kind,s.dark) { context.resources.getIdentifier(prefix+"expanded_"+kind+"_scene","drawable",context.packageName).takeIf{it!=0} ?: context.resources.getIdentifier(prefix+"folders_scene","drawable",context.packageName) }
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
    Row(modifier.heightIn(min=s.d(66)).expPlate(s,selected,36).clickable(enabled=enabled,role=Role.Button,onClick=action).semantics{if(!enabled)disabled()}.padding(horizontal=s.d(18),vertical=s.d(10)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(9),Alignment.CenterHorizontally)){
        val color=if(selected)s.selectedText else s.ink
        if(icon!=null)ExpandedIcon(icon,color,Modifier.size(s.d(30)))
        ExpText(s,label,25,color=color,max=1)
    }
}
@Composable
private fun ExpCircle(s:ExpandedStyle,label:String,icon:ExpandedGlyph,tag:String="",action:()->Unit){
    Box(Modifier.size(s.d(70)).expPlate(s,false,48).clickable(role=Role.Button,onClick=action).semantics{contentDescription=label}.then(if(tag.isBlank())Modifier else Modifier.testTag(tag)),contentAlignment=Alignment.Center){
        ExpandedIcon(icon,s.ink,Modifier.size(s.d(34)))
    }
}
@Composable
private fun ExpHeader(s:ExpandedStyle,title:String,subtitle:String,onBack:()->Unit,actions:@Composable RowScope.()->Unit={}){
    Column(Modifier.fillMaxWidth()){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
            ExpCircle(s,"Back",ExpandedGlyph.Back,"expanded-back",onBack)
            ExpArt(s,"leaf",Modifier.size(s.d(61)),ContentScale.Fit)
            ExpText(s,"Grapsee Notes",31,true,modifier=Modifier.weight(1f))
            actions()
        }
        Spacer(Modifier.height(s.d(8)))
        ExpText(s,title,if(title.length>24)51 else 65,true,bold=true)
        if(subtitle.isNotBlank())ExpText(s,subtitle,25,color=s.muted)
        Spacer(Modifier.height(s.d(18)))
        Box(Modifier.width(s.d(90)).height(s.d(3)).background(s.gold,RoundedCornerShape(s.d(2))))
        Spacer(Modifier.height(s.d(20)))
    }
}
@Composable
private fun ExpRail(s:ExpandedStyle,selected:String,onRoot:(String)->Unit,modifier:Modifier=Modifier){
    Row(modifier.fillMaxWidth().height(s.d(136)).expPlate(s,false,76).padding(s.d(12)),horizontalArrangement=Arrangement.SpaceEvenly,verticalAlignment=Alignment.CenterVertically){
        listOf("Notes" to ExpandedGlyph.Home,"Folders" to ExpandedGlyph.Folder,"Tags" to ExpandedGlyph.Tag,"More" to ExpandedGlyph.More).forEach{(label,icon)->
            val current=label.lowercase()==selected
            Column(Modifier.weight(1f).height(s.d(110)).then(if(current)Modifier.expPlate(s,true,58) else Modifier).clickable(role=Role.Tab){onRoot(label.lowercase())}.semantics{contentDescription=label;this.selected=current}.testTag("tab-"+label.lowercase()),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                ExpandedIcon(icon,if(current)s.selectedText else s.ink,Modifier.size(s.d(39)))
                ExpText(s,label,24,color=if(current)s.selectedText else s.ink)
            }
        }
    }
}
@Composable
private fun ExpSection(s:ExpandedStyle,title:String,icon:ExpandedGlyph,action:String?=null,onClick:()->Unit={}){
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(14)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(34)));ExpText(s,title,32,true,bold=true,modifier=Modifier.weight(1f))
        if(action!=null)ExpText(s,action,24,modifier=Modifier.clickable(onClick=onClick).padding(s.d(10)))
    }
}
@Composable
private fun ExpField(s:ExpandedStyle,value:String,onValue:(String)->Unit,hint:String,modifier:Modifier=Modifier,single:Boolean=true){
    OutlinedTextField(value,onValue,modifier.fillMaxWidth(),placeholder={ExpText(s,hint,24,color=s.muted)},singleLine=single,minLines=if(single)1 else 3,textStyle=TextStyle(fontSize=s.t(27),color=s.ink),shape=RoundedCornerShape(s.d(14)),colors=OutlinedTextFieldDefaults.colors(focusedTextColor=s.ink,unfocusedTextColor=s.ink,focusedBorderColor=s.gold,unfocusedBorderColor=s.edge,focusedContainerColor=s.panel,unfocusedContainerColor=s.panel))
}
private val expColors=listOf(Color(0xff777844),Color(0xff9eaa91),Color(0xff8ca5ac),Color(0xffc28e72),Color(0xffd4aa6a),Color(0xffa49aaf),Color(0xffd7a59b))
private val expIcons=listOf(ExpandedGlyph.Folder,ExpandedGlyph.Book,ExpandedGlyph.Draw,ExpandedGlyph.Note,ExpandedGlyph.Collection,ExpandedGlyph.Bloom,ExpandedGlyph.Person,ExpandedGlyph.Diamond,ExpandedGlyph.Scan,ExpandedGlyph.Note,ExpandedGlyph.Book,ExpandedGlyph.Briefcase,ExpandedGlyph.Tag,ExpandedGlyph.Dots)
@Composable
private fun ExpCreate(s:ExpandedStyle,m:NotesModel,onBack:()->Unit){
    var name by rememberSaveable{mutableStateOf("")};var color by rememberSaveable{mutableIntStateOf(0)};var icon by rememberSaveable{mutableIntStateOf(0)};var description by rememberSaveable{mutableStateOf("")};var cover by rememberSaveable{mutableIntStateOf(-1)};var pending by rememberSaveable{mutableStateOf<String?>(null)}
    LaunchedEffect(m.busy,m.folders,pending){ if(!m.busy && pending!=null){if(m.folders.any{it.name.equals(pending,true)})onBack();pending=null} }
    ExpHeader(s,"Create Folder","Set up a new folder to organise your notes.",onBack)
    Box(Modifier.fillMaxWidth().height(s.d(216)),contentAlignment=Alignment.Center){
        ExpArt(s,"expand_create_hero",Modifier.size(s.d(380),s.d(238)),ContentScale.Fit)
        if(icon!=0)ExpandedIcon(expIcons[icon],expColors[color],Modifier.align(Alignment.Center).size(s.d(64)))
    }
    ExpSection(s,"Folder Name *",ExpandedGlyph.Folder)
    ExpField(s,name,{name=it.take(120)},"e.g. Reading, Projects, Ideas...",Modifier.testTag("create-folder-name"))
    ExpSection(s,"Folder Colour",ExpandedGlyph.Bloom)
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
        expColors.forEachIndexed{i,c->Box(Modifier.size(s.d(76)).clip(RoundedCornerShape(s.d(16))).background(c).then(if(i==color)Modifier.border(s.d(4),s.gold,RoundedCornerShape(s.d(16)))else Modifier).clickable{color=i}.semantics{contentDescription="Folder colour "+i;selected=i==color},contentAlignment=Alignment.Center){
            if(i==color)ExpandedIcon(ExpandedGlyph.Check,Color.White,Modifier.size(s.d(35)))
        }}
    }
    ExpSection(s,"Folder Icon",ExpandedGlyph.Collection)
    expIcons.chunked(7).forEachIndexed{r,items->
        Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)),horizontalArrangement=Arrangement.SpaceBetween){
            items.forEachIndexed{c,g->val index=r*7+c;Box(Modifier.size(s.d(94),s.d(69)).expPlate(s,index==icon,20).clickable{icon=index}.semantics{contentDescription="Folder icon "+g.name;selected=index==icon},contentAlignment=Alignment.Center){ExpandedIcon(g,if(icon==index)s.selectedText else s.ink,Modifier.size(s.d(37)))}}
        }
    }
    ExpSection(s,"Description (Optional)",ExpandedGlyph.Note)
    ExpField(s,description,{description=it.take(160)},"Add a short description for this folder...",single=false)
    ExpText(s,"${description.length}/160",18,color=s.muted,modifier=Modifier.alignForCounter())
    ExpSection(s,"Cover Artwork (Optional)",ExpandedGlyph.Scan)
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(11))){
        Box(Modifier.weight(1f).height(s.d(139)).expPlate(s,cover<0,16).clickable{cover=-1},contentAlignment=Alignment.Center){ExpText(s,"None",24,color=if(cover<0)s.selectedText else s.ink)}
        (0..3).forEach{i->Box(Modifier.weight(1f).height(s.d(139)).expPlate(s,cover==i,16).clickable{cover=i}.semantics{contentDescription="Cover artwork "+(i+1);selected=cover==i}){
            ExpArt(s,"expand_cover_"+i,Modifier.fillMaxSize(),ContentScale.Crop)
            if(cover==i)ExpandedIcon(ExpandedGlyph.Check,s.gold,Modifier.align(Alignment.TopEnd).size(s.d(34)))
        }}
    }
    Spacer(Modifier.height(s.d(24)))
    val valid=name.trim().isNotEmpty()&&m.snapshot().folders.none{it.name.equals(name.trim(),true)}
    ExpButton(s,"Save Folder",ExpandedGlyph.Folder,true,Modifier.fillMaxWidth().height(s.d(105)).testTag("save-folder"),valid&&!m.busy){pending=name.trim();m.createFolder(name.trim(),color,icon,description.trim(),cover)}
    if(name.isNotBlank()&&!valid&&pending==null)ExpText(s,"Choose a unique folder name.",23,color=s.muted)
    m.error?.let{ExpText(s,it,24,color=s.gold)}
}
private fun Modifier.alignForCounter()=this.fillMaxWidth().padding(top=2.dp)
private fun expTime(stamp:Long)=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(Date(stamp))
@Composable
private fun ExpNoteRow(s:ExpandedStyle,n:Note,snap:NotebookSnapshot,m:NotesModel,onOpen:()->Unit,index:Int){
    var menu by remember{mutableStateOf(false)}
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)).expPlate(s,false,23).clickable(role=Role.Button,onClick=onOpen).semantics{contentDescription="Note "+n.displayTitle}.padding(s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
        ExpArt(s,"expand_thumb_"+(index%8),Modifier.size(s.d(177),s.d(106)).clip(RoundedCornerShape(s.d(16))),ContentScale.Crop)
        Column(Modifier.weight(1f)){
            ExpText(s,n.displayTitle,27,true,bold=true,max=1)
            ExpText(s,n.body,21,color=s.muted,max=2)
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(8))){
                ExpandedIcon(ExpandedGlyph.Note,s.gold,Modifier.size(s.d(23)));ExpText(s,expTime(n.updated),18,color=s.muted,max=1)
            }
            val tags=snap.tags.filter{it.id in n.tags}
            if(tags.isNotEmpty())ExpText(s,tags.joinToString("  ·  "){it.name},18,color=s.gold,max=1)
        }
        Column(horizontalAlignment=Alignment.CenterHorizontally){
            ExpText(s,if(n.pinned)"★" else if(n.favorite)"☆" else "☆",31,color=s.gold,modifier=Modifier.clickable{m.setNoteMetadata(n.id,favorite=!n.favorite)}.semantics{contentDescription=if(n.favorite)"Remove favorite" else "Add favorite"})
            Box{
                ExpandedIcon(ExpandedGlyph.Dots,s.ink,Modifier.size(s.d(36)).clickable{menu=true}.semantics{contentDescription="Note options"})
                DropdownMenu(menu,{menu=false}){
                    DropdownMenuItem(text={Text(if(n.pinned)"Unpin" else "Pin")},onClick={m.setNoteMetadata(n.id,pinned=!n.pinned);menu=false})
                    DropdownMenuItem(text={Text(if(n.favorite)"Remove favorite" else "Favorite")},onClick={m.setNoteMetadata(n.id,favorite=!n.favorite);menu=false})
                    DropdownMenuItem(text={Text(if(n.archived)"Restore from archive" else "Archive")},onClick={m.setNoteMetadata(n.id,archived=!n.archived);menu=false})
                    DropdownMenuItem(text={Text("Edit note")},onClick={menu=false;m.open(n)})
                }
            }
        }
    }
}
@Composable
private fun ExpSearch(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit){
    val query=m.query;var filter by rememberSaveable{mutableIntStateOf(0)}
    ExpHeader(s,"Search","Find notes, folders, tags and more.",onBack)
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Box(Modifier.weight(1f)){ExpField(s,query,{m.query=it},"Search your notes...",Modifier.testTag("search-input"))}
        val keyboard=androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
        ExpCircle(s,"Search",ExpandedGlyph.Search,"search-submit"){if(query.isNotBlank())m.recordSearch(query.trim());keyboard?.hide()}
    }
    Spacer(Modifier.height(s.d(19)))
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(s.d(7))){
        listOf("All","Notes","Folders","Tags","Collections").forEachIndexed{i,label->ExpButton(s,label,selected=i==filter,modifier=Modifier.weight(1f)){filter=i}}
    }
    ExpSection(s,"Recent Searches",ExpandedGlyph.Search,"Clear"){m.clearSearches()}
    if(snap.recentSearches.isEmpty())ExpText(s,"No recent searches",24,color=s.muted)else
        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(s.d(10))){
            snap.recentSearches.take(8).forEach{term->ExpButton(s,term,ExpandedGlyph.Search){m.query=term;m.recordSearch(term)}}
        }
    val result=searchNotebook(snap,query)
    val notes=if(filter==0||filter==1)result.notes else emptyList()
    val folders=if(filter==0||filter==2)result.folders else emptyList()
    val tags=if(filter==0||filter==3)result.tags else emptyList()
    val collections=if(filter==0||filter==4)result.collections else emptyList()
    ExpSection(s,"Results (${notes.size+folders.size+tags.size+collections.size})",ExpandedGlyph.Note)
    notes.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{if(query.isNotBlank())m.recordSearch(query.trim());onNavigate(ExpandedDestination.Detail(n.id))},i)}
    folders.forEach{f->ExpSimpleRow(s,f.name,"${snap.notes.count{it.folderId==f.id}} notes",ExpandedGlyph.Folder){onRoot("folder:"+f.id)}}
    tags.forEach{t->ExpSimpleRow(s,t.name,"${snap.notes.count{t.id in it.tags}} notes",ExpandedGlyph.Tag){onNavigate(ExpandedDestination.Collection("tag:"+t.id))}}
    collections.forEach{c->ExpSimpleRow(s,c.name,c.description,ExpandedGlyph.Collection){onNavigate(ExpandedDestination.Collection(c.id))}}
    if(notes.isEmpty()&&folders.isEmpty()&&tags.isEmpty()&&collections.isEmpty())ExpText(s,"No matching results.",26,color=s.muted)
}
@Composable
private fun ExpSimpleRow(s:ExpandedStyle,title:String,subtitle:String,icon:ExpandedGlyph,thumb:Int=0,tag:String="",onClick:()->Unit){
    Row(Modifier.fillMaxWidth().padding(bottom=s.d(12)).expPlate(s,false,24).then(if(tag.isBlank())Modifier else Modifier.testTag(tag)).clickable(role=Role.Button,onClick=onClick).padding(s.d(14)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
        if(thumb>0)ExpArt(s,"expand_thumb_"+(thumb-1),Modifier.size(s.d(179),s.d(106)).clip(RoundedCornerShape(s.d(12))),ContentScale.Crop)
        ExpandedIcon(icon,s.gold,Modifier.size(s.d(38)))
        Column(Modifier.weight(1f)){ExpText(s,title,31,true,bold=true);ExpText(s,subtitle,22,color=s.muted,max=2)}
        ExpText(s,"›",43,color=s.gold)
    }
}
private val expSmart=listOf(Triple("today","Today","Notes created or edited today"),Triple("favorites","Favorites","Your pinned and starred notes"),Triple("recent","Recent","Recently viewed and updated notes"),Triple("archived","Archived","Your archived notes and collections"))
@Composable
private fun ExpTags(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    var adding by remember{mutableStateOf(false)};var editing by remember{mutableStateOf(false)};var name by remember{mutableStateOf("")};var color by remember{mutableIntStateOf(0)}
    ExpHeader(s,"Tags & Smart Collections","Organise with tags and automatic collections.",onBack,{ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)}})
    ExpSection(s,"My Tags (${snap.tags.size})",ExpandedGlyph.Tag,"Manage"){adding=true}
    snap.tags.chunked(4).forEach{chunk->Row(Modifier.fillMaxWidth().padding(bottom=s.d(10)),horizontalArrangement=Arrangement.spacedBy(s.d(10))){chunk.forEach{tag->
        ExpButton(s,tag.name,ExpandedGlyph.Tag,modifier=Modifier.weight(1f)){onNavigate(ExpandedDestination.Collection("tag:"+tag.id))}
    };repeat(4-chunk.size){Spacer(Modifier.weight(1f))}}}
    ExpButton(s,"Add Tag",ExpandedGlyph.Add,modifier=Modifier.testTag("add-tag")){name="";adding=true}
    ExpSection(s,"Smart Collections",ExpandedGlyph.Collection,"Manage"){editing=true}
    expSmart.forEachIndexed{i,(id,title,desc)->ExpSimpleRow(s,title,desc+" · "+collectionNotes(snap,id).size+" notes",listOf(ExpandedGlyph.Check,ExpandedGlyph.Diamond,ExpandedGlyph.Note,ExpandedGlyph.Archive)[i],i%4+1,"collection-"+id){onNavigate(if(id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(id))}}
    snap.collections.forEach{c->ExpSimpleRow(s,c.name,c.description+" · "+collectionNotes(snap,c.id).size+" notes",ExpandedGlyph.Collection,1,"collection-"+c.id){onNavigate(ExpandedDestination.Collection(c.id))}}
    ExpButton(s,"Add Collection",ExpandedGlyph.Add,modifier=Modifier.testTag("add-collection")){editing=true}
    if(adding)AlertDialog(onDismissRequest={adding=false},title={Text("Add Tag")},text={Column{ExpField(s,name,{name=it.take(60)},"Tag name",Modifier.testTag("tag-name"));Row(horizontalArrangement=Arrangement.spacedBy(5.dp)){expColors.forEachIndexed{i,c->Box(Modifier.size(28.dp).background(c,CircleShape).clickable{color=i}.then(if(color==i)Modifier.border(2.dp,s.gold,CircleShape)else Modifier))}}}},confirmButton={TextButton(onClick={m.createTag(name.trim(),color);name="";adding=false},enabled=name.isNotBlank()&&snap.tags.none{it.name.equals(name.trim(),true)}&&!m.busy,modifier=Modifier.testTag("save-tag")){Text("Save")}},dismissButton={TextButton(onClick={adding=false}){Text("Cancel")}})
    if(editing)ExpCollectionDialog(s,m,snap,null){editing=false}
}
@Composable
private fun ExpCollectionDialog(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,collection:NoteCollection?,close:()->Unit){
    var name by remember{mutableStateOf(collection?.name.orEmpty())};var description by remember{mutableStateOf(collection?.description.orEmpty())};var ids by remember{mutableStateOf(collection?.tagIds.orEmpty().toSet())};var all by remember{mutableStateOf(collection?.requireAll?:false)}
    AlertDialog(onDismissRequest=close,title={Text(if(collection==null)"Add Collection" else "Edit Collection")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        ExpField(s,name,{name=it.take(80)},"Collection name",Modifier.testTag("collection-name"));ExpField(s,description,{description=it.take(160)},"Description",single=false)
        Text("Matching tags");snap.tags.forEach{t->Row(verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in ids,{ids=if(it)ids+t.id else ids-t.id},modifier=Modifier.testTag("collection-tag-"+t.name));Text(t.name)}}
        Row(verticalAlignment=Alignment.CenterVertically){Checkbox(all,{all=it});Text("Require every selected tag")}
    }},confirmButton={TextButton(onClick={m.saveCollection(collection?.id,name.trim(),description.trim(),ids.toList(),all);close()},enabled=name.isNotBlank()&&snap.collections.none{it.id!=collection?.id&&it.name.equals(name.trim(),true)}&&!m.busy,modifier=Modifier.testTag("save-collection")){Text("Save")}},dismissButton={TextButton(onClick=close){Text("Cancel")}})
}
@Composable
private fun ExpCollection(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val custom=snap.collections.firstOrNull{it.id==id};val tag=snap.tags.firstOrNull{"tag:"+it.id==id}
    val smart=expSmart.firstOrNull{it.first==id};val title=custom?.name?:tag?.name?:smart?.second?:"Collection"
    val notes=if(tag!=null)snap.notes.filter{tag.id in it.tags&&!it.archived} else collectionNotes(snap,id)
    var filter by remember{mutableStateOf(false)};var sorting by remember{mutableStateOf(false)};var nameSort by remember{mutableStateOf(false)};var grid by remember{mutableStateOf(false)};var edit by remember{mutableStateOf(false)};var query by remember{mutableStateOf("")}
    ExpHeader(s,title,custom?.description?:smart?.third?:"Notes with this tag.",onBack,{ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)}})
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(12))){ExpButton(s,"${notes.size} Notes",ExpandedGlyph.Note){};if(custom!=null)ExpButton(s,"Edit Collection",ExpandedGlyph.Draw){edit=true}}
    Spacer(Modifier.height(s.d(18)))
    Row(Modifier.fillMaxWidth().expPlate(s,false,24).padding(s.d(20)),horizontalArrangement=Arrangement.spacedBy(s.d(20))){
        Column(Modifier.weight(1f)){ExpText(s,"Collection Type",24,bold=true);ExpText(s,"Smart Collection",26,true)}
        Column(Modifier.weight(1.5f)){ExpText(s,"Matching Rules",24,bold=true);ExpText(s,if(custom!=null)snap.tags.filter{it.id in custom.tagIds}.joinToString(if(custom.requireAll)" + " else " or "){it.name}.ifBlank{"All active notes"}else smart?.third?:"Tag: "+tag?.name,21)}
    }
    Spacer(Modifier.height(s.d(12)))
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(12))){
        ExpButton(s,"Add Note",ExpandedGlyph.Draw,true,Modifier.weight(1f)){m.openInCollection(id)}
        ExpButton(s,"Filter",ExpandedGlyph.Search,filter,Modifier.weight(1f)){filter=!filter}
        Box(Modifier.weight(1f)){ExpButton(s,"Sort",ExpandedGlyph.Dots,modifier=Modifier.fillMaxWidth()){sorting=true};DropdownMenu(sorting,{sorting=false}){DropdownMenuItem(text={Text("Recently updated")},onClick={nameSort=false;sorting=false});DropdownMenuItem(text={Text("Title")},onClick={nameSort=true;sorting=false})}}
    }
    if(filter)ExpField(s,query,{query=it},"Filter collection...")
    Row(Modifier.fillMaxWidth().padding(vertical=s.d(18)),verticalAlignment=Alignment.CenterVertically){ExpText(s,"Notes in this Collection",32,true,bold=true,modifier=Modifier.weight(1f));ExpCircle(s,"List or grid",ExpandedGlyph.More){grid=!grid}}
    val visible=notes.filter{query.isBlank()||it.displayTitle.contains(query,true)||it.body.contains(query,true)}.let{if(nameSort)it.sortedBy{n->n.displayTitle.lowercase()}else it.sortedByDescending{n->n.updated}}
    if(grid)visible.chunked(2).forEachIndexed{r,list->Row(horizontalArrangement=Arrangement.spacedBy(s.d(8))){list.forEachIndexed{i,n->Column(Modifier.weight(1f).expPlate(s,false,20).clickable{onNavigate(ExpandedDestination.Detail(n.id))}.padding(s.d(12))){ExpArt(s,"expand_thumb_"+((r*2+i)%8),Modifier.fillMaxWidth().height(s.d(105)),ContentScale.Crop);ExpText(s,n.displayTitle,27,true,max=2);ExpText(s,n.body,22,max=2)}};if(list.size==1)Spacer(Modifier.weight(1f))}}else visible.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)}
    if(visible.isEmpty())ExpText(s,"No notes in this collection yet.",24,color=s.muted)
    if(edit)ExpCollectionDialog(s,m,snap,custom){edit=false}
}
@Composable
private fun ExpFavorites(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    var filter by rememberSaveable{mutableIntStateOf(2)};var sort by rememberSaveable{mutableStateOf(false)};var menu by remember{mutableStateOf(false)}
    ExpHeader(s,"Pinned & Favorite Notes","Your most important and loved notes, in one place.",onBack,{ExpCircle(s,"Search",ExpandedGlyph.Search){onNavigate(ExpandedDestination.Search)}})
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(10))){listOf("Pinned","Favorites","All").forEachIndexed{i,v->ExpButton(s,v,selected=filter==i,modifier=Modifier.weight(1f)){filter=i}}
        Box{ExpButton(s,"Sort",ExpandedGlyph.Dots){menu=true};DropdownMenu(menu,{menu=false}){DropdownMenuItem(text={Text("Recent")},onClick={sort=false;menu=false});DropdownMenuItem(text={Text("Name")},onClick={sort=true;menu=false})}}
    }
    val notes=snap.notes.filter{!it.archived}.let{if(sort)it.sortedBy{n->n.displayTitle.lowercase()}else it.sortedByDescending{n->n.updated}}
    if(filter!=1){val pinned=notes.filter{it.pinned};ExpSection(s,"Pinned Notes  (${pinned.size})",ExpandedGlyph.Diamond);pinned.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)};if(pinned.isEmpty())ExpText(s,"Pin notes to keep them here.",24,color=s.muted)}
    if(filter!=0||notes.any{it.favorite}){val favorites=notes.filter{it.favorite};ExpSection(s,"Favorite Notes  (${favorites.size})",ExpandedGlyph.Diamond);favorites.forEachIndexed{i,n->ExpNoteRow(s,n,snap,m,{onNavigate(ExpandedDestination.Detail(n.id))},i)};if(favorites.isEmpty())ExpText(s,"No favorite notes yet.",24,color=s.muted)}
}
@Composable
private fun ExpDetail(s:ExpandedStyle,m:NotesModel,snap:NotebookSnapshot,id:String,onBack:()->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val note=snap.notes.firstOrNull{it.id==id}
    if(note==null){ExpHeader(s,"Note Details","This note is no longer available.",onBack);return}
    var menu by remember{mutableStateOf(false)};var tags by remember{mutableStateOf(false)};var confirmDelete by remember{mutableStateOf(false)}
    ExpHeader(s,note.displayTitle,"",onBack,{
        ExpCircle(s,"Edit note",ExpandedGlyph.Draw,"detail-edit"){m.open(note)}
        ExpCircle(s,if(note.favorite)"Remove favorite" else "Favorite",ExpandedGlyph.Diamond,"detail-favorite"){m.setNoteMetadata(id,favorite=!note.favorite)}
        Box{ExpCircle(s,"Note options",ExpandedGlyph.Dots,"detail-options"){menu=true};DropdownMenu(menu,{menu=false}){
            DropdownMenuItem(modifier=Modifier.testTag("detail-pin"),text={Text(if(note.pinned)"Unpin" else "Pin")},onClick={m.setNoteMetadata(id,pinned=!note.pinned);menu=false})
            DropdownMenuItem(text={Text(if(note.archived)"Restore" else "Archive")},onClick={m.setNoteMetadata(id,archived=!note.archived);menu=false})
            DropdownMenuItem(text={Text("Edit tags")},onClick={tags=true;menu=false})
            DropdownMenuItem(text={Text("Delete")},onClick={confirmDelete=true;menu=false})
        }}
    })
    val selected=snap.tags.filter{it.id in note.tags}
    Row(horizontalArrangement=Arrangement.spacedBy(s.d(10))){selected.take(3).forEach{ExpButton(s,it.name,ExpandedGlyph.Tag){tags=true}};ExpButton(s,"Tags",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-tags")){tags=true}}
    ExpText(s,expTime(note.updated)+"  ·  "+note.body.trim().split(Regex("\\s+")).count{it.isNotBlank()}+" words",21,color=s.muted,modifier=Modifier.padding(vertical=s.d(13)))
    Column(Modifier.fillMaxWidth().expPlate(s,false,26).padding(s.d(24))){
        if(note.body.isBlank())ExpText(s,"This note has no body.",27,color=s.muted)
        else note.body.split("\n").forEach{line->
            if(line.startsWith("# "))ExpText(s,line.removePrefix("# "),34,true,bold=true)
            else if(line.startsWith("## "))ExpText(s,line.removePrefix("## "),30,true,bold=true)
            else if(line.startsWith("- [x] ",true)||line.startsWith("- [ ] ")){Row(verticalAlignment=Alignment.CenterVertically){val checked=line[3].lowercaseChar()=='x';Checkbox(checked,null);ExpText(s,line.drop(6),28)}}
            else if(line.startsWith("- ")||line.startsWith("* "))ExpText(s,"• "+line.drop(2),28,modifier=Modifier.padding(bottom=s.d(8)))
            else ExpText(s,line,28,modifier=Modifier.padding(bottom=s.d(8)))
        }
    }
    ExpSection(s,"Attachments (${note.attachments.size})",ExpandedGlyph.Note)
    ExpButton(s,"Add attachment",ExpandedGlyph.Add,modifier=Modifier.testTag("detail-add-attachment")){onPickAttachment(id)}
    note.attachments.forEach{a->ExpSimpleRow(s,a.name,(a.size/1024).toString()+" KB",ExpandedGlyph.Note){onOpenAttachment(a)}}
    if(note.attachments.isEmpty())ExpText(s,"No attachments. Add a file from your device.",23,color=s.muted)
    if(tags){var chosen by remember{mutableStateOf(note.tags.toSet())};AlertDialog(onDismissRequest={tags=false},title={Text("Note tags")},text={Column(Modifier.verticalScroll(rememberScrollState())){snap.tags.forEach{t->Row(verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in chosen,{chosen=if(it)chosen+t.id else chosen-t.id},modifier=Modifier.testTag("note-tag-"+t.name));Text(t.name)}};if(snap.tags.isEmpty())Text("Create tags in Tags & Smart Collections.")}},confirmButton={TextButton(onClick={m.setNoteMetadata(id,tags=chosen.toList());tags=false},modifier=Modifier.testTag("save-note-tags")){Text("Save")}},dismissButton={TextButton(onClick={tags=false}){Text("Cancel")}})}
    if(confirmDelete)AlertDialog(onDismissRequest={confirmDelete=false},title={Text("Delete note?")},text={Text("This permanently removes the note.")},confirmButton={TextButton(onClick={m.removeNote(id);confirmDelete=false;onBack()}){Text("Delete")}},dismissButton={TextButton(onClick={confirmDelete=false}){Text("Cancel")}})
}
@Composable
fun ExpandedNotesPage(m:NotesModel,destination:ExpandedDestination,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val dark=isSystemInDarkTheme();val snap=m.snapshot()
    val kind=when(destination){ExpandedDestination.CreateFolder->"create";ExpandedDestination.Search->"search";ExpandedDestination.Tags->"tags";is ExpandedDestination.Collection->"collection";ExpandedDestination.Favorites->"favorites";is ExpandedDestination.Detail->"detail";else->"search"}
    Box(Modifier.fillMaxSize(),contentAlignment=Alignment.TopCenter){
        BoxWithConstraints(Modifier.widthIn(max=570.dp).fillMaxSize()){
            val s=ExpandedStyle(maxWidth,dark)
            ExpScene(s,kind,Modifier.matchParentSize())
            Column(Modifier.fillMaxSize().statusBarsPadding().padding(horizontal=s.d(60)).padding(top=s.d(22),bottom=if(kind=="create")WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() else s.d(215)).verticalScroll(rememberScrollState()).testTag("expanded-"+if(kind=="create")"create-folder" else kind)){
                when(destination){
                    ExpandedDestination.CreateFolder->ExpCreate(s,m,onBack)
                    ExpandedDestination.Search->ExpSearch(s,m,snap,onBack,onNavigate,onRoot)
                    ExpandedDestination.Tags->ExpTags(s,m,snap,onBack,onNavigate)
                    is ExpandedDestination.Collection->ExpCollection(s,m,snap,destination.id,onBack,onNavigate)
                    ExpandedDestination.Favorites->ExpFavorites(s,m,snap,onBack,onNavigate)
                    is ExpandedDestination.Detail->ExpDetail(s,m,snap,destination.id,onBack,onPickAttachment,onOpenAttachment)
                    else->ExpText(s,"Notes",40,true)
                }
                Spacer(Modifier.height(s.d(if(kind=="create")25 else 194)))
            }
            if(kind!="create"){
                ExpRail(s,if(kind=="tags"||kind=="collection")"tags" else "notes",onRoot,Modifier.align(Alignment.BottomCenter).padding(start=s.d(57),end=s.d(57),bottom=maxOf(s.d(72),WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()+s.d(12))))
                if(kind=="favorites")Box(Modifier.align(Alignment.BottomEnd).padding(end=s.d(70),bottom=s.d(228)).size(s.d(122)).expPlate(s,true,72).clickable(role=Role.Button){m.open(null)}.semantics{contentDescription="New Note"},contentAlignment=Alignment.Center){ExpandedIcon(ExpandedGlyph.Add,s.selectedText,Modifier.size(s.d(52)))}
            }
        }
    }
}
