package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Base64
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.animateColorAsState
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt

private data class StudioPalette(val dark:Boolean,val background:Color,val lower:Color,val panel:Color,val raised:Color,
    val border:Color,val gold:Color,val ink:Color,val muted:Color,val selectedStart:Color,val selectedEnd:Color,val olive:Color,val track:Color)
private fun studioPalette(dark:Boolean) = if(dark) StudioPalette(true,Color(0xff0b110e),Color(0xff080e0b),
    Color(0xff121a14),Color(0xff20271c),Color(0xff67664d),Color(0xfff3e5b6),Color(0xfff6efda),
    Color(0xffc2bfa8),Color(0xff748727),Color(0xff344317),Color(0xffa4b949),Color(0xff373c2d))
    else StudioPalette(false,Color(0xfff5edda),Color(0xffe9dfc4),Color(0xfff9f3e3),Color(0xffede6d0),
        Color(0xffa19465),Color(0xff725927),Color(0xff342f20),Color(0xff675e46),Color(0xff849447),
        Color(0xff4b5a25),Color(0xff586b26),Color(0xffd7d1b7))
private enum class StudioPanel { Title, Zoom, More, Brushes, Layers, Colour, Guides, Text, Transform, Paper,
    Effects, Stylus, Frames, Playback, ImportExport, Presets, Settings, Category, SearchFilters, Anchors, Discard, ReplaceDrawing, ConfirmLayerDelete, ConfirmFrameDelete }
private enum class StudioFilter(val label:String,val glyph:StudioGlyph,val id:String) {
    All("All Tools",StudioGlyph.Grid,"all-tools"), Recent("Recent",StudioGlyph.Clock,"recent"),
    Favourites("Favourites",StudioGlyph.Star,"favourites"), Custom("Custom",StudioGlyph.Sliders,"custom"),
    Packs("Packs",StudioGlyph.Layers,"packs")
}
private data class StudioRail(val label:String,val tag:String,val glyph:StudioGlyph,val tool:String?=null,val panel:StudioPanel?=null)
private val studioRail=listOf(
    StudioRail("Pencil","pencil",StudioGlyph.Pencil,"pencil.graphite"),
    StudioRail("Brush","brush",StudioGlyph.Brush,"paint.watercolour"),
    StudioRail("Ink","ink",StudioGlyph.Ink,"ink.fine"),
    StudioRail("Eraser","eraser",StudioGlyph.Eraser,"erase.hard"),
    StudioRail("Blend","blend",StudioGlyph.Blend,"blend.smudge"),
    StudioRail("Shapes","shapes",StudioGlyph.Shapes,"shape.rectangle",StudioPanel.Category),
    StudioRail("Select","select",StudioGlyph.Select,"select.rect",StudioPanel.Category),
    StudioRail("Layers","layers",StudioGlyph.Layers,panel=StudioPanel.Layers),
    StudioRail("Colour","colour",StudioGlyph.Colour,panel=StudioPanel.Colour),
    StudioRail("Guides","guides",StudioGlyph.Guides,panel=StudioPanel.Guides),
    StudioRail("Text","text",StudioGlyph.Text,panel=StudioPanel.Text),
    StudioRail("Transform","transform",StudioGlyph.Transform,"transform.move",StudioPanel.Transform),
    StudioRail("Import","import",StudioGlyph.Import,panel=StudioPanel.ImportExport),
    StudioRail("Fill","fill",StudioGlyph.Fill,"fill.solid")
)
private fun studioSlug(s:String)=s.lowercase().replace("&"," ").trim().replace(Regex("[^a-z0-9]+"),"-").trim('-')
private fun studioHex(value:String):Color=runCatching{Color(android.graphics.Color.parseColor(value))}.getOrDefault(Color(0xff83902b))
private fun studioRgb(r:Int,g:Int,b:Int):String="#%02X%02X%02X".format(r.coerceIn(0,255),g.coerceIn(0,255),b.coerceIn(0,255))
private fun studioToolGlyph(id:String):StudioGlyph = when(id.substringBefore('.')){
    "pencil"->StudioGlyph.Pencil;"ink"->StudioGlyph.Ink;"paint"->StudioGlyph.Brush;"texture"->StudioGlyph.Texture
    "erase"->StudioGlyph.Eraser;"blend"->StudioGlyph.Blend;"color"->if(id=="color.pick")StudioGlyph.Dropper else StudioGlyph.Colour
    "shape"->StudioGlyph.Shapes;"path"->StudioGlyph.Vector;"select"->StudioGlyph.Select;"layer"->StudioGlyph.Layers
    "transform"->StudioGlyph.Transform;"guide"->StudioGlyph.Guides;"paper"->StudioGlyph.Paper;"text"->StudioGlyph.Text
    "diagram"->StudioGlyph.Diagram;"effect"->StudioGlyph.Effects;"stamp"->StudioGlyph.Stamp;"stylus"->StudioGlyph.Pencil
    "frame"->StudioGlyph.Animation;"import"->StudioGlyph.Import;"export"->StudioGlyph.Export;"preset"->StudioGlyph.Sliders
    "fill"->StudioGlyph.Fill;else->StudioGlyph.Grid
}
private fun studioCategoryGlyph(category:DrawingCategory):StudioGlyph {
    val id=category.id.lowercase()
    val name=category.name.lowercase()
    return when {
        "pencil" in name -> StudioGlyph.Pencil; "ink" in name -> StudioGlyph.Ink
        "painting" in name -> StudioGlyph.Brush; "textured" in name -> StudioGlyph.Texture
        "eras" in name -> StudioGlyph.Eraser; "colour" in name || "color" in name -> StudioGlyph.Colour
        "shape" in name -> StudioGlyph.Shapes; "vector" in name -> StudioGlyph.Vector
        "selection" in name -> StudioGlyph.Select; "layer" in name -> StudioGlyph.Layers
        "transform" in name -> StudioGlyph.Transform; "ruler" in name -> StudioGlyph.Guides
        "canvas" in name -> StudioGlyph.Paper; "typography" in name -> StudioGlyph.Text
        "diagram" in name -> StudioGlyph.Diagram; "effect" in name -> StudioGlyph.Effects
        "materials" in name -> StudioGlyph.Leaf; "stylus" in name -> StudioGlyph.Pencil
        "animation" in name -> StudioGlyph.Animation; "import" in name -> StudioGlyph.Export
        "preset" in name -> StudioGlyph.Sliders
        else->studioToolGlyph(id)
    }
}
private fun studioMatchesRail(rail:StudioRail,toolId:String):Boolean = when(rail.tag){
    "pencil"->toolId.startsWith("pencil.");"brush"->toolId.startsWith("paint.")||toolId.startsWith("texture.")||toolId.startsWith("stamp.")
    "ink"->toolId.startsWith("ink.")||toolId.startsWith("path.");"eraser"->toolId.startsWith("erase.");"blend"->toolId.startsWith("blend.")
    "shapes"->toolId.startsWith("shape.")||toolId.startsWith("diagram.")
    "select"->toolId.startsWith("select.");"transform"->toolId.startsWith("transform.")
    "colour"->toolId.startsWith("color.");"fill"->toolId.startsWith("fill.");else->false
}

@Composable private fun StudioText(text:String,p:StudioPalette,size:Int,modifier:Modifier=Modifier,
    strong:Boolean=false,muted:Boolean=false,serif:Boolean=true,maxLines:Int=1,center:Boolean=false,color:Color?=null) {
    Text(text,modifier=modifier,color=color?:if(muted)p.muted else p.ink,fontSize=size.sp,
        fontFamily=if(serif)FontFamily.Serif else FontFamily.SansSerif,fontWeight=if(strong)FontWeight.SemiBold else FontWeight.Normal,
        textAlign=if(center)TextAlign.Center else null,lineHeight=(size*1.15f).sp,
        maxLines=maxLines,overflow=TextOverflow.Ellipsis,letterSpacing=0.sp)
}

private fun Modifier.studioSurface(p:StudioPalette,shape:RoundedCornerShape=RoundedCornerShape(14.dp),chosen:Boolean=false)=
    this.clip(shape).background(Brush.verticalGradient(if(chosen)listOf(p.selectedStart,p.selectedEnd)else listOf(p.raised,p.panel)))
        .border(if(chosen)1.15.dp else .65.dp,if(chosen)p.gold else p.border,shape)

@Composable private fun StudioIconButton(p:StudioPalette,glyph:StudioGlyph,description:String,tag:String,onClick:()->Unit,
    modifier:Modifier=Modifier,size:Dp=36.dp,enabled:Boolean=true,selected:Boolean=false,hitSize:Dp=size) {
    val shape=CircleShape
    // A smaller, reference-sized visual circle may sit inside a larger
    // independently measured action target, so decorative size doesn't
    // force a tiny or overlapping tappable region.
    Box(modifier.size(hitSize).semantics{contentDescription=description;this.selected=selected}.testTag(tag)
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick),contentAlignment=Alignment.Center) {
        Box(Modifier.size(size.coerceAtMost(hitSize)).clip(shape)
            .background(Brush.verticalGradient(if(selected)listOf(p.selectedStart,p.selectedEnd) else listOf(p.raised,p.panel)))
            .border(.65.dp,if(selected)p.gold else p.border,shape),contentAlignment=Alignment.Center){
            StudioGlyphView(glyph,if(!enabled)p.muted.copy(alpha=.36f)else if(selected)Color(0xfff8f1d4) else p.gold,Modifier.size(size*.5f))
        }
    }
}
@Composable private fun StudioPill(p:StudioPalette,text:String,onClick:()->Unit,modifier:Modifier=Modifier,
    chosen:Boolean=false,glyph:StudioGlyph?=null,tag:String?=null,enabled:Boolean=true,small:Boolean=false) {
    val base=if(tag==null)modifier else modifier.testTag(tag)
    Row(base.heightIn(min=if(small)34.dp else 42.dp).studioSurface(p,RoundedCornerShape(50),chosen)
        .semantics{selected=chosen}.clickable(enabled=enabled,role=Role.Button,onClick=onClick)
        .padding(horizontal=if(small)9.dp else 12.dp,vertical=5.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
        val ink=if(!enabled)p.muted.copy(alpha=.45f)else if(chosen)Color(0xfff8f1d4) else p.ink
        if(glyph!=null){StudioGlyphView(glyph,ink,Modifier.size(if(small)15.dp else 19.dp));Spacer(Modifier.width(6.dp))}
        StudioText(text,p,if(small)12 else 14,strong=chosen,color=ink,center=true)
    }
}
@Composable private fun StudioSlider(p:StudioPalette,label:String,value:Double,range:ClosedFloatingPointRange<Double>,onValue:(Double)->Unit,
    modifier:Modifier=Modifier,tag:String,format:(Double)->String={"${(it*100).roundToInt()}%"}) {
    val now=value.coerceIn(range.start,range.endInclusive)
    val update by rememberUpdatedState(onValue)
    Column(modifier.testTag(tag),verticalArrangement=Arrangement.spacedBy(2.dp)) {
        StudioText(label,p,10);StudioText(format(now),p,11)
        Canvas(Modifier.fillMaxWidth().height(27.dp).semantics {
            contentDescription=label
            stateDescription=format(now)
            progressBarRangeInfo=ProgressBarRangeInfo(now.toFloat(),range.start.toFloat()..range.endInclusive.toFloat())
            setProgress{next->update(next.toDouble().coerceIn(range.start,range.endInclusive));true}
        }.pointerInput(range.start,range.endInclusive){
            awaitEachGesture {
                val down=awaitFirstDown(requireUnconsumed=false)
                fun change(x:Float){val f=(x/size.width.coerceAtLeast(1)).coerceIn(0f,1f);update(range.start+(range.endInclusive-range.start)*f)}
                change(down.position.x);down.consume()
                var pressed=true
                while(pressed){val event=awaitPointerEvent();val point=event.changes.firstOrNull{it.id==down.id}?:break
                    pressed=point.pressed;if(pressed){change(point.position.x);point.consume()}}
            }
        }){
            val inner=(size.width-12.dp.toPx()).coerceAtLeast(1f)
            val start=6.dp.toPx()
            val end=start+inner*((now-range.start)/(range.endInclusive-range.start)).toFloat()
            val middle=size.height/2f
            drawLine(p.track,Offset(start,middle),Offset(start+inner,middle),3.5.dp.toPx(),StrokeCap.Round)
            drawLine(p.olive,Offset(start,middle),Offset(end,middle),3.5.dp.toPx(),StrokeCap.Round)
            drawCircle(p.selectedStart,6.dp.toPx(),Offset(end,middle))
            drawCircle(p.gold,6.dp.toPx(),Offset(end,middle),style=Stroke(.65.dp.toPx()))
        }
    }
}

@Composable private fun StudioHeader(p:StudioPalette,title:String,subtitle:String,onBack:()->Unit,actions:@Composable RowScope.()->Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal=10.dp,vertical=8.dp)) {
        val compact=maxWidth<380.dp
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(3.dp)) {
            StudioIconButton(p,StudioGlyph.Back,"Back","drawing-back",onBack,size=29.dp,hitSize=44.dp)
            Image(painterResource(R.drawable.drawing_brand_leaf),contentDescription=null,modifier=Modifier.width(if(compact)22.dp else 29.dp).height(31.dp),contentScale=ContentScale.Fit)
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.Center){
                StudioText(title,p,if(subtitle=="Complete Tools Library")if(compact)14 else 16 else 12,strong=true,maxLines=2)
                StudioText(subtitle,p,if(subtitle=="Complete Tools Library")if(compact)10 else 11 else 9,muted=true,maxLines=2)
            }
            actions()
        }
    }
}
@Composable private fun StudioLibraryOrnament(p:StudioPalette,modifier:Modifier=Modifier) {
    Canvas(modifier) {
        // Quiet native botanical ornament. Canvas content itself remains blank.
        val base=if(p.dark)Color(0xff66732d)else Color(0xffa4ad6e)
        val start=Offset(size.width*.5f,0f)
        for(i in 0..4){
            val target=Offset(size.width*(.12f+i*.18f),size.height*(.42f+(i%2)*.28f))
            drawLine(base.copy(alpha=.8f),start,target,1.3.dp.toPx(),StrokeCap.Round)
            val leaf=Path().apply{moveTo(target.x,target.y);quadraticBezierTo(target.x-size.width*.12f,target.y-size.height*.18f,target.x-size.width*.06f,target.y-size.height*.35f);quadraticBezierTo(target.x+size.width*.12f,target.y-size.height*.14f,target.x,target.y);close()}
            drawPath(leaf,Brush.linearGradient(listOf(base.copy(alpha=.25f),base.copy(alpha=.8f)),start,target))
        }
    }
}

