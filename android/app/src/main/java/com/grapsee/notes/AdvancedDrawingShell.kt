package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material3.Text
import kotlin.math.abs
import kotlin.math.roundToInt

/** Reference-landscape chrome. The approved portrait drawing studio never
 * uses these sizes or surfaces. Reference units scale by available width,
 * with readable, scrollable native controls on smaller landscape devices. */
internal data class AdvancedStudioPalette(
    val dark:Boolean,val background:Color,val low:Color,val panel:Color,val edge:Color,val gold:Color,
    val ink:Color,val soft:Color,val olive:Color,val selectedTop:Color,val selectedBottom:Color,
    val track:Color,val danger:Color,val modern:Boolean=false,val paper:Boolean=false
)
internal fun paperAdvancedDialogPalette(dark:Boolean):AdvancedStudioPalette{
    val p=GrapseePaperPalette(dark)
    return AdvancedStudioPalette(dark,p.background,p.fill,p.surface,p.divider,p.action,p.text,p.secondary,
        p.action,p.tint,p.tint,p.divider,p.destructive,modern=true,paper=true)
}
internal fun advancedStudioPalette(dark:Boolean,modern:Boolean=false)=if(modern&&dark)AdvancedStudioPalette(true,
    Color(0xff10111b),Color(0xff0a0b15),Color(0xff191927),Color(0xff38354d),Color(0xffdecdfb),
    Color(0xfff0edf8),Color(0xffbab5d1),Color(0xffa76cff),Color(0xff6b39c3),Color(0xff382565),
    Color(0xff4a425c),Color(0xffee8495),true)
else if(modern)AdvancedStudioPalette(false,Color(0xfff0edf8),Color(0xffe4e0f0),Color(0xfffaf8ff),
    Color(0xffb7a9d4),Color(0xff6c42b7),Color(0xff292337),Color(0xff665d7b),Color(0xff8b52d9),
    Color(0xff9869de),Color(0xff63419e),Color(0xffd0c4e4),Color(0xffa74455),true)
else if(dark) AdvancedStudioPalette(true,
    Color(0xff081211),Color(0xff050c0b),Color(0xff101918),Color(0xff545446),Color(0xfff1e3b7),
    Color(0xfff5eedc),Color(0xffd1cbb5),Color(0xffb5cb42),Color(0xff586d11),Color(0xff293717),
    Color(0xff494c40),Color(0xfffa9079))
else AdvancedStudioPalette(false,Color(0xfff5eedb),Color(0xffe6dec8),Color(0xfff8f1df),
    Color(0xffa69b72),Color(0xff765e2d),Color(0xff312e20),Color(0xff625c44),Color(0xff6c8025),
    Color(0xff80923a),Color(0xff4c5e22),Color(0xffc7c4ab),Color(0xffa54231))

