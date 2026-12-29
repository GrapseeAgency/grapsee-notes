package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.material3.TextButton
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

@Composable private fun TransformAnchorSelector(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,x:Double,y:Double,pick:(Double,Double)->Unit){
    Column(Modifier.advPanel(p,m.radius).padding(m.d(6,3f)),verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
        listOf(0.0,.5,1.0).forEach{py->Row(horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
            listOf(0.0,.5,1.0).forEach{px->val chosen=x==px&&y==py
                Box(Modifier.size(m.d(30,23f)).advPanel(p,m.d(8,4f),chosen)
                    .testTag("advanced-transform-anchor-${(px*100).roundToInt()}-${(py*100).roundToInt()}")
                    .semantics{selected=chosen;contentDescription="Pivot ${(px*100).roundToInt()}% by ${(py*100).roundToInt()}%"}
                    .clickable{pick(px,py)},contentAlignment=Alignment.Center){
                    Canvas(Modifier.size(m.d(12,8f))){if(chosen)drawCircle(p.olive)else drawCircle(p.gold,style=Stroke(1.dp.toPx()))}
                }
            }
        }}
    }
}
/** The Paper Transform landing advertises the actual move/select tool.
 * Selecting it does not create an artwork/history edit or select any object. */
internal fun preparePaperTransformEntry(engine:DrawingEngine):Boolean=
    engine.toolId=="transform.move"||engine.selectTool("transform.move")

