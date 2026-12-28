package com.grapsee.notes

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

/** Preview isolated paint against the *normalized* active graph; never replace the real engine to preview. */
internal fun diagramPaintPreview(doc:DrawingDocument,id:String,node:Boolean,np:AdvancedDiagramNodePaint?,ep:AdvancedDiagramEdgePaint?):DrawingDocument{
    val f=doc.activeFrame;val l=doc.activeLayer;val g=l.advancedDiagramGraph?:return doc
    val graph=if(node)g.copy(nodes=g.nodes.map{if(it.id==id)it.copy(paint=np)else it})
        else g.copy(edges=g.edges.map{if(it.id==id)it.copy(paint=ep)else it})
    val layer=l.copy(advancedDiagramGraph=graph)
    val frame=f.copy(layers=f.layers.map{if(it.id==l.id)layer else it})
    return doc.copy(frames=doc.frames.map{if(it.id==f.id)frame else it})
}

@Composable internal fun AdvancedDiagramElementPaint(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,
    base:AdvancedDiagramStyle,node:GeometryDiagramNode?,edge:GeometryDiagramEdge?){
    val id=node?.id?:edge?.id?:return;val doc=s.engine.document;val layerId=doc.activeLayerId;val frameId=doc.activeFrameId
    val originalNode=node?.paint;val originalEdge=edge?.paint
    var np by remember(id,originalNode){mutableStateOf(originalNode?:AdvancedDiagramNodePaint())}
    var ep by remember(id,originalEdge){mutableStateOf(originalEdge?:AdvancedDiagramEdgePaint())}
    val srcN=originalNode?:AdvancedDiagramNodePaint();val srcE=originalEdge?:AdvancedDiagramEdgePaint()
    val changed=if(node!=null)np!=srcN else ep!=srcE
    var preview by remember(id){mutableStateOf(doc)}
    LaunchedEffect(doc,id,np,ep){if(changed)delay(90);preview=if(!changed)doc else diagramPaintPreview(doc,id,node!=null,np.takeUnless{it.isEmpty},ep.takeUnless{it.isEmpty})}
    val identity=node?.title?.ifBlank{"Untitled node"}?:s.engine.advancedDiagramGraph?.let{g->
        val from=g.nodes.firstOrNull{it.id==edge?.fromId}?.title;val to=g.nodes.firstOrNull{it.id==edge?.toId}?.title
        "${from.orEmpty()} → ${to.orEmpty()}"}?:"Connector"
    AdvSectionTitle(p,m,identity)
    AdvText(if(changed)"Preview only. Apply makes one undoable change." else "Fields inherit diagram defaults until you change them.",p,m,14,muted=true,maxLines=3)
    AdvancedArtworkThumb(p,m,preview,Modifier.fillMaxWidth().height(m.d(128,50f)),"advanced-diagram-paint-preview",maxDimension=240)
    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvButton(p,m,"Apply","advanced-diagram-paint-apply",{
            val current=s.engine.document;val g=current.activeLayer.advancedDiagramGraph
            val same=layerId==current.activeLayerId&&frameId==current.activeFrameId&&if(node!=null)
                g?.nodes?.any{it.id==id&&it.paint==originalNode}==true else g?.edges?.any{it.id==id&&it.paint==originalEdge}==true
            if(!same)s.report("The selected element changed. Select it again before applying.")
            else s.perform{if(node!=null)s.engine.setDiagramNodePaint(id,np.takeUnless{it.isEmpty})else s.engine.setDiagramEdgePaint(id,ep.takeUnless{it.isEmpty})}
        },Modifier.weight(1f),StudioGlyph.Check,enabled=changed)
        AdvButton(p,m,"Cancel","advanced-diagram-paint-cancel",{np=srcN;ep=srcE},Modifier.weight(1f),StudioGlyph.Back,enabled=changed)
    }
    AdvButton(p,m,"Inherit all","advanced-diagram-paint-inherit-all",{np=AdvancedDiagramNodePaint();ep=AdvancedDiagramEdgePaint()},Modifier.fillMaxWidth(),
        StudioGlyph.Layers,enabled=if(node!=null)!np.isEmpty else !ep.isEmpty)
    @Composable fun inherit(label:String,key:String,on:Boolean,clear:()->Unit){
        if(on)AdvButton(p,m,"Inherit $label","advanced-diagram-paint-inherit-$key",clear,Modifier.fillMaxWidth(),StudioGlyph.Layers,compact=true)
    }
    if(node==null){
        VectorColourField(p,m,"Line colour","advanced-diagram-local-edge-color",ep.color?:base.strokeColor){ep=ep.copy(color=it)}
        inherit("line colour","line-color",ep.color!=null){ep=ep.copy(color=null)}
        AdvSlider(p,m,"Line width","advanced-diagram-local-edge-width",ep.width?:base.connectorWidth,.5..128.0,{ep=ep.copy(width=it)})
        inherit("line width","line-width",ep.width!=null){ep=ep.copy(width=null)}
        AdvSlider(p,m,"Opacity","advanced-diagram-local-edge-opacity",ep.opacity?:base.opacity,0.0..1.0,{ep=ep.copy(opacity=it)},format={"${(it*100).roundToInt()}%"})
        inherit("opacity","opacity",ep.opacity!=null){ep=ep.copy(opacity=null)}
        return
    }
    val v=np.resolve(base)
    VectorColourField(p,m,"Fill","advanced-diagram-local-fill",v.fillColor){np=np.copy(fillColor=it)}
    inherit("fill","fill",np.fillColor!=null){np=np.copy(fillColor=null)}
    VectorColourField(p,m,"Border","advanced-diagram-local-border",v.strokeColor){np=np.copy(strokeColor=it)}
    inherit("border","border",np.strokeColor!=null){np=np.copy(strokeColor=null)}
    AdvSlider(p,m,"Border width","advanced-diagram-local-border-width",v.strokeWidth,.5..128.0,{np=np.copy(strokeWidth=it)})
    inherit("border width","border-width",np.strokeWidth!=null){np=np.copy(strokeWidth=null)}
    AdvSlider(p,m,"Opacity","advanced-diagram-local-opacity",v.opacity,0.0..1.0,{np=np.copy(opacity=it)},format={"${(it*100).roundToInt()}%"})
    inherit("opacity","opacity",np.opacity!=null){np=np.copy(opacity=null)}
    AdvSlider(p,m,"Corner radius","advanced-diagram-local-radius",v.cornerRadius,0.0..512.0,{np=np.copy(cornerRadius=it)})
    inherit("radius","radius",np.cornerRadius!=null){np=np.copy(cornerRadius=null)}
    AdvToggle(p,m,"Shadow","advanced-diagram-local-shadow",v.shadow){np=np.copy(shadow=it)}
    inherit("shadow","shadow",np.shadow!=null){np=np.copy(shadow=null)}
    AdvSectionTitle(p,m,"Lettering")
    VectorColourField(p,m,"Text","advanced-diagram-local-text",v.textColor){np=np.copy(textColor=it)}
    inherit("text colour","text",np.textColor!=null){np=np.copy(textColor=null)}
    AdvTabs(p,m,listOf(AdvTab("fraunces","Fraunces"),AdvTab("cormorant-garamond","Cormorant Garamond"),AdvTab("system-serif","Serif"),AdvTab("system-sans","Sans"),AdvTab("system-mono","Mono")),v.fontFamily,
        "advanced-diagram-local-font",{np=np.copy(fontFamily=it)},Modifier.fillMaxWidth(),scrollable=true)
    inherit("font family","font",np.fontFamily!=null){np=np.copy(fontFamily=null)}
    AdvSlider(p,m,"Text size","advanced-diagram-local-size",v.fontSize,6.0..256.0,{np=np.copy(fontSize=it)})
    inherit("text size","size",np.fontSize!=null){np=np.copy(fontSize=null)}
    AdvToggle(p,m,"Bold","advanced-diagram-local-bold",v.bold){np=np.copy(bold=it)}
    inherit("bold","bold",np.bold!=null){np=np.copy(bold=null)}
    AdvToggle(p,m,"Italic","advanced-diagram-local-italic",v.italic){np=np.copy(italic=it)}
    inherit("italic","italic",np.italic!=null){np=np.copy(italic=null)}
    AdvToggle(p,m,"Underline","advanced-diagram-local-underline",v.underline){np=np.copy(underline=it)}
    inherit("underline","underline",np.underline!=null){np=np.copy(underline=null)}
    AdvTabs(p,m,listOf("left","center","right").map{AdvTab(it,geometryLabel(it))},v.textAlign,"advanced-diagram-local-align",
        {np=np.copy(textAlign=it)},Modifier.fillMaxWidth())
    inherit("alignment","align",np.textAlign!=null){np=np.copy(textAlign=null)}
}