internal data class AdvancedStudioMeasure(val factor:Float,val width:Dp,val height:Dp,val largeText:Boolean=false) {
    fun d(px:Int,min:Float=0f):Dp=(px*factor).coerceAtLeast(min).dp
    fun f(px:Int,min:Float=10f):TextUnit=(px*factor).coerceAtLeast(min).sp
    val gap get()=d(11,5f)
    val radius get()=d(24,10f)
    val item get()=d(49,32f)
}
internal fun Modifier.advPanel(p:AdvancedStudioPalette,radius:Dp,chosen:Boolean=false,muted:Boolean=false):Modifier {
    val shape=RoundedCornerShape(radius)
    if(p.paper)return clip(shape).background(if(chosen)p.selectedTop else if(muted)p.low else p.panel)
        .border(if(chosen)1.dp else .65.dp,if(chosen)p.gold else p.edge,shape)
    val colors=when{
        chosen->listOf(p.selectedTop,p.selectedBottom)
        muted->listOf(p.panel.copy(alpha=.62f),p.low.copy(alpha=.68f))
        else->listOf(p.panel,p.low.copy(alpha=if(p.dark).72f else .55f))
    }
    return clip(shape).background(Brush.verticalGradient(colors)).border(
        width=if(chosen)1.15.dp else .65.dp,
        color=if(chosen)p.gold.copy(alpha=.95f) else p.edge,shape=shape)
}
@Composable internal fun AdvText(text:String,p:AdvancedStudioPalette,m:AdvancedStudioMeasure,
    px:Int=18,modifier:Modifier=Modifier,strong:Boolean=false,muted:Boolean=false,chosen:Boolean=false,
    maxLines:Int=1,center:Boolean=false,min:Float=10f,serif:Boolean=!p.modern){
    Text(text=text,modifier=modifier,color=if(chosen&&p.paper)p.gold else if(chosen)Color(0xfffaf2d9)else if(muted)p.soft else p.ink,
        fontFamily=if(p.paper)GrapseePaperTypography.family else if(serif)FontFamily.Serif else FontFamily.SansSerif,
        fontWeight=if(strong)FontWeight.SemiBold else FontWeight.Normal,fontSize=m.f(px,min),
        lineHeight=(m.f(px,min).value*1.2f).sp,maxLines=maxLines,overflow=TextOverflow.Ellipsis,
        textAlign=if(center)TextAlign.Center else TextAlign.Start)
}
@Composable internal fun AdvIcon(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,glyph:StudioGlyph,description:String,
    tag:String,onClick:()->Unit,chosen:Boolean=false,enabled:Boolean=true,modifier:Modifier=Modifier,px:Int=49){
    val tint=when{!enabled->p.soft.copy(alpha=.4f);p.paper&&chosen->p.gold;p.paper->p.ink;chosen->Color(0xfffaf1d1);else->p.gold}
    Box(modifier.size(m.d(px,if(p.paper)48f else 32f)).advPanel(p,100.dp,chosen).testTag(tag).semantics{
        contentDescription=description;selected=chosen
    }.clickable(enabled=enabled,role=Role.Button,onClick=onClick),contentAlignment=Alignment.Center){
        StudioGlyphView(glyph,tint,Modifier.size(m.d(25,16f)))
    }
}
@Composable internal fun AdvButton(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,tag:String,onClick:()->Unit,
    modifier:Modifier=Modifier,glyph:StudioGlyph?=null,chosen:Boolean=false,enabled:Boolean=true,
    px:Int=49,danger:Boolean=false,compact:Boolean=false){
    Row(modifier.heightIn(min=m.d(px,if(p.paper)48f else if(compact)26f else 33f)).advPanel(p,m.d(15,7f),chosen)
        .testTag(tag).semantics{selected=chosen}
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick)
        .padding(horizontal=m.d(if(compact)9 else 13,5f),vertical=m.d(4,2f)),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.Center){
        if(glyph!=null){
            StudioGlyphView(glyph,if(danger)p.danger else if(p.paper&&chosen)p.gold else if(p.paper)p.ink else if(chosen)Color(0xfffaf1d1)else p.gold,Modifier.size(m.d(24,15f)))
            Spacer(Modifier.width(m.d(8,3f)))
        }
        if(danger)Text(label,color=p.danger,fontFamily=if(p.paper)GrapseePaperTypography.family else FontFamily.Serif,fontSize=m.f(17))
        else AdvText(label,p,m,if(compact)16 else 18,chosen=chosen,muted=!enabled,maxLines=2,center=true)
    }
}
internal data class AdvTab(val id:String,val label:String,val icon:StudioGlyph?=null)
@Composable internal fun AdvTabs(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,tabs:List<AdvTab>,selected:String,
    tag:String,onChange:(String)->Unit,modifier:Modifier=Modifier,scrollable:Boolean=false){
    Row(modifier.advPanel(p,m.d(23,10f)).padding(m.d(4,2f)).then(if(scrollable)Modifier.horizontalScroll(rememberScrollState())else Modifier),
        horizontalArrangement=Arrangement.spacedBy(m.d(3,1f)),verticalAlignment=Alignment.CenterVertically){
        tabs.forEach{tab->
            AdvButton(p,m,tab.label,"$tag-${tab.id}",{onChange(tab.id)},
                if(scrollable)Modifier else Modifier.weight(1f),tab.icon,selected==tab.id,px=43,compact=true)
        }
    }
}
@Composable internal fun AdvSectionTitle(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,title:String,
    modifier:Modifier=Modifier,glyph:StudioGlyph?=null,supplement:String?=null){
    Row(modifier.fillMaxWidth().padding(vertical=m.d(8,3f)),verticalAlignment=Alignment.CenterVertically){
        if(glyph!=null){StudioGlyphView(glyph,p.gold,Modifier.size(m.d(24,15f)));Spacer(Modifier.width(m.d(8,3f)))}
        AdvText(title,p,m,21,strong=true)
        Spacer(Modifier.width(m.d(10,4f)));Box(Modifier.weight(1f).height(.65.dp).background(p.edge))
        supplement?.let{Spacer(Modifier.width(m.d(7,3f)));AdvText(it,p,m,15,muted=true)}
    }
}
@Composable internal fun AdvLabelRow(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,content:@Composable RowScope.()->Unit){
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(8,4f))){
        AdvText(label,p,m,17,Modifier.weight(1f),maxLines=2);content()
    }
}
@Composable internal fun AdvToggle(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,tag:String,value:Boolean,onChange:(Boolean)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=if(p.paper)m.item.coerceAtLeast(48.dp)else m.item).testTag(tag).semantics{selected=value;contentDescription=label}
        .clickable(role=Role.Switch){onChange(!value)},verticalAlignment=Alignment.CenterVertically){
        AdvText(label,p,m,17,Modifier.weight(1f),maxLines=2)
        Box(Modifier.width(m.d(53,31f)).height(m.d(28,18f)).advPanel(p,99.dp,value).padding(m.d(3,2f)),
            contentAlignment=if(value)Alignment.CenterEnd else Alignment.CenterStart){
            Box(Modifier.fillMaxHeight().aspectRatio(1f).clip(CircleShape).background(if(value)Color(0xfff7f1d7)else p.soft))
        }
    }
}
@Composable internal fun AdvField(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,value:String,onValue:(String)->Unit,
    tag:String,modifier:Modifier=Modifier,placeholder:String="",keyboard:KeyboardType=KeyboardType.Text,onCommit:(()->Unit)?=null){
    val focus=LocalFocusManager.current;val ime=LocalSoftwareKeyboardController.current
    BasicTextField(value,onValue,modifier.heightIn(min=m.d(42,if(p.paper)48f else 31f)).advPanel(p,m.d(10,5f))
        .padding(horizontal=m.d(11,6f),vertical=m.d(7,4f)).testTag(tag),
        textStyle=TextStyle(color=p.ink,fontFamily=if(p.paper)GrapseePaperTypography.family else FontFamily.Serif,fontSize=m.f(17)),singleLine=true,
        cursorBrush=SolidColor(p.gold),keyboardOptions=KeyboardOptions(keyboardType=keyboard,imeAction=ImeAction.Done),
        keyboardActions=KeyboardActions(onDone={onCommit?.invoke();focus.clearFocus();ime?.hide()}),
        decorationBox={inner->Box{if(value.isEmpty())AdvText(placeholder,p,m,16,muted=true);inner()}})
}
@Composable internal fun AdvNumber(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,value:Double,range:ClosedFloatingPointRange<Double>,
    label:String,tag:String,onChange:(Double)->Unit,modifier:Modifier=Modifier,formatter:(Double)->String={it.roundToInt().toString()}){
    var text by remember(value){mutableStateOf(formatter(value))}
    AdvField(p,m,text,{text=it.take(16)},tag,modifier,label,KeyboardType.Decimal){
        val parsed=text.trim().removeSuffix("%").removeSuffix("px").removeSuffix("°").trim().toDoubleOrNull()
        if(parsed!=null&&parsed.isFinite()&&parsed in range)onChange(parsed)
        else text=formatter(value)
    }
}

