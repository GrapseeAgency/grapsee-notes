package com.grapsee.notes

import androidx.compose.foundation.*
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
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.roundToInt

/** Only for creation of a NEW Paper-family sketch. A document, once opened,
 * owns its ink, paper and dimensions regardless of future appearance changes.
 * Legacy creation and opening saved GDRAWs are not changed by this helper. */
internal fun paperDrawingDocument(dark:Boolean):DrawingDocument {
    val profile=AdvancedBrushCatalog.builtIns.single{it.id=="advanced.paper-studio-pen"}
    val settings=profile.settings
    return DrawingDocument(title="Untitled drawing",width=1200,height=1600,
        background=if(dark)"#19192A" else "#FFFFFF",paperTexture=false,
        brush=DrawingBrushPreset(name=profile.name,toolId=profile.baseToolId,size=settings.size,
            color=if(dark)"#BA9CFF" else "#6923DA",opacity=settings.opacity,smoothing=settings.smoothing,advancedBrush=settings),
        advancedBrushState=AdvancedBrushState(selectedId=profile.id,favorites=listOf(profile.id),recent=listOf(profile.id)),
        advancedInputSettings=AdvancedInputSettings(pressureEnabled=true,pencilDoubleTap="eraser",drawingHand="right"),
        favorites=listOf("pencil.graphite","layer.manage","color.palette","path.pen")).normalizedPaperSchema()
}

internal data class PaperDrawingPortraitActions(
    val back:()->Unit,val rename:()->Unit,val undo:()->Unit,val redo:()->Unit,
    val more:()->Unit,val save:()->Unit,val paper:()->Unit,val zoom:()->Unit,
    val focus:(Boolean)->Unit,val brushes:()->Unit,val eraser:()->Unit,val select:()->Unit,
    val layers:()->Unit,val colour:()->Unit,val tools:()->Unit,
    val canvasChanged:()->Unit,val zoomChanged:(Float)->Unit,val sizeChanged:(Double)->Unit
)

private fun paperDrawingInk(hex:String,fallback:Color):Color =
    runCatching{Color(android.graphics.Color.parseColor(hex))}.getOrDefault(fallback)

private fun paperBrushLabel(engine:DrawingEngine):String {
    val current=DrawingCatalog.find(engine.toolId)
    // Saved named advanced brushes and the actual new-document pen retain
    // their stored labels. A different pointer tool shows its real catalog name.
    return if(engine.brush.advancedBrush!=null && engine.brush.toolId==engine.toolId ||
        engine.toolId=="ink.fine" && engine.brush.name=="Studio pen")engine.brush.name
        else current?.name ?: engine.brush.name
}
private fun paperSizeLabel(v:Double):String=if(v<1.0)
    String.format(java.util.Locale.ROOT,"%.1f px",v) else "${v.roundToInt()} px"

