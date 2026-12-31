package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

@Composable internal fun AdvancedLayersWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier){
    var tab by rememberSaveable{mutableStateOf(AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Layers)?:"layers")}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var selectedFolder by rememberSaveable{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var moveActive by rememberSaveable{mutableStateOf(false)}
    var mergeOperation by rememberSaveable{mutableStateOf("down")}
    var merging by remember{mutableStateOf(false)}
    val scope=rememberCoroutineScope()
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Layers,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier){p,m,s->
        val doc=s.document;val frame=doc.activeFrame;val layer=doc.activeLayer;val folders=frame.layerFolders.orEmpty()
        val folder=folders.find{it.id==selectedFolder};val actualFolderId=folder?.id
        val editable=!AdvancedLayerTree.locked(layer,frame)
        fun merge(){
            if(merging)return
            val snapshot=s.document;val op=mergeOperation;merging=true
            scope.launch{
                try{
                    val result=withContext(Dispatchers.Default){DrawingRaster.prepareLayerMerge(snapshot,op)}
                    require(engine.document==snapshot){"The drawing changed before the merge. Review and try again."}
                    if(s.perform{engine.mergeLayers(result.operation,result.layerIds,result.pngBase64)}){
                        dialog=null;selectedFolder=null;s.report("Merged actual layers. Undo restores the original editable content.")
                    }
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){s.report(e.message?.take(160)?:"Could not merge the selected layers.")}
                catch(_:OutOfMemoryError){s.report("Not enough memory to merge these layers. Your drawing has not changed.")}finally{merging=false}
            }
        }
        fun properties(){
            // Modal shortcut selection is applied to the same selected group/layer.
            dialog="properties"
        }
        val layerActions:@Composable ()->Unit={
                AdvButton(p,m,"Add Layer","advanced-layer-create",{if(s.perform{engine.addAdvancedLayer(folderId=actualFolderId?:layer.folderId)})selectedFolder=null},
                    Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                AdvButton(p,m,"Add Group","advanced-layer-create-group",{name="";moveActive=folder==null;dialog="group"},Modifier.fillMaxWidth(),StudioGlyph.Layers)
                AdvButton(p,m,"Duplicate","advanced-layer-duplicate",{s.perform{engine.duplicateLayer()}},Modifier.fillMaxWidth(),StudioGlyph.Duplicate,enabled=folder==null&&editable)
                listOf("down" to "Merge Down","visible" to "Merge Visible","flatten" to "Flatten").forEach{(op,label)->
                    AdvButton(p,m,label,"advanced-layer-merge-$op",{mergeOperation=op;dialog="merge"},Modifier.fillMaxWidth(),if(op=="down")StudioGlyph.Down else StudioGlyph.Layers,enabled=!merging)
                }
                Box(Modifier.fillMaxWidth().height(.7.dp).background(p.edge))
                AdvButton(p,m,"Clipping Mask","advanced-layer-clipping",{s.perform{engine.setLayerClipping(layer.id,layer.clippingMask!=true)}},
                    Modifier.fillMaxWidth(),StudioGlyph.Layers,chosen=layer.clippingMask==true,enabled=folder==null&&editable)
                AdvButton(p,m,"Alpha Lock","advanced-layer-alpha-lock",{s.perform{engine.setLayerAlphaLock(layer.id,layer.alphaLock!=true)}},
                    Modifier.fillMaxWidth(),StudioGlyph.Lock,chosen=layer.alphaLock==true,enabled=folder==null&&editable)
                AdvButton(p,m,if(folder!=null)"Lock Group"else"Lock Layer","advanced-layer-lock",{
                    s.perform{if(folder!=null)engine.setLayerFolder(folder.id,locked=!folder.locked)else engine.setLayer(layer.id,locked=!layer.locked)}
                },Modifier.fillMaxWidth(),StudioGlyph.Lock,chosen=folder?.locked?:layer.locked)
                AdvButton(p,m,"Rename","advanced-layer-rename",{name=folder?.name?:layer.name;dialog="rename"},Modifier.fillMaxWidth(),StudioGlyph.Edit)
                AdvButton(p,m,"Reorder","advanced-layer-reorder",{dialog="reorder"},Modifier.fillMaxWidth(),StudioGlyph.Transform)
                if(folder==null)AdvButton(p,m,"Move to Group","advanced-layer-move-group",{dialog="move-group"},Modifier.fillMaxWidth(),StudioGlyph.Layers,enabled=editable)
                AdvButton(p,m,"Delete","advanced-layer-delete",{dialog="delete"},Modifier.fillMaxWidth(),StudioGlyph.Trash,
                    enabled=if(folder!=null)!folder.locked else editable&&frame.layers.size>1,danger=true)
        }
        val paper=LocalGrapseePaper.current
        if(paper){
            PaperLayersBody(GrapseePaperPalette(dark),s,actualFolderId,
                onFolderSelect={selectedFolder=it},onLayerSelect={selectedFolder=null},
                onAdd={if(s.perform{engine.addAdvancedLayer(folderId=actualFolderId?:layer.folderId)})selectedFolder=null},
                onLayerActions={dialog="actions"})
        }else {
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,commonDrawingRail,when{engine.toolId.startsWith("erase")->"eraser";engine.toolId.startsWith("blend")->"blend";else->"brush"},
                s::navigate,Modifier.weight(.057f),tag="advanced-layers-rail")
            Column(Modifier.weight(.815f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvancedLiveCanvas(p,m,s,Modifier.weight(.645f).fillMaxHeight())
                    AdvPane(p,m,Modifier.weight(.355f),scroll=false,tag="advanced-layers-inspector"){
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                            StudioGlyphView(StudioGlyph.Layers,p.gold,Modifier.size(m.d(32,18f)));Spacer(Modifier.width(m.gap))
                            AdvText("Layers & Compositing",p,m,24,Modifier.weight(1f),strong=true,maxLines=2)
                            AdvIcon(p,m,StudioGlyph.Close,"Close layers workspace","advanced-layers-close",onClose,px=36)
                        }
                        AdvTabs(p,m,listOf(AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("compositing","Compositing",StudioGlyph.Blend)),
                            tab,"advanced-layers-tab",{tab=it},Modifier.fillMaxWidth())
                        if(folder==null)AdvLayerProperties(p,m,s)else{
                            AdvSlider(p,m,"Group Opacity","advanced-folder-opacity",folder.opacity,0.0..1.0,{s.perform{engine.setLayerFolder(folder.id,opacity=it)}})
                            AdvButton(p,m,folder.blendMode.replaceFirstChar(Char::uppercase),"advanced-folder-blend",{dialog="properties"},Modifier.fillMaxWidth(),StudioGlyph.Chevron)
                        }
                        if(tab=="layers")AdvLayerRows(p,m,s,Modifier.weight(1f).fillMaxWidth(),tag="advanced-layer-actual-list",
                            selectedFolderId=actualFolderId,onFolderSelect={selectedFolder=it},onLayerSelect={selectedFolder=null})
                        else Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvSectionTitle(p,m,folder?.name?:layer.name)
                            AdvToggle(p,m,"Visible","advanced-composite-visible",folder?.visible?:layer.visible){v->s.perform{if(folder!=null)engine.setLayerFolder(folder.id,visible=v)else engine.setLayer(layer.id,visible=v)}}
                            AdvToggle(p,m,"Locked","advanced-composite-lock",folder?.locked?:layer.locked){v->s.perform{if(folder!=null)engine.setLayerFolder(folder.id,locked=v)else engine.setLayer(layer.id,locked=v)}}
                            if(folder==null){
                                AdvButton(p,m,"Edit layer mask","advanced-composite-mask",{s.openSection(AdvancedDrawingPage.Selection,"masking")},Modifier.fillMaxWidth(),StudioGlyph.Select)
                                AdvButton(p,m,"Layer effects","advanced-composite-effect",{s.openSection(AdvancedDrawingPage.Effects,"effects")},Modifier.fillMaxWidth(),StudioGlyph.Effects)
                            }
                            AdvText("Opacity and blend mode apply to the real composited drawing. Nested groups are composited together.",p,m,15,muted=true,maxLines=4)
                        }
                    }
                }
                AdvArtworkFooter(p,m,s,listOf(AdvTab("opacity","Layer Opacity",StudioGlyph.Blend),AdvTab("blend","Blend Mode",StudioGlyph.Layers),
                    AdvTab("mask","Mask",StudioGlyph.Select),AdvTab("effects","Effects",StudioGlyph.Effects),
                    AdvTab("adjust","Adjust",StudioGlyph.Sliders),AdvTab("colour","Colour Balance",StudioGlyph.Colour),AdvTab("filters","Filters",StudioGlyph.Texture)),
                    onPick={id->when(id){"opacity","blend"->properties();"mask"->s.openSection(AdvancedDrawingPage.Selection,"masking")
                        "effects"->s.openSection(AdvancedDrawingPage.Effects,"effects");"adjust","colour"->s.openSection(AdvancedDrawingPage.Effects,"adjust")
                        "filters"->s.openSection(AdvancedDrawingPage.Effects,"filters")}})
            }
            AdvPane(p,m,Modifier.weight(.128f),tag="advanced-layers-actions"){
                layerActions()
            }
        }
        }
        dialog?.let{current->AdvDialog(p,m,when(current){"group"->"Create layer group";"rename"->"Rename";"reorder"->"Reorder layers";
            "merge"->"Merge actual layers";"delete"->"Delete";"move-group"->"Move to group";"actions"->"Layer actions";else->"Compositing properties"},"advanced-layer-dialog-$current",
            {if(!merging)dialog=null}){
            when(current){
                "actions"->{
                    layerActions()
                    AdvButton(p,m,"Compositing properties","advanced-layer-properties", {dialog="properties"},Modifier.fillMaxWidth())
                    AdvButton(p,m,"Edit layer mask","advanced-composite-mask",{dialog=null;s.openSection(AdvancedDrawingPage.Selection,"masking")},Modifier.fillMaxWidth())
                    AdvButton(p,m,"Layer effects","advanced-composite-effect",{dialog=null;s.openSection(AdvancedDrawingPage.Effects,"effects")},Modifier.fillMaxWidth())
                }
                "group","rename"->{
                    AdvField(p,m,name,{name=it.takeCompleteGraphemes(120)},"advanced-layer-name-input",Modifier.fillMaxWidth(),if(current=="group")"Group name"else"Name")
                    if(current=="group"){
                        AdvText(if(folder==null)"Create a root group"else"Create inside ${folder.name}",p,m,17)
                        AdvToggle(p,m,"Move active layer into new group","advanced-layer-group-move-active",moveActive){moveActive=it}
                    }
                    AdvButton(p,m,"Apply","advanced-layer-name-apply",{
                        if(s.perform{if(current=="group")engine.createLayerFolder(name,actualFolderId,moveActive)
                            else if(folder!=null)engine.setLayerFolder(folder.id,name=name)else engine.setLayer(layer.id,name=name)}){
                            if(current=="group")selectedFolder=engine.document.activeFrame.layerFolders?.lastOrNull()?.id
                            dialog=null
                        }
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=name.trim().isNotEmpty())
                }
                "reorder"->{
                    val index=if(folder!=null){
                        val members=AdvancedLayerTree.descendants(folder.id,folders)
                        frame.layers.indexOfFirst{it.folderId in members}.takeIf{it>=0}?:folder.order
                    }else frame.layers.indexOfFirst{it.id==layer.id}
                    val last=if(folder!=null)frame.layers.size else frame.layers.lastIndex
                    fun reorder(to:Int){if(s.perform{if(folder!=null)engine.reorderLayerFolder(folder.id,to)else engine.reorderLayer(layer.id,to)})dialog=null}
                    listOf(Triple("up","Move Up",index+1),Triple("down","Move Down",index-1),Triple("top","Move to Top",last),Triple("bottom","Move to Bottom",0))
                        .forEach{(id,label,to)->AdvButton(p,m,label,"advanced-layer-move-$id",{reorder(to)},Modifier.fillMaxWidth(),
                            if(id=="up"||id=="top")StudioGlyph.Up else StudioGlyph.Down,enabled=to in 0..last&&to!=index)}
                }
                "move-group"->{
                    AdvButton(p,m,"Move to root","advanced-layer-move-root",{if(s.perform{engine.moveLayerToFolder(layer.id,null)})dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Layers)
                    folders.forEach{target->AdvButton(p,m,AdvancedLayerTree.path(target.id,folders),"advanced-layer-move-folder-${target.id}",{
                        if(s.perform{engine.moveLayerToFolder(layer.id,target.id)})dialog=null
                    },Modifier.fillMaxWidth(),StudioGlyph.Layers,chosen=layer.folderId==target.id)}
                }
                "merge"->{
                    val plan=runCatching{AdvancedLayerTree.mergePlan(doc,mergeOperation)}
                    AdvText(plan.getOrNull()?.let{"Merge ${it.layerIds.size} actual layers into a raster layer. Undo retains the originals."}
                        ?:plan.exceptionOrNull()?.message.orEmpty(),p,m,18,maxLines=5)
                    AdvButton(p,m,if(merging)"Merging…"else"Confirm merge","advanced-layer-merge-confirm",::merge,Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=plan.isSuccess&&!merging)
                }
                "delete"->{
                    AdvText(if(folder!=null)"Remove ${folder.name}? Its children move to the parent and their artwork is preserved."else "Delete ${layer.name} and its contents? You can Undo this edit.",p,m,17,maxLines=4)
                    AdvButton(p,m,if(folder!=null)"Remove group"else"Delete layer","advanced-layer-delete-confirm",{
                        if(s.perform{if(folder!=null)engine.removeLayerFolder(folder.id)else engine.removeLayer(layer.id)}){dialog=null;selectedFolder=null}
                    },Modifier.fillMaxWidth(),StudioGlyph.Trash,danger=true)
                }
                else->if(folder==null)AdvLayerProperties(p,m,s)else{
                    AdvSlider(p,m,"Group Opacity","advanced-folder-modal-opacity",folder.opacity,0.0..1.0,{s.perform{engine.setLayerFolder(folder.id,opacity=it)}})
                    listOf("normal","multiply","screen","overlay","darken","lighten").forEach{id->AdvButton(p,m,id.replaceFirstChar(Char::uppercase),"advanced-folder-blend-$id",{
                        s.perform{engine.setLayerFolder(folder.id,blendMode=id)}
                    },Modifier.fillMaxWidth(),StudioGlyph.Blend,chosen=folder.blendMode==id)}
                }
            }
        }}
    }
}