/** Whole slider exposes native progress semantics; vertical gestures do not
 * steal scrolling from inspection panels. The numeric label is derived from
 * the same actual value that drives the renderer. */
@Composable internal fun AdvSlider(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,tag:String,value:Double,
    range:ClosedFloatingPointRange<Double>,onValue:(Double)->Unit,modifier:Modifier=Modifier,
    format:(Double)->String={"${(it*100).roundToInt()}%"},gradient:List<Color>?=null){
    val actual=value.coerceIn(range.start,range.endInclusive)
    val latest by rememberUpdatedState(onValue)
    val minimum=range.start;val maximum=range.endInclusive
    val inset=with(LocalDensity.current){m.d(9,5f).toPx()}
    Column(modifier.fillMaxWidth().testTag(tag).semantics{
        contentDescription=label;stateDescription=format(actual)
        progressBarRangeInfo=ProgressBarRangeInfo(actual.toFloat(),minimum.toFloat()..maximum.toFloat())
        setProgress{if(maximum<=minimum)false else {latest(it.toDouble().coerceIn(minimum,maximum));true}}
    },verticalArrangement=Arrangement.spacedBy(m.d(3,1f))){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            AdvText(label,p,m,17,Modifier.weight(1f))
            Box(Modifier.advPanel(p,m.d(7,4f)).padding(horizontal=m.d(9,4f),vertical=m.d(3,1f)),contentAlignment=Alignment.Center){
                AdvText(format(actual),p,m,16)
            }
        }
        Canvas(Modifier.fillMaxWidth().height(m.d(30,if(p.paper)48f else 22f)).pointerInput(minimum,maximum,inset){
            awaitEachGesture{
                val down=awaitFirstDown(requireUnconsumed=false)
                val slop=viewConfiguration.touchSlop
                var drag=false
                fun apply(x:Float){
                    val fraction=((x-inset)/(size.width-2*inset).coerceAtLeast(1f)).coerceIn(0f,1f)
                    if(maximum>minimum)latest(minimum+(maximum-minimum)*fraction)
                }
                while(true){
                    val event=awaitPointerEvent()
                    val change=event.changes.firstOrNull{it.id==down.id}?:break
                    if(event.changes.any{it.id!=down.id&&it.pressed})break
                    val x=abs(change.position.x-down.position.x);val y=abs(change.position.y-down.position.y)
                    if(!drag){if(change.isConsumed||y>slop&&y>=x)break;if(x>slop&&x>y)drag=true}
                    if(drag||!change.pressed){apply(change.position.x);change.consume()}
                    if(!change.pressed)break
                }
            }
        }){
            val y=size.height/2f;val start=inset;val end=(size.width-inset).coerceAtLeast(start)
            val knob=start+(end-start)*(if(maximum>minimum)((actual-minimum)/(maximum-minimum)).toFloat()else 0f)
            val thickness=m.d(if(gradient==null)5 else 13,2f).toPx()
            if(gradient!=null)drawLine(Brush.horizontalGradient(gradient,start,end),Offset(start,y),Offset(end,y),thickness,StrokeCap.Round)
            else {drawLine(p.track,Offset(start,y),Offset(end,y),thickness,StrokeCap.Round)
                drawLine(p.olive,Offset(start,y),Offset(knob,y),thickness,StrokeCap.Round)}
            drawCircle(Brush.verticalGradient(listOf(p.selectedTop,p.olive),y-inset,y+inset),inset,Offset(knob,y))
            drawCircle(p.gold,inset,Offset(knob,y),style=Stroke(m.d(1,0.8f).toPx()))
        }
    }
}