@Composable internal fun PaperDrawingCanvasPortrait(
    engine:DrawingEngine,dark:Boolean,revision:Int,zoom:Float,saving:Boolean,focus:Boolean,
    a:PaperDrawingPortraitActions
) {
    val p=GrapseePaperPalette(dark)
    val document=engine.document
    val brush=engine.brush
    BoxWithConstraints(Modifier.fillMaxSize().background(p.background).testTag("paper-drawing-canvas-portrait")){
        val regular=maxWidth>=354.dp&&LocalDensity.current.fontScale<=1.2f
        // Tune only the full reference-sized, normal-text viewport. Compact/large-text
        // layouts retain their original responsive sizing and scrolling.
        val measured=regular&&maxWidth>=380.dp&&maxHeight>=800.dp&&LocalDensity.current.fontScale<=1.05f
        val compactHeight=maxHeight<478.dp
        val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val topGap=(39.dp-safeTop).coerceIn(0.dp,15.dp)
        Column(Modifier.fillMaxSize()){
            if(!focus){
                Spacer(Modifier.height(if(compactHeight)0.dp else topGap))
                PaperDrawingPortraitHeader(p,document.title,saving,engine.canUndo,engine.canRedo,regular,measured,a)
                Spacer(Modifier.height(if(compactHeight)0.dp else 6.dp))
                HorizontalDivider(thickness=.7.dp,color=p.divider)
                PaperSketchbookRow(p,zoom,a,regular,measured)
            }
            // Maintain a real native input viewport; its actual page is fit
            // by DrawingCanvas from document dimensions, never stretched.
            Box(Modifier.weight(1f).fillMaxWidth().background(p.fill)
                .padding(horizontal=if(focus)0.dp else 13.dp)
                .padding(top=if(focus)0.dp else if(compactHeight)6.dp else if(measured)14.5.dp else 15.dp,
                    bottom=if(focus)0.dp else if(compactHeight)6.dp else if(measured)18.dp else 15.dp),
                contentAlignment=Alignment.Center){
                val shape=RoundedCornerShape(4.dp)
                Box(Modifier.fillMaxSize().shadow(if(focus)0.dp else 2.dp,shape,clip=false,
                    ambientColor=if(measured)p.shadow else Color.Black,spotColor=if(measured)p.shadow else Color.Black)
                    .clip(shape).background(p.fill)){
                    DrawingCanvas(engine,Modifier.fillMaxSize().testTag("drawing-canvas"),
                        zoom,a.canvasChanged,a.zoomChanged,modelRevision=revision)
                    if(focus)PaperIconButton("Maximize","Exit focus mode",p,
                        Modifier.align(Alignment.TopEnd).padding(4.dp).testTag("drawing-exit-focus"),action={a.focus(false)})
                }
            }
            if(!focus){
                if(!compactHeight){
                    PaperDrawingBrushRow(p,paperBrushLabel(engine),brush,a,regular,measured)
                    PaperDrawingSizeSlider(p,brush.size,a.sizeChanged,if(regular)(-12).dp else 0.dp)
                }else {
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(horizontal=14.dp),
                        verticalAlignment=Alignment.CenterVertically){
                        PaperText("${paperBrushLabel(engine)} · ${paperSizeLabel(brush.size)}",p,13f,true,
                            Modifier.weight(1f).heightIn(min=48.dp).clickable(role=Role.Button,onClick=a.brushes).padding(vertical=12.dp)
                                .testTag("drawing-expand-brush"),maxLines=2)
                        PaperIconButton("Palette","Colour",p,Modifier.testTag("drawing-compact-colour"),action=a.colour)
                    }
                }
                PaperDrawingPortraitTools(p,engine.toolId,a,regular,compactHeight)
            }
        }
    }
}

