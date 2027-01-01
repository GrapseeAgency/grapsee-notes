package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.input.key.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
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
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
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
import androidx.compose.ui.graphics.drawscope.rotate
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

@Immutable
private class EditorStyle(val width:Dp,val dark:Boolean,val checklist:Boolean,
    val appearance:NoteWritingColors=noteWritingColors(null,dark,checklist,null,null)){
    fun d(n:Int)=width*(n/934f)
    fun t(n:Int)=(width.value*n/934f).sp
    fun touch(n:Int)=maxOf(d(n),48.dp)
    val bg=appearance.background
    val ink=appearance.ink
    val pen=appearance.pen
    val muted=appearance.muted
    val gold=appearance.accent
    val edge=appearance.edge
    val panel=appearance.panel
    val green=if(appearance.customBackground)appearance.accent else Color(0xff777932)
}
@Composable private fun EditorText(s:EditorStyle,text:String,size:Int=32,modifier:Modifier=Modifier,bold:Boolean=false,italic:Boolean=false,color:Color=s.ink){
    Text(text,modifier,color=color,fontSize=s.t(size),fontFamily=FontFamily.Serif,fontWeight=if(bold)FontWeight.Bold else FontWeight.Normal,fontStyle=if(italic)FontStyle.Italic else FontStyle.Normal,lineHeight=s.t((size*1.24).toInt()))
}
private enum class EditorFinish(val x:Int,val y:Int,val w:Int,val h:Int){Format(0,0,880,94),Tool(0,110,892,130),Action(0,256,872,122),Draft(0,394,280,90),Save(300,394,265,94),Circle(580,394,84,84)}
@Composable private fun Modifier.editorChrome(s:EditorStyle,finish:EditorFinish):Modifier{
    if(s.checklist||s.appearance.customBackground)return editorPlate(s,active=finish==EditorFinish.Save)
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
@Composable private fun EditorScene(s:EditorStyle,modifier:Modifier,quiet:Boolean=false){
    val art=ImageBitmap.imageResource(if(s.dark)R.drawable.dark_editor_scene else R.drawable.light_editor_scene)
    Canvas(modifier){
        val w=size.width.roundToInt();val h=size.height.roundToInt()
        if(w>0&&h>0){
            val scale=w/934f
            val lower=if(s.dark)1028 else 1091
            // Re-seat the desk at the lower edge: the old image reserves the final 340px for removed tool trays.
            val sceneEnd=1370
            val top=(500*scale).roundToInt();val bottom=h-((sceneEnd-lower)*scale).roundToInt()
            if(bottom<=top){drawImage(art,IntOffset.Zero,IntSize(934,sceneEnd),IntOffset.Zero,IntSize(w,h),alpha=if(quiet).25f else 1f,filterQuality=FilterQuality.High)}
            else {val src=intArrayOf(0,500,lower,sceneEnd);val dst=intArrayOf(0,top,bottom,h)
                for(i in 0..2)drawImage(art,IntOffset(0,src[i]),IntSize(934,src[i+1]-src[i]),IntOffset(0,dst[i]),IntSize(w,dst[i+1]-dst[i]),alpha=if(quiet&&i==2).12f else 1f,filterQuality=FilterQuality.High)
            }
        }
    }
}
private fun Modifier.editorPlate(s:EditorStyle,active:Boolean=false,radius:Dp=s.d(45)):Modifier{
    val shape=RoundedCornerShape(radius)
    val colors=if(s.appearance.customBackground){
        if(active)listOf(lerp(s.gold,s.panel,.14f),s.gold)else listOf(s.panel,lerp(s.panel,s.bg,.65f))
    }else if(active)if(s.dark)listOf(Color(0xff5b4d27),Color(0xff24251a))else listOf(Color(0xffa3a352),Color(0xff565c21))else if(s.dark)listOf(Color(0xff282a23),s.panel)else listOf(Color(0xfffff7e8),s.panel)
    return shadow(if(s.dark)0.dp else s.d(6),shape).clip(shape).background(Brush.verticalGradient(colors)).border(s.d(if(active)3 else 2),if(active)s.gold else s.edge,shape)
}
@Composable private fun EditorArt(s:EditorStyle,name:String,modifier:Modifier,scale:ContentScale=ContentScale.Fit){
    val context=LocalContext.current
    val res=remember(name,s.dark){context.resources.getIdentifier((if(s.dark)"dark_" else "light_")+name,"drawable",context.packageName)}
    if(res!=0)Image(painterResource(res),null,modifier,contentScale=scale)
}
@Composable private fun EditorIcon(s:EditorStyle,g:ExpandedGlyph,modifier:Modifier=Modifier,color:Color=s.ink)=ExpandedIcon(g,color,modifier)
@Composable private fun EditorCircle(s:EditorStyle,g:ExpandedGlyph,label:String,id:String,enabled:Boolean=true,color:Color=s.ink,action:()->Unit){
    Box(Modifier.size(s.touch(70)).testTag(id).clickable(enabled=enabled,onClick=action).semantics{contentDescription=label},contentAlignment=Alignment.Center){
        Box(Modifier.size(maxOf(s.d(70),44.dp)).editorChrome(s,EditorFinish.Circle),contentAlignment=Alignment.Center){
            EditorIcon(s,g,Modifier.size(s.d(36)),if(enabled)color else s.muted)
        }
    }
}
internal data class EditorSaveGeometry(val width:Float,val height:Float,val hitHeight:Float,val showLabel:Boolean)
internal fun editorSaveGeometry(screenWidthDp:Float,labelWidthDp:Float,labelHeightDp:Float):EditorSaveGeometry{
    val baseWidth=(screenWidthDp*232f/934f).coerceIn(92f,126f)
    val baseHeight=(screenWidthDp*68f/934f).coerceIn(28f,38f)
    val available=maxOf(baseWidth,(screenWidthDp*.36f).coerceIn(96f,148f))
    val neededHeight=maxOf(baseHeight,labelHeightDp+4f)
    val neededWidth=maxOf(baseWidth,labelWidthDp+18f+5f+16f,neededHeight*2.2f)
    val fits=neededHeight<=44f&&neededWidth<=available
    val height=if(fits)neededHeight else baseHeight
    val width=if(fits)neededWidth else baseWidth
    return EditorSaveGeometry(width,height,maxOf(48f,height+6f),fits)
}
@Composable private fun EditorSave(s:EditorStyle,enabled:Boolean,saving:Boolean,working:Boolean,recording:Boolean,action:()->Unit,modifier:Modifier=Modifier){
    val label=if(saving)"Saving" else if(working&&!enabled)"Wait" else "Save"
    val labelStyle=TextStyle(fontSize=15.sp,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold)
    val measurer=rememberTextMeasurer()
    val density=LocalDensity.current
    val measured=measurer.measure(AnnotatedString(label),style=labelStyle,maxLines=1,softWrap=false).size
    val geometry=with(density){editorSaveGeometry(s.width.value,measured.width.toDp().value,measured.height.toDp().value)}
    val interaction=remember{MutableInteractionSource()}
    val pressed by interaction.collectIsPressedAsState()
    // New actual vector pill, not the old near-square raster chrome. At the
    // 720px device width the visible face is about 179×52px, with an independent
    // generous native hit box. Actual pressed color/border changes instantly.
    val base=if(s.appearance.customBackground)s.gold else if(s.dark)Color(0xff73532e)else Color(0xff657239)
    val color=if(s.appearance.customBackground)readableNoteInk(base)else if(s.dark)Color(0xffffefcf)else Color.White
    fun safeTone(value:Color)=if(noteContrast(value,color)>=4.5f)value else base
    val top=safeTone(if(pressed)lerp(base,Color.Black,.15f)else base)
    val bottom=safeTone(if(s.appearance.customBackground)lerp(base,s.panel,.13f)else if(s.dark)Color(0xff47331b)else Color(0xff435022))
    val edge=if(s.appearance.customBackground)s.gold else if(s.dark)Color(0xffdfbd7b)else Color(0xffc5af6b)
    val shape=RoundedCornerShape(50)
    Box(modifier.width(geometry.width.dp).heightIn(min=geometry.hitHeight.dp).testTag("editor-save")
        .clickable(interactionSource=interaction,indication=null,enabled=enabled,role=Role.Button,onClick=action)
        .semantics{
            contentDescription="Save"
            stateDescription=when{saving->"Saving note";working&&enabled->"Save after the current change finishes";working->"Please wait";recording->"Stop recording before saving";else->"Ready to save"}
        },contentAlignment=Alignment.Center){
        Row(Modifier.fillMaxWidth().height(geometry.height.dp).testTag("editor-save-face")
            .alpha(if(enabled||working)1f else .64f).shadow(if(pressed||s.dark)0.dp else 2.dp,shape)
            .clip(shape).background(Brush.verticalGradient(listOf(top,bottom)))
            .border(if(pressed)1.5.dp else 1.dp,edge,shape).padding(horizontal=7.dp),
            horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
            if(working&&!enabled)CircularProgressIndicator(Modifier.size(17.dp).testTag("editor-save-progress"),color=color,strokeWidth=2.dp)
            else EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(if(geometry.showLabel)19.dp else 21.dp),color)
            if(geometry.showLabel){Spacer(Modifier.width(5.dp));Text(label,color=color,style=labelStyle,maxLines=1,softWrap=false)}
        }
    }
}