internal val advancedLayoutPages=setOf(AdvancedDrawingPage.Layers,AdvancedDrawingPage.Selection,AdvancedDrawingPage.Shapes,
    AdvancedDrawingPage.VectorPaths,AdvancedDrawingPage.Transform,AdvancedDrawingPage.Guides,AdvancedDrawingPage.CanvasPaper,
    AdvancedDrawingPage.Typography,AdvancedDrawingPage.Materials,AdvancedDrawingPage.Effects,AdvancedDrawingPage.Diagrams)
internal val LocalAdvancedWorkspaceLayout=compositionLocalOf<AdvancedWorkspaceLayout?>{null}


@Composable internal fun AdvancedStudioFrame(title:String,id:String,dark:Boolean,onClose:()->Unit,
    modifier:Modifier=Modifier,referenceWidth:Int=1672,modern:Boolean=false,actions:@Composable RowScope.(AdvancedStudioPalette,AdvancedStudioMeasure)->Unit={_,_->},
    footer:(@Composable (AdvancedStudioPalette,AdvancedStudioMeasure)->Unit)?=null,
    body:@Composable (AdvancedStudioPalette,AdvancedStudioMeasure)->Unit){
    val paper=LocalGrapseePaper.current&&id in setOf("brush-library","brush-editor","colour-studio","selection","shapes","vector-paths","transform","guides","canvas-paper","typography","materials","effects","diagrams","stylus","animation","import-export","presets")
    val p=if(paper)paperAdvancedDialogPalette(dark)else advancedStudioPalette(dark,modern)
    val background=if(paper)Brush.linearGradient(listOf(p.background,p.background))else Brush.verticalGradient(listOf(p.background,p.low))
    BoxWithConstraints(modifier.fillMaxSize().background(background).testTag("advanced-drawing-$id")){
        val m=AdvancedStudioMeasure((maxWidth.value/referenceWidth).coerceIn(.32f,1.25f),maxWidth,maxHeight,
            androidx.compose.ui.platform.LocalDensity.current.fontScale>1.2f)
        Column(Modifier.fillMaxSize().padding(horizontal=m.d(12,6f),vertical=m.d(6,3f)),verticalArrangement=Arrangement.spacedBy(m.gap)){
            Row(Modifier.fillMaxWidth().heightIn(min=m.d(78,40f)),verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.spacedBy(m.d(13,5f))){
                AdvIcon(p,m,StudioGlyph.Back,"Back to Drawing Studio","advanced-drawing-back",onClose,px=49)
                if(modern)StudioGlyphView(StudioGlyph.Leaf,p.olive,Modifier.size(m.d(50,28f)),ornament=false)
                else Image(painterResource(R.drawable.drawing_brand_leaf),null,Modifier.size(m.d(54,30f)),contentScale=ContentScale.Fit)
                Column(Modifier.widthIn(max=m.d(if(modern)250 else 190,90f))){
                    AdvText(if(modern)"Grapsee Drawing Studio" else "Grapsee Notes",p,m,23,strong=true,min=12f,maxLines=2)
                    if(!modern)AdvText("Drawing Studio",p,m,16,muted=true,min=9f)
                }
                Box(Modifier.height(m.d(41,22f)).width(1.dp).background(p.gold.copy(alpha=.75f)))
                AdvText(title,p,m,32,Modifier.weight(1f),strong=true,maxLines=2,min=15f)
                Row(Modifier.widthIn(max=m.width*.47f).horizontalScroll(rememberScrollState()),
                    horizontalArrangement=Arrangement.spacedBy(m.d(12,5f)),verticalAlignment=Alignment.CenterVertically){
                    actions(p,m)
                }
            }
            Box(Modifier.weight(1f).fillMaxWidth()){body(p,m)}
            if(LocalAdvancedWorkspaceLayout.current?.showBottomBar!=false)footer?.invoke(p,m)
        }
    }
}

