package com.grapsee.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

private val geomFamilies=linkedMapOf(
    "shapes" to listOf("rectangle","rounded-rectangle","circle","ellipse","triangle","diamond","pentagon","hexagon","octagon","star","burst","cloud","heart","crescent"),
    "lines" to listOf("line","arrow","double-arrow"),"polygons" to listOf("triangle","diamond","pentagon","hexagon","octagon","polygon"),
    "stars" to listOf("star","burst"),"curves" to listOf("curve","arc","cloud","heart","crescent"))
internal fun geometryLabel(id:String)=id.split("-").joinToString(" "){it.replaceFirstChar(Char::uppercase)}
internal fun geometryRegionBounds(region:GeometryRegion):GeometryRect{
    val boxes=region.contours.map(DrawingGeometry::bounds)
    val left=boxes.minOf{it.x};val top=boxes.minOf{it.y};val right=boxes.maxOf{it.x+it.width};val bottom=boxes.maxOf{it.y+it.height}
    return GeometryRect(left,top,right-left,bottom-top)
}
internal fun GeometryRegion.mapToRect(rect:GeometryRect):GeometryRegion{
    val old=geometryRegionBounds(this)
    require(old.width>.001&&old.height>.001){"Choose an object with nonzero width and height."}
    return GeometryRegion(contours.map{DrawingGeometry.transform(it,GeometryPoint(rect.x-old.x,rect.y-old.y),
        scaleX=rect.width/old.width,scaleY=rect.height/old.height,origin=GeometryPoint(old.x,old.y))})
}
@Composable internal fun GeometryShapeIcon(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,id:String,modifier:Modifier=Modifier){
    val path=remember(id){runCatching{DrawingGeometry.shape(id,GeometryRect(9.0,9.0,82.0,82.0))}.getOrNull()}
    Canvas(modifier){
        if(path==null)return@Canvas
        val points=runCatching{DrawingGeometry.flatten(path,.25)}.getOrNull()?:return@Canvas
        val glyph=Path();points.forEachIndexed{i,point->
            val x=(point.x/100*size.width).toFloat();val y=(point.y/100*size.height).toFloat()
            if(i==0)glyph.moveTo(x,y)else glyph.lineTo(x,y)
        }
        if(path.closed)glyph.close()
        drawPath(glyph,p.gold,style=Stroke(m.d(2,1.1f).toPx(),cap=StrokeCap.Round,join=StrokeJoin.Round))
    }
}
@Composable internal fun VectorColourField(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,label:String,tag:String,value:String,onValue:(String)->Unit){
    var text by remember(value){mutableStateOf(value)}
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        Box(Modifier.size(m.d(34,24f)).advPanel(p,m.d(8,4f)).padding(2.dp).background(Color(android.graphics.Color.parseColor(value))))
        AdvText(label,p,m,15)
        AdvField(p,m,text,{text=it.take(7)},tag,Modifier.weight(1f),"#RRGGBB",onCommit={AdvancedColourMath.canonical(text)?.let(onValue)})
        AdvIcon(p,m,StudioGlyph.Check,"Apply $label","$tag-apply",{AdvancedColourMath.canonical(text)?.let(onValue)})
    }
}
@Composable internal fun AdvancedVectorStyleControls(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,style:AdvancedVectorStyle,update:(AdvancedVectorStyle)->Unit){
    AdvToggle(p,m,"Fill","advanced-vector-fill-enabled",style.fillColor!=null){enabled->
        if(enabled||style.strokeColor!=null)update(style.copy(fillColor=if(enabled)style.fillColor?:"#748530"else null))
    }
    style.fillColor?.let{value->VectorColourField(p,m,"Fill","advanced-vector-fill-hex",value){update(style.copy(fillColor=it))}
        AdvSlider(p,m,"Fill Opacity","advanced-vector-fill-opacity",style.fillOpacity,0.0..1.0,{update(style.copy(fillOpacity=it))})}
    AdvToggle(p,m,"Stroke","advanced-vector-stroke-enabled",style.strokeColor!=null){enabled->
        if(enabled||style.fillColor!=null)update(style.copy(strokeColor=if(enabled)style.strokeColor?:"#F5E9C5"else null))
    }
    style.strokeColor?.let{value->
        VectorColourField(p,m,"Stroke","advanced-vector-stroke-hex",value){update(style.copy(strokeColor=it))}
        AdvSlider(p,m,"Stroke Width","advanced-vector-stroke-width",style.strokeWidth,.5..128.0,{update(style.copy(strokeWidth=it))},format={"%.1f px".format(java.util.Locale.ROOT,it)})
        AdvSlider(p,m,"Stroke Opacity","advanced-vector-stroke-opacity",style.strokeOpacity,0.0..1.0,{update(style.copy(strokeOpacity=it))})
        AdvTabs(p,m,listOf("butt","round","square").map{AdvTab(it,geometryLabel(it))},style.lineCap,"advanced-vector-cap",{update(style.copy(lineCap=it))},Modifier.fillMaxWidth())
        AdvTabs(p,m,listOf("miter","round","bevel").map{AdvTab(it,geometryLabel(it))},style.lineJoin,"advanced-vector-join",{update(style.copy(lineJoin=it))},Modifier.fillMaxWidth())
        AdvToggle(p,m,"Dash","advanced-vector-dash",style.dash.isNotEmpty()){update(style.copy(dash=if(it)listOf(12.0,8.0)else emptyList()))}
        if(style.dash.isNotEmpty())AdvSlider(p,m,"Dash length","advanced-vector-dash-length",style.dash.first(),1.0..128.0,
            {value->update(style.copy(dash=listOf(value,style.dash.getOrElse(1){value})))},format={"${it.roundToInt()} px"})
    }
}
@Composable internal fun GeometryRectControls(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,rect:GeometryRect,doc:DrawingDocument,tag:String,update:(GeometryRect)->Unit){
    var linked by rememberSaveable{mutableStateOf(false)}
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvText("X",p,m,17);AdvNumber(p,m,rect.x,-doc.width*2.0..doc.width*3.0,"X","$tag-x",{update(rect.copy(x=it))},Modifier.weight(1f),formatter={"%.1f px".format(java.util.Locale.ROOT,it)})
        AdvText("Y",p,m,17);AdvNumber(p,m,rect.y,-doc.height*2.0..doc.height*3.0,"Y","$tag-y",{update(rect.copy(y=it))},Modifier.weight(1f),formatter={"%.1f px".format(java.util.Locale.ROOT,it)})
    }
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvText("W",p,m,17);AdvNumber(p,m,rect.width,.5..doc.width*3.0,"W","$tag-width",{v->update(rect.copy(width=v,height=if(linked&&rect.width>0)rect.height*v/rect.width else rect.height))},Modifier.weight(1f),formatter={"%.1f px".format(java.util.Locale.ROOT,it)})
        AdvIcon(p,m,if(linked)StudioGlyph.Lock else StudioGlyph.Unlock,"Link proportions","$tag-link",{linked=!linked},linked,px=32)
        AdvText("H",p,m,17);AdvNumber(p,m,rect.height,.5..doc.height*3.0,"H","$tag-height",{v->update(rect.copy(height=v,width=if(linked&&rect.height>0)rect.width*v/rect.height else rect.width))},Modifier.weight(1f),formatter={"%.1f px".format(java.util.Locale.ROOT,it)})
    }
}
@Composable internal fun AdvancedShapeWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf("shape")};var family by rememberSaveable{mutableStateOf("shapes")}
    var shape by rememberSaveable{mutableStateOf("rectangle")};var sides by rememberSaveable{mutableIntStateOf(6)}
    var inner by rememberSaveable{mutableDoubleStateOf(.48)};var radius by rememberSaveable{mutableDoubleStateOf(20.0)}
    var rotation by rememberSaveable{mutableDoubleStateOf(0.0)}
    val doc=engine.document
    var rect by remember(doc.id){mutableStateOf(GeometryRect(doc.width*.24,doc.height*.25,doc.width*.4,doc.height*.36))}
    var style by remember(doc.id){mutableStateOf(AdvancedVectorStyle(fillColor=engine.brush.color,strokeColor="#F5E9C5",strokeWidth=2.0))}
    val selected=doc.activeLayer.objects.firstOrNull{it.id in engine.selection&&it.vectorRegion!=null}
    val region=selected?.let{engine.advancedVectorRegion(it.id)}
    val actualStyle=selected?.advancedVectorStyle?:style
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Shapes,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        paperNative=paperNative,onFullControls=onFullControls){p,m,s->
        fun updateStyle(next:AdvancedVectorStyle){
            if(selected!=null&&region!=null){s.perform{engine.updateAdvancedVector(selected.id,region,next)}}else style=next
        }
        fun addShape(){
            s.perform{
                val path=DrawingGeometry.shape(shape,rect,sides,inner,radius)
                val next=style.copy(shapeLabel=geometryLabel(shape),fillColor=style.fillColor.takeIf{path.closed},
                    strokeColor=style.strokeColor?:if(!path.closed)engine.brush.color else null)
                engine.insertAdvancedVector(GeometryRegion(listOf(path)),next)
            }
        }
        fun boolean(op:String){s.perform{engine.combineAdvancedVectors(engine.selection.toList(),op)}}
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            PaperAdvancedSplit(pp,regular,"workspaces",{id->if(id=="workspaces")onFullControls()else s.navigate(id)},main={
                PaperAdvancedLiveDrawing(pp,regular,s)
            },inspector={
                PaperText("Shape",pp,16.5f,true,Modifier.padding(vertical=13.dp))
                PaperAdvancedIconChoices(pp,listOf(Triple("rectangle","Square","Rectangle"),Triple("ellipse","Circle","Ellipse"),
                    Triple("triangle","Triangle","Triangle"),Triple("polygon","Hexagon","Polygon"),
                    Triple("star","Star","Star"),Triple("line","Minus","Line")),shape,"advanced-shape-choice"){shape=it}
                Spacer(Modifier.height(5.dp))
                PaperAdvancedStepper(pp,"Sides",sides,3..24,"advanced-shape-sides"){sides=it;shape="polygon"}
                PaperAdvancedRange(pp,"Stroke width",actualStyle.strokeWidth,0.0..128.0,"advanced-vector-stroke-width",display={"${it.roundToInt()} px"}){
                    updateStyle(actualStyle.copy(strokeWidth=it,strokeColor=actualStyle.strokeColor?:engine.brush.color))
                }
                PaperAdvancedToggle(pp,"Snap to grid",engine.advancedGuideState.gridSnap,"advanced-shape-grid-snap"){
                    s.perform{engine.setAdvancedGuideState(engine.advancedGuideState.copy(gridSnap=it))}
                }
                PaperAdvancedPrimary(pp,"Insert shape","advanced-shape-insert",!doc.activeLayer.locked,::addShape)
                if(region!=null)PaperText("Selected shape is editable on the canvas.",pp,11.5f,color=pp.secondary,maxLines=3)
            })
            return@AdvancedCanvasFrame
        }
        Column(Modifier.fillMaxSize(),verticalArrangement=Arrangement.spacedBy(m.gap)){
            Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvRail(p,m,listOf(AdvTab("pen","Pen",StudioGlyph.Ink),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
                    AdvTab("shapes","Shapes",StudioGlyph.Shapes),AdvTab("selection","Select",StudioGlyph.Select),AdvTab("typography","Text",StudioGlyph.Text),
                    AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("colour-studio","Colour",StudioGlyph.Colour),AdvTab("guides","Guides",StudioGlyph.Guides),AdvTab("import-export","Import",StudioGlyph.Import)),
                    "shapes",{if(it=="shapes")tab="shape"else s.navigate(it)},Modifier.weight(.055f),tag="advanced-shape-rail")
                Column(Modifier.weight(.63f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvancedLiveCanvas(p,m,s,Modifier.weight(1f).fillMaxWidth())
                    Column(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvTabs(p,m,listOf(AdvTab("shapes","Shapes"),AdvTab("lines","Lines & Arrows"),AdvTab("polygons","Polygons"),AdvTab("stars","Stars"),
                            AdvTab("curves","Curves"),AdvTab("custom","Custom")),family,"advanced-shape-family",{id->family=id;geomFamilies[id]?.firstOrNull()?.let{shape=it}},
                            Modifier.fillMaxWidth(),scrollable=true)
                        if(family=="custom"){
                            val customs=doc.activeFrame.layers.flatMap{it.objects}.filter{it.vectorRegion!=null}
                            if(customs.isEmpty())AdvText("Your actual editable shapes can be reused here.",p,m,15,muted=true)
                            else Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                customs.forEach{obj->AdvButton(p,m,obj.advancedVectorStyle?.shapeLabel?:"Path","advanced-shape-custom-${obj.id}",{
                                    val physical=obj.vectorRegion!!.let{g->GeometryRegion(g.contours.map{DrawingGeometry.transform(it,scaleX=doc.width.toDouble(),scaleY=doc.height.toDouble())})}
                                    s.perform{engine.insertAdvancedVector(physical,obj.advancedVectorStyle?:style)}
                                },glyph=StudioGlyph.Duplicate,compact=true)}
                            }
                        }else Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).testTag("advanced-shape-choices"),horizontalArrangement=Arrangement.spacedBy(m.d(7,3f))){
                            geomFamilies[family].orEmpty().forEach{id->
                                Box(Modifier.size(m.d(66,39f)).advPanel(p,m.d(12,6f),id==shape).testTag("advanced-shape-$id")
                                    .semantics{contentDescription=geometryLabel(id);this.selected=id==shape}.clickable{shape=id},contentAlignment=Alignment.Center){
                                    GeometryShapeIcon(p,m,id,Modifier.fillMaxSize(.74f))
                                }
                            }
                        }
                    }
                }
                AdvPane(p,m,Modifier.weight(.31f),tag="advanced-shape-inspector"){
                    AdvTabs(p,m,listOf(AdvTab("shape","Shape",StudioGlyph.Shapes),AdvTab("style","Style",StudioGlyph.Ink),
                        AdvTab("geometry","Geometry",StudioGlyph.Guides),AdvTab("advanced","Advanced",StudioGlyph.Sliders)),tab,"advanced-shape-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                    if(tab=="shape"||tab=="geometry"){
                        AdvSectionTitle(p,m,"Shape Properties")
                        GeometryRectControls(p,m,region?.let(::geometryRegionBounds)?:rect,doc,"advanced-shape-rect"){next->
                            if(selected!=null&&region!=null)s.perform{engine.updateAdvancedVector(selected.id,region.mapToRect(next))}else rect=next
                        }
                        AdvSlider(p,m,"Rotation","advanced-shape-rotation",rotation,-180.0..180.0,{rotation=it},format={"${it.roundToInt()}°"})
                        AdvButton(p,m,"Rotate selected shape","advanced-shape-rotate-apply",{s.perform{engine.transformAdvancedSelection(rotation=rotation)};rotation=0.0},Modifier.fillMaxWidth(),StudioGlyph.Rotate,enabled=region!=null)
                        if(shape in setOf("polygon","star","burst"))AdvSlider(p,m,"Sides / points","advanced-shape-sides",sides.toDouble(),3.0..24.0,{sides=it.roundToInt()},format={it.roundToInt().toString()})
                        if(shape in setOf("star","burst"))AdvSlider(p,m,"Inner radius","advanced-shape-inner",inner,.1.. .9,{inner=it})
                        if(shape=="rounded-rectangle")AdvSlider(p,m,"Corner radius","advanced-shape-radius",radius,0.0..minOf(rect.width,rect.height)/2,{radius=it},format={"${it.roundToInt()} px"})
                    }
                    if(tab=="shape"||tab=="style"){AdvSectionTitle(p,m,"Fill & Stroke");AdvancedVectorStyleControls(p,m,actualStyle,::updateStyle)}
                    if(tab=="shape"||tab=="advanced"){
                        AdvSectionTitle(p,m,"Alignment & Distribution")
                        listOf(listOf("left","center-x","right"),listOf("top","center-y","bottom")).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            row.forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-shape-align-$id",{s.perform{engine.alignAdvancedSelection(id)}},Modifier.weight(1f),StudioGlyph.Guides,enabled=engine.selection.isNotEmpty(),compact=true)}
                        }}
                        Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){listOf("horizontal","vertical").forEach{id->
                            AdvButton(p,m,geometryLabel(id),"advanced-shape-distribute-$id",{s.perform{engine.distributeAdvancedSelection(id,true)}},Modifier.weight(1f),StudioGlyph.Guides,enabled=engine.selection.size>=3,compact=true)
                        }}
                        AdvSectionTitle(p,m,"Snapping & Guides")
                        val guide=engine.advancedGuideState
                        AdvToggle(p,m,"Snap to Grid","advanced-shape-grid-snap",guide.gridSnap){s.perform{engine.setAdvancedGuideState(guide.copy(gridSnap=it))}}
                        AdvToggle(p,m,"Snap to Guides","advanced-shape-guide-snap",guide.guideSnap){s.perform{engine.setAdvancedGuideState(guide.copy(guideSnap=it))}}
                        AdvToggle(p,m,"Snap to Objects","advanced-shape-object-snap",guide.snapObjects==true){s.perform{engine.setAdvancedGuideState(guide.copy(snapObjects=it))}}
                        AdvToggle(p,m,"Smart Snap","advanced-shape-smart-snap",guide.smartSnap){s.perform{engine.setAdvancedGuideState(guide.copy(smartSnap=it))}}
                        AdvButton(p,m,"Guides & Grid","advanced-shape-guides",{s.openSection(AdvancedDrawingPage.Guides,"grid")},Modifier.fillMaxWidth(),StudioGlyph.Grid)
                        AdvButton(p,m,"Dimensions & Measurement","advanced-shape-measure",{s.openSection(AdvancedDrawingPage.Guides,"measure")},Modifier.fillMaxWidth(),StudioGlyph.Guides)
                    }
                }
            }
            AdvArtworkFooter(p,m,s,listOf(AdvTab("select","Select",StudioGlyph.Select),AdvTab("add","Add Shape",StudioGlyph.Plus),AdvTab("union","Union",StudioGlyph.Duplicate),
                AdvTab("subtract","Subtract",StudioGlyph.Minus),AdvTab("intersect","Intersect",StudioGlyph.Duplicate),AdvTab("exclude","Exclude",StudioGlyph.Duplicate),
                AdvTab("path","To Path",StudioGlyph.Vector)),includeArtwork=false,onPick={id->when(id){"select"->s.onPageChange(AdvancedDrawingPage.VectorPaths)
                    "add"->addShape();"path"->s.onPageChange(AdvancedDrawingPage.VectorPaths);else->boolean(id)}})
        }
    }
}
@Composable internal fun AdvancedVectorWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf("path")};var contourIndex by rememberSaveable{mutableIntStateOf(0)}
    var nodeIndex by rememberSaveable{mutableIntStateOf(0)};var offset by rememberSaveable{mutableDoubleStateOf(12.0)}
    var tolerance by rememberSaveable{mutableDoubleStateOf(1.5)};var multi by rememberSaveable{mutableStateOf(false)}
    val doc=engine.document
    val direct=remember(engine){AdvancedDirectPath.forEngine(engine)}
    fun switchMode(s:AdvancedCanvasSession,mode:AdvancedDirectPath.Mode){
        if(direct.use(mode)){s.setPanMode(false);onMutation()}else s.report("Finish or cancel the current pen path first.")
    }
    val vectors=doc.activeLayer.objects.filter{engine.advancedVectorRegion(it.id)!=null}
    val selected=vectors.lastOrNull{it.id in engine.selection}
    val region=selected?.let{engine.advancedVectorRegion(it.id)}
    val contour=region?.contours?.getOrNull(contourIndex.coerceIn(0,(region.contours.lastIndex).coerceAtLeast(0)))
    val node=contour?.nodes?.getOrNull(nodeIndex.coerceIn(0,(contour.nodes.lastIndex).coerceAtLeast(0)))
    LaunchedEffect(selected?.id,direct.cursor){val cursor=direct.cursor?.takeIf{it.id==selected?.id};contourIndex=cursor?.contour?:0;nodeIndex=cursor?.node?:0}
    LaunchedEffect(contourIndex,nodeIndex){selected?.let{direct.inspect(it.id,contourIndex,nodeIndex)}}
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.VectorPaths,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,vectorDirect=direct,paperNative=paperNative,onFullControls=onFullControls,
        footer={p,m,s->AdvArtworkFooter(p,m,s,listOf(AdvTab("select","Select",StudioGlyph.Select),AdvTab("pen","Pen",StudioGlyph.Ink),AdvTab("node","Edit Path",StudioGlyph.Vector),
            AdvTab("simplify","Simplify",StudioGlyph.Vector),AdvTab("smooth","Smooth",StudioGlyph.Vector),AdvTab("offset","Offset",StudioGlyph.Transform),
            AdvTab("boolean","Boolean",StudioGlyph.Duplicate),AdvTab("shape","Convert to Shape",StudioGlyph.Shapes)),includeArtwork=false,
            onPick={id->when(id){"select"->s.onPageChange(AdvancedDrawingPage.Selection);"pen"->switchMode(s,AdvancedDirectPath.Mode.PEN);"node"->{switchMode(s,AdvancedDirectPath.Mode.NODE);tab="path"};"shape"->s.onPageChange(AdvancedDrawingPage.Shapes)
                "smooth"->{if(selected!=null&&region!=null)s.perform{engine.updateAdvancedVector(selected.id,GeometryRegion(region.contours.map(DrawingGeometry::smooth)))}}
                "simplify"->{if(selected!=null&&region!=null)s.perform{engine.updateAdvancedVector(selected.id,GeometryRegion(region.contours.map{DrawingGeometry.simplify(it,tolerance)}))}}
                "offset"->tab="effects";"boolean"->tab="effects";else->tab="path"}})}
    ){p,m,s->
        fun changePath(edit:(GeometryPath)->List<GeometryPath>){
            val objectId=selected?.id?:return;val r=region?:return;val current=contour?:return
            s.perform{
                val index=r.contours.indexOf(current);require(index>=0)
                val result=r.contours.take(index)+edit(current)+r.contours.drop(index+1)
                engine.updateAdvancedVector(objectId,GeometryRegion(result))
            }
        }
        fun styleUpdate(style:AdvancedVectorStyle){if(selected!=null&&region!=null)s.perform{engine.updateAdvancedVector(selected.id,region,style)}}
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            fun convert(mode:String){
                val current=contour?:return;val index=nodeIndex.coerceIn(current.nodes.indices)
                changePath{listOf(DrawingGeometry.convertNode(it,index,mode))}
            }
            PaperAdvancedSplit(pp,regular,"vector-paths",{id->when(id){
                "vector-paths"->{switchMode(s,AdvancedDirectPath.Mode.NODE);tab="path"}
                "workspaces"->onFullControls()
                else->s.navigate(id)
            }},main={PaperAdvancedLiveDrawing(pp,regular,s,vectorDirect=direct)},inspector={
                PaperAdvancedSegment(pp,listOf("path" to "Path","style" to "Style"),if(tab=="style")"style"else"path","advanced-vector-tab"){tab=it}
                if(direct.mode==AdvancedDirectPath.Mode.PEN){
                    PaperText("Tap or drag to place real Bézier anchors.",pp,12f,color=pp.secondary,modifier=Modifier.padding(vertical=8.dp),maxLines=4)
                    PaperAdvancedPrimary(pp,"Close path","advanced-pen-close",direct.count>=3){s.perform{direct.finish(engine,true)}}
                    PaperAdvancedPrimary(pp,"Finish open","advanced-pen-finish",direct.count>=2){s.perform{direct.finish(engine,false)}}
                    PaperAdvancedPrimary(pp,"Cancel path","advanced-pen-cancel"){direct.discard();switchMode(s,AdvancedDirectPath.Mode.NODE)}
                }else if(contour==null||node==null){
                    PaperText("Select a vector path, or create a new one.",pp,12.5f,color=pp.secondary,modifier=Modifier.padding(vertical=12.dp),maxLines=4)
                    PaperAdvancedPrimary(pp,"New path","advanced-vector-new-path"){switchMode(s,AdvancedDirectPath.Mode.PEN)}
                    PaperAdvancedPrimary(pp,"Shapes","advanced-vector-open-shapes"){s.onPageChange(AdvancedDrawingPage.Shapes)}
                }else if(tab=="style"){
                    AdvancedVectorStyleControls(p,m,selected?.advancedVectorStyle?:AdvancedVectorStyle(),::styleUpdate)
                }else{
                    Spacer(Modifier.height(8.dp))
                    PaperAdvancedChoice(pp,"Node type",if(node.mode=="corner")"corner"else"smooth",listOf("corner" to "Corner","smooth" to "Smooth"),
                        "paper-vector-node-type",onPick=::convert)
                    PaperAdvancedChoice(pp,"Handles",node.mode,listOf("corner" to "Independent","smooth" to "Aligned","symmetric" to "Mirrored"),
                        "paper-vector-handle-mode",onPick=::convert)
                    PaperAdvancedIconChoices(pp,listOf(Triple("corner","Hexagon","Corner node"),Triple("smooth","PenTool","Smooth node"),
                        Triple("symmetric","Link2","Mirrored handles")),node.mode,"paper-vector-node-icons",::convert)
                    PaperAdvancedToggle(pp,"Snap to points",engine.advancedGuideState.snapObjects==true,"paper-vector-snap-points"){
                        s.perform{engine.setAdvancedGuideState(engine.advancedGuideState.copy(snapObjects=it))}
                    }
                    PaperAdvancedPrimary(pp,if(contour.closed)"Open path"else"Close path","paper-vector-toggle-path",contour.closed||contour.nodes.size>=3){
                        changePath{listOf(it.copy(closed=!it.closed))}
                    }
                }
            })
            return@AdvancedCanvasFrame
        }
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("pen","Pen",StudioGlyph.Ink),AdvTab("node","Node",StudioGlyph.Vector),
                AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),AdvTab("vector-paths","Path",StudioGlyph.Vector),
                AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("colour-studio","Colour",StudioGlyph.Colour),AdvTab("import-export","Import",StudioGlyph.Import)),
                if(direct.mode==AdvancedDirectPath.Mode.PEN)"pen" else "node",{id->when(id){"pen"->switchMode(s,AdvancedDirectPath.Mode.PEN);"node","vector-paths"->{switchMode(s,AdvancedDirectPath.Mode.NODE);tab="path"};else->s.navigate(id)}},Modifier.weight(.055f),tag="advanced-vector-rail")
            AdvPane(p,m,Modifier.weight(.195f),scroll=false,tag="advanced-vector-objects"){
                AdvSectionTitle(p,m,"Paths & Objects",supplement=vectors.size.toString())
                AdvToggle(p,m,"Multi-select","advanced-vector-multiple",multi){multi=it}
                if(vectors.isEmpty())AdvText("Draw or add an actual vector path first.",p,m,16,muted=true,maxLines=3)
                LazyColumn(Modifier.weight(1f).fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    items(vectors.reversed(),key={it.id}){obj->
                        val actual=engine.advancedVectorRegion(obj.id)
                        Row(Modifier.fillMaxWidth().advPanel(p,m.radius,obj.id in engine.selection).padding(m.d(7,3f)),verticalAlignment=Alignment.CenterVertically){
                            AdvIcon(p,m,if(obj.objectVisible==false)StudioGlyph.EyeOff else StudioGlyph.Eye,"Toggle path visibility","advanced-vector-visible-${obj.id}",{
                                s.perform{engine.setAdvancedObjectVisibility(obj.id,obj.objectVisible==false)}
                            },px=34)
                            Column(Modifier.weight(1f).testTag("advanced-vector-object-${obj.id}").clickable{
                                s.perform{if(multi&&obj.id in engine.selection){val remaining=engine.selection-obj.id;engine.clearSelection();remaining.forEach{engine.selectAdvancedVector(it,true)};true}else engine.selectAdvancedVector(obj.id,multi)}
                            }.padding(m.d(6,3f))){
                                AdvText(obj.advancedVectorStyle?.shapeLabel?:"Path",p,m,18,chosen=obj.id in engine.selection,maxLines=2)
                                AdvText("Path · ${actual?.contours?.sumOf{it.nodes.size}?:0} nodes",p,m,14,muted=true,chosen=obj.id in engine.selection)
                            }
                        }
                    }
                }
                AdvButton(p,m,"New Path","advanced-vector-new-path",{switchMode(s,AdvancedDirectPath.Mode.PEN)},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(.425f).fillMaxHeight(),vectorDirect=direct)
            AdvPane(p,m,Modifier.weight(.31f),tag="advanced-vector-inspector"){
                AdvTabs(p,m,listOf(AdvTab("path","Path",StudioGlyph.Vector),AdvTab("shape","Shape",StudioGlyph.Shapes),AdvTab("style","Style",StudioGlyph.Ink),AdvTab("effects","Effects",StudioGlyph.Effects)),
                    tab,"advanced-vector-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                if(direct.mode==AdvancedDirectPath.Mode.PEN){
                    AdvSectionTitle(p,m,"Pen Construction",supplement=direct.count.toString())
                    AdvText("Tap for a corner. Drag for curved handles. Tap the first anchor to close.",p,m,15,muted=true,maxLines=3)
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvButton(p,m,"Finish open","advanced-pen-finish",{s.perform{direct.finish(engine,false)}},Modifier.weight(1f),StudioGlyph.Check,enabled=direct.count>=2,compact=true)
                        AdvButton(p,m,"Close path","advanced-pen-close",{s.perform{direct.finish(engine,true)}},Modifier.weight(1f),StudioGlyph.Vector,enabled=direct.count>=3,compact=true)
                    }
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvButton(p,m,"Undo anchor","advanced-pen-undo",{s.perform{direct.undoAnchor()}},Modifier.weight(1f),StudioGlyph.Undo,enabled=direct.pending,compact=true)
                        AdvButton(p,m,"Cancel","advanced-pen-cancel",{direct.discard();switchMode(s,AdvancedDirectPath.Mode.NODE)},Modifier.weight(1f),StudioGlyph.Close,compact=true)
                    }
                }else if(region==null||selected==null||contour==null){
                    AdvText("Choose a real path from the canvas or path list to edit its geometry.",p,m,17,muted=true,maxLines=4)
                    AdvButton(p,m,"Open Shapes & Geometry","advanced-vector-open-shapes",{s.onPageChange(AdvancedDrawingPage.Shapes)},Modifier.fillMaxWidth(),StudioGlyph.Shapes)
                }else{
                    if(tab=="path"){
                        AdvSectionTitle(p,m,"Path Properties")
                        AdvTabs(p,m,listOf(AdvTab("open","Open"),AdvTab("closed","Closed")),if(contour.closed)"closed"else"open","advanced-vector-path-type",{
                            changePath{path->listOf(path.copy(closed=it=="closed"))}
                        },Modifier.fillMaxWidth())
                        AdvText("${region.contours.sumOf{it.nodes.size}} editable nodes",p,m,17)
                        Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvButton(p,m,"Prev contour","advanced-vector-contour-prev",{contourIndex=(contourIndex-1).coerceAtLeast(0);nodeIndex=0},Modifier.weight(1f),enabled=contourIndex>0,compact=true)
                            AdvButton(p,m,"Next contour","advanced-vector-contour-next",{contourIndex=(contourIndex+1).coerceAtMost(region.contours.lastIndex);nodeIndex=0},Modifier.weight(1f),enabled=contourIndex<region.contours.lastIndex,compact=true)
                        }
                        AdvButton(p,m,"Reverse Direction","advanced-vector-reverse",{changePath{listOf(DrawingGeometry.reverse(it))}},Modifier.fillMaxWidth(),StudioGlyph.Rotate)
                        AdvSectionTitle(p,m,"Node Editing")
                        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvButton(p,m,"Previous","advanced-vector-node-prev",{nodeIndex=(nodeIndex-1).coerceAtLeast(0)},Modifier.weight(1f),enabled=nodeIndex>0,compact=true)
                            AdvText("${nodeIndex+1}/${contour.nodes.size}",p,m,16)
                            AdvButton(p,m,"Next","advanced-vector-node-next",{nodeIndex=(nodeIndex+1).coerceAtMost(contour.nodes.lastIndex)},Modifier.weight(1f),enabled=nodeIndex<contour.nodes.lastIndex,compact=true)
                        }
                        node?.let{current->
                            val index=nodeIndex.coerceIn(contour.nodes.indices)
                            AdvNumber(p,m,current.point.x,-doc.width*2.0..doc.width*3.0,"Node X","advanced-vector-node-x",{v->changePath{listOf(DrawingGeometry.moveNode(it,index,GeometryPoint(v,current.point.y))) }},Modifier.fillMaxWidth())
                            AdvNumber(p,m,current.point.y,-doc.height*2.0..doc.height*3.0,"Node Y","advanced-vector-node-y",{v->changePath{listOf(DrawingGeometry.moveNode(it,index,GeometryPoint(current.point.x,v))) }},Modifier.fillMaxWidth())
                            listOf(true,false).forEach{incoming->
                                val handle=(if(incoming)current.incoming else current.outgoing)?:current.point
                                val tag=if(incoming)"incoming"else"outgoing"
                                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                    AdvText(if(incoming)"In"else"Out",p,m,15)
                                    AdvNumber(p,m,handle.x,-doc.width*2.0..doc.width*3.0,"X","advanced-vector-handle-$tag-x",{v->changePath{listOf(DrawingGeometry.setHandle(it,index,incoming,GeometryPoint(v,handle.y),current.mode))}},Modifier.weight(1f))
                                    AdvNumber(p,m,handle.y,-doc.height*2.0..doc.height*3.0,"Y","advanced-vector-handle-$tag-y",{v->changePath{listOf(DrawingGeometry.setHandle(it,index,incoming,GeometryPoint(handle.x,v),current.mode))}},Modifier.weight(1f))
                                }
                            }
                            listOf(listOf("add","remove","convert","break"),listOf("join","smooth","corner","symmetric")).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                                row.forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-vector-node-$id",{
                                    when(id){
                                        "add"->changePath{path->listOf(DrawingGeometry.insertNode(path,index.coerceAtMost(if(path.closed)path.nodes.lastIndex else path.nodes.lastIndex-1),.5))}
                                        "remove"->{changePath{listOf(DrawingGeometry.removeNode(it,index))};nodeIndex=(nodeIndex-1).coerceAtLeast(0)}
                                        "break"->changePath{DrawingGeometry.breakPath(it,index)}
                                        "join"->s.perform{
                                            if(engine.selection.size==2)engine.joinAdvancedVectors(engine.selection.toList())else{
                                                require(region.contours.size>=2){"Select two open paths or two open contours to join."}
                                                engine.updateAdvancedVector(selected.id,GeometryRegion(listOf(DrawingGeometry.joinPaths(region.contours[0],region.contours[1]))+region.contours.drop(2)))
                                            }
                                        }
                                        "smooth","convert"->changePath{listOf(DrawingGeometry.convertNode(it,index,"smooth"))}
                                        else->changePath{listOf(DrawingGeometry.convertNode(it,index,id))}
                                    }
                                },Modifier.weight(1f),StudioGlyph.Vector,compact=true)}
                            }}
                        }
                    }
                    if(tab=="shape"){AdvSectionTitle(p,m,"Geometry");GeometryRectControls(p,m,geometryRegionBounds(region),doc,"advanced-vector-rect"){
                        rect->s.perform{engine.updateAdvancedVector(selected.id,region.mapToRect(rect))}
                    }}
                    if(tab=="style"||tab=="effects"){
                        val style=selected.advancedVectorStyle?:AdvancedVectorStyle(strokeColor=selected.color,strokeWidth=selected.size)
                        AdvSectionTitle(p,m,"Path Effects");AdvancedVectorStyleControls(p,m,style,::styleUpdate)
                    }
                    AdvSectionTitle(p,m,"Path Operations")
                    listOf(listOf("union","subtract","intersect"),listOf("exclude","divide")).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        row.forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-vector-boolean-$id",{s.perform{engine.combineAdvancedVectors(engine.selection.toList(),id)}},Modifier.weight(1f),StudioGlyph.Duplicate,enabled=engine.selection.size==2,compact=true)}
                    }}
                    AdvSlider(p,m,"Offset","advanced-vector-offset-value",offset,-128.0..128.0,{offset=it},format={"${it.roundToInt()} px"})
                    AdvButton(p,m,"Offset path","advanced-vector-offset-apply",{s.perform{engine.offsetAdvancedVector(selected.id,offset)}},Modifier.fillMaxWidth(),StudioGlyph.Transform)
                    AdvSlider(p,m,"Simplify tolerance","advanced-vector-tolerance",tolerance,.1..12.0,{tolerance=it},format={"%.1f px".format(java.util.Locale.ROOT,it)})
                    AdvButton(p,m,"Simplify selected path","advanced-vector-simplify",{s.perform{engine.updateAdvancedVector(selected.id,GeometryRegion(region.contours.map{DrawingGeometry.simplify(it,tolerance)}))}},Modifier.fillMaxWidth(),StudioGlyph.Vector)
                }
            }
        }
    }
}