@Composable private fun PaperDrawingPortraitHeader(
    p:GrapseePaperPalette,title:String,saving:Boolean,canUndo:Boolean,canRedo:Boolean,
    regular:Boolean,measured:Boolean,a:PaperDrawingPortraitActions
) {
    if(regular){
        Row(Modifier.fillMaxWidth().padding(start=6.dp,end=16.dp).heightIn(min=48.dp),
            verticalAlignment=Alignment.CenterVertically){
            PaperIconButton("ChevronLeft","Back",p,Modifier.testTag("drawing-back"),size=23.dp,action=a.back)
            Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-title")
                .clickable(role=Role.Button,onClick=a.rename),contentAlignment=Alignment.CenterStart){
                // The actual 48dp action targets leave a 127.6dp title slot at 396dp.
                // The small optical fit retains genuine names and a two-line long-title fallback.
                PaperText(title,p,if(measured)16.1f else 16.6f,true,maxLines=2)
            }
            PaperIconButton("Undo2","Undo",p,Modifier.testTag("drawing-undo"),size=20.dp,
                glyphOffsetX=14.dp,enabled=canUndo&&!saving,action=a.undo)
            PaperIconButton("Redo2","Redo",p,Modifier.testTag("drawing-redo"),size=20.dp,
                glyphOffsetX=9.dp,enabled=canRedo&&!saving,action=a.redo)
            PaperIconButton("Ellipsis","Drawing actions",p,Modifier.testTag("drawing-more"),size=20.dp,
                glyphOffsetX=1.dp,action=a.more)
            PaperDrawingSave(p,saving,a.save)
        }
    }else{
        Column(Modifier.fillMaxWidth().padding(horizontal=6.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("ChevronLeft","Back",p,Modifier.testTag("drawing-back"),size=23.dp,action=a.back)
                Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-title")
                    .clickable(role=Role.Button,onClick=a.rename),contentAlignment=Alignment.CenterStart){
                    PaperText(title,p,16.6f,true,maxLines=3)
                }
                PaperDrawingSave(p,saving,a.save)
            }
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),horizontalArrangement=Arrangement.End,
                verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("Undo2","Undo",p,Modifier.testTag("drawing-undo"),size=20.dp,enabled=canUndo&&!saving,action=a.undo)
                PaperIconButton("Redo2","Redo",p,Modifier.testTag("drawing-redo"),size=20.dp,enabled=canRedo&&!saving,action=a.redo)
                PaperIconButton("Ellipsis","Drawing actions",p,Modifier.testTag("drawing-more"),size=20.dp,action=a.more)
            }
        }
    }
}
@Composable private fun PaperDrawingSave(p:GrapseePaperPalette,saving:Boolean,save:()->Unit){
    Box(Modifier.widthIn(min=54.dp).heightIn(min=48.dp).testTag("drawing-save")
        .clickable(enabled=!saving,role=Role.Button,onClick=save),contentAlignment=Alignment.Center){
        Box(Modifier.widthIn(min=54.dp).heightIn(min=34.dp).clip(RoundedCornerShape(12.dp))
            .background(p.primaryFill).padding(horizontal=8.dp,vertical=4.dp),contentAlignment=Alignment.Center){
            PaperText(if(saving)"Saving…"else"Save",p,14f,true,color=p.onPrimary)
        }
    }
}
@Composable private fun PaperSketchbookRow(p:GrapseePaperPalette,zoom:Float,a:PaperDrawingPortraitActions,regular:Boolean,measured:Boolean){
    Row(Modifier.fillMaxWidth().padding(start=if(measured)22.dp else 16.dp,end=10.dp).heightIn(min=50.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-sketchbook")
            .clickable(role=Role.Button,onClick=a.paper),verticalAlignment=Alignment.CenterVertically){
            GrapseePaperIcon("GalleryVerticalEnd",null,Modifier.size(18.dp),tint=p.secondary)
            Spacer(Modifier.width(if(measured)10.dp else 12.dp))
            PaperText("Sketchbook",p,13f,true,color=p.secondary,maxLines=2)
            Spacer(Modifier.width(if(regular)7.dp else 3.dp))
            GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
        }
        Box(Modifier.heightIn(min=48.dp).widthIn(min=56.dp).testTag("drawing-zoom")
            .clickable(role=Role.Button,onClick=a.zoom),contentAlignment=Alignment.Center){
            PaperText("${(zoom*100).roundToInt()}%",p,12.5f,modifier=Modifier.offset(x=if(measured)(-3).dp else 0.dp),color=p.secondary)
        }
        PaperIconButton("Maximize","Focus canvas",p,Modifier.testTag("drawing-focus"),size=17.dp,tint=p.secondary,
            glyphOffsetX=if(regular)0.dp else 0.dp,action={a.focus(true)})
    }
}
@Composable private fun PaperDrawingBrushRow(p:GrapseePaperPalette,label:String,brush:DrawingBrushPreset,a:PaperDrawingPortraitActions,regular:Boolean,measured:Boolean){
    Row(Modifier.fillMaxWidth().padding(start=if(measured)23.5.dp else 16.dp,end=16.dp).heightIn(min=64.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-brush-panel")
            .clickable(role=Role.Button,onClick=a.brushes),verticalAlignment=Alignment.CenterVertically){
            GrapseePaperIcon("Paintbrush",null,Modifier.size(19.dp),tint=p.action)
            Spacer(Modifier.width(11.dp))
            PaperText(label,p,14f,true,maxLines=2)
            Spacer(Modifier.width(6.dp))
            GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
        }
        PaperText(paperSizeLabel(brush.size),p,13f,color=p.secondary,maxLines=1)
        Spacer(Modifier.width(if(measured)20.dp else if(regular)8.dp else 2.dp))
        Box(Modifier.size(48.dp).testTag("drawing-brush-colour").semantics{contentDescription="Choose brush colour ${brush.color}"}
            .clickable(role=Role.Button,onClick=a.colour),contentAlignment=Alignment.Center){
            val actual=paperDrawingInk(brush.color,p.action)
            Box(Modifier.size(32.dp).border(1.2.dp,p.action,CircleShape),contentAlignment=Alignment.Center){
                Box(Modifier.size(26.dp).clip(CircleShape).background(actual))
            }
        }
    }
}