private data class DirectPersonalizationAction(val id:String,val title:String,val spoken:String,val glyph:ExpandedGlyph,val destination:String,val active:Boolean)
@Composable private fun EditorPersonalizationDock(s:EditorStyle,hasCover:Boolean,hasTheme:Boolean,compactIme:Boolean,enabled:Boolean,recording:Boolean,open:(String)->Unit){
    val actions=remember(hasCover,hasTheme){listOf(
        DirectPersonalizationAction("cover","Cover","Cover artwork",ExpandedGlyph.ImageIcon,"art",hasCover),
        DirectPersonalizationAction("theme","Theme & pen","Note theme and writing pen",ExpandedGlyph.Palette,"theme",hasTheme),
        DirectPersonalizationAction("templates","Templates","Editable note templates",ExpandedGlyph.GridTable,"templates",false)
    )}
    BoxWithConstraints(Modifier.fillMaxWidth().padding(top=3.dp,bottom=7.dp).testTag("editor-direct-personalization")){
        val fontScale=LocalDensity.current.fontScale
        val vertical=maxWidth<340.dp||fontScale>1.18f
        val iconOnly=compactIme||fontScale>1.65f||maxWidth<244.dp
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalAlignment=Alignment.CenterVertically){
            for(item in actions){
                val available=enabled&&(!recording||item.id!="templates")
                val pressedSource=remember(item.id){MutableInteractionSource()}
                val pressed by pressedSource.collectIsPressedAsState()
                val shape=RoundedCornerShape(12.dp)
                Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("editor-direct-"+item.id)
                    .clickable(interactionSource=pressedSource,indication=null,enabled=available,role=Role.Button){open(item.destination)}
                    .semantics{contentDescription=item.spoken;if(item.active)stateDescription="Personalized" else if(!available&&recording)stateDescription="Stop recording first"},
                    contentAlignment=Alignment.Center){
                    val fill=if(pressed)s.gold.copy(alpha=.25f)else if(item.active)lerp(s.panel,s.gold,.13f)else s.panel
                    val visuals=Modifier.fillMaxWidth().height(if(iconOnly)36.dp else if(vertical)51.dp else 40.dp)
                        .clip(shape).background(fill).border(if(item.active||pressed)1.2.dp else .75.dp,if(item.active||pressed)s.gold else s.edge,shape)
                        .alpha(if(available)1f else .45f).padding(horizontal=5.dp)
                    val label=if(vertical&&item.id=="theme")"Theme" else item.title
                    if(iconOnly){
                        Box(visuals,contentAlignment=Alignment.Center){
                            EditorIcon(s,item.glyph,Modifier.size(23.dp).testTag("editor-direct-icon-"+item.id),s.gold)
                            if(item.active)Box(Modifier.align(Alignment.TopEnd).padding(4.dp).size(5.dp).clip(CircleShape).background(s.gold))
                        }
                    }else if(vertical){
                        Column(visuals,verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){
                            EditorIcon(s,item.glyph,Modifier.size(20.dp).testTag("editor-direct-icon-"+item.id),s.gold)
                            Text(label,color=s.ink,fontSize=11.sp,fontWeight=FontWeight.SemiBold,maxLines=1,overflow=TextOverflow.Ellipsis)
                        }
                    }else{
                        Row(visuals,horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
                            EditorIcon(s,item.glyph,Modifier.size(20.dp).testTag("editor-direct-icon-"+item.id),s.gold)
                            Spacer(Modifier.width(5.dp));Text(label,color=s.ink,fontSize=12.sp,fontWeight=FontWeight.SemiBold,maxLines=1,overflow=TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
    }
}


private fun editorDate(value:Long)=SimpleDateFormat("MMM d, yyyy, h:mm a",Locale.getDefault()).format(Date(value))

/** Reserve two actual measured screen pixels in the existing noninteractive
 * prose gap when the regular mixed editor's expanded format strip is visible.
 * A full 48dp checklist row must not lose its final pixel to that viewport. */
internal fun paperMixedFormattingSectionGap(density:Density,reserve:Boolean):Dp=
    if(!reserve)22.dp else with(density){(22.dp.roundToPx()-2).coerceAtLeast(0).toDp()}

private val editorPresetItems by lazy {
    richCommands.map{WriterItem(it.id,if(it.key=="size")it.value+" sp" else it.label,it.category,it.key,it.value)}
}

private enum class EditorMiniGlyph { Close, Reload, Up, Down, Trash, Stop, Undo, Redo, Grip }
@Composable private fun EditorMiniIcon(glyph:EditorMiniGlyph,color:Color,modifier:Modifier=Modifier){
    Canvas(modifier){
        val w=size.width;val h=size.height;val sw=1.7.dp.toPx()
        fun line(x:Float,y:Float,X:Float,Y:Float)=drawLine(color,Offset(w*x,h*y),Offset(w*X,h*Y),sw,cap=StrokeCap.Round)
        fun arc(start:Float,sweep:Float,x:Float,y:Float,width:Float,height:Float)=drawArc(color,start,sweep,false,Offset(w*x,h*y),androidx.compose.ui.geometry.Size(w*width,h*height),style=Stroke(sw,cap=StrokeCap.Round))
        when(glyph){
            EditorMiniGlyph.Close->{line(.25f,.25f,.75f,.75f);line(.75f,.25f,.25f,.75f)}
            EditorMiniGlyph.Up->{line(.5f,.82f,.5f,.18f);line(.25f,.43f,.5f,.18f);line(.75f,.43f,.5f,.18f)}
            EditorMiniGlyph.Down->{line(.5f,.18f,.5f,.82f);line(.25f,.57f,.5f,.82f);line(.75f,.57f,.5f,.82f)}
            EditorMiniGlyph.Trash->{
                line(.16f,.24f,.84f,.24f);line(.38f,.24f,.38f,.13f);line(.38f,.13f,.62f,.13f);line(.62f,.13f,.62f,.24f)
                line(.25f,.28f,.29f,.86f);line(.29f,.86f,.71f,.86f);line(.71f,.86f,.75f,.28f)
                line(.43f,.39f,.43f,.74f);line(.57f,.39f,.57f,.74f)
            }
            EditorMiniGlyph.Reload->{arc(-53f,300f,.17f,.17f,.66f,.66f);line(.86f,.13f,.86f,.41f);line(.60f,.38f,.86f,.41f)}
            EditorMiniGlyph.Stop->drawRoundRect(color,Offset(w*.24f,h*.24f),androidx.compose.ui.geometry.Size(w*.52f,h*.52f),androidx.compose.ui.geometry.CornerRadius(w*.08f))
            EditorMiniGlyph.Undo->{arc(180f,210f,.20f,.30f,.65f,.57f);line(.18f,.24f,.18f,.58f);line(.18f,.58f,.52f,.58f)}
            EditorMiniGlyph.Redo->{arc(-30f,210f,.15f,.30f,.65f,.57f);line(.82f,.24f,.82f,.58f);line(.82f,.58f,.48f,.58f)}
            EditorMiniGlyph.Grip->for(x in listOf(.36f,.64f))for(y in listOf(.22f,.5f,.78f))drawCircle(color,w*.07f,Offset(w*x,h*y))
        }
    }
}
@Composable private fun EditorDialog(s:EditorStyle,title:String,onDismiss:()->Unit,dismissLabel:String="Done",tag:String?=null,content:@Composable ColumnScope.()->Unit){
    Dialog(onDismissRequest=onDismiss,properties=DialogProperties(usePlatformDefaultWidth=false)){
        BoxWithConstraints(Modifier.fillMaxWidth(.92f).widthIn(max=460.dp)){
            // Keep the actual footer/header reachable even in compact landscape
            // or with IME showing; content alone is vertically scrollable.
            val dialogHeight=maxHeight
            Column(Modifier.fillMaxWidth().heightIn(max=dialogHeight).clip(RoundedCornerShape(22.dp))
                .background(s.panel).border(1.dp,s.edge,RoundedCornerShape(22.dp)).padding(16.dp)
                .then(if(tag!=null)Modifier.testTag(tag) else Modifier)){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    EditorText(s,title,40,Modifier.weight(1f),bold=true)
                    TextButton(onClick=onDismiss){
                        if(dismissLabel=="Cancel")EditorMiniIcon(EditorMiniGlyph.Close,s.gold,Modifier.size(18.dp))
                        else EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(18.dp),s.gold)
                        Spacer(Modifier.width(5.dp));Text(dismissLabel,color=s.gold)
                    }
                }
                Column(Modifier.fillMaxWidth().weight(1f,fill=false).heightIn(max=380.dp).verticalScroll(rememberScrollState()),content=content)
            }
        }
    }
}
private fun editorActionGlyph(id:String):ExpandedGlyph?=when{
    id in setOf("editor-save-draft","editor-save-keep-draft")->ExpandedGlyph.Note
    id in setOf("editor-save-write","editor-save-body")->ExpandedGlyph.Pencil
    id=="editor-save-add-cover"->ExpandedGlyph.ImageIcon
    id=="editor-save-attach"->ExpandedGlyph.Paperclip
    id=="editor-save-dismiss"->null
    id=="editor-favorite"->ExpandedGlyph.Star
    id=="editor-pin"->ExpandedGlyph.Pin
    id=="editor-tags"||id.startsWith("editor-tag-")->ExpandedGlyph.Tag
    id.startsWith("editor-folder")->ExpandedGlyph.Folder
    id=="checklist-edit-intro"->ExpandedGlyph.Pencil
    id=="editor-art"->ExpandedGlyph.ImageIcon
    id=="editor-theme"->ExpandedGlyph.Palette
    id=="editor-templates"->ExpandedGlyph.GridTable
    id=="editor-link-apply"->ExpandedGlyph.Tick
    id.contains("cancel")||id.contains("delete")||id in setOf("checklist-move-up","checklist-move-down","checklist-remove")->null
    else->ExpandedGlyph.Note
}
@Composable private fun EditorActionGlyph(s:EditorStyle,id:String,color:Color=s.gold,glyphOverride:ExpandedGlyph?=null){
    val glyph=glyphOverride?:editorActionGlyph(id)
    Box(Modifier.size(34.dp).clip(RoundedCornerShape(10.dp)).background(s.bg.copy(alpha=.72f))
        .border(.7.dp,s.edge.copy(alpha=.7f),RoundedCornerShape(10.dp)),contentAlignment=Alignment.Center){
        if(glyph!=null)EditorIcon(s,glyph,Modifier.size(22.dp).testTag("editor-action-icon-"+id),color)
        else EditorMiniIcon(when(id){
            "checklist-move-up"->EditorMiniGlyph.Up
            "checklist-move-down"->EditorMiniGlyph.Down
            "checklist-remove","editor-delete"->EditorMiniGlyph.Trash
            else->EditorMiniGlyph.Close
        },color,Modifier.size(22.dp).testTag("editor-action-icon-"+id))
    }
}
@Composable private fun EditorDialogAction(s:EditorStyle,label:String,id:String,enabled:Boolean=true,active:Boolean?=null,glyph:ExpandedGlyph?=null,action:()->Unit){
    val shape=RoundedCornerShape(12.dp)
    Row(Modifier.fillMaxWidth().heightIn(min=54.dp).clip(shape)
        .background(if(active==true)s.gold.copy(alpha=.13f) else Color.Transparent)
        .testTag(id).clickable(enabled=enabled,role=Role.Button,onClick=action).semantics{if(active!=null)selected=active}
        .padding(horizontal=4.dp,vertical=6.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
        EditorActionGlyph(s,id,if(enabled)s.gold else s.muted.copy(alpha=.65f),glyph)
        Text(label,modifier=Modifier.weight(1f),color=if(enabled)s.ink else s.muted.copy(alpha=.65f),fontFamily=FontFamily.Serif,fontSize=16.sp)
        if(active==true)EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(18.dp),s.gold)
        else if(id in setOf("editor-art","editor-theme","editor-templates","editor-tags","editor-folder-choice"))
            EditorIcon(s,ExpandedGlyph.Arrow,Modifier.size(15.dp),s.muted)
    }
}


private data class LinkRequest(val body:String,val field:String,val selection:TextRange,val slash:SlashQuery?)
private data class StructuralWritingEdit(val beforeBody:String,val beforeChecklist:Boolean,val beforeField:String,val beforeSelection:TextRange,
    val afterBody:String,val afterChecklist:Boolean,val afterField:String,val afterSelection:TextRange)
private data class WriterFieldTarget(val id:String,val start:Int,val text:String,val intro:IntroAnchor?=null){
    fun raw(offset:Int)=intro?.rawAt(offset)?:start+offset
    fun visible(raw:Int)=intro?.visibleAt(raw)?:((raw-start).coerceIn(0,text.length))
}
internal data class TaskAnchor(val line:Int,val offset:Int,val prefix:Int,val task:DraftTask,val virtual:Boolean=false)
internal fun taskAnchors(body:String):List<TaskAnchor>{
    var pos=0
    val rows=body.split('\n')
    val out=ArrayList<TaskAnchor>()
    rows.forEachIndexed{i,raw->
        checklistTask(raw)?.let{out+=TaskAnchor(i,pos,raw.trimEnd('\r').length-it.text.length,it)}
        pos+=raw.length+1
    }
    val last=out.lastOrNull()
    // Only an actual unchecked blank *at the end of the document* is the
    // input placeholder. Other empty tasks remain real, editable and removable.
    if(last==null||last.task.text.isNotBlank()||last.task.checked||last.line!=rows.lastIndex){
        val start=if(body.isEmpty())0 else body.length+1
        out+=TaskAnchor(if(body.isEmpty())0 else rows.size,start,6,DraftTask(false,""),true)
    }
    return out
}
private fun taskId(r:TaskAnchor)="checklist-task-"+r.line
internal fun checklistAdder(row:TaskAnchor,all:List<TaskAnchor>)=
    row==all.lastOrNull()&&!row.task.checked&&row.task.text.isBlank()
internal fun checklistRealRows(all:List<TaskAnchor>)=all.filter{!it.virtual&&!checklistAdder(it,all)}
/** The placeholder introduction and its first persisted character occupy the
 * same key in the same native composition, preserving focus and IME. */
internal data class ChecklistWriterEntry(val line:Int,val intro:Boolean,val id:String)
internal fun checklistWriterEntries(body:String,showIntro:Boolean):List<ChecklistWriterEntry> =
    checklistWriterEntries(taskAnchors(body),introAnchors(body),showIntro)
private fun checklistWriterEntries(tasks:List<TaskAnchor>,intros:List<IntroAnchor>,showIntro:Boolean):List<ChecklistWriterEntry>{
    return buildList{
        if(showIntro&&intros.none{it.line==0})add(ChecklistWriterEntry(0,true,"checklist-intro"))
        intros.forEach{add(ChecklistWriterEntry(it.line,true,it.id))}
        tasks.forEach{add(ChecklistWriterEntry(it.line,false,taskId(it)))}
    }.sortedWith(compareBy<ChecklistWriterEntry>{it.line}.thenBy{!it.intro})
}
internal fun canRemoveWriterLink(runs:List<RichRun>,start:Int,end:Int,slashStart:Int?=null,slashEnd:Int?=null):Boolean{
    val a=minOf(start,end);val b=maxOf(start,end)
    return runs.any{r->
        r.key=="link"&&when{
            a!=b->r.start<b&&r.end>a
            slashStart!=null&&slashEnd!=null->(r.start<slashStart&&r.end>=slashStart)||(r.start<=slashEnd&&r.end>slashEnd)
            else->a>=r.start&&a<=r.end
        }
    }
}
private fun fieldTarget(d:Draft,id:String):WriterFieldTarget?{
    val shape=d.templatePresentation?.takeIf{it.layoutAttached}
    if(shape!=null&&id.startsWith("template-field-"))return paperVisibleTemplateField(shape,d.body,id.removePrefix("template-field-"))?.let{WriterFieldTarget(id,it.origin,it.visible)}
    if(shape!=null&&id=="editor-body")return null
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
    d.templatePresentation?.takeIf{it.layoutAttached}?.groups?.asSequence()?.flatMap{it.fields.asSequence()}?.firstOrNull()?.let{f->
        fieldTarget(d,"template-field-"+f.id)?.let{return it}
    }
    if(!d.checklist)return WriterFieldTarget("editor-body",0,d.body)
    val r=taskAnchors(d.body).last()
    return WriterFieldTarget(taskId(r),r.offset+r.prefix,r.task.text)
}
internal enum class WriterMarkCoverage { None, Mixed, All }
internal fun writerMarkCoverage(runs:List<RichRun>,start:Int,end:Int,key:String):WriterMarkCoverage{
    val a=minOf(start,end);val b=maxOf(start,end)
    if(a<0||a==b)return WriterMarkCoverage.None
    var cursor=a;var covered=0
    for(run in runs.asSequence().filter{it.key==key&&it.value=="true"&&it.end>a&&it.start<b}.sortedBy{it.start}){
        val left=maxOf(cursor,a,run.start);val right=minOf(b,run.end)
        if(right>left){covered+=right-left;cursor=right}
    }
    return when{covered==0->WriterMarkCoverage.None;covered>=b-a->WriterMarkCoverage.All;else->WriterMarkCoverage.Mixed}
}
@Composable private fun ActionChip(s:EditorStyle,label:String,tag:String,enabled:Boolean=true,action:()->Unit,coverage:WriterMarkCoverage?=null,content:@Composable ()->Unit){
    val selected=coverage==WriterMarkCoverage.All
    val mixed=coverage==WriterMarkCoverage.Mixed
    Box(Modifier.size(48.dp).clip(CircleShape)
        .background(if(selected)s.gold.copy(alpha=.23f) else if(mixed)s.panel else Color.Transparent)
        .then(if(selected||mixed)Modifier.border(1.dp,s.gold,CircleShape)else Modifier)
        .testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=action)
        .semantics{
            contentDescription=label
            if(coverage!=null){
                this.selected=selected
                stateDescription=when(coverage){WriterMarkCoverage.All->"Applied";WriterMarkCoverage.Mixed->"Partially applied";WriterMarkCoverage.None->"Not applied"}
            }
        }.alpha(if(enabled)1f else .45f),contentAlignment=Alignment.Center){content()}
}
/** Small, real native examples, not an image of a command menu. The text
 * formatting and RGB shown here use the same values the actual command stores. */
@Composable private fun WriterCommandPreview(s:EditorStyle,item:WriterItem,modifier:Modifier=Modifier){
    val preview=writerPreview(item)
    val mark=modifier.widthIn(min=40.dp).heightIn(min=36.dp).testTag("editor-command-preview-"+item.id)
    val font=when(item.value){"serif"->FontFamily.Serif;"sans"->FontFamily.SansSerif;"mono"->FontFamily.Monospace;"cursive"->FontFamily.Cursive;else->FontFamily.Serif}
    Box(mark,contentAlignment=Alignment.Center){
        when(preview){
            WriterPreview.Color,WriterPreview.Highlight->{
                val sample=writerSpanColor(item.value)?:s.ink
                val contrast=if(sample.luminance()>.43f)Color(0xff221d16)else Color(0xfffff7eb)
                Text("Aa",Modifier.clip(RoundedCornerShape(5.dp)).background(if(preview==WriterPreview.Color)contrast else sample)
                    .border(.7.dp,s.edge,RoundedCornerShape(5.dp)).padding(horizontal=5.dp,vertical=2.dp),
                    color=if(preview==WriterPreview.Color)sample else contrast,fontFamily=FontFamily.Serif,fontSize=18.sp,fontWeight=FontWeight.Medium)
            }
            WriterPreview.Align,WriterPreview.Indent->{
                val align=when(item.value){"center"->Alignment.CenterHorizontally;"right"->Alignment.End;else->Alignment.Start}
                Column(Modifier.width(37.dp).padding(start=if(preview==WriterPreview.Indent)((item.value.toIntOrNull()?:0)*4).dp else 0.dp),
                    horizontalAlignment=align,verticalArrangement=Arrangement.spacedBy(4.dp)){
                    for(n in listOf(1f,.72f,.88f))Box(Modifier.fillMaxWidth(if(item.value=="justify")1f else n).height(2.dp).background(s.gold,RoundedCornerShape(1.dp)))
                }
            }
            WriterPreview.Bullet,WriterPreview.Numbered,WriterPreview.Checklist->Text(
                when(preview){WriterPreview.Numbered->"1. Aa";WriterPreview.Checklist->"☐ Aa";else->"• Aa"},
                color=s.gold,fontSize=15.sp,fontFamily=FontFamily.Serif)
            WriterPreview.Quote->Row(verticalAlignment=Alignment.CenterVertically){
                Box(Modifier.width(2.dp).height(26.dp).background(s.gold))
                Text(" Aa",color=s.ink,fontStyle=FontStyle.Italic,fontSize=16.sp,fontFamily=FontFamily.Serif)
            }
            WriterPreview.CodeBlock,WriterPreview.InlineCode->Text(if(preview==WriterPreview.CodeBlock)"</>" else "<>",Modifier.clip(RoundedCornerShape(5.dp))
                .background(writerCodeBlockColor).padding(horizontal=4.dp,vertical=if(preview==WriterPreview.CodeBlock)6.dp else 2.dp),
                color=s.ink,fontFamily=FontFamily.Monospace,fontSize=16.sp)
            WriterPreview.Callout->Box(Modifier.width(42.dp).height(30.dp).clip(RoundedCornerShape(5.dp))
                .background(writerCalloutColor).border(.7.dp,s.gold,RoundedCornerShape(5.dp)),contentAlignment=Alignment.Center){
                EditorIcon(s,ExpandedGlyph.Callout,Modifier.size(18.dp),s.gold)
            }
            WriterPreview.File,WriterPreview.Image,WriterPreview.Scan,WriterPreview.Paragraph->EditorIcon(s,
                when(preview){WriterPreview.File->ExpandedGlyph.Paperclip;WriterPreview.Image->if(item.id=="insert-sticker")ExpandedGlyph.Bloom else ExpandedGlyph.ImageIcon;WriterPreview.Scan->ExpandedGlyph.Scan;else->ExpandedGlyph.Note},
                Modifier.size(23.dp),s.gold)
            WriterPreview.Voice->Canvas(Modifier.size(24.dp)){
                val sw=1.7.dp.toPx();val w=size.width;val h=size.height
                val stroke=Stroke(sw)
                drawRoundRect(s.gold,Offset(w*.34f,h*.06f),androidx.compose.ui.geometry.Size(w*.32f,h*.56f),androidx.compose.ui.geometry.CornerRadius(w*.16f),style=stroke)
                drawArc(s.gold,0f,180f,false,Offset(w*.19f,h*.29f),androidx.compose.ui.geometry.Size(w*.62f,h*.57f),style=stroke)
                drawLine(s.gold,Offset(w*.5f,h*.86f),Offset(w*.5f,h*.98f),sw)
                drawLine(s.gold,Offset(w*.34f,h*.98f),Offset(w*.66f,h*.98f),sw)
            }
            WriterPreview.LeadWord->Row(verticalAlignment=Alignment.Bottom){
                Text("Aa",color=s.ink,fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=23.sp)
                Text("text",color=s.ink,fontFamily=FontFamily.Serif,fontSize=11.sp,modifier=Modifier.padding(start=2.dp,bottom=3.dp))
            }
            WriterPreview.Cover,WriterPreview.Theme->EditorIcon(s,
                if(preview==WriterPreview.Cover)ExpandedGlyph.ImageIcon else ExpandedGlyph.Palette,Modifier.size(27.dp),s.gold)
            WriterPreview.Template->Box(Modifier.size(33.dp).clip(RoundedCornerShape(5.dp)).border(1.dp,s.gold,RoundedCornerShape(5.dp)),contentAlignment=Alignment.Center){
                Column(Modifier.padding(5.dp),verticalArrangement=Arrangement.spacedBy(3.dp)){
                    Box(Modifier.fillMaxWidth(.67f).height(3.dp).background(s.gold))
                    repeat(3){Box(Modifier.fillMaxWidth().height(1.dp).background(s.muted))}
                }
            }
            WriterPreview.Link->Canvas(Modifier.size(28.dp)){
                val w=size.width;val h=size.height;val sw=1.8.dp.toPx()
                rotate(-45f,center){
                    val corner=androidx.compose.ui.geometry.CornerRadius(h*.19f)
                    val segment=androidx.compose.ui.geometry.Size(w*.50f,h*.37f)
                    drawRoundRect(s.gold,Offset(w*.02f,h*.315f),segment,corner,style=Stroke(sw))
                    drawRoundRect(s.gold,Offset(w*.48f,h*.315f),segment,corner,style=Stroke(sw))
                }
                if(item.id=="remove-link")drawLine(s.ink,Offset(w*.13f,h*.14f),Offset(w*.87f,h*.86f),sw,cap=StrokeCap.Round)
            }
            WriterPreview.Reset->Text(if(item.key=="indent")"↤" else "T×",color=s.ink,fontSize=20.sp,fontFamily=FontFamily.Serif)
            else->{
                val heading=item.value.toIntOrNull()?.coerceIn(1,6)?:1
                val size=when(preview){
                    WriterPreview.Size->(item.value.toIntOrNull()?:16).sp
                    WriterPreview.Heading->(18f*listOf(1.8f,1.58f,1.4f,1.28f,1.16f,1.08f)[heading-1]).sp
                    else->20.sp
                }
                val sample=when(preview){WriterPreview.Size->"A";WriterPreview.Heading->"H$heading";WriterPreview.Bold->"B";WriterPreview.Italic->"I";WriterPreview.Underline->"U";WriterPreview.Strike->"S";else->"Aa"}
                Text(sample,
                    color=s.ink,fontFamily=if(preview==WriterPreview.Font)font else FontFamily.Serif,fontSize=size,
                    fontWeight=if(preview in setOf(WriterPreview.Bold,WriterPreview.Heading))FontWeight.Bold else FontWeight.Normal,
                    fontStyle=if(preview==WriterPreview.Italic)FontStyle.Italic else FontStyle.Normal,
                    textDecoration=when(preview){WriterPreview.Underline->TextDecoration.Underline;WriterPreview.Strike->TextDecoration.LineThrough;else->null},
                    maxLines=1)
            }
        }
    }
}

@Composable private fun WriterPalette(s:EditorStyle,items:List<WriterItem>,typed:String?,query:String,change:(String)->Unit,onClose:()->Unit,choose:(WriterItem)->Unit,highlighted:Int,modifier:Modifier=Modifier){
    val q=typed?:query
    val sections=remember(items,q){writerPaletteSections(items,q)}
    val flattened=remember(sections){sections.flatMap{it.items}}
    val indices=remember(flattened){flattened.mapIndexed{ix,item->item.id to ix}.toMap()}
    // Search starts a new list instead of issuing a scroll request on every
    // keystroke. Only hardware focus navigation may scroll a hidden tile.
    val state=remember(q){LazyGridState()}
    var previousHighlight by remember(state){mutableIntStateOf(0)}
    LaunchedEffect(highlighted,state){
        val moved=previousHighlight!=highlighted
        previousHighlight=highlighted
        if(typed!=null&&moved&&flattened.isNotEmpty()){
            val item=flattened[highlighted.coerceIn(0,flattened.lastIndex)]
            if(!state.layoutInfo.visibleItemsInfo.any{it.key==item.id}){
                var gridIndex=0
                for(section in sections){
                    gridIndex++
                    val at=section.items.indexOfFirst{it.id==item.id}
                    if(at>=0){state.scrollToItem(gridIndex+at);break}
                    gridIndex+=section.items.size
                }
            }
        }
    }
    val shape=RoundedCornerShape(17.dp)
    Column(modifier.fillMaxWidth().shadow(6.dp,shape).clip(shape).background(s.panel).border(1.dp,s.edge,shape).padding(8.dp).testTag("editor-command-menu")){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            if(typed==null){
                EditorIcon(s,ExpandedGlyph.Search,Modifier.padding(horizontal=4.dp).size(19.dp),s.muted)
                BasicTextField(query,change,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("editor-command-query")
                    .semantics{contentDescription="Search commands, for example heading, bold or blue"},singleLine=true,textStyle=TextStyle(color=s.ink,fontSize=15.sp),
                    cursorBrush=SolidColor(s.gold),decorationBox={inner->
                        // Keep the actual editable field and touch area at
                        // full height. Padding belongs to its text decoration,
                        // not outside the native editor semantics.
                        Box(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(horizontal=5.dp,vertical=10.dp),contentAlignment=Alignment.CenterStart){
                            if(query.isEmpty())Text("Search: heading, bold, blue…",color=s.muted,fontSize=14.sp,maxLines=1)
                            inner()
                        }
                    })
            }else Text(if(q.isEmpty())"Slash commands" else "/$q",modifier=Modifier.weight(1f).padding(horizontal=8.dp),color=s.ink,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
            ActionChip(s,"Close commands","editor-command-close",action=onClose){EditorMiniIcon(EditorMiniGlyph.Close,s.muted,Modifier.size(22.dp))}
        }
        if(flattened.isEmpty())Text("No matching commands",Modifier.padding(12.dp),color=s.muted)
        BoxWithConstraints(Modifier.fillMaxWidth().weight(1f,fill=false)){
            val columns=writerPaletteColumns(maxWidth.value,LocalDensity.current.fontScale)
            LazyVerticalGrid(columns=GridCells.Fixed(columns),state=state,modifier=Modifier.fillMaxWidth().testTag("editor-command-grid"),
                horizontalArrangement=Arrangement.spacedBy(6.dp),verticalArrangement=Arrangement.spacedBy(5.dp)){
                sections.forEach{section->
                    item(key="section:"+section.title,span={GridItemSpan(maxLineSpan)}){
                        Text(section.title,Modifier.fillMaxWidth().padding(top=6.dp,bottom=2.dp,start=3.dp).testTag("editor-command-section-"+section.title),
                            color=s.muted,fontSize=12.sp,fontWeight=FontWeight.Medium)
                    }
                    items(count=section.items.size,key={section.items[it].id}){ix->
                        val item=section.items[ix]
                        val active=typed!=null&&indices[item.id]==highlighted
                        val tile=RoundedCornerShape(9.dp)
                        Row(Modifier.fillMaxWidth().heightIn(min=52.dp).clip(tile)
                            .background(if(active)s.gold.copy(alpha=.20f)else s.bg.copy(alpha=if(s.dark).6f else .74f))
                            .border(.7.dp,if(active)s.gold else s.edge.copy(alpha=.48f),tile)
                            .testTag("editor-command-"+item.id).clickable{choose(item)}.semantics{selected=active}
                            .padding(horizontal=7.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically){
                            WriterCommandPreview(s,item)
                            Spacer(Modifier.width(5.dp))
                            Text(item.label,Modifier.weight(1f),color=s.ink,fontSize=13.sp,lineHeight=17.sp)
                        }
                    }
                }
            }
        }
    }
}

private class PaperDocumentCoverRemovalOwner(val draft:Draft,val routeOwner:Any)
private class PaperStickerPickerUi(val request:PaperStickerInsertRequest,val field:String,val selection:TextRange)

// Keep section bodies in separate Compose methods. Inlining the entire editor
// into one BoxWithConstraints lambda produced invalid DEX register types on ART.
// This boundary adds no layout node, so Column weights and scrolling are unchanged.
@Composable private fun EditorSection(content: @Composable () -> Unit) {
    content()
}

@Composable internal fun ReferenceNotesEditor(m:NotesModel,d:Draft,onCancel:()->Unit,onDelete:()->Unit,onPickAttachment:(Boolean)->Unit,onScan:()->Unit,onVoice:()->Unit,onOpenAttachment:(NoteAttachment)->Unit,onPickCover:()->Unit){
    val dark=notesDarkTheme()
    val paper=LocalGrapseePaper.current
    // The storage checklist flag also covers rich notes containing embedded
    // tasks. Real prose and real task rows distinguish a mixed note from a
    // dedicated checklist; never clear the flag or flatten the document.
    val paperRoute=remember(d.checklist,d.body,d.original){paperEditorRoute(d)}
    val paperPopulated=paper&&paperRoute==PaperEditorRoute.PopulatedNote
    val paperChecklist=paper&&paperRoute==PaperEditorRoute.Checklist
    val paperPalette=GrapseePaperPalette(dark)
    val focus=LocalFocusManager.current
    val keyboard=LocalSoftwareKeyboardController.current
    val dismissIme={focus.clearFocus(force=true);keyboard?.hide();Unit}
    var dialog by rememberSaveable(d.draftId){mutableStateOf("")}
    val editorWritingScroll=rememberScrollState()
    var selected by remember(d.draftId){mutableStateOf<WriterSelection?>(null)}
    var restore by remember(d.draftId){mutableStateOf<RestoreWriterSelection?>(null)}
    var generation by remember(d.draftId){mutableIntStateOf(0)}
    var palette by remember(d.draftId){mutableStateOf(false)}
    // The palette search field is a different native focus target; never let
    // a focus-induced selection collapse retarget a real formatting action.
    var manualTarget by remember(d.draftId){mutableStateOf<LinkRequest?>(null)}
    var query by remember(d.draftId){mutableStateOf("")}
    var slash by remember(d.draftId){mutableStateOf<SlashQuery?>(null)}
    var slashField by remember(d.draftId){mutableStateOf<String?>(null)}
    var introOpen by rememberSaveable(d.draftId){mutableStateOf(false)}
    var directFormat by rememberSaveable(d.draftId){mutableStateOf(d.original!=null&&m.paperEditorFormatting)}
    var linkRequest by remember(d.draftId){mutableStateOf<LinkRequest?>(null)}
    val stickerOwner=m.homeDeleteRouteOwner
    var documentCoverRemoval by remember(d.draftId){mutableStateOf<PaperDocumentCoverRemovalOwner?>(null)}
    var stickerPicker by remember(d.draftId){mutableStateOf<PaperStickerPickerUi?>(null)}
    var selectedSticker by rememberSaveable(d.draftId){mutableStateOf<String?>(null)}
    var stickerReveal by remember(d.draftId){mutableLongStateOf(0L)}
    var coverCatalog by remember(d.draftId){mutableStateOf<Pair<PaperCatalogCoverRequest,String>?>(null)}
    val coverPageState=rememberSaveableStateHolder()
    var coverPageKey by rememberSaveable(d.draftId){mutableLongStateOf(0L)}
    var coverActionEpoch by remember(d.draftId){mutableLongStateOf(0L)}
    var linkUrl by remember(d.draftId){mutableStateOf("")}
    var linkError by remember(d.draftId){mutableStateOf<String?>(null)}
    var bodyLayoutHeight by remember(d.draftId){mutableIntStateOf(0)}
    val structuralEdits=remember(d.draftId){mutableStateListOf<StructuralWritingEdit>()}
    fun closePalette(){palette=false;manualTarget=null;slash=null;slashField=null;query=""}
    fun restoreTarget(id:String,range:TextRange,showIme:Boolean=false,restoreFocus:Boolean=true){
        generation+=1;restore=RestoreWriterSelection(id,range,generation,showIme,restoreFocus)
    }
    fun currentDocumentCoverAction()=paper&&m.draft===d&&m.homeDeleteRouteOwner===stickerOwner&&
        !m.busy&&!m.saveRequested&&!m.customCoverImportBusy&&d.paperDocumentCoverChoice()!=null
    fun openDocumentCover(){
        if(!currentDocumentCoverAction()||dialog.isNotEmpty())return
        closePalette();restore=null;dismissIme();dialog="art"
    }
    fun requestDocumentCoverRemoval(){
        if(!currentDocumentCoverAction()||dialog.isNotEmpty())return
        closePalette();restore=null;dismissIme()
        documentCoverRemoval=PaperDocumentCoverRemovalOwner(d,stickerOwner)
        dialog="paper-remove-document-cover"
    }
    fun dismissPalette(){
        val captured=manualTarget;closePalette()
        val live=m.draft
        if(captured!=null&&live!=null&&live.body==captured.body&&fieldTarget(live,captured.field)!=null){
            restoreTarget(captured.field,captured.selection)
        }
    }
    fun departEditor(){
        // An old native Back callback must not clear another editor's live
        // cover/IME state before the outer exact-owner Close guard runs.
        if(m.draft?.draftId!=d.draftId)return
        m.clearPendingCustomCover()
        restore=null;closePalette();linkRequest=null;documentCoverRemoval=null;linkError=null;dialog=""
        dismissIme()
    }
    fun requestSave(asDraft:Boolean=false){
        if(m.draft?.draftId!=d.draftId||m.saveRequested)return
        // Transfer final native focus immediately, then let the actual model
        // own this Save request through any overlapping IO. No composition
        // frame, animation duration or recomposition is required to dispatch.
        departEditor()
        m.requestSave(asDraft)
    }
    DisposableEffect(d.draftId){onDispose{keyboard?.hide()}}
    fun rememberSelection(a:WriterSelection){
        if(palette&&manualTarget!=null)return
        if(selected?.id!=a.id || selected?.range!=a.range){slash=null}
        if(selected?.id!=a.id){
            m.draft?.let{live->fieldTarget(live,a.id)?.let{t->
                m.richSelectionMoved(t.raw(a.range.start).coerceIn(0,live.body.length),t.raw(a.range.end).coerceIn(0,live.body.length))
            }}
        }
        selected=a
    }
    fun fieldValue(id:String,old:TextFieldValue,v:TextFieldValue,origin:Int){
        if(palette&&manualTarget!=null){
            // Native Gboard typing in the document, not the search field,
            // invalidates the saved formatting target; selection-only changes
            // while the menu takes focus do not.
            if(v.text==old.text)return
            closePalette()
            selected=WriterSelection(id,v.selection,origin,v.composition!=null)
        }
        if(v.text==old.text){
            val target=m.draft?.let{fieldTarget(it,id)}
            val end=m.draft?.body?.length?:0
            m.richSelectionMoved((target?.raw(v.selection.start)?:origin+v.selection.start).coerceIn(0,end),(target?.raw(v.selection.end)?:origin+v.selection.end).coerceIn(0,end))
        }
        // Recompute slash completion only on deliberate field events. Dismissing it
        // leaves the slash literally in the document until the next edit.
        slash=if(v.text!=old.text||slash!=null)writingSlash(v.text,v.selection,v.composition!=null)else null
        slashField=if(slash!=null)id else null
        if(slash!=null){palette=false;query=""}
    }
    fun openPalette(){
        if(m.busy||m.saveRequested)return
        val live=m.draft?:return
        val target=selected?.let{fieldTarget(live,it.id)}?:fallbackTarget(live)
        val range=selected?.takeIf{it.id==target.id}?.range?:TextRange(target.text.length)
        manualTarget=LinkRequest(live.body,target.id,TextRange(range.start.coerceIn(0,target.text.length),range.end.coerceIn(0,target.text.length)),null)
        slash=null;slashField=null;query="";palette=true
    }
    fun undoOrRedo(redo:Boolean){
        if(m.saveRequested)return
        val before=m.draft?:return
        if((redo&&!m.canRedo)||(!redo&&!m.canUndo))return
        val selection=selected
        val oldTarget=selection?.let{fieldTarget(before,it.id)}
        val raw=oldTarget?.raw(selection!!.range.end)?:before.body.length
        val nativeRange=selection?.range
        closePalette()
        if(redo)m.redoDraft()else m.undoDraft()
        val after=m.draft?:return
        if(isStickerOnlyHistoryTransition(before,after)){
            // The writing field did not change. Keep its actual current focus
            // and caret; never request obsolete text focus for a sticker edit.
            restore=null
            return
        }
        val structural=structuralEdits.lastOrNull{entry->
            if(redo)before.body==entry.beforeBody&&before.checklist==entry.beforeChecklist&&after.body==entry.afterBody&&after.checklist==entry.afterChecklist
            else before.body==entry.afterBody&&before.checklist==entry.afterChecklist&&after.body==entry.beforeBody&&after.checklist==entry.beforeChecklist
        }
        if(structural!=null){
            val id=if(redo)structural.afterField else structural.beforeField
            val range=if(redo)structural.afterSelection else structural.beforeSelection
            val target=fieldTarget(after,id)
            if(target!=null){
                selected=null;restoreTarget(id,TextRange(range.start.coerceIn(0,target.text.length),range.end.coerceIn(0,target.text.length)),showIme=true)
                return
            }
        }
        if(after.checklist!=before.checklist){
            // Structural undo removes the native field itself. Restore a real
            // writing target in the new mode, not a dangling old task ID.
            val target=if(!after.checklist)fieldTarget(after,"editor-body")else
                introAnchors(after.body).firstOrNull{raw in it.start..it.end}?.let{fieldTarget(after,it.id)}
                    ?:taskAnchors(after.body).firstOrNull{raw in (it.offset+it.prefix)..(it.offset+it.prefix+it.task.text.length)}
                        ?.let{fieldTarget(after,taskId(it))}?:fallbackTarget(after)
            if(target!=null){selected=null;restoreTarget(target.id,TextRange(target.visible(raw)),showIme=true)}
        }else if(selection!=null&&nativeRange!=null){
            val target=fieldTarget(after,selection.id)
            if(target!=null){
                restoreTarget(target.id,TextRange(nativeRange.start.coerceIn(0,target.text.length),nativeRange.end.coerceIn(0,target.text.length)))
            }else{
                val next=fallbackTarget(after)
                selected=null;restoreTarget(next.id,TextRange(next.text.length),showIme=true)
            }
        }
        // Title-only editing retains its own native focus and clamped caret.
    }
    val menuOpen=palette||slash!=null
    val removeLinkAvailable=if(!menuOpen||d.runs.none{it.key=="link"})false else{
        val frozen=manualTarget?.takeIf{palette&&it.body==d.body}
        val target=frozen?.let{fieldTarget(d,it.field)}?:selected?.let{fieldTarget(d,it.id)}?:fallbackTarget(d)
        val range=frozen?.takeIf{it.field==target.id}?.selection?:selected?.takeIf{it.id==target.id}?.range?:TextRange(target.text.length)
        val token=slash?.takeIf{slashField==target.id}
        canRemoveWriterLink(d.runs,target.raw(range.start),target.raw(range.end),
            token?.let{target.raw(it.start)},token?.let{target.raw(it.end)})
    }
    val paragraphAvailable=remember(menuOpen,d.checklist,d.body){
        menuOpen&&d.checklist&&checklistRealRows(taskAnchors(d.body)).isNotEmpty()
    }
    val commands=remember(m.isRecordingVoice,d.checklist,removeLinkAvailable,paragraphAvailable,palette){buildList{
        addAll(editorPresetItems)
        add(WriterItem("link","Add or edit link","Text style","link"))
        if(removeLinkAvailable)add(WriterItem("remove-link","Remove link","Text style","link"))
        if(!d.checklist)add(WriterItem("insert-checklist","Checklist","Insert"))
        else if(paragraphAvailable)add(WriterItem("insert-paragraph","Paragraph after task","Insert"))
        // Manual + exposes actual note-level settings, not fake text formats.
        // A typed slash never mutates the document to preview them.
        if(palette){
            add(WriterItem("note-cover","Cover artwork","Personalize"))
            add(WriterItem("note-theme","Note theme & pen","Personalize"))
        }
        add(WriterItem("insert-template","Templates","Insert"))
        add(WriterItem("insert-attachment","Attach file","Insert"));add(WriterItem("insert-image","Image","Insert"))
        add(WriterItem("insert-sticker","Stickers","Insert"))
        add(WriterItem("insert-scan","Scan with camera","Insert"));add(WriterItem("insert-voice",if(m.isRecordingVoice)"Stop recording" else "Record voice","Insert"))
    }}
    fun finishLink(request:LinkRequest,url:String?):Boolean{
        var live=m.draft?:return false
        if(live.body!=request.body||m.busy)return false
        var target=fieldTarget(live,request.field)?:return false
        if(target.start>live.body.length){
            if(url==null)return true
            m.changeRichBody(live.body+(if(live.body.isEmpty())"" else "\n")+"- [ ] ",live.body.length,live.body.length)
            live=m.draft?:return false
            target=fieldTarget(live,request.field)?:return false
        }
        val a=target.raw(request.selection.min).coerceIn(0,live.body.length)
        val b=target.raw(request.selection.max).coerceIn(a,live.body.length)
        val token=request.slash
        val expected=token?.let{"/"+it.query}
        if(token!=null&&(token.start<0||token.end>target.text.length||token.end<token.start||
                    target.text.substring(token.start,token.end)!=expected))return false
        val sa=token?.let{target.raw(it.start)}
        val sb=token?.let{target.raw(it.end)}
        val result=m.applyRichLink(url,a,b,sa,sb,expected)?:return false
        val now=m.draft?.let{fieldTarget(it,request.field)}?:return false
        restoreTarget(now.id,TextRange(now.visible(result.first),now.visible(result.last)))
        return true
    }
    fun cancelLink(){
        val request=linkRequest
        linkRequest=null;linkError=null;dialog=""
        val live=m.draft
        if(request!=null&&live!=null&&live.body==request.body&&fieldTarget(live,request.field)!=null){
            restoreTarget(request.field,request.selection)
        }
    }
    fun rememberStructure(before:Draft,field:String,range:TextRange,after:Draft,newField:String,newRange:TextRange){
        if(structuralEdits.size>=30)structuralEdits.removeAt(0)
        structuralEdits+=StructuralWritingEdit(before.body,before.checklist,field,range,after.body,after.checklist,newField,newRange)
    }
    fun openCatalogCover(origin:String){
        if(dialog!=origin)return
        val request=m.beginPaperCatalogCover(d,stickerOwner)?:return
        coverActionEpoch++;coverCatalog=request to origin;dismissIme();dialog="paper-cover-catalog"
    }
    fun openStickerPicker(shown:Draft,field:String,range:TextRange,start:Int?=null,end:Int?=null,literal:String?=null){
        val request=m.beginPaperStickerInsert(shown,stickerOwner,start,end,literal)?:return
        stickerPicker=PaperStickerPickerUi(request,field,range)
        closePalette();dismissIme();dialog="paper-sticker-picker"
    }
    fun openStickerFromSpace(){
        val live=m.draft?:return
        if(live!==d)return
        val target=selected?.let{fieldTarget(live,it.id)}?:fallbackTarget(live)
        val range=selected?.takeIf{it.id==target.id}?.range?:TextRange(target.text.length)
        openStickerPicker(live,target.id,range)
    }
    fun choose(item:WriterItem){
        if(m.busy||m.saveRequested)return
        var draft=m.draft?:return
        if(item.id=="note-cover"||item.id=="note-theme"){
            closePalette();dismissIme();dialog=if(item.id=="note-cover")"art" else "theme";return
        }
        val frozen=manualTarget?.takeIf{palette}
        if(frozen!=null&&(frozen.body!=draft.body||fieldTarget(draft,frozen.field)==null)){closePalette();return}
        var current=frozen?.let{fieldTarget(draft,it.field)}?:selected?.let{fieldTarget(draft,it.id)}?:fallbackTarget(draft)
        if(item.id=="lead-word"&&draft.checklist&&current.start>draft.body.length){
            // Opening lead needs a real written word. Do not create a phantom
            // task marker just because the user opened the formatting palette.
            closePalette();m.reportOpeningLeadNeedsWord()
            restoreTarget(current.id,TextRange.Zero,showIme=true)
            return
        }
        if(item.id !in setOf("link","remove-link")&&item.group!="Insert"&&draft.checklist&&current.start>draft.body.length){
            // A contextual command on the uncommitted empty row must target
            // that row, not accidentally style the previous real task.
            m.changeRichBody(draft.body+(if(draft.body.isEmpty())"" else "\n")+"- [ ] ",draft.body.length,draft.body.length)
            draft=m.draft?:return
            current=fieldTarget(draft,current.id)?:return
        }
        val sel=frozen?.takeIf{it.field==current.id}?.selection?:selected?.takeIf{it.id==current.id}?.range ?: TextRange(current.text.length)
        val a=current.raw(sel.min).coerceIn(0,draft.body.length);val b=current.raw(sel.max).coerceIn(a,draft.body.length)
        val token=slash
        val expected=token?.let{"/"+it.query}
        if(token!=null&&(slashField!=current.id||token.start<0||token.end>current.text.length||
                    token.end<token.start||sel.end!=token.end||
                    current.text.substring(token.start,token.end)!=expected)){
            closePalette();return
        }
        val sa=token?.let{current.raw(it.start).coerceIn(0,draft.body.length)}
        val sb=token?.let{current.raw(it.end).coerceIn(0,draft.body.length)}
        if(item.id=="link"||item.id=="remove-link"){
            val request=LinkRequest(draft.body,current.id,sel,token)
            closePalette()
            if(item.id=="remove-link"){finishLink(request,null);return}
            // A cancelled or invalid prompt does not mutate the draft or its
            // visible slash token. Only explicit Apply commits the URL.
            linkRequest=request
            linkUrl=draft.runs.firstOrNull{it.key=="link"&&(a in it.start until it.end||(a==b&&a==it.end))}?.value.orEmpty()
            linkError=null;dialog="link";return
        }
        if(item.id=="insert-sticker"){
            // Opening or browsing artwork is not consent to consume a slash
            // or change the note. The exact literal + placement is one Undo
            // only after the real explicit Insert action succeeds.
            openStickerPicker(draft,current.id,sel,sa,sb,expected);return
        }
        if(item.id=="insert-template"){
            // Opening a template preview is not consent to replace writing.
            // A typed slash stays literal until a template is explicitly used.
            closePalette();dialog="templates";return
        }
        closePalette()
        if(item.group=="Insert"){
            when(item.id){
                "insert-checklist"->{
                    if(m.convertDraftToChecklist(sa,sb,expected)){
                        selected=null
                        val live=m.draft?:return
                        val row=taskAnchors(live.body).last()
                        val nextRange=TextRange(row.task.text.length)
                        rememberStructure(draft,current.id,sel,live,taskId(row),nextRange)
                        restoreTarget(taskId(row),nextRange,showIme=true)
                    }
                    return
                }
                "insert-paragraph"->{
                    val real=checklistRealRows(taskAnchors(draft.body))
                    val row=real.firstOrNull{taskId(it)==current.id}?:real.lastOrNull()?:return
                    val caret=m.insertChecklistParagraphAfter(row.line,sa,sb,expected)?:return
                    val live=m.draft?:return
                    val para=introAnchors(live.body).firstOrNull{caret in it.start..it.end}
                    if(para!=null){
                        val range=TextRange(para.visibleAt(caret))
                        rememberStructure(draft,current.id,sel,live,para.id,range)
                        restoreTarget(para.id,range,showIme=true)
                    }else if(caret==0&&live.body.isEmpty()){
                        introOpen=true
                        rememberStructure(draft,current.id,sel,live,"checklist-intro",TextRange.Zero)
                        restoreTarget("checklist-intro",TextRange.Zero,showIme=true)
                    }
                    return
                }
            }
            if(sa!=null&&sb!=null){
                val collapsed=m.consumeRichSlash(sa,sb,expected)?:return
                val live=m.draft?.let{fieldTarget(it,current.id)}
                if(live!=null)restoreTarget(live.id,TextRange(live.visible(collapsed.first)))
            }
            when(item.id){
                "insert-attachment"->onPickAttachment(false);"insert-image"->onPickAttachment(true)
                "insert-scan"->onScan();"insert-voice"->onVoice()
            }
        }else{
            val range=m.applyRichCommand(item.id,a,b,sa,sb,expected)
            if(range==null){
                if(item.id=="lead-word")restoreTarget(current.id,sel,showIme=true)
                return
            }
            val now=m.draft?.let{fieldTarget(it,current.id)}?:current
            restoreTarget(now.id,TextRange(now.visible(range.first),now.visible(range.last)))
        }
    }
    val hasPalette=palette||slash!=null
    var highlighted by remember(slash?.query){mutableIntStateOf(0)}
    BackHandler(enabled=hasPalette){dismissPalette()}
    BackHandler(enabled=m.saveRequested){ /* an already accepted Save is finishing */ }
    if(dialog=="paper-cover-catalog"){
        val ui=coverCatalog
        if(ui==null){LaunchedEffect(d.draftId){m.catalogCoverFor(d.draftId)?.let(m::cancelPaperCatalogCover);coverActionEpoch++;dialog="art"}}
        else{
            PaperAssetCatalogPicker("cover",paperPalette,onBack={
                if(coverCatalog===ui&&m.homeDeleteRouteOwner===ui.first.owner&&m.draft?.draftId==d.draftId){m.cancelPaperCatalogCover(ui.first);coverCatalog=null;coverActionEpoch++;dialog=ui.second}
            },ownerCurrent={m.catalogCoverFor(d.draftId)===ui.first&&coverCatalog===ui},onSelected={entry,asset->
                val candidate=(asset as? PaperAssetSelection.Cover)?.cover
                if(candidate==null||!m.stagePaperCatalogCover(ui.first,entry,candidate))"The draft changed or the cover is not valid. Your existing cover is unchanged."
                else{coverCatalog=null;coverActionEpoch++;dialog="art";null}
            })
            return
        }
    }
    if(dialog=="paper-sticker-picker"){
        val ui=stickerPicker
        if(ui==null){
            // A restored transient picker cannot replay a selected asset. The
            // exact note remains; abandon only this uncommitted picker.
            LaunchedEffect(d.draftId){m.paperStickerInsertFor(d.draftId)?.let(m::cancelPaperStickerInsert);dialog=""}
        }else{
            PaperAssetCatalogPicker("sticker",paperPalette,onBack={
                if(stickerPicker===ui&&m.homeDeleteRouteOwner===ui.request.owner&&m.draft?.draftId==d.draftId){
                    m.cancelPaperStickerInsert(ui.request);stickerPicker=null;dialog=""
                    m.draft?.let{live->fieldTarget(live,ui.field)?.let{t->restoreTarget(t.id,TextRange(ui.selection.start.coerceIn(0,t.text.length),ui.selection.end.coerceIn(0,t.text.length)),showIme=false,restoreFocus=false)}}
                }
            },ownerCurrent={m.paperStickerInsertFor(d.draftId)===ui.request&&stickerPicker===ui},onSelected={_,asset->
                val art=(asset as? PaperAssetSelection.Sticker)?.art
                if(art==null)"Choose a sticker."else when(val result=m.commitPaperStickerInsert(ui.request,art)){
                    is PaperStickerInsertResult.Failed->result.message
                    is PaperStickerInsertResult.Inserted->{
                        selectedSticker=result.placementId;stickerReveal++
                        stickerPicker=null;dialog=""
                        m.draft?.let{live->fieldTarget(live,ui.field)?.let{t->
                            val range=result.caret?.let{TextRange(t.visible(it))}?:TextRange(ui.selection.start.coerceIn(0,t.text.length),ui.selection.end.coerceIn(0,t.text.length))
                            restoreTarget(t.id,range,showIme=false,restoreFocus=false)
                        }}
                        null
                    }
                }
            })
            return
        }
    }
    // The reminder is a genuine mutually exclusive Activity page. Keep
    // model-owned draft/undo, actual writing scroll and the selected field
    // above the route; never construct another zero-size native Dialog.
    if(paper&&dialog=="paper-reminder"){
        PaperDraftReminderFullPage(paperPalette,m,d.draftId){
            dialog=""
            val live=m.draft
            selected?.let{old->if(live?.draftId==d.draftId)fieldTarget(live,old.id)?.let{target->
                // Returning from Reminder preserves the real saved selection but
                // does not focus a newly composed text field and unexpectedly reopen the IME.
                restoreTarget(target.id,TextRange(old.range.start.coerceIn(0,target.text.length),old.range.end.coerceIn(0,target.text.length)),showIme=false,restoreFocus=false)
            }}
        }
        return
    }

    BoxWithConstraints(Modifier.fillMaxSize().onPreviewKeyEvent{e->
        if(e.type!=KeyEventType.KeyDown)false
        else if(!hasPalette&&dialog.isEmpty()&&e.isCtrlPressed&&!m.busy){
            val id=when(e.key){Key.B->"bold";Key.I->"italic";Key.U->"underline";else->null}
            when{
                id!=null&&selected!=null->{commands.firstOrNull{it.id==id}?.let(::choose);true}
                e.key==Key.Slash->{openPalette();true}
                e.key==Key.Z&&!e.isShiftPressed&&m.canUndo->{undoOrRedo(false);true}
                ((e.key==Key.Z&&e.isShiftPressed)||e.key==Key.Y)&&m.canRedo->{undoOrRedo(true);true}
                else->false
            }
        }
        else if(!hasPalette)false
        else if(e.key==Key.Escape){dismissPalette();true}
        else if(slash==null)false
        else {
            val matches=writerPaletteSections(commands,slash!!.query).flatMap{it.items}
            when {
                e.key==Key.DirectionDown&&matches.isNotEmpty()->{highlighted=(highlighted+1).coerceAtMost(matches.lastIndex);true}
                e.key==Key.DirectionUp&&matches.isNotEmpty()->{highlighted=(highlighted-1).coerceAtLeast(0);true}
                (e.key==Key.Enter||e.key==Key.NumPadEnter)&&matches.isNotEmpty()->{choose(matches[highlighted.coerceIn(0,matches.lastIndex)]);true}
                else->false
            }
        }
    }.testTag(if(paperChecklist||!paper&&d.checklist)"checklist-editor"else "note-editor")){
        val theme=m.noteTheme(d.themeIndex)
        val appearance=remember(theme,dark,d.checklist,d.paperColor,d.penColor,paper){
            val existing=noteWritingColors(theme,dark,d.checklist,d.paperColor,d.penColor)
            if(paper&&!existing.customBackground)NoteWritingColors(paperPalette.background,paperPalette.text,paperPalette.secondary,
                paperPalette.action,paperPalette.divider,paperPalette.surface,if(d.penColor==null)paperPalette.text else existing.pen,
                existing.customized,false) else existing
        }
        val s=remember(maxWidth,dark,d.checklist,appearance){EditorStyle(maxWidth,dark,d.checklist,appearance)}
        val locale=Locale.getDefault();val timeZone=java.util.TimeZone.getDefault().id
        val dateLabel=remember(d.created,locale,timeZone){editorDate(d.created)}
        Box(Modifier.fillMaxSize().background(s.bg))
        if(paper)d.documentVisuals.paper?.let{PaperWritingSurface(it,Modifier.fillMaxSize())}
        val ime=WindowInsets.ime.getBottom(LocalDensity.current)>0
        if(!paper&&!d.checklist&&!s.appearance.customBackground){
            val density=LocalDensity.current
            val threshold=with(density){(maxHeight*.42f).toPx()}
            // Only crossing the actual artwork boundary changes the scene.
            // A growing document needn't invalidate this ornament on every line.
            val longWriting by remember(threshold){derivedStateOf{bodyLayoutHeight>threshold}}
            EditorScene(s,Modifier.fillMaxSize(),ime||longWriting)
        }
        // Distinct quiet paper for the checklist. The plain writing field never
        // acquires a separate card; all editor accents use the shared brand ink.
        BoxWithConstraints(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding()
            .padding(horizontal=if(paperPopulated)5.dp else if(paper)7.dp else s.d(34))){
            val room=maxHeight
            val compactPaperEditor=paper&&paperEditorCompactLayout(maxWidth,LocalDensity.current.fontScale)
            Column(Modifier.fillMaxSize()){
                EditorSection { // Navigation and personalization
                    if(paper){
                        val operation=m.lastMutation?.operation
                        val saving=m.saveRequested||(m.busy&&operation in setOf("create-note","save-note","save-draft"))
                        val leaving=m.busy&&operation in setOf("discard-draft","delete-note")
                        Spacer(Modifier.height(if(compactPaperEditor)7.dp else 13.dp))
                        PaperEditorHeader(paperPalette,saving,!saving&&!leaving,m.canUndo&&!m.saveRequested,m.canRedo&&!m.saveRequested,
                            onBack={departEditor();onCancel()},onUndo={undoOrRedo(false)},onRedo={undoOrRedo(true)},
                            onMore={closePalette();dismissIme();dialog="more"},onSave={requestSave()},title=if(paperChecklist)"Checklist"else if(d.original!=null)"Edit note"else"New note")
                        PaperEditorFolderRow(paperPalette,m.folders.firstOrNull{it.id==d.folderId}?.name?:"All notes",
                            d.artIndex!=null||d.paperCoverIndex!=null||d.customCover!=null,enabled=!m.busy&&!m.saveRequested,
                            onFolder={closePalette();dismissIme();dialog="folder"},onCover={closePalette();dismissIme();dialog="art"},
                            trailingOverride=if(paperChecklist) "Due date" to {dialog="checklist-date"} else if(paperPopulated) "Reminder" to {closePalette();restore=null;dismissIme();dialog="paper-reminder"} else null,
                            dueAt=d.checklistDueAt)
                    }else {
                    Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                        EditorCircle(s,ExpandedGlyph.Back,"Back","editor-back",!m.busy&&!m.saveRequested,action={departEditor();onCancel()})
                        if(!d.checklist)EditorArt(s,"leaf",Modifier.size(24.dp))else EditorIcon(s,ExpandedGlyph.Check,Modifier.size(21.dp),s.gold)
                        EditorText(s,if(d.checklist)"Checklist" else "Grapsee Notes",32,Modifier.weight(1f),bold=true)
                        val operation=m.lastMutation?.operation
                        val saving=m.saveRequested||(m.busy&&operation in setOf("create-note","save-note","save-draft"))
                        val leaving=m.busy&&operation in setOf("discard-draft","delete-note")
                        // An unrelated media/checkpoint operation may finish
                        // while the user taps Save. Accept that tap and serialize
                        // after IO, rather than leaving a dead-looking button.
                        EditorSave(s,!saving&&!leaving,saving,m.busy||m.saveRequested,m.isRecordingVoice,{requestSave()})
                        EditorCircle(s,ExpandedGlyph.Dots,"More","editor-more",!m.busy&&!m.saveRequested){closePalette();dismissIme();dialog="more"}
                    }
                    }
                    // The three requested actions are real, directly visible on
                    // ordinary Note AND Checklist entry; no menu, swipe or search.
                    // When a physical keyboard consumes almost all height, keep
                    // writing usable and let the normal dock return on dismissal.
                    if(!paper&&!hasPalette&&(!ime||room>=280.dp)){
                        EditorPersonalizationDock(s,hasCover=d.artIndex!=null||d.paperCoverIndex!=null||d.customCover!=null,hasTheme=d.themeIndex!=null||d.paperColor!=null||d.penColor!=null,compactIme=ime,enabled=!m.busy&&!m.saveRequested,recording=m.isRecordingVoice){target->
                            closePalette();dismissIme();dialog=target
                        }
                    }
                }
                EditorSection { // Save feedback
                    if(!m.emptySavePrompt)m.error?.let{message->
                        val blank=message==noteSaveEmptyMessage
                        Column(Modifier.fillMaxWidth().padding(bottom=8.dp).clip(RoundedCornerShape(14.dp)).background(s.panel)
                            .border(1.5.dp,s.gold,RoundedCornerShape(14.dp)).padding(horizontal=10.dp,vertical=8.dp)
                            .testTag("editor-save-status").semantics{liveRegion=LiveRegionMode.Assertive},verticalArrangement=Arrangement.spacedBy(6.dp)){
                            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(9.dp)){
                                EditorIcon(s,if(blank)ExpandedGlyph.Pencil else ExpandedGlyph.Callout,Modifier.size(24.dp),s.gold)
                                Column(Modifier.weight(1f)){
                                    Text(if(blank)"Nothing to save yet" else "Note needs attention",color=s.ink,fontWeight=FontWeight.Bold,fontSize=15.sp)
                                    Text(message,Modifier.testTag("editor-save-message"),color=s.ink,fontSize=14.sp,lineHeight=20.sp)
                                }
                                if(!m.readable)TextButton(onClick=m::reload,enabled=!m.busy){EditorMiniIcon(EditorMiniGlyph.Reload,s.gold,Modifier.size(17.dp));Spacer(Modifier.width(4.dp));Text("Reload",color=s.gold)}
                                else Box(Modifier.size(48.dp).testTag("editor-save-dismiss").clickable(enabled=!m.busy,role=Role.Button,onClick=m::dismissEditorError)
                                    .semantics{contentDescription="Dismiss note message"},contentAlignment=Alignment.Center){EditorMiniIcon(EditorMiniGlyph.Close,s.gold,Modifier.size(22.dp))}
                            }
                            if(blank){
                                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalAlignment=Alignment.CenterVertically){
                                    Button(onClick={restoreTarget("editor-title",TextRange(d.title.length),showIme=true)},enabled=!m.busy,
                                        modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("editor-save-write"),
                                        colors=ButtonDefaults.buttonColors(containerColor=s.gold,contentColor=readableNoteInk(s.gold)),shape=RoundedCornerShape(10.dp)){
                                        EditorIcon(s,ExpandedGlyph.Pencil,Modifier.size(17.dp),readableNoteInk(s.gold))
                                        Spacer(Modifier.width(5.dp));Text("Add a title",fontWeight=FontWeight.SemiBold)
                                    }
                                    TextButton(onClick={requestSave(asDraft=true)},enabled=!m.busy&&!m.saveRequested,
                                        modifier=Modifier.heightIn(min=48.dp).testTag("editor-save-keep-draft")){
                                        EditorIcon(s,ExpandedGlyph.Note,Modifier.size(17.dp),s.gold);Spacer(Modifier.width(5.dp));Text("Save Draft",color=s.gold)
                                    }
                                }
                                TextButton(onClick={closePalette();dismissIme();dialog="art"},enabled=!m.busy,
                                    modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("editor-save-add-cover")){
                                    EditorIcon(s,ExpandedGlyph.ImageIcon,Modifier.size(19.dp),s.gold)
                                    Spacer(Modifier.width(7.dp));Text("Choose your own cover",color=s.gold)
                                }
                            }
                        }
                    }
                }
                val pageGutter=if(paperPopulated)5.dp else 7.dp
                Column(Modifier.fillMaxWidth().weight(1f).then(if(paper)Modifier.paperDocumentBleed(pageGutter)else Modifier)
                    .testTag("editor-writing-viewport").verticalScroll(editorWritingScroll).padding(horizontal=if(paper)16.dp+pageGutter else s.d(18))){
                    EditorSection { // Cover preview
                        Spacer(Modifier.height(if(ime)7.dp else if(compactPaperEditor)6.dp else if(paper)11.dp else s.d(35)))
                        // Explicit chosen Paper cover: genuine full-width banner in
                        // every actual document mode, before title, with independent
                        // native Change/Remove controls. Untouched/hidden notes
                        // have no banner or reserved gap. It scrolls with the
                        // document instead of jumping out of the layout on IME focus.
                        val documentCover=d.paperDocumentCoverChoice()
                        if(paper&&documentCover!=null){
                            val imageTag=when(documentCover){
                                is PaperDocumentCoverChoice.Embedded->"editor-applied-cover-document"
                                is PaperDocumentCoverChoice.Custom->"editor-applied-cover-custom"
                                is PaperDocumentCoverChoice.Paper->"editor-applied-cover-paper-${documentCover.index}"
                                is PaperDocumentCoverChoice.Legacy->"editor-applied-cover-${documentCover.index}"
                            }
                            val coverEnabled=currentDocumentCoverAction()&&dialog.isEmpty()
                            PaperDocumentCoverBanner(documentCover,paperPalette,imageTag,"Selected note cover",
                                Modifier.paperDocumentBleed(16.dp+pageGutter).testTag("editor-applied-cover").clickable(enabled=coverEnabled,role=Role.Button,onClick=::openDocumentCover)
                                    .semantics{contentDescription="Change note cover"})
                            BoxWithConstraints(Modifier.fillMaxWidth()){
                                val actions:@Composable ()->Unit={
                                    PaperTextAction(paperPalette,"Change cover","editor-document-cover-change",coverEnabled,::openDocumentCover)
                                    PaperTextAction(paperPalette,"Remove cover","editor-document-cover-remove",coverEnabled,::requestDocumentCoverRemoval)
                                }
                                if(maxWidth<265.dp||LocalDensity.current.fontScale>1.3f)Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.End){actions()}
                                else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End){actions()}
                            }
                            Spacer(Modifier.height(8.dp))
                        }
                        // The prior Legacy theme retains its actual existing cover
                        // presentation and owner; do not redesign it here.
                        if(!paper&&!ime&&(d.customCover!=null||d.artIndex!=null||d.paperCoverIndex!=null)){
                            val coverShape=RoundedCornerShape(14.dp)
                            Column(Modifier.fillMaxWidth().clip(coverShape).background(s.panel)
                                .border(1.dp,s.edge,coverShape).testTag("editor-applied-cover")
                                .clickable(enabled=!m.busy&&!m.saveRequested,role=Role.Button){closePalette();dialog="art"}
                                .semantics{contentDescription="Change note cover"}.padding(5.dp)){
                                val imageModifier=Modifier.fillMaxWidth().height(s.d(204).coerceIn(76.dp,120.dp)).clip(RoundedCornerShape(10.dp))
                                val actualCustom=d.customCover
                                if(actualCustom!=null)CustomNoteCoverImage(actualCustom,dark,imageModifier,"Chosen custom note cover",actualTag="editor-applied-cover-custom")
                                else if(d.paperCoverIndex!=null){val resource=paperCoverResource(d.paperCoverIndex,dark);if(resource!=null)Image(painterResource(resource),"Chosen Paper cover",imageModifier.testTag("editor-applied-cover-paper-${d.paperCoverIndex}"),contentScale=ContentScale.Crop)}
                                else d.artIndex?.let{index->NoteCoverImage(index,dark,imageModifier,m.noteCatalog?.covers?.firstOrNull{it.index==index}?.title,actualTag="editor-applied-cover-"+index)}
                                Row(Modifier.fillMaxWidth().heightIn(min=40.dp).padding(horizontal=8.dp),verticalAlignment=Alignment.CenterVertically){
                                    EditorIcon(s,ExpandedGlyph.ImageIcon,Modifier.size(19.dp),s.gold);Spacer(Modifier.width(7.dp))
                                    Text("Change cover",color=s.ink,fontWeight=FontWeight.Medium,fontSize=13.sp,modifier=Modifier.weight(1f))
                                    EditorIcon(s,ExpandedGlyph.Arrow,Modifier.size(16.dp),s.gold)
                                }
                            }
                            Spacer(Modifier.height(8.dp))
                        }
                    }
                    EditorSection { // Title and metadata
                        val headingDef=d.templatePresentation?.let{shape->m.paperTemplateRecipes[shape.templateId]?.definition?.takeIf{it.definitionSHA==shape.definitionSHA}}
                        if(paper)PaperTemplatePageIcon(headingDef,paperPalette)
                        WriterField("editor-title",d.title,style=if(paper)paperTemplateHeadingStyle(headingDef,GrapseePaperTypography.style(if(paperChecklist)27f else if(paperPopulated)28f else 29f,true)).copy(color=s.pen,lineHeight=37.sp)
                            else TextStyle(fontFamily=FontFamily.Serif,fontWeight=FontWeight.Bold,fontSize=s.t(58),color=s.pen,lineHeight=s.t(72)),
                            hint=if(paper)"Title" else if(d.checklist)"Untitled Checklist" else "Untitled Note",ink=if(paper)paperPalette.muted else s.ink.copy(alpha=.8f),accent=s.gold,enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=if(compactPaperEditor)48.dp else 36.dp),
                            accessibility="Title",active={if(selected?.id!="editor-title"&&!palette){selected=null;closePalette()}},restore=restore,onEdit={old,next->if(m.changeTitle(next.text))null else old},
                            cursorHeightScale=if(paper).78f else 1f)
                        if(paperPopulated){
                            PaperText(dateLabel,paperPalette,12.3f,color=paperPalette.secondary)
                            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                                m.tags.filter{it.id in d.tags}.forEach{tag->Box(Modifier.heightIn(min=48.dp).clickable(enabled=!m.busy&&!m.saveRequested){dialog="tags"},contentAlignment=Alignment.Center){
                                    Box(Modifier.clip(RoundedCornerShape(9.dp)).background(paperPalette.tint).padding(horizontal=9.dp,vertical=5.dp)){PaperText("#${tag.name}",paperPalette,12.3f,color=paperPalette.action)}
                                }}
                                PaperIconButton("Plus","Add tags",paperPalette,Modifier.testTag("editor-tags-chip"),size=16.dp,enabled=!m.busy&&!m.saveRequested){dialog="tags"}
                            }
                        }
                        if(paperChecklist)PaperChecklistProgress(paperPalette,d.body)
                        if(!paper){
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){
                            EditorIcon(s,ExpandedGlyph.CalendarCheck,Modifier.size(15.dp),s.muted)
                            EditorText(s,dateLabel,26,color=s.muted)
                            Box(Modifier.size(1.dp,14.dp).background(s.edge))
                            Row(Modifier.heightIn(min=48.dp).testTag("editor-folder").clickable(enabled=!m.busy&&!m.saveRequested,role=Role.Button){closePalette();dismissIme();dialog="folder"},verticalAlignment=Alignment.CenterVertically){
                                EditorIcon(s,ExpandedGlyph.Folder,Modifier.size(15.dp),s.muted)
                                Spacer(Modifier.width(4.dp));EditorText(s,(m.folders.firstOrNull{it.id==d.folderId}?.name?:"Unfiled")+" ⌄",26,color=s.muted)
                            }
                            if(d.tags.isNotEmpty())Box(Modifier.testTag("editor-tags-chip").heightIn(min=48.dp).clickable(enabled=!m.busy&&!m.saveRequested,role=Role.Button){closePalette();dismissIme();dialog="tags"}.padding(4.dp)){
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
                        }
                    }
                    EditorSection { // Writing and checklist input
                        Spacer(Modifier.height(if(ime)8.dp else if(compactPaperEditor)10.dp else if(paperChecklist)15.dp
                            else if(paperPopulated)paperMixedFormattingSectionGap(LocalDensity.current,d.checklist&&directFormat&&!hasPalette)
                            else if(paper)22.dp else 14.dp))
                        if(paper&&d.templatePresentation?.layoutAttached==true){
                            PaperStructuredWriter(m,d,paperPalette,restore,hasPalette,::rememberSelection,::fieldValue)
                        }else if(!d.checklist){
                            WriterField("editor-body",d.body,runs=d.runs,style=if(paper)GrapseePaperTypography.style(if(paperPopulated)15.3f else 16f).copy(color=s.pen,lineHeight=24.sp)
                                else TextStyle(fontFamily=FontFamily.Serif,fontSize=s.t(36),color=s.pen,lineHeight=s.t(53)),
                                hint=if(paper)"Start writing…"else"Start writing your note…",ink=if(paper)paperPalette.muted else s.muted,accent=s.gold,enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=paperEditorBodyMinimum(room,compactPaperEditor)),
                                accessibility="Body",onEdit={old,next->
                                    val edit=nativeWriterEdit(old,next)
                                    val result=m.changeRichBody(next.text,edit?.start,edit?.end,next.selection.start,next.selection.end)
                                    when{
                                        result==null->old
                                        result.intercepted->TextFieldValue(result.text,TextRange(result.selectionStart,result.selectionEnd))
                                        else->null
                                    }
                                },active=::rememberSelection,
                                onTypedSelection={old,v->fieldValue("editor-body",old,v,0)},restore=restore,revealCaret=hasPalette,
                                onLayoutMeasured={layout->val h=layout.getLineBottom((layout.lineCount-1).coerceAtLeast(0)).roundToInt();if(bodyLayoutHeight!=h)bodyLayoutHeight=h},hintItalic=!paper)
                        }else ChecklistWriting(s,m,d,restore,showIntro=introOpen||(!paper&&!dark)||draftChecklistIntro(d.body).isNotBlank(),onActive=::rememberSelection,
                            onTyped=::fieldValue,revealCaret=hasPalette,onMove={selected=null;closePalette();dismissIme()},focusTarget={id,range->restoreTarget(id,range,showIme=true)},
                            onRevealIntro={introOpen=true},paper=paper,groupCompleted=paperChecklist,onStructural={before,field,range,after,nextField,nextRange->
                                if(before.body!=after.body||before.checklist!=after.checklist)rememberStructure(before,field,range,after,nextField,nextRange)
                                selected=null;closePalette();restoreTarget(nextField,nextRange,showIme=true)
                            })
                    }
                    EditorSection { // Attachments and recovery status
                        if(d.stickers.isNotEmpty()||m.paperStickerEditFor(d.draftId)!=null){
                            Spacer(Modifier.height(16.dp))
                            Box(Modifier.fillMaxWidth().padding(horizontal=if(paper)6.dp else 0.dp)){
                                PaperStickerEditorSection(m,d,paperPalette,stickerOwner,selectedSticker,stickerReveal,onSelect={id->selectedSticker=id;stickerReveal=0L},onAdd=::openStickerFromSpace)
                            }
                        }
                        if(paper){PaperEndVisuals(d.documentVisuals,d.templatePresentation,paperPalette);PaperVisualActions(m,d,paperPalette,stickerOwner)}
                        if(d.attachments.isNotEmpty()){
                            Spacer(Modifier.height(16.dp));EditorText(s,"Attachments",30,bold=true)
                            d.attachments.forEach{a->Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                                EditorIcon(s,ExpandedGlyph.Paperclip,Modifier.size(16.dp),s.gold)
                                EditorText(s,a.name,30,Modifier.weight(1f).clickable{onOpenAttachment(a)}.padding(8.dp))
                                ActionChip(s,"Remove "+a.name,"editor-remove-attachment-"+a.id,!m.busy,{m.removeDraftAttachment(a.id)}){Text("×",color=s.muted,fontSize=22.sp)}
                            }}
                        }

                        if(m.activeEditorRecoveryStatus in listOf(ActiveEditorRecoveryStatus.EarlierCopyKept,ActiveEditorRecoveryStatus.Changed,ActiveEditorRecoveryStatus.Failed,ActiveEditorRecoveryStatus.MediaKept)){
                            val message=when(m.activeEditorRecoveryStatus){
                                ActiveEditorRecoveryStatus.EarlierCopyKept->"Earlier recovery copy kept. This editor is not protected yet."
                                ActiveEditorRecoveryStatus.MediaKept->"The media recovery copy is kept. Later edits may need protection."
                                ActiveEditorRecoveryStatus.Changed->"Another recovery copy changed. This editor is not protected yet."
                                else->"Recovery copy could not be updated. Your writing is kept here."
                            }
                            EditorText(s,message,24,Modifier.testTag("editor-active-recovery-warning"),color=s.muted)
                        }
                        if(m.conflict)EditorText(s,"The original changed. Save creates a separate note and keeps both versions.",27,color=s.muted)
                        Spacer(Modifier.height(if(d.checklist||ime)22.dp else if(paper)8.dp else s.d(170)))
                    }
                }
                EditorSection { // Formatting and action bars
                    if(paper&&!paperPopulated&&!paperChecklist&&!hasPalette&&!ime){
                        PaperEditorMeta(paperPalette,if(d.tags.isEmpty())"Add tags"else m.tags.filter{it.id in d.tags}.joinToString(", "){it.name},
                            enabled=!m.busy&&!m.saveRequested,onTags={closePalette();dismissIme();dialog="tags"},
                            onReminder={closePalette();restore=null;dismissIme();dialog="paper-reminder"},
                            hasReminder=m.paperReminders.items.any{it.draftId==d.draftId&&it.status==PaperReminderStatus.STAGED})
                        Spacer(Modifier.height(paperEditorMetaFooterGap(room,compactPaperEditor)))
                    }
                    if(hasPalette){
                        val available=minOf(330.dp,maxOf(minOf(146.dp,room*.58f),room*(if(ime).49f else .43f)))
                        WriterPalette(s,commands,slash?.query,query,{query=it},::dismissPalette,::choose,highlighted,
                            Modifier.heightIn(max=available).padding(bottom=4.dp))
                    }
                    if(paper){
                        if(paperChecklist)PaperChecklistToolbar(paperPalette,!m.busy&&!m.saveRequested,
                            onIndent={commands.firstOrNull{it.id=="indent-1"}?.let(::choose)},onSort={dialog="checklist-sort"},onDue={dialog="checklist-date"},onAttach={onPickAttachment(false)},onTags={dialog="tags"})
                        else{
                            if(paperPopulated&&directFormat&&!hasPalette)PaperLiveFormattingStrip(paperPalette,!m.busy&&!m.saveRequested,{id->commands.firstOrNull{it.id==id}?.let(::choose)}){
                                openPalette()
                            }
                            PaperEditorToolbar(paperPalette,!m.busy&&!m.saveRequested,m.isRecordingVoice,
                                onFormat={if(paperPopulated){directFormat=!directFormat;if(!directFormat)openPalette()}else openPalette()},onChecklist={if(d.checklist){val row=taskAnchors(d.body).lastOrNull();if(row!=null)restoreTarget(taskId(row),TextRange(row.task.text.length),showIme=true)}else commands.firstOrNull{it.id=="insert-checklist"}?.let(::choose)},
                                onAttach={onPickAttachment(false)},onImage={onPickAttachment(true)},onScan=onScan,onVoice=onVoice)
                        }
                    }else {
                    Row(Modifier.fillMaxWidth().padding(bottom=3.dp),verticalAlignment=Alignment.CenterVertically){
                        Box(Modifier.size(48.dp).testTag("editor-insert").clickable(enabled=!m.busy&&!m.saveRequested){openPalette()}
                            .semantics{contentDescription="Insert or format"},contentAlignment=Alignment.Center){
                            Box(Modifier.size(44.dp).editorChrome(s,EditorFinish.Circle),contentAlignment=Alignment.Center){EditorIcon(s,ExpandedGlyph.Add,Modifier.size(20.dp))}
                        }
                        if(!hasPalette&&!m.isRecordingVoice&&selected?.range?.collapsed==false) {
                            val actual=selected
                            val target=actual?.let{fieldTarget(d,it.id)}
                            val coverages=remember(d.runs,d.body,actual){
                                if(actual==null||target==null)emptyMap()else{
                                    val local=target.intro
                                    val marks=if(local!=null)local.markRuns(d.runs)else d.runs
                                    val a=if(local!=null)actual.range.min else target.raw(actual.range.min)
                                    val b=if(local!=null)actual.range.max else target.raw(actual.range.max)
                                    listOf("bold","italic","underline").associateWith{writerMarkCoverage(marks,a,b,it)}
                                }
                            }
                            listOf("bold" to "B","italic" to "I","underline" to "U").forEach{(id,mark)->
                                ActionChip(s,id.replaceFirstChar{it.uppercase()},"editor-format-"+id,!m.busy&&!m.saveRequested,{commands.firstOrNull{it.id==id}?.let(::choose)},coverages[id]?:WriterMarkCoverage.None) {
                                    Text(mark,fontFamily=FontFamily.Serif,color=s.ink,fontSize=18.sp,fontWeight=if(id=="bold")FontWeight.Bold else FontWeight.Normal,
                                        fontStyle=if(id=="italic")FontStyle.Italic else FontStyle.Normal,textDecoration=if(id=="underline")TextDecoration.Underline else TextDecoration.None)
                                }
                            }
                        }
                        if(!hasPalette&&!m.isRecordingVoice&&selected?.range?.collapsed==true){
                            val choices=m.pendingRichStyles.filterValues{it.isNotEmpty()}.entries.take(2)
                            if(choices.isNotEmpty())Text(choices.joinToString(" · "){(k,v)->if(v=="true")k.replaceFirstChar{it.uppercase()} else v},
                                Modifier.widthIn(max=105.dp).clickable{openPalette()}.padding(horizontal=6.dp),color=s.gold,fontSize=12.sp,maxLines=1,overflow=TextOverflow.Ellipsis)
                        }
                        Spacer(Modifier.weight(1f))
                        if(m.isRecordingVoice)TextButton(onClick=onVoice,modifier=Modifier.testTag("editor-stop-recording")){EditorMiniIcon(EditorMiniGlyph.Stop,s.gold,Modifier.size(18.dp));Spacer(Modifier.width(5.dp));Text("Stop recording",color=s.gold)}
                        if(m.canUndo||m.canRedo){
                            ActionChip(s,"Undo","editor-undo",m.canUndo&&!m.saveRequested,{undoOrRedo(false)}){EditorMiniIcon(EditorMiniGlyph.Undo,s.ink,Modifier.size(23.dp))}
                            ActionChip(s,"Redo","editor-redo",m.canRedo&&!m.saveRequested,{undoOrRedo(true)}){EditorMiniIcon(EditorMiniGlyph.Redo,s.ink,Modifier.size(23.dp))}
                        }
                    }
                    }
                }
            }
        }
        if(m.emptySavePrompt){
            EditorDialog(s,"Nothing to save yet",m::dismissEmptySavePrompt,dismissLabel="Cancel",tag="editor-empty-save-dialog"){
                Text(noteSaveEmptyMessage,Modifier.fillMaxWidth().testTag("editor-save-message"),color=s.ink,fontSize=15.sp,lineHeight=21.sp)
                Spacer(Modifier.height(5.dp))
                EditorDialogAction(s,"Save Draft","editor-save-keep-draft",!m.busy&&!m.saveRequested){
                    m.dismissEmptySavePrompt();requestSave(asDraft=true)
                }
                EditorDialogAction(s,"Add a title","editor-save-write",!m.busy){
                    m.dismissEmptySavePrompt();restoreTarget("editor-title",TextRange(d.title.length),showIme=true)
                }
                EditorDialogAction(s,if(d.checklist)"Add a task" else "Start writing","editor-save-body",!m.busy){
                    m.dismissEmptySavePrompt()
                    val live=m.draft?:return@EditorDialogAction
                    val target=fallbackTarget(live)
                    restoreTarget(target.id,TextRange(target.text.length),showIme=true)
                }
                EditorDialogAction(s,"Choose your own cover","editor-save-add-cover",!m.busy){
                    m.dismissEmptySavePrompt();closePalette();dismissIme();dialog="art"
                }
                EditorDialogAction(s,"Attach file","editor-save-attach",!m.busy){
                    m.dismissEmptySavePrompt();closePalette();dismissIme();onPickAttachment(false)
                }
                EditorDialogAction(s,"Keep editing","editor-save-dismiss"){m.dismissEmptySavePrompt()}
            }
        }
        when(dialog){
            "paper-remove-document-cover"->if(paper){
                val request=documentCoverRemoval
                fun removalCurrent()=request!=null&&documentCoverRemoval===request&&dialog=="paper-remove-document-cover"&&
                    m.draft===request.draft&&m.homeDeleteRouteOwner===request.routeOwner&&
                    !m.busy&&!m.saveRequested&&!m.customCoverImportBusy&&request.draft.paperDocumentCoverChoice()!=null
                fun closeRemoval(){if(documentCoverRemoval===request&&dialog=="paper-remove-document-cover"){documentCoverRemoval=null;dialog=""}}
                PaperPopupTheme(paperPalette){AlertDialog(onDismissRequest=::closeRemoval,containerColor=paperPalette.surface,
                    title={PaperText("Remove cover?",paperPalette,19f,true)},
                    text={PaperText(if(removalCurrent())"Only the selected cover will be removed. Your writing and attachments are kept. You can undo this change."
                        else "This cover or draft changed. Close and choose the current cover again.",paperPalette,14f,color=paperPalette.secondary,maxLines=8)},
                    confirmButton={PaperTextAction(paperPalette,"Remove","editor-document-cover-remove-confirm",removalCurrent()){
                        if(removalCurrent()&&m.changeHiddenCover())closeRemoval()
                    }},dismissButton={PaperTextAction(paperPalette,"Cancel","editor-document-cover-remove-cancel",true,::closeRemoval)})}
            }
            "checklist-date"->if(paperChecklist)PaperChecklistDateDialog(paperPalette,d.checklistDueAt,{dialog=""}){due->if(m.setPaperChecklistDue(due))dialog=""}
            "checklist-sort"->if(paperChecklist)PaperChecklistSortDialog(paperPalette,{dialog=""}){sort->m.sortPaperChecklist(sort);dialog=""}
            "link"->EditorDialog(s,"Link address",::cancelLink,dismissLabel="Cancel"){
                val request=linkRequest
                if(request==null)EditorText(s,"Select the text again to add a link.",28)
                else {
                    fun applyAddress(){
                        if(!validRichLink(linkUrl.trim())||m.busy){
                            linkError="Enter a valid HTTP or HTTPS URL without credentials.";return
                        }
                        if(finishLink(request,linkUrl.trim())){linkRequest=null;linkError=null;dialog=""}
                        else linkError="The writing changed. Close this prompt and select the text again."
                    }
                    EditorText(s,if(request.selection.collapsed)"Insert a linked web address." else "Link your selected text without replacing it.",28,color=s.muted)
                    BasicTextField(linkUrl,{linkUrl=it;linkError=null},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).padding(vertical=10.dp)
                        .border(1.dp,s.edge,RoundedCornerShape(12.dp)).padding(12.dp).testTag("editor-link-url").semantics{contentDescription="Web address"},
                        singleLine=true,textStyle=TextStyle(color=s.ink,fontSize=16.sp),cursorBrush=SolidColor(s.gold),
                        keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Uri,imeAction=ImeAction.Done),keyboardActions=KeyboardActions(onDone={applyAddress()}),
                        decorationBox={inner->Box{if(linkUrl.isBlank())Text("https://example.com",color=s.muted);inner()}})
                    val valid=validRichLink(linkUrl.trim())
                    linkError?.let{EditorText(s,it,26,color=s.muted)}
                    if(linkUrl.isNotBlank()&&!valid)EditorText(s,"Enter a valid HTTP or HTTPS URL without credentials.",26,color=s.muted)
                    EditorDialogAction(s,"Apply link","editor-link-apply",valid&&!m.busy,action=::applyAddress)
                    EditorDialogAction(s,"Cancel","editor-link-cancel",action=::cancelLink)
                }
            }
            "folder"->EditorDialog(s,"Choose folder",{dialog=""}){
                EditorDialogAction(s,"Unfiled","editor-folder-unfiled",!m.busy,active=d.folderId==null){if(m.changeFolder(null))dialog=""}
                m.folders.forEach{f->EditorDialogAction(s,f.name,"editor-folder-"+f.id,!m.busy,active=d.folderId==f.id){if(m.changeFolder(f.id))dialog=""}}
            }
            "tags"->EditorDialog(s,"Tags",{dialog=""}){
                m.tags.forEach{tag->
                    val checked=tag.id in d.tags
                    Row(Modifier.fillMaxWidth().heightIn(min=52.dp).clip(RoundedCornerShape(12.dp))
                        .background(if(checked)s.gold.copy(alpha=.13f)else Color.Transparent).testTag("editor-tag-"+tag.id)
                        .toggleable(checked,enabled=!m.busy,role=Role.Checkbox,onValueChange={m.toggleDraftTag(tag.id)})
                        .padding(horizontal=7.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                        EditorIcon(s,if(checked)ExpandedGlyph.TagFilled else ExpandedGlyph.Tag,Modifier.size(23.dp),s.gold)
                        Text(tag.name,Modifier.weight(1f),color=s.ink,fontSize=16.sp)
                        Box(Modifier.size(23.dp).clip(RoundedCornerShape(6.dp)).background(if(checked)s.gold else Color.Transparent)
                            .border(1.dp,s.gold,RoundedCornerShape(6.dp)),contentAlignment=Alignment.Center){
                            if(checked)EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(16.dp),readableNoteInk(s.gold))
                        }
                    }
                }
                if(m.tags.isEmpty())EditorText(s,"Create tags in Tags & Smart Collections.",28)
            }
            "more"->EditorDialog(s,"Note options",{dialog=""}){
                EditorText(s,"Personalize",30,bold=true,color=s.gold)
                EditorDialogAction(s,"Cover artwork","editor-art"){dialog="art"}
                if(paper)PaperSurfaceChooser(m,d,stickerOwner,paperPalette)
                EditorDialogAction(s,"Browse notebook covers","editor-catalog-cover",!m.busy&&!m.saveRequested){openCatalogCover("more")}
                EditorDialogAction(s,"Note theme and pen","editor-theme"){dialog="theme"}
                EditorDialogAction(s,"Templates","editor-templates"){dialog="templates"}
                Spacer(Modifier.height(4.dp));HorizontalDivider(color=s.edge.copy(alpha=.6f))
                EditorText(s,"Save & organize",30,bold=true,color=s.gold)
                EditorDialogAction(s,"Save Draft","editor-save-draft",!m.busy&&!m.saveRequested){requestSave(asDraft=true)}
                EditorDialogAction(s,"Recovery status","editor-recovery-status",!m.busy&&!m.saveRequested){dialog="recovery-status"}
                EditorDialogAction(s,if(d.favorite)"Remove from Favorites" else "Add to Favorites","editor-favorite",!m.busy,active=d.favorite,glyph=if(d.favorite)ExpandedGlyph.StarFilled else ExpandedGlyph.Star){if(m.toggleDraftFavorite())dialog=""}
                EditorDialogAction(s,if(d.pinned)"Unpin" else "Pin","editor-pin",!m.busy,active=d.pinned,glyph=if(d.pinned)ExpandedGlyph.PinFilled else ExpandedGlyph.Pin){if(m.toggleDraftPinned())dialog=""}
                EditorDialogAction(s,"Tags","editor-tags"){dialog="tags"}
                EditorDialogAction(s,"Folder","editor-folder-choice"){dialog="folder"}
                if(d.checklist&&draftChecklistIntro(d.body).isBlank())EditorDialogAction(s,"Add introduction","checklist-edit-intro"){introOpen=true;dialog="";restoreTarget("checklist-intro",TextRange.Zero,showIme=true)}
                if(d.original!=null)EditorDialogAction(s,"Delete note","editor-delete"){dialog="";onDelete()}
                EditorDialogAction(s,"Cancel editing","editor-cancel"){departEditor();onCancel()}
            }
            "recovery-status"->EditorDialog(s,"Interrupted editor recovery",{dialog="more"}){
                val state=m.activeEditorRecoveryStatus
                val message=when(state){
                    ActiveEditorRecoveryStatus.Idle->"No ordinary edit needs protection yet."
                    ActiveEditorRecoveryStatus.Waiting->"Updating the recovery copy…"
                    is ActiveEditorRecoveryStatus.Durable->"Current draft recovery copy saved."
                    ActiveEditorRecoveryStatus.EarlierCopyKept->"Earlier recovery copy kept. This draft is not protected yet."
                    ActiveEditorRecoveryStatus.MediaKept->"The actual media recovery copy is kept. Later edits may need protection."
                    ActiveEditorRecoveryStatus.Changed->"Another recovery copy changed. Your writing is kept here, but this editor is not protected yet."
                    ActiveEditorRecoveryStatus.Failed->"Recovery could not be updated. Your current writing is still here."
                }
                EditorText(s,message,28,Modifier.testTag("editor-active-recovery-status"))
                m.activeRecoveryLastDurable?.let{record->EditorText(s,"Last protected "+java.text.DateFormat.getDateTimeInstance().format(java.util.Date(record.draft.modified)),24,
                    Modifier.testTag("editor-active-recovery-last-protected"),color=s.muted)}
                EditorText(s,"A recovery copy is not a saved note or an explicit saved draft.",24,color=s.muted)
                EditorDialogAction(s,"Refresh recovery copy","editor-active-recovery-refresh",!m.busy&&!m.saveRequested){m.checkpointActiveRecoveryNow()}
            }
            "art"->{
                val actualKey=coverPageKey;val actualEpoch=coverActionEpoch
                val actualChooser=remember(actualKey,actualEpoch,stickerOwner,d.draftId){PaperCoverChooserOwner(stickerOwner,d.draftId)}
                DisposableEffect(actualChooser){m.registerPaperCoverChooser(actualChooser);onDispose{m.unregisterPaperCoverChooser(actualChooser)}}
                val actualRevision=m.customCoverCandidateRevision;val actualCandidate=m.chooserCustomCover
                fun coverOwnerCurrent()=dialog=="art"&&coverPageKey==actualKey&&coverActionEpoch==actualEpoch&&m.currentPaperCoverChooser(actualChooser,d,actualRevision,actualCandidate)
                fun coverActionCurrent()=coverOwnerCurrent()&&!m.busy&&!m.saveRequested
                fun closeCoverPage(){m.unregisterPaperCoverChooser(actualChooser);coverPageState.removeState(actualKey);coverPageKey++;coverActionEpoch++;dialog=""}
                val catalog=m.noteCatalog
                val cancelCover:()->Unit={if(coverOwnerCurrent()){m.clearPendingCustomCover();closeCoverPage()}}
                val pickCover:()->Unit={if(coverActionCurrent())onPickCover()}
                coverPageState.SaveableStateProvider(actualKey){
                if(catalog==null)NoteChoiceLoading("Cover illustration",appearance,m.noteCatalogError,cancelCover)
                else if(paper||d.paperCoverIndex!=null)PaperNoteCoverPage(m,d,catalog,paperPalette,cancelCover,pickCover,{if(coverActionCurrent())openCatalogCover("art")},::coverActionCurrent,{art->val ok=coverActionCurrent()&&m.changeDocumentVisuals(d,stickerOwner){it.copy(cover=art)};if(ok)closeCoverPage();ok}){index,legacy,custom,hidden->
                    val accepted=if(!coverActionCurrent())false else if(hidden)m.changeHiddenCover()else if(index!=null)m.changePaperCover(index)else m.changeCover(legacy,custom);if(accepted)closeCoverPage();accepted
                }
                else NoteCoverChooser(catalog,d,dark,appearance,onCancel=cancelCover,
                    currentCustom=d.customCover,importedCandidate=m.chooserCustomCover,candidateRevision=m.customCoverCandidateRevision,
                    importBusy=m.customCoverImportBusy||m.busy,importError=m.customCoverImportError,
                    onPickCustom=pickCover,onApply={index,custom->
                        val accepted=coverActionCurrent()&&m.changeCover(index,custom)
                        if(accepted)closeCoverPage()
                        accepted
                    },onHide={val accepted=coverActionCurrent()&&m.changeHiddenCover();if(accepted)closeCoverPage();accepted},customPreview={cover,modifier->
                        CustomNoteCoverImage(cover,dark,modifier,"Custom cover preview",actualTag="editor-custom-cover-image-loaded")
                    })
                }
            }
            "theme"->{
                val catalog=m.noteCatalog
                if(catalog==null)NoteChoiceLoading("Personalize note",appearance,m.noteCatalogError){dialog=""}
                else NoteThemeChooser(catalog,d,dark,appearance,{dialog=""}){theme,paper,pen->
                    val accepted=m.changeNoteAppearance(theme,paper,pen)
                    if(accepted)dialog=""
                    accepted
                }
            }
            "templates"->{
                val catalog=m.noteCatalog
                if(catalog==null)NoteChoiceLoading("Choose a template",appearance,m.noteCatalogError){dialog=""}
                else {val useTemplate:(NoteTemplate,Boolean,PaperPreparedTemplate?)->Boolean={template,confirmed,prepared->
                    val before=m.draft
                    if(before==null||m.busy)false else {
                        val oldTarget=selected?.let{fieldTarget(before,it.id)}?:fallbackTarget(before)
                        val oldRange=selected?.takeIf{it.id==oldTarget.id}?.range?:TextRange(oldTarget.text.length)
                        val accepted=m.applyTemplate(template,confirmed,prepared)
                        if(accepted){
                            val live=m.draft
                            dialog="";selected=null;closePalette()
                            if(live!=null){
                                // Put the cursor at a real first fill-in field
                                // rather than making a template a static preview.
                                val raw=live.body.indexOf(": ").let{if(it<0)0 else it+2}
                                val target=if(live.templatePresentation?.layoutAttached==true)fallbackTarget(live)else if(!live.checklist)fieldTarget(live,"editor-body")else
                                    introAnchors(live.body).firstOrNull{raw in it.start..it.end}?.let{fieldTarget(live,it.id)}
                                        ?:taskAnchors(live.body).firstOrNull{!it.virtual}?.let{fieldTarget(live,taskId(it))}?:fallbackTarget(live)
                                if(target!=null){
                                    val range=TextRange(target.visible(raw))
                                    if(before.body!=live.body||before.checklist!=live.checklist)rememberStructure(before,oldTarget.id,oldRange,live,target.id,range)
                                    restoreTarget(target.id,range,showIme=true)
                                }
                            }
                        }
                        accepted
                    }
                }
                if(paper)PaperTemplateLibrary(m,catalog,paperPalette,{dialog=""},draft=d,onUse=useTemplate)
                else NoteTemplateChooser(catalog,d,appearance,{dialog=""},onUse={template,confirmed->useTemplate(template,confirmed,null)})
                }
            }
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
        if(r.end<=start||r.start>=end)null else {
            val a=visibleAt(r.start);val b=visibleAt(r.end)
            if(b>a)r.copy(start=a,end=b)else null
        }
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
/** A row number alone is not an identity after multiline edits or reorder.
 * These real actions are valid only against the exact visible source body. */
