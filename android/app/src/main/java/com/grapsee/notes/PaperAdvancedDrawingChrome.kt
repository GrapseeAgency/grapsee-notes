package com.grapsee.notes

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlin.math.roundToInt
import kotlin.math.ln
import kotlin.math.pow

/** Paper landscape workspace chrome independent of the verified 11.06 Layers.
 * Real OS orientation and gesture bars remain native. The same document/engine
 * is supplied to every page; no reference photograph is a workspace backdrop. */
private tailrec fun Context.paperAdvancedActivity():Activity?=when(this){
    is Activity->this
    is ContextWrapper->if(baseContext===this)null else baseContext.paperAdvancedActivity()
    else->null
}

@Composable private fun PaperAdvancedSystemBars(){
    if(LocalConfiguration.current.orientation!=Configuration.ORIENTATION_LANDSCAPE)return
    val context=LocalContext.current
    val window=remember(context){context.paperAdvancedActivity()?.window}
    var restore by rememberSaveable{mutableStateOf<Boolean?>(null)}
    var priorBehavior by rememberSaveable{mutableIntStateOf(-1)}
    DisposableEffect(window){
        if(window==null)onDispose{} else{
            val controller=WindowCompat.getInsetsController(window,window.decorView)
            val status=WindowInsetsCompat.Type.statusBars()
            val wasVisible=restore?:ViewCompat.getRootWindowInsets(window.decorView)?.isVisible(status)?:true
            val behavior=priorBehavior.takeIf{it>=0}?:controller.systemBarsBehavior
            restore=wasVisible;priorBehavior=behavior
            controller.systemBarsBehavior=WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(status)
            onDispose{
                controller.systemBarsBehavior=behavior
                if(wasVisible)controller.show(status)else controller.hide(status)
            }
        }
    }
}
internal data class PaperAdvancedActions(
    val back:()->Unit,val undo:()->Unit,val redo:()->Unit,
    val canUndo:Boolean,val canRedo:Boolean,val zoom:Float,val changeZoom:()->Unit,
    val focus:()->Unit,val layers:()->Unit,val share:()->Unit,val more:()->Unit,val save:()->Unit,
    val saveLabel:String="Save"
)

