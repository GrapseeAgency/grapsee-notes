package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** All landscape pages edit the same live document. No demo art or temporary
 * substitute document. The portrait studio retains its own approved chrome. */
internal class AdvancedCanvasSession(
    val engine:DrawingEngine,val revision:Int,val zoom:Float,val setZoom:(Float)->Unit,
    val panMode:Boolean,val setPanMode:(Boolean)->Unit,val onMutation:()->Unit,
    val onPageChange:(AdvancedDrawingPage)->Unit,val onClose:()->Unit,val onPortraitTool:(String)->Unit,
    val onSave:()->Unit,val report:(String?)->Unit
){
    val document get()=engine.document
    fun perform(action:()->Any?):Boolean=try{
        engine.clearReportedError();val result=action();onMutation()
        if(result==false){report(engine.lastError?:"This action is not available for the active drawing.");false}else true
    }catch(e:Exception){report(e.message?.take(200)?:"Could not complete this drawing action.");false}
    fun chooseTool(id:String):Boolean=perform{engine.selectTool(id)}.also{if(it)setPanMode(false)}
    fun navigate(id:String){
        when(id){
            "canvas"->onClose();"pan"->setPanMode(!panMode)
            "brush","pencil"->chooseTool("pencil.graphite");"pen"->chooseTool("ink.fine")
            "eraser"->chooseTool("erase.hard");"blend"->chooseTool("blend.smudge")
            "fill"->chooseTool("fill.solid");"pick"->chooseTool("color.pick")
            "brushes"->onPageChange(AdvancedDrawingPage.BrushLibrary)
            else->AdvancedDrawingPage.fromId(id)?.let(onPageChange)?:onPortraitTool(id)
        }
    }
}
internal object AdvancedDrawingNavigationHint{
    private val hints=java.util.WeakHashMap<DrawingEngine,Pair<AdvancedDrawingPage,String>>()
    @Synchronized fun request(engine:DrawingEngine,page:AdvancedDrawingPage,tab:String){hints[engine]=page to tab}
    @Synchronized fun consume(engine:DrawingEngine,page:AdvancedDrawingPage):String?{
        val hint=hints[engine];return if(hint?.first==page){hints.remove(engine);hint.second}else null
    }
}
internal fun AdvancedCanvasSession.openSection(page:AdvancedDrawingPage,tab:String){
    AdvancedDrawingNavigationHint.request(engine,page,tab);onPageChange(page)
}
internal val commonDrawingRail=listOf(
    AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
    AdvTab("blend","Blend",StudioGlyph.Blend),AdvTab("selection","Select",StudioGlyph.Select),
    AdvTab("shapes","Shapes",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),
    AdvTab("fill","Fill",StudioGlyph.Fill),AdvTab("transform","Transform",StudioGlyph.Transform),
    AdvTab("guides","Guides",StudioGlyph.Guides),AdvTab("import-export","Import",StudioGlyph.Import))
