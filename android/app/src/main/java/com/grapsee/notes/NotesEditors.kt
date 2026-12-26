package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.input.key.*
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
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.boundsInWindow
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
    val bg=if(checklist)if(dark)Color(0xff141315)else Color(0xfffdf6ef)else if(dark)Color(0xff17221d)else Color(0xfffdf1df)
    val ink=if(dark)Color(0xffffe8c3)else Color(0xff291e0f)
    val muted=if(dark)Color(0xffb9a48e)else Color(0xff72654e)
    val gold=if(dark)Color(0xffccae68)else Color(0xff8c6d36)
    val edge=if(dark)Color(0xff89764f)else Color(0xffdec3a1)
    val panel=if(dark)Color(0xff20272b)else Color(0xfffff7eb)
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
            // Re-seat the desk at the lower edge: the old image reserves the final 340px for removed tool trays.
            val sceneEnd=1370
            val top=(500*scale).roundToInt();val bottom=h-((sceneEnd-lower)*scale).roundToInt()
            if(bottom<=top){drawImage(art,IntOffset.Zero,IntSize(934,sceneEnd),IntOffset.Zero,IntSize(w,h),filterQuality=FilterQuality.High)}
            else {val src=intArrayOf(0,500,lower,sceneEnd);val dst=intArrayOf(0,top,bottom,h)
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

private fun editorDate(value:Long)=SimpleDateFormat("MMM d, yyyy, h:mm a",Locale.getDefault()).format(Date(value))

@Composable private fun EditorDialog(s:EditorStyle,title:String,onDismiss:()->Unit,content:@Composable ColumnScope.()->Unit){
    Dialog(onDismissRequest=onDismiss,properties=DialogProperties(usePlatformDefaultWidth=false)){
        Column(Modifier.fillMaxWidth(.92f).widthIn(max=460.dp).clip(RoundedCornerShape(22.dp))
            .background(s.panel).border(1.dp,s.edge,RoundedCornerShape(22.dp)).padding(16.dp)){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                EditorText(s,title,40,Modifier.weight(1f),bold=true)
                TextButton(onClick=onDismiss){Text("Done",color=s.gold)}
            }
            Column(Modifier.fillMaxWidth().heightIn(max=360.dp).verticalScroll(rememberScrollState()),content=content)
        }
    }
}
@Composable private fun EditorDialogAction(s:EditorStyle,label:String,id:String,enabled:Boolean=true,action:()->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=44.dp).testTag(id).clickable(enabled=enabled,onClick=action).padding(horizontal=6.dp,vertical=10.dp)){
        Text(label,color=if(enabled)s.ink else s.muted.copy(alpha=.65f),fontFamily=FontFamily.Serif,fontSize=16.sp)
    }
}
private data class WriterItem(val id:String,val label:String,val group:String,val key:String="",val value:String="")
private data class WriterFieldTarget(val id:String,val start:Int,val text:String,val intro:IntroAnchor?=null){
    fun raw(offset:Int)=intro?.rawAt(offset)?:start+offset
    fun visible(raw:Int)=intro?.visibleAt(raw)?:((raw-start).coerceIn(0,text.length))
}
private data class TaskAnchor(val line:Int,val offset:Int,val prefix:Int,val task:DraftTask,val virtual:Boolean=false)
private fun taskAnchors(body:String):List<TaskAnchor>{
    var pos=0
    val rows=body.split('\n')
    val out=ArrayList<TaskAnchor>()
    rows.forEachIndexed{i,raw->
        checklistTask(raw)?.let{out+=TaskAnchor(i,pos,raw.trimEnd('\r').length-it.text.length,it)}
        pos+=raw.length+1
    }
    if(out.lastOrNull()?.task?.text?.isNotBlank()!=false){
        val start=if(body.isEmpty())0 else body.length+1
        out+=TaskAnchor(if(body.isEmpty())0 else rows.size,start,6,DraftTask(false,""),true)
    }
    return out
}
private fun taskId(r:TaskAnchor)="checklist-task-"+r.line
private fun fieldTarget(d:Draft,id:String):WriterFieldTarget?{
    if(id=="editor-body"&&!d.checklist)return WriterFieldTarget(id,0,d.body)
    if(d.checklist&&(id=="checklist-intro"||id.startsWith("checklist-paragraph-"))){
        val intro=introAnchors(d.body).firstOrNull{it.id==id}
        return if(intro!=null)WriterFieldTarget(id,intro.start,intro.text,intro)else if(id=="checklist-intro")WriterFieldTarget(id,0,"")else null
    }
    if(d.checklist){val r=taskAnchors(d.body).firstOrNull{taskId(it)==id}?:return null
        return WriterFieldTarget(id,r.offset+r.prefix,r.task.text)}
    return null
}
private fun fallbackTarget(d:Draft):WriterFieldTarget {
    if(!d.checklist)return WriterFieldTarget("editor-body",0,d.body)
    val r=taskAnchors(d.body).last()
    return WriterFieldTarget(taskId(r),r.offset+r.prefix,r.task.text)
}
@Composable private fun ActionChip(s:EditorStyle,label:String,tag:String,enabled:Boolean=true,action:()->Unit,content:@Composable ()->Unit){
    Box(Modifier.size(44.dp).clip(CircleShape).testTag(tag).clickable(enabled=enabled,onClick=action)
        .semantics{contentDescription=label}.alpha(if(enabled)1f else .45f),contentAlignment=Alignment.Center){content()}
}
@Composable private fun WriterPalette(s:EditorStyle,items:List<WriterItem>,typed:String?,query:String,change:(String)->Unit,onClose:()->Unit,choose:(WriterItem)->Unit,highlighted:Int,modifier:Modifier=Modifier){
    val q=typed?:query
    var group by remember(typed==null){mutableStateOf(if(typed==null)"Insert" else "")}
    val groups=remember(items){(listOf("Insert")+items.map{it.group}).distinct()}
    val matches=remember(items,q,group){val bits=q.trim().lowercase().split(Regex("\\s+")).filter{it.isNotEmpty()};items.filter{(q.isNotBlank()||group.isEmpty()||group==it.group)&&bits.all{word->it.label.contains(word,true)||it.id.contains(word,true)||it.group.contains(word,true)}}}
    val state=rememberLazyListState()
    LaunchedEffect(highlighted,q,group){if(matches.isNotEmpty())state.scrollToItem(highlighted.coerceIn(0,matches.lastIndex))}
    val shape=RoundedCornerShape(17.dp)
    Column(modifier.fillMaxWidth().shadow(6.dp,shape).clip(shape).background(s.panel).border(1.dp,s.edge,shape).padding(8.dp).testTag("editor-command-menu")){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            if(typed==null){
                BasicTextField(query,change,modifier=Modifier.weight(1f).heightIn(min=40.dp).padding(horizontal=8.dp,vertical=8.dp).testTag("editor-command-query")
                    .semantics{contentDescription="Search commands"},singleLine=true,textStyle=TextStyle(color=s.ink,fontSize=16.sp),
                    cursorBrush=SolidColor(s.gold),decorationBox={inner->Box{if(query.isEmpty())Text("Search formatting and inserts",color=s.muted,fontSize=15.sp);inner()}})
            }else Text(if(q.isEmpty())"Slash commands" else "/$q",modifier=Modifier.weight(1f).padding(horizontal=8.dp),color=s.ink,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
            ActionChip(s,"Close commands","editor-command-close",action=onClose){Text("×",fontSize=23.sp,color=s.muted)}
        }
        if(typed==null&&q.isBlank())Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(5.dp)){
            (listOf("")+groups).forEach{g->Box(Modifier.clip(RoundedCornerShape(12.dp)).background(if(g==group)s.gold.copy(alpha=.19f)else Color.Transparent)
                .clickable{group=g}.padding(horizontal=10.dp,vertical=8.dp)){Text(g.ifEmpty{"All"},fontSize=13.sp,color=s.ink)}}
        }
        if(matches.isEmpty())Text("No matching commands",Modifier.padding(12.dp),color=s.muted)
        LazyColumn(Modifier.fillMaxWidth().weight(1f,fill=false),state=state){
            itemsIndexed(matches,key={_,item->item.id}){ix,item->
                Row(Modifier.fillMaxWidth().heightIn(min=44.dp).background(if(typed!=null&&ix==highlighted)s.gold.copy(alpha=.13f)else Color.Transparent).testTag("editor-command-"+item.id).clickable{choose(item)}.padding(horizontal=8.dp),verticalAlignment=Alignment.CenterVertically){
                    val swatch=if(item.key=="color"||item.key=="highlight")writerSpanColor(item.value)else null
                    if(swatch!=null)Box(Modifier.size(20.dp).clip(CircleShape).background(swatch).border(.8.dp,s.edge,CircleShape))
                    else Text(when(item.id){"bold"->"B";"italic"->"I";"underline"->"U";"strike"->"S";"quote"->"❝";"code"->"‹›";"bullet"->"•";"numbered"->"1.";else->if(item.group=="Insert")"+" else "Aa"},Modifier.width(28.dp),color=s.gold,fontFamily=FontFamily.Serif,fontWeight=FontWeight.SemiBold,fontSize=17.sp)
                    Spacer(Modifier.width(8.dp));Text(item.label,Modifier.weight(1f),color=s.ink,fontSize=15.sp)
                    if(q.isNotBlank())Text(item.group,color=s.muted,fontSize=11.sp)
                }
            }
        }
    }
}

