package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

private fun actualColour(hex:String)=runCatching{Color(android.graphics.Color.parseColor(hex))}.getOrDefault(Color.Black)
private fun colourLabel(hex:String)=hex.uppercase(java.util.Locale.ROOT)
private val hueStrip=listOf(Color.Red,Color.Yellow,Color.Green,Color.Cyan,Color.Blue,Color.Magenta,Color.Red)
private fun angleHue(x:Float,y:Float)=((360.0-atan2(y.toDouble(),x.toDouble())*180.0/PI)%360+360)%360
private data class ColourTriangle(val hue:Offset,val white:Offset,val black:Offset)
private fun colourTriangle(c:Offset,r:Float):ColourTriangle{
    fun pt(deg:Double)=Offset(c.x+cos(deg*PI/180).toFloat()*r,c.y+sin(deg*PI/180).toFloat()*r)
    return ColourTriangle(pt(20.0),pt(-100.0),pt(140.0))
}
private fun triangleWeights(p:Offset,t:ColourTriangle):Triple<Float,Float,Float>?{
    val d=(t.white.y-t.black.y)*(t.hue.x-t.black.x)+(t.black.x-t.white.x)*(t.hue.y-t.black.y)
    if(kotlin.math.abs(d)<.001f)return null
    val h=((t.white.y-t.black.y)*(p.x-t.black.x)+(t.black.x-t.white.x)*(p.y-t.black.y))/d
    val w=((t.black.y-t.hue.y)*(p.x-t.black.x)+(t.hue.x-t.black.x)*(p.y-t.black.y))/d
    val b=1f-h-w
    return Triple(h,w,b)
}
@Composable private fun AdvHsbWheel(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,hsb:AdvancedHsb,hex:String,onChange:(Double,Double,Double)->Unit,
    modifier:Modifier=Modifier){
    val latestHsb by rememberUpdatedState(hsb)
    val update by rememberUpdatedState(onChange)
    Canvas(modifier.testTag("advanced-colour-wheel").semantics{
        contentDescription="Interactive colour wheel, hue ${hsb.hue.roundToInt()} degrees, saturation ${(hsb.saturation*100).roundToInt()} percent, brightness ${(hsb.brightness*100).roundToInt()} percent"
    }.pointerInput(Unit){
        awaitEachGesture{
            val down=awaitFirstDown(requireUnconsumed=false)
            val center=Offset(size.width/2f,size.height/2f)
            val r=minOf(size.width,size.height)*.47f
            val thickness=r*.25f
            val t=colourTriangle(center,(r-thickness)*.94f)
            val initial=down.position-center
            val distance=sqrt(initial.x*initial.x+initial.y*initial.y)
            val hueMode=distance>=r-thickness*1.1f&&distance<=r+thickness*.4f
            val triangleMode=!hueMode&&triangleWeights(down.position,t)?.let{(a,b,c)->a>=-.10f&&b>=-.10f&&c>=-.10f}==true
            if(!hueMode&&!triangleMode)return@awaitEachGesture
            fun apply(pt:Offset){
                if(hueMode){val v=pt-center;update(angleHue(v.x,v.y),latestHsb.saturation,latestHsb.brightness)}
                else{
                    val weights=triangleWeights(pt,t)?:return
                    val a=weights.first.coerceAtLeast(0f);val b=weights.second.coerceAtLeast(0f);val c=weights.third.coerceAtLeast(0f)
                    val sum=(a+b+c).coerceAtLeast(.0001f);val brightness=((a+b)/sum).coerceIn(0f,1f)
                    val sat=if(a+b<.0001f)0f else a/(a+b)
                    update(latestHsb.hue,sat.toDouble().coerceIn(0.0,1.0),brightness.toDouble())
                }
            }
            apply(down.position);down.consume()
            while(true){val event=awaitPointerEvent();val point=event.changes.firstOrNull{it.id==down.id}?:break
                if(!point.pressed)break
                if(event.changes.any{it.id!=down.id&&it.pressed})break
                apply(point.position);point.consume()
            }
        }
    }){
        val r=size.minDimension*.47f;val thickness=r*.25f
        drawCircle(Brush.sweepGradient(listOf(Color.Red,Color.Magenta,Color.Blue,Color.Cyan,Color.Green,Color.Yellow,Color.Red),center),
            r-thickness*.5f,center,style=Stroke(thickness))
        val inner=(r-thickness)*.94f
        val t=colourTriangle(center,inner)
        val hueHex=AdvancedColourMath.fromHSB(hsb.hue,1.0,1.0)?:"#FF0000"
        // Android's colored triangle mesh is genuine barycentric RGB; the
        // pointer calculation above uses the identical weights (H/S/B).
        drawIntoCanvas{canvas->
            canvas.nativeCanvas.drawVertices(android.graphics.Canvas.VertexMode.TRIANGLES,6,
                floatArrayOf(t.hue.x,t.hue.y,t.white.x,t.white.y,t.black.x,t.black.y),0,null,0,
                intArrayOf(android.graphics.Color.parseColor(hueHex),android.graphics.Color.WHITE,android.graphics.Color.BLACK),0,
                null,0,0,android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG))
        }
        val angle=-hsb.hue*PI/180.0;val hueCenter=Offset(center.x+cos(angle).toFloat()*(r-thickness/2),
            center.y+sin(angle).toFloat()*(r-thickness/2))
        val markRadius=m.d(17,8f).toPx()
        drawCircle(actualColour(hueHex),markRadius,hueCenter)
        drawCircle(Color(0xfff6ecd7),markRadius,hueCenter,style=Stroke(m.d(3,1.6f).toPx()))
        val v=hsb.brightness.toFloat();val s=hsb.saturation.toFloat()
        val point=t.hue*(v*s)+t.white*(v*(1-s))+t.black*(1-v)
        drawCircle(actualColour(hex),markRadius*.84f,point)
        drawCircle(Color(0xfff7ead1),markRadius*.84f,point,style=Stroke(m.d(3,1.6f).toPx()))
    }
}
@Composable private fun ColourSwatch(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,hex:String,tag:String,onClick:()->Unit,modifier:Modifier=Modifier,
    selected:Boolean=false,description:String="Choose colour ${colourLabel(hex)}"){
    Box(modifier.heightIn(min=m.d(39,29f)).advPanel(p,m.d(11,6f),selected).padding(m.d(2,1f))
        .clip(RoundedCornerShape(m.d(9,5f))).background(actualColour(hex)).testTag(tag)
        .semantics{contentDescription=description;this.selected=selected}.clickable(role=Role.Button,onClick=onClick))
}
@Composable private fun ColourSwatchLine(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,colours:List<String>,tag:String,current:String,
    onPick:(String)->Unit,onSave:(()->Unit)?=null){
    Row(Modifier.fillMaxWidth().advPanel(p,m.d(13,7f)).padding(m.d(6,3f)),
        horizontalArrangement=Arrangement.spacedBy(m.d(4,2f)),verticalAlignment=Alignment.CenterVertically){
        colours.forEachIndexed{i,hex->ColourSwatch(p,m,hex,"$tag-$i",{onPick(hex)},Modifier.weight(1f),current.equals(hex,true))}
        onSave?.let{AdvFavouriteIcon(p,m,"Save palette","$tag-save",false,it,px=45)}
    }
}
internal fun advancedPageGlyph(page:AdvancedDrawingPage)=when(page){
    AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor->StudioGlyph.Brush
    AdvancedDrawingPage.ColourStudio->StudioGlyph.Colour
    AdvancedDrawingPage.Layers->StudioGlyph.Layers
    AdvancedDrawingPage.Selection->StudioGlyph.Select
    AdvancedDrawingPage.Shapes->StudioGlyph.Shapes
    AdvancedDrawingPage.VectorPaths->StudioGlyph.Vector
    AdvancedDrawingPage.Transform->StudioGlyph.Transform
    AdvancedDrawingPage.Guides->StudioGlyph.Guides
    AdvancedDrawingPage.CanvasPaper->StudioGlyph.Paper
    AdvancedDrawingPage.Typography->StudioGlyph.Text
    AdvancedDrawingPage.Materials->StudioGlyph.Texture
    AdvancedDrawingPage.Effects->StudioGlyph.Effects
    AdvancedDrawingPage.Diagrams->StudioGlyph.Diagram
    AdvancedDrawingPage.Stylus->StudioGlyph.Pencil
    AdvancedDrawingPage.Animation->StudioGlyph.Animation
    AdvancedDrawingPage.ImportExport->StudioGlyph.Export
    AdvancedDrawingPage.Presets->StudioGlyph.Settings
}
@Composable internal fun AdvancedColourWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSaveDrawing:()->Unit,modifier:Modifier=Modifier){
    @Suppress("UNUSED_VARIABLE")val watched=revision
    val state=engine.document.advancedColourState?:AdvancedColourState()
    val foreground=engine.brush.color
    val background=engine.document.secondaryColor
    val opacity=engine.brush.opacity
    var target by rememberSaveable{mutableStateOf("foreground")}
    var tab by rememberSaveable{mutableStateOf("harmony")}
    var numericMode by rememberSaveable{mutableStateOf("hsb")}
    var harmonyMode by rememberSaveable{mutableStateOf("analogous")}
    var harmonyVariant by rememberSaveable{mutableIntStateOf(0)}
    var generatorStyle by rememberSaveable{mutableStateOf("warm-countryside")}
    var generatorVariant by rememberSaveable{mutableIntStateOf(0)}
    var expand by rememberSaveable{mutableStateOf(false)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var paletteName by rememberSaveable{mutableStateOf("")}
    var toSave by remember{mutableStateOf<List<String>>(emptyList())}
    var message by remember{mutableStateOf<String?>(null)}
    val extractionScope=rememberCoroutineScope()
    var extracted by remember{mutableStateOf<List<String>>(emptyList())}
    var extractionCount by rememberSaveable{mutableIntStateOf(5)}
    var includePaper by rememberSaveable{mutableStateOf(false)}
    var extracting by remember{mutableStateOf(false)}
    fun extractArtwork(){
        if(extracting)return
        val original=engine.document;val render=if(includePaper)original else original.copy(transparentPaper=true)
        val wanted=extractionCount;val paper=includePaper;extracting=true;extracted=emptyList()
        extractionScope.launch{
            try{
                val colors=withContext(Dispatchers.Default){
                    val bitmap=DrawingRaster.render(render,maxDimension=512)
                    try{val pixels=IntArray(bitmap.width*bitmap.height);bitmap.getPixels(pixels,0,bitmap.width,0,0,bitmap.width,bitmap.height)
                        AdvancedArtworkPalette.extract(pixels,bitmap.width,bitmap.height,wanted)
                    }finally{bitmap.recycle()}
                }
                val current=engine.document
                if(current.id!=original.id||current.width!=original.width||current.height!=original.height||current.activeFrame!=original.activeFrame||current.background!=original.background||current.transparentPaper!=original.transparentPaper||current.paperTexture!=original.paperTexture||current.advancedPaperSurface!=original.advancedPaperSurface||extractionCount!=wanted||includePaper!=paper){message="Artwork or extraction settings changed; extract again."}
                else{extracted=colors;message=if(colors.isEmpty())"No visible artwork colors. Draw something or include paper." else "Extracted ${colors.size} actual colors from the current artwork preview."}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?:"Could not extract artwork colors."}
            finally{extracting=false}
        }
    }
    var manualHex by remember(target,foreground,background){mutableStateOf(if(target=="foreground")foreground else background)}
    val selectedHex=if(target=="foreground")foreground else background
    val resolvedHsb=AdvancedColourMath.toHSB(selectedHex)?:AdvancedHsb(0.0,0.0,0.0)
    var rememberedHue by rememberSaveable(target){mutableDoubleStateOf(resolvedHsb.hue)}
    var rememberedSaturation by rememberSaveable(target){mutableDoubleStateOf(resolvedHsb.saturation)}
    LaunchedEffect(selectedHex,target){
        if(resolvedHsb.brightness>0.0){
            rememberedSaturation=resolvedHsb.saturation
            if(resolvedHsb.saturation>0.0)rememberedHue=resolvedHsb.hue
        }
    }
    // Hue remains editable even with a temporarily achromatic/black value.
    // Otherwise converting #000000 to HSB erases the user's intended hue.
    val hsb=AdvancedHsb(if(resolvedHsb.saturation>0&&resolvedHsb.brightness>0)resolvedHsb.hue else rememberedHue,
        if(resolvedHsb.brightness>0)resolvedHsb.saturation else rememberedSaturation,resolvedHsb.brightness)
    val rgb=AdvancedColourMath.fromHex(selectedHex)?:AdvancedRgb(0,0,0)
    val clipboard=LocalClipboardManager.current
    fun operation(action:()->Boolean):Boolean{
        return try{engine.clearReportedError();val ok=action();onMutation();if(!ok)message=engine.lastError?:"Colour change could not be applied.";ok}
        catch(e:Exception){message=e.message?.take(150)?:"Colour change could not be applied.";false}
    }
    fun applyColour(hex:String){
        if(target=="foreground")operation{engine.setAdvancedForeground(hex,engine.brush.opacity)}
        else operation{engine.setAdvancedBackgroundColor(hex)}
    }
    fun applyHsb(h:Double,s:Double,b:Double){rememberedHue=h;rememberedSaturation=s;AdvancedColourMath.fromHSB(h,s,b)?.let(::applyColour)}
    fun applyRgb(r:Int,g:Int,b:Int){AdvancedColourMath.fromRGB(r,g,b)?.let(::applyColour)}
    fun pickForeground(hex:String){target="foreground";operation{engine.setAdvancedForeground(hex,engine.brush.opacity)}}
    fun savePalette(colours:List<String>){
        val distinct=colours.distinct()
        if(distinct.size !in 2..12){message="Choose between 2 and 12 different colours for a palette.";return}
        toSave=distinct;paletteName="";dialog="save-palette"
    }
    fun route(id:String){
        when(id){
            "canvas"->onClose()
            "brushes"->onPageChange(AdvancedDrawingPage.BrushLibrary)
            "layers"->onPageChange(AdvancedDrawingPage.Layers)
            "colour"->{target="foreground";tab="harmony"}
            "palettes"->tab="palette"
            "shapes"->onPageChange(AdvancedDrawingPage.Shapes)
            "selection"->onPageChange(AdvancedDrawingPage.Selection)
            "transform"->onPageChange(AdvancedDrawingPage.Transform)
            "guides"->onPageChange(AdvancedDrawingPage.Guides)
            "text"->onPageChange(AdvancedDrawingPage.Typography)
            "effects"->onPageChange(AdvancedDrawingPage.Effects)
            else->dialog="more"
        }
    }
    val harmony=AdvancedColourMath.harmony(foreground,harmonyMode,harmonyVariant)
    val generated=AdvancedColourMath.generatedPalette(foreground,generatorStyle,generatorVariant)
    val generatedTwo=AdvancedColourMath.generatedPalette(foreground,generatorStyle,(generatorVariant+1)%5)
    AdvancedStudioFrame("Colour Studio","colour-studio",dark,onClose,modifier,referenceWidth=1448,
        actions={p,m->
            AdvIcon(p,m,StudioGlyph.Dropper,"Sample colour on actual canvas","advanced-colour-eyedropper",{onPortraitTool("color.pick")})
            AdvIcon(p,m,StudioGlyph.Clock,"Recent colours","advanced-colour-recent-button",{dialog="recent"})
            AdvIcon(p,m,StudioGlyph.More,"Colour options","advanced-colour-more",{dialog="more"})
        }
    ){p,m->
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            Box(Modifier.weight(.116f).fillMaxHeight()){
                Column(Modifier.fillMaxSize().advPanel(p,m.radius).padding(m.d(5,3f)),verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())){
                        listOf(AdvTab("canvas","Canvas",StudioGlyph.Pencil),AdvTab("brushes","Brushes",StudioGlyph.Brush),
                            AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("colour","Colour",StudioGlyph.Colour),AdvTab("palettes","Palettes",StudioGlyph.Grid),
                            AdvTab("shapes","Shapes",StudioGlyph.Shapes),AdvTab("selection","Selection",StudioGlyph.Select),
                            AdvTab("transform","Transform",StudioGlyph.Transform),AdvTab("guides","Guides",StudioGlyph.Guides),
                            AdvTab("text","Text",StudioGlyph.Text),AdvTab("effects","Effects",StudioGlyph.Effects),AdvTab("more","More",StudioGlyph.More)).forEach{item->
                            AdvCategoryRow(p,m,item.label,"advanced-colour-rail-${item.id}",{route(item.id)},requireNotNull(item.icon),
                                if(tab=="palette")item.id=="palettes"else item.id=="colour")
                        }
                    }
                    if(m.height>330.dp&&p.dark)Image(painterResource(R.drawable.drawing_branches_left),null,Modifier.fillMaxWidth().height(m.d(115,45f)),contentScale=ContentScale.Fit)
                }
            }
            AdvPane(p,m,Modifier.weight(if(expand).884f else .445f),scroll=false,tag="advanced-colour-wheel-pane"){
                Row(Modifier.fillMaxWidth().weight(.60f),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    Column(Modifier.weight(.72f).fillMaxHeight()){
                        Row(Modifier.fillMaxWidth()){
                            AdvIcon(p,m,StudioGlyph.Dropper,"Eyedropper: pick canvas pixels","advanced-colour-canvas-pick",{onPortraitTool("color.pick")})
                            Spacer(Modifier.weight(1f))
                            AdvIcon(p,m,StudioGlyph.Fit,if(expand)"Restore panel"else"Expand colour wheel","advanced-colour-expand",{expand=!expand},expand)
                        }
                        AdvHsbWheel(p,m,hsb,selectedHex,::applyHsb,Modifier.weight(1f).fillMaxWidth())
                    }
                    Column(Modifier.weight(.28f).fillMaxHeight(),horizontalAlignment=Alignment.CenterHorizontally,
                        verticalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvText("Foreground",p,m,18,strong=true,center=true)
                        ColourSwatch(p,m,foreground,"advanced-colour-foreground",{target="foreground"},
                            Modifier.fillMaxWidth(.78f).aspectRatio(1f),target=="foreground","Edit foreground colour")
                        AdvIcon(p,m,StudioGlyph.Flip,"Swap foreground and background","advanced-colour-swap",{operation{engine.swapAdvancedColours()}})
                        AdvText("Background",p,m,18,strong=true,center=true)
                        ColourSwatch(p,m,background,"advanced-colour-background",{target="background"},
                            Modifier.fillMaxWidth(.78f).aspectRatio(1f),target=="background","Edit background colour")
                    }
                }
                Row(Modifier.fillMaxWidth().weight(.40f),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    Column(Modifier.weight(.64f).fillMaxHeight().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.d(9,4f))){
                        val pure=actualColour(AdvancedColourMath.fromHSB(hsb.hue,1.0,1.0)?:"#FF0000")
                        val full=actualColour(AdvancedColourMath.fromHSB(hsb.hue,hsb.saturation,1.0)?:"#FFFFFF")
                        AdvSlider(p,m,"Hue","advanced-colour-hue",hsb.hue,0.0..359.999,{applyHsb(it,hsb.saturation,hsb.brightness)},
                            format={"${it.roundToInt()}°"},gradient=hueStrip)
                        AdvSlider(p,m,"Saturation","advanced-colour-saturation",hsb.saturation,0.0..1.0,{applyHsb(hsb.hue,it,hsb.brightness)},
                            gradient=listOf(actualColour(AdvancedColourMath.fromHSB(hsb.hue,0.0,hsb.brightness)?:"#FFFFFF"),pure))
                        AdvSlider(p,m,"Brightness","advanced-colour-brightness",hsb.brightness,0.0..1.0,{applyHsb(hsb.hue,hsb.saturation,it)},
                            gradient=listOf(Color.Black,full))
                        AdvSlider(p,m,"Opacity","advanced-colour-opacity",opacity,0.0..1.0,{operation{engine.setAdvancedForeground(engine.brush.color,it)}},
                            gradient=listOf(actualColour(foreground).copy(alpha=0f),actualColour(foreground)))
                    }
                    Column(Modifier.weight(.36f).fillMaxHeight().advPanel(p,m.d(20,10f)).padding(m.gap).verticalScroll(rememberScrollState()),
                        verticalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvTabs(p,m,listOf(AdvTab("rgb","RGB"),AdvTab("hsb","HSB"),AdvTab("hex","HEX")),numericMode,"advanced-colour-number-mode",{numericMode=it},Modifier.fillMaxWidth())
                        when(numericMode){
                            "hsb"->{
                                ColourNumeric(p,m,"H",hsb.hue,0.0..359.999,"advanced-colour-h",{applyHsb(it,hsb.saturation,hsb.brightness)})
                                ColourNumeric(p,m,"S",hsb.saturation*100,0.0..100.0,"advanced-colour-s",{applyHsb(hsb.hue,it/100,hsb.brightness)})
                                ColourNumeric(p,m,"B",hsb.brightness*100,0.0..100.0,"advanced-colour-b",{applyHsb(hsb.hue,hsb.saturation,it/100)})
                            }
                            "rgb"->{
                                ColourNumeric(p,m,"R",rgb.red.toDouble(),0.0..255.0,"advanced-colour-r",{applyRgb(it.roundToInt(),rgb.green,rgb.blue)})
                                ColourNumeric(p,m,"G",rgb.green.toDouble(),0.0..255.0,"advanced-colour-g",{applyRgb(rgb.red,it.roundToInt(),rgb.blue)})
                                ColourNumeric(p,m,"B",rgb.blue.toDouble(),0.0..255.0,"advanced-colour-rgb-b",{applyRgb(rgb.red,rgb.green,it.roundToInt())})
                            }
                        }
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                            AdvField(p,m,manualHex,{manualHex=it.take(7)},"advanced-colour-hex",Modifier.weight(1f),"#RRGGBB"){
                                val v=manualHex.trim().let{if(it.startsWith("#"))it else "#$it"}
                                val parsed=AdvancedColourMath.fromHex(v)
                                if(parsed!=null)AdvancedColourMath.fromRGB(parsed.red,parsed.green,parsed.blue)?.let(::applyColour)
                                else{message="Enter six hexadecimal digits";manualHex=selectedHex}
                            }
                            AdvIcon(p,m,StudioGlyph.Duplicate,"Copy ${colourLabel(selectedHex)}","advanced-colour-copy",{clipboard.setText(AnnotatedString(colourLabel(selectedHex)));message="Colour copied"},px=43)
                        }
                        if(numericMode=="hex")AdvButton(p,m,"Apply HEX","advanced-colour-hex-apply",{
                            val v=manualHex.trim().let{if(it.startsWith("#"))it else "#$it"}
                            val parsed=AdvancedColourMath.fromHex(v)
                            if(parsed==null)message="Enter six hexadecimal digits"else AdvancedColourMath.fromRGB(parsed.red,parsed.green,parsed.blue)?.let(::applyColour)
                        },Modifier.fillMaxWidth(),StudioGlyph.Check,true)
                    }
                }
            }
            if(!expand)AdvPane(p,m,Modifier.weight(.425f),tag="advanced-colour-palettes-pane"){
                AdvTabs(p,m,listOf(AdvTab("harmony","Harmony",StudioGlyph.Effects),AdvTab("palette","Palette",StudioGlyph.Grid),
                    AdvTab("library","Library",StudioGlyph.Paper),AdvTab("saved","Saved",StudioGlyph.Star)),tab,
                    "advanced-colour-tab",{tab=it},Modifier.fillMaxWidth())
                when(tab){
                    "harmony"->{
                        AdvSectionTitle(p,m,"Harmonious Palettes",glyph=StudioGlyph.Leaf)
                        AdvTabs(p,m,AdvancedColourMath.harmonyModes.map{AdvTab(it,it.replaceFirstChar(Char::uppercase))},harmonyMode,
                            "advanced-colour-harmony-mode",{harmonyMode=it;harmonyVariant=0},Modifier.fillMaxWidth(),scrollable=true)
                        ColourSwatchLine(p,m,harmony,"advanced-colour-harmony",foreground,::pickForeground){savePalette(harmony)}
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.Center){
                            repeat(5){index->
                                Box(Modifier.size(m.d(20,14f)).testTag("advanced-colour-harmony-variant-$index")
                                    .semantics{contentDescription="Harmony variation ${index+1}";selected=harmonyVariant==index}
                                    .clickable(role=Role.Button){harmonyVariant=index},contentAlignment=Alignment.Center){
                                    Box(Modifier.size(m.d(7,4f)).clip(RoundedCornerShape(50)).background(if(harmonyVariant==index)p.gold else p.edge))
                                }
                            }
                        }
                        AdvSectionTitle(p,m,"Palette Generator",glyph=StudioGlyph.Leaf)
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
                            AdvIcon(p,m,StudioGlyph.Sliders,"Generator style","advanced-colour-generator-style",{dialog="generator-style"})
                            AdvButton(p,m,generatorStyle.split("-").joinToString(" "){it.replaceFirstChar(Char::uppercase)},"advanced-colour-generator-style-picker",{dialog="generator-style"},Modifier.weight(1f),StudioGlyph.Down)
                            AdvButton(p,m,"Generate","advanced-colour-generate",{generatorVariant=(generatorVariant+1)%5},glyph=StudioGlyph.Effects,chosen=true)
                        }
                        ColourSwatchLine(p,m,generated,"advanced-generated-palette-a",foreground,::pickForeground){savePalette(generated)}
                        ColourSwatchLine(p,m,generatedTwo,"advanced-generated-palette-b",foreground,::pickForeground){savePalette(generatedTwo)}
                        AdvSectionTitle(p,m,"Saved Palettes",glyph=StudioGlyph.Layers,supplement=state.savedPalettes.size.toString())
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            state.savedPalettes.take(3).forEach{palette->PaletteCard(p,m,palette,Modifier.width(m.d(188,100f)),foreground,::pickForeground,
                                {operation{engine.applyAdvancedPalette(palette.id)}},{operation{engine.removeAdvancedPalette(palette.id)}})}
                            if(state.savedPalettes.isEmpty())AdvText("Your saved palettes appear here",p,m,17,muted=true,maxLines=2)
                            if(state.savedPalettes.size>3)AdvButton(p,m,"View All","advanced-colour-saved-all",{tab="saved"},glyph=StudioGlyph.Chevron)
                        }
                    }
                    "palette"->{
                        AdvSectionTitle(p,m,"Current palette",glyph=StudioGlyph.Grid)
                        val swatches=engine.document.swatches.orEmpty()
                        if(swatches.isEmpty())AdvText("Add colours while you work. Your custom swatches stay in this drawing.",p,m,17,muted=true,maxLines=3)
                        swatches.chunked(5).forEachIndexed{row,values->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            values.forEachIndexed{index,hex->Column(Modifier.weight(1f)){
                                ColourSwatch(p,m,hex,"advanced-colour-custom-${row*5+index}",{pickForeground(hex)},Modifier.fillMaxWidth(),foreground==hex)
                                AdvIcon(p,m,StudioGlyph.Trash,"Remove swatch $hex","advanced-colour-custom-remove-${row*5+index}",{operation{engine.removeSwatch(hex)}},px=35)
                            }};repeat(5-values.size){Spacer(Modifier.weight(1f))}
                        }}
                        AdvButton(p,m,"Add foreground colour","advanced-colour-swatch-add",{operation{engine.addSwatch(engine.brush.color)}},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                        AdvButton(p,m,"Save custom palette","advanced-colour-custom-save",{savePalette(swatches)},Modifier.fillMaxWidth(),StudioGlyph.Star,enabled=swatches.isNotEmpty())
                        AdvSectionTitle(p,m,"From artwork",glyph=StudioGlyph.Dropper)
                        AdvText("Extract real visible colors from a 512px preview of this frame. Your original artwork stays unchanged.",p,m,16,muted=true,maxLines=3)
                        AdvTabs(p,m,listOf(5,8,12).map{AdvTab(it.toString(),it.toString())},extractionCount.toString(),"advanced-colour-extraction-count",{extractionCount=it.toInt();extracted=emptyList()},Modifier.fillMaxWidth())
                        AdvToggle(p,m,"Include paper","advanced-colour-extraction-paper",includePaper){includePaper=it;extracted=emptyList()}
                        AdvButton(p,m,if(extracting)"Extracting…"else "Extract artwork palette","advanced-colour-extract-artwork",{extractArtwork()},Modifier.fillMaxWidth(),StudioGlyph.Dropper,true,enabled=!extracting)
                        extracted.chunked(6).forEachIndexed{row,colors->ColourSwatchLine(p,m,colors,"advanced-colour-extracted-$row",foreground,::pickForeground,null)}
                        if(extracted.isNotEmpty())AdvButton(p,m,"Save extracted palette","advanced-colour-extracted-save",{savePalette(extracted)},Modifier.fillMaxWidth(),StudioGlyph.Star,enabled=extracted.size>=2)
                    }
                    "library"->{
                        AdvSectionTitle(p,m,"Palette Library",glyph=StudioGlyph.Paper)
                        AdvancedColourMath.libraryPalettes.forEach{palette->
                            PaletteCard(p,m,palette,Modifier.fillMaxWidth(),foreground,::pickForeground,
                                {savePalette(palette.colors)},null,builtIn=true)
                        }
                    }
                    "saved"->{
                        AdvSectionTitle(p,m,"Saved Palettes",glyph=StudioGlyph.Star,supplement=state.savedPalettes.size.toString())
                        if(state.savedPalettes.isEmpty())AdvText("Save a harmony, generated or custom palette first.",p,m,18,muted=true,maxLines=3)
                        state.savedPalettes.forEach{palette->PaletteCard(p,m,palette,Modifier.fillMaxWidth(),foreground,::pickForeground,
                            {operation{engine.applyAdvancedPalette(palette.id)}},{operation{engine.removeAdvancedPalette(palette.id)}})}
                    }
                }
                AdvSectionTitle(p,m,"Recent Colours",glyph=StudioGlyph.Clock)
                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                    AdvText("Actual pen colours used in this drawing",p,m,14,Modifier.weight(1f),muted=true,maxLines=2)
                    AdvButton(p,m,"Clear","advanced-colour-clear-recent",{operation{engine.clearAdvancedRecentColours()}},enabled=state.recentColors.isNotEmpty(),compact=true)
                }
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.d(7,3f))){
                    state.recentColors.take(16).forEachIndexed{i,hex->ColourSwatch(p,m,hex,"advanced-colour-recent-$i",{pickForeground(hex)},
                        Modifier.size(m.d(48,32f)),foreground.equals(hex,true))}
                    Box(Modifier.size(m.d(48,32f)).advPanel(p,m.d(8,4f),opacity==0.0).testTag("advanced-colour-transparent")
                        .semantics{contentDescription="Set transparent foreground paint"}.clickable(role=Role.Button){operation{engine.setAdvancedForeground(engine.brush.color,0.0)}}){
                        Canvas(Modifier.fillMaxSize().padding(m.d(3,2f))){val sx=size.width/5;val sy=size.height/5
                            repeat(5){y->repeat(5){x->drawRect(if((x+y)%2==0)Color(0xffdcd8d4)else Color(0xff8e9292),Offset(x*sx,y*sy),androidx.compose.ui.geometry.Size(sx,sy))}}}
                    }
                }
                message?.let{AdvText(it,p,m,16,muted=true,maxLines=3)}
            }
        }
        val open=dialog
        if(open!=null)AdvDialog(p,m,when(open){"save-palette"->"Save Palette";"generator-style"->"Palette Generator Style";"recent"->"Recent Colours";else->"Colour Studio Options"},
            "advanced-colour-dialog-$open",{dialog=null}){
            when(open){
                "save-palette"->{
                    ColourSwatchLine(p,m,toSave,"advanced-colour-save-preview",foreground,::pickForeground)
                    AdvField(p,m,paletteName,{paletteName=it.takeCompleteGraphemes(80)},"advanced-colour-palette-name",Modifier.fillMaxWidth(),"Palette name")
                    AdvButton(p,m,"Save palette in drawing","advanced-colour-palette-confirm",{
                        if(operation{engine.saveAdvancedPalette(paletteName.trim(),toSave)}){dialog=null;message="Palette saved";onSaveDrawing()}
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=paletteName.isNotBlank()&&toSave.isNotEmpty())
                }
                "generator-style"->AdvancedColourMath.generatorStyles.forEach{style->
                    AdvButton(p,m,style.split("-").joinToString(" "){it.replaceFirstChar(Char::uppercase)},"advanced-colour-generator-$style",{
                        generatorStyle=style;generatorVariant=0;dialog=null
                    },Modifier.fillMaxWidth(),chosen=generatorStyle==style)
                }
                "recent"->{
                    if(state.recentColors.isEmpty())AdvText("No recent colours yet",p,m,17,muted=true)
                    state.recentColors.chunked(5).forEachIndexed{index,colors->ColourSwatchLine(p,m,colors,"advanced-colour-recent-modal-$index",foreground,::pickForeground)}
                    AdvButton(p,m,"Clear recent colours","advanced-colour-recent-modal-clear",{operation{engine.clearAdvancedRecentColours()}},Modifier.fillMaxWidth(),StudioGlyph.Trash)
                }
                else->{
                    AdvancedDrawingPage.entries.filter{it!=AdvancedDrawingPage.ColourStudio}.forEach{page->
                        AdvButton(p,m,if(page in readyAdvancedDrawingPages)page.title else "${page.title} · portrait tools","advanced-colour-open-${page.id}",{dialog=null;onPageChange(page)},Modifier.fillMaxWidth(),advancedPageGlyph(page))
                    }
                    AdvButton(p,m,"Save drawing","advanced-colour-save-drawing",{dialog=null;onSaveDrawing()},Modifier.fillMaxWidth(),StudioGlyph.Save,true)
                }
            }
            message?.let{AdvText(it,p,m,15,muted=true,maxLines=3)}
        }
    }
}
@Composable private fun ColourNumeric(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,value:Double,range:ClosedFloatingPointRange<Double>,
    tag:String,onChange:(Double)->Unit){
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(6,3f))){
        AdvText(label,p,m,18,Modifier.width(m.d(25,15f)))
        AdvNumber(p,m,value,range,label,tag,onChange,Modifier.weight(1f))
        Column{
            AdvIcon(p,m,StudioGlyph.Up,"Increase $label","$tag-up",{onChange((value+1).coerceAtMost(range.endInclusive))},px=29)
            AdvIcon(p,m,StudioGlyph.Down,"Decrease $label","$tag-down",{onChange((value-1).coerceAtLeast(range.start))},px=29)
        }
    }
}
@Composable private fun PaletteCard(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,palette:AdvancedPalette,modifier:Modifier,current:String,
    onPick:(String)->Unit,onApply:()->Unit,onDelete:(()->Unit)?,builtIn:Boolean=false){
    Column(modifier.advPanel(p,m.d(12,7f)).padding(m.d(6,3f)).testTag("advanced-colour-palette-${palette.id}"),
        verticalArrangement=Arrangement.spacedBy(m.d(4,2f))){
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.d(2,1f))){
            palette.colors.forEachIndexed{index,hex->ColourSwatch(p,m,hex,"advanced-colour-palette-${palette.id}-colour-$index",{onPick(hex)},Modifier.weight(1f),current.equals(hex,true))}
        }
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            AdvText(palette.name,p,m,16,Modifier.weight(1f),strong=true,maxLines=2)
            AdvIcon(p,m,if(builtIn)StudioGlyph.Star else StudioGlyph.Check,if(builtIn)"Save ${palette.name}"else"Apply ${palette.name}",
                "advanced-colour-palette-apply-${palette.id}",onApply,px=34)
            onDelete?.let{AdvIcon(p,m,StudioGlyph.Trash,"Remove ${palette.name}","advanced-colour-palette-delete-${palette.id}",it,px=31)}
        }
    }
}