/** Actual Drawing Studio session. Both portrait screens share one document,
 * one controller and the exact same tools, not a fixture or a flattened mockup. */
@Composable internal fun DrawingStudioScreen(engine:DrawingEngine,dark:Boolean,onBack:()->Unit,
    onSave:suspend (DrawingDocument)->Unit,modifier:Modifier=Modifier,saveStatus:String="Draft",baseline:DrawingDocument=engine.document) {
    val p=studioPalette(dark)
    val context=LocalContext.current
    val scope=rememberCoroutineScope()
    var revision by remember(engine){mutableIntStateOf(0)}
    var savedDocument by remember(engine){mutableStateOf(baseline)}
    var everSaved by rememberSaveable(engine.document.id){mutableStateOf(saveStatus=="Saved")}
    // A durable Save may complete in the VM after Activity recreation. Keep
    // the local presentation synchronized with that exact persisted snapshot,
    // never overwrite the live engine or hide edits made after the snapshot.
    LaunchedEffect(baseline,saveStatus){
        savedDocument=baseline
        if(saveStatus=="Saved")everSaved=true
    }
    var library by rememberSaveable(engine.document.id){mutableStateOf(false)}
    var filter by rememberSaveable(engine.document.id){mutableStateOf(StudioFilter.All)}
    var query by rememberSaveable(engine.document.id){mutableStateOf("")}
    var panel by remember{mutableStateOf<StudioPanel?>(null)}
    var category by remember{mutableStateOf<DrawingCategory?>(null)}
    var focusFamily by rememberSaveable(engine.document.id){mutableStateOf("Essential")}
    var focusMode by rememberSaveable(engine.document.id){mutableStateOf(false)}
    var brushExpanded by rememberSaveable(engine.document.id){mutableStateOf(true)}
    var zoom by rememberSaveable(engine.document.id){mutableFloatStateOf(1f)}
    var saving by remember{mutableStateOf(false)}
    var workingMedia by remember{mutableStateOf(false)}
    var message by remember{mutableStateOf<String?>(null)}
    var titleInput by remember{mutableStateOf("")}
    var textInput by remember{mutableStateOf("")}
    var textStyle by rememberSaveable{mutableStateOf("serif")}
    var presetInput by remember{mutableStateOf("")}
    var widthInput by remember{mutableStateOf("")}
    var heightInput by remember{mutableStateOf("")}
    var layerDelete by remember{mutableStateOf<String?>(null)}
    var frameDelete by remember{mutableStateOf<String?>(null)}
    var pendingExport by remember { mutableStateOf<DrawingDocument?>(null) }
    var pendingImport by remember { mutableStateOf<DrawingDocument?>(null) }
    var anchorObjectId by remember { mutableStateOf<String?>(null) }
    var anchorIndex by remember { mutableIntStateOf(0) }

    // Reading the revision in the composition makes all native mutations,
    // including a pointer-renderer mutation, immediately visible.
    @Suppress("UNUSED_VARIABLE") val observedRevision=revision
    val document=engine.document
    val brush=engine.brush
    val dirty=document!=savedDocument
    val currentStatus=when { saving->"Saving…";dirty||!everSaved->"Draft";else->"Saved" }
    val activeFrame=document.frames.firstOrNull{it.id==document.activeFrameId}?:document.frames.first()
    fun refresh(){revision++}
    fun mutate(action:()->Any?):Boolean = try{val result=action();refresh();if(result==false){message=engine.lastError?:"That action is not available for this layer, selection, or document limit.";false}else true}catch(e:Exception){message=e.message?.take(180)?:"That drawing action could not be completed.";false}
    fun requestBack(){when{
        panel!=null->panel=null
        library->{library=false;query="";filter=StudioFilter.All}
        focusMode->focusMode=false
        saving||workingMedia->message="Please wait for the current operation."
        dirty->panel=StudioPanel.Discard
        else->onBack()
    }}
    fun save(leave:Boolean=false){
        if(saving||workingMedia)return
        val snapshot=engine.document
        saving=true
        scope.launch {
            try{onSave(snapshot);savedDocument=snapshot;everSaved=true;message="Drawing saved";if(leave&&engine.document==snapshot)onBack()}
            catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(180)?:"Couldn't save the drawing. Your work is still here."}
            finally{saving=false;refresh()}
        }
    }
    BackHandler { requestBack() }

    val importImage=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!workingMedia){
            workingMedia=true
            scope.launch{
                try{
                    val encoded=withContext(Dispatchers.IO){readDrawingImage(context,uri)}
                    if(mutate{engine.insertImage(encoded)})message="Image imported"
                }catch(e:kotlinx.coroutines.CancellationException){throw e}
                catch(e:Exception){message=e.message?.take(180)?:"Could not read that image."}finally{workingMedia=false}
            }
        }
    }
    val importDrawing=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!workingMedia){
            workingMedia=true
            scope.launch{
                try{
                    val imported=withContext(Dispatchers.IO){context.contentResolver.openInputStream(uri)?.use{stream->
                        DrawingDocumentCodec.decode(readBoundedDrawingBytes(stream,DrawingDocumentCodec.maximumBytes).toString(Charsets.UTF_8))
                    }?:error("Couldn't read drawing file.")}
                    // The current note's identity stays with its editor. This is
                    // an explicit import of content, not an overwrite of another note.
                    pendingImport=imported.copy(id=engine.document.id)
                    panel=StudioPanel.ReplaceDrawing
                }catch(e:kotlinx.coroutines.CancellationException){throw e}
                catch(e:Exception){message=e.message?.take(180)?:"That drawing file couldn't be imported."}
                finally{workingMedia=false}
            }
        }
    }
    fun importSpecial(uri:Uri?,kind:String){
        if(uri==null||workingMedia)return
        workingMedia=true
        scope.launch {
            try{
                val encoded=withContext(Dispatchers.IO){
                    val bytes=context.contentResolver.openInputStream(uri)?.use{readBoundedDrawingBytes(it,if(kind=="psd")32*1024*1024 else 2*1024*1024)}?:error("Couldn't open selected file.")
                    val bitmap=if(kind=="psd")StudioMedia.fromRgba(DrawingPsdCodec.decode(bytes))else StudioMedia.simpleSvg(bytes)
                    try{encodeDrawingBitmap(bitmap)}finally{bitmap.recycle()}
                }
                if(mutate{engine.insertImage(encoded)})message=if(kind=="psd")"Flattened PSD imported"else"SVG artwork imported as editable image"
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(180)?:"That file format or feature is not supported."}
            finally{workingMedia=false}
        }
    }
    val importPsd=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){importSpecial(it,"psd")}
    val importSvg=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){importSpecial(it,"svg")}
    fun launchSpecial(kind:String){
        if(saving||workingMedia)return
        try{when(kind){"psd"->importPsd.launch(arrayOf("image/vnd.adobe.photoshop","application/octet-stream"));"svg"->importSvg.launch(arrayOf("image/svg+xml","application/xml","text/xml"))}}
        catch(_:Exception){message="No suitable file picker is available."}
    }
    fun sharePng(){
        if(saving||workingMedia)return
        workingMedia=true
        val snapshot=engine.document
        scope.launch {
            try{
                val uri=withContext(Dispatchers.IO){StudioMedia.sharePng(context,snapshot)}
                context.startActivity(StudioMedia.shareIntent(uri));message="Choose where to share your drawing"
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(180)?:"Couldn't prepare drawing to share."}
            finally{workingMedia=false}
        }
    }
    fun exportResult(uri:Uri?,format:String) {
        val snapshot=pendingExport?:engine.document
        pendingExport=null
        if(uri==null){workingMedia=false;return}
        workingMedia=true
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val bytes=StudioMedia.export(snapshot,format)
                    check(bytes.isNotEmpty()){ "Export produced no data." }
                    context.contentResolver.openOutputStream(uri,"wt")?.use{it.write(bytes);it.flush()}?:error("Couldn't open the export destination.")
                }
                message=when(format){"psd"->"Exported flattened PSD (up to 2048 px)";"gif"->"Exported animated GIF (up to 512 px)";else->"Exported ${format.uppercase()} successfully"}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(180)?:"Couldn't export drawing. No success was recorded."}
            finally{workingMedia=false}
        }
    }
    val exportPng=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")){exportResult(it,"png")}
    val exportSvg=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/svg+xml")){exportResult(it,"svg")}
    val exportJson=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")){exportResult(it,"gdraw")}
    val exportPsd=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/vnd.adobe.photoshop")){exportResult(it,"psd")}
    val exportGif=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/gif")){exportResult(it,"gif")}
    fun launchExport(format:String) {
        if(saving||workingMedia)return
        pendingExport=engine.document
        val name=engine.document.title.trim().replace(Regex("[^\\p{L}\\p{N}._ -]"),"_").take(80).ifBlank{"Untitled Drawing"}
        workingMedia=true
        try{when(format){"png"->exportPng.launch("$name.png");"svg"->exportSvg.launch("$name.svg");"gdraw"->exportJson.launch("$name.gdraw");"psd"->exportPsd.launch("$name.psd");"gif"->exportGif.launch("$name.gif")}}
        catch(_:Exception){pendingExport=null;workingMedia=false;message="No document destination is available."}
    }
    fun launchImage(){
        if(workingMedia||saving)return
        runCatching{importImage.launch(arrayOf("image/png","image/jpeg","image/webp","image/bmp","image/gif"))}.onFailure{message="No image picker is available."}
    }
    fun launchDrawing(){
        if(workingMedia||saving)return
        runCatching{importDrawing.launch(arrayOf("application/json","application/octet-stream"))}.onFailure{message="No file picker is available."}
    }
    fun openCategoryFor(id:String){
        category=DrawingCatalog.find(id)?.let{tool->DrawingCatalog.categories.firstOrNull{it.id==tool.categoryId}}
        panel=if(category!=null)StudioPanel.Category else StudioPanel.Brushes
    }
    fun chooseTool(id:String) {
        val tool=DrawingCatalog.find(id)
        if(tool==null){message="This tool is not available.";return}
        if(tool.kind=="action")mutate{engine.recordToolUse(id)} else mutate{engine.selectTool(id)}
        // Actions and canvas modes have distinct intentional behavior.
        when(id){
            "color.palette","color.gradient","color.harmony"->panel=StudioPanel.Colour
            "select.all"->{mutate{engine.selectAll()};panel=null;library=false}
            "select.mask"->{mutate{engine.maskSelection()};panel=StudioPanel.Layers}
            "select.unmask"->{mutate{engine.clearLayerMask()};panel=StudioPanel.Layers}
            "select.clear"->{mutate{engine.clearSelection()};panel=null}
            "select.delete"->{mutate{engine.deleteSelection()};panel=null;library=false}
            "layer.manage","layer.group"->panel=StudioPanel.Layers
            "layer.add"->{mutate{engine.addLayer()};panel=StudioPanel.Layers}
            "layer.duplicate"->{mutate{engine.duplicateLayer()};panel=StudioPanel.Layers}
            "layer.delete"->{layerDelete=document.activeLayerId;panel=StudioPanel.ConfirmLayerDelete}
            "transform.scale","transform.rotate","transform.flip","transform.warp"->panel=StudioPanel.Transform
            "path.anchor"->{anchorObjectId=engine.document.activeLayer.objects.firstOrNull{it.id in engine.selection&&it.kind=="path"}?.id?:engine.document.activeLayer.objects.firstOrNull{it.kind=="path"}?.id;anchorIndex=0;panel=StudioPanel.Anchors}
            "transform.align"->{mutate{engine.alignSelection()};panel=StudioPanel.Transform}
            "guide.grid","guide.ruler","guide.perspective","guide.isometric","guide.none"->{
                mutate{engine.setGuide(document.guide.copy(kind=id.substringAfter('.')))};panel=null;library=false
            }
            "paper.size"->{widthInput=document.width.toString();heightInput=document.height.toString();panel=StudioPanel.Paper}
            "paper.background"->{widthInput=document.width.toString();heightInput=document.height.toString();panel=StudioPanel.Paper}
            "paper.texture"->{mutate{engine.setPaperTexture(!document.paperTexture)};widthInput=document.width.toString();heightInput=document.height.toString();panel=StudioPanel.Paper}
            "text.insert","text.serif","text.sans","text.bold","text.italic","text.curve","diagram.note"->{
                textStyle=if(id.startsWith("text.")&&id!="text.insert")id.substringAfter('.')else textStyle
                panel=StudioPanel.Text
            }
            "effect.grayscale","effect.sepia","effect.brightness","effect.reset"->{mutate{engine.applyEffect(if(id=="effect.reset")"none"else id.substringAfter('.'))};panel=null;library=false}
            "stylus.pressure"->{mutate{engine.setBrush(pressure=!brush.pressure)};panel=StudioPanel.Stylus}
            "stylus.tilt"->{mutate{engine.setBrush(tilt=!brush.tilt)};panel=StudioPanel.Stylus}
            "frame.manage"->panel=StudioPanel.Frames
            "frame.add"->{mutate{engine.addFrame()};panel=StudioPanel.Frames}
            "frame.duplicate"->{mutate{engine.duplicateFrame()};panel=StudioPanel.Frames}
            "frame.onion"->{mutate{engine.setOnionSkin(!engine.document.onionSkin)};panel=StudioPanel.Frames}
            "frame.play"->panel=StudioPanel.Playback
            "import.image"->{panel=null;library=false;launchImage()}
            "import.psd"->{panel=null;library=false;launchSpecial("psd")}
            "import.svg"->{panel=null;library=false;launchSpecial("svg")}
            "import.project"->{panel=null;library=false;launchDrawing()}
            "export.png"->{panel=null;launchExport("png")}
            "export.svg"->{panel=null;launchExport("svg")}
            "export.psd"->{panel=null;launchExport("psd")}
            "export.project"->{panel=null;launchExport("gdraw")}
            "export.gif"->{panel=null;launchExport("gif")}
            "share.png"->{panel=null;sharePng()}
            "preset.save","preset.manage"->panel=StudioPanel.Presets
            else->{
                if(tool.kind=="action"){message="Choose a setting for ${tool.name}.";panel=StudioPanel.Settings}
                else{panel=null;library=false;focusFamily=tool.family}
            }
        }
    }
    fun chooseRail(rail:StudioRail){
        rail.tool?.let{mutate{engine.selectTool(it)}}
        when(rail.panel){
            StudioPanel.Category->openCategoryFor(rail.tool.orEmpty())
            StudioPanel.ImportExport->{launchImage()}
            null->{panel=null;rail.tool?.let{DrawingCatalog.find(it)?.family?.let{family->focusFamily=family}}}
            else->panel=rail.panel
        }
    }
    fun openTools(){library=true;focusMode=false;panel=null;query="";filter=StudioFilter.All}
    LaunchedEffect(message){if(message!=null){delay(4300);message=null}}

    Box(modifier.fillMaxSize().background(Brush.verticalGradient(listOf(p.background,p.lower))).statusBarsPadding().navigationBarsPadding().testTag("drawing-studio")) {
        if(library){
            StudioLibrary(p,document,query,{query=it},filter,{filter=it},engine.toolId,
                onBack={library=false;query="";filter=StudioFilter.All},
                onCanvas={library=false;panel=null},
                onTool={chooseTool(it)},onCategory={category=it;panel=StudioPanel.Category},
                onFavorite={mutate{engine.toggleFavorite(it)}},
                onOpenPanel={panel=it},
                onApplyPreset={id->mutate{engine.applyPreset(id)};library=false;panel=null},
                onPack={focusFamily=it;panel=StudioPanel.Brushes},
                onFullscreen={library=false;focusMode=true})
        }else{
            Column(Modifier.fillMaxSize(),verticalArrangement=Arrangement.spacedBy(5.dp)){
                if(!focusMode){
                    BoxWithConstraints(Modifier.fillMaxWidth()){
                        val cramped=maxWidth<400.dp||androidx.compose.ui.platform.LocalDensity.current.fontScale>1.2f
                        val historyActions:@Composable RowScope.()->Unit = {
                            StudioIconButton(p,StudioGlyph.Undo,"Undo","drawing-undo",{mutate{engine.undo()}},size=29.dp,hitSize=44.dp,enabled=engine.canUndo&&!saving)
                            StudioIconButton(p,StudioGlyph.Redo,"Redo","drawing-redo",{mutate{engine.redo()}},size=29.dp,hitSize=44.dp,enabled=engine.canRedo&&!saving)
                            StudioPill(p,"${(zoom*100).roundToInt()}%",{panel=StudioPanel.Zoom},tag="drawing-zoom",glyph=StudioGlyph.Zoom,small=true)
                        }
                        val primaryActions:@Composable RowScope.()->Unit={
                            StudioIconButton(p,StudioGlyph.Save,"Save drawing","drawing-save",{save()},size=34.dp,hitSize=44.dp,enabled=!saving,selected=true)
                            StudioIconButton(p,StudioGlyph.More,"Drawing actions","drawing-more",{panel=StudioPanel.More},size=29.dp,hitSize=44.dp)
                        }
                        Column {
                            StudioHeader(p,"Grapsee Notes","Drawing & Sketch Canvas",{requestBack()}){
                                if(!cramped)historyActions()
                                primaryActions()
                            }
                            if(cramped)Row(Modifier.fillMaxWidth().padding(horizontal=10.dp),horizontalArrangement=Arrangement.End,verticalAlignment=Alignment.CenterVertically){historyActions()}
                        }
                    }
                    Row(Modifier.fillMaxWidth().padding(start=16.dp,end=10.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                        Row(Modifier.weight(1f).heightIn(min=32.dp).testTag("drawing-title").clickable(role=Role.Button){
                            titleInput=document.title;panel=StudioPanel.Title
                        },verticalAlignment=Alignment.CenterVertically){
                            StudioText(document.title,p,21,Modifier.weight(1f,fill=false),true)
                            Spacer(Modifier.width(5.dp));StudioGlyphView(StudioGlyph.Edit,p.gold,Modifier.size(17.dp))
                        }
                        Row(Modifier.studioSurface(p,RoundedCornerShape(50)).padding(horizontal=7.dp,vertical=4.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(3.dp)){
                            Box(Modifier.size(5.dp).background(p.olive,CircleShape))
                            StudioText(currentStatus,p,10)
                        }
                        Row(Modifier.studioSurface(p,RoundedCornerShape(50)).padding(horizontal=3.dp),verticalAlignment=Alignment.CenterVertically){
                            for((glyph,label,tag,selected,action) in listOf(
                                StudioHeaderAction(StudioGlyph.Fit,"Focus canvas","drawing-focus",false){focusMode=true},
                                StudioHeaderAction(StudioGlyph.Grid,"Toggle grid","drawing-grid",document.guide.kind=="grid"){mutate{engine.setGuide(document.guide.copy(kind=if(document.guide.kind=="grid")"none" else "grid"))}},
                                StudioHeaderAction(StudioGlyph.Layers,"Open layers","drawing-layers",false){panel=StudioPanel.Layers}
                            )){
                                Box(Modifier.size(width=40.dp,height=36.dp).semantics{contentDescription=label;this.selected=selected}.testTag(tag)
                                    .clickable(role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
                                    StudioGlyphView(glyph,if(selected)p.olive else p.gold,Modifier.size(20.dp))
                                }
                            }
                        }
                    }
                }
                Row(Modifier.fillMaxWidth().weight(1f).padding(start=6.dp,end=7.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                    if(!focusMode) BoxWithConstraints(Modifier.width(49.dp).fillMaxHeight().studioSurface(p,RoundedCornerShape(15.dp))){
                        val cell=(maxHeight/(studioRail.size+1)).coerceIn(44.dp,49.dp)
                        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(vertical=3.dp,horizontal=2.dp),
                            horizontalAlignment=Alignment.CenterHorizontally){
                            studioRail.forEach{rail->
                                val chosen=studioMatchesRail(rail,engine.toolId)
                                val shape=RoundedCornerShape(10.dp)
                                Column(Modifier.fillMaxWidth().height(cell).testTag("drawing-toolbar-${rail.tag}")
                                    .clip(shape).then(if(chosen)Modifier.background(Brush.verticalGradient(listOf(p.selectedStart,p.selectedEnd))).border(.9.dp,p.gold,shape)else Modifier)
                                    .semantics{selected=chosen;contentDescription=rail.label}
                                    .clickable(role=Role.Button){chooseRail(rail)},horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                                    StudioGlyphView(rail.glyph,if(chosen)Color(0xfff7efd1) else p.gold,Modifier.size(20.dp))
                                    StudioText(rail.label,p,10,strong=chosen,center=true,color=if(chosen)Color(0xfff7efd1)else p.ink)
                                }
                            }
                            Box(Modifier.fillMaxWidth().height(cell),contentAlignment=Alignment.Center){
                                StudioIconButton(p,StudioGlyph.More,"Complete tools library","drawing-rail-tools",{openTools()},size=27.dp)
                            }
                        }
                    }
                    Box(Modifier.weight(1f).fillMaxHeight().clip(RoundedCornerShape(13.dp))
                        .background(studioHex(document.background)).border(.8.dp,p.gold.copy(alpha=.72f),RoundedCornerShape(13.dp)),contentAlignment=Alignment.Center){
                        DrawingCanvas(engine=engine,modifier=Modifier.fillMaxSize().testTag("drawing-canvas"),zoom=zoom,onChanged={refresh();engine.lastError?.let{message=it}},onZoomChanged={zoom=it})
                        if(focusMode)StudioIconButton(p,StudioGlyph.Fit,"Exit focus mode","drawing-exit-focus",{focusMode=false},modifier=Modifier.align(Alignment.TopEnd).padding(7.dp),size=38.dp)
                    }
                }
                if(!focusMode){
                    if(brushExpanded)Row(Modifier.fillMaxWidth().padding(horizontal=6.dp).studioSurface(p,RoundedCornerShape(19.dp))
                        .padding(horizontal=7.dp,vertical=6.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
                        Column(Modifier.width(56.dp).heightIn(min=54.dp).studioSurface(p,RoundedCornerShape(11.dp)).clickable(role=Role.Button){panel=StudioPanel.Brushes}
                            .testTag("drawing-brush-preview").padding(4.dp),horizontalAlignment=Alignment.CenterHorizontally){
                            Box(Modifier.fillMaxWidth().height(15.dp).semantics{contentDescription="Collapse brush controls"}.testTag("drawing-collapse-brush").clickable(role=Role.Button){brushExpanded=false},contentAlignment=Alignment.Center){StudioGlyphView(StudioGlyph.Up,p.gold,Modifier.size(12.dp))}
                            StudioBrushPreview(p,engine.toolId,studioHex(brush.color),brush.size,brush.opacity,Modifier.fillMaxWidth().height(27.dp))
                        }
                        StudioSlider(p,"Size",brush.size,1.0..120.0,{mutate{engine.setBrush(size=it)}},Modifier.weight(1f),"drawing-brush-size",format={"${it.roundToInt()} px"})
                        StudioSlider(p,"Opacity",brush.opacity,.01..1.0,{mutate{engine.setBrush(opacity=it)}},Modifier.weight(1f),"drawing-brush-opacity")
                        StudioSlider(p,"Smoothing",brush.smoothing,0.0..1.0,{mutate{engine.setBrush(smoothing=it)}},Modifier.weight(1f),"drawing-brush-smoothing")
                        Box(Modifier.size(30.dp).border(1.5.dp,p.gold,CircleShape).padding(4.dp).clip(CircleShape).background(studioHex(brush.color))
                            .semantics{contentDescription="Current colour ${brush.color}"}.testTag("drawing-current-colour")
                            .clickable(role=Role.Button){panel=StudioPanel.Colour})
                        StudioIconButton(p,StudioGlyph.Plus,"Add or select colour","drawing-add-colour",{panel=StudioPanel.Colour},size=27.dp)
                        StudioIconButton(p,StudioGlyph.Dropper,"Colour picker","drawing-colour-picker",{chooseTool("color.pick")},size=27.dp,selected=engine.toolId=="color.pick")
                    }else StudioPill(p,"Brush controls",{brushExpanded=true},Modifier.padding(horizontal=8.dp),glyph=StudioGlyph.Brush,tag="drawing-expand-brush")
                    Row(Modifier.fillMaxWidth().padding(start=6.dp,end=6.dp,bottom=5.dp).studioSurface(p,RoundedCornerShape(19.dp)).padding(3.dp),
                        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            DrawingCatalog.families.forEach{family->
                                StudioPill(p,family,{focusFamily=family;panel=StudioPanel.Brushes},chosen=focusFamily==family,glyph=if(focusFamily==family)StudioGlyph.Brush else null,tag="drawing-family-${studioSlug(family)}",small=true)
                            }
                        }
                        StudioIconButton(p,StudioGlyph.Grid,"Complete tools library","drawing-tools",{openTools()},size=34.dp)
                    }
                }
            }
        }
        if(message!=null||workingMedia){
            Row(Modifier.align(Alignment.TopCenter).padding(top=63.dp,start=17.dp,end=17.dp).studioSurface(p,RoundedCornerShape(18.dp))
                .padding(horizontal=13.dp,vertical=8.dp).testTag("drawing-feedback"),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
                if(workingMedia)CircularProgressIndicator(Modifier.size(18.dp),strokeWidth=2.dp,color=p.gold)
                StudioText(message?:if(workingMedia)"Preparing drawing file…" else "",p,13,maxLines=3)
                if(!workingMedia)StudioIconButton(p,StudioGlyph.Close,"Dismiss message","drawing-dismiss-feedback",{message=null},size=25.dp)
            }
        }
        // Custom thematic modal, not a stock MaterialAlertDialog. All actions below
        // use the same controller and are read back immediately.
        panel?.let{open->
            val heading=when(open){
                StudioPanel.Title->"Rename drawing";StudioPanel.Zoom->"Canvas view";StudioPanel.More->"Drawing actions"
                StudioPanel.Brushes->"$focusFamily brushes";StudioPanel.Layers->"Layers & Compositing";StudioPanel.Colour->"Colour Studio"
                StudioPanel.Guides->"Rulers & Perspective";StudioPanel.Text->"Text & Typography";StudioPanel.Transform->"Transform & Alignment"
                StudioPanel.Paper->"Canvas & Paper";StudioPanel.Effects->"Image Effects";StudioPanel.Stylus->"Stylus & Gestures"
                StudioPanel.Frames->"Animation timeline";StudioPanel.Playback->"Animation preview";StudioPanel.ImportExport->"Import & Export"
                StudioPanel.Presets->"Custom Presets";StudioPanel.Settings->"Studio settings";StudioPanel.Category->category?.name?:"Tools"
                StudioPanel.SearchFilters->"Tool search filters";StudioPanel.Anchors->"Edit vector anchors";StudioPanel.Discard->"Unsaved drawing";StudioPanel.ReplaceDrawing->"Replace current drawing?";StudioPanel.ConfirmLayerDelete->"Delete layer?";StudioPanel.ConfirmFrameDelete->"Delete frame?"
            }
            StudioDialog(p,heading,{panel=null},"drawing-panel-${studioSlug(heading)}") {
                when(open){
                    StudioPanel.Title->{
                        StudioField(p,titleInput,{titleInput=it},"Drawing title","drawing-title-input")
                        StudioPill(p,"Rename",{mutate{engine.setTitle(titleInput.trim().ifBlank{"Untitled Drawing"})};panel=null},Modifier.fillMaxWidth(),true,StudioGlyph.Check,"drawing-title-apply")
                    }
                    StudioPanel.Zoom->{
                        StudioText("Zoom changes the view, not your drawing.",p,13,muted=true,maxLines=3)
                        StudioSlider(p,"Zoom",zoom.toDouble(),.25..6.0,{zoom=it.toFloat()},Modifier.fillMaxWidth(),"drawing-zoom-slider")
                        StudioButtonRow(p,listOf("Fit" to {zoom=1f},"50%" to {zoom=.5f},"100%" to {zoom=1f},"200%" to {zoom=2f}))
                        StudioPill(p,"Focus canvas",{panel=null;library=false;focusMode=true},Modifier.fillMaxWidth(),glyph=StudioGlyph.Fit)
                    }
                    StudioPanel.More->{
                        StudioActionList(p,listOf(
                            StudioAction("Complete Tools Library",StudioGlyph.Grid,"drawing-open-tools"){openTools()},
                            StudioAction("Canvas & Paper",StudioGlyph.Paper,"drawing-open-paper"){widthInput=document.width.toString();heightInput=document.height.toString();panel=StudioPanel.Paper},
                            StudioAction("Animation timeline",StudioGlyph.Animation,"drawing-open-animation"){panel=StudioPanel.Frames},
                            StudioAction("Import & Export",StudioGlyph.Export,"drawing-export"){panel=StudioPanel.ImportExport},
                            StudioAction("Custom Presets",StudioGlyph.Sliders,"drawing-open-presets"){panel=StudioPanel.Presets},
                            StudioAction("Studio settings",StudioGlyph.Settings,"drawing-open-settings"){panel=StudioPanel.Settings}
                        ))
                    }
                    StudioPanel.Brushes->{
                        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            DrawingCatalog.families.forEach{family->StudioPill(p,family,{focusFamily=family},chosen=focusFamily==family,small=true)}
                        }
                        val tools=DrawingCatalog.tools.filter{it.family==focusFamily&&it.kind in setOf("stroke","erase","blend","stamp")}
                        tools.forEach{tool->StudioToolRow(p,tool,engine.toolId==tool.id,tool.id in document.favorites,{chooseTool(tool.id)},{mutate{engine.toggleFavorite(tool.id)}})}
                        StudioPill(p,"Save current brush as preset",{panel=StudioPanel.Presets},Modifier.fillMaxWidth(),glyph=StudioGlyph.Plus)
                    }
                    StudioPanel.Category->{
                        category?.let{cat->StudioText(cat.description,p,13,muted=true,maxLines=4)
                            val detail=when(cat.id){"import-export"->"Raster images, RGB/RGBA PSD composites and basic local SVG shapes/paths can be imported. PSD layers are flattened; unsupported PSD/SVG features and external resources are rejected. Export PNG, flattened PSD up to 2048 px, animated GIF up to 512 px, rendered SVG or editable Grapsee project.";"selection"->"Rectangle, lasso and matching-colour object selection; mask the layer with selected geometry and clear a layer mask.";"transform"->"Move, scale, rotate, flip, align and shear exposed editable objects.";"layers"->"Editable layers, groups, masks, visibility, locks, blend modes and opacity.";"effects"->"Local image and object effects; AI enhancement is not included.";"vector"->"Editable pen, polyline and curve paths with individual anchor editing.";"text"->"Editable serif, sans, bold, italic and curved text.";"colour"->"Palette, RGB controls, complementary and triadic colour choices, two-colour gradients and real colour pick.";"presets"->"Save and reuse real brush presets in this drawing." ;else->null}
                            if(detail!=null)StudioText(detail,p,12,muted=true,maxLines=5)
                        }
                        DrawingCatalog.tools.filter{it.categoryId==category?.id}.forEach{tool->
                            StudioToolRow(p,tool,engine.toolId==tool.id,tool.id in document.favorites,{chooseTool(tool.id)},{mutate{engine.toggleFavorite(tool.id)}})
                        }
                    }
                    StudioPanel.Layers->{
                        StudioPill(p,"Add layer",{mutate{engine.addLayer()}},Modifier.fillMaxWidth(),true,StudioGlyph.Plus,"drawing-layer-add")
                        activeFrame.layers.asReversed().forEach{layer->
                            val chosen=document.activeLayerId==layer.id
                            Column(Modifier.fillMaxWidth().studioSurface(p,RoundedCornerShape(12.dp),chosen).padding(8.dp).testTag("drawing-layer-${layer.id}")){
                                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                                    StudioGlyphView(StudioGlyph.Layers,p.gold,Modifier.size(20.dp))
                                    StudioText(layer.name,p,15,Modifier.weight(1f).clickable(role=Role.Button){mutate{engine.selectLayer(layer.id)}},true,color=if(chosen)Color(0xfff8f1d4)else p.ink)
                                    StudioIconButton(p,if(layer.visible)StudioGlyph.Eye else StudioGlyph.EyeOff,if(layer.visible)"Hide layer"else"Show layer","drawing-layer-visible-${layer.id}",{mutate{engine.setLayer(layer.id,visible=!layer.visible)}},size=29.dp)
                                    StudioIconButton(p,if(layer.locked)StudioGlyph.Lock else StudioGlyph.Unlock,if(layer.locked)"Unlock layer"else"Lock layer","drawing-layer-lock-${layer.id}",{mutate{engine.setLayer(layer.id,locked=!layer.locked)}},size=29.dp)
                                    StudioIconButton(p,StudioGlyph.Trash,"Delete layer","drawing-layer-delete-${layer.id}",{layerDelete=layer.id;panel=StudioPanel.ConfirmLayerDelete},size=29.dp,enabled=activeFrame.layers.size>1&&!layer.locked)
                                }
                                if(chosen){
                                    var name by remember(layer.id){mutableStateOf(layer.name)}
                                    StudioField(p,name,{name=it},"Layer name","drawing-layer-name")
                                    StudioPill(p,"Rename layer",{if(name.isNotBlank())mutate{engine.setLayer(layer.id,name=name.trim())}},small=true)
                                    var groupName by remember(layer.id){mutableStateOf(layer.group)}
                                    StudioField(p,groupName,{groupName=it},"Layer group","drawing-layer-group")
                                    StudioPill(p,if(groupName.isBlank())"Ungroup layer" else "Apply layer group",{mutate{engine.setLayerGroup(layer.id,groupName.trim())}},small=true)
                                    if(layer.group.isNotBlank())StudioButtonRow(p,listOf("Hide group" to {mutate{engine.setGroupVisibility(layer.group,false)}},"Show group" to {mutate{engine.setGroupVisibility(layer.group,true)}}))
                                    StudioButtonRow(p,listOf("Mask selection" to {mutate{engine.maskSelection()}},"Clear mask" to {mutate{engine.clearLayerMask()}}))
                                    StudioSlider(p,"Layer opacity",layer.opacity,0.0..1.0,{mutate{engine.setLayer(layer.id,opacity=it)}},Modifier.fillMaxWidth(),"drawing-layer-opacity")
                                    Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(4.dp)){
                                        listOf("normal","multiply","screen","overlay","darken","lighten").forEach{mode->
                                            StudioPill(p,mode.replaceFirstChar{it.uppercase()},{mutate{engine.setLayer(layer.id,blendMode=mode)}},chosen=layer.blendMode==mode,small=true)
                                        }
                                    }
                                    StudioButtonRow(p,listOf("Move up" to {mutate{engine.reorderLayer(layer.id,(activeFrame.layers.indexOf(layer)+1).coerceAtMost(activeFrame.layers.lastIndex))}},
                                        "Move down" to {mutate{engine.reorderLayer(layer.id,(activeFrame.layers.indexOf(layer)-1).coerceAtLeast(0))}},
                                        "Duplicate" to {mutate{engine.duplicateLayer()}}))
                                }
                            }
                        }
                    }
                    StudioPanel.Colour->{
                        StudioColourEditor(p,brush.color,{hex->mutate{engine.setBrush(color=hex)}},tagPrefix="drawing-colour")
                        StudioPill(p,"Pick from canvas",{panel=null;library=false;chooseTool("color.pick")},Modifier.fillMaxWidth(),glyph=StudioGlyph.Dropper,tag="drawing-eyedropper")
                        StudioText("Colour harmony",p,14,strong=true)
                        StudioHarmony(p,brush.color,{hex->mutate{engine.setBrush(color=hex)}})
                        StudioText("Gradient second colour: ${document.secondaryColor}",p,14,strong=true)
                        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                            listOf("#FFFFFF","#17241B","#E7C781","#D77566","#73A6B9","#A38DD0").forEach{hex->
                                Box(Modifier.size(34.dp).clip(CircleShape).background(studioHex(hex)).border(.8.dp,p.gold,CircleShape)
                                    .semantics{contentDescription="Gradient colour $hex"}.clickable(role=Role.Button){mutate{engine.setSecondaryColor(hex)}})
                            }
                        }
                        StudioPill(p,"Use gradient",{mutate{engine.selectTool("color.gradient")};panel=null;library=false},Modifier.fillMaxWidth(),glyph=StudioGlyph.Fill,tag="drawing-gradient")
                    }
                    StudioPanel.Guides->{
                        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(4.dp)){
                            listOf("none","grid","ruler","perspective","isometric").forEach{kind->
                                StudioPill(p,kind.replaceFirstChar{it.uppercase()},{mutate{engine.setGuide(document.guide.copy(kind=kind))}},chosen=document.guide.kind==kind,small=true)
                            }
                        }
                        StudioSlider(p,"Guide spacing",document.guide.spacing,.02..0.25,{mutate{engine.setGuide(document.guide.copy(spacing=it))}},Modifier.fillMaxWidth(),"drawing-guide-spacing")
                        StudioPill(p,if(document.guide.snap)"Snap to guide: On"else"Snap to guide: Off",{mutate{engine.setGuide(document.guide.copy(snap=!document.guide.snap))}},Modifier.fillMaxWidth(),document.guide.snap,StudioGlyph.Guides,"drawing-snap")
                    }
                    StudioPanel.Text->{
                        StudioField(p,textInput,{textInput=it},"Write text","drawing-text-input",single=false)
                        Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            listOf("serif","sans","bold","italic","curve").forEach{style->StudioPill(p,style.replaceFirstChar{it.uppercase()},{textStyle=style},chosen=textStyle==style,small=true)}
                        }
                        StudioPill(p,"Insert text",{if(textInput.isNotBlank()&&mutate{engine.insertText(textInput,fontStyle=textStyle)}){textInput="";panel=null;library=false}},Modifier.fillMaxWidth(),true,StudioGlyph.Text,"drawing-text-apply",enabled=textInput.isNotBlank())
                    }
                    StudioPanel.Transform->{
                        StudioText(if(engine.selection.isEmpty())"Select objects on the canvas first. Use the move tool to drag the selection."else"${engine.selection.size} selected object(s)",p,13,muted=true,maxLines=4)
                        StudioPill(p,"Select objects",{chooseTool("select.rect")},Modifier.fillMaxWidth(),glyph=StudioGlyph.Select)
                        StudioPill(p,"Select all objects",{mutate{engine.selectAll()}},Modifier.fillMaxWidth(),glyph=StudioGlyph.Select)
                        StudioPill(p,"Align selection to centre",{mutate{engine.alignSelection()}},Modifier.fillMaxWidth(),glyph=StudioGlyph.Transform,enabled=engine.selection.isNotEmpty())
                        StudioButtonRow(p,listOf("Move left" to {mutate{engine.transformSelection(dx=-.025)}},
                            "Move right" to {mutate{engine.transformSelection(dx=.025)}}))
                        StudioButtonRow(p,listOf("Move up" to {mutate{engine.transformSelection(dy=-.025)}},
                            "Move down" to {mutate{engine.transformSelection(dy=.025)}}))
                        StudioButtonRow(p,listOf("Scale −" to {mutate{engine.transformSelection(scale=.9)}},
                            "Scale +" to {mutate{engine.transformSelection(scale=1.1)}}))
                        StudioButtonRow(p,listOf("Rotate −15°" to {mutate{engine.transformSelection(rotation=-15.0)}},
                            "Rotate +15°" to {mutate{engine.transformSelection(rotation=15.0)}}))
                        StudioButtonRow(p,listOf("Flip horizontal" to {mutate{engine.transformSelection(flipX=true)}},
                            "Flip vertical" to {mutate{engine.transformSelection(flipY=true)}}))
                        StudioButtonRow(p,listOf("Warp left" to {mutate{engine.warpSelection(horizontal=-.15)}},"Warp right" to {mutate{engine.warpSelection(horizontal=.15)}}))
                        StudioButtonRow(p,listOf("Warp up" to {mutate{engine.warpSelection(horizontal=0.0,vertical=-.15)}},"Warp down" to {mutate{engine.warpSelection(horizontal=0.0,vertical=.15)}}))
                        StudioPill(p,"Move selection on canvas",{mutate{engine.selectTool("transform.move")};panel=null;library=false},Modifier.fillMaxWidth(),glyph=StudioGlyph.Transform)
                        StudioPill(p,"Delete selected objects",{mutate{engine.deleteSelection()};panel=null},Modifier.fillMaxWidth(),glyph=StudioGlyph.Trash,enabled=engine.selection.isNotEmpty())
                    }
                    StudioPanel.Paper->{
                        StudioText("Canvas size in pixels",p,14,strong=true)
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                            StudioField(p,widthInput.ifEmpty{document.width.toString()},{widthInput=it.filter(Char::isDigit).take(5)},"Width","drawing-paper-width",Modifier.weight(1f))
                            StudioField(p,heightInput.ifEmpty{document.height.toString()},{heightInput=it.filter(Char::isDigit).take(5)},"Height","drawing-paper-height",Modifier.weight(1f))
                        }
                        StudioPill(p,"Apply canvas size",{
                            val w=widthInput.toIntOrNull()?:document.width;val h=heightInput.toIntOrNull()?:document.height
                            mutate{engine.setCanvasSize(w,h)}
                        },Modifier.fillMaxWidth(),true,StudioGlyph.Check,"drawing-paper-apply")
                        StudioText("Paper colour",p,14,strong=true)
                        StudioColourEditor(p,document.background,{mutate{engine.setBackground(it)}},tagPrefix="drawing-paper-colour")
                        StudioPill(p,if(document.paperTexture)"Textured paper: On"else"Textured paper: Off",{mutate{engine.setPaperTexture(!document.paperTexture)}},Modifier.fillMaxWidth(),document.paperTexture,StudioGlyph.Paper,"drawing-paper-texture")
                    }
                    StudioPanel.Effects->{
                        DrawingCatalog.tools.filter{it.id.startsWith("effect.")}.forEach{tool->StudioToolRow(p,tool,false,tool.id in document.favorites,{chooseTool(tool.id)},{mutate{engine.toggleFavorite(tool.id)}})}
                    }
                    StudioPanel.Stylus->{
                        StudioText("These preferences apply when the input device supplies real pressure or tilt. Touch remains available.",p,13,muted=true,maxLines=4)
                        StudioPill(p,if(brush.pressure)"Pressure: On"else"Pressure: Off",{mutate{engine.setBrush(pressure=!brush.pressure)}},Modifier.fillMaxWidth(),brush.pressure,StudioGlyph.Pencil,"drawing-pressure")
                        StudioPill(p,if(brush.tilt)"Tilt: On"else"Tilt: Off",{mutate{engine.setBrush(tilt=!brush.tilt)}},Modifier.fillMaxWidth(),brush.tilt,StudioGlyph.Pencil,"drawing-tilt")
                    }
                    StudioPanel.Frames->{
                        StudioButtonRow(p,listOf("Add frame" to {mutate{engine.addFrame()}},"Duplicate" to {mutate{engine.duplicateFrame()}}))
                        var frameName by remember(activeFrame.id){mutableStateOf(activeFrame.name)}
                        StudioField(p,frameName,{frameName=it},"Frame name","drawing-frame-name")
                        StudioPill(p,"Rename frame",{if(frameName.isNotBlank())mutate{engine.setFrameName(frameName)}},small=true)
                        StudioButtonRow(p,listOf("Earlier" to {mutate{engine.reorderFrame(activeFrame.id,(document.frames.indexOf(activeFrame)-1).coerceAtLeast(0))}},"Later" to {mutate{engine.reorderFrame(activeFrame.id,(document.frames.indexOf(activeFrame)+1).coerceAtMost(document.frames.lastIndex))}}))
                        StudioPill(p,if(document.onionSkin)"Onion skin: On"else"Onion skin: Off",{mutate{engine.setOnionSkin(!document.onionSkin)}},Modifier.fillMaxWidth(),document.onionSkin,StudioGlyph.Layers,"drawing-onion")
                        document.frames.forEachIndexed{index,frame->
                            Row(Modifier.fillMaxWidth().studioSurface(p,RoundedCornerShape(11.dp),document.activeFrameId==frame.id).padding(7.dp),verticalAlignment=Alignment.CenterVertically){
                                StudioText("${index+1}. ${frame.name} · ${frame.durationMs} ms",p,14,Modifier.weight(1f).clickable(role=Role.Button){mutate{engine.selectFrame(frame.id)}},strong=true,color=if(document.activeFrameId==frame.id)Color(0xfff6efda)else p.ink)
                                StudioIconButton(p,StudioGlyph.Trash,"Delete frame","drawing-frame-delete-${frame.id}",{frameDelete=frame.id;panel=StudioPanel.ConfirmFrameDelete},size=29.dp,enabled=document.frames.size>1)
                            }
                        }
                        StudioSlider(p,"Frame duration",activeFrame.durationMs.toDouble(),50.0..2000.0,{mutate{engine.setFrameDuration(it.roundToInt())}},Modifier.fillMaxWidth(),"drawing-frame-duration",format={"${it.roundToInt()} ms"})
                        StudioPill(p,"Play animation",{panel=StudioPanel.Playback},Modifier.fillMaxWidth(),true,StudioGlyph.Play,"drawing-play")
                        StudioPill(p,"Export GIF (up to 512 px)",{panel=null;launchExport("gif")},Modifier.fillMaxWidth(),glyph=StudioGlyph.Export,tag="drawing-frame-export-gif")
                    }
                    StudioPanel.Playback->{StudioPlayback(p,document);StudioPill(p,"Export GIF (up to 512 px)",{panel=null;launchExport("gif")},Modifier.fillMaxWidth(),glyph=StudioGlyph.Export,tag="drawing-playback-export")}
                    StudioPanel.ImportExport->{
                        StudioText("Import actual content. Images, RGB/RGBA PSD composites and supported basic SVG artwork become editable image objects. PSD layers are flattened; unsupported PSD modes and SVG constructs are rejected. Animated raster images import a still frame; .gdraw retains editable layers and frames.",p,13,muted=true,maxLines=6)
                        StudioActionList(p,listOf(
                            StudioAction("Import PNG, JPEG or WebP",StudioGlyph.Import,"drawing-import-image"){panel=null;library=false;launchImage()},
                            StudioAction("Import PSD (RGB composite)",StudioGlyph.Import,"drawing-import-psd"){panel=null;library=false;launchSpecial("psd")},
                            StudioAction("Import basic SVG artwork",StudioGlyph.Vector,"drawing-import-svg"){panel=null;library=false;launchSpecial("svg")},
                            StudioAction("Import editable drawing",StudioGlyph.Import,"drawing-import-document"){panel=null;library=false;launchDrawing()},
                            StudioAction("Export PNG",StudioGlyph.Export,"drawing-export-png"){panel=null;launchExport("png")},
                            StudioAction("Export SVG artwork (rendered)",StudioGlyph.Vector,"drawing-export-svg"){panel=null;launchExport("svg")},
                            StudioAction("Export PSD (flattened, up to 2048 px)",StudioGlyph.Export,"drawing-export-psd"){panel=null;launchExport("psd")},
                            StudioAction("Export animated GIF (up to 512 px)",StudioGlyph.Animation,"drawing-export-gif"){panel=null;launchExport("gif")},
                            StudioAction("Share actual drawing PNG",StudioGlyph.Export,"drawing-share-png"){panel=null;sharePng()},
                            StudioAction("Export editable drawing",StudioGlyph.Save,"drawing-export-editable"){panel=null;launchExport("gdraw")}
                        ))
                    }
                    StudioPanel.Presets->{
                        StudioField(p,presetInput,{presetInput=it},"Preset name","drawing-preset-name")
                        StudioPill(p,"Save current preset",{if(presetInput.isNotBlank()&&mutate{engine.savePreset(presetInput.trim())})presetInput=""},Modifier.fillMaxWidth(),true,StudioGlyph.Plus,"drawing-preset-save",enabled=presetInput.isNotBlank())
                        if(document.presets.isEmpty())StudioText("Your saved brushes appear here.",p,13,muted=true,maxLines=3)
                        document.presets.forEach{preset->
                            Row(Modifier.fillMaxWidth().studioSurface(p,RoundedCornerShape(12.dp)).padding(7.dp),verticalAlignment=Alignment.CenterVertically){
                                StudioGlyphView(studioToolGlyph(preset.toolId),p.gold,Modifier.size(25.dp))
                                Column(Modifier.weight(1f).clickable(role=Role.Button){mutate{engine.applyPreset(preset.id)};panel=null;library=false}.padding(horizontal=6.dp)){
                                    StudioText(preset.name,p,15,strong=true);StudioText("${preset.size.roundToInt()} px · ${(preset.opacity*100).roundToInt()}%",p,11,muted=true)
                                }
                                StudioIconButton(p,StudioGlyph.Trash,"Remove preset","drawing-preset-delete-${preset.id}",{mutate{engine.deletePreset(preset.id)}},size=31.dp)
                            }
                        }
                    }
                    StudioPanel.Settings->StudioActionList(p,listOf(
                        StudioAction("Canvas & Paper",StudioGlyph.Paper,"drawing-settings-paper"){widthInput=document.width.toString();heightInput=document.height.toString();panel=StudioPanel.Paper},
                        StudioAction("Rulers & Perspective",StudioGlyph.Guides,"drawing-settings-guides"){panel=StudioPanel.Guides},
                        StudioAction("Stylus & Gestures",StudioGlyph.Pencil,"drawing-settings-stylus"){panel=StudioPanel.Stylus},
                        StudioAction("Image Effects",StudioGlyph.Effects,"drawing-settings-effects"){panel=StudioPanel.Effects},
                        StudioAction("Custom Presets",StudioGlyph.Sliders,"drawing-settings-presets"){panel=StudioPanel.Presets}
                    ))
                    StudioPanel.Anchors->{
                        val paths=engine.document.activeLayer.objects.filter{it.kind=="path"}
                        if(paths.isEmpty())StudioText("Draw a vector path before editing its anchors.",p,13,muted=true,maxLines=3)
                        paths.forEachIndexed{index,obj->StudioPill(p,"Path ${index+1} · ${obj.points.size} anchors",{anchorObjectId=obj.id;anchorIndex=0},Modifier.fillMaxWidth(),chosen=anchorObjectId==obj.id,glyph=StudioGlyph.Vector)}
                        paths.firstOrNull{it.id==anchorObjectId}?.let{obj->
                            val i=anchorIndex.coerceIn(0,obj.points.lastIndex);val point=obj.points[i]
                            StudioText("Anchor ${i+1} of ${obj.points.size}",p,14,strong=true)
                            StudioButtonRow(p,listOf("Previous anchor" to {anchorIndex=(i-1).coerceAtLeast(0)},"Next anchor" to {anchorIndex=(i+1).coerceAtMost(obj.points.lastIndex)}))
                            StudioSlider(p,"Anchor X",point.x,0.0..1.0,{value->mutate{engine.moveAnchor(obj.id,i,point.copy(x=value))}},Modifier.fillMaxWidth(),"drawing-anchor-x")
                            StudioSlider(p,"Anchor Y",point.y,0.0..1.0,{value->mutate{engine.moveAnchor(obj.id,i,point.copy(y=value))}},Modifier.fillMaxWidth(),"drawing-anchor-y")
                        }
                    }
                    StudioPanel.SearchFilters->{
                        StudioText("Limit your tool search to a real group.",p,13,muted=true)
                        StudioFilter.entries.forEach{item->StudioPill(p,item.label,{filter=item;panel=null},Modifier.fillMaxWidth(),filter==item,item.glyph,"drawing-search-scope-${item.id}")}
                    }
                    StudioPanel.ReplaceDrawing->{
                        StudioText("Importing this editable file replaces the contents of the current drawing. The current note identity is retained; unsaved changes will be lost.",p,14,maxLines=6)
                        StudioPill(p,"Replace drawing",{val imported=pendingImport;pendingImport=null;if(imported!=null&&mutate{engine.replaceDocument(imported)})message="Editable drawing imported";panel=null;library=false},Modifier.fillMaxWidth(),true,StudioGlyph.Import,"drawing-replace-confirm")
                        StudioPill(p,"Cancel",{pendingImport=null;panel=null},Modifier.fillMaxWidth(),tag="drawing-replace-cancel")
                    }
                    StudioPanel.Discard->{
                        StudioText("You have unsaved changes. Save the editable drawing before leaving, or discard only this unsaved session.",p,14,maxLines=5)
                        StudioPill(p,"Save and leave",{panel=null;save(true)},Modifier.fillMaxWidth(),true,StudioGlyph.Save,"drawing-save-leave")
                        StudioPill(p,"Discard unsaved changes",{panel=null;onBack()},Modifier.fillMaxWidth(),glyph=StudioGlyph.Trash,tag="drawing-discard")
                        StudioPill(p,"Keep drawing",{panel=null},Modifier.fillMaxWidth())
                    }
                    StudioPanel.ConfirmLayerDelete->{
                        StudioText("Delete this layer and its contents from the current drawing? You can undo the change.",p,13,maxLines=5)
                        StudioPill(p,"Delete layer",{layerDelete?.let{id->mutate{engine.removeLayer(id)}};layerDelete=null;panel=StudioPanel.Layers},Modifier.fillMaxWidth(),glyph=StudioGlyph.Trash,tag="drawing-layer-delete-confirm")
                        StudioPill(p,"Cancel",{layerDelete=null;panel=StudioPanel.Layers},Modifier.fillMaxWidth())
                    }
                    StudioPanel.ConfirmFrameDelete->{
                        StudioText("Delete this animation frame and its layers? You can undo the change.",p,13,maxLines=5)
                        StudioPill(p,"Delete frame",{frameDelete?.let{id->mutate{engine.removeFrame(id)}};frameDelete=null;panel=StudioPanel.Frames},Modifier.fillMaxWidth(),glyph=StudioGlyph.Trash)
                        StudioPill(p,"Cancel",{frameDelete=null;panel=StudioPanel.Frames},Modifier.fillMaxWidth())
                    }
                }
            }
        }
    }
}
private data class StudioHeaderAction(val glyph:StudioGlyph,val label:String,val tag:String,val selected:Boolean,val action:()->Unit)
private data class StudioAction(val label:String,val glyph:StudioGlyph,val tag:String,val action:()->Unit)