@Composable internal fun ReferenceNotesEditor(m:NotesModel,d:Draft,onCancel:()->Unit,onDelete:()->Unit,onPickAttachment:(Boolean)->Unit,onScan:()->Unit,onVoice:()->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val dark=isSystemInDarkTheme()
    val focus=LocalFocusManager.current
    val keyboard=LocalSoftwareKeyboardController.current
    val dismissIme={focus.clearFocus();keyboard?.hide();Unit}
    var dialog by rememberSaveable(d.draftId){mutableStateOf("")}
    var selected by remember(d.draftId){mutableStateOf<WriterSelection?>(null)}
    var restore by remember(d.draftId){mutableStateOf<RestoreWriterSelection?>(null)}
    var generation by remember(d.draftId){mutableIntStateOf(0)}
    var palette by remember(d.draftId){mutableStateOf(false)}
    var query by remember(d.draftId){mutableStateOf("")}
    var slash by remember(d.draftId){mutableStateOf<SlashQuery?>(null)}
    var introOpen by rememberSaveable(d.draftId){mutableStateOf(false)}
    fun closePalette(){palette=false;slash=null;query=""}
    fun restoreTarget(id:String,range:TextRange){
        generation+=1;restore=RestoreWriterSelection(id,range,generation)
    }
    fun rememberSelection(a:WriterSelection){
        if(selected?.id!=a.id || selected?.range!=a.range){slash=null}
        if(selected?.id!=a.id){
            m.draft?.let{live->fieldTarget(live,a.id)?.let{t->
                m.richSelectionMoved(t.raw(a.range.start).coerceIn(0,live.body.length),t.raw(a.range.end).coerceIn(0,live.body.length))
            }}
        }
        selected=a
    }
    fun fieldValue(id:String,old:String,v:TextFieldValue,origin:Int){
        if(v.text==old){
            val target=m.draft?.let{fieldTarget(it,id)}
            val end=m.draft?.body?.length?:0
            m.richSelectionMoved((target?.raw(v.selection.start)?:origin+v.selection.start).coerceIn(0,end),(target?.raw(v.selection.end)?:origin+v.selection.end).coerceIn(0,end))
        }
        // Recompute slash completion only on deliberate field events. Dismissing it
        // leaves the slash literally in the document until the next edit.
        slash=if(v.text!=old||slash!=null)writingSlash(v.text,v.selection,v.composition!=null)else null
        if(slash!=null){palette=false;query=""}
    }
    fun openPalette(){if(m.busy)return;slash=null;query="";palette=true}
    val commands=remember(m.isRecordingVoice,d.checklist){buildList{
        addAll(richCommands.map{WriterItem(it.id,if(it.key=="size")it.value+" sp" else it.label,it.category,it.key,it.value)})
        if(!d.checklist)add(WriterItem("insert-checklist","Checklist","Insert")) else add(WriterItem("insert-paragraph","Paragraph after task","Insert"))
        add(WriterItem("insert-attachment","Attach file","Insert"));add(WriterItem("insert-image","Image","Insert"))
        add(WriterItem("insert-scan","Scan with camera","Insert"));add(WriterItem("insert-voice",if(m.isRecordingVoice)"Stop recording" else "Record voice","Insert"))
    }}
    fun choose(item:WriterItem){
        if(m.busy)return
        val draft=m.draft?:return
        val current=selected?.let{fieldTarget(draft,it.id)}?:fallbackTarget(draft)
        val sel=selected?.takeIf{it.id==current.id}?.range ?: TextRange(current.text.length)
        val a=current.raw(sel.min).coerceIn(0,draft.body.length);val b=current.raw(sel.max).coerceIn(a,draft.body.length)
        val token=slash
        val sa=token?.let{current.raw(it.start).coerceIn(0,draft.body.length)}
        val sb=token?.let{current.raw(it.end).coerceIn(0,draft.body.length)}
        closePalette()
        if(item.group=="Insert"){
            if(sa!=null&&sb!=null)m.consumeRichSlash(sa,sb)
            when(item.id){
                "insert-checklist"->{m.convertDraftToChecklist();selected=null}
                "insert-paragraph"->{
                    val live=m.draft
                    if(live!=null){
                        val rr=taskAnchors(live.body)
                        val row=rr.firstOrNull{!it.virtual&&taskId(it)==current.id}?:rr.lastOrNull{!it.virtual}
                        if(row!=null){
                            val i=live.body.indexOf('\n',row.offset).let{if(it<0)live.body.length else it}
                            m.changeRichBody(live.body.substring(0,i)+"\n"+live.body.substring(i))
                            val next=m.draft?.body.orEmpty()
                            val para=introAnchors(next).firstOrNull{(i+1) in it.start..it.end}
                            if(para!=null)restoreTarget(para.id,TextRange(para.visibleAt(i+1)))
                        }else{introOpen=true;restoreTarget("checklist-intro",TextRange.Zero)}
                    }
                }
                "insert-attachment"->onPickAttachment(false);"insert-image"->onPickAttachment(true)
                "insert-scan"->onScan();"insert-voice"->onVoice()
            }
        }else{
            val range=m.applyRichCommand(item.id,a,b,sa,sb)?:return
            val now=m.draft?.let{fieldTarget(it,current.id)}?:current
            restoreTarget(now.id,TextRange(now.visible(range.first),now.visible(range.last)))
        }
    }
    val hasPalette=palette||slash!=null
    var highlighted by remember(slash?.query){mutableIntStateOf(0)}
    BackHandler(enabled=hasPalette){closePalette()}
    BoxWithConstraints(Modifier.fillMaxSize().onPreviewKeyEvent{e->
        if(e.type!=KeyEventType.KeyDown)false
        else if(!hasPalette&&dialog.isEmpty()&&selected!=null&&e.isCtrlPressed&&!m.busy){
            val id=when(e.key){Key.B->"bold";Key.I->"italic";Key.U->"underline";else->null}
            when{
                id!=null->{commands.firstOrNull{it.id==id}?.let(::choose);true}
                e.key==Key.Slash->{openPalette();true}
                e.key==Key.Z&&!e.isShiftPressed&&m.canUndo->{m.undoDraft();true}
                ((e.key==Key.Z&&e.isShiftPressed)||e.key==Key.Y)&&m.canRedo->{m.redoDraft();true}
                else->false
            }
        }
        else if(!hasPalette)false
        else if(e.key==Key.Escape){closePalette();true}
        else if(slash==null)false
        else {val words=slash!!.query.trim().lowercase().split(Regex("\\s+")).filter(String::isNotEmpty)
            val matches=commands.filter{item->words.all{w->item.label.contains(w,true)||item.id.contains(w,true)||item.group.contains(w,true)}}
            when {
                e.key==Key.DirectionDown&&matches.isNotEmpty()->{highlighted=(highlighted+1).coerceAtMost(matches.lastIndex);true}
                e.key==Key.DirectionUp&&matches.isNotEmpty()->{highlighted=(highlighted-1).coerceAtLeast(0);true}
                (e.key==Key.Enter||e.key==Key.NumPadEnter)&&matches.isNotEmpty()->{choose(matches[highlighted.coerceIn(0,matches.lastIndex)]);true}
                else->false
            }
        }
    }.testTag(if(d.checklist)"checklist-editor"else "note-editor")){
        val s=EditorStyle(maxWidth,dark,d.checklist)
        Box(Modifier.fillMaxSize().background(s.bg))
        val ime=WindowInsets.ime.getBottom(LocalDensity.current)>0
        if(!d.checklist)EditorScene(s,Modifier.fillMaxSize())
        // Distinct quiet paper for the checklist. The plain writing field never
        // acquires a separate card; all editor accents use the shared brand ink.
        BoxWithConstraints(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()
            .padding(horizontal=s.d(34))){
            val room=maxHeight
            Column(Modifier.fillMaxSize()){
                Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    EditorCircle(s,ExpandedGlyph.Back,"Back","editor-back",!m.busy,action={closePalette();onCancel()})
                    if(!d.checklist)EditorArt(s,"leaf",Modifier.size(24.dp))else EditorIcon(s,ExpandedGlyph.Check,Modifier.size(21.dp),s.gold)
                    EditorText(s,if(d.checklist)"Checklist" else "Grapsee Notes",32,Modifier.weight(1f),bold=true)
                    EditorSave(s,m.readable&&!m.busy&&!m.isRecordingVoice&&d.valid&&(d.changed||m.conflict),{
                        closePalette();dismissIme();m.save()
                    },Modifier.widthIn(min=66.dp).padding(horizontal=2.dp))
                    EditorCircle(s,ExpandedGlyph.Dots,"More","editor-more",!m.busy){closePalette();dialog="more"}
                }
                Column(Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState()).padding(horizontal=s.d(18))){
                    Spacer(Modifier.height(if(ime)7.dp else s.d(35)))
                    WriterField("editor-title",d.title,style=TextStyle(fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=s.t(58),color=s.ink,lineHeight=s.t(72)),
                        hint=if(d.checklist)"Untitled Checklist" else "Untitled Note",ink=s.ink.copy(alpha=.8f),accent=s.gold,enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=36.dp),
                        accessibility="Title",active={if(selected?.id!="editor-title"){selected=null;closePalette()}},onEdit=m::changeTitle)
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){
                        EditorIcon(s,ExpandedGlyph.CalendarCheck,Modifier.size(15.dp),s.muted)
                        EditorText(s,editorDate(d.created),26,color=s.muted)
                        Box(Modifier.size(1.dp,14.dp).background(s.edge))
                        Row(Modifier.heightIn(min=40.dp).testTag("editor-folder").clickable{dialog="folder"},verticalAlignment=Alignment.CenterVertically){
                            EditorIcon(s,ExpandedGlyph.Folder,Modifier.size(15.dp),s.muted)
                            Spacer(Modifier.width(4.dp));EditorText(s,(m.folders.firstOrNull{it.id==d.folderId}?.name?:"Unfiled")+" ⌄",26,color=s.muted)
                        }
                        if(d.tags.isNotEmpty())Box(Modifier.testTag("editor-tags-chip").clickable{dialog="tags"}.padding(4.dp)){
                            EditorText(s,m.snapshot().tags.firstOrNull{it.id==d.tags.first()}?.name?:"Tags",27,color=s.gold)
                        }
                    }
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        Box(Modifier.then(if(d.checklist)Modifier.width(42.dp)else Modifier.weight(1f)).height(1.dp).background(if(d.checklist)s.green else s.gold.copy(alpha=.62f)))
                        if(!d.checklist){
                            EditorArt(s,"editor_leaf_divider",Modifier.padding(horizontal=7.dp).size(16.dp))
                            Box(Modifier.weight(1f).height(1.dp).background(s.gold.copy(alpha=.62f)))
                        }
                    }
                    Spacer(Modifier.height(if(ime)8.dp else 14.dp))
                    if(!d.checklist){
                        WriterField("editor-body",d.body,runs=d.runs,style=TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(36),color=s.ink,lineHeight=s.t(53)),
                            hint="Start writing your note…",ink=s.muted,accent=s.gold,enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=maxOf(90.dp,room*.36f)),
                            accessibility="Body",onEdit=m::changeRichBody,active=::rememberSelection,
                            onTypedSelection={v->fieldValue("editor-body",d.body,v,0)},restore=restore)
                    }else ChecklistWriting(s,m,d,restore,showIntro=introOpen||!dark||draftChecklistIntro(d.body).isNotBlank(),onActive=::rememberSelection,
                        onTyped=::fieldValue,onMove={selected=null;closePalette();dismissIme()},focusTarget=::restoreTarget)
                    if(d.attachments.isNotEmpty()){
                        Spacer(Modifier.height(16.dp));EditorText(s,"Attachments",30,bold=true)
                        d.attachments.forEach{a->Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                            EditorIcon(s,ExpandedGlyph.Paperclip,Modifier.size(16.dp),s.gold)
                            EditorText(s,a.name,30,Modifier.weight(1f).clickable{onOpenAttachment(a)}.padding(8.dp))
                            ActionChip(s,"Remove "+a.name,"editor-remove-attachment-"+a.id,!m.busy,{m.removeDraftAttachment(a.id)}){Text("×",color=s.muted,fontSize=22.sp)}
                        }}
                    }
                    m.error?.let{Text(it,color=s.ink);TextButton(onClick=m::reload,enabled=!m.busy){Text("Reload notebook",color=s.gold)}}
                    if(m.conflict)EditorText(s,"The original changed. Save creates a separate note and keeps both versions.",27,color=s.muted)
                    Spacer(Modifier.height(if(d.checklist||ime)22.dp else s.d(170)))
                }
                Row(Modifier.fillMaxWidth().padding(bottom=3.dp),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.size(44.dp).editorChrome(s,EditorFinish.Circle).testTag("editor-insert").clickable(enabled=!m.busy){openPalette()}
                        .semantics{contentDescription="Insert or format"},contentAlignment=Alignment.Center){EditorIcon(s,ExpandedGlyph.Add,Modifier.size(20.dp))}
                    if(!hasPalette&&selected?.range?.collapsed==false) {
                        listOf("bold" to "B","italic" to "I","underline" to "U").forEach{(id,mark)->
                            ActionChip(s,id.replaceFirstChar{it.uppercase()},"editor-format-"+id,!m.busy,{commands.firstOrNull{it.id==id}?.let(::choose)}) {
                                Text(mark,fontFamily=FontFamily.Serif,color=s.ink,fontSize=18.sp,fontWeight=if(id=="bold")FontWeight.Bold else FontWeight.Normal,
                                    fontStyle=if(id=="italic")FontStyle.Italic else FontStyle.Normal,textDecoration=if(id=="underline")TextDecoration.Underline else TextDecoration.None)
                            }
                        }
                    }
                    if(!hasPalette&&selected?.range?.collapsed==true){
                        val choices=m.pendingRichStyles.filterValues{it.isNotEmpty()}.entries.take(2)
                        if(choices.isNotEmpty())Text(choices.joinToString(" · "){(k,v)->if(v=="true")k.replaceFirstChar{it.uppercase()} else v},
                            Modifier.widthIn(max=105.dp).clickable{openPalette()}.padding(horizontal=6.dp),color=s.gold,fontSize=12.sp,maxLines=1,overflow=TextOverflow.Ellipsis)
                    }
                    Spacer(Modifier.weight(1f))
                    if(m.isRecordingVoice)TextButton(onClick=onVoice,modifier=Modifier.testTag("editor-stop-recording")){Text("Stop recording",color=s.gold)}
                    if(m.canUndo||m.canRedo){
                        ActionChip(s,"Undo","editor-undo",m.canUndo,{closePalette();m.undoDraft()}){Text("↶",fontSize=24.sp,color=s.ink)}
                        ActionChip(s,"Redo","editor-redo",m.canRedo,{closePalette();m.redoDraft()}){Text("↷",fontSize=24.sp,color=s.ink)}
                    }
                }
            }
            if(hasPalette){
                val available=maxOf(76.dp,minOf(355.dp,room*(if(ime).59f else .48f)))
                WriterPalette(s,commands,slash?.query,query,{query=it},::closePalette,::choose,highlighted,
                    Modifier.align(Alignment.BottomCenter).padding(bottom=51.dp).heightIn(max=available))
            }
        }
        when(dialog){
            "folder"->EditorDialog(s,"Choose folder",{dialog=""}){EditorDialogAction(s,"Unfiled","editor-folder-unfiled"){m.changeFolder(null);dialog=""};m.folders.forEach{f->EditorDialogAction(s,f.name,"editor-folder-"+f.id){m.changeFolder(f.id);dialog=""}}}
            "tags"->EditorDialog(s,"Tags",{dialog=""}){m.snapshot().tags.forEach{tag->Row(Modifier.fillMaxWidth().heightIn(min=44.dp).testTag("editor-tag-"+tag.id).clickable{m.changeDraftTags(if(tag.id in d.tags)d.tags-tag.id else d.tags+tag.id)},verticalAlignment=Alignment.CenterVertically){Checkbox(tag.id in d.tags,onCheckedChange=null);Text(tag.name,color=s.ink)}};if(m.snapshot().tags.isEmpty())EditorText(s,"Create tags in Tags & Smart Collections.",28)}
            "more"->EditorDialog(s,"Note options",{dialog=""}){
                EditorDialogAction(s,"Save Draft","editor-save-draft",!m.busy&&!m.isRecordingVoice&&d.valid){dismissIme();m.saveDraft();dialog=""}
                EditorDialogAction(s,if(d.favorite)"Remove from Favorites" else "Add to Favorites","editor-favorite"){m.toggleDraftFavorite();dialog=""}
                EditorDialogAction(s,if(d.pinned)"Unpin" else "Pin","editor-pin"){m.toggleDraftPinned();dialog=""}
                EditorDialogAction(s,"Tags","editor-tags"){dialog="tags"}
                EditorDialogAction(s,"Folder","editor-folder-choice"){dialog="folder"}
                if(d.checklist&&draftChecklistIntro(d.body).isBlank())EditorDialogAction(s,"Add introduction","checklist-edit-intro"){introOpen=true;dialog="";restoreTarget("checklist-intro",TextRange.Zero)}
                EditorDialogAction(s,"Note artwork","editor-art"){dialog="art"}
                if(d.original!=null)EditorDialogAction(s,"Delete note","editor-delete"){dialog="";onDelete()}
                EditorDialogAction(s,"Cancel editing","editor-cancel"){dialog="";onCancel()}
            }
            "art"->EditorDialog(s,"Note artwork",{dialog=""}){EditorDialogAction(s,"Automatic","editor-art-auto"){m.changeArtwork(null);dialog=""};(0..9).chunked(3).forEach{indices->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){indices.forEach{i->Box(Modifier.weight(1f).height(s.touch(105)).editorPlate(s,d.artIndex==i,s.d(16)).testTag("editor-art-"+i).clickable{m.changeArtwork(i);dialog=""}.semantics{contentDescription="Artwork "+(i+1);this.selected=d.artIndex==i}){EditorArt(s,"expand_thumb_"+i,Modifier.fillMaxSize(),ContentScale.Crop)}}}}}
            else->Unit
        }
    }
}