/** A real 48dp Material Slider with optical Paper track/thumb. Logarithmic
 * travel preserves fine pen control and the complete .5–512px engine range. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun PaperDrawingSizeSlider(p:GrapseePaperPalette,size:Double,onSize:(Double)->Unit,offset:Dp){
    val fraction=(ln(size.coerceIn(.5,512.0)/.5)/ln(1024.0)).toFloat()
    val rtl=LocalLayoutDirection.current==LayoutDirection.Rtl
    Slider(value=fraction,onValueChange={onSize(.5*1024.0.pow(it.toDouble()))},
        modifier=Modifier.fillMaxWidth().padding(horizontal=18.dp).height(48.dp).testTag("drawing-brush-size")
            .semantics{contentDescription="Brush size";stateDescription=paperSizeLabel(size)},valueRange=0f..1f,
        thumb={
            Canvas(Modifier.size(16.dp,48.dp)){
                val centre=Offset(this.size.width/2,this.size.height/2+offset.toPx())
                val stroke=2.dp.toPx()
                drawCircle(p.surface,(this.size.width-stroke)/2,centre)
                drawCircle(p.action,(this.size.width-stroke)/2,centre,style=Stroke(stroke))
            }
        },track={state->
            Canvas(Modifier.fillMaxWidth().height(48.dp)){
                val y=this.size.height/2+offset.toPx()
                val active=if(rtl)this.size.width*(1-state.value)else this.size.width*state.value
                drawLine(p.divider,Offset(0f,y),Offset(this.size.width,y),4.dp.toPx(),StrokeCap.Round)
                drawLine(p.action,Offset(if(rtl)this.size.width else 0f,y),Offset(active,y),4.dp.toPx(),StrokeCap.Round)
            }
        })
}
private data class PaperCanvasTool(val key:String,val title:String,val icon:String,val active:Boolean,val action:()->Unit)
@Composable private fun PaperDrawingPortraitTools(p:GrapseePaperPalette,toolId:String,a:PaperDrawingPortraitActions,regular:Boolean,compactHeight:Boolean){
    val kind=DrawingCatalog.find(toolId)?.kind
    val controls=listOf(
        PaperCanvasTool("brush","Brush","Brush",kind=="stroke",a.brushes),
        PaperCanvasTool("eraser","Eraser","Eraser",kind=="erase",a.eraser),
        PaperCanvasTool("select","Select","Lasso",kind=="select",a.select),
        PaperCanvasTool("layers","Layers","Layers",false,a.layers),
        PaperCanvasTool("colour","Colour","Palette",kind=="pick"||kind=="gradient",a.colour),
        PaperCanvasTool("tools","Tools","LayoutGrid",false,a.tools)
    )
    HorizontalDivider(thickness=.7.dp,color=p.divider)
    Column(Modifier.fillMaxWidth().testTag("paper-drawing-tools-strip")){
        val columns=if(regular)6 else 3
        controls.chunked(columns).forEach{items->
            Row(Modifier.fillMaxWidth().padding(horizontal=if(columns==6)9.dp else 6.dp)
                .heightIn(min=if(regular&&!compactHeight)72.dp else 52.dp),verticalAlignment=Alignment.CenterVertically){
                items.forEach{item->
                    val tag=if(item.key=="tools")"drawing-tools" else "drawing-toolbar-${item.key}"
                    Column(Modifier.weight(1f).heightIn(min=if(regular&&!compactHeight)72.dp else 52.dp).testTag(tag)
                        .semantics{selected=item.active}.clickable(role=Role.Button,onClick=item.action)
                        .padding(vertical=if(regular&&!compactHeight)10.dp else 4.dp),
                        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                        GrapseePaperIcon(item.icon,null,Modifier.size(20.dp),tint=if(item.active)p.action else p.text)
                        Spacer(Modifier.height(4.dp))
                        PaperText(item.title,p,11.2f,modifier=Modifier.offset(y=if(regular)2.dp else 0.dp),color=if(item.active)p.action else p.text,maxLines=2)
                    }
                }
            }
        }
    }
}

internal data class PaperDrawingWorkspaceSpec(val page:AdvancedDrawingPage,val title:String,val icon:String,val favouriteId:String,val badge:String=title)
internal val paperDrawingWorkspaces=listOf(
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.BrushLibrary,"Brush library","Paintbrush","pencil.graphite","Brushes"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.BrushEditor,"Brush editor","SlidersHorizontal","pencil.mechanical"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Selection,"Selection & masks","Lasso","select.rect"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Layers,"Layers","Layers","layer.manage"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.ColourStudio,"Colour studio","Palette","color.palette","Colour"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Shapes,"Geometry & rulers","Shapes","shape.rectangle"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.VectorPaths,"Vector editor","PenTool","path.pen","Vector"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Transform,"Transform & align","Scaling","transform.move"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Guides,"Perspective","Grid2X2","guide.grid"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.CanvasPaper,"Canvas & paper","Proportions","paper.size"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Typography,"Calligraphy","PenLine","text.insert"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Materials,"Materials & stamps","Stamp","texture.grain"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Effects,"Image editing","WandSparkles","effect.grayscale"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Diagrams,"Mind map","Network","diagram.note"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Stylus,"Stylus settings","Pen","stylus.shortcuts"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Animation,"Animation","Film","frame.manage"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.ImportExport,"Import & export","Import","import.image"),
    PaperDrawingWorkspaceSpec(AdvancedDrawingPage.Presets,"Tool presets","Bookmark","preset.manage")
)

internal data class PaperDrawingLibraryActions(
    val back:()->Unit,val settings:()->Unit,val advanced:(AdvancedDrawingPage)->Unit,
    val category:(DrawingCategory)->Unit,val tool:(String)->Unit,val favourite:(String)->Unit,
    val filter:(String)->Unit,val presets:()->Unit,val pack:(String)->Unit,
    val applyPreset:(String)->Unit,val applyWorkspace:(String)->Unit
)

private fun paperToolIcon(tool:DrawingTool):String=when(tool.categoryId){
    "pencils"->"Pencil";"ink"->"Pen";"painting","textured"->"Paintbrush";"erasing"->"Eraser";
    "colour"->"Palette";"shapes"->"Shapes";"vector"->"PenTool";"selection"->"Lasso";
    "layers"->"Layers";"transform"->"Scaling";"guides"->"Grid2X2";"canvas"->"Proportions";
    "text"->"Type";"diagrams"->"Network";"effects"->"WandSparkles";"materials"->"Stamp";
    "stylus"->"Pen";"animation"->"Film";"import-export"->"Import";"presets"->"Bookmark";else->"LayoutGrid"
}

@Composable internal fun PaperDrawingStudioPortrait(dark:Boolean,document:DrawingDocument,query:String,onQuery:(String)->Unit,
    filter:String,currentTool:String,a:PaperDrawingLibraryActions){
    val p=GrapseePaperPalette(dark)
    var editFavourites by rememberSaveable(document.id){mutableStateOf(false)}
    val searchFocus=LocalFocusManager.current;val searchKeyboard=LocalSoftwareKeyboardController.current
    val safeTop=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val topGap=(39.dp-safeTop).coerceIn(0.dp,15.dp)
    val search=query.trim()
    BoxWithConstraints(Modifier.fillMaxSize().background(p.background).testTag("drawing-library")){
        val regular=maxWidth>=340.dp&&LocalDensity.current.fontScale<=1.2f
        val measured=regular&&maxWidth>=380.dp&&maxHeight>=800.dp&&LocalDensity.current.fontScale<=1.05f
        Column(Modifier.fillMaxSize()){
            Spacer(Modifier.height(topGap))
            Box(Modifier.fillMaxWidth().heightIn(min=48.dp)){
                Box(Modifier.matchParentSize().padding(horizontal=58.dp),contentAlignment=Alignment.Center){
                    PaperText("Drawing Studio",p,17.2f,true,maxLines=2)
                }
                PaperIconButton("ChevronLeft","Back to drawing canvas",p,
                    Modifier.align(Alignment.CenterStart).padding(start=6.dp).testTag("drawing-library-canvas"),size=23.dp,action=a.back)
                PaperIconButton("Settings2","Studio settings",p,
                    Modifier.align(Alignment.CenterEnd).padding(end=10.dp).testTag("drawing-library-settings"),size=21.dp,action=a.settings)
            }
            Column(Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())
                .testTag("drawing-library-scroll").padding(horizontal=22.dp)){
                Spacer(Modifier.height(if(regular)12.dp else 14.dp))
                // The visible reference field remains 44dp; its real input,
                // including the native blank/padded area, is at least 48dp.
                Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
                    Box(Modifier.matchParentSize().padding(vertical=2.dp).clip(RoundedCornerShape(14.dp)).background(p.fill))
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(start=12.dp,end=4.dp),verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon("Search",null,Modifier.size(18.dp),tint=p.secondary)
                        Spacer(Modifier.width(12.dp))
                        BasicTextField(query,onQuery,Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-search")
                            .semantics{contentDescription="Find a tool"},singleLine=true,
                            textStyle=GrapseePaperTypography.style(14f).copy(color=p.text),cursorBrush=SolidColor(p.action),
                            keyboardOptions=KeyboardOptions(imeAction=ImeAction.Search),keyboardActions=KeyboardActions(onSearch={
                                searchFocus.clearFocus();searchKeyboard?.hide()
                            }),
                            decorationBox={inner->Box(Modifier.fillMaxSize(),contentAlignment=Alignment.CenterStart){
                                if(query.isBlank())PaperText("Find a tool",p,14f,color=p.secondary);inner()
                            }})
                        if(query.isNotEmpty())PaperIconButton("CircleX","Clear search",p,Modifier.testTag("drawing-clear-search"),
                            size=18.dp,tint=p.secondary,action={onQuery("");searchFocus.clearFocus();searchKeyboard?.hide()})
                    }
                }
                if(search.isEmpty()&&filter=="all-tools"){
                    Spacer(Modifier.height(if(regular)13.dp else 15.dp))
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon("Star",null,Modifier.size(20.dp),tint=p.action)
                        Spacer(Modifier.width(7.dp))
                        PaperText("Favourites",p,18f,true,Modifier.weight(1f))
                        Row(Modifier.widthIn(min=48.dp).heightIn(min=48.dp).testTag("paper-drawing-edit-favourites")
                            .clickable(role=Role.Button){editFavourites=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.End){
                            PaperText("Edit",p,13f,true,color=p.action)
                            GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=p.action)
                        }
                    }
                    PaperDrawingFavourites(p,document,regular,measured,a)
                    Spacer(Modifier.height(if(measured)16.5.dp else 14.dp))
                    HorizontalDivider(thickness=.7.dp,color=p.divider)
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                        PaperText("All tools",p,18f,true,Modifier.weight(1f).offset(y=if(measured)5.dp else 0.dp))
                        GrapseePaperIcon("Smartphone",null,Modifier.offset(y=if(measured)5.dp else 0.dp).size(14.dp),tint=p.secondary)
                        Spacer(Modifier.width(if(measured)36.dp else 8.dp))
                        PaperText("Landscape",p,12f,modifier=Modifier.offset(y=if(measured)5.dp else 0.dp),color=p.secondary)
                    }
                    PaperDrawingWorkspaceRows(p,paperDrawingWorkspaces,regular,a.advanced,measured=measured)
                    Spacer(Modifier.height(if(measured)12.dp else 18.dp))
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon("RotateCw",null,Modifier.padding(start=if(measured)16.dp else 10.dp,end=if(measured)10.dp else 8.dp).size(16.dp),tint=p.secondary)
                        PaperText("Rotate your phone to use the advanced tools.",p,12.4f,color=p.secondary,maxLines=3)
                    }
                    // The exact 18-workspace reference is the landing view,
                    // not a reduction of the installed instruments catalog.
                    // The original 21 real categories and filters stay below
                    // it as a genuinely scrollable secondary section.
                    Spacer(Modifier.height(22.dp))
                    PaperText("Installed tools",p,18f,true)
                    PaperDrawingFilterRow(p,filter,a.filter)
                    DrawingCatalog.categories.forEach{category->
                        val spec=AdvancedDrawingPage.forCategory(category.id)?.let{page->paperDrawingWorkspaces.firstOrNull{it.page==page}}
                        Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("drawing-category-${category.id}")
                            .clickable(role=Role.Button){a.category(category)},verticalAlignment=Alignment.CenterVertically){
                            GrapseePaperIcon(spec?.icon?:"LayoutGrid",null,Modifier.size(19.dp),tint=p.action)
                            Spacer(Modifier.width(10.dp))
                            PaperText(category.name,p,14f,true,Modifier.weight(1f),maxLines=2)
                            GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
                        }
                        HorizontalDivider(thickness=.7.dp,color=p.divider)
                    }
                }else{
                    Spacer(Modifier.height(12.dp))
                    PaperDrawingFilterRow(p,filter,a.filter)
                    if(search.isNotEmpty()){
                        val routes=paperDrawingWorkspaces.filter{it.title.contains(search,true)||it.page.title.contains(search,true)}
                        if(routes.isNotEmpty()){
                            PaperText("Workspaces",p,17f,true,Modifier.padding(vertical=8.dp))
                            PaperDrawingWorkspaceRows(p,routes,regular,a.advanced)
                        }
                    }
                    when(filter){
                        "custom"->{
                            PaperText("Custom presets",p,17f,true,Modifier.padding(vertical=8.dp))
                            TextButton(onClick=a.presets,modifier=Modifier.heightIn(min=48.dp).testTag("drawing-custom-create")){PaperText("Create a preset",p,14f,true,color=p.action)}
                            document.presets.filter{search.isEmpty()||it.name.contains(search,true)}.forEach{preset->
                                PaperDrawingBrowseRow(p,preset.name,"Brush","drawing-custom-${preset.id}",{a.applyPreset(preset.id)}," ${paperSizeLabel(preset.size)} · ${(preset.opacity*100).roundToInt()}%")
                            }
                            document.workspacePresets.orEmpty().filter{search.isEmpty()||it.name.contains(search,true)}.forEach{preset->
                                PaperDrawingBrowseRow(p,preset.name,"SlidersHorizontal","drawing-custom-workspace-${preset.id}",{a.applyWorkspace(preset.id)},"Saved workspace")
                            }
                        }
                        "packs"->DrawingCatalog.families.filter{search.isEmpty()||it.contains(search,true)}.forEach{family->
                            PaperDrawingBrowseRow(p,family,"Brush","drawing-pack-${family.lowercase(java.util.Locale.ROOT)}",{a.pack(family)},"${DrawingCatalog.brushTools(family).size} installed tools")
                        }
                        else->{
                            val tools=when(filter){
                                "recent"->document.recent.mapNotNull(DrawingCatalog::find)
                                "favourites"->document.favorites.mapNotNull(DrawingCatalog::find)
                                else->DrawingCatalog.tools
                            }.filter{search.isEmpty()||("${it.name} ${it.description} ${it.family} ${it.categoryId}").contains(search,true)}
                            PaperText(if(search.isEmpty())"Installed tools"else"${tools.size} tools found",p,17f,true,Modifier.padding(vertical=8.dp))
                            if(tools.isEmpty())PaperText("No matching tools.",p,13f,color=p.secondary)
                            tools.forEach{tool->PaperDrawingInstalledTool(p,tool,tool.id==currentTool,tool.id in document.favorites,a)}
                        }
                    }
                }
                Spacer(Modifier.height(16.dp))
            }
        }
        if(editFavourites)AlertDialog(
            onDismissRequest={editFavourites=false},containerColor=p.surface,
            title={PaperText("Favourite workspaces",p,18f,true)},
            text={Column(Modifier.heightIn(max=390.dp).verticalScroll(rememberScrollState())){
                paperDrawingWorkspaces.forEach{spec->
                    val chosen=spec.favouriteId in document.favorites
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-drawing-favourite-${spec.page.id}")
                        .semantics{selected=chosen}.clickable(role=Role.Checkbox){a.favourite(spec.favouriteId)},verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon(spec.icon,null,Modifier.size(20.dp),tint=p.action)
                        Spacer(Modifier.width(10.dp));PaperText(spec.title,p,14f,modifier=Modifier.weight(1f))
                        GrapseePaperIcon(if(chosen)"Check"else"Square",null,Modifier.size(20.dp),tint=if(chosen)p.action else p.secondary)
                    }
                }
            }},confirmButton={TextButton(onClick={editFavourites=false},modifier=Modifier.widthIn(min=48.dp).heightIn(min=48.dp)
                .testTag("paper-drawing-favourites-done")){PaperText("Done",p,14f,true,color=p.action)}})
    }
}

@Composable private fun PaperDrawingFavourites(p:GrapseePaperPalette,document:DrawingDocument,regular:Boolean,measured:Boolean,a:PaperDrawingLibraryActions){
    val favourites=document.favorites.mapNotNull{key->DrawingCatalog.find(key)?.let{it to paperDrawingWorkspaces.firstOrNull{spec->spec.favouriteId==key}}}
    if(favourites.isEmpty()){
        Box(Modifier.fillMaxWidth().heightIn(min=70.dp),contentAlignment=Alignment.CenterStart){
            PaperText("Star your favourite tools to keep them here.",p,13f,color=p.secondary,maxLines=3)
        }
        return
    }
    val spread=regular&&favourites.size<=4
    Row(Modifier.fillMaxWidth().heightIn(min=74.dp).then(if(spread)Modifier else Modifier.horizontalScroll(rememberScrollState())),
        horizontalArrangement=if(spread)Arrangement.SpaceBetween else Arrangement.spacedBy(10.dp)){
        favourites.forEach{(tool,spec)->
            Column(Modifier.width(if(spread)74.dp else 78.dp).heightIn(min=70.dp)
                .testTag("paper-drawing-favourite-tile-${tool.id}")
                .clickable(role=Role.Button){if(spec!=null)a.advanced(spec.page)else a.tool(tool.id)},
                horizontalAlignment=Alignment.CenterHorizontally){
                Box(Modifier.offset(y=2.dp).size(46.dp,43.dp).clip(RoundedCornerShape(14.dp)).background(p.tint),contentAlignment=Alignment.Center){
                    GrapseePaperIcon(spec?.icon?:paperToolIcon(tool),null,Modifier.size(22.dp),tint=p.action)
                }
                Spacer(Modifier.height(if(measured)10.5.dp else 8.dp))
                PaperText(spec?.badge?:tool.name,p,12.1f,true,maxLines=2)
            }
        }
    }
}
@Composable private fun PaperDrawingWorkspaceRows(p:GrapseePaperPalette,items:List<PaperDrawingWorkspaceSpec>,regular:Boolean,onOpen:(AdvancedDrawingPage)->Unit,measured:Boolean=false){
    val columns=if(regular)2 else 1
    items.chunked(columns).forEachIndexed{index,row->
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
            row.forEach{spec->
                Column(Modifier.weight(1f)){
                    val hasRule=index<((items.size-1)/columns)
                    // The reference has 45.6dp row pitch, smaller than a real Android
                    // 48dp action. Keep the full target; paint the hairline within it.
                    val rowRule=if(measured&&hasRule)Modifier.drawWithContent{
                        drawContent();val stroke=.7.dp.toPx()
                        drawLine(p.divider,Offset(1.dp.toPx(),size.height-stroke/2),
                            Offset(size.width-4.dp.toPx(),size.height-stroke/2),stroke)
                    }else Modifier
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).then(rowRule).testTag("paper-drawing-workspace-${spec.page.id}")
                        .clickable(role=Role.Button){onOpen(spec.page)}.padding(start=if(measured)2.dp else 0.dp),
                        verticalAlignment=Alignment.CenterVertically){
                        GrapseePaperIcon(spec.icon,null,Modifier.size(18.dp),tint=p.action)
                        Spacer(Modifier.width(10.dp))
                        PaperText(spec.title,p,13.35f,true,Modifier.weight(1f),maxLines=2)
                    }
                    if(!measured&&hasRule)HorizontalDivider(thickness=.7.dp,color=p.divider)
                }
            }
            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
        }
    }
}
@Composable private fun PaperDrawingFilterRow(p:GrapseePaperPalette,filter:String,onFilter:(String)->Unit){
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(6.dp)){
        listOf("all-tools" to "All","recent" to "Recent","favourites" to "Favourites","custom" to "Custom","packs" to "Packs").forEach{(id,label)->
            Box(Modifier.heightIn(min=48.dp).testTag("drawing-filter-$id").semantics{selected=filter==id}
                .clickable(role=Role.Tab){onFilter(id)},contentAlignment=Alignment.Center){
                Box(Modifier.clip(RoundedCornerShape(13.dp)).background(if(filter==id)p.tint else p.fill).padding(horizontal=12.dp,vertical=8.dp)){
                    PaperText(label,p,12.5f,true,color=if(filter==id)p.action else p.text)
                }
            }
        }
    }
}
@Composable private fun PaperDrawingBrowseRow(p:GrapseePaperPalette,title:String,icon:String,tag:String,action:()->Unit,subtitle:String){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag).clickable(role=Role.Button,onClick=action),
        verticalAlignment=Alignment.CenterVertically){
        GrapseePaperIcon(icon,null,Modifier.size(20.dp),tint=p.action);Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)){PaperText(title,p,14f,true,maxLines=2);PaperText(subtitle,p,12f,color=p.secondary,maxLines=2)}
        GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
    }
    HorizontalDivider(thickness=.7.dp,color=p.divider)
}
@Composable private fun PaperDrawingInstalledTool(p:GrapseePaperPalette,tool:DrawingTool,selected:Boolean,favourite:Boolean,a:PaperDrawingLibraryActions){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("drawing-tool-${tool.id}")
            .semantics{this.selected=selected}.clickable(role=Role.Button){a.tool(tool.id)},verticalAlignment=Alignment.CenterVertically){
            GrapseePaperIcon(paperToolIcon(tool),null,Modifier.size(20.dp),tint=p.action);Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)){PaperText(tool.name,p,14f,true,maxLines=2);PaperText(tool.description,p,12f,color=p.secondary,maxLines=2)}
        }
        PaperIconButton("Star",if(favourite)"Remove favourite ${tool.name}"else"Favourite ${tool.name}",p,
            Modifier.testTag("drawing-favourite-${tool.id}").semantics{this.selected=favourite},size=20.dp,tint=if(favourite)p.action else p.secondary,
            action={a.favourite(tool.id)})
    }
    HorizontalDivider(thickness=.7.dp,color=p.divider)
}
