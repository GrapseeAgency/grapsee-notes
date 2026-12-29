package com.grapsee.notes

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt

private data class DrawingGuideTemplate(val id:String,val label:String,val state:AdvancedGuideState)
private fun guideTemplates():List<DrawingGuideTemplate> = listOf(
    DrawingGuideTemplate("architecture","Architecture",AdvancedGuideState(mode="perspective",perspectiveKind="two",vanishingPoints=listOf(GeometryPoint(-.5,.55),GeometryPoint(1.5,.55)),perspectiveDivisions=10,guideSnap=true)),
    DrawingGuideTemplate("interior","Interior",AdvancedGuideState(mode="perspective",perspectiveKind="one",vanishingPoints=listOf(GeometryPoint(.5,.43)),perspectiveDivisions=12,guideSnap=true)),
    DrawingGuideTemplate("landscape","Landscape",AdvancedGuideState(mode="perspective",perspectiveKind="one",vanishingPoints=listOf(GeometryPoint(.5,.62)),perspectiveDivisions=7,horizon=true)),
    DrawingGuideTemplate("cityscape","Cityscape",AdvancedGuideState(mode="perspective",perspectiveKind="three",vanishingPoints=listOf(GeometryPoint(-.6,.65),GeometryPoint(1.6,.65),GeometryPoint(.5,-1.4)),perspectiveDivisions=10)),
    DrawingGuideTemplate("isometric","Isometric",AdvancedGuideState(mode="isometric",spacingX=64.0,gridSnap=true)),
    DrawingGuideTemplate("square","Square grid",AdvancedGuideState(mode="square",spacingX=64.0,gridSnap=true)),
    DrawingGuideTemplate("fine","Fine grid",AdvancedGuideState(mode="square",spacingX=32.0,gridSnap=true)),
    DrawingGuideTemplate("rectangular","Rectangular",AdvancedGuideState(mode="rectangular",spacingX=64.0,spacingY=32.0,gridSnap=true)),
    DrawingGuideTemplate("symmetry","Symmetry",AdvancedGuideState(mode="none",symmetry="both")))