@Composable internal fun PaperAdvancedChrome(title:String,page:AdvancedDrawingPage,dark:Boolean,
    a:PaperAdvancedActions,modifier:Modifier=Modifier,
    content:@Composable (GrapseePaperPalette,Boolean)->Unit){
    PaperAdvancedSystemBars()
    val p=GrapseePaperPalette(dark)
    BoxWithConstraints(modifier.fillMaxSize().background(p.background).testTag("advanced-drawing-${page.id}")){
        val regular=maxWidth>=760.dp&&maxHeight>=280.dp&&LocalDensity.current.fontScale<=1.15f
        val headerActionsWidth=maxWidth*.59f
        Column(Modifier.fillMaxSize()){
            Row(Modifier.fillMaxWidth().heightIn(min=54.dp).padding(start=4.dp,end=if(regular)20.dp else 5.dp),
                verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("ChevronLeft","Back to Drawing Studio",p,Modifier.testTag("advanced-drawing-back"),size=22.dp,action=a.back)
                PaperHomeArt("feather",dark,Modifier.offset(x=(-3).dp).size(30.25.dp,28.79.dp))
                Spacer(Modifier.width(7.dp))
                PaperText(title,p,17.2f,true,Modifier.weight(1f),maxLines=2)
                Row(Modifier.widthIn(max=headerActionsWidth).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically){
                    PaperIconButton("Undo2","Undo edit",p,Modifier.testTag("advanced-drawing-undo"),size=19.dp,enabled=a.canUndo,
                        glyphOffsetX=if(regular)4.dp else 0.dp,action=a.undo)
                    PaperIconButton("Redo2","Redo edit",p,Modifier.testTag("advanced-drawing-redo"),size=19.dp,enabled=a.canRedo,
                        glyphOffsetX=if(regular)(-1).dp else 0.dp,action=a.redo)
                    Box(Modifier.width(1.dp).height(24.dp).background(p.divider))
                    Spacer(Modifier.width(if(regular)18.dp else 8.dp))
                    Box(Modifier.heightIn(min=48.dp).widthIn(min=84.dp).testTag("advanced-drawing-zoom")
                        .clickable(role=Role.Button,onClick=a.changeZoom),contentAlignment=Alignment.Center){
                        Row(Modifier.heightIn(min=32.dp).widthIn(min=84.dp).clip(RoundedCornerShape(11.dp)).background(p.fill)
                            .padding(horizontal=8.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterHorizontally)){
                            GrapseePaperIcon("ZoomIn",null,Modifier.size(15.dp),tint=p.secondary)
                            PaperText("${(a.zoom*100).roundToInt()}%",p,12f,true)
                            GrapseePaperIcon("ChevronDown",null,Modifier.size(11.dp),tint=p.secondary)
                        }
                    }
                    if(regular)Spacer(Modifier.width(3.dp))
                    PaperIconButton("Maximize","Focus workspace",p,Modifier.testTag("advanced-drawing-fit"),size=17.dp,
                        glyphOffsetX=if(regular)(-3).dp else 0.dp,action=a.focus)
                    PaperIconButton("Layers","Layers",p,Modifier.testTag("advanced-drawing-layers-button"),size=19.dp,action=a.layers)
                    PaperIconButton("Share","Import and export",p,Modifier.testTag("paper-advanced-share"),size=18.dp,
                        glyphOffsetX=if(regular)(-1).dp else 0.dp,action=a.share)
                    PaperIconButton("Ellipsis","Workspace actions",p,Modifier.testTag("advanced-drawing-more"),size=20.dp,
                        glyphOffsetX=if(regular)(-7).dp else 0.dp,action=a.more)
                    Box(Modifier.heightIn(min=48.dp).widthIn(min=72.dp).testTag("advanced-drawing-save")
                        .clickable(role=Role.Button,onClick=a.save),contentAlignment=Alignment.Center){
                        Box(Modifier.clip(RoundedCornerShape(12.dp)).background(p.primaryFill).padding(horizontal=20.dp,vertical=9.dp)){
                            PaperText(a.saveLabel,p,14f,true,color=p.onPrimary,maxLines=1)
                        }
                    }
                }
            }
            HorizontalDivider(thickness=.7.dp,color=p.divider)
            Box(Modifier.weight(1f).fillMaxWidth()){content(p,regular)}
        }
    }
}
internal data class PaperRailEntry(val id:String,val icon:String,val label:String)
private val paperAdvancedRailEntries=listOf(
    PaperRailEntry("pan","MousePointer2","Pan"),PaperRailEntry("brush","Paintbrush","Brush"),
    PaperRailEntry("eraser","Eraser","Eraser"),PaperRailEntry("selection","Lasso","Select"),
    PaperRailEntry("vector-paths","PenTool","Vector paths"),PaperRailEntry("typography","Type","Typography"),
    PaperRailEntry("workspaces","LayoutGrid","All drawing workspaces")
)
// Only the actual regular Transfer landing requests the selected bottom
// workspace target to remain fully visible in a constrained native rail.
internal val LocalPaperPinTransferWorkspaces=compositionLocalOf{false}
internal fun paperPinTransferWorkspaces(optedIn:Boolean,chosen:String,bodyHeight:Dp):Boolean=
    optedIn&&chosen=="workspaces"&&bodyHeight>=96.dp&&bodyHeight<336.dp