/** A full-height scrollable information pane; scroll independently instead of
 * shrinking text and clipping controls when real device aspect/scale differs. */
@Composable internal fun AdvPane(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,modifier:Modifier=Modifier,
    scroll:Boolean=true,tag:String,content:@Composable ColumnScope.()->Unit){
    val layout=LocalAdvancedWorkspaceLayout.current
    // Layout presets hide actual optional side panels, never the main canvas
    // or the top workspace/back header. The panel tags identify their sides.
    val left=tag in setOf("advanced-vector-objects","advanced-material-categories","advanced-effects-library","advanced-diagram-tools","advanced-typography-tools","advanced-transform-modes","advanced-guide-mode-menu")
    if(layout!=null&&((left&&!layout.showLeftPanel)||(!left&&!layout.showRightPanel)))return
    Column(modifier.fillMaxHeight().advPanel(p,m.radius).padding(m.d(10,5f)).testTag(tag)
        .then(if(scroll)Modifier.verticalScroll(rememberScrollState())else Modifier),
        verticalArrangement=Arrangement.spacedBy(m.d(7,4f)),content=content)
}

@Composable internal fun AdvDialog(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,title:String,tag:String,
    onClose:()->Unit,content:@Composable ColumnScope.()->Unit){
    androidx.compose.ui.window.Dialog(onDismissRequest=onClose,properties=androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth=false)){
        Column(Modifier.widthIn(max=(m.width*.65f).coerceAtLeast(280.dp)).fillMaxWidth(.86f).heightIn(max=m.height*.88f)
            .advPanel(p,m.radius).padding(m.d(18,12f)).testTag(tag),verticalArrangement=Arrangement.spacedBy(m.gap)){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                AdvText(title,p,m,25,Modifier.weight(1f),strong=true,min=14f)
                AdvIcon(p,m,StudioGlyph.Close,"Close $title","$tag-close",onClose)
            }
            Column(Modifier.fillMaxWidth().weight(1f,fill=false).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.gap),content=content)
        }
    }
}
@Composable internal fun AdvCategoryRow(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,tag:String,onClick:()->Unit,
    glyph:StudioGlyph,selected:Boolean=false,count:Int?=null){
    Row(Modifier.fillMaxWidth().heightIn(min=m.d(39,if(p.paper)48f else 31f)).then(if(selected)Modifier.advPanel(p,m.d(15,7f),true)else Modifier)
        .testTag(tag).semantics{this.selected=selected}.clickable(role=Role.Button,onClick=onClick)
        .padding(horizontal=m.d(9,5f),vertical=m.d(3,2f)),verticalAlignment=Alignment.CenterVertically,
        horizontalArrangement=Arrangement.spacedBy(m.d(9,5f))){
        StudioGlyphView(glyph,if(selected)Color(0xfff9efce)else p.gold,Modifier.size(m.d(25,17f)))
        AdvText(label,p,m,17,Modifier.weight(1f),chosen=selected,maxLines=2)
        count?.let{AdvText(it.toString(),p,m,16,chosen=selected,serif=false)}
    }
}
@Composable internal fun AdvRail(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,items:List<AdvTab>,selected:String,onSelected:(String)->Unit,
    modifier:Modifier=Modifier,tag:String="advanced-rail"){
    if(LocalAdvancedWorkspaceLayout.current?.showLeftPanel==false)return
    Column(modifier.fillMaxHeight().advPanel(p,m.radius).padding(m.d(6,3f)).verticalScroll(rememberScrollState()).testTag(tag),
        verticalArrangement=Arrangement.spacedBy(m.d(7,4f)),horizontalAlignment=Alignment.CenterHorizontally){
        items.forEach{item->
            Column(Modifier.fillMaxWidth().heightIn(min=m.d(73,if(p.paper)48f else 35f))
                .then(if(item.id==selected)Modifier.advPanel(p,m.d(17,8f),true)else Modifier)
                .testTag("$tag-${item.id}").semantics{this.selected=item.id==selected}
                .clickable(role=Role.Button){onSelected(item.id)}.padding(vertical=m.d(8,3f)),
                horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                item.icon?.let{StudioGlyphView(it,if(item.id==selected)Color(0xfff9efce)else p.gold,Modifier.size(m.d(29,19f)))}
                AdvText(item.label,p,m,15,chosen=item.id==selected,center=true,maxLines=2,min=9f)
            }
        }
    }
}