@Composable private fun GuideTemplateTile(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,template:DrawingGuideTemplate,doc:DrawingDocument,choose:()->Unit,modifier:Modifier=Modifier){
    val paths=remember(template,doc.width,doc.height){runCatching{template.state.paths(doc.width,doc.height)}.getOrDefault(emptyList())}
    Column(modifier.testTag("advanced-guide-preset-${template.id}").clickable(onClick=choose),horizontalAlignment=Alignment.CenterHorizontally){
        Canvas(Modifier.fillMaxWidth().aspectRatio(1.24f).advPanel(p,m.d(10,5f)).padding(m.d(4,2f))){
            paths.take(3000).forEach{line->
                val pts=DrawingGeometry.flatten(line,1.0);if(pts.isEmpty())return@forEach
                val path=Path();pts.forEachIndexed{i,point->val x=(point.x/doc.width*size.width).toFloat();val y=(point.y/doc.height*size.height).toFloat()
                    if(i==0)path.moveTo(x,y)else path.lineTo(x,y)}
                drawPath(path,p.gold.copy(alpha=.8f),style=Stroke(.6.dp.toPx()))
            }
        };AdvText(template.label,p,m,14,center=true,maxLines=2)
    }
}
@Composable internal fun AdvancedGuidesWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf(AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Guides)?:if(paperNative)"perspective"else"grid")}
    var modeGroup by rememberSaveable{mutableStateOf("perspective")}
    var ioBusy by remember{mutableStateOf(false)}
    var feedback by remember{mutableStateOf<String?>(null)}
    var exportValue by remember{mutableStateOf<String?>(null)}
    val doc=engine.document;val value=engine.advancedGuideState
    val templates=remember{guideTemplates()}
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val importGuide=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!ioBusy){
            ioBusy=true;scope.launch{
                try{
                    val state=withContext(Dispatchers.IO){
                        val bytes=context.contentResolver.openInputStream(uri)?.use{input->
                            val out=ByteArrayOutputStream();val buffer=ByteArray(8192)
                            while(true){val count=input.read(buffer);if(count<0)break;require(out.size()+count<=64*1024){"Guide setup must be under64 KiB."};out.write(buffer,0,count)}
                            out.toByteArray()
                        }?:error("Could not read selected file.")
                        val json=JSONObject(bytes.toString(Charsets.UTF_8))
                        require(json.getString("kind")=="grapsee-guide"&&json.getInt("version")==1){"Unsupported guide setup."}
                        AdvancedGuideCodec.decode(json.getJSONObject("guide"))
                    }
                    if(engine.setAdvancedGuideState(state)){onMutation();feedback="Guide setup imported."}else feedback=engine.lastError?:"Guide is not valid for this drawing."
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){feedback=e.message?.take(160)?:"Could not import guide."}
                finally{ioBusy=false}
            }
        }
    }
    val exportGuide=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")){uri->
        val text=exportValue;exportValue=null
        if(uri!=null&&text!=null&&!ioBusy){ioBusy=true;scope.launch{
            try{withContext(Dispatchers.IO){context.contentResolver.openOutputStream(uri,"w")?.use{it.write(text.toByteArray(Charsets.UTF_8))}
                ?:error("Could not write selected file.")};feedback="Guide setup exported."}
            catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){feedback=e.message?.take(160)?:"Could not export guide."}
            finally{ioBusy=false}
        }}
    }
    LaunchedEffect(engine){if(engine.document.advancedGuideState==null){engine.setAdvancedGuideState(value);onMutation()}}
    DisposableEffect(engine){onDispose{if(engine.advancedMeasurementActive)engine.clearAdvancedMeasurement()}}
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Guides,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        paperNative=paperNative,onFullControls=onFullControls,footer={p,m,s->
            Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap).horizontalScroll(rememberScrollState()),
                verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                listOf("perspective" to "Perspective Templates","grid" to "Grid Presets","guides" to "Guide Presets").forEach{(id,label)->
                    AdvButton(p,m,label,"advanced-guide-footer-$id",{modeGroup=id;tab=if(id=="perspective")"perspective"else"grid"},glyph=StudioGlyph.Guides,chosen=modeGroup==id)
                }
                val filtered=when(modeGroup){"perspective"->templates.take(5);"grid"->templates.filter{it.id in setOf("square","fine","rectangular","isometric")};else->templates.filter{it.id in setOf("symmetry","interior","architecture")}}
                filtered.forEach{preset->GuideTemplateTile(p,m,preset,doc,{s.perform{engine.setAdvancedGuideState(preset.state)}},Modifier.width(m.d(76,45f)))}
                AdvButton(p,m,"Clear Guides","advanced-guide-clear",{s.perform{engine.clearAdvancedMeasurement();engine.setAdvancedGuideState(value.copy(mode="none",symmetry="none",gridSnap=false,guideSnap=false,smartSnap=false,snapObjects=false,dynamicPerspective=false))}},glyph=StudioGlyph.Eraser)
                AdvButton(p,m,"Import Guide","advanced-guide-import",{importGuide.launch(arrayOf("application/json","application/octet-stream"))},glyph=StudioGlyph.Import,enabled=!ioBusy)
                AdvButton(p,m,"Export Setup","advanced-guide-export",{
                    exportValue=JSONObject().put("kind","grapsee-guide").put("version",1).put("guide",AdvancedGuideCodec.encode(engine.advancedGuideState)).toString()
                    exportGuide.launch("Grapsee-Guide.json")
                },glyph=StudioGlyph.Export,enabled=!ioBusy)
            }
        }
    ){p,m,s->
        fun change(next:AdvancedGuideState){s.perform{engine.setAdvancedGuideState(next)}}
        fun choosePerspective(kind:String){
            val points=when(kind){"two"->listOf(GeometryPoint(-.4,.5),GeometryPoint(1.4,.5));"three"->listOf(GeometryPoint(-.4,.55),GeometryPoint(1.4,.55),GeometryPoint(.5,-1.2))
                else->listOf(GeometryPoint(.5,.5))}
            change(value.copy(mode="perspective",perspectiveKind=kind,vanishingPoints=points))
        }
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            val rulers=tab in listOf("ruler","measure")
            PaperAdvancedSplit(pp,regular,"workspaces",{id->if(id=="workspaces")onFullControls()else s.navigate(id)},main={
                if(rulers)PaperDimensionRulers(p,m,s,Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp))
                else PaperAdvancedLiveDrawing(pp,regular,s)
            },inspector={
                PaperAdvancedSegment(pp,listOf("perspective" to "Perspective","ruler" to "Rulers"),if(rulers)"ruler"else"perspective","advanced-guide-tab"){
                    tab=it
                    if(it=="ruler")s.perform{engine.beginAdvancedMeasurement()}else if(engine.advancedMeasurementActive)s.perform{engine.clearAdvancedMeasurement()}
                }
                Spacer(Modifier.height(8.dp))
                if(rulers){
                    PaperAdvancedChoice(pp,"Unit",value.measurementUnit,listOf("px" to "Pixels","mm" to "Millimetres","cm" to "Centimetres","in" to "Inches","pt" to "Points","m" to "Metres"),
                        "paper-guide-unit"){change(value.copy(measurementUnit=it))}
                    PaperAdvancedPrimary(pp,"Start measurement","paper-guide-start-measuring"){s.perform{engine.beginAdvancedMeasurement()}}
                    PaperText("Tap two positions on your real canvas to measure the distance.",pp,12f,color=pp.secondary,maxLines=5)
                }else{
                    val guideId=if(value.mode=="perspective")value.perspectiveKind else value.mode
                    PaperAdvancedChoice(pp,"Guide",guideId,listOf("one" to "One-point","two" to "Two-point","three" to "Three-point","curved" to "Curved",
                        "square" to "Square grid","rectangular" to "Rectangular","isometric" to "Isometric","none" to "None"),"paper-guide-mode"){
                        if(it in listOf("one","two","three","curved"))choosePerspective(it)else change(value.copy(mode=it))
                    }
                    PaperAdvancedRange(pp,"Grid opacity",value.opacity,0.0..1.0,"advanced-guide-opacity"){change(value.copy(opacity=it))}
                    PaperAdvancedToggle(pp,"Snap to guides",value.guideSnap,"advanced-guide-guide-snap"){change(value.copy(guideSnap=it))}
                    PaperAdvancedToggle(pp,"Show horizon",value.horizon,"advanced-guide-horizon"){change(value.copy(horizon=it))}
                    PaperAdvancedPrimary(pp,"Set guides","paper-guide-apply"){s.perform{engine.setAdvancedGuideState(value)}}
                }
                feedback?.let{PaperText(it,pp,11.5f,color=pp.secondary,maxLines=3)}
            })
            return@AdvancedCanvasFrame
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
            AdvTab("blend","Blend",StudioGlyph.Blend),AdvTab("fill","Fill",StudioGlyph.Fill),AdvTab("typography","Text",StudioGlyph.Text),
            AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("vector-paths","Path",StudioGlyph.Vector),AdvTab("materials","Materials",StudioGlyph.Leaf),AdvTab("import-export","Import",StudioGlyph.Import))
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"brush",s::navigate,Modifier.weight(.055f),tag="advanced-guides-rail")
            Box(Modifier.weight(.56f).fillMaxHeight()){
                PaperDimensionRulers(p,m,s,Modifier.fillMaxSize())
                AdvPane(p,m,Modifier.align(Alignment.TopStart).padding(start=m.d(70,42f),top=m.d(65,40f)).fillMaxWidth(.23f).fillMaxHeight(.68f),tag="advanced-guide-mode-menu"){
                    listOf(AdvTab("ruler","Ruler",StudioGlyph.Guides),AdvTab("grid","Grid",StudioGlyph.Grid),AdvTab("perspective","Perspective",StudioGlyph.Guides),
                        AdvTab("guides","Guides",StudioGlyph.Guides),AdvTab("isometric","Isometric",StudioGlyph.Layers),AdvTab("symmetry","Symmetry",StudioGlyph.Flip),
                        AdvTab("measure","Measurement",StudioGlyph.Guides)).forEach{item->AdvCategoryRow(p,m,item.label,"advanced-guide-mode-${item.id}",{
                            tab=when(item.id){"isometric"->"grid";"guides","symmetry"->"grid";else->item.id}
                            when(item.id){
                                "isometric"->change(value.copy(mode="isometric"))
                                "perspective"->choosePerspective(value.perspectiveKind)
                                "grid"->change(value.copy(mode=if(value.mode in setOf("square","rectangular","isometric","custom"))value.mode else"square"))
                                "symmetry"->change(value.copy(symmetry=if(value.symmetry=="none")"vertical"else value.symmetry))
                                "measure","ruler"->s.perform{engine.beginAdvancedMeasurement()}
                            }
                        },item.icon?:StudioGlyph.Guides,tab==item.id)}
                }
            }
            AdvPane(p,m,Modifier.weight(.216f),tag="advanced-guide-inspector"){
                AdvTabs(p,m,listOf(AdvTab("grid","Grid & Guides",StudioGlyph.Grid),AdvTab("perspective","Perspective",StudioGlyph.Guides),
                    AdvTab("ruler","Ruler",StudioGlyph.Guides),AdvTab("measure","Measure",StudioGlyph.Guides)),tab,"advanced-guide-tab",{tab=it;if(it=="measure"||it=="ruler")s.perform{engine.beginAdvancedMeasurement()}},
                    Modifier.fillMaxWidth(),scrollable=true)
                if(tab=="grid"||tab=="perspective"){
                    AdvSectionTitle(p,m,"Grid Settings")
                    Row(horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        listOf("square","rectangular","isometric","custom").forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-guide-grid-$id",{change(value.copy(mode=id))},
                            Modifier.weight(1f),StudioGlyph.Grid,value.mode==id,compact=true)}
                    }
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,value.spacingX,1.0..4096.0,"Spacing","advanced-guide-spacing-x",{change(value.copy(spacingX=it))},Modifier.weight(1f),formatter={"${it.roundToInt()} px"})
                        AdvNumber(p,m,value.divisions.toDouble(),1.0..32.0,"Divisions","advanced-guide-divisions",{change(value.copy(divisions=it.roundToInt()))},Modifier.weight(1f))
                    }
                    if(value.mode in setOf("rectangular","custom"))AdvNumber(p,m,value.spacingY,1.0..4096.0,"Vertical spacing","advanced-guide-spacing-y",{change(value.copy(spacingY=it))},Modifier.fillMaxWidth())
                    VectorColourField(p,m,"Guide colour","advanced-guide-colour",value.color){change(value.copy(color=it))}
                    AdvSlider(p,m,"Opacity","advanced-guide-opacity",value.opacity,0.0..1.0,{change(value.copy(opacity=it))})
                    AdvSectionTitle(p,m,"Perspective Guide")
                    AdvTabs(p,m,listOf(AdvTab("one","1-Point",StudioGlyph.Guides),AdvTab("two","2-Point",StudioGlyph.Guides),AdvTab("three","3-Point",StudioGlyph.Guides),
                        AdvTab("curved","Curved",StudioGlyph.Vector)),value.perspectiveKind,"advanced-guide-perspective",::choosePerspective,Modifier.fillMaxWidth(),scrollable=true)
                    if(value.mode=="perspective"){
                        value.vanishingPoints.forEachIndexed{index,point->
                            AdvText("Vanishing Point ${index+1}",p,m,15)
                            Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvNumber(p,m,point.x*doc.width,-doc.width*2.0..doc.width*3.0,"X","advanced-guide-vp-$index-x",{v->
                                    change(value.copy(vanishingPoints=value.vanishingPoints.mapIndexed{i,p0->if(i==index)GeometryPoint(v/doc.width,p0.y)else p0}))
                                },Modifier.weight(1f),formatter={"${it.roundToInt()} px"})
                                AdvNumber(p,m,point.y*doc.height,-doc.height*2.0..doc.height*3.0,"Y","advanced-guide-vp-$index-y",{v->
                                    change(value.copy(vanishingPoints=value.vanishingPoints.mapIndexed{i,p0->if(i==index)GeometryPoint(p0.x,v/doc.height)else p0}))
                                },Modifier.weight(1f),formatter={"${it.roundToInt()} px"})
                            }
                        }
                        AdvToggle(p,m,"Horizon Line","advanced-guide-horizon",value.horizon){change(value.copy(horizon=it))}
                        AdvSlider(p,m,"Horizon angle","advanced-guide-angle",value.horizonAngle,-180.0..180.0,{change(value.copy(horizonAngle=it))},format={"%.1f°".format(java.util.Locale.ROOT,it)})
                        AdvSlider(p,m,"Perspective divisions","advanced-guide-perspective-divisions",value.perspectiveDivisions.toDouble(),2.0..32.0,
                            {change(value.copy(perspectiveDivisions=it.roundToInt()))},format={it.roundToInt().toString()})
                    }
                    AdvSectionTitle(p,m,"Guides & Assist")
                    AdvToggle(p,m,"Smart Guides","advanced-guide-smart-snap",value.smartSnap){change(value.copy(smartSnap=it))}
                    AdvToggle(p,m,"Snap to Grid","advanced-guide-grid-snap",value.gridSnap){change(value.copy(gridSnap=it))}
                    AdvToggle(p,m,"Snap to Guides","advanced-guide-snap",value.guideSnap){change(value.copy(guideSnap=it))}
                    AdvToggle(p,m,"Snap to Objects","advanced-guide-object-snap",value.snapObjects==true){change(value.copy(snapObjects=it))}
                    AdvToggle(p,m,"Dynamic Perspective","advanced-guide-dynamic-perspective",value.dynamicPerspective==true){change(value.copy(dynamicPerspective=it))}
                    AdvTabs(p,m,listOf("none","horizontal","vertical","both").map{AdvTab(it,geometryLabel(it))},value.symmetry,
                        "advanced-guide-symmetry",{change(value.copy(symmetry=it))},Modifier.fillMaxWidth(),scrollable=true)
                }else{
                    AdvSectionTitle(p,m,"Rulers & Measurement")
                    AdvTabs(p,m,listOf("px","mm","cm","m","in","pt").map{AdvTab(it,it)},value.measurementUnit,"advanced-guide-measure-unit",
                        {change(value.copy(measurementUnit=it))},Modifier.fillMaxWidth(),scrollable=true)
                    AdvNumber(p,m,value.measurementScale,1e-6..1e6,"Scale","advanced-guide-measure-scale",{change(value.copy(measurementScale=it))},Modifier.fillMaxWidth(),
                        formatter={"%.4f".format(java.util.Locale.ROOT,it)})
                    AdvButton(p,m,"Measure on canvas","advanced-guide-measure-start",{s.perform{engine.beginAdvancedMeasurement()};s.setPanMode(false)},Modifier.fillMaxWidth(),StudioGlyph.Guides,true)
                    AdvText("Drag between two actual points on your drawing. The selected units and print density determine the measured length.",p,m,16,muted=true,maxLines=5)
                    engine.advancedMeasurement?.let{measurement->
                        AdvText("Length: %.3f %s".format(java.util.Locale.ROOT,measurement.length,value.measurementUnit),p,m,21,strong=true)
                        AdvText("ΔX %.3f · ΔY %.3f".format(java.util.Locale.ROOT,measurement.dx,measurement.dy),p,m,17)
                        AdvText("Angle %.2f°".format(java.util.Locale.ROOT,measurement.angle),p,m,17)
                    }
                    AdvButton(p,m,"Clear measurement","advanced-guide-measure-clear",{s.perform{engine.clearAdvancedMeasurement()}},Modifier.fillMaxWidth(),StudioGlyph.Close)
                    AdvButton(p,m,"Resume drawing","advanced-guide-measure-exit",{s.perform{engine.clearAdvancedMeasurement()};s.chooseTool("pencil.graphite")},Modifier.fillMaxWidth(),StudioGlyph.Brush)
                }
                feedback?.let{AdvText(it,p,m,16,muted=true,maxLines=4)}
            }
            AdvPane(p,m,Modifier.weight(.163f),scroll=false,tag="advanced-guide-layers"){
                Row(verticalAlignment=Alignment.CenterVertically){AdvText("Layers (${doc.activeFrame.layers.size})",p,m,22,Modifier.weight(1f),strong=true)
                    AdvIcon(p,m,StudioGlyph.Plus,"Add Layer","advanced-guide-add-layer",{s.perform{engine.addLayer()}})}
                AdvLayerRows(p,m,s,Modifier.weight(1f).fillMaxWidth(),tag="advanced-guide-real-layers",onFolderSelect={s.onPageChange(AdvancedDrawingPage.Layers)})
                AdvLayerProperties(p,m,s)
                AdvSectionTitle(p,m,"Presets")
                templates.take(6).chunked(3).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.d(6,3f))){
                    row.forEach{preset->GuideTemplateTile(p,m,preset,doc,{change(preset.state)},Modifier.weight(1f))}
                }}
            }
        }
    }
}
