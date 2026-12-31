package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.testTag
import java.util.UUID
import kotlin.math.roundToInt

private val diagramKinds=listOf("mind-map","flowchart","org-chart","concept-map","uml","timeline","process-flow","venn","fishbone","matrix")
private val diagramNames=mapOf("mind-map" to "Mind Map","flowchart" to "Flowchart","org-chart" to "Org Chart","concept-map" to "Concept Map",
    "uml" to "UML Diagram","timeline" to "Timeline","process-flow" to "Process Flow","venn" to "Venn Diagram","fishbone" to "Fishbone","matrix" to "Matrix")
@Composable internal fun AdvancedDiagramsWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var paintScope by rememberSaveable{mutableStateOf("diagram")}
    var tab by rememberSaveable{mutableStateOf("style")}
    var diagramEditing by rememberSaveable{mutableStateOf(true)}
    var kind by rememberSaveable{mutableStateOf(engine.advancedDiagramGraph?.kind?:"mind-map")}
    var autoLayout by rememberSaveable{mutableStateOf(true)};var smartConnect by rememberSaveable{mutableStateOf(true)}
    var distribute by rememberSaveable{mutableStateOf(true)}
    var gap by rememberSaveable{mutableDoubleStateOf(16.0)}
    var nodeId by rememberSaveable{mutableStateOf<String?>(null)}
    var edgeId by rememberSaveable{mutableStateOf<String?>(null)}
    var connector by rememberSaveable{mutableStateOf("curve")}
    var arrow by rememberSaveable{mutableStateOf("end")}
    var newShape by rememberSaveable{mutableStateOf("rounded-rectangle")}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var nodeAddFailure by remember{mutableStateOf<String?>(null)}
    val paperEnabled=paperNative&&LocalGrapseePaper.current
    var selectedNodes by rememberSaveable{mutableStateOf(arrayListOf<String>())}
    val doc=engine.document;val graph=engine.advancedDiagramGraph
    val selected=graph?.nodes?.find{it.id==nodeId}
    val edge=graph?.edges?.find{it.id==edgeId}
    var draftStyle by remember(doc.activeLayerId){mutableStateOf(doc.activeLayer.advancedDiagramStyle?:AdvancedDiagramStyle())}
    val style=doc.activeLayer.advancedDiagramStyle?:draftStyle
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Diagrams,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        paperNative=paperNative,onFullControls=onFullControls,footer={p,m,s->AdvArtworkFooter(p,m,s,listOf(AdvTab("templates","Templates",StudioGlyph.Paper),AdvTab("elements","Elements",StudioGlyph.Diagram),
            AdvTab("stickers","Stickers",StudioGlyph.Stamp),AdvTab("icons","Icons",StudioGlyph.Grid),AdvTab("colour-studio","Colour Palette",StudioGlyph.Colour),
            AdvTab("materials","Materials",StudioGlyph.Layers),AdvTab("presets","Presets",StudioGlyph.Star)),includeArtwork=false,onPick={id->when(id){
                "templates"->dialog="templates";"elements"->{name="";dialog="new"};"icons"->dialog="icons"
                "stickers"->s.openSection(AdvancedDrawingPage.Materials,"stamps");else->s.navigate(id)}})}
    ){p,m,s->
        fun update(g:GeometryDiagramGraph?,layout:Boolean=false):Boolean{
            if(g==null)return s.perform{engine.setAdvancedDiagramGraph(null)}
            return s.perform{
                val next=if(layout){
                    val paper=GeometryRect(doc.width*.05,doc.height*.05,doc.width*.9,doc.height*.9)
                    DrawingDiagramLayout.layout(g,paper,if(distribute)gap else 0.0)
                }else g
                engine.setAdvancedDiagramGraph(next,style)
            }
        }
        fun changeStyle(v:AdvancedDiagramStyle){if(graph==null)draftStyle=v else if(s.perform{engine.setAdvancedDiagramStyle(v)})draftStyle=v}
        fun chooseKind(id:String){
            kind=id
            graph?.let{g->update(g.copy(kind=id),autoLayout)}
        }
        fun addNode(){
            if(name.isBlank())return
            val id=UUID.randomUUID().toString()
            val nw=(doc.width*.21).coerceIn(24.0,320.0);val nh=(doc.height*.09).coerceIn(20.0,100.0)
            val ix=((graph?.nodes?.size?:0)%4)*nw*.24
            val node=GeometryDiagramNode(id,name.trim().takeCompleteGraphemes(500),GeometryRect((doc.width-nw)*.5+ix,(doc.height-nh)*.5+ix,nw,nh),newShape)
            val prior=graph
            val parent=nodeId?.takeIf{source->prior?.nodes?.any{it.id==source}==true}
            val newEdge=if(smartConnect&&parent!=null)GeometryDiagramEdge(UUID.randomUUID().toString(),parent,id,connector,arrow)else null
            nodeAddFailure=null
            val added=if(paperEnabled)s.perform{engine.appendPaperDiagramNode(node,newEdge,kind,style,if(distribute)gap else 0.0)}
                else {
                    val next=if(prior==null)GeometryDiagramGraph(listOf(node),emptyList(),kind,id)
                    else prior.copy(nodes=prior.nodes+node,edges=prior.edges+listOfNotNull(newEdge))
                    update(next,autoLayout)
                }
            if(added){nodeId=id;edgeId=null;paintScope="node";selectedNodes=arrayListOf(id);dialog=null;name=""}
            else if(paperEnabled)nodeAddFailure=engine.lastError?:"Could not place the branch. Check the active layer and available space."
            else s.report(engine.lastError?:"The diagram does not fit. Increase canvas, reduce node sizes, or turn off Auto Layout.")
        }
        fun updateNode(rect:GeometryRect){
            val g=graph?:return;val n=selected?:return
            s.perform{engine.setAdvancedDiagramGraph(DrawingDiagramLayout.moveNode(g,n.id,rect),style)}
        }
        fun changeConnector(styleId:String,arrowId:String=arrow){
            connector=styleId;arrow=arrowId
            val g=graph;val e=edge
            if(g!=null&&e!=null)update(g.copy(edges=g.edges.map{if(it.id==e.id)it.copy(style=styleId,arrow=arrowId)else it}))
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("pen","Pen",StudioGlyph.Ink),AdvTab("brush","Brush",StudioGlyph.Brush),
            AdvTab("highlight","Highlighter",StudioGlyph.Ink),AdvTab("eraser","Eraser",StudioGlyph.Eraser),AdvTab("shapes","Shape",StudioGlyph.Shapes),
            AdvTab("diagrams","Diagram",StudioGlyph.Diagram),AdvTab("typography","Text",StudioGlyph.Text),AdvTab("connector","Connector",StudioGlyph.Vector),
            AdvTab("sticker","Sticker",StudioGlyph.Stamp),AdvTab("import-export","Import",StudioGlyph.Import))
        if(paperEnabled){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            fun newBranch(){
                nodeId=selected?.id?:graph?.rootId?:graph?.nodes?.firstOrNull()?.id
                smartConnect=true;name="";nodeAddFailure=null;dialog="new"
            }
            val actualShape=selected?.shape?:newShape
            val actualFill=selected?.paint?.fillColor?:style.fillColor
            PaperAdvancedSplit(pp,regular,"workspaces",{id->if(id=="workspaces")onFullControls()else{s.navigate(id)}},main={
                PaperAdvancedLiveDrawing(pp,regular,s,diagramEditing=true,selectedDiagramEdgeId=edgeId,
                    onDiagramEdgeSelected={id->edgeId=id;nodeId=null;selectedNodes=arrayListOf();paintScope="edge"},
                    onDiagramNodeSelected={id->nodeId=id;paintScope=if(id==null)"diagram"else"node";selectedNodes=ArrayList(listOfNotNull(id));edgeId=null})
            },inspector={
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText(if(kind in setOf("mind-map","concept-map"))"Mind map"else diagramNames[kind].orEmpty(),pp,16.5f,true,Modifier.weight(1f),maxLines=2)
                    PaperIconButton("Plus","Add branch",pp,Modifier.testTag("paper-diagram-add"),size=20.dp,tint=pp.action,action=::newBranch)
                }
                Spacer(Modifier.height(4.dp))
                PaperAdvancedChoice(pp,"Layout",kind,listOf("concept-map" to "Radial","mind-map" to "Branching","flowchart" to "Flowchart","org-chart" to "Organisation",
                    "timeline" to "Timeline","matrix" to "Matrix","process-flow" to "Process flow","venn" to "Venn","fishbone" to "Fishbone","uml" to "UML"),
                    "paper-diagram-layout",onPick=::chooseKind)
                PaperAdvancedChoice(pp,"Branches",edge?.style?:connector,listOf("curve" to "Curved","straight" to "Straight","elbow" to "Elbow","dashed" to "Dashed","arrow" to "Arrow"),
                    "paper-diagram-branches"){id->
                    connector=id
                    if(graph!=null){val changed=graph.copy(edges=graph.edges.map{if(edge!=null&&it.id!=edge.id)it else it.copy(style=id)})
                        update(changed)
                    }
                }
                PaperAdvancedChoice(pp,"Node shape",actualShape,listOf("rounded-rectangle" to "Rounded","rectangle" to "Rectangle","ellipse" to "Ellipse",
                    "circle" to "Circle","ribbon" to "Ribbon","cloud" to "Cloud","diamond" to "Diamond"),"advanced-diagram-node-shape"){shape->
                    if(graph!=null&&selected!=null)update(graph.copy(nodes=graph.nodes.map{if(it.id==selected.id)it.copy(shape=shape)else it}))
                    else newShape=shape
                }
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(0.dp)){
                    listOf("#9360ED","#FC8A98","#EE9C60","#6BC49A","#4CAABD","#6799E7").forEachIndexed{index,hex->
                        val chosen=actualFill.equals(hex,true)
                        Box(Modifier.size(48.dp).testTag("paper-diagram-colour-$index").semantics{contentDescription="Node colour $hex";this.selected=chosen}
                            .clickable(role=Role.Button){
                                if(graph!=null&&selected!=null){
                                    val color=if(index==0)"#FFFFFF"else"#181434"
                                    val next=(selected.paint?:AdvancedDiagramNodePaint()).copy(fillColor=hex,textColor=color)
                                    update(graph.copy(nodes=graph.nodes.map{if(it.id==selected.id)it.copy(paint=next)else it}))
                                }else changeStyle(style.copy(fillColor=hex,textColor=if(index==0)"#FFFFFF"else"#181434"))
                            },contentAlignment=Alignment.Center){
                            Box(Modifier.size(30.dp).then(if(chosen)Modifier.border(1.5.dp,pp.action,CircleShape).padding(3.dp)else Modifier)
                                .clip(CircleShape).background(Color(android.graphics.Color.parseColor(hex))),contentAlignment=Alignment.Center){
                                if(chosen)GrapseePaperIcon("Check",null,Modifier.size(14.dp),tint=Color.White)
                            }
                        }
                    }
                }
                PaperAdvancedPrimary(pp,if(graph==null)"Add first node"else"Add branch","advanced-diagram-add-node",!doc.activeLayer.locked,::newBranch)
                if(selected!=null)androidx.compose.material3.TextButton(onClick={name=selected.title;dialog="rename"},modifier=Modifier.heightIn(min=48.dp).testTag("paper-diagram-rename")){
                    PaperText("Edit node label",pp,12.5f,color=pp.action)
                }
            })
        }else Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"diagrams",{id->diagramEditing=id in setOf("selection","diagrams","connector");when(id){"selection","diagrams"->tab="data";"connector"->{if(selected!=null)dialog="connect"else s.report("Select a node first.")}
                "highlight"->{s.chooseTool("ink.brush");s.perform{engine.setBrush(opacity=.35,size=30.0)}};"sticker"->s.chooseTool("material.sticker");else->s.navigate(id)}},
                Modifier.weight(.058f),tag="advanced-diagram-rail")
            AdvPane(p,m,Modifier.weight(.145f),tag="advanced-diagram-tools"){
                AdvSectionTitle(p,m,"Diagram Tools")
                diagramKinds.forEach{id->AdvCategoryRow(p,m,diagramNames[id].orEmpty(),"advanced-diagram-kind-$id",{chooseKind(id)},StudioGlyph.Diagram,kind==id)}
                AdvSectionTitle(p,m,"Smart Assist")
                AdvToggle(p,m,"Auto Layout","advanced-diagram-auto-layout",autoLayout){autoLayout=it;if(it)graph?.let{g->update(g,true)}}
                AdvToggle(p,m,"Smart Connect","advanced-diagram-smart-connect",smartConnect){smartConnect=it}
                AdvToggle(p,m,"Align & Distribute","advanced-diagram-distribute",distribute){distribute=it;if(autoLayout)graph?.let{g->update(g,true)}}
                AdvButton(p,m,"Add node","advanced-diagram-add-node",{name="";dialog="new"},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                AdvButton(p,m,"Connect nodes","advanced-diagram-connect",{dialog="connect"},Modifier.fillMaxWidth(),StudioGlyph.Vector,enabled=selected!=null&&(graph?.nodes?.size?:0)>1)
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(.515f).fillMaxHeight(),diagramEditing=diagramEditing,selectedDiagramEdgeId=edgeId,onDiagramEdgeSelected={id->edgeId=id;nodeId=null;selectedNodes=arrayListOf();paintScope="edge";tab="style"},onDiagramNodeSelected={id->nodeId=id;paintScope=if(id==null)"diagram" else "node";selectedNodes=ArrayList(listOfNotNull(id));edgeId=null})
            AdvPane(p,m,Modifier.weight(.273f),tag="advanced-diagram-inspector"){
                AdvTabs(p,m,listOf(AdvTab("style","Style",StudioGlyph.Ink),AdvTab("layout","Layout",StudioGlyph.Guides),AdvTab("data","Data",StudioGlyph.Grid),AdvTab("export","Export",StudioGlyph.Export)),
                    tab,"advanced-diagram-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                if(tab=="style"){
                    val scope=when{paintScope=="node"&&selected!=null->"node";paintScope=="edge"&&edge!=null->"edge";else->"diagram"}
                    val targets=buildList{add(AdvTab("diagram","Diagram",StudioGlyph.Diagram));if(selected!=null)add(AdvTab("node","Selected node",StudioGlyph.Shapes));if(edge!=null)add(AdvTab("edge","Selected connector",StudioGlyph.Vector))}
                    AdvTabs(p,m,targets,scope,"advanced-diagram-paint-target",{paintScope=it},Modifier.fillMaxWidth(),scrollable=true)
                    if(scope!="diagram"){
                        key(doc.activeLayerId,scope,nodeId,edgeId){AdvancedDiagramElementPaint(p,m,s,style,if(scope=="node")selected else null,if(scope=="edge")edge else null)}
                        if(scope=="node"&&selected!=null&&graph!=null){
                            AdvSectionTitle(p,m,"Node shape")
                            AdvTabs(p,m,listOf("rounded-rectangle","rectangle","ribbon","cloud","ellipse","diamond").map{AdvTab(it,geometryLabel(it),StudioGlyph.Shapes)},selected.shape,
                                "advanced-diagram-node-shape",{shape->update(graph.copy(nodes=graph.nodes.map{if(it.id==selected.id)it.copy(shape=shape)else it}))},Modifier.fillMaxWidth(),scrollable=true)
                        }
                        if(scope=="edge"&&edge!=null){
                            AdvSectionTitle(p,m,"Connector route")
                            AdvTabs(p,m,listOf("curve","elbow","dashed","straight","arrow").map{AdvTab(it,geometryLabel(it),StudioGlyph.Vector)},edge.style,
                                "advanced-diagram-connector-style",{changeConnector(it,edge.arrow)},Modifier.fillMaxWidth(),scrollable=true)
                            AdvTabs(p,m,listOf("none","start","end","both").map{AdvTab(it,geometryLabel(it))},edge.arrow,"advanced-diagram-arrow",
                                {changeConnector(edge.style,it)},Modifier.fillMaxWidth(),scrollable=true)
                        }
                    }else{
                    AdvText("Diagram defaults apply wherever an element inherits them.",p,m,14,muted=true,maxLines=3)
                    AdvSectionTitle(p,m,"Default node style • next shape")
                    AdvTabs(p,m,listOf("rounded-rectangle","rectangle","ribbon","cloud","ellipse","diamond").map{AdvTab(it,geometryLabel(it),StudioGlyph.Shapes)},
                        newShape,"advanced-diagram-node-shape",{shape->newShape=shape},Modifier.fillMaxWidth(),scrollable=true)
                    VectorColourField(p,m,"Fill","advanced-diagram-fill",style.fillColor){changeStyle(style.copy(fillColor=it))}
                    VectorColourField(p,m,"Border","advanced-diagram-border",style.strokeColor){changeStyle(style.copy(strokeColor=it))}
                    AdvSlider(p,m,"Border Width","advanced-diagram-border-width",style.strokeWidth,.5..128.0,{changeStyle(style.copy(strokeWidth=it))},format={"%.1f px".format(java.util.Locale.ROOT,it)})
                    AdvSlider(p,m,"Corner Radius","advanced-diagram-corner-radius",style.cornerRadius,0.0..128.0,{changeStyle(style.copy(cornerRadius=it))},format={"${it.roundToInt()} px"})
                    AdvSlider(p,m,"Diagram opacity","advanced-diagram-default-opacity",style.opacity,0.0..1.0,{changeStyle(style.copy(opacity=it))},format={"${(it*100).roundToInt()}%"})
                    AdvToggle(p,m,"Shadow","advanced-diagram-shadow",style.shadow){changeStyle(style.copy(shadow=it))}
                    AdvSectionTitle(p,m,"Text Style")
                    AdvTabs(p,m,listOf(AdvTab("fraunces","Fraunces"),AdvTab("cormorant-garamond","Cormorant Garamond"),AdvTab("system-serif","Serif"),AdvTab("system-sans","Sans"),AdvTab("system-mono","Mono")),
                        style.fontFamily,"advanced-diagram-font",{changeStyle(style.copy(fontFamily=it))},Modifier.fillMaxWidth(),scrollable=true)
                    AdvSlider(p,m,"Text Size","advanced-diagram-font-size",style.fontSize,6.0..256.0,{changeStyle(style.copy(fontSize=it))},format={"${it.roundToInt()} px"})
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvButton(p,m,"B","advanced-diagram-bold",{changeStyle(style.copy(bold=!style.bold))},Modifier.weight(1f),chosen=style.bold,compact=true)
                        AdvButton(p,m,"I","advanced-diagram-italic",{changeStyle(style.copy(italic=!style.italic))},Modifier.weight(1f),chosen=style.italic,compact=true)
                        AdvButton(p,m,"U","advanced-diagram-underline",{changeStyle(style.copy(underline=!style.underline))},Modifier.weight(1f),chosen=style.underline,compact=true)
                    }
                    VectorColourField(p,m,"Text","advanced-diagram-text-color",style.textColor){changeStyle(style.copy(textColor=it))}
                    AdvTabs(p,m,listOf("left","center","right").map{AdvTab(it,geometryLabel(it))},style.textAlign,"advanced-diagram-text-align",{changeStyle(style.copy(textAlign=it))},Modifier.fillMaxWidth())
                    AdvSectionTitle(p,m,"Default connector • next route")
                    AdvTabs(p,m,listOf("curve","elbow","dashed","straight","arrow").map{AdvTab(it,geometryLabel(it),StudioGlyph.Vector)},connector,
                        "advanced-diagram-connector-style",{connector=it},Modifier.fillMaxWidth(),scrollable=true)
                    AdvSlider(p,m,"Line width","advanced-diagram-connector-width",style.connectorWidth,.5..128.0,{changeStyle(style.copy(connectorWidth=it))},format={"%.1f px".format(java.util.Locale.ROOT,it)})
                    AdvTabs(p,m,listOf("none","start","end","both").map{AdvTab(it,geometryLabel(it))},arrow,"advanced-diagram-arrow",
                        {arrow=it},Modifier.fillMaxWidth(),scrollable=true)
                    }
                }else if(tab=="layout"){
                    AdvSectionTitle(p,m,"Layout & Positions")
                    AdvSlider(p,m,"Node gap","advanced-diagram-gap",gap,0.0..128.0,{gap=it},format={"${it.roundToInt()} px"})
                    AdvButton(p,m,"Apply actual layout","advanced-diagram-layout-apply",{graph?.let{update(it,true)}},Modifier.fillMaxWidth(),StudioGlyph.Guides,true,enabled=graph!=null)
                    if(selected!=null)GeometryRectControls(p,m,selected.rect,doc,"advanced-diagram-node-rect",::updateNode)
                    AdvText("Select two or more nodes in Data to align them.",p,m,16,muted=true,maxLines=2)
                    listOf("left","center-x","right","top","center-y","bottom").chunked(3).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        row.forEach{id->AdvButton(p,m,geometryLabel(id),"advanced-diagram-align-$id",{
                            val g=graph?:return@AdvButton
                            val chosen=g.nodes.filter{it.id in selectedNodes}
                            s.perform{val offsets=DrawingGeometry.align(chosen.map{it.rect},id)
                                val mvs=chosen.mapIndexed{i,n->n.id to offsets[i]}.toMap()
                                engine.setAdvancedDiagramGraph(g.copy(nodes=g.nodes.map{n->mvs[n.id]?.let{d->n.copy(rect=n.rect.copy(x=n.rect.x+d.x,y=n.rect.y+d.y))}?:n}),style)}
                        },Modifier.weight(1f),StudioGlyph.Guides,enabled=selectedNodes.size>=2,compact=true)}
                    }}
                }else if(tab=="data"){
                    AdvSectionTitle(p,m,"Real Nodes (${graph?.nodes?.size?:0})")
                    if(graph==null)AdvText("Start with a real node. No example graph is loaded automatically.",p,m,17,muted=true,maxLines=3)
                    graph?.nodes?.forEach{node->
                        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                            AdvButton(p,m,node.title.ifBlank{"Untitled node"},"advanced-diagram-node-${node.id}",{nodeId=node.id;paintScope="node";selectedNodes=arrayListOf(node.id);edgeId=null},Modifier.weight(1f),StudioGlyph.Diagram,chosen=nodeId==node.id)
                            AdvIcon(p,m,StudioGlyph.Check,"Add or remove node from alignment selection","advanced-diagram-multiselect-${node.id}",{
                                selectedNodes=ArrayList(if(node.id in selectedNodes)selectedNodes-node.id else selectedNodes+node.id)
                            },chosen=node.id in selectedNodes,px=32)
                        }
                    }
                    if(selected!=null){
                        AdvButton(p,m,"Edit node label","advanced-diagram-edit-node",{name=selected.title;dialog="rename"},Modifier.fillMaxWidth(),StudioGlyph.Edit)
                        AdvButton(p,m,"Remove node","advanced-diagram-remove-node",{dialog="remove"},Modifier.fillMaxWidth(),StudioGlyph.Trash,danger=true)
                        AdvButton(p,m,"Connect selected node","advanced-diagram-node-connect",{dialog="connect"},Modifier.fillMaxWidth(),StudioGlyph.Vector,enabled=(graph?.nodes?.size?:0)>1)
                    }
                    AdvSectionTitle(p,m,"Connectors (${graph?.edges?.size?:0})")
                    graph?.edges?.forEach{connector->AdvButton(p,m,"${graph.nodes.find{it.id==connector.fromId}?.title.orEmpty()} → ${graph.nodes.find{it.id==connector.toId}?.title.orEmpty()}",
                        "advanced-diagram-edge-${connector.id}",{edgeId=connector.id;nodeId=null;paintScope="edge";tab="style"},Modifier.fillMaxWidth(),StudioGlyph.Vector,chosen=edgeId==connector.id)}
                    if(edge!=null)AdvButton(p,m,"Remove connector","advanced-diagram-remove-edge",{graph?.let{update(it.copy(edges=it.edges.filterNot{e->e.id==edge.id}))};edgeId=null},Modifier.fillMaxWidth(),StudioGlyph.Trash)
                }else{
                    AdvSectionTitle(p,m,"Export actual diagram")
                    AdvButton(p,m,"Drawing export studio","advanced-diagram-export",{s.onPageChange(AdvancedDrawingPage.ImportExport)},Modifier.fillMaxWidth(),StudioGlyph.Export,true)
                    AdvText("Editable project export preserves graph nodes and their real connections.",p,m,17,muted=true,maxLines=4)
                }
                AdvSectionTitle(p,m,"Layers")
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvIcon(p,m,StudioGlyph.Plus,"Add Layer","advanced-diagram-layer-add",{s.perform{engine.addLayer()};nodeId=null;edgeId=null})
                    AdvIcon(p,m,StudioGlyph.Layers,"Manage Layers","advanced-diagram-layer-manage",{s.onPageChange(AdvancedDrawingPage.Layers)})
                }
                doc.activeFrame.layers.reversed().forEach{l->AdvButton(p,m,l.name,"advanced-diagram-layer-${l.id}",{
                    s.perform{engine.selectLayer(l.id)};nodeId=null;edgeId=null
                },Modifier.fillMaxWidth(),StudioGlyph.Layers,chosen=l.id==doc.activeLayerId)}
            }
        }
        dialog?.let{id->AdvDialog(p,m,when(id){"new"->"Add diagram node";"rename"->"Edit diagram node";"connect"->"Connect nodes";"remove"->"Remove node";"icons"->"Node symbols";else->"Diagram Templates"},
            "advanced-diagram-dialog-$id",{dialog=null}){
            when(id){
                "new","rename"->{
                    AdvField(p,m,name,{name=it.takeCompleteGraphemes(500);nodeAddFailure=null},"advanced-diagram-node-title",Modifier.fillMaxWidth(),"Enter node label")
                    if(id=="new"&&paperEnabled)nodeAddFailure?.let{message->AdvText(message,p,m,14,muted=true,maxLines=6)}
                    AdvButton(p,m,"Apply","advanced-diagram-node-apply",{
                        if(id=="new")addNode()
                        else if(selected!=null&&graph!=null&&update(graph.copy(nodes=graph.nodes.map{if(it.id==selected.id)it.copy(title=name.trim())else it})))dialog=null
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=name.isNotBlank())
                }
                "connect"->{
                    if(selected==null)AdvText("Select the source node first.",p,m,17,muted=true)
                    else graph?.nodes?.filter{it.id!=selected.id}?.forEach{target->
                        AdvButton(p,m,target.title,"advanced-diagram-connect-target-${target.id}",{
                            val g=graph?:return@AdvButton
                            val e=GeometryDiagramEdge(UUID.randomUUID().toString(),selected.id,target.id,connector,arrow)
                            if(update(g.copy(edges=g.edges+e),autoLayout)){edgeId=e.id;nodeId=null;paintScope="edge";dialog=null}
                        },Modifier.fillMaxWidth(),StudioGlyph.Vector)
                    }
                }
                "remove"->{
                    AdvText("Remove this node and its attached connectors? You can Undo.",p,m,17,maxLines=3)
                    AdvButton(p,m,"Remove","advanced-diagram-remove-confirm",{
                        if(graph!=null&&selected!=null&&update(if(graph.nodes.size==1)null else DrawingDiagramLayout.removeNode(graph,selected.id))){nodeId=null;edgeId=null;dialog=null}
                    },Modifier.fillMaxWidth(),StudioGlyph.Trash,danger=true)
                }
                "icons"->listOf("✦","●","◆","✓","→","✿").forEach{glyph->AdvButton(p,m,glyph,"advanced-diagram-icon-$glyph",{name=glyph;dialog="new"},Modifier.fillMaxWidth(),StudioGlyph.Diagram)}
                else->diagramKinds.forEach{template->AdvButton(p,m,diagramNames[template].orEmpty(),"advanced-diagram-template-$template",{
                    chooseKind(template);name="";dialog="new"
                },Modifier.fillMaxWidth(),StudioGlyph.Diagram)}
            }
        }}
    }
}