internal data class ChecklistActionTarget(val body:String,val line:Int,val owner:String?=null,val rowMap:PaperChecklistRows?=null){
    fun stillOwns(d:Draft):Boolean=stillMatches(d.body)&&(owner==null||owner==d.draftId&&rowMap==d.checklistRows)
    fun stillMatches(current:String):Boolean=current==body&&checklistRealRows(taskAnchors(current)).any{it.line==line}
}
private enum class TaskReturnResult{ NotReturn,Rejected,Applied }
@Composable private fun ChecklistWriting(
    s:EditorStyle,m:NotesModel,d:Draft,restore:RestoreWriterSelection?,showIntro:Boolean,
    onActive:(WriterSelection)->Unit,onTyped:(String,TextFieldValue,TextFieldValue,Int)->Unit,revealCaret:Boolean,
    onMove:()->Unit,focusTarget:(String,TextRange)->Unit,onRevealIntro:()->Unit,
    onStructural:(Draft,String,TextRange,Draft,String,TextRange)->Unit,
    paper:Boolean=false,groupCompleted:Boolean=paper,
){
    val rows=remember(d.body){taskAnchors(d.body)};val real=remember(rows){checklistRealRows(rows)}
    val intros=remember(d.body){introAnchors(d.body)}
    val centers=remember(d.draftId){mutableStateMapOf<Int,Float>()}
    var menu by remember(d.draftId){mutableStateOf<ChecklistActionTarget?>(null)}
    fun runTaskAction(target:ChecklistActionTarget,action:(Int)->Unit){
        val before=m.draft
        if(m.busy||m.saveRequested||before==null||!target.stillOwns(before)){
            m.reportChecklistActionChanged();menu=null;return
        }
        onMove()
        // Clearing the actual IME focus can finish a marked text edit.
        // Recheck the authoritative source immediately before mutation.
        val after=m.draft
        if(after!=null&&target.stillOwns(after)&&!m.busy&&!m.saveRequested){
            action(target.line);m.clearChecklistActionChanged()
        }else m.reportChecklistActionChanged()
        menu=null
    }
    // Project rich attributes by actual line once; each small native task
    // receives its own stable local spans, not the whole document on every key.
    val projected=remember(d.body,d.runs){projectReadOnlyRichLines(d.body,d.runs).associateBy{it.index}}
    fun enterTask(live:Draft,actual:TaskAnchor,prior:TextFieldValue,proposed:TextFieldValue):TaskReturnResult{
        if(prior.composition!=null||proposed.composition!=null||!proposed.selection.collapsed)return TaskReturnResult.NotReturn
        val edit=nativeWriterEdit(prior,proposed)?:return TaskReturnResult.NotReturn
        if(proposed.text!=prior.text.replaceRange(edit.start,edit.end,"\n")||proposed.selection.end!=edit.start+1)return TaskReturnResult.NotReturn
        if(actual.task.text!=prior.text)return TaskReturnResult.Rejected
        val origin=if(actual.virtual)live.body.length else actual.offset+actual.prefix
        val caret=m.enterChecklistTask(if(actual.virtual)-1 else actual.line,
            if(actual.virtual)origin else origin+edit.start,if(actual.virtual)origin else origin+edit.end,actual.task.text)?:return TaskReturnResult.Rejected
        val after=m.draft?:return TaskReturnResult.Rejected
        val task=taskAnchors(after.body).firstOrNull{!it.virtual&&caret in (it.offset+it.prefix)..(it.offset+it.prefix+it.task.text.length)}
        if(task!=null){
            val target=taskId(task);val next=TextRange((caret-task.offset-task.prefix).coerceIn(0,task.task.text.length))
            onStructural(live,taskId(actual),prior.selection,after,target,next);return TaskReturnResult.Applied
        }
        val prose=introAnchors(after.body).firstOrNull{caret in it.start..it.end}
        if(prose!=null){
            if(prose.line==0)onRevealIntro()
            onStructural(live,taskId(actual),prior.selection,after,prose.id,TextRange(prose.visibleAt(caret)));return TaskReturnResult.Applied
        }
        if(after.body.isEmpty()&&caret==0){
            onRevealIntro();onStructural(live,taskId(actual),prior.selection,after,"checklist-intro",TextRange.Zero);return TaskReturnResult.Applied
        }
        // Never lock the old field when a valid edit changed the actual task
        // structure in an unusual imported document: use a real visible target.
        val target=fallbackTarget(after)
        onStructural(live,taskId(actual),prior.selection,after,target.id,TextRange(target.text.length))
        return TaskReturnResult.Applied
    }
    val originalSequence=remember(rows,intros,showIntro){checklistWriterEntries(rows,intros,showIntro)}
    var completedOpen by rememberSaveable(d.draftId){mutableStateOf(true)}
    var clearCompleted by rememberSaveable(d.draftId){mutableStateOf(false)}
    val done=real.filter{it.task.checked}.map{it.line}.toSet()
    val sequence=if(groupCompleted)originalSequence.filter{it.intro||it.line !in done}+if(completedOpen)originalSequence.filter{!it.intro&&it.line in done}else emptyList()else originalSequence
    val paperPalette=GrapseePaperPalette(s.dark)
    val firstCompleted=sequence.firstOrNull{!it.intro&&it.line in done}
    @Composable fun intro(anchor:IntroAnchor?){
        val id=anchor?.id?:"checklist-intro";val start=anchor?.start?:0
        val value=anchor?.text?:""
        Row(Modifier.fillMaxWidth().padding(vertical=if(paper)2.dp else 5.dp),verticalAlignment=Alignment.Top){
            if(!paper){Box(Modifier.width(2.dp).height(23.dp).background(s.gold.copy(alpha=.75f)));Spacer(Modifier.width(8.dp))}
            WriterField(id,value,0,remember(anchor,d.runs){anchor?.markRuns(d.runs)?:emptyList()},if(paper)GrapseePaperTypography.style(15.3f).copy(color=s.pen,lineHeight=24.sp)else TextStyle(fontFamily=FontFamily.Serif,fontStyle=FontStyle.Italic,fontSize=s.t(32),color=s.pen,lineHeight=s.t(44)),
                "Add an introduction…",s.muted,s.gold,!m.busy,Modifier.weight(1f).heightIn(min=if(paper)24.dp else 30.dp),active=onActive,
                onEdit={prior,next->
                    val live=m.draft?:return@WriterField prior
                    val encoded=encodeRichChecklistProse(next.text,emptyList()).text
                    val current=introAnchors(live.body).firstOrNull{it.id==id}
                    val result=if(current==null){
                        if(prior.text.isNotEmpty()||next.text.isEmpty())return@WriterField prior
                        val newAnchor=IntroAnchor(0,0,encoded.length,encoded)
                        m.changeRichChecklistProseBody(encoded+if(live.body.isEmpty())"" else "\n"+live.body,0,0,newAnchor.rawAt(next.selection.start),newAnchor.rawAt(next.selection.end))
                    }else{
                        if(current.text!=prior.text)return@WriterField prior
                        val newAnchor=IntroAnchor(current.line,current.start,current.start+encoded.length,encoded)
                        val edit=nativeWriterEdit(prior,next)
                        m.changeRichChecklistProseBody(live.body.replaceRange(current.start,current.end,encoded),
                            edit?.let{current.rawAt(it.start)},edit?.let{current.rawAt(it.end)},newAnchor.rawAt(next.selection.start),newAnchor.rawAt(next.selection.end))
                    }?:return@WriterField prior
                    if(result.intercepted){
                        // Empty styled prose Return/Backspace can change only
                        // model formatting. Keep the real projected field and
                        // exact canonical caret, not the IME's proposed raw LF.
                        val authoritative=introAnchors(result.text).firstOrNull{it.id==id}
                        if(authoritative!=null)TextFieldValue(authoritative.text,TextRange(authoritative.visibleAt(result.selectionStart),authoritative.visibleAt(result.selectionEnd)))
                        else TextFieldValue("",TextRange.Zero)
                    }else null
                },onTypedSelection={old,next->onTyped(id,old,next,start)},restore=restore,accessibility="Checklist introduction",revealCaret=revealCaret)
        }
    }
    sequence.forEach{entry->
        if(groupCompleted&&entry==firstCompleted)PaperCompletedHeader(paperPalette,done.size,completedOpen,{completedOpen=!completedOpen},{clearCompleted=true})
        if(entry.intro){val anchor=intros.firstOrNull{it.id==entry.id};key(entry.id){intro(anchor)}}
        else{
            val row=rows.first{it.line==entry.line}
            val blank=checklistAdder(row,rows)
            val id=taskId(row);val origin=row.offset+row.prefix
            key(id,d.checklistRows?.rows?.getOrNull(rows.indexOf(row))?.id){
                var drag by remember{mutableFloatStateOf(0f)}
                var dragTarget by remember{mutableStateOf<ChecklistActionTarget?>(null)}
                val displayedTask by rememberUpdatedState(row.task)
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp)
                    .onGloballyPositioned{c->val bounds=c.boundsInWindow()
                        if(bounds.height>0f){val center=bounds.center.y;if(centers[row.line]!=center)centers[row.line]=center}else centers.remove(row.line)},
                    verticalAlignment=Alignment.CenterVertically){
                    if(blank){
                        ActionChip(s,"Focus new task","checklist-add",!m.busy&&!m.saveRequested,{focusTarget(id,TextRange(row.task.text.length))}){
                            EditorIcon(s,ExpandedGlyph.Add,Modifier.size(18.dp),s.gold)
                        }
                    }else{
                        Box(Modifier.size(48.dp).testTag("checklist-toggle-"+row.line).clickable(enabled=!m.busy&&!m.saveRequested){val current=m.draft;if(current!=null&&current.draftId==d.draftId&&current.body==d.body&&current.checklistRows==d.checklistRows)m.toggleDraftChecklist(row.line)else m.reportChecklistActionChanged()}
                            .semantics{contentDescription=if(row.task.checked)"Mark incomplete"else "Mark complete";selected=row.task.checked},contentAlignment=Alignment.Center){
                            val shape=if(paper)RoundedCornerShape(5.dp)else CircleShape
                            val checkedFill=if(paper)paperPalette.primaryFill else s.green
                            val outline=if(row.task.checked)checkedFill else if(paper)paperPalette.muted else s.gold
                            Box(Modifier.size(if(paper)18.dp else 20.dp).clip(shape).background(if(row.task.checked)checkedFill else Color.Transparent).border(if(paper)1.5.dp else 1.dp,outline,shape),contentAlignment=Alignment.Center){
                                if(row.task.checked)EditorIcon(s,ExpandedGlyph.Tick,Modifier.size(14.dp),Color.White)
                            }
                        }
                    }
                    val value=row.task.text
                    val localRuns=remember(value,origin,projected[row.line]?.runs){
                        projected[row.line]?.runs.orEmpty().mapNotNull{r->
                            val a=(r.start-origin).coerceIn(0,value.length);val b=(r.end-origin).coerceIn(0,value.length)
                            if(a<b)r.copy(start=a,end=b)else null
                        }
                    }
                    Column(Modifier.weight(1f)){
                        WriterField(id,value,origin,localRuns,TextStyle(fontFamily=if(paper)GrapseePaperTypography.family else FontFamily.Serif,fontSize=if(paper)14.8.sp else s.t(30),color=if(row.task.checked)if(s.appearance.customized)lerp(s.pen,s.muted,.40f)else s.muted else s.pen,
                            fontStyle=if(blank&&!paper)FontStyle.Italic else FontStyle.Normal,lineHeight=if(paper)21.sp else s.t(40),textDecoration=if(row.task.checked)TextDecoration.LineThrough else TextDecoration.None),
                            "Add a task…",s.muted,s.gold,!m.busy,modifier=Modifier.fillMaxWidth().padding(vertical=4.dp),
                            active=onActive,onEdit={prior,next->
                                val live=m.draft?:return@WriterField prior
                                val actual=taskAnchors(live.body).firstOrNull{it.line==row.line}?:return@WriterField prior
                                if(live.draftId!=d.draftId||live.checklistRows!=d.checklistRows||live.body!=d.body||actual.task.text!=prior.text)return@WriterField prior
                                val at=actual.offset+actual.prefix
                                val accepted=if(actual.virtual){
                                    if(next.text.isEmpty())return@WriterField prior
                                    m.changeRichBody(live.body+(if(live.body.isEmpty())"" else "\n")+"- [ ] "+next.text,live.body.length,live.body.length,at+next.selection.start,at+next.selection.end,taskOwner=d,taskLine=row.line,virtual=true)
                                }else{
                                    val edit=nativeWriterEdit(prior,next)
                                    m.changeRichBody(live.body.replaceRange(at,at+actual.task.text.length,next.text),edit?.let{at+it.start},edit?.let{at+it.end},at+next.selection.start,at+next.selection.end,taskOwner=d,taskLine=row.line)
                                }
                                if(accepted==null)prior else null
                            },onTypedSelection={old,next->onTyped(id,old,next,origin)},restore=restore,accessibility=if(blank)"New checklist item" else "Task",allowBreaks=false,revealCaret=revealCaret,styleOrigin=0,
                            onMultiline={prior,proposed->
                                val live=m.draft?:return@WriterField false
                                val actual=taskAnchors(live.body).firstOrNull{it.line==row.line}?:return@WriterField false
                                if(live.draftId!=d.draftId||live.checklistRows!=d.checklistRows||live.body!=d.body||actual.task.text!=prior.text)return@WriterField false
                                // One accepted native Return owns the next
                                // real focus target. Replayed old callbacks
                                // are not second model transactions.
                                when(enterTask(live,actual,prior,proposed)){
                                    TaskReturnResult.Applied->return@WriterField true
                                    TaskReturnResult.Rejected->return@WriterField false
                                    TaskReturnResult.NotReturn->Unit
                                }
                                val cooked=proposed.text.replace("\r\n","\n").replace('\r','\n')
                                val replace=cooked.split('\n').joinToString("\n- [ ] ")
                                val applied=if(actual.virtual)m.changeRichBody(live.body+(if(live.body.isEmpty())"" else "\n")+"- [ ] "+replace,live.body.length,live.body.length)
                                else {
                                    // Preserve original styled text around
                                    // the proved actual multiline insertion.
                                    val edit=nativeWriterEdit(prior,proposed)
                                    val at=actual.offset+actual.prefix
                                    m.changeRichBody(live.body.replaceRange(at,at+actual.task.text.length,replace),edit?.let{at+it.start},edit?.let{at+it.end})
                                }
                                if(applied==null)return@WriterField false
                                val before=proposed.text.take(proposed.selection.end).replace("\r\n","\n").replace('\r','\n')
                                val added=before.count{it=='\n'}
                                val after=m.draft?:return@WriterField false
                                val rowAfter=taskAnchors(after.body).firstOrNull{it.line==actual.line+added}
                                val target=rowAfter?.let{taskId(it)}?:fallbackTarget(after).id
                                val range=TextRange(before.substringAfterLast('\n').length.coerceAtMost(rowAfter?.task?.text?.length?:fallbackTarget(after).text.length))
                                onStructural(live,taskId(actual),prior.selection,after,target,range)
                                true
                            })
                        if(!s.dark&&!blank)Box(Modifier.fillMaxWidth().height(.65.dp).background(s.edge.copy(alpha=.54f)))
                    }
                    if(!blank){
                        Box(Modifier.size(48.dp).testTag("checklist-reorder-"+row.line)
                            .pointerInput(row.line,real.map{it.line},m.busy,m.saveRequested){if(!m.busy&&!m.saveRequested)detectDragGesturesAfterLongPress(
                                onDragStart={
                                    drag=0f
                                    dragTarget=m.draft?.let{live->ChecklistActionTarget(live.body,row.line,live.draftId,live.checklistRows).takeIf{target->
                                        target.stillMatches(live.body)&&taskAnchors(live.body).any{it.line==row.line&&it.task==displayedTask}
                                    }}
                                },onDragCancel={drag=0f;dragTarget=null},onDrag={change,delta->change.consume();drag+=delta.y},
                                onDragEnd={
                                    val snapshot=dragTarget
                                    val start=centers[row.line]
                                    if(snapshot!=null&&start!=null){
                                        val target=real.filter{centers.containsKey(it.line)}.minByOrNull{kotlin.math.abs((centers[it.line]?:start)-(start+drag))}
                                        if(target!=null&&target.line!=row.line)runTaskAction(snapshot){line->m.moveDraftChecklistTo(line,target.line)}
                                    }else if(drag!=0f)m.reportChecklistActionChanged()
                                    drag=0f;dragTarget=null
                                }
                            )}.clickable(enabled=!m.busy&&!m.saveRequested){
                                onMove()
                                val live=m.draft
                                if(live!=null&&taskAnchors(live.body).any{it.line==row.line&&it.task==row.task})
                                    menu=ChecklistActionTarget(live.body,row.line,live.draftId,live.checklistRows)
                                else m.reportChecklistActionChanged()
                            }.semantics{contentDescription="Reorder task; drag or tap for actions"},contentAlignment=Alignment.Center){
                            EditorMiniIcon(EditorMiniGlyph.Grip,if(drag!=0f)s.gold else s.muted.copy(alpha=.8f),Modifier.size(23.dp))
                        }
                    }else Spacer(Modifier.width(8.dp))
                }
            }
        }
    }
    if(groupCompleted&&firstCompleted==null&&done.isNotEmpty())PaperCompletedHeader(paperPalette,done.size,completedOpen,{completedOpen=!completedOpen},{clearCompleted=true})
    if(groupCompleted&&clearCompleted)PaperPopupTheme(paperPalette){AlertDialog(onDismissRequest={clearCompleted=false},title={Text("Clear completed tasks?")},text={Text("Remove only completed tasks from this draft. You can undo this edit.")},confirmButton={TextButton(onClick={m.clearPaperCompletedChecklist();clearCompleted=false}){Text("Clear")}},dismissButton={TextButton(onClick={clearCompleted=false}){Text("Cancel")}})}
    menu?.let{target->
        val i=real.indexOfFirst{it.line==target.line}
        val same=remember(d,target){target.stillOwns(d)}
        EditorDialog(s,"Task actions",{menu=null}){
            if(!same)Text("The checklist changed. Close and open task actions again.",color=s.ink,fontSize=15.sp)
            else{
                EditorDialogAction(s,"Move up","checklist-move-up",!m.busy&&!m.saveRequested&&i>0){runTaskAction(target){line->m.moveDraftChecklist(line,-1)}}
                EditorDialogAction(s,"Move down","checklist-move-down",!m.busy&&!m.saveRequested&&i>=0&&i<real.lastIndex){runTaskAction(target){line->m.moveDraftChecklist(line,1)}}
                EditorDialogAction(s,"Remove task","checklist-remove",!m.busy&&!m.saveRequested&&i>=0){runTaskAction(target){line->m.removeDraftChecklist(line)}}
            }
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