/** Map visible UTF-16 positions through the optional escape on each literal
 * checklist prose line; those implementation bytes are never shown or styled. */
private class IntroAnchor(val line:Int,val start:Int,val end:Int,raw:String){
    val id:String get()=if(line==0)"checklist-intro" else "checklist-paragraph-"+line
    val text:String
    private val offsets:IntArray
    init{
        val out=StringBuilder();val map=ArrayList<Int>();var source=start
        raw.split('\n').forEachIndexed{i,lineText->
            if(i>0){out.append('\n');map.add(source-1)}
            val skip=checklistProseOffset(lineText)
            for(j in skip until lineText.length){map.add(source+j);out.append(lineText[j])}
            source+=lineText.length+1
        }
        map.add(end);offsets=map.toIntArray();text=out.toString()
    }
    fun rawAt(offset:Int)=offsets[offset.coerceIn(0,offsets.lastIndex)]
    fun visibleAt(raw:Int):Int{
        val pos=offsets.binarySearch(raw.coerceIn(start,end))
        return if(pos>=0)pos else (-pos-1).coerceAtMost(text.length)
    }
    fun markRuns(all:List<RichRun>)=all.mapNotNull{r->
        val a=visibleAt(r.start);val b=visibleAt(r.end)
        if(b>a)r.copy(start=a,end=b)else null
    }
}
private fun introAnchors(body:String):List<IntroAnchor>{
    if(body.isEmpty())return emptyList()
    val lines=body.split('\n');var offset=0;var i=0
    val result=ArrayList<IntroAnchor>()
    while(i<lines.size){
        val j=i;val first=offset
        if(checklistTask(lines[i])!=null){offset+=lines[i].length+1;i++;continue}
        while(i<lines.size&&checklistTask(lines[i])==null){offset+=lines[i].length+1;i++}
        val end=(offset-1).coerceAtMost(body.length)
        result+=IntroAnchor(j,first,end,body.substring(first,end))
    }
    return result
}
@Composable private fun ChecklistWriting(
    s:EditorStyle,m:NotesModel,d:Draft,restore:RestoreWriterSelection?,showIntro:Boolean,
    onActive:(WriterSelection)->Unit,onTyped:(String,String,TextFieldValue,Int)->Unit,
    onMove:()->Unit,focusTarget:(String,TextRange)->Unit,
){
    val rows=remember(d.body){taskAnchors(d.body)};val real=rows.filter{!it.virtual&&it.task.text.isNotBlank()}
    val intros=remember(d.body){introAnchors(d.body)}
    val centers=remember(d.draftId){mutableStateMapOf<Int,Float>()}
    var menu by remember(d.draftId){mutableStateOf<Int?>(null)}
    val trailing=rows.last()
    fun nextRow(row:TaskAnchor){
        val next=rows.getOrNull(rows.indexOfFirst{it.line==row.line}+1)?:trailing
        focusTarget(taskId(next),TextRange.Zero)
    }
    val sequence=(intros.map{it.line to true}+rows.map{it.line to false}).sortedBy{it.first}
    @Composable fun intro(anchor:IntroAnchor?){
        val id=anchor?.id?:"checklist-intro";val start=anchor?.start?:0
        val value=anchor?.text?:""
        Row(Modifier.fillMaxWidth().padding(vertical=5.dp),verticalAlignment=Alignment.Top){
            Box(Modifier.width(2.dp).height(23.dp).background(s.gold.copy(alpha=.75f)));Spacer(Modifier.width(8.dp))
            WriterField(id,value,0,remember(anchor,d.runs){anchor?.markRuns(d.runs)?:emptyList()},TextStyle(fontFamily=FontFamily.Serif,fontStyle=FontStyle.Italic,fontSize=s.t(32),color=s.ink,lineHeight=s.t(44)),
                "Add an introduction…",s.muted,s.gold,!m.busy,Modifier.weight(1f).heightIn(min=30.dp),active=onActive,
                onEdit={next->
                    val live=m.draft?:return@WriterField
                    if(anchor==null){
                        if(next.isNotEmpty())m.changeRichBody(encodeRichChecklistProse(next,emptyList()).text+if(live.body.isEmpty())"" else "\n"+live.body)
                    }else{
                        val current=introAnchors(live.body).firstOrNull{it.id==id}?:return@WriterField
                        m.changeRichBody(live.body.replaceRange(current.start,current.end,encodeRichChecklistProse(next,emptyList()).text))
                    }
                },onTypedSelection={onTyped(id,value,it,start)},restore=restore,accessibility="Checklist introduction")
        }
    }
    if(showIntro && intros.none{it.line==0})intro(null)
    sequence.forEach{(line,isIntro)->
        if(isIntro){val anchor=intros.first{it.line==line};key(anchor.id){intro(anchor)}}
        else{
            val row=rows.first{it.line==line}
            val blank=row.task.text.isBlank()&&row==trailing
            val id=taskId(row);val origin=row.offset+row.prefix
            key(id){
                var drag by remember{mutableFloatStateOf(0f)}
                Row(Modifier.fillMaxWidth().heightIn(min=45.dp)
                    .onGloballyPositioned{c->val bounds=c.boundsInWindow()
                        if(bounds.height>0f){val center=bounds.center.y;if(centers[row.line]!=center)centers[row.line]=center}else centers.remove(row.line)},
                    verticalAlignment=Alignment.CenterVertically){
                    if(blank){
                        ActionChip(s,"Focus new task","checklist-add",!m.busy,{focusTarget(id,TextRange(row.task.text.length))}){
                            EditorIcon(s,ExpandedGlyph.Add,Modifier.size(18.dp),s.gold)
                        }
                    }else{
                        Box(Modifier.size(44.dp).testTag("checklist-toggle-"+row.line).clickable(enabled=!m.busy){m.toggleDraftChecklist(row.line)}
                            .semantics{contentDescription=if(row.task.checked)"Mark incomplete"else "Mark complete";selected=row.task.checked},contentAlignment=Alignment.Center){
                            Box(Modifier.size(20.dp).clip(CircleShape).background(if(row.task.checked)s.green else Color.Transparent).border(1.dp,if(row.task.checked)s.green else s.gold,CircleShape),contentAlignment=Alignment.Center){
                                if(row.task.checked)EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(14.dp),Color.White)
                            }
                        }
                    }
                    val value=row.task.text
                    Column(Modifier.weight(1f)){
                        WriterField(id,value,origin,d.runs,TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(34),color=if(row.task.checked)s.muted else s.ink,
                            fontStyle=if(blank)FontStyle.Italic else FontStyle.Normal,lineHeight=s.t(46),textDecoration=if(row.task.checked)TextDecoration.LineThrough else TextDecoration.None),
                            "Add a task…",s.muted,s.gold,!m.busy,modifier=Modifier.fillMaxWidth().padding(vertical=8.dp),
                            active=onActive,onEdit={next->
                                val live=m.draft?:return@WriterField
                                val actual=taskAnchors(live.body).firstOrNull{it.line==row.line}?:return@WriterField
                                if(actual.virtual){
                                    if(next.isNotEmpty())m.changeRichBody(live.body+(if(live.body.isEmpty())"" else "\n")+"- [ ] "+next)
                                }else m.changeRichBody(live.body.replaceRange(actual.offset+actual.prefix,actual.offset+actual.prefix+actual.task.text.length,next))
                            },onTypedSelection={onTyped(id,value,it,origin)},restore=restore,next={nextRow(row)},accessibility=if(blank)"New checklist item" else "Task",allowBreaks=false,
                            onMultiline={proposed->
                                val live=m.draft?:return@WriterField
                                val actual=taskAnchors(live.body).firstOrNull{it.line==row.line}?:return@WriterField
                                val cooked=proposed.text.replace("\r\n","\n").replace('\r','\n')
                                val replace=cooked.split('\n').joinToString("\n- [ ] ")
                                if(actual.virtual)m.changeRichBody(live.body+(if(live.body.isEmpty())"" else "\n")+"- [ ] "+replace)
                                else m.changeRichBody(live.body.replaceRange(actual.offset+actual.prefix,actual.offset+actual.prefix+actual.task.text.length,replace))
                                val before=proposed.text.take(proposed.selection.end).replace("\r\n","\n").replace('\r','\n')
                                val added=before.count{it=='\n'}
                                focusTarget("checklist-task-"+(actual.line+added),TextRange(before.substringAfterLast('\n').length))
                            })
                        if(!s.dark&&!blank)Box(Modifier.fillMaxWidth().height(.65.dp).background(s.edge.copy(alpha=.54f)))
                    }
                    if(!blank){
                        Box(Modifier.size(44.dp).testTag("checklist-reorder-"+row.line)
                            .pointerInput(row.line,real.map{it.line},m.busy){if(!m.busy)detectDragGesturesAfterLongPress(
                                onDragStart={drag=0f},onDragCancel={drag=0f},onDrag={change,delta->change.consume();drag+=delta.y},
                                onDragEnd={
                                    val start=centers[row.line]
                                    if(start!=null){
                                        val target=real.filter{centers.containsKey(it.line)}.minByOrNull{kotlin.math.abs((centers[it.line]?:start)-(start+drag))}
                                        if(target!=null&&target.line!=row.line){onMove();m.moveDraftChecklistTo(row.line,target.line)}
                                    }
                                    drag=0f
                                }
                            )}.clickable(enabled=!m.busy){menu=row.line}.semantics{contentDescription="Reorder task; drag or tap for actions"},contentAlignment=Alignment.Center){
                            EditorText(s,"⠿",32,color=if(drag!=0f)s.gold else s.muted.copy(alpha=.8f))
                        }
                    }else Spacer(Modifier.width(8.dp))
                }
            }
        }
    }
    menu?.let{line->
        val i=real.indexOfFirst{it.line==line}
        EditorDialog(s,"Task actions",{menu=null}){
            EditorDialogAction(s,"Move up","checklist-move-up",i>0){onMove();m.moveDraftChecklist(line,-1);menu=null}
            EditorDialogAction(s,"Move down","checklist-move-down",i>=0&&i<real.lastIndex){onMove();m.moveDraftChecklist(line,1);menu=null}
            EditorDialogAction(s,"Remove task","checklist-remove",i>=0){onMove();m.removeDraftChecklist(line);menu=null}
        }
    }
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