@Composable private fun PaperAdvancedRailButton(p:GrapseePaperPalette,entry:PaperRailEntry,index:Int,chosen:String,
    staticLabels:Boolean,onPick:(String)->Unit,pinned:Boolean=false){
    val selected=chosen==entry.id
    Box(Modifier.size(48.dp).testTag("paper-advanced-rail-${entry.id}")
        .semantics{this.selected=selected}.clickable(role=Role.Button){onPick(entry.id)},contentAlignment=Alignment.Center){
        Box(Modifier.offset(y=if(pinned)(-2).dp else (3-3*index).coerceAtLeast(-12).dp).size(36.dp).clip(RoundedCornerShape(11.dp))
            .background(if(selected)p.tint else Color.Transparent),contentAlignment=Alignment.Center){
            val label=if(staticLabels)when(entry.id){"pan"->"Canvas";"brush"->"Brushes";else->entry.label}else entry.label
            GrapseePaperIcon(entry.icon,label,Modifier.size(19.dp),tint=if(selected)p.action else p.text)
        }
    }
}
@Composable private fun PaperAdvancedScrollableRail(p:GrapseePaperPalette,chosen:String,onPick:(String)->Unit,
    staticLabels:Boolean,scroll:ScrollState){
    Column(Modifier.fillMaxHeight().width(57.dp).verticalScroll(scroll),horizontalAlignment=Alignment.CenterHorizontally){
        paperAdvancedRailEntries.forEachIndexed{index,entry->
            PaperAdvancedRailButton(p,entry,index,chosen,staticLabels,onPick)
        }
    }
}
@Composable internal fun PaperAdvancedRail(p:GrapseePaperPalette,chosen:String,onPick:(String)->Unit,modifier:Modifier=Modifier,staticLabels:Boolean=false){
    val scroll=rememberScrollState()
    val optedIn=LocalPaperPinTransferWorkspaces.current
    Box(modifier.width(58.dp).fillMaxHeight().background(p.background).testTag("paper-advanced-rail")){
        if(optedIn&&chosen=="workspaces")BoxWithConstraints(Modifier.fillMaxSize()){
            if(paperPinTransferWorkspaces(optedIn,chosen,maxHeight)){
                Column(Modifier.fillMaxHeight().width(57.dp),horizontalAlignment=Alignment.CenterHorizontally){
                    Box(Modifier.weight(1f).fillMaxWidth()){
                        Column(Modifier.fillMaxSize().verticalScroll(scroll).testTag("paper-advanced-rail-scroll"),
                            horizontalAlignment=Alignment.CenterHorizontally){
                            paperAdvancedRailEntries.dropLast(1).forEachIndexed{index,entry->
                                PaperAdvancedRailButton(p,entry,index,chosen,staticLabels,onPick)
                            }
                        }
                        // Actual overflow hint; all six independently sized
                        // controls may be scrolled fully into the real lane.
                        if(scroll.maxValue in 1 until Int.MAX_VALUE)Canvas(Modifier.align(Alignment.CenterEnd).fillMaxHeight().width(2.dp)){
                            if(size.height>0f){
                                val thumb=(size.height*size.height/(size.height+scroll.maxValue)).coerceAtLeast(12.dp.toPx()).coerceAtMost(size.height)
                                val top=(size.height-thumb)*(scroll.value.toFloat()/scroll.maxValue)
                                drawLine(p.secondary.copy(alpha=.32f),Offset(size.width/2,top),Offset(size.width/2,top+thumb),1.dp.toPx(),StrokeCap.Round)
                            }
                        }
                    }
                    // Real final selected control, not a duplicate or overlay:
                    // its full 48dp lies inside the native safe viewport.
                    PaperAdvancedRailButton(p,paperAdvancedRailEntries.last(),paperAdvancedRailEntries.lastIndex,chosen,staticLabels,onPick,pinned=true)
                }
            }else PaperAdvancedScrollableRail(p,chosen,onPick,staticLabels,scroll)
        }else PaperAdvancedScrollableRail(p,chosen,onPick,staticLabels,scroll)
        Box(Modifier.align(if(LocalPaperDrawingHand.current=="left")Alignment.CenterStart else Alignment.CenterEnd).heightIn(min=1.dp).fillMaxHeight().width(.7.dp).background(p.divider))
    }
}

/** A native 58dp rail, genuine content area and 30.7% inspector. Scroll the
 * dense inspector rather than decreasing real 48dp hit targets or clipping. */
/** Actual saved left-hand preference mirrors only pane placement. Native
 * text, gestures, and controls inside each pane retain their natural layout
 * direction; default Right is the original layout. */
internal val LocalPaperDrawingHand=compositionLocalOf{"right"}
// Only a measured, regular Effects inspector opts into its smaller
// non-interactive bottom inset; all other inspectors keep their own padding.
internal val LocalPaperInspectorBottomInset=compositionLocalOf<Dp?>{null}
// Typography may use a single 5×48dp row only if the measured inspector
// really has room for all five controls. Other panes keep their own inset.
internal val LocalPaperTypographyInspector=compositionLocalOf{false}
internal fun paperTypographyInspectorPadding(metrics:PaperSplitMeasure,regular:Boolean,typography:Boolean):Dp=
    if(typography&&regular&&metrics.inspectorWidth-30.dp>=240.dp)15.dp else metrics.horizontalPadding