@Composable internal fun AdvFavouriteIcon(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,description:String,tag:String,
    value:Boolean,onClick:()->Unit,modifier:Modifier=Modifier,outlinedButton:Boolean=false,px:Int=39){
    Box(modifier.size(m.d(px,if(p.paper)48f else 29f)).then(if(outlinedButton)Modifier.advPanel(p,99.dp)else Modifier)
        .testTag(tag).semantics{contentDescription=description;selected=value}.clickable(role=Role.Button,onClick=onClick),
        contentAlignment=Alignment.Center){
        Canvas(Modifier.size(m.d(25,17f))){
            val w=size.width;val h=size.height
            val heart=androidx.compose.ui.graphics.Path().apply{
                moveTo(w*.50f,h*.85f)
                cubicTo(w*.39f,h*.75f,w*.08f,h*.52f,w*.08f,h*.30f)
                cubicTo(w*.08f,h*.13f,w*.30f,h*.06f,w*.50f,h*.28f)
                cubicTo(w*.70f,h*.06f,w*.92f,h*.13f,w*.92f,h*.30f)
                cubicTo(w*.92f,h*.52f,w*.61f,h*.75f,w*.50f,h*.85f)
                close()
            }
            if(value)drawPath(heart,p.gold)
            else drawPath(heart,p.gold,style=Stroke(m.d(2,1.1f).toPx(),join=androidx.compose.ui.graphics.StrokeJoin.Round))
        }
    }
}