@Composable private fun StudioLibrary(p:StudioPalette,document:DrawingDocument,query:String,onQuery:(String)->Unit,filter:StudioFilter,
    onFilter:(StudioFilter)->Unit,currentTool:String,onBack:()->Unit,onCanvas:()->Unit,onTool:(String)->Unit,onCategory:(DrawingCategory)->Unit,
    onFavorite:(String)->Unit,onOpenPanel:(StudioPanel)->Unit,onApplyPreset:(String)->Unit,onPack:(String)->Unit,onFullscreen:()->Unit) {
    Box(Modifier.fillMaxSize().testTag("drawing-library")){
    Image(painterResource(R.drawable.drawing_branches_left),contentDescription=null,modifier=Modifier.align(Alignment.BottomStart).width(88.dp).height(78.dp).padding(bottom=45.dp),contentScale=ContentScale.Fit)
    Image(painterResource(R.drawable.drawing_branches_right),contentDescription=null,modifier=Modifier.align(Alignment.BottomEnd).width(77.dp).height(78.dp).padding(bottom=45.dp),contentScale=ContentScale.Fit)
    Column(Modifier.fillMaxSize()){
        Box{
            Image(painterResource(R.drawable.drawing_branches_top),contentDescription=null,modifier=Modifier.align(Alignment.TopCenter).width(105.dp).height(25.dp),contentScale=ContentScale.Fit)
            StudioHeader(p,"Grapsee Drawing Studio","Complete Tools Library",onBack){
                StudioIconButton(p,StudioGlyph.Star,"Favourite tools","drawing-library-favourites",{onFilter(StudioFilter.Favourites)},size=29.dp,hitSize=44.dp,selected=filter==StudioFilter.Favourites)
                StudioIconButton(p,StudioGlyph.Fit,"Full canvas","drawing-library-focus",onFullscreen,size=29.dp,hitSize=44.dp)
                StudioIconButton(p,StudioGlyph.Settings,"Studio settings","drawing-library-settings",{onOpenPanel(StudioPanel.Settings)},size=29.dp,hitSize=44.dp)
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal=11.dp,vertical=3.dp).studioSurface(p,RoundedCornerShape(50)).heightIn(min=41.dp).padding(horizontal=10.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
            StudioGlyphView(StudioGlyph.Search,p.gold,Modifier.size(20.dp))
            BasicTextField(value=query,onValueChange=onQuery,modifier=Modifier.weight(1f).testTag("drawing-search"),singleLine=true,
                textStyle=TextStyle(color=p.ink,fontSize=13.sp,fontFamily=FontFamily.Serif),cursorBrush=SolidColor(p.gold),
                decorationBox={inner->Box{if(query.isEmpty())StudioText("Search tools, brushes, effects, or actions…",p,12,muted=true);inner()}})
            if(query.isNotEmpty())StudioIconButton(p,StudioGlyph.Close,"Clear search","drawing-clear-search",{onQuery("")},size=26.dp)
            else StudioIconButton(p,StudioGlyph.Sliders,"Search filters","drawing-search-filters",{onOpenPanel(StudioPanel.SearchFilters)},size=26.dp)
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal=10.dp,vertical=5.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
            StudioFilter.entries.forEach{item->StudioPill(p,item.label,{onQuery("");onFilter(item)},chosen=filter==item,glyph=item.glyph,tag="drawing-filter-${item.id}",small=true)}
        }
        Column(Modifier.fillMaxWidth().weight(1f).testTag("drawing-library-scroll").verticalScroll(rememberScrollState()).padding(horizontal=10.dp,vertical=3.dp),
            verticalArrangement=Arrangement.spacedBy(5.dp)){
            val recent=document.recent.mapNotNull{DrawingCatalog.find(it)}.distinctBy{it.id}
            val favourites=document.favorites.mapNotNull{DrawingCatalog.find(it)}.distinctBy{it.id}
            if(filter==StudioFilter.All&&query.isBlank()){
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                    StudioSmallShelf(p,"Recent Tools",StudioGlyph.Clock,recent.take(5),Modifier.weight(1.28f),
                        {onFilter(StudioFilter.Recent)},onTool,"No tools used yet.")
                    StudioSmallShelf(p,"Favourites",StudioGlyph.Star,favourites.take(4),Modifier.weight(1f),
                        {onFilter(StudioFilter.Favourites)},onTool,"Star tools to keep them here.")
                }
                Row(Modifier.padding(vertical=5.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                    StudioGlyphView(StudioGlyph.Grid,p.gold,Modifier.size(17.dp));StudioText("Tool Categories",p,17,strong=true)
                }
                val categories=DrawingCatalog.categories
                categories.chunked(2).forEach{pair->
                    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                        pair.forEach{cat->StudioCategoryCard(p,cat,{onCategory(cat)},Modifier.weight(1f))}
                    }
                }
            }else if(filter==StudioFilter.Custom){
                StudioPill(p,"Create a preset",{onOpenPanel(StudioPanel.Presets)},Modifier.fillMaxWidth(),true,StudioGlyph.Plus,"drawing-custom-create")
                if(document.presets.isEmpty())StudioText("Save your own brush settings from the canvas.",p,14,muted=true,maxLines=3)
                document.presets.filter{query.isBlank()||it.name.contains(query,ignoreCase=true)}.forEach{preset->StudioActionRow(p,preset.name,studioToolGlyph(preset.toolId),"drawing-custom-${preset.id}",{onApplyPreset(preset.id)},subtitle="${preset.size.roundToInt()} px · ${(preset.opacity*100).roundToInt()}% opacity")}
            }else if(filter==StudioFilter.Packs){
                DrawingCatalog.families.filter{query.isBlank()||it.contains(query,ignoreCase=true)}.forEach{family->
                    val count=DrawingCatalog.tools.count{it.family==family&&it.kind in setOf("stroke","erase","blend","stamp")}
                    StudioActionRow(p,family,StudioGlyph.Brush,"drawing-pack-${studioSlug(family)}",{onPack(family)},"${count} installed tools")
                }
            }else{
                val source=when(filter){StudioFilter.Recent->recent;StudioFilter.Favourites->favourites;else->DrawingCatalog.tools}
                val results=source.filter{tool->query.isBlank()||("${tool.name} ${tool.description} ${tool.family} ${DrawingCatalog.categories.firstOrNull{it.id==tool.categoryId}?.name.orEmpty()}").contains(query.trim(),ignoreCase=true)}
                StudioText(if(query.isBlank())filter.label else "${results.size} tools found",p,17,strong=true)
                if(results.isEmpty())StudioText("No matching tools. Try another name or category.",p,13,muted=true,maxLines=3)
                results.forEach{tool->StudioToolRow(p,tool,currentTool==tool.id,tool.id in document.favorites,{onTool(tool.id)},{onFavorite(tool.id)})}
            }
        }
        // The bottom rail has six real destinations. Layers/colour/settings
        // open an actual panel in the same document, never a redirect to Home.
        Row(Modifier.fillMaxWidth().studioSurface(p,RoundedCornerShape(topStart=23.dp,topEnd=23.dp)).padding(5.dp),horizontalArrangement=Arrangement.spacedBy(3.dp)){
            listOf(
                StudioAction("Canvas",StudioGlyph.Home,"drawing-library-canvas",onCanvas),
                StudioAction("Tools",StudioGlyph.Grid,"drawing-library-tools"){onFilter(StudioFilter.All);onQuery("")},
                StudioAction("Brushes",StudioGlyph.Brush,"drawing-library-brushes"){onOpenPanel(StudioPanel.Brushes)},
                StudioAction("Layers",StudioGlyph.Layers,"drawing-library-layers"){onOpenPanel(StudioPanel.Layers)},
                StudioAction("Colour",StudioGlyph.Colour,"drawing-library-colour"){onOpenPanel(StudioPanel.Colour)},
                StudioAction("Settings",StudioGlyph.Settings,"drawing-library-settings-tab"){onOpenPanel(StudioPanel.Settings)}
            ).forEach{action->
                val chosen=action.glyph==StudioGlyph.Grid
                Column(Modifier.weight(1f).heightIn(min=49.dp).then(if(chosen)Modifier.studioSurface(p,RoundedCornerShape(13.dp),true)else Modifier)
                    .testTag(action.tag).semantics{selected=chosen}.clickable(role=Role.Button,onClick=action.action).padding(vertical=5.dp),
                    horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                    StudioGlyphView(action.glyph,if(chosen)Color(0xfff8f1d4)else p.gold,Modifier.size(23.dp))
                    StudioText(action.label,p,11,strong=chosen,center=true,color=if(chosen)Color(0xfff8f1d4)else p.ink)
                }
            }
        }
    }
    }
}
@Composable private fun StudioSmallShelf(p:StudioPalette,title:String,glyph:StudioGlyph,tools:List<DrawingTool>,modifier:Modifier,
    onViewAll:()->Unit,onTool:(String)->Unit,emptyText:String) {
    Column(modifier.studioSurface(p,RoundedCornerShape(11.dp)).padding(5.dp),verticalArrangement=Arrangement.spacedBy(5.dp)){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(3.dp)){
            StudioGlyphView(glyph,p.gold,Modifier.size(15.dp));StudioText(title,p,13,Modifier.weight(1f),strong=true)
            Row(Modifier.clickable(role=Role.Button,onClick=onViewAll).heightIn(min=22.dp),verticalAlignment=Alignment.CenterVertically){
                StudioText("View All",p,9);StudioGlyphView(StudioGlyph.Chevron,p.gold,Modifier.size(13.dp))
            }
        }
        if(tools.isEmpty())Box(Modifier.fillMaxWidth().height(43.dp),contentAlignment=Alignment.CenterStart){StudioText(emptyText,p,11,maxLines=3,muted=true)}
        else Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(4.dp)){
            tools.forEach{tool->
                Column(Modifier.width(48.dp).height(53.dp).studioSurface(p,RoundedCornerShape(9.dp)).testTag("drawing-shelf-${tool.id}")
                    .clickable(role=Role.Button){onTool(tool.id)}.padding(3.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                    StudioGlyphView(studioToolGlyph(tool.id),p.gold,Modifier.size(24.dp),ornament=true)
                    StudioText(tool.name,p,9,center=true,maxLines=2)
                }
            }
        }
    }
}
@Composable private fun StudioCategoryArtwork(category:DrawingCategory,p:StudioPalette,modifier:Modifier) {
    // Isolated noninteractive icon artwork from the user's reference. The card
    // and its controls are native; this is not a screenshot of a card.
    val resource=when(category.id){
        "pencils"->R.drawable.drawing_category_pencils;"ink"->R.drawable.drawing_category_ink
        "painting"->R.drawable.drawing_category_painting;"textured"->R.drawable.drawing_category_textured
        "erasing"->R.drawable.drawing_category_erasing;"colour"->R.drawable.drawing_category_colour
        "shapes"->R.drawable.drawing_category_shapes;"vector"->R.drawable.drawing_category_vector
        "selection"->R.drawable.drawing_category_selection;"layers"->R.drawable.drawing_category_layers
        "transform"->R.drawable.drawing_category_transform;"guides"->R.drawable.drawing_category_guides
        "canvas"->R.drawable.drawing_category_canvas;"text"->R.drawable.drawing_category_text
        "diagrams"->R.drawable.drawing_category_diagrams;"effects"->R.drawable.drawing_category_effects
        "materials"->R.drawable.drawing_category_materials;"stylus"->R.drawable.drawing_category_stylus
        "animation"->R.drawable.drawing_category_animation;"import-export"->R.drawable.drawing_category_import_export
        "presets"->R.drawable.drawing_category_presets;else->null
    }
    if(resource!=null)Image(painterResource(resource),contentDescription=null,modifier=modifier,contentScale=ContentScale.Fit)
    else StudioGlyphView(studioCategoryGlyph(category),p.gold,modifier,ornament=true)
}
@Composable private fun StudioCategoryCard(p:StudioPalette,category:DrawingCategory,onClick:()->Unit,modifier:Modifier=Modifier) {
    Row(modifier.heightIn(min=43.dp).studioSurface(p,RoundedCornerShape(8.dp)).testTag("drawing-category-${category.id}")
        .clickable(role=Role.Button,onClick=onClick).padding(horizontal=6.dp,vertical=5.dp),
        horizontalArrangement=Arrangement.spacedBy(5.dp),verticalAlignment=Alignment.CenterVertically){
        StudioCategoryArtwork(category,p,Modifier.size(34.dp))
        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(1.dp)){
            StudioText(category.name,p,13,strong=true,maxLines=2)
            StudioText(category.description,p,10,serif=false,muted=true,maxLines=2)
        }
        StudioGlyphView(StudioGlyph.Chevron,p.gold,Modifier.size(13.dp))
    }
}