internal fun paperHandedPlacement(natural:LayoutDirection,hand:String):LayoutDirection=if(hand=="left"){
    if(natural==LayoutDirection.Ltr)LayoutDirection.Rtl else LayoutDirection.Ltr
}else natural
@Composable internal fun PaperHandedWorkspaceRow(modifier:Modifier,content:@Composable RowScope.(LayoutDirection)->Unit){
    val natural=LocalLayoutDirection.current
    val placement=paperHandedPlacement(natural,LocalPaperDrawingHand.current)
    CompositionLocalProvider(LocalLayoutDirection provides placement){Row(modifier){content(natural)}}
}
internal data class PaperSplitMeasure(val inspectorWidth:Dp,val horizontalPadding:Dp,val verticalPadding:Dp)
internal fun paperSplitMeasure(width:Dp,regular:Boolean,paletteGrid:Boolean=false):PaperSplitMeasure{
    val standard=if(regular)width*.307f else (width*.33f).coerceAtLeast(168.dp).coerceAtMost(width*.52f)
    // Colour alone needs six independent 48dp columns (288dp) plus
    // authentic inset, while retaining a usable 300dp real center and rail.
    val roomyPalette=paletteGrid&&regular&&width-58.dp-300.dp>=296.dp
    return if(roomyPalette)PaperSplitMeasure(maxOf(standard,296.dp),4.dp,4.dp)
    else PaperSplitMeasure(standard,if(regular)19.dp else 11.dp,if(regular)11.dp else 6.dp)
}
@Composable internal fun PaperAdvancedSplit(p:GrapseePaperPalette,regular:Boolean,chosen:String,onRail:(String)->Unit,
    focused:Boolean=false,main:@Composable BoxScope.()->Unit,inspector:@Composable ColumnScope.()->Unit){
    PaperAdvancedSplitContent(p,regular,chosen,onRail,focused,paletteGrid=false,staticLabels=false,main=main,inspector=inspector)
}
/** Static preview workspaces use real Canvas / Brushes destinations rather
 * than toggling a hidden pan mode or selecting a tool on non-drawing artwork. */
@Composable internal fun PaperAdvancedStaticSplit(p:GrapseePaperPalette,regular:Boolean,chosen:String,onRail:(String)->Unit,
    main:@Composable BoxScope.()->Unit,inspector:@Composable ColumnScope.()->Unit)=
    PaperAdvancedStaticSplit(p,regular,chosen,onRail,false,main,inspector)
@Composable internal fun PaperAdvancedStaticSplit(p:GrapseePaperPalette,regular:Boolean,chosen:String,onRail:(String)->Unit,
    focused:Boolean,main:@Composable BoxScope.()->Unit,inspector:@Composable ColumnScope.()->Unit){
    PaperAdvancedSplitContent(p,regular,chosen,onRail,focused=focused,paletteGrid=false,staticLabels=true,main=main,inspector=inspector)
}
/** Gallery and independent test-pad rails have real Canvas destinations.
 * This deliberately does not apply to live art, timeline, transfer or
 * pending-draft preset workspaces. Header Focus remains independent. */
internal fun paperStaticToolRailAction(id:String,onCanvas:()->Unit,onPage:(AdvancedDrawingPage)->Unit,
    onPortraitTool:(String)->Unit,onMore:()->Unit){
    when(id){
        "pan"->onCanvas()
        "brush"->onPage(AdvancedDrawingPage.BrushLibrary)
        "eraser"->onPortraitTool("erase.hard")
        "workspaces"->onMore()
        else->AdvancedDrawingPage.fromId(id)?.let(onPage)
    }
}
@Composable internal fun PaperAdvancedPaletteSplit(p:GrapseePaperPalette,regular:Boolean,chosen:String,onRail:(String)->Unit,
    focused:Boolean=false,main:@Composable BoxScope.()->Unit,inspector:@Composable ColumnScope.()->Unit){
    PaperAdvancedSplitContent(p,regular,chosen,onRail,focused,paletteGrid=true,staticLabels=false,main=main,inspector=inspector)
}
@Composable private fun PaperAdvancedSplitContent(p:GrapseePaperPalette,regular:Boolean,chosen:String,onRail:(String)->Unit,
    focused:Boolean,paletteGrid:Boolean,staticLabels:Boolean,main:@Composable BoxScope.()->Unit,inspector:@Composable ColumnScope.()->Unit){
    BoxWithConstraints(Modifier.fillMaxSize()){
        val metrics=paperSplitMeasure(maxWidth,regular,paletteGrid)
        val inspectorWidth=metrics.inspectorWidth
        val horizontalPadding=paperTypographyInspectorPadding(metrics,regular,LocalPaperTypographyInspector.current)
        PaperHandedWorkspaceRow(Modifier.fillMaxSize()){natural->
            CompositionLocalProvider(LocalLayoutDirection provides natural){PaperAdvancedRail(p,chosen,onRail,staticLabels=staticLabels)}
            CompositionLocalProvider(LocalLayoutDirection provides natural){
                Box(Modifier.weight(1f).fillMaxHeight().background(p.fill),content=main)
            }
            if(!focused){
                Box(Modifier.fillMaxHeight().width(.7.dp).background(p.divider))
                CompositionLocalProvider(LocalLayoutDirection provides natural){
                    Column(Modifier.width(inspectorWidth).fillMaxHeight().background(p.background)
                        .verticalScroll(rememberScrollState()).padding(start=horizontalPadding,end=horizontalPadding,
                            top=metrics.verticalPadding,bottom=LocalPaperInspectorBottomInset.current?:metrics.verticalPadding)
                        .testTag("paper-advanced-inspector"),content=inspector)
                }
            }
        }
    }
}
@Composable internal fun PaperAdvancedSegment(p:GrapseePaperPalette,options:List<Pair<String,String>>,selectedId:String,
    tag:String,onPick:(String)->Unit)=PaperAdvancedSegment(p,options,selectedId,tag,true,onPick)