@Composable internal fun AdvancedCanvasFrame(engine:DrawingEngine,dark:Boolean,page:AdvancedDrawingPage,revision:Int,
    onMutation:()->Unit,onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,
    modifier:Modifier=Modifier,saveLabel:String="Save",onFinish:(()->Unit)?=null,vectorDirect:AdvancedDirectPath?=null,
    paperNative:Boolean=false,onFullControls:(()->Unit)?=null,onPendingPreviewAction:((()->Unit)->Unit)?=null,
    paperGuardChromeDialogs:Boolean=false,footer:(@Composable (AdvancedStudioPalette,AdvancedStudioMeasure,AdvancedCanvasSession)->Unit)?=null,
    body:@Composable (AdvancedStudioPalette,AdvancedStudioMeasure,AdvancedCanvasSession)->Unit){
    var zoom by rememberSaveable(engine.document.id){mutableFloatStateOf(1f)}
    var panMode by rememberSaveable(engine.document.id){mutableStateOf(false)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var message by remember{mutableStateOf<String?>(null)}
    var focus by rememberSaveable{mutableStateOf(false)}
    var pendingNavigation by remember(engine){mutableStateOf<(() -> Unit)?>(null)}
    fun route(action:()->Unit){if(vectorDirect?.pending==true)pendingNavigation=action else action()}
    // Static-only pending previews own these genuine state-changing actions.
    // Every other Paper or legacy workspace still executes its real history directly.
    fun guardedPaperAction(action:()->Unit){if(onPendingPreviewAction!=null)onPendingPreviewAction(action)else action()}
    androidx.activity.compose.BackHandler(enabled=vectorDirect?.pending==true&&pendingNavigation==null&&dialog==null){route(onClose)}
    val session=AdvancedCanvasSession(engine,revision,zoom,{zoom=it.coerceIn(.25f,8f)},panMode,{panMode=it},onMutation,
        {page->route{onPageChange(page)}},{route(onClose)},{id->route{onPortraitTool(id)}},{route(onSave)},{message=it})
    val title=when(page){
        AdvancedDrawingPage.Layers->"11.06  Layers & Compositing"
        AdvancedDrawingPage.Guides->"11.11  Rulers, Grids & Perspective"
        AdvancedDrawingPage.CanvasPaper->"11.12 — Canvas & Paper Settings"
        AdvancedDrawingPage.Typography->"11.13 — Text & Calligraphy Studio"
        AdvancedDrawingPage.Materials->"11.14  Materials, Textures & Stamps"
        AdvancedDrawingPage.Effects->"11.15  Image Editing & Effects"
        AdvancedDrawingPage.Diagrams->"11.16  Diagrams & Mind Maps"
        AdvancedDrawingPage.Stylus->"11.17  Stylus & Gesture Settings"
        AdvancedDrawingPage.Animation->"11.18  Animation & Timeline"
        AdvancedDrawingPage.ImportExport->"11.19  Import & Export Studio"
        AdvancedDrawingPage.Presets->"11.20  Custom Tool Presets"
        else->page.title
    }
    val workspaceBody:@Composable (AdvancedStudioPalette,AdvancedStudioMeasure)->Unit={p,m->
        Box(Modifier.fillMaxSize()){
            if(focus)AdvancedLiveCanvas(p,m,session,Modifier.fillMaxSize(),vectorDirect=vectorDirect)else body(p,m,session)
            message?.let{notice->
                Row(Modifier.align(Alignment.TopCenter).padding(m.gap).widthIn(max=m.width*.62f).advPanel(p,m.radius)
                    .padding(m.gap).testTag("advanced-drawing-feedback"),verticalAlignment=Alignment.CenterVertically){
                    AdvText(notice,p,m,17,Modifier.weight(1f),maxLines=4)
                    AdvIcon(p,m,StudioGlyph.Close,"Dismiss","advanced-drawing-feedback-dismiss",{message=null},px=38)
                }
            }
        }
        pendingNavigation?.let{action->val pen=vectorDirect
            if(pen!=null)AdvDialog(p,m,"Unfinished pen path","advanced-pen-navigation",{pendingNavigation=null}){
                AdvText("Your path has "+pen.count+" anchors. Finish it before continuing, or discard only this draft.",p,m,17,maxLines=3)
                AdvButton(p,m,"Finish open and continue","advanced-pen-nav-finish",{
                    if(session.perform{pen.finish(engine,false)}){pendingNavigation=null;action()}
                },Modifier.fillMaxWidth(),StudioGlyph.Check,enabled=pen.count>=2)
                AdvButton(p,m,"Discard draft and continue","advanced-pen-nav-discard",{pen.discard();pendingNavigation=null;onMutation();action()},Modifier.fillMaxWidth(),StudioGlyph.Trash)
                AdvButton(p,m,"Keep editing","advanced-pen-nav-stay",{pendingNavigation=null},Modifier.fillMaxWidth(),StudioGlyph.Edit)
            }
        }
        when(dialog){
            "zoom"->AdvDialog(p,m,"Canvas view","advanced-drawing-zoom-dialog",{dialog=null}){
                AdvSlider(p,m,"Zoom","advanced-drawing-zoom-slider",zoom.toDouble(),.25..8.0,{zoom=it.toFloat()})
                listOf(.25f,.5f,1f,1.25f,2f,4f).forEach{value->
                    AdvButton(p,m,"${(value*100).roundToInt()}%","advanced-drawing-zoom-${(value*100).roundToInt()}",{zoom=value;dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Zoom,zoom==value)
                }
            }
            "tool-set"->AdvDialog(p,m,"Active custom tool set","advanced-drawing-toolset-dialog",{dialog=null}){
                val state=engine.advancedToolPresetState
                state.toolSets.find{it.id==state.activeToolSetId}?.toolIds?.forEach{id->DrawingCatalog.find(id)?.let{tool->AdvButton(p,m,tool.name,"advanced-drawing-toolset-$id",{
                    dialog=null;if(tool.kind=="action")session.onPortraitTool(id)else session.chooseTool(id)
                },Modifier.fillMaxWidth(),StudioGlyph.Brush)}}
                AdvButton(p,m,"Clear active tool set","advanced-drawing-toolset-clear",{session.perform{engine.clearAdvancedToolSet()};dialog=null},Modifier.fillMaxWidth())
            }
            "pages"->AdvDialog(p,m,"Drawing Studio Workspaces","advanced-drawing-page-menu",{dialog=null}){
                if(paperNative&&onFullControls!=null)AdvButton(p,m,"All advanced controls","paper-advanced-full-controls",{dialog=null;onFullControls()},Modifier.fillMaxWidth(),StudioGlyph.Settings)
                if((page==AdvancedDrawingPage.Layers&&LocalGrapseePaper.current)||paperNative){
                    AdvButton(p,m,"Pan canvas","advanced-drawing-pan",{panMode=!panMode;dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Transform,panMode)
                    AdvButton(p,m,"Toggle canvas grid","advanced-drawing-grid",{
                        session.perform{engine.setGuide(engine.document.guide.copy(kind=if(engine.document.guide.kind=="grid")"none"else"grid"))};dialog=null
                    },Modifier.fillMaxWidth(),StudioGlyph.Grid,engine.document.guide.kind=="grid")
                    if(engine.advancedToolPresetState.activeToolSetId!=null)AdvButton(p,m,"Active custom tool set","advanced-drawing-tool-set",{dialog="tool-set"},Modifier.fillMaxWidth(),StudioGlyph.Brush)
                    if(engine.advancedToolPresetState.activeLayoutId!=null)AdvButton(p,m,"Restore standard workspace layout","advanced-drawing-standard-layout",{session.perform{engine.clearAdvancedLayoutPreset()};dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Fit)
                }
                readyAdvancedDrawingPages.forEach{target->AdvButton(p,m,target.title,"advanced-drawing-open-${target.id}",{
                    dialog=null;session.onPageChange(target)
                },Modifier.fillMaxWidth(),advancedPageGlyph(target),target==page)}
            }
        }
    }
    if(page==AdvancedDrawingPage.Layers&&LocalGrapseePaper.current){
        PaperLayersFrame(dark,session,modifier,{focus=!focus;zoom=1f},{dialog="zoom"},{dialog="pages"},workspaceBody)
    }else if(paperNative&&LocalGrapseePaper.current){
        PaperAdvancedChrome(when(page){
                AdvancedDrawingPage.Selection->"Selection & masking"
                AdvancedDrawingPage.Shapes->"Shapes & geometry"
                AdvancedDrawingPage.VectorPaths->"Vector path editor"
                AdvancedDrawingPage.Transform->"Transform & align"
                AdvancedDrawingPage.Guides->"Rulers, grids & perspective"
                AdvancedDrawingPage.CanvasPaper->"Canvas & paper"
                AdvancedDrawingPage.Typography->"Text & calligraphy"
                AdvancedDrawingPage.Materials->"Materials & stamps"
                AdvancedDrawingPage.Effects->"Image editing & effects"
                AdvancedDrawingPage.Diagrams->"Diagrams & mind maps"
                else->page.title
            },page,dark,
            PaperAdvancedActions(session.onClose,
                {guardedPaperAction{session.perform{if(vectorDirect?.pending==true)vectorDirect.undoAnchor()else engine.undo()}}},
                {guardedPaperAction{session.perform{engine.redo()}}},engine.canUndo||vectorDirect?.pending==true,engine.canRedo&&vectorDirect?.pending!=true,
                zoom,{if(paperGuardChromeDialogs)guardedPaperAction{dialog="zoom"}else dialog="zoom"},
                {guardedPaperAction{focus=!focus;zoom=1f}},{session.onPageChange(AdvancedDrawingPage.Layers)},
                {session.onPageChange(AdvancedDrawingPage.ImportExport)},
                {if(paperGuardChromeDialogs)guardedPaperAction{dialog="pages"}else dialog="pages"},
                {route(onFinish?:onSave)},saveLabel),modifier){_,_->
            BoxWithConstraints(Modifier.fillMaxSize()){
                val m=AdvancedStudioMeasure((maxWidth.value/1536).coerceIn(.32f,1.25f),maxWidth,maxHeight,
                    androidx.compose.ui.platform.LocalDensity.current.fontScale>1.15f)
                workspaceBody(paperAdvancedDialogPalette(dark),m)
            }
        }
    }else{
    AdvancedStudioFrame(title,page.id,dark,session.onClose,modifier,referenceWidth=if(page==AdvancedDrawingPage.Layers)1536 else 1672,modern=page.modern,
        actions={p,m->
            AdvIcon(p,m,StudioGlyph.Undo,"Undo drawing edit","advanced-drawing-undo",{session.perform{if(vectorDirect?.pending==true)vectorDirect.undoAnchor() else engine.undo()}},enabled=engine.canUndo||vectorDirect?.pending==true)
            AdvIcon(p,m,StudioGlyph.Redo,"Redo drawing edit","advanced-drawing-redo",{session.perform{engine.redo()}},enabled=engine.canRedo&&vectorDirect?.pending!=true)
            if(page!=AdvancedDrawingPage.Selection)AdvIcon(p,m,StudioGlyph.Fit,"Focus actual canvas","advanced-drawing-fit",{focus=!focus;zoom=1f},focus)
            AdvButton(p,m,"${(zoom*100).roundToInt()}%","advanced-drawing-zoom",{dialog="zoom"},glyph=StudioGlyph.Zoom,compact=true)
            if(page!=AdvancedDrawingPage.Selection){
                AdvIcon(p,m,StudioGlyph.Transform,"Pan canvas","advanced-drawing-pan",{panMode=!panMode},panMode)
                AdvIcon(p,m,StudioGlyph.Grid,"Toggle canvas grid","advanced-drawing-grid",
                    {session.perform{engine.setGuide(engine.document.guide.copy(kind=if(engine.document.guide.kind=="grid")"none"else"grid"))}},engine.document.guide.kind=="grid")
            }
            AdvIcon(p,m,StudioGlyph.Layers,"Open layers & compositing","advanced-drawing-layers",{session.onPageChange(AdvancedDrawingPage.Layers)},page==AdvancedDrawingPage.Layers)
            AdvIcon(p,m,StudioGlyph.More,"Open drawing workspaces","advanced-drawing-more",{dialog="pages"})
            if(engine.advancedToolPresetState.activeToolSetId!=null)AdvIcon(p,m,StudioGlyph.Brush,"Active custom tool set","advanced-drawing-tool-set",{dialog="tool-set"})
            if(engine.advancedToolPresetState.activeLayoutId!=null)AdvIcon(p,m,StudioGlyph.Fit,"Restore standard workspace layout","advanced-drawing-standard-layout",{session.perform{engine.clearAdvancedLayoutPreset()}})
            AdvButton(p,m,saveLabel,"advanced-drawing-save",{route(onFinish?:onSave)},glyph=StudioGlyph.Check,chosen=true)
        },footer=if(footer==null)null else{p,m->if(!focus)footer(p,m,session)}
    ,body=workspaceBody)
    }

}
@Composable internal fun AdvancedLiveCanvas(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,session:AdvancedCanvasSession,
    modifier:Modifier=Modifier,tag:String="advanced-live-canvas",diagramEditing:Boolean=false,onDiagramNodeSelected:(String?)->Unit={},vectorDirect:AdvancedDirectPath?=null,onDiagramEdgeSelected:(String)->Unit={},selectedDiagramEdgeId:String?=null){
    Box(modifier.advPanel(p,m.d(19,9f)).padding(.8.dp).testTag(tag),contentAlignment=Alignment.Center){
        DrawingCanvas(session.engine,Modifier.fillMaxSize().clip(RoundedCornerShape(m.d(18,8f))),session.zoom,
            onChanged={session.onMutation();session.engine.lastError?.let(session.report)},onZoomChanged=session.setZoom,modelRevision=session.revision,navigationOnly=session.panMode,showAdvancedGuides=LocalAdvancedWorkspaceLayout.current?.showGuides!=false,diagramEditing=diagramEditing,onDiagramNodeSelected=onDiagramNodeSelected,vectorDirect=vectorDirect,onDiagramEdgeSelected=onDiagramEdgeSelected,selectedDiagramEdgeId=selectedDiagramEdgeId)
    }
}
/** Real artwork thumbnails asynchronously rendered for the selected document;
 * transparent layer pixels stay transparent. */
@Composable internal fun AdvancedArtworkThumb(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,doc:DrawingDocument,
    modifier:Modifier,tag:String,layerId:String?=null,frameId:String=doc.activeFrameId,maxDimension:Int=96){
    val bitmap by produceState<Bitmap?>(null,doc,layerId,frameId,maxDimension){
        value=withContext(Dispatchers.Default){
            try{
                if(layerId==null)DrawingRaster.render(doc,frameId,maxDimension)
                else DrawingRaster.layerThumbnailData(doc,layerId,maxDimension).let{BitmapFactory.decodeByteArray(it,0,it.size)}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        }
    }
    Box(modifier.advPanel(p,m.d(9,4f)).padding(1.dp).testTag(tag),contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),if(layerId==null)"Actual drawing preview"else"Actual layer preview",Modifier.fillMaxSize().clip(RoundedCornerShape(m.d(8,4f))),contentScale=ContentScale.Fit)}
            ?:StudioGlyphView(StudioGlyph.Layers,p.soft,Modifier.size(m.d(22,15f)))
    }
}
@Composable internal fun AdvLayerProperties(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession){
    val layer=s.document.activeLayer
    AdvSlider(p,m,"Opacity","advanced-layer-opacity",layer.opacity,0.0..1.0,{s.perform{ s.engine.setLayer(layer.id,opacity=it) }})
    var blend by rememberSaveable{mutableStateOf(false)}
    AdvLabelRow(p,m,"Blend Mode"){
        AdvButton(p,m,layer.blendMode.replaceFirstChar(Char::uppercase),"advanced-layer-blend",{blend=!blend},Modifier.weight(1f),StudioGlyph.Chevron)
    }
    if(blend)listOf("normal","multiply","screen","overlay","darken","lighten").forEach{id->
        AdvButton(p,m,id.replaceFirstChar(Char::uppercase),"advanced-layer-blend-$id",{if(s.perform{s.engine.setLayer(layer.id,blendMode=id)})blend=false},
            Modifier.fillMaxWidth(),StudioGlyph.Blend,chosen=layer.blendMode==id,compact=true)
    }
}
@Composable internal fun AdvLayerRows(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,modifier:Modifier=Modifier,
    tag:String="advanced-layer-list",selectedFolderId:String?=null,onFolderSelect:(String)->Unit={},onLayerSelect:()->Unit={}){
    val doc=s.document;val folders=doc.activeFrame.layerFolders.orEmpty()
    val layers=doc.activeFrame.layers
    data class Entry(val id:String,val folder:Boolean,val depth:Int,val descendants:Int=0)
    val rows=buildList{
        fun walk(nodes:List<AdvancedLayerNode>,depth:Int){
            nodes.reversed().forEach{node->
                node.folderId?.let{id->
                    fun count(children:List<AdvancedLayerNode>):Int=children.sumOf{child->if(child.layerId!=null)1 else count(child.children)}
                    add(Entry(id,true,depth,count(node.children)))
                    if(folders.none{it.id==id && it.collapsed==true})walk(node.children,depth+1)
                }
                node.layerId?.let{add(Entry(it,false,depth))}
            }
        };walk(AdvancedLayerTree.nodes(doc.activeFrame),0)
    }
    LazyColumn(modifier.testTag(tag),verticalArrangement=Arrangement.spacedBy(m.d(4,2f))){
        items(rows,key={it.id}){row->
            val folder=if(row.folder)folders.firstOrNull{it.id==row.id}else null
            val layer=if(!row.folder)layers.firstOrNull{it.id==row.id}else null
            val chosen=if(folder!=null)folder.id==selectedFolderId else selectedFolderId==null&&layer?.id==doc.activeLayerId
            Row(Modifier.fillMaxWidth().then(if(chosen)Modifier.advPanel(p,m.d(13,6f),true)else Modifier)
                .padding(start=m.d((row.depth*14).coerceAtMost(64),0f),top=m.d(5,3f),bottom=m.d(5,3f))
                .testTag(if(folder!=null)"advanced-folder-${row.id}"else"advanced-layer-${row.id}").semantics{selected=chosen}.clickable{
                    if(folder!=null)onFolderSelect(folder.id)else if(s.perform{s.engine.selectLayer(row.id)})onLayerSelect()
                },verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.spacedBy(m.d(7,3f))){
                val visible=folder?.visible?:layer?.visible?:false
                AdvIcon(p,m,if(visible)StudioGlyph.Eye else StudioGlyph.EyeOff,"Toggle visibility","advanced-layer-visibility-${row.id}",{
                    s.perform{if(folder!=null)s.engine.setLayerFolder(folder.id,visible=!visible)else s.engine.setLayer(row.id,visible=!visible)}
                },px=31)
                if(folder!=null){
                    AdvIcon(p,m,if(folder.collapsed==true)StudioGlyph.Chevron else StudioGlyph.Up,"Toggle group","advanced-folder-expand-${row.id}",{
                        s.perform{s.engine.setLayerFolderExpanded(folder.id,folder.collapsed==true)}
                    },px=31);StudioGlyphView(StudioGlyph.Layers,p.gold,Modifier.size(m.d(31,22f)))
                }else AdvancedArtworkThumb(p,m,doc,Modifier.width(m.d(78,43f)).height(m.d(51,29f)),"advanced-layer-thumbnail-${row.id}",layerId=row.id)
                Column(Modifier.weight(1f).padding(vertical=m.d(5,3f))){
                    AdvText(folder?.name?:layer?.name.orEmpty(),p,m,18,chosen=chosen,maxLines=2)
                    AdvText(if(folder!=null)"${row.descendants} layers"else "${doc.width} × ${doc.height} · ${layer?.blendMode.orEmpty()}",p,m,13,muted=true,chosen=chosen,maxLines=1)
                }
                val locked=folder?.locked?:layer?.let{AdvancedLayerTree.locked(it,doc.activeFrame)}?:false
                if(locked)StudioGlyphView(StudioGlyph.Lock,p.gold,Modifier.size(m.d(20,14f)))
            }
            Box(Modifier.fillMaxWidth().height(.5.dp).background(p.edge.copy(alpha=.55f)))
        }
    }
}
@Composable internal fun AdvArtworkFooter(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,items:List<AdvTab>,
    selected:String?=null,onPick:(String)->Unit={s.navigate(it)},modifier:Modifier=Modifier,includeArtwork:Boolean=true){
    Row(modifier.fillMaxWidth().advPanel(p,m.d(32,15f)).padding(m.d(7,4f)).horizontalScroll(rememberScrollState()),
        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        if(includeArtwork){
            AdvancedArtworkThumb(p,m,s.document,Modifier.width(m.d(89,46f)).height(m.d(64,35f)),"advanced-footer-artwork")
            AdvIcon(p,m,StudioGlyph.Plus,"Import another image","advanced-footer-import",{s.onPageChange(AdvancedDrawingPage.ImportExport)},px=65)
            Box(Modifier.width(.8.dp).height(m.d(54,29f)).background(p.edge))
        }
        items.forEach{item->AdvButton(p,m,item.label,"advanced-footer-${item.id}",{onPick(item.id)},glyph=item.icon,chosen=selected==item.id,px=59,compact=true)}
    }
}
