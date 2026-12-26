package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.res.imageResource
import kotlin.math.roundToInt
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private class EditorStyle(val width:Dp,val dark:Boolean,val checklist:Boolean){
    fun d(n:Int)=width*(n/934f)
    fun t(n:Int)=(width.value*n/934f).sp
    fun touch(n:Int)=maxOf(d(n),44.dp)
    val bg=if(checklist)if(dark)Color(0xff121112)else Color(0xfffbf5ee)else if(dark)Color(0xff101a15)else Color(0xfffbecd4)
    val ink=if(dark)Color(0xffffe8c3)else Color(0xff291e0f)
    val muted=if(dark)Color(0xffb9a48e)else Color(0xff72654e)
    val gold=if(dark)Color(0xffccae68)else Color(0xff8c6d36)
    val edge=if(dark)Color(0xff89764f)else Color(0xffdec3a1)
    val panel=if(dark)Color(0xe51d211b)else Color(0xeafff0d9)
    val green=Color(0xff777932)
}
@Composable private fun EditorText(s:EditorStyle,text:String,size:Int=32,modifier:Modifier=Modifier,bold:Boolean=false,italic:Boolean=false,color:Color=s.ink){
    Text(text,modifier,color=color,fontSize=s.t(size),fontFamily=FontFamily.Serif,fontWeight=if(bold)FontWeight.Bold else FontWeight.Normal,fontStyle=if(italic)FontStyle.Italic else FontStyle.Normal,lineHeight=s.t((size*1.24).toInt()))
}
private enum class EditorFinish(val x:Int,val y:Int,val w:Int,val h:Int){Format(0,0,880,94),Tool(0,110,892,130),Action(0,256,872,122),Draft(0,394,280,90),Save(300,394,265,94),Circle(580,394,84,84)}
@Composable private fun Modifier.editorChrome(s:EditorStyle,finish:EditorFinish):Modifier{
    if(s.checklist)return editorPlate(s,active=finish==EditorFinish.Save)
    val art=ImageBitmap.imageResource(if(s.dark)R.drawable.dark_editor_chrome else R.drawable.light_editor_chrome)
    return drawBehind{
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val edge=minOf(finish.h/2,finish.w/2); val dstEdge=minOf(h/2,w/2)
            if(finish.w<=finish.h||w<=h){drawImage(art,IntOffset(finish.x,finish.y),IntSize(finish.w,finish.h),IntOffset.Zero,IntSize(w,h),filterQuality=FilterQuality.High)}
            else {val src=intArrayOf(0,edge,finish.w-edge,finish.w);val dst=intArrayOf(0,dstEdge,w-dstEdge,w)
                for(i in 0..2)if(src[i+1]>src[i]&&dst[i+1]>dst[i])drawImage(art,IntOffset(finish.x+src[i],finish.y),IntSize(src[i+1]-src[i],finish.h),IntOffset(dst[i],0),IntSize(dst[i+1]-dst[i],h),filterQuality=FilterQuality.High)
            }
        }
    }
}
@Composable private fun EditorScene(s:EditorStyle,modifier:Modifier){
    val art=ImageBitmap.imageResource(if(s.dark)R.drawable.dark_editor_scene else R.drawable.light_editor_scene)
    Canvas(modifier){
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val scale=w/934f
            val lower=if(s.dark)1028 else 1091
            val top=(500*scale).roundToInt();val bottom=h-((1684-lower)*scale).roundToInt()
            if(bottom<=top){drawImage(art,IntOffset.Zero,IntSize(934,1684),IntOffset.Zero,IntSize(w,h),filterQuality=FilterQuality.High)}
            else {val src=intArrayOf(0,500,lower,1684);val dst=intArrayOf(0,top,bottom,h)
                for(i in 0..2)drawImage(art,IntOffset(0,src[i]),IntSize(934,src[i+1]-src[i]),IntOffset(0,dst[i]),IntSize(w,dst[i+1]-dst[i]),filterQuality=FilterQuality.High)
            }
        }
    }
}
private fun Modifier.editorPlate(s:EditorStyle,active:Boolean=false,radius:Dp=s.d(45)):Modifier{
    val shape=RoundedCornerShape(radius)
    val colors=if(active)if(s.dark)listOf(Color(0xff5b4d27),Color(0xff24251a))else listOf(Color(0xffa3a352),Color(0xff565c21))else if(s.dark)listOf(Color(0xff282a23),s.panel)else listOf(Color(0xfffff7e8),s.panel)
    return shadow(if(s.dark)0.dp else s.d(6),shape).clip(shape).background(Brush.verticalGradient(colors)).border(s.d(if(active)3 else 2),if(active)s.gold else s.edge,shape)
}
@Composable private fun EditorArt(s:EditorStyle,name:String,modifier:Modifier,scale:ContentScale=ContentScale.Fit){
    val context=LocalContext.current
    val res=remember(name,s.dark){context.resources.getIdentifier((if(s.dark)"dark_" else "light_")+name,"drawable",context.packageName)}
    if(res!=0)Image(painterResource(res),null,modifier,contentScale=scale)
}
@Composable private fun EditorIcon(s:EditorStyle,g:ExpandedGlyph,modifier:Modifier=Modifier,color:Color=s.ink)=ExpandedIcon(g,color,modifier)
@Composable private fun EditorCircle(s:EditorStyle,g:ExpandedGlyph,label:String,id:String,enabled:Boolean=true,color:Color=s.ink,action:()->Unit){
    Box(Modifier.size(s.touch(70)).editorChrome(s,EditorFinish.Circle).testTag(id).clickable(enabled=enabled,onClick=action).semantics{contentDescription=label},contentAlignment=Alignment.Center){EditorIcon(s,g,Modifier.size(s.d(36)),if(enabled)color else s.muted)}
}
@Composable private fun EditorSave(s:EditorStyle,enabled:Boolean,action:()->Unit,modifier:Modifier=Modifier){
    Row(modifier.height(s.touch(88)).editorChrome(s,EditorFinish.Save).testTag("editor-save").clickable(enabled=enabled,onClick=action).semantics{contentDescription="Save"},horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
        EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(s.d(42)),if(s.dark)Color(0xffffe7ae)else Color.White);Spacer(Modifier.width(s.d(18)));EditorText(s,"Save",36,bold=true,color=if(s.dark)Color(0xffffe7ae)else Color.White)
    }
}
@Composable private fun EditorMark(s:EditorStyle,label:String,modifier:Modifier=Modifier){
    when(label){
        "Checklist"->EditorIcon(s,ExpandedGlyph.Check,modifier)
        "Attach"->EditorIcon(s,ExpandedGlyph.Paperclip,modifier)
        "Image"->EditorIcon(s,ExpandedGlyph.ImageIcon,modifier)
        "Scan"->EditorIcon(s,ExpandedGlyph.Scan,modifier)
        "Voice"->Canvas(modifier){
            val w=size.width;val h=size.height;val sw=w*.08f
            drawRoundRect(s.ink,Offset(w*.34f,h*.07f),androidx.compose.ui.geometry.Size(w*.32f,h*.58f),androidx.compose.ui.geometry.CornerRadius(w*.17f),style=Stroke(sw))
            drawArc(s.ink,0f,180f,false,Offset(w*.16f,h*.27f),androidx.compose.ui.geometry.Size(w*.68f,h*.55f),style=Stroke(sw,cap=StrokeCap.Round))
            drawLine(s.ink,Offset(w*.5f,h*.83f),Offset(w*.5f,h*.97f),sw,StrokeCap.Round);drawLine(s.ink,Offset(w*.34f,h*.97f),Offset(w*.66f,h*.97f),sw,StrokeCap.Round)
        }
        "☷"->Canvas(modifier){val sw=size.width*.075f;for(i in 0..2){val y=size.height*(.20f+i*.30f);drawCircle(s.ink,sw*.8f,Offset(size.width*.12f,y));drawLine(s.ink,Offset(size.width*.37f,y),Offset(size.width*.96f,y),sw,StrokeCap.Round)}}
        "≣"->Row(modifier,verticalAlignment=Alignment.CenterVertically){Column(Modifier.weight(.35f),verticalArrangement=Arrangement.Center){for(i in 1..3)Text(i.toString(),color=s.ink,fontSize=s.t(11),lineHeight=s.t(11))};Canvas(Modifier.weight(1f).fillMaxHeight()){for(i in 0..2){val y=size.height*(.20f+i*.30f);drawLine(s.ink,Offset(0f,y),Offset(size.width,y),size.width*.1f,StrokeCap.Round)}}}
        "U"->Box(modifier,contentAlignment=Alignment.Center){Text("U",fontFamily=FontFamily.Serif,fontSize=s.t(40),color=s.ink,textDecoration=TextDecoration.Underline)}
        "S̶"->Box(modifier,contentAlignment=Alignment.Center){Text("S",fontFamily=FontFamily.Serif,fontSize=s.t(40),color=s.ink,textDecoration=TextDecoration.LineThrough)}
        "Tᵗ"->Box(modifier,contentAlignment=Alignment.Center){EditorText(s,"Tᵗ⌄",29)}
        else->Box(modifier,contentAlignment=Alignment.Center){EditorText(s,label,40,bold=label=="B",italic=label=="I")}
    }
}
private data class EditorAction(val id:String,val label:String,val glyph:String,val enabled:Boolean=true,val run:()->Unit)
@Composable private fun EditorToolbar(s:EditorStyle,actions:List<EditorAction>,modifier:Modifier=Modifier,labels:Boolean=false,height:Int=84){
    val compact=s.width<340.dp||LocalDensity.current.fontScale>1.3f
    val scroll=rememberScrollState()
    Row(modifier.fillMaxWidth().heightIn(min=s.touch(height)).editorChrome(s,if(labels)EditorFinish.Tool else EditorFinish.Format).then(if(compact)Modifier.horizontalScroll(scroll)else Modifier).padding(horizontal=s.d(12)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceEvenly){
        actions.forEachIndexed{index,a->
            if(index>0&&labels)Box(Modifier.width(s.d(1)).height(s.d(78)).background(s.edge))
            Column((if(compact)Modifier.width(s.touch(if(labels)155 else 86))else Modifier.weight(1f)).heightIn(min=s.touch(if(labels)124 else height)).testTag("editor-"+a.id).clickable(enabled=a.enabled,onClick=a.run).semantics{contentDescription=a.label},horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                EditorMark(s,a.glyph,Modifier.size(s.d(if(labels)45 else 40)).alpha(if(a.enabled)1f else .5f))
                if(labels)EditorText(s,a.label,27)
            }
        }
    }
}
@Composable private fun EditorDialog(s:EditorStyle,title:String,onDismiss:()->Unit,content:@Composable ColumnScope.()->Unit){
    AlertDialog(onDismissRequest=onDismiss,containerColor=s.bg,titleContentColor=s.ink,textContentColor=s.ink,shape=RoundedCornerShape(s.d(35)),title={EditorText(s,title,40,bold=true)},text={Column(Modifier.heightIn(max=360.dp).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(5.dp),content=content)},confirmButton={TextButton(onClick=onDismiss){Text("Done",color=s.gold)}})
}
@Composable private fun EditorDialogAction(s:EditorStyle,label:String,id:String,action:()->Unit){
    TextButton(onClick=action,modifier=Modifier.fillMaxWidth().testTag(id)){Text(label,color=s.ink)}
}
private fun editorDate(value:Long)=SimpleDateFormat("MMM d, yyyy, h:mm a",Locale.getDefault()).format(Date(value))

/** Keep the actual text and offsets while adding visible inline formatting in the editable field. */
private fun editorInlineVisual(text:String):AnnotatedString=buildAnnotatedString{
    append(text)
    listOf(
        Regex("\\*\\*(.+?)\\*\\*") to SpanStyle(fontWeight=FontWeight.Bold),
        Regex("(?<!\\*)\\*([^*]+?)\\*(?!\\*)") to SpanStyle(fontStyle=FontStyle.Italic),
        Regex("<u>(.+?)</u>") to SpanStyle(textDecoration=TextDecoration.Underline),
        Regex("~~(.+?)~~") to SpanStyle(textDecoration=TextDecoration.LineThrough),
        Regex("`([^`]+)`") to SpanStyle(fontFamily=FontFamily.Monospace)
    ).forEach{(regex,style)->regex.findAll(text).forEach{match->addStyle(style,match.range.first,match.range.last+1)}}
}
private val editorVisual=VisualTransformation{TransformedText(editorInlineVisual(it.text),OffsetMapping.Identity)}

@Composable internal fun ReferenceNotesEditor(m:NotesModel,d:Draft,onCancel:()->Unit,onDelete:()->Unit,onPickAttachment:(Boolean)->Unit,onScan:()->Unit,onVoice:()->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val dark=isSystemInDarkTheme()
    val focus=LocalFocusManager.current
    val keyboard=LocalSoftwareKeyboardController.current
    val dismissIme={focus.clearFocus();keyboard?.hide();Unit}
    var dialog by rememberSaveable(d.draftId){mutableStateOf("")}
    var bodyField by remember(d.draftId){mutableStateOf(TextFieldValue(d.body))}
    var selectedLine by rememberSaveable(d.draftId){mutableIntStateOf(-1)}
    var rawStart by rememberSaveable(d.draftId){mutableIntStateOf(0)}
    var rawEnd by rememberSaveable(d.draftId){mutableIntStateOf(0)}
    LaunchedEffect(d.body){if(bodyField.text!=d.body)bodyField=TextFieldValue(d.body,TextRange(bodyField.selection.start.coerceIn(0,d.body.length),bodyField.selection.end.coerceIn(0,d.body.length)))}
    val format:(String)->Unit={kind->
        val current=if(d.checklist)TextRange(rawStart.coerceIn(0,d.body.length),rawEnd.coerceIn(0,d.body.length))else bodyField.selection
        val range=m.formatSelection(minOf(current.start,current.end),maxOf(current.start,current.end),kind)
        if(range!=null){val actual=m.draft?.body.orEmpty();if(d.checklist){rawStart=range.first.coerceIn(0,actual.length);rawEnd=range.last.coerceIn(0,actual.length)}else bodyField=TextFieldValue(actual,TextRange(range.first.coerceIn(0,actual.length),range.last.coerceIn(0,actual.length)))}
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(if(d.checklist)if(dark)Color(0xff121112)else Color(0xfffbf5ee)else if(dark)Color(0xff101a15)else Color(0xfffbecd4)).testTag(if(d.checklist)"checklist-editor" else "note-editor")){
        val s=EditorStyle(maxWidth,dark,d.checklist)
        val ime=WindowInsets.ime.getBottom(LocalDensity.current)>0
        if(!d.checklist&&!ime)EditorScene(s,Modifier.fillMaxSize())
        val top=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val bottom=WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        val footerHeight=if(d.checklist)s.touch(98)else if(ime)s.touch(88)else s.touch(132)+s.touch(123)+s.d(22)
        val bottomSpace=maxOf(bottom+s.d(10),s.d(if(d.checklist)90 else 68))
        Box(Modifier.fillMaxSize().imePadding()){
            Column(Modifier.fillMaxSize().padding(top=maxOf(top,s.d(75)),bottom=footerHeight+bottomSpace+s.d(12)).verticalScroll(rememberScrollState()).padding(horizontal=s.d(36))){
                Row(Modifier.fillMaxWidth().heightIn(min=s.touch(75)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(16))){
                    EditorCircle(s,ExpandedGlyph.Back,"Back","editor-back",!m.busy,action=onCancel)
                    if(d.checklist){
                        if(dark)Box(Modifier.height(s.d(44)).width(s.d(2)).background(s.gold))else EditorIcon(s,ExpandedGlyph.Check,Modifier.size(s.d(50)),s.green)
                        EditorText(s,"Checklist",36,Modifier.weight(1f),true)
                        if(!dark)EditorCircle(s,ExpandedGlyph.Dots,"More","editor-more"){dialog="more"}
                        EditorSave(s,m.readable&&!m.busy&&!m.isRecordingVoice&&d.valid&& (d.changed||m.conflict),{dismissIme();m.save()},Modifier.width(s.d(194)))
                        if(dark)EditorCircle(s,ExpandedGlyph.Dots,"More","editor-more"){dialog="more"}
                    }else{
                        EditorArt(s,"leaf",Modifier.size(s.d(66)))
                        EditorText(s,"Grapsee Notes",30,Modifier.weight(1f),true)
                        EditorCircle(s,ExpandedGlyph.Tag,"Tags","editor-tags"){dialog="tags"}
                        EditorCircle(s,if(d.favorite)ExpandedGlyph.StarFilled else ExpandedGlyph.Star,"Favorite","editor-favorite",!m.busy,if(d.favorite)Color(0xffdda42a)else s.ink){m.toggleDraftFavorite()}
                        EditorCircle(s,ExpandedGlyph.Dots,"More","editor-more"){dialog="more"}
                    }
                }
                Spacer(Modifier.height(s.d(if(d.checklist)52 else 48)))
                BasicTextField(d.title,m::changeTitle,enabled=!m.busy,modifier=Modifier.fillMaxWidth().padding(horizontal=s.d(if(d.checklist)16 else 44)).testTag("editor-title").semantics{contentDescription="Title"},textStyle=TextStyle(fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=s.t(58),color=s.ink,lineHeight=s.t(70)),cursorBrush=SolidColor(s.gold),decorationBox={inner->Box{if(d.title.isEmpty())EditorText(s,if(d.checklist)"Untitled Checklist" else "Untitled Note",58,bold=true);inner()}})
                Spacer(Modifier.height(s.d(22)))
                Row(Modifier.fillMaxWidth().padding(horizontal=s.d(if(d.checklist)16 else 44)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
                    val folderName=m.folders.firstOrNull{it.id==d.folderId}?.name?:"Unfiled"
                    if(d.checklist&&(!dark||d.folderId!=null))Row(Modifier.editorPlate(s,radius=s.d(28)).testTag("editor-folder").clickable{dialog="folder"}.padding(horizontal=s.d(13),vertical=s.d(6)),verticalAlignment=Alignment.CenterVertically){EditorIcon(s,ExpandedGlyph.Folder,Modifier.size(s.d(29)));Spacer(Modifier.width(s.d(10)));EditorText(s,folderName+" ⌄",25)}
                    EditorIcon(s,ExpandedGlyph.CalendarCheck,Modifier.size(s.d(34)))
                    EditorText(s,editorDate(d.created),25,Modifier.weight(1f,fill=false))
                    if(!d.checklist){Box(Modifier.height(s.d(33)).width(s.d(1)).background(s.edge));Row(Modifier.testTag("editor-folder").clickable{dialog="folder"},verticalAlignment=Alignment.CenterVertically){EditorIcon(s,ExpandedGlyph.Folder,Modifier.size(s.d(35)));Spacer(Modifier.width(s.d(12)));EditorText(s,folderName+" ⌄",26)}}
                    else if(d.tags.isNotEmpty())Row(Modifier.editorPlate(s,radius=s.d(24)).testTag("editor-tags").clickable{dialog="tags"}.padding(horizontal=s.d(12),vertical=s.d(6)),verticalAlignment=Alignment.CenterVertically){EditorIcon(s,ExpandedGlyph.Tag,Modifier.size(s.d(27)));EditorText(s,m.snapshot().tags.firstOrNull{it.id==d.tags.first()}?.name?:"Tags",24)}
                }
                Spacer(Modifier.height(s.d(24)))
                if(!d.checklist){
                    Row(Modifier.fillMaxWidth().padding(horizontal=s.d(30)),verticalAlignment=Alignment.CenterVertically){Box(Modifier.weight(1f).height(s.d(2)).background(s.gold));EditorArt(s,"editor_leaf_divider",Modifier.padding(horizontal=s.d(12)).size(s.d(34)));Box(Modifier.weight(1f).height(s.d(2)).background(s.gold))}
                    Spacer(Modifier.height(s.d(16)))
                    EditorToolbar(s,listOf(EditorAction("format-type","Text style","Tᵗ",true){dialog="format"},EditorAction("format-bold","Bold","B",!m.busy){format("bold")},EditorAction("format-italic","Italic","I",!m.busy){format("italic")},EditorAction("format-underline","Underline","U",!m.busy){format("underline")},EditorAction("format-strike","Strikethrough","S̶",!m.busy){format("strike")},EditorAction("format-bullet","Bullet list","☷",!m.busy){format("bullet")},EditorAction("format-numbered","Numbered list","≣",!m.busy){format("numbered")},EditorAction("format-checklist","Checklist","Checklist",!m.busy){format("checklist")},EditorAction("format-quote","Quote","❝",!m.busy){format("quote")},EditorAction("format-code","Code","‹/›",!m.busy){format("code")}))
                    Spacer(Modifier.height(s.d(34)))
                    BasicTextField(bodyField,{bodyField=it;m.changeBody(it.text)},enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=s.d(220)).padding(horizontal=s.d(30)).testTag("editor-body").semantics{contentDescription="Body"},textStyle=TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(35),color=s.ink,lineHeight=s.t(49)),cursorBrush=SolidColor(s.gold),visualTransformation=editorVisual,decorationBox={inner->Box{if(bodyField.text.isEmpty())EditorText(s,"Start writing your note...",36,italic=true,color=s.muted);inner()}})
                }else{
                    Box(Modifier.padding(start=s.d(15)).width(s.d(94)).height(s.d(4)).background(s.green))
                    Spacer(Modifier.height(s.d(18)))
                    ChecklistBody(s,m,d,showIntro=dialog=="intro"||!dark||draftChecklistIntro(d.body).isNotBlank(),onSelection={line,start,end->selectedLine=line;rawStart=start;rawEnd=end})
                }
                if(d.attachments.isNotEmpty())Column(Modifier.fillMaxWidth().padding(horizontal=s.d(20),vertical=s.d(18)),verticalArrangement=Arrangement.spacedBy(s.d(10))){
                    EditorText(s,"Attachments",31,bold=true)
                    d.attachments.forEach{a->Row(Modifier.fillMaxWidth().editorPlate(s,radius=s.d(22)).padding(s.d(14)),verticalAlignment=Alignment.CenterVertically){
                        EditorIcon(s,ExpandedGlyph.Paperclip,Modifier.size(s.d(34)));Text(a.name,Modifier.weight(1f).clickable{onOpenAttachment(a)},color=s.ink)
                        TextButton(onClick={m.removeDraftAttachment(a.id)},modifier=Modifier.testTag("editor-remove-attachment-"+a.id)){Text("Remove",color=s.gold)}
                    }}
                }
                m.error?.let{Text(it,color=s.ink,modifier=Modifier.padding(s.d(15)));TextButton(onClick=m::reload,enabled=!m.busy){Text("Reload notebook",color=s.gold)}}
                if(m.conflict)EditorText(s,"The saved note changed. Save this draft as a new note to keep both versions.",26,color=s.muted)
            }
            Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal=s.d(28)).padding(bottom=bottomSpace),verticalArrangement=Arrangement.spacedBy(s.d(22))){
                if(d.checklist){
                    EditorToolbar(s,listOf(EditorAction("format-type","Text style","Tᵗ"){dialog="format"},EditorAction("format-bold","Bold","B",!m.busy){format("bold")},EditorAction("format-italic","Italic","I",!m.busy){format("italic")},EditorAction("format-underline","Underline","U",!m.busy){format("underline")},EditorAction("attach","Attach","Attach",!m.busy){onPickAttachment(false)},EditorAction("image","Image","Image",!m.busy){onPickAttachment(true)},EditorAction("scan","Scan","Scan",!m.busy,onScan),EditorAction("voice",if(m.isRecordingVoice)"Stop recording" else "Voice",if(m.isRecordingVoice)"■" else "Voice",!m.busy,onVoice),EditorAction("undo","Undo","↶",m.canUndo,m::undoDraft),EditorAction("redo","Redo","↷",m.canRedo,m::redoDraft)),height=94)
                }else{
                    if(!ime)EditorToolbar(s,listOf(EditorAction("checklist","Checklist","Checklist",!m.busy){m.convertDraftToChecklist()},EditorAction("attach","Attach","Attach",!m.busy){onPickAttachment(false)},EditorAction("image","Image","Image",!m.busy){onPickAttachment(true)},EditorAction("scan","Scan","Scan",!m.busy,onScan),EditorAction("voice",if(m.isRecordingVoice)"Stop recording" else "Voice",if(m.isRecordingVoice)"■" else "Voice",!m.busy,onVoice)),labels=true,height=132)
                    Row(Modifier.fillMaxWidth().height(s.touch(if(ime)88 else 123)).editorChrome(s,EditorFinish.Action).padding(horizontal=s.d(16)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(15))){
                        Box(Modifier.size(s.touch(81)).editorChrome(s,EditorFinish.Circle).testTag("editor-undo").clickable(enabled=m.canUndo,onClick=m::undoDraft).semantics{contentDescription="Undo"},contentAlignment=Alignment.Center){EditorText(s,"↶",50,color=if(m.canUndo)s.ink else s.muted)}
                        Box(Modifier.size(s.touch(81)).editorChrome(s,EditorFinish.Circle).testTag("editor-redo").clickable(enabled=m.canRedo,onClick=m::redoDraft).semantics{contentDescription="Redo"},contentAlignment=Alignment.Center){EditorText(s,"↷",50,color=if(m.canRedo)s.ink else s.muted)}
                        Box(Modifier.weight(1f).height(s.touch(88)).editorChrome(s,EditorFinish.Draft).testTag("editor-save-draft").clickable(enabled=!m.busy&&!m.isRecordingVoice&&d.valid){dismissIme();m.saveDraft()}.semantics{contentDescription="Save Draft"},contentAlignment=Alignment.Center){Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(12))){EditorIcon(s,ExpandedGlyph.Note,Modifier.size(s.d(38)));EditorText(s,"Save Draft",29,bold=true)}}
                        EditorSave(s,m.readable&&!m.busy&&!m.isRecordingVoice&&d.valid&&(d.changed||m.conflict),{dismissIme();m.save()},Modifier.weight(1f))
                    }
                }
            }
        }
        when(dialog){
            "folder"->EditorDialog(s,"Choose folder",{dialog=""}){EditorDialogAction(s,"Unfiled","editor-folder-unfiled"){m.changeFolder(null);dialog=""};m.folders.forEach{f->EditorDialogAction(s,f.name,"editor-folder-"+f.id){m.changeFolder(f.id);dialog=""}}}
            "tags"->EditorDialog(s,"Tags",{dialog=""}){m.snapshot().tags.forEach{tag->Row(Modifier.fillMaxWidth().clickable{m.changeDraftTags(if(tag.id in d.tags)d.tags-tag.id else d.tags+tag.id)}.testTag("editor-tag-"+tag.id),verticalAlignment=Alignment.CenterVertically){Checkbox(tag.id in d.tags,onCheckedChange=null);Text(tag.name,color=s.ink)}};if(m.snapshot().tags.isEmpty())EditorText(s,"Create tags in Tags & Smart Collections.",28)}
            "more"->EditorDialog(s,"More",{dialog=""}){
                EditorDialogAction(s,if(d.pinned)"Unpin" else "Pin","editor-pin"){m.toggleDraftPinned();dialog=""}
                if(d.checklist){EditorDialogAction(s,"Tags","editor-tags"){dialog="tags"};EditorDialogAction(s,"Folder","editor-folder"){dialog="folder"};EditorDialogAction(s,"Save Draft","editor-save-draft"){dismissIme();m.saveDraft();dialog=""};if(dark&&draftChecklistIntro(d.body).isBlank())EditorDialogAction(s,"Add introduction","checklist-edit-intro"){dialog="intro"}}
                EditorDialogAction(s,"Choose artwork","editor-art"){dialog="art"}
                if(d.original!=null)EditorDialogAction(s,"Delete note","editor-delete"){dialog="";onDelete()}
                EditorDialogAction(s,"Cancel editing","editor-cancel"){dialog="";onCancel()}
            }
            "art"->EditorDialog(s,"Note artwork",{dialog=""}){EditorDialogAction(s,"Automatic","editor-art-auto"){m.changeArtwork(null);dialog=""};(0..9).chunked(3).forEach{indices->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){indices.forEach{i->Box(Modifier.weight(1f).height(s.touch(105)).editorPlate(s,d.artIndex==i,s.d(16)).testTag("editor-art-"+i).clickable{m.changeArtwork(i);dialog=""}.semantics{contentDescription="Artwork "+(i+1);selected=d.artIndex==i}){EditorArt(s,"expand_thumb_"+i,Modifier.fillMaxSize(),ContentScale.Crop)}}}}}
            "format"->EditorDialog(s,"Text style",{dialog=""}){EditorDialogAction(s,"Heading","editor-format-heading"){format("heading");dialog=""};EditorDialogAction(s,"Bold","editor-type-bold"){format("bold");dialog=""};EditorDialogAction(s,"Italic","editor-type-italic"){format("italic");dialog=""}}
            else->Unit
        }
    }
}
@Composable private fun ChecklistBody(s:EditorStyle,m:NotesModel,d:Draft,showIntro:Boolean,onSelection:(Int,Int,Int)->Unit){
    val lines=d.body.split("\n")
    val intro=draftChecklistIntro(d.body)
    var introField by remember(d.draftId){mutableStateOf(TextFieldValue(intro))}
    LaunchedEffect(intro){if(introField.text!=intro)introField=TextFieldValue(intro,TextRange(introField.selection.start.coerceIn(0,intro.length),introField.selection.end.coerceIn(0,intro.length)))}
    var addText by rememberSaveable(d.draftId){mutableStateOf("")}
    var taskMenu by remember{mutableStateOf<Int?>(null)}
    Column(Modifier.fillMaxWidth().padding(horizontal=s.d(15))){
        if(showIntro)BasicTextField(introField,{v->introField=v;if(v.text!=intro)m.changeDraftChecklistIntro(v.text);onSelection(-1,v.selection.start,v.selection.end)},modifier=Modifier.fillMaxWidth().heightIn(min=s.d(52)).testTag("checklist-intro").onFocusChanged{if(it.isFocused)onSelection(-1,introField.selection.start,introField.selection.end)},enabled=!m.busy,textStyle=TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(31),fontStyle=FontStyle.Italic,color=s.ink),cursorBrush=SolidColor(s.gold),visualTransformation=editorVisual,decorationBox={inner->Row{Box(Modifier.width(s.d(3)).height(s.d(46)).background(s.gold));Spacer(Modifier.width(s.d(16)));Box{if(intro.isBlank())EditorText(s,"Add an introduction...",31,italic=true,color=s.muted);inner()}}})
        Spacer(Modifier.height(s.d(if(showIntro)25 else 8)))
        lines.forEachIndexed{index,line->
            val task=checklistTask(line)?:return@forEachIndexed
            val checked=task.checked
            val text=task.text
            if(text.isBlank()&&draftChecklistLines(d.body).size==1)return@forEachIndexed
            key(index){
                var field by remember{mutableStateOf(TextFieldValue(text))}
                LaunchedEffect(text){if(field.text!=text)field=TextFieldValue(text,TextRange(field.selection.start.coerceIn(0,text.length),field.selection.end.coerceIn(0,text.length)))}
                Row(Modifier.fillMaxWidth().heightIn(min=s.touch(86)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
                    Box(Modifier.size(s.touch(49)).clip(CircleShape).background(if(checked)s.green else Color.Transparent).border(s.d(2),if(checked)s.green else s.gold,CircleShape).testTag("checklist-toggle-"+index).clickable(enabled=!m.busy){m.toggleDraftChecklist(index)}.semantics{contentDescription=if(checked)"Mark incomplete" else "Mark complete";this.selected=checked},contentAlignment=Alignment.Center){if(checked)EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(s.d(29)),Color.White)}
                    Column(Modifier.weight(1f)){
                        BasicTextField(field,{v->field=v;val offset=lines.take(index).sumOf{it.length+1}+(line.length-text.length);onSelection(index,offset+v.selection.start,offset+v.selection.end);m.editDraftChecklist(index,v.text.replace("\n"," "))},enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=s.d(56)).testTag("checklist-task-"+index).onFocusChanged{if(it.isFocused){val offset=lines.take(index).sumOf{line->line.length+1}+(line.length-text.length);onSelection(index,offset+field.selection.start,offset+field.selection.end)}},singleLine=true,textStyle=TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(34),color=if(checked)s.muted else s.ink,textDecoration=if(checked)TextDecoration.LineThrough else TextDecoration.None),cursorBrush=SolidColor(s.gold),visualTransformation=editorVisual)
                        if(!s.dark)Box(Modifier.fillMaxWidth().height(s.d(1)).background(s.edge.copy(alpha=.6f)))
                    }
                    var dragY by remember { mutableFloatStateOf(0f) }
                    val taskIndices=lines.indices.filter{checklistTask(lines[it])!=null}
                    val rowPixels=with(LocalDensity.current){s.touch(86).toPx()}
                    Box(Modifier.size(s.touch(38)).testTag("checklist-reorder-"+index)
                        .pointerInput(d.draftId,index,taskIndices,m.busy){if(!m.busy)detectDragGesturesAfterLongPress(
                            onDragStart={dragY=0f},
                            onDrag={change,amount->change.consume();dragY+=amount.y},
                            onDragCancel={dragY=0f},
                            onDragEnd={
                                val origin=taskIndices.indexOf(index)
                                if(origin>=0){
                                    val shift=(dragY/rowPixels).roundToInt().coerceIn(-origin,taskIndices.lastIndex-origin)
                                    val direction=if(shift<0)-1 else 1
                                    repeat(kotlin.math.abs(shift)){step->m.moveDraftChecklist(taskIndices[origin+step*direction],direction)}
                                }
                                dragY=0f
                            }
                        )}
                        .clickable{taskMenu=index}.semantics{contentDescription="Drag to reorder task, or tap for reorder menu"},contentAlignment=Alignment.Center){EditorText(s,"⠿",34,color=if(dragY!=0f)s.gold else s.muted)}
                }
            }
        }
        Row(Modifier.fillMaxWidth().heightIn(min=s.touch(83)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(s.d(18))){
            val add={if(addText.isNotBlank()){m.addDraftChecklist(addText.trim());addText=""}}
            Box(Modifier.size(s.touch(51)).editorPlate(s,radius=s.d(27)).testTag("checklist-add").clickable(enabled=!m.busy&&addText.isNotBlank(),onClick=add).semantics{contentDescription="Add checklist item"},contentAlignment=Alignment.Center){EditorIcon(s,ExpandedGlyph.Add,Modifier.size(s.d(26)))}
            BasicTextField(addText,{addText=it},modifier=Modifier.weight(1f).testTag("checklist-new-task"),enabled=!m.busy,singleLine=true,textStyle=TextStyle(fontFamily=FontFamily.Serif,fontStyle=FontStyle.Italic,fontSize=s.t(33),color=s.ink),cursorBrush=SolidColor(s.gold),keyboardOptions=KeyboardOptions(imeAction=ImeAction.Done),keyboardActions=KeyboardActions(onDone={add()}),decorationBox={inner->Box{if(addText.isBlank())EditorText(s,if(s.dark)"Add a checklist item..." else "Add a task...",33,italic=true,color=s.muted);inner()}})
        }
    }
    taskMenu?.let{idx->EditorDialog(s,"Checklist item",{taskMenu=null}){EditorDialogAction(s,"Move up","checklist-move-up"){m.moveDraftChecklist(idx,-1);taskMenu=null};EditorDialogAction(s,"Move down","checklist-move-down"){m.moveDraftChecklist(idx,1);taskMenu=null};EditorDialogAction(s,"Remove item","checklist-remove"){m.removeDraftChecklist(idx);taskMenu=null}}}
}

/** Native details display the semantic contents rather than the Markdown delimiters. */
internal fun renderNoteInline(text:String):AnnotatedString=buildAnnotatedString{
    val pattern=Regex("""\*\*(.+?)\*\*|(?<!\*)\*([^*]+?)\*(?!\*)|<u>(.+?)</u>|~~(.+?)~~|`([^`]+)`""")
    var end=0
    pattern.findAll(text).forEach{match->
        append(text.substring(end,match.range.first))
        val index=(1..5).firstOrNull{match.groups[it]!=null}?:1
        val span=when(index){1->SpanStyle(fontWeight=FontWeight.Bold);2->SpanStyle(fontStyle=FontStyle.Italic);3->SpanStyle(textDecoration=TextDecoration.Underline);4->SpanStyle(textDecoration=TextDecoration.LineThrough);else->SpanStyle(fontFamily=FontFamily.Monospace)}
        pushStyle(span);append(match.groupValues[index]);pop()
        end=match.range.last+1
    }
    append(text.substring(end))
}