@Composable internal fun PaperAdvancedSegment(p:GrapseePaperPalette,options:List<Pair<String,String>>,selectedId:String,
    tag:String,enabled:Boolean,onPick:(String)->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag),contentAlignment=Alignment.Center){
        Box(Modifier.fillMaxWidth().height(40.dp).clip(RoundedCornerShape(14.dp)).background(p.fill))
        Row(Modifier.fillMaxWidth().padding(horizontal=3.dp),verticalAlignment=Alignment.CenterVertically){
            options.forEach{(id,label)->
                Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("$tag-$id").semantics{selected=id==selectedId}
                    .clickable(enabled=enabled,role=Role.Tab){onPick(id)},contentAlignment=Alignment.Center){
                    Box(Modifier.fillMaxWidth().heightIn(min=34.dp).clip(RoundedCornerShape(10.dp))
                        .background(if(id==selectedId)p.selectedSegment else Color.Transparent),contentAlignment=Alignment.Center){
                        PaperText(label,p,13.5f,id==selectedId,color=if(id==selectedId)p.action else p.secondary,maxLines=2)
                    }
                }
            }
        }
    }
}
@Composable internal fun PaperAdvancedChoice(p:GrapseePaperPalette,label:String,selectedId:String,options:List<Pair<String,String>>,tag:String,
    enabled:Boolean=true,onPick:(String)->Unit){
    var expanded by rememberSaveable{mutableStateOf(false)}
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag).clickable(enabled=enabled,role=Role.Button){expanded=true},
        verticalAlignment=Alignment.CenterVertically){
        PaperText(label,p,12.5f,modifier=Modifier.weight(1f),maxLines=2)
        Box{
            Row(verticalAlignment=Alignment.CenterVertically){
                PaperText(options.find{it.first==selectedId}?.second?:selectedId,p,12.5f,true,color=p.secondary,maxLines=2)
                Spacer(Modifier.width(8.dp))
                GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
            }
            DropdownMenu(expanded=expanded,onDismissRequest={expanded=false},containerColor=p.surface){
                options.forEach{(id,name)->DropdownMenuItem(text={PaperText(name,p,14f,id==selectedId)},onClick={expanded=false;onPick(id)},
                    modifier=Modifier.testTag("$tag-$id").heightIn(min=48.dp))}
            }
        }
    }
}