@Composable private fun StudioDialog(p:StudioPalette,heading:String,onClose:()->Unit,tag:String,body:@Composable ColumnScope.()->Unit){
    Dialog(onDismissRequest=onClose,properties=DialogProperties(usePlatformDefaultWidth=false)){
        Column(Modifier.fillMaxWidth(.96f).heightIn(max=650.dp).studioSurface(p,RoundedCornerShape(24.dp)).padding(13.dp).testTag(tag),
            verticalArrangement=Arrangement.spacedBy(8.dp)){
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                StudioText(heading,p,21,Modifier.weight(1f),strong=true,maxLines=2)
                StudioIconButton(p,StudioGlyph.Close,"Close panel","drawing-close-panel",onClose,size=34.dp)
            }
            Column(Modifier.fillMaxWidth().weight(1f,fill=false).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(8.dp),content=body)
        }
    }
}
@Composable private fun StudioField(p:StudioPalette,value:String,onValue:(String)->Unit,placeholder:String,tag:String,modifier:Modifier=Modifier,single:Boolean=true){
    BasicTextField(value=value,onValueChange=onValue,modifier.fillMaxWidth().heightIn(min=if(single)43.dp else 90.dp).studioSurface(p,RoundedCornerShape(10.dp)).padding(11.dp).testTag(tag),
        singleLine=single,textStyle=TextStyle(color=p.ink,fontSize=15.sp,fontFamily=FontFamily.Serif),cursorBrush=SolidColor(p.gold),
        decorationBox={inner->Box{if(value.isEmpty())StudioText(placeholder,p,14,muted=true);inner()}})
}
@Composable private fun StudioActionRow(p:StudioPalette,label:String,glyph:StudioGlyph,tag:String,onClick:()->Unit,subtitle:String?=null) {
    Row(Modifier.fillMaxWidth().heightIn(min=46.dp).studioSurface(p,RoundedCornerShape(11.dp)).testTag(tag).clickable(role=Role.Button,onClick=onClick)
        .padding(horizontal=9.dp,vertical=6.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
        StudioGlyphView(glyph,p.gold,Modifier.size(28.dp),ornament=true)
        Column(Modifier.weight(1f)){
            StudioText(label,p,15,strong=true,maxLines=2)
            if(subtitle!=null)StudioText(subtitle,p,12,muted=true,maxLines=3)
        }
        StudioGlyphView(StudioGlyph.Chevron,p.gold,Modifier.size(17.dp))
    }
}
@Composable private fun StudioActionList(p:StudioPalette,items:List<StudioAction>){items.forEach{StudioActionRow(p,it.label,it.glyph,it.tag,it.action)}}
@Composable private fun StudioToolRow(p:StudioPalette,tool:DrawingTool,chosen:Boolean,favourite:Boolean,onClick:()->Unit,onFavorite:()->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=50.dp).studioSurface(p,RoundedCornerShape(12.dp),chosen).padding(7.dp),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
        Row(Modifier.weight(1f).testTag("drawing-tool-${tool.id}").semantics{selected=chosen}.clickable(role=Role.Button,onClick=onClick),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            StudioGlyphView(studioToolGlyph(tool.id),if(chosen)Color(0xfff8f1d4)else p.gold,Modifier.size(30.dp),ornament=true)
            Column(Modifier.weight(1f)){StudioText(tool.name,p,15,strong=true,color=if(chosen)Color(0xfff8f1d4)else p.ink);StudioText(tool.description,p,12,maxLines=3,color=if(chosen)Color(0xffe8e4ce)else p.muted)}
        }
        StudioIconButton(p,StudioGlyph.Star,if(favourite)"Remove favourite ${tool.name}"else"Favourite ${tool.name}","drawing-favourite-${tool.id}",onFavorite,size=32.dp,selected=favourite)
    }
}
@Composable private fun StudioButtonRow(p:StudioPalette,actions:List<Pair<String,()->Unit>>){
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(5.dp)){actions.forEach{(label,action)->StudioPill(p,label,action,Modifier.weight(1f),small=true)}}
}
@Composable private fun StudioColourEditor(p:StudioPalette,hex:String,onChange:(String)->Unit,tagPrefix:String){
    val rgba=runCatching{android.graphics.Color.parseColor(hex)}.getOrDefault(android.graphics.Color.BLACK)
    val red=android.graphics.Color.red(rgba);val green=android.graphics.Color.green(rgba);val blue=android.graphics.Color.blue(rgba)
    val colors=listOf("#1C2219","#536724","#9BA839","#F6E9C9","#FFFFFF","#222D45","#385E85","#4C9DAD","#D6A044","#B35D45","#DC809C","#9A73A3","#2E7B50","#E4CD65","#866341","#111111")
    colors.chunked(8).forEach{line->
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
            line.forEach{value->
                val chosen=hex.equals(value,true)
                Box(Modifier.size(31.dp).clip(CircleShape).background(studioHex(value)).border(if(chosen)2.dp else .7.dp,
                    if(chosen)p.gold else p.border,CircleShape).testTag("$tagPrefix-${value.removePrefix("#").lowercase()}")
                    .semantics{contentDescription="Colour $value";selected=chosen}.clickable(role=Role.Button){onChange(value)})
            }
        }
    }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Box(Modifier.size(50.dp).clip(RoundedCornerShape(9.dp)).background(studioHex(hex)).border(1.dp,p.gold,RoundedCornerShape(9.dp)))
        Column(Modifier.weight(1f)){
            StudioText(hex.uppercase(),p,15,strong=true)
            StudioSlider(p,"Red",red.toDouble(),0.0..255.0,{onChange(studioRgb(it.roundToInt(),green,blue))},Modifier.fillMaxWidth(),"$tagPrefix-red",format={it.roundToInt().toString()})
            StudioSlider(p,"Green",green.toDouble(),0.0..255.0,{onChange(studioRgb(red,it.roundToInt(),blue))},Modifier.fillMaxWidth(),"$tagPrefix-green",format={it.roundToInt().toString()})
            StudioSlider(p,"Blue",blue.toDouble(),0.0..255.0,{onChange(studioRgb(red,green,it.roundToInt()))},Modifier.fillMaxWidth(),"$tagPrefix-blue",format={it.roundToInt().toString()})
        }
    }
}
@Composable private fun StudioBrushPreview(p:StudioPalette,tool:String,color:Color,strokeSize:Double,opacity:Double,modifier:Modifier){
    Canvas(modifier){
        val ink=if(p.dark&&color.red+color.green+color.blue<.5f)p.gold else color
        val path=Path().apply{moveTo(size.width*.08f,size.height*.74f);cubicTo(size.width*.35f,size.height*.05f,size.width*.59f,size.height*.78f,size.width*.94f,size.height*.24f)}
        val width=(size.height*(strokeSize/70.0).coerceIn(.10,.48)).toFloat()
        if(tool.startsWith("texture.")||tool.startsWith("pencil.")){
            for(i in 0..65){val x=size.width*(.08f+(i%22)*.04f);val y=size.height*(.70f-.36f*kotlin.math.sin(x/size.width*5f))+((i*37)%5-2)*width*.27f;drawCircle(ink.copy(alpha=opacity.toFloat()*.60f),width*.13f,Offset(x,y))}
        }else drawPath(path,ink.copy(alpha=opacity.toFloat()),style=Stroke(width,cap=StrokeCap.Round))
    }
}
@Composable private fun StudioPlayback(p:StudioPalette,document:DrawingDocument){
    var index by remember(document){mutableIntStateOf(0)}
    var playing by remember{mutableStateOf(true)}
    var bitmap by remember{mutableStateOf<Bitmap?>(null)}
    var error by remember{mutableStateOf<String?>(null)}
    // One frame at a time, bounded preview. Does not mutate the current frame.
    LaunchedEffect(document,index,playing){
        try{
            val next=withContext(Dispatchers.Default){DrawingRaster.render(document,document.frames[index.coerceIn(0,document.frames.lastIndex)].id,720)}
            bitmap=next;error=null
            if(playing&&document.frames.size>1){delay(document.frames[index.coerceIn(0,document.frames.lastIndex)].durationMs.toLong().coerceIn(40L,10000L));index=(index+1)%document.frames.size}
        }catch(e:kotlinx.coroutines.CancellationException){throw e}
        catch(e:Exception){error=e.message?:"Frame preview unavailable"}
    }
    Box(Modifier.fillMaxWidth().heightIn(min=160.dp,max=330.dp).clip(RoundedCornerShape(12.dp)).background(studioHex(document.background)),contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),contentDescription="Animation frame ${index+1}",modifier=Modifier.fillMaxWidth().heightIn(max=330.dp),contentScale=ContentScale.Fit)}
        if(error!=null)StudioText(error.orEmpty(),p,13,maxLines=3)
    }
    StudioText("Frame ${index+1} of ${document.frames.size}",p,14,center=true)
    StudioButtonRow(p,listOf("Previous" to {playing=false;index=(index-1+document.frames.size)%document.frames.size},
        (if(playing)"Pause"else"Play") to {playing=!playing},"Next" to {playing=false;index=(index+1)%document.frames.size}))
}
private fun readBoundedDrawingBytes(stream:java.io.InputStream,max:Int):ByteArray {
    val out=ByteArrayOutputStream();val buffer=ByteArray(16*1024);var count=0
    while(true){val n=stream.read(buffer);if(n<0)break;count+=n;require(count<=max){"Selected file is too large."};out.write(buffer,0,n)}
    return out.toByteArray()
}
@Composable private fun StudioHarmony(p:StudioPalette,hex:String,onChange:(String)->Unit){
    val hsv=FloatArray(3);android.graphics.Color.colorToHSV(runCatching{android.graphics.Color.parseColor(hex)}.getOrDefault(android.graphics.Color.BLACK),hsv)
    val offsets=listOf("Complement" to 180f,"Triad I" to 120f,"Triad II" to 240f,"Analogous" to 30f)
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceEvenly){offsets.forEach{(label,shift)->val shifted=hsv.copyOf();shifted[0]=(shifted[0]+shift)%360f;val rgb=android.graphics.Color.HSVToColor(shifted);val value=studioRgb(android.graphics.Color.red(rgb),android.graphics.Color.green(rgb),android.graphics.Color.blue(rgb));Column(horizontalAlignment=Alignment.CenterHorizontally){Box(Modifier.size(35.dp).clip(CircleShape).background(studioHex(value)).border(.8.dp,p.gold,CircleShape).semantics{contentDescription="$label $value"}.clickable(role=Role.Button){onChange(value)});StudioText(label,p,10,center=true)}}}
}
private fun readDrawingImage(context:android.content.Context,uri:Uri):String {
    val bytes=context.contentResolver.openInputStream(uri)?.use{readBoundedDrawingBytes(it,20*1024*1024)}?:error("The selected image could not be opened.")
    val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
    require(bounds.outWidth>0&&bounds.outHeight>0){"Only supported raster images can be imported (PNG, JPEG or WebP)."}
    require(bounds.outWidth<=32768&&bounds.outHeight<=32768){"Image dimensions are too large."}
    var sample=1;while(maxOf(bounds.outWidth,bounds.outHeight)/sample>1536)sample*=2
    val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})
        ?:error("The image could not be decoded.")
    return try{encodeDrawingBitmap(bitmap)}finally{bitmap.recycle()}
}
private fun encodeDrawingBitmap(bitmap:Bitmap):String {
    var current=bitmap
    try{
        repeat(6){
            val encoded=StudioMedia.png(current)
            if(encoded.size<=2*1024*1024)return Base64.encodeToString(encoded,Base64.NO_WRAP)
            val reduced=Bitmap.createScaledBitmap(current,(current.width*.73).toInt().coerceAtLeast(1),(current.height*.73).toInt().coerceAtLeast(1),true)
            if(current!==bitmap&&current!==reduced)current.recycle();current=reduced
        }
        error("This image is too large for an editable drawing. Choose a smaller image.")
    }finally{if(current!==bitmap)current.recycle()}
}