/** A Paper inspector observes the exact engine selection for the current
 * mutation revision. The raster reference is retained, never copied or
 * replaced, and observing it does not alter the editable drawing/history. */
internal data class PaperSelectionInspectorState(val raster:DrawingRasterSelection?,val objectsSelected:Boolean){
    val selected:Boolean get()=raster!=null||objectsSelected
}
internal fun paperSelectionInspectorState(engine:DrawingEngine)=
    PaperSelectionInspectorState(engine.rasterSelection,engine.selection.isNotEmpty())
/** Reference-only identity for the async display count, including an empty
 * selection. Equal geometry/bytes are not a replacement's work receipt. */
internal class PaperSelectionRasterOwner(private val raster:DrawingRasterSelection?){
    override fun equals(other:Any?)=other is PaperSelectionRasterOwner&&raster===other.raster
    override fun hashCode()=System.identityHashCode(raster)
}

@Composable internal fun AdvancedSelectionWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf(AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Selection)?:"selection")}
    var amount by rememberSaveable{mutableDoubleStateOf(0.0)}
    var edge by rememberSaveable{mutableDoubleStateOf(engine.advancedSelectionSettings.feather)}
    var busy by remember{mutableStateOf(false)}
    val scope=rememberCoroutineScope()
    val paper=paperNative&&LocalGrapseePaper.current
    // DrawingEngine's transient selection is not Compose snapshot state.
    // Observe it here, outside the nested canvas/inspector composition, on
    // the shared mutation revision AND the canvas's actual completion event.
    // A native async freehand completion must invalidate the inspector even
    // if the nested subcomposition retained its earlier empty snapshot.
    var paperCanvasRevision by remember(engine){mutableIntStateOf(0)}
    val paperSelection=if(paper)remember(engine,revision,paperCanvasRevision){paperSelectionInspectorState(engine)}else null
    LaunchedEffect(engine){if(engine.setAdvancedSelection(mode=engine.advancedSelectionSettings.mode))onMutation()}
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Selection,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        saveLabel=if(paperNative)"Save"else"Done",onFinish=if(paperNative)null else onClose,
        paperNative=paperNative,onFullControls=onFullControls){p,m,s->
        val raster=if(paperSelection!=null)paperSelection.raster else engine.rasterSelection
        val layer=s.document.activeLayer
        val selected=paperSelection?.selected?: (engine.selection.isNotEmpty()||raster!=null)
        val settings=engine.advancedSelectionSettings
        val pixels=if(paper){
            // A changed real raster must not show the previous count while
            // the worker computes its replacement. The old effect only owns
            // its old count cell; the actual pixels remain on the same engine.
            val owner=PaperSelectionRasterOwner(raster)
            val count=remember(owner){mutableStateOf<Int?>(null)}
            LaunchedEffect(owner){count.value=if(raster==null)null else withContext(Dispatchers.Default){raster.pixels.count{(it ushr 24)!=0}}}
            count.value
        }else{
            val count by produceState<Int?>(null,raster){value=if(raster==null)null else withContext(Dispatchers.Default){raster.pixels.count{(it ushr 24)!=0}}}
            count
        }
        fun refine(invert:Boolean=false){
            val current=engine.rasterSelection?:run{s.report("Select actual pixels first.");return};if(busy)return
            val snapshot=s.document;busy=true
            scope.launch{
                try{
                    val result=withContext(Dispatchers.Default){if(invert)AdvancedSelection.invert(current)else
                        AdvancedSelection.expand(current,amount.roundToInt())?.let{AdvancedSelection.feather(it,edge.roundToInt())}}
                    require(engine.document==snapshot&&engine.rasterSelection===current){"The selection changed. Try again."}
                    s.perform{if(result==null){engine.clearSelection();true}else engine.setRasterSelection(result)}
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){s.report(e.message?.take(170)?:"Could not refine selection.")}
                catch(_:OutOfMemoryError){s.report("Not enough memory for this selection.")}finally{busy=false}
            }
        }
        fun mask(mode:String){
            val region=engine.rasterSelection
            if(region==null){if(mode=="add")s.perform{engine.maskSelection()}else s.report("Select pixels before editing this mask.");return}
            if(busy)return;val snapshot=s.document;val old=snapshot.activeLayer;busy=true
            scope.launch{
                try{
                    val op=if(mode=="add"&&old.rasterMaskBase64==null&&old.mask.isEmpty())"replace"else mode
                    val result=withContext(Dispatchers.Default){DrawingRaster.advancedSelectionMaskPng(region,op,old.rasterMaskBase64,old.mask)}
                    require(engine.document==snapshot&&engine.rasterSelection===region){"The drawing or selection changed."}
                    s.perform{engine.setLayerMaskFromAdvancedSelection(result,replacePolygon=old.mask.isNotEmpty())}
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){s.report(e.message?.take(170)?:"Could not edit mask.")}
                catch(_:OutOfMemoryError){s.report("Not enough memory to update the mask. Your drawing is unchanged.")}finally{busy=false}
            }
        }
        fun transform(){
            val region=engine.rasterSelection
            if(region==null){s.onPageChange(AdvancedDrawingPage.Transform);return}
            if(busy)return;val snapshot=s.document;busy=true
            scope.launch{
                try{
                    val result=withContext(Dispatchers.Default){DrawingRaster.prepareRasterLift(snapshot,region)}
                    require(engine.document==snapshot&&engine.rasterSelection===region){"The drawing or selection changed."}
                    if(s.perform{engine.liftRasterSelection(result.cutBase64,result.imageBase64,result.topLeft,result.bottomRight)})s.onPageChange(AdvancedDrawingPage.Transform)
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){s.report(e.message?.take(170)?:"Could not lift selected pixels.")}
                catch(_:OutOfMemoryError){s.report("Not enough memory to lift the selected area.")}finally{busy=false}
            }
        }
        val modes=listOf(AdvTab("rectangle","Rectangle",StudioGlyph.Select),AdvTab("ellipse","Ellipse",StudioGlyph.Shapes),
            AdvTab("freehand","Freehand",StudioGlyph.Vector),AdvTab("polygon","Polygon",StudioGlyph.Vector),
            AdvTab("magic","Magic Wand",StudioGlyph.Effects),AdvTab("colour-range","Color Range",StudioGlyph.Dropper),
            AdvTab("subject","Subject",StudioGlyph.Select),AdvTab("quick","Quick Select",StudioGlyph.Brush))
        val rail=listOf(AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
            AdvTab("blend","Blend",StudioGlyph.Blend),AdvTab("shapes","Shapes",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),
            AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("selection","Select",StudioGlyph.Select),
            AdvTab("masking","Mask",StudioGlyph.Select),AdvTab("colour-studio","Colour",StudioGlyph.Colour))
        fun pick(id:String){
            when(id){"transform"->transform();"clear"->s.perform{engine.clearSelection()}
                "add","subtract","intersect","replace"->s.perform{engine.setAdvancedSelection(combine=id)}
                "invert"->refine(true);else->s.perform{engine.setAdvancedSelection(mode=id)}}
        }
        if(paper){
            PaperSelectionWorkspaceBody(GrapseePaperPalette(dark),m.width>=760.dp&&m.height>=260.dp&&!m.largeText,s,
                tab,{tab=it},settings,edge,selected,raster!=null,busy,layer,pixels,::pick,{edge=it;s.perform{engine.setAdvancedSelection(feather=it)}},
                ::mask,onFullControls,{refine()},{s.perform{engine.clearSelection()}},::transform,
                onActualCanvasChanged={paperCanvasRevision++})
            return@AdvancedCanvasFrame
        }
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,tab,{id->if(id=="selection"||id=="masking")tab=id else s.navigate(id)},Modifier.weight(.063f),tag="advanced-selection-rail")
            Column(Modifier.weight(.574f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                AdvancedLiveCanvas(p,m,s,Modifier.weight(1f).fillMaxWidth())
                AdvArtworkFooter(p,m,s,modes.take(5)+listOf(AdvTab("add","Add",StudioGlyph.Plus),AdvTab("subtract","Subtract",StudioGlyph.Minus),
                    AdvTab("intersect","Intersect",StudioGlyph.Duplicate),AdvTab("invert","Invert",StudioGlyph.Flip),
                    AdvTab("transform","Transform",StudioGlyph.Transform),AdvTab("clear","Clear",StudioGlyph.Trash)),
                    settings.mode,::pick,includeArtwork=false)
            }
            AdvPane(p,m,Modifier.weight(.35f),tag="advanced-selection-inspector"){
                AdvTabs(p,m,listOf(AdvTab("selection","Selection",StudioGlyph.Select),AdvTab("masking","Masking",StudioGlyph.Layers)),
                    tab,"advanced-selection-tab",{tab=it},Modifier.fillMaxWidth())
                AdvSectionTitle(p,m,"Selection Tools")
                modes.chunked(4).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.d(7,3f))){
                    row.forEach{mode->AdvButton(p,m,mode.label,"advanced-selection-${mode.id}",{pick(mode.id)},Modifier.weight(1f),mode.icon,
                        settings.mode==mode.id,enabled=!busy,px=72,compact=true)}
                }}
                if(settings.mode=="subject")AdvText("Tap a foreground interior. Local alpha/edge selection, not AI; refine the mask if needed.",p,m,14,muted=true,maxLines=3)
                if(settings.mode in setOf("magic","colour-range","subject","quick"))AdvSlider(p,m,"Tolerance","advanced-selection-tolerance",settings.tolerance.toDouble(),0.0..64.0,
                    {s.perform{engine.setAdvancedSelection(tolerance=it.roundToInt())}},format={it.roundToInt().toString()})
                AdvSectionTitle(p,m,"Selection Options")
                AdvTabs(p,m,listOf(AdvTab("replace","Replace",StudioGlyph.Select),AdvTab("add","Add",StudioGlyph.Plus),AdvTab("subtract","Subtract",StudioGlyph.Minus),
                    AdvTab("intersect","Intersect",StudioGlyph.Duplicate)),settings.combine,"advanced-selection-combine",::pick,Modifier.fillMaxWidth(),scrollable=true)
                AdvButton(p,m,"Invert selection","advanced-selection-invert",{refine(true)},Modifier.fillMaxWidth(),StudioGlyph.Flip,enabled=raster!=null&&!busy)
                AdvSlider(p,m,"Feather","advanced-selection-feather",edge,0.0..64.0,{edge=it;s.perform{engine.setAdvancedSelection(feather=it)}},format={"${it.roundToInt()} px"})
                AdvSlider(p,m,"Expand / Contract","advanced-selection-expand",amount,-64.0..64.0,{amount=it},format={"${if(it>0)"+"else""}${it.roundToInt()} px"})
                AdvButton(p,m,"Refine selected pixels","advanced-selection-refine",{refine()},Modifier.fillMaxWidth(),StudioGlyph.Sliders,enabled=raster!=null&&!busy)
                pixels?.let{AdvText("$it selected pixels",p,m,15,muted=true)}
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvButton(p,m,"Transform Selection","advanced-selection-transform",::transform,Modifier.weight(1f),StudioGlyph.Transform,enabled=selected&&!busy)
                    AdvButton(p,m,"Clear Selection","advanced-selection-clear",{s.perform{engine.clearSelection()}},Modifier.weight(1f),StudioGlyph.Trash,enabled=selected&&!busy,danger=true)
                }
                AdvSectionTitle(p,m,"Masking")
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvButton(p,m,"Add Mask","advanced-selection-add-mask",{mask("add")},Modifier.weight(1f),StudioGlyph.Layers,true,enabled=selected&&!busy&&!layer.locked)
                    AdvButton(p,m,"Subtract Mask","advanced-selection-subtract-mask",{mask("subtract")},Modifier.weight(1f),StudioGlyph.Minus,enabled=raster!=null&&!busy&&!layer.locked)
                    AdvButton(p,m,"Refine Mask","advanced-selection-refine-mask",{mask("intersect")},Modifier.weight(1f),StudioGlyph.Sliders,
                        enabled=raster!=null&&!busy&&!layer.locked&&(layer.rasterMaskBase64!=null||layer.mask.isNotEmpty()))
                }
                if(layer.rasterMaskBase64!=null||layer.mask.isNotEmpty())AdvButton(p,m,"Clear Layer Mask","advanced-selection-clear-mask",{s.perform{engine.clearLayerMask()}},
                    Modifier.fillMaxWidth(),StudioGlyph.Trash,enabled=!busy&&!layer.locked)
                if(busy)AdvText("Updating selected pixels…",p,m,16,muted=true)
            }
        }
    }
}