/** Actual Material semantics/progress and 48dp thumb target with a thin,
 * accurate Paper track. Labels reflect the live underlying engine value. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable internal fun PaperAdvancedRange(p:GrapseePaperPalette,label:String,value:Double,range:ClosedFloatingPointRange<Double>,tag:String,
    display:(Double)->String={"${(it*100).roundToInt()}%"},enabled:Boolean=true,logarithmic:Boolean=false,onChange:(Double)->Unit){
    val v=value.coerceIn(range.start,range.endInclusive)
    val useLog=logarithmic&&range.start>0.0&&range.endInclusive>range.start
    val fraction=(if(useLog)ln(v/range.start)/ln(range.endInclusive/range.start) else (v-range.start)/(range.endInclusive-range.start)).toFloat().coerceIn(0f,1f)
    val rtl=LocalLayoutDirection.current==LayoutDirection.Rtl
    Box(Modifier.fillMaxWidth().heightIn(min=52.dp)){
        Row(Modifier.fillMaxWidth().padding(top=0.dp),verticalAlignment=Alignment.CenterVertically){
            PaperText(label,p,12.6f,modifier=Modifier.weight(1f),maxLines=2)
            PaperText(display(v),p,12.5f,true,color=p.action,maxLines=1)
        }
        Slider(value=fraction,onValueChange={n->onChange(if(useLog)range.start*(range.endInclusive/range.start).pow(n.toDouble())else range.start+(range.endInclusive-range.start)*n)},enabled=enabled,
            modifier=Modifier.fillMaxWidth().align(Alignment.BottomCenter).height(48.dp).testTag(tag)
                .semantics{contentDescription=label;stateDescription=display(v)},
            thumb={Canvas(Modifier.size(16.dp,48.dp)){
                val point=Offset(size.width/2,size.height*.64f);val stroke=1.75.dp.toPx()
                drawCircle(p.surface,(size.width-stroke)/2,point)
                drawCircle(if(enabled)p.action else p.muted,(size.width-stroke)/2,point,style=Stroke(stroke))
            }},
            track={state->Canvas(Modifier.fillMaxWidth().height(48.dp)){
                val y=size.height*.64f;val active=size.width*(if(rtl)1-state.value else state.value)
                drawLine(p.divider,Offset(0f,y),Offset(size.width,y),3.8.dp.toPx(),StrokeCap.Round)
                if(enabled)drawLine(p.action,Offset(if(rtl)size.width else 0f,y),Offset(active,y),3.8.dp.toPx(),StrokeCap.Round)
            }})
    }
}
@Composable internal fun PaperAdvancedPrimary(p:GrapseePaperPalette,label:String,tag:String,enabled:Boolean=true,action:()->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        Box(Modifier.fillMaxWidth().heightIn(min=39.dp).clip(RoundedCornerShape(15.dp))
            .background(if(enabled)p.primaryFill else p.fill).padding(horizontal=12.dp,vertical=8.dp),contentAlignment=Alignment.Center){
            PaperText(label,p,14.7f,true,color=if(enabled)p.onPrimary else p.secondary,maxLines=2)
        }
    }
}
@Composable internal fun PaperAdvancedToggle(p:GrapseePaperPalette,label:String,value:Boolean,tag:String,onChange:(Boolean)->Unit)=
    PaperAdvancedToggle(p,label,value,tag,true,onChange)
@Composable internal fun PaperAdvancedToggle(p:GrapseePaperPalette,label:String,value:Boolean,tag:String,enabled:Boolean,onChange:(Boolean)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag).semantics{selected=value}
        .toggleable(value=value,enabled=enabled,role=Role.Switch,onValueChange=onChange),verticalAlignment=Alignment.CenterVertically){
        PaperText(label,p,12.5f,modifier=Modifier.weight(1f),color=if(enabled)p.text else p.muted)
        Box(Modifier.size(40.dp,24.dp).clip(CircleShape).background(if(value&&enabled)p.primaryFill else p.divider).padding(3.dp),
            contentAlignment=if(value)Alignment.CenterEnd else Alignment.CenterStart){
            // Exact measured Paper white thumb in both themes. Disabled
            // controls remain visually distinct and their real state/role
            // and nonoverlapping native target are unchanged.
            Box(Modifier.size(18.dp).clip(CircleShape).background(if(enabled)Color.White else p.muted))
        }
    }
}
@Composable internal fun PaperAdvancedZoomDialog(p:GrapseePaperPalette,zoom:Float,onZoom:(Float)->Unit,onClose:()->Unit){
    AlertDialog(onDismissRequest=onClose,containerColor=p.surface,title={PaperText("Workspace zoom",p,18f,true)},
        text={Column(Modifier.fillMaxWidth()){
            PaperAdvancedRange(p,"Zoom",zoom.toDouble(),.25..4.0,"paper-advanced-zoom-value",onChange={onZoom(it.toFloat())})
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                listOf(.5f,1f,2f).forEach{v->Box(Modifier.weight(1f).heightIn(min=48.dp).clickable{onZoom(v)},contentAlignment=Alignment.Center){
                    PaperText("${(v*100).roundToInt()}%",p,14f,true,color=p.action)
                }}
            }
        }},confirmButton={TextButton(onClick=onClose){PaperText("Done",p,14f,true,color=p.action)}})
}