@Composable internal fun AdvancedTransformWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf(AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Transform)?:"transform")}
    var mode by rememberSaveable{mutableStateOf("free")}
    var tx by rememberSaveable{mutableDoubleStateOf(0.0)};var ty by rememberSaveable{mutableDoubleStateOf(0.0)}
    var sx by rememberSaveable{mutableDoubleStateOf(1.0)};var sy by rememberSaveable{mutableDoubleStateOf(1.0)}
    var angle by rememberSaveable{mutableDoubleStateOf(0.0)}
    var skewX by rememberSaveable{mutableDoubleStateOf(0.0)};var skewY by rememberSaveable{mutableDoubleStateOf(0.0)}
    var pivotX by rememberSaveable{mutableDoubleStateOf(.5)};var pivotY by rememberSaveable{mutableDoubleStateOf(.5)}
    var snapCentre by rememberSaveable{mutableStateOf(false)}
    var linked by rememberSaveable{mutableStateOf(true)};var equalGaps by rememberSaveable{mutableStateOf(true)}
    var notice by remember{mutableStateOf<String?>(null)};var warpDialog by rememberSaveable{mutableStateOf<String?>(null)}
    val doc=engine.document;val bounds=engine.advancedSelectionBounds
    val paperLanding=paperNative&&LocalGrapseePaper.current
    // This runs once for the actual Paper landing, not on every repaint or
    // later explicit rail tool change. The first canvas touch cannot ink with
    // the tool inherited from the previous workspace.
    var transformReady by remember(engine,paperLanding){mutableStateOf(!paperLanding||engine.toolId=="transform.move")}
    LaunchedEffect(engine,paperLanding){
        if(paperLanding&&!transformReady){
            val ready=preparePaperTransformEntry(engine)
            transformReady=ready
            if(ready)onMutation()else notice="The transform tool is unavailable."
        }
    }
    fun reset(){tx=0.0;ty=0.0;sx=1.0;sy=1.0;angle=0.0;skewX=0.0;skewY=0.0}
    LaunchedEffect(engine.selection){reset()}
    fun applyTransform(){
        val b=engine.advancedSelectionBounds?:run{notice="Select artwork first.";return}
        engine.clearReportedError()
        try{
            val centred=paperNative&&snapCentre
            val translation=if(centred)GeometryPoint(doc.width/2.0-b.center.x,doc.height/2.0-b.center.y)else GeometryPoint(tx,ty)
            val pivot=if(centred)b.center else GeometryPoint(b.x+b.width*pivotX,b.y+b.height*pivotY)
            if(engine.transformAdvancedSelection(translation,sx,sy,angle,skewX,skewY,pivot)){
                onMutation();reset();notice="Transform applied to actual selected artwork."
            }else notice=engine.lastError?:"This transform is not valid for the selected artwork."
        }catch(e:Exception){notice=e.message?.take(160)?:"Could not transform this selection."}
    }
    fun fit(fill:Boolean){
        val b=engine.advancedSelectionBounds?:run{notice="Select artwork first.";return}
        if(b.width<=.001||b.height<=.001){notice="Choose artwork with a nonzero size.";return}
        reset();val factor=if(fill)maxOf(doc.width/b.width,doc.height/b.height)else minOf(doc.width/b.width,doc.height/b.height)
        sx=factor;sy=factor;pivotX=.5;pivotY=.5;tx=(doc.width-b.width)/2-b.x;ty=(doc.height-b.height)/2-b.y
        notice="Fit dimensions prepared. Apply to commit."
    }
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Transform,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        saveLabel=if(paperNative)"Save"else"Apply",onFinish=if(paperNative)null else ::applyTransform,
        paperNative=paperNative,onFullControls=onFullControls){p,m,s->
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            PaperAdvancedSplit(pp,regular,"pan",{id->when(id){
                "pan"->{s.chooseTool("transform.move");tab="transform"}
                "workspaces"->onFullControls()
                else->s.navigate(id)
            }},main={
                val currentBounds=bounds
                val pending=currentBounds!=null&&(tx!=0.0||ty!=0.0||sx!=1.0||sy!=1.0||angle!=0.0||skewX!=0.0||skewY!=0.0||snapCentre)
                val ids=engine.selection
                // Preview from the actual selected object IDs in a cloned
                // document and the exact engine transform math. The user's
                // source document/history stay intact until Apply.
                val draft=remember(doc,ids,tx,ty,sx,sy,angle,skewX,skewY,pivotX,pivotY,snapCentre){
                    if(!pending||currentBounds==null)null else runCatching{
                        val copy=DrawingEngine(doc)
                        ids.forEach{copy.selectAdvancedObject(it,true)}
                        val translation=if(snapCentre)GeometryPoint(doc.width/2.0-currentBounds.center.x,doc.height/2.0-currentBounds.center.y)else GeometryPoint(tx,ty)
                        val pivot=if(snapCentre)currentBounds.center else GeometryPoint(currentBounds.x+currentBounds.width*pivotX,currentBounds.y+currentBounds.height*pivotY)
                        copy.takeIf{it.transformAdvancedSelection(translation,sx,sy,angle,skewX,skewY,pivot)}
                    }.getOrNull()
                }
                if(!transformReady)Box(Modifier.fillMaxSize().padding(18.dp),contentAlignment=Alignment.Center){
                    PaperText(notice?:"Preparing transform controls…",pp,13f,color=pp.secondary,maxLines=3)
                }
                else if(draft==null)PaperAdvancedLiveDrawing(pp,regular,s)
                else Box(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
                    .testTag("paper-transform-preview")){
                    DrawingCanvas(draft,Modifier.fillMaxSize(),s.zoom,onChanged={},onZoomChanged=s.setZoom,navigationOnly=true,modelRevision=revision)
                }
            },inspector={
                PaperAdvancedSegment(pp,listOf("transform" to "Transform","align" to "Align"),if(tab=="align")"align"else"transform","advanced-transform-tab"){tab=it}
                Spacer(Modifier.height(8.dp))
                if(bounds==null){
                    PaperText("Select actual artwork to transform.",pp,12.5f,color=pp.secondary,maxLines=3)
                    PaperAdvancedPrimary(pp,"Select all on active layer","advanced-transform-select-all"){s.perform{engine.selectAll()}}
                }else if(tab=="align"){
                    PaperAdvancedIconChoices(pp,listOf(Triple("left","AlignLeft","Align left"),Triple("center-x","AlignCenter","Align center"),Triple("right","AlignRight","Align right")),
                        "","paper-transform-align"){id->s.perform{engine.alignAdvancedSelection(id)}}
                    PaperAdvancedToggle(pp,"Equal gaps",equalGaps,"advanced-transform-equal-gaps"){equalGaps=it}
                    PaperAdvancedPrimary(pp,"Distribute horizontally","advanced-transform-distribute-horizontal",engine.selection.size>=3){s.perform{engine.distributeAdvancedSelection("horizontal",equalGaps)}}
                    PaperAdvancedPrimary(pp,"Distribute vertically","advanced-transform-distribute-vertical",engine.selection.size>=3){s.perform{engine.distributeAdvancedSelection("vertical",equalGaps)}}
                }else{
                    PaperAdvancedChoice(pp,"Mode",if(linked)"uniform"else"free",listOf("uniform" to "Uniform","free" to "Free"),"paper-transform-mode"){
                        linked=it=="uniform";if(linked)sy=sx
                    }
                    PaperAdvancedRange(pp,"Scale",kotlin.math.abs(sx),.01..16.0,"paper-transform-scale",display={"${(it*100).roundToInt()}%"},logarithmic=true){
                        sx=it*kotlin.math.sign(sx);if(linked)sy=it*kotlin.math.sign(sy)
                    }
                    if(!linked)PaperAdvancedRange(pp,"Vertical scale",kotlin.math.abs(sy),.01..16.0,"paper-transform-vertical-scale",display={"${(it*100).roundToInt()}%"},logarithmic=true){sy=it*kotlin.math.sign(sy)}
                    PaperAdvancedRange(pp,"Rotation",angle,-180.0..180.0,"advanced-transform-rotation",display={"${it.roundToInt()}°"}){angle=it}
                    PaperAdvancedToggle(pp,"Snap to centre",snapCentre,"paper-transform-snap-centre"){snapCentre=it}
                    PaperAdvancedPrimary(pp,"Apply","advanced-transform-apply",true,::applyTransform)
                    TextButton(onClick={reset();snapCentre=false},modifier=Modifier.heightIn(min=48.dp).testTag("advanced-transform-reset")){
                        PaperText("Reset draft",pp,12.5f,color=pp.action)
                    }
                }
                notice?.let{PaperText(it,pp,11.5f,color=pp.secondary,maxLines=3)}
            })
            return@AdvancedCanvasFrame
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("move","Move",StudioGlyph.Transform),AdvTab("transform","Transform",StudioGlyph.Transform),
            AdvTab("align","Align",StudioGlyph.Guides),AdvTab("distribute","Distribute",StudioGlyph.Guides),AdvTab("arrange","Arrange",StudioGlyph.Layers),
            AdvTab("guides","Guide",StudioGlyph.Guides),AdvTab("grid","Grid",StudioGlyph.Grid),AdvTab("snap","Snap",StudioGlyph.Select))
        val modes=listOf(AdvTab("free","Free Transform",StudioGlyph.Transform),AdvTab("scale","Scale",StudioGlyph.Fit),AdvTab("rotate","Rotate",StudioGlyph.Rotate),
            AdvTab("skew","Skew",StudioGlyph.Transform),AdvTab("distort","Distort",StudioGlyph.Shapes),AdvTab("perspective","Perspective",StudioGlyph.Guides),
            AdvTab("warp","Warp",StudioGlyph.Vector),AdvTab("mesh","Mesh Warp",StudioGlyph.Grid),AdvTab("liquify","Liquify",StudioGlyph.Blend))
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,tab,{id->when(id){"selection"->s.onPageChange(AdvancedDrawingPage.Selection);"move"->{mode="free";s.chooseTool("transform.move")}
                "align","arrange","transform"->tab=id;"distribute"->tab="align";"grid","snap"->s.openSection(AdvancedDrawingPage.Guides,"grid");else->s.navigate(id)}},
                Modifier.weight(.06f),tag="advanced-transform-rail")
            Column(Modifier.weight(.65f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Box(Modifier.weight(1f).fillMaxWidth()){
                    AdvancedLiveCanvas(p,m,s,Modifier.fillMaxSize())
                    AdvPane(p,m,Modifier.align(Alignment.TopStart).padding(m.gap).fillMaxWidth(.23f).fillMaxHeight(.68f),tag="advanced-transform-modes"){
                        modes.forEach{choice->AdvCategoryRow(p,m,choice.label,"advanced-transform-mode-${choice.id}",{
                            mode=choice.id
                            when(choice.id){
                                "free","scale","rotate"->s.chooseTool(when(choice.id){"scale"->"transform.scale";"rotate"->"transform.rotate";else->"transform.move"})
                                "distort","perspective","mesh","liquify"->warpDialog=choice.id
                                "warp"->tab="transform"
                                else->tab="transform"
                            }
                        },choice.icon?:StudioGlyph.Transform,mode==choice.id)}
                    }
                    Column(Modifier.align(Alignment.CenterEnd).padding(m.gap).advPanel(p,m.radius).padding(m.d(6,4f)),
                        verticalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvIcon(p,m,StudioGlyph.Transform,"Move selected artwork","advanced-transform-move",{mode="free";s.chooseTool("transform.move")})
                        AdvIcon(p,m,StudioGlyph.Rotate,"Rotate selected artwork","advanced-transform-rotate-gesture",{mode="rotate";s.chooseTool("transform.rotate")})
                        AdvIcon(p,m,StudioGlyph.Fit,"Scale selected artwork","advanced-transform-scale-gesture",{mode="scale";s.chooseTool("transform.scale")})
                        AdvIcon(p,m,StudioGlyph.Flip,"Flip horizontal","advanced-transform-flip-horizontal",{sx=-sx},enabled=bounds!=null)
                    }
                }
                AdvArtworkFooter(p,m,s,listOf(AdvTab("fit","Fit to Canvas",StudioGlyph.Fit),AdvTab("fill","Fill Canvas",StudioGlyph.Fit),
                    AdvTab("rotate","Rotate 90°",StudioGlyph.Rotate),AdvTab("horizontal","Flip Horizontal",StudioGlyph.Flip),AdvTab("vertical","Flip Vertical",StudioGlyph.Flip),
                    AdvTab("reset","Reset",StudioGlyph.Undo),AdvTab("apply-layer","Apply to Layer",StudioGlyph.Layers)),onPick={id->when(id){"fit"->fit(false);"fill"->fit(true)
                        "rotate"->angle=(angle+90)%360;"horizontal"->sx=-sx;"vertical"->sy=-sy;"reset"->reset()
                        "apply-layer"->{s.perform{engine.selectAll()};notice="Editable objects on the active layer selected. Adjust and Apply."}}})
            }
            AdvPane(p,m,Modifier.weight(.29f),tag="advanced-transform-inspector"){
                AdvTabs(p,m,listOf(AdvTab("transform","Transform",StudioGlyph.Transform),AdvTab("align","Align",StudioGlyph.Guides),
                    AdvTab("arrange","Arrange",StudioGlyph.Layers)),tab,"advanced-transform-tab",{tab=it},Modifier.fillMaxWidth())
                if(bounds==null){
                    AdvText("Select the actual artwork you want to transform.",p,m,17,muted=true,maxLines=3)
                    AdvButton(p,m,"Select all on active layer","advanced-transform-select-all",{s.perform{engine.selectAll()}},Modifier.fillMaxWidth(),StudioGlyph.Select)
                    AdvButton(p,m,"Pick objects","advanced-transform-pick",{tab="arrange"},Modifier.fillMaxWidth(),StudioGlyph.Select)
                }
                if(tab=="transform"&&bounds!=null){
                    AdvSectionTitle(p,m,"Transform Properties")
                    AdvLabelRow(p,m,"Position"){
                        AdvNumber(p,m,bounds.x+tx,-doc.width*3.0..doc.width*4.0,"X","advanced-transform-position-x",{tx=it-bounds.x},Modifier.weight(1f))
                        AdvNumber(p,m,bounds.y+ty,-doc.height*3.0..doc.height*4.0,"Y","advanced-transform-position-y",{ty=it-bounds.y},Modifier.weight(1f))
                    }
                    AdvToggle(p,m,"Link proportions","advanced-transform-link",linked){linked=it}
                    if(bounds.width>.001&&bounds.height>.001)AdvLabelRow(p,m,"Size"){
                        AdvNumber(p,m,bounds.width*kotlin.math.abs(sx),.1..doc.width*16.0,"W","advanced-transform-width",{v->sx=v/bounds.width*kotlin.math.sign(sx);if(linked)sy=kotlin.math.abs(sx)*kotlin.math.sign(sy)},Modifier.weight(1f))
                        AdvNumber(p,m,bounds.height*kotlin.math.abs(sy),.1..doc.height*16.0,"H","advanced-transform-height",{v->sy=v/bounds.height*kotlin.math.sign(sy);if(linked)sx=kotlin.math.abs(sy)*kotlin.math.sign(sx)},Modifier.weight(1f))
                    }
                    AdvLabelRow(p,m,"Scale %"){
                        AdvNumber(p,m,sx*100,-1600.0..1600.0,"W","advanced-transform-scale-x",{if(kotlin.math.abs(it)>=1){sx=it/100;if(linked)sy=kotlin.math.abs(sx)*kotlin.math.sign(sy)}},Modifier.weight(1f))
                        AdvNumber(p,m,sy*100,-1600.0..1600.0,"H","advanced-transform-scale-y",{if(kotlin.math.abs(it)>=1){sy=it/100;if(linked)sx=kotlin.math.abs(sy)*kotlin.math.sign(sx)}},Modifier.weight(1f))
                    }
                    AdvSlider(p,m,"Rotation","advanced-transform-rotation",angle,-360.0..360.0,{angle=it},format={"%.1f°".format(java.util.Locale.ROOT,it)})
                    AdvSlider(p,m,"Skew H","advanced-transform-skew-x",skewX,-.95 .. .95,{skewX=it},format={"%.1f°".format(java.util.Locale.ROOT,Math.toDegrees(kotlin.math.atan(it)))})
                    AdvSlider(p,m,"Skew V","advanced-transform-skew-y",skewY,-.95 .. .95,{skewY=it},format={"%.1f°".format(java.util.Locale.ROOT,Math.toDegrees(kotlin.math.atan(it)))})
                    AdvSectionTitle(p,m,"Reference (Anchor Point)")
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        TransformAnchorSelector(p,m,pivotX,pivotY){x,y->pivotX=x;pivotY=y}
                        Column(Modifier.weight(1f)){
                            AdvSlider(p,m,"Pivot X","advanced-transform-pivot-x",pivotX,0.0..1.0,{pivotX=it})
                            AdvSlider(p,m,"Pivot Y","advanced-transform-pivot-y",pivotY,0.0..1.0,{pivotY=it})
                        }
                    }
                    AdvButton(p,m,"Apply Transform","advanced-transform-apply",::applyTransform,Modifier.fillMaxWidth(),StudioGlyph.Check,true)
                    AdvButton(p,m,"Reset pending transform","advanced-transform-reset",::reset,Modifier.fillMaxWidth(),StudioGlyph.Undo)
                    if(mode=="warp")AdvButton(p,m,"Bend editable paths","advanced-transform-bend",{onPortraitTool("transform.warp")},Modifier.fillMaxWidth(),StudioGlyph.Vector)
                }
                if(tab=="align"||tab=="transform"){
                    AdvSectionTitle(p,m,"Alignment")
                    listOf(listOf("left","center-x","right"),listOf("top","center-y","bottom")).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        row.forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-transform-align-$id",{s.perform{engine.alignAdvancedSelection(id)}},Modifier.weight(1f),
                            StudioGlyph.Guides,enabled=engine.selection.size>=2,compact=true)}
                    }}
                    AdvSectionTitle(p,m,"Distribute")
                    AdvToggle(p,m,"Equal gaps","advanced-transform-equal-gaps",equalGaps){equalGaps=it}
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){listOf("horizontal","vertical").forEach{id->
                        AdvButton(p,m,geometryLabel(id),"advanced-transform-distribute-$id",{s.perform{engine.distributeAdvancedSelection(id,equalGaps)}},Modifier.weight(1f),
                            StudioGlyph.Guides,enabled=engine.selection.size>=3,compact=true)
                    }}
                }
                if(tab=="arrange"){
                    AdvSectionTitle(p,m,"Arrange actual objects")
                    val editable=doc.activeLayer.objects.filter{it.kind!="erase"&&it.shape !in setOf("canvas","region-cut")&&it.objectVisible!=false}
                    if(editable.isEmpty())AdvText("No editable artwork on this layer.",p,m,17,muted=true)
                    editable.reversed().forEachIndexed{index,obj->AdvButton(p,m,if(obj.kind=="text")obj.text.take(42)else"${geometryLabel(obj.kind)} ${editable.size-index}",
                        "advanced-transform-object-${obj.id}",{s.perform{if(obj.id in engine.selection){val remaining=engine.selection-obj.id;engine.clearSelection();remaining.forEach{engine.selectAdvancedObject(it,true)};true}else engine.selectAdvancedObject(obj.id,additive=true)}},Modifier.fillMaxWidth(),StudioGlyph.Select,chosen=obj.id in engine.selection)}
                    AdvButton(p,m,"All editable objects","advanced-transform-arrange-select-all",{s.perform{engine.selectAll()}},Modifier.fillMaxWidth(),StudioGlyph.Select)
                    AdvButton(p,m,"Clear selection","advanced-transform-arrange-clear",{s.perform{engine.clearSelection()}},Modifier.fillMaxWidth(),StudioGlyph.Close)
                    AdvButton(p,m,"Layer order & groups","advanced-transform-layer-order",{s.onPageChange(AdvancedDrawingPage.Layers)},Modifier.fillMaxWidth(),StudioGlyph.Layers)
                }
                AdvSectionTitle(p,m,"Snapping")
                val guide=engine.advancedGuideState
                AdvToggle(p,m,"Snap to Grid","advanced-transform-grid-snap",guide.gridSnap){s.perform{engine.setAdvancedGuideState(guide.copy(gridSnap=it))}}
                AdvToggle(p,m,"Snap to Guides","advanced-transform-guide-snap",guide.guideSnap){s.perform{engine.setAdvancedGuideState(guide.copy(guideSnap=it))}}
                AdvToggle(p,m,"Snap to Objects","advanced-transform-object-snap",guide.snapObjects==true){s.perform{engine.setAdvancedGuideState(guide.copy(snapObjects=it))}}
                AdvButton(p,m,"Grid and guide settings","advanced-transform-guide-settings",{s.openSection(AdvancedDrawingPage.Guides,"grid")},Modifier.fillMaxWidth(),StudioGlyph.Grid)
                notice?.let{AdvText(it,p,m,17,muted=true,maxLines=4)}
            }
        }
        warpDialog?.let{mode->AdvancedRasterWarpDialog(p,m,s,mode,{warpDialog=null})}
    }
}
