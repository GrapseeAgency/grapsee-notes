package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Explicit design-system palette supplied by the handover (identical in
 * both themes). It is built-in, not a fabricated saved user palette. */
private const val paperNotebookPaletteId="builtin-paper-notebook"
internal val paperNotebookSwatches = AdvancedColourMath.libraryPalettes.single{it.id==paperNotebookPaletteId}.colors
private fun paperColour(hex:String,p:GrapseePaperPalette)=runCatching{Color(android.graphics.Color.parseColor(hex))}.getOrDefault(p.action)

@Composable internal fun PaperAdvancedColourWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPage:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,
    onFullControls:()->Unit,modifier:Modifier=Modifier){
    val p=GrapseePaperPalette(dark)
    val state=remember(engine,revision){engine.advancedColourState}
    val hex=remember(engine,revision){engine.brush.color}
    val rgb=AdvancedColourMath.fromHex(hex)?:AdvancedRgb(0,0,0)
    val converted=AdvancedColourMath.toHSB(hex)?:AdvancedHsb(0.0,0.0,0.0)
    var chosenHue by rememberSaveable(engine.document.id){mutableDoubleStateOf(converted.hue)}
    var rememberedSat by rememberSaveable(engine.document.id){mutableDoubleStateOf(converted.saturation)}
    LaunchedEffect(hex){
        if(converted.brightness>0.0){rememberedSat=converted.saturation;if(converted.saturation>0.0)chosenHue=converted.hue}
    }
    val hsb=AdvancedHsb(if(converted.saturation>0.0&&converted.brightness>0.0)converted.hue else chosenHue,
        if(converted.brightness>0.0)converted.saturation else rememberedSat,converted.brightness)
    var paletteId by rememberSaveable(engine.document.id){mutableStateOf(state.activePaletteId?:paperNotebookPaletteId)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var zoom by rememberSaveable{mutableFloatStateOf(1f)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var message by remember{mutableStateOf<String?>(null)}
    fun operation(block:()->Boolean):Boolean=try{
        engine.clearReportedError();val applied=block();onMutation()
        if(!applied)message=engine.lastError?:"Colour change not available."
        applied
    }catch(e:Exception){message=e.message?.take(120)?:"Colour change not available.";false}
    fun pick(value:String){AdvancedColourMath.canonical(value)?.let{operation{engine.setAdvancedForeground(it)}}}
    fun setHsb(h:Double,s:Double,v:Double){
        chosenHue=h;rememberedSat=s
        AdvancedColourMath.fromHSB(h,s,v)?.let(::pick)
    }
    val paletteChoices=state.savedPalettes+AdvancedColourMath.libraryPalettes
    val chosen=paletteChoices.firstOrNull{it.id==paletteId}
    val paletteColours=chosen?.colors?:paperNotebookSwatches
    val rail:(String)->Unit={id->when(id){
        "pan"->{focus=!focus;zoom=1f}
        "brush"->onPage(AdvancedDrawingPage.BrushLibrary)
        "eraser"->onPortraitTool("erase.hard")
        "workspaces"->{dialog="pages"}
        else->AdvancedDrawingPage.fromId(id)?.let(onPage)
    }}
    PaperAdvancedChrome("Colour studio",AdvancedDrawingPage.ColourStudio,dark,
        PaperAdvancedActions(onClose,{operation{engine.undo()}},{operation{engine.redo()}},engine.canUndo,engine.canRedo,
            zoom,{dialog="zoom"},{focus=!focus;zoom=1f},{onPage(AdvancedDrawingPage.Layers)},{onPage(AdvancedDrawingPage.ImportExport)},
            {dialog="pages"},onSave),modifier){palette,regular->
        PaperAdvancedPaletteSplit(palette,regular,"brush",rail,focused=focus,main={
            PaperColourMain(palette,hex,hsb,rgb,zoom,regular,::setHsb,::pick)
        },inspector={
            // At the regular native size, show all eighteen independent
            // colour targets and six recent colours. Keep optional/further
            // real rows scrollable. No control is visually or semantically
            // shrunk to simulate the narrower illustrated reference.
            val labelInset=if(regular)13.dp else 0.dp
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(horizontal=labelInset),verticalAlignment=Alignment.CenterVertically){
                PaperText("Palette",palette,16.5f,true,Modifier.weight(1f))
                PaperIconButton("Pipette","Pick colour from drawing",palette,Modifier.testTag("advanced-colour-eyedropper"),size=19.dp,tint=palette.action){onPortraitTool("color.pick")}
            }
            if(!regular)Spacer(Modifier.height(5.dp))
            Box(Modifier.fillMaxWidth().padding(horizontal=labelInset)){
                PaperAdvancedChoice(palette,"Saved sets",chosen?.id?:paperNotebookPaletteId,paletteChoices.distinctBy{it.id}.map{it.id to it.name},
                    "paper-colour-palette-choice"){id->if(operation{engine.applyAdvancedPalette(id)})paletteId=id}
            }
            if(!regular)Spacer(Modifier.height(8.dp))
            PaperColourSwatches(palette,paletteColours,hex,"paper-colour-palette",false,::pick)
            Spacer(Modifier.height(if(regular)2.dp else 15.dp))
            PaperText("Recent",palette,13f,true,Modifier.padding(horizontal=labelInset))
            if(!regular)Spacer(Modifier.height(9.dp))
            if(state.recentColors.isEmpty())PaperText("Your chosen colours appear here.",palette,12f,modifier=Modifier.padding(horizontal=labelInset),color=palette.secondary,maxLines=3)
            else PaperColourSwatches(palette,state.recentColors,hex,"advanced-colour-recent",true,::pick)
            message?.let{PaperText(it,palette,12f,modifier=Modifier.padding(horizontal=labelInset),color=palette.destructive,maxLines=3)}
        })
    }
    when(dialog){
        "pages"->PaperAdvancedWorkspaceMenu(p,AdvancedDrawingPage.ColourStudio,{dialog=null},onFullControls,onPage)
        "zoom"->PaperAdvancedZoomDialog(p,zoom,{zoom=it},{dialog=null})
    }
}
@Composable private fun PaperColourMain(p:GrapseePaperPalette,hex:String,hsb:AdvancedHsb,rgb:AdvancedRgb,zoom:Float,regular:Boolean,
    onHsb:(Double,Double,Double)->Unit,onHex:(String)->Unit){
    BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
        .clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("paper-colour-main")){
        val wide=maxWidth>=300.dp
        val numericWidth=(maxWidth*.30f).coerceAtLeast(112.dp)
        val availableHeight=maxHeight
        if(wide){
            Row(Modifier.fillMaxSize().padding(horizontal=if(regular)26.dp else 10.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(regular)20.dp else 8.dp)){
                Box(Modifier.weight(1f).fillMaxHeight(),contentAlignment=Alignment.Center){
                    PaperHsbWheel(p,hsb,hex,zoom,onHsb,Modifier.fillMaxWidth().aspectRatio(1f))
                }
                Column(Modifier.width(numericWidth).heightIn(max=availableHeight).verticalScroll(rememberScrollState()),
                    // Keep the exact real 48dp HEX/R/G/B fields in view on
                    // the reference landscape. Compact continues to scroll.
                    verticalArrangement=Arrangement.spacedBy(if(regular)0.dp else 5.dp)){
                    PaperColourNumeric(p,hex,rgb,regular,onHex)
                }
            }
        }else Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(8.dp),horizontalAlignment=Alignment.CenterHorizontally){
            PaperHsbWheel(p,hsb,hex,zoom,onHsb,Modifier.fillMaxWidth().aspectRatio(1f))
            PaperColourNumeric(p,hex,rgb,false,onHex)
        }
    }
}
@Composable private fun PaperColourNumeric(p:GrapseePaperPalette,hex:String,rgb:AdvancedRgb,regular:Boolean,onHex:(String)->Unit){
    Box(Modifier.fillMaxWidth().height(if(regular)75.dp else 56.dp).clip(RoundedCornerShape(12.dp)).background(paperColour(hex,p))
        .semantics{contentDescription="Current ink $hex"}.testTag("paper-colour-current-swatch"))
    Spacer(Modifier.height(if(regular)6.dp else 2.dp))
    PaperColourField(p,"Hex",hex,"advanced-colour-hex",KeyboardType.Ascii){value->AdvancedColourMath.canonical(value)?.let{onHex(it);true}?:false}
    HorizontalDivider(thickness=.7.dp,color=p.divider)
    PaperColourField(p,"R",rgb.red.toString(),"advanced-colour-r",KeyboardType.Number){value->value.toIntOrNull()?.let{AdvancedColourMath.fromRGB(it,rgb.green,rgb.blue)}?.let{onHex(it);true}?:false}
    PaperColourField(p,"G",rgb.green.toString(),"advanced-colour-g",KeyboardType.Number){value->value.toIntOrNull()?.let{AdvancedColourMath.fromRGB(rgb.red,it,rgb.blue)}?.let{onHex(it);true}?:false}
    PaperColourField(p,"B",rgb.blue.toString(),"advanced-colour-b",KeyboardType.Number){value->value.toIntOrNull()?.let{AdvancedColourMath.fromRGB(rgb.red,rgb.green,it)}?.let{onHex(it);true}?:false}
}
@Composable private fun PaperColourField(p:GrapseePaperPalette,label:String,value:String,tag:String,type:KeyboardType,commit:(String)->Boolean){
    var text by remember(value){mutableStateOf(value)}
    val focus=LocalFocusManager.current
    val keyboard=LocalSoftwareKeyboardController.current
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        PaperText(label,p,12.2f,color=p.secondary,modifier=Modifier.width(24.dp))
        BasicTextField(text,{text=it.take(10)},Modifier.weight(1f).heightIn(min=48.dp).testTag(tag),
            textStyle=GrapseePaperTypography.style(12.7f,true).copy(color=p.text,textAlign=TextAlign.End),singleLine=true,
            cursorBrush=SolidColor(p.action),keyboardOptions=KeyboardOptions(keyboardType=type,imeAction=ImeAction.Done),
            keyboardActions=KeyboardActions(onDone={if(!commit(text.trim()))text=value;focus.clearFocus();keyboard?.hide()}),
            decorationBox={inner->Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.CenterEnd){inner()}})
    }
}
@Composable private fun PaperColourSwatches(p:GrapseePaperPalette,colors:List<String>,hex:String,tag:String,recent:Boolean,onPick:(String)->Unit){
    // 30px reference swatches are optically isolated within non-overlapping
    // 48dp targets. Scroll horizontally on compact inspectors rather than
    // making overlapping targets or dropping actual palette colours.
    Column(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).testTag(tag)){
        val chunks=if(recent)listOf(colors)else colors.chunked(6)
        var index=0
        chunks.forEach{row->
            Row(horizontalArrangement=Arrangement.spacedBy(0.dp),verticalAlignment=Alignment.CenterVertically){
                row.forEach{c->
                    val chosen=c.equals(hex,true)
                    val i=index++
                    Box(Modifier.size(48.dp).testTag("$tag-$i").semantics{contentDescription="Choose $c";selected=chosen}
                        .clickable(role=Role.Button){onPick(c)},contentAlignment=Alignment.Center){
                        Box(Modifier.size(if(recent)34.dp else 30.dp,if(recent)34.dp else 29.dp).then(if(chosen)Modifier.border(1.5.dp,p.action,if(recent)CircleShape else RoundedCornerShape(8.dp)).padding(3.dp)else Modifier)
                            .clip(if(recent)CircleShape else RoundedCornerShape(7.dp)).background(paperColour(c,p)),contentAlignment=Alignment.Center){
                            if(chosen)GrapseePaperIcon("Check",null,Modifier.size(15.dp),tint=Color.White)
                        }
                    }
                }
            }
        }
    }
}
// The ring is a hue-only navigational spectrum: its measured Paper
// pigment saturation/brightness are independent of the selected actual ink.
internal fun paperHueWheelPigment(hue:Double):String=
    requireNotNull(AdvancedColourMath.fromHSB(hue,167.0/241.0,241.0/255.0))

private fun paperHue(point:Offset,center:Offset)=((atan2((point.y-center.y).toDouble(),(point.x-center.x).toDouble())*180.0/PI)+360.0)%360.0
@Composable private fun PaperHsbWheel(p:GrapseePaperPalette,hsb:AdvancedHsb,hex:String,zoom:Float,onChange:(Double,Double,Double)->Unit,modifier:Modifier){
    val latest by rememberUpdatedState(hsb)
    val update by rememberUpdatedState(onChange)
    Canvas(modifier.clip(RoundedCornerShape(5.dp)).testTag("advanced-colour-wheel").semantics{
        contentDescription="Interactive HSV colour wheel, hue ${hsb.hue.roundToInt()} degrees, saturation ${(hsb.saturation*100).roundToInt()}%, brightness ${(hsb.brightness*100).roundToInt()}%"
    }.pointerInput(zoom){
        awaitEachGesture{
            val down=awaitFirstDown(requireUnconsumed=false)
            val center=Offset(size.width/2f,size.height/2f)
            val rad=minOf(size.width,size.height)*.46f*zoom.coerceIn(.25f,4f)
            val thickness=rad*.18f
            val sv=rad*.55f
            val delta=down.position-center
            val distance=sqrt(delta.x*delta.x+delta.y*delta.y)
            val ring=distance in (rad-thickness-8.dp.toPx()).coerceAtLeast(0f)..(rad+8.dp.toPx())
            val square=!ring&&kotlin.math.abs(delta.x)<=sv+5.dp.toPx()&&kotlin.math.abs(delta.y)<=sv+5.dp.toPx()
            if(!ring&&!square)return@awaitEachGesture
            fun apply(at:Offset){
                if(ring)update(paperHue(at,center),latest.saturation,latest.brightness)
                else update(latest.hue,((at.x-center.x+sv)/(sv*2)).toDouble().coerceIn(0.0,1.0),
                    (1-(at.y-center.y+sv)/(sv*2)).toDouble().coerceIn(0.0,1.0))
            }
            apply(down.position);down.consume()
            while(true){
                val event=awaitPointerEvent();val touch=event.changes.firstOrNull{it.id==down.id}?:break
                if(!touch.pressed||event.changes.any{it.id!=down.id&&it.pressed})break
                apply(touch.position);touch.consume()
            }
        }
    }){
        val r=size.minDimension*.46f*zoom.coerceIn(.25f,4f)
        val thickness=r*.18f
        drawCircle(Brush.sweepGradient((0..6).map{paperColour(paperHueWheelPigment(it*60.0),p)},center),r-thickness/2,
            center,style=Stroke(thickness))
        val s=r*.55f
        val top=Offset(center.x-s,center.y-s)
        val rectSize=Size(2*s,2*s)
        val hue=paperColour(AdvancedColourMath.fromHSB(hsb.hue,1.0,1.0)?:"#FF0000",p)
        val radius=CornerRadius(6.dp.toPx())
        drawRoundRect(Brush.horizontalGradient(listOf(Color.White,hue),top.x,top.x+2*s),top,rectSize,radius)
        drawRoundRect(Brush.verticalGradient(listOf(Color.Transparent,Color.Black),top.y,top.y+2*s),top,rectSize,radius)
        val a=hsb.hue/180*PI
        val h=Offset(center.x+cos(a).toFloat()*(r-thickness/2),center.y+sin(a).toFloat()*(r-thickness/2))
        val sv=Offset(top.x+hsb.saturation.toFloat()*2*s,top.y+(1-hsb.brightness.toFloat())*2*s)
        val marker=7.dp.toPx()
        for((point,color)in listOf(h to paperColour(paperHueWheelPigment(hsb.hue),p),sv to paperColour(hex,p))){
            drawCircle(color,marker,point)
            drawCircle(Color.White,marker,point,style=Stroke(2.dp.toPx()))
            drawCircle(p.text,marker+1.dp.toPx(),point,style=Stroke(.5.dp.toPx()))
        }
    }
}
