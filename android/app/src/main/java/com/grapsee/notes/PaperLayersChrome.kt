package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

@Composable internal fun PaperLayersFrame(dark:Boolean,s:AdvancedCanvasSession,modifier:Modifier,
    focus:()->Unit,onZoom:()->Unit,onMore:()->Unit,
    content:@Composable (AdvancedStudioPalette,AdvancedStudioMeasure)->Unit){
    val p=GrapseePaperPalette(dark)
    val legacyDialogPalette=AdvancedStudioPalette(dark,p.background,p.fill,p.surface,p.divider,p.action,p.text,p.secondary,
        p.action,p.primaryFill,p.primaryFill,p.divider,p.destructive,true)
    BoxWithConstraints(modifier.fillMaxSize().background(p.background).testTag("advanced-drawing-layers")){
        val m=AdvancedStudioMeasure((maxWidth.value/1536).coerceIn(.32f,1.25f),maxWidth,maxHeight)
        Column(Modifier.fillMaxSize()){
            Row(Modifier.fillMaxWidth().heightIn(min=54.dp).padding(horizontal=5.dp),verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("ChevronLeft","Back to Drawing Studio",p,Modifier.testTag("advanced-drawing-back"),action=s.onClose)
                PaperHomeArt("feather",dark,Modifier.size(24.dp))
                Spacer(Modifier.width(10.dp))
                PaperText("Layers & compositing",p,17.2f,true,Modifier.weight(1f),maxLines=2)
                Row(Modifier.widthIn(max=maxWidth*.59f).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically){
                    PaperIconButton("Undo2","Undo drawing edit",p,Modifier.testTag("advanced-drawing-undo"),enabled=s.engine.canUndo){s.perform{s.engine.undo()}}
                    PaperIconButton("Redo2","Redo drawing edit",p,Modifier.testTag("advanced-drawing-redo"),enabled=s.engine.canRedo){s.perform{s.engine.redo()}}
                    Box(Modifier.width(1.dp).height(24.dp).background(p.divider))
                    Spacer(Modifier.width(8.dp))
                    Row(Modifier.heightIn(min=40.dp).clip(RoundedCornerShape(11.dp)).background(p.fill)
                        .testTag("advanced-drawing-zoom").clickable(role=Role.Button,onClick=onZoom).padding(horizontal=10.dp),
                        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                        GrapseePaperIcon("ZoomIn",null,Modifier.size(16.dp),tint=p.secondary)
                        PaperText("${(s.zoom*100).roundToInt()}%",p,12f,true)
                        GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
                    }
                    PaperIconButton("Maximize","Focus actual canvas",p,Modifier.testTag("advanced-drawing-fit"),action=focus)
                    PaperIconButton("Layers","Layers",p,Modifier.testTag("advanced-drawing-layers-button")){s.onPageChange(AdvancedDrawingPage.Layers)}
                    PaperIconButton("Share","Import and export",p){s.onPageChange(AdvancedDrawingPage.ImportExport)}
                    PaperIconButton("Ellipsis","Open drawing workspaces",p,Modifier.testTag("advanced-drawing-more"),action=onMore)
                    Box(Modifier.heightIn(min=48.dp).widthIn(min=72.dp).testTag("advanced-drawing-save").clickable(role=Role.Button,onClick=s.onSave),contentAlignment=Alignment.Center){
                        Box(Modifier.clip(RoundedCornerShape(12.dp)).background(p.primaryFill).padding(horizontal=20.dp,vertical=9.dp)){
                            PaperText("Save",p,14f,true,color=p.onPrimary)
                        }
                    }
                }
            }
            HorizontalDivider(thickness=.7.dp,color=p.divider)
            Box(Modifier.weight(1f).fillMaxWidth()){content(legacyDialogPalette,m)}
        }
    }
}

@Composable internal fun PaperLayersBody(p:GrapseePaperPalette,s:AdvancedCanvasSession,selectedFolderId:String?,
    onFolderSelect:(String)->Unit,onLayerSelect:()->Unit,onAdd:()->Unit,onLayerActions:()->Unit){
    val doc=s.document;val frame=doc.activeFrame;val folders=frame.layerFolders.orEmpty()
    val folder=folders.firstOrNull{it.id==selectedFolderId};val active=doc.activeLayer
    val layerLocked=AdvancedLayerTree.locked(active,frame)
    var blendOpen by rememberSaveable{mutableStateOf(false)}
    val showInspector=LocalAdvancedWorkspaceLayout.current?.showRightPanel!=false
    BoxWithConstraints(Modifier.fillMaxSize()){
    // Reference layer rows are 40 logical units. On compact viewports and
    // accessibility text scaling increase the targets to 48, with a scrollable
    // inspector; reference-size rows also expose the same actions to TalkBack.
    val hit=if(maxWidth<760.dp||LocalDensity.current.fontScale>1.15f)48.dp else 40.dp
    Row(Modifier.fillMaxSize()){
        if(LocalAdvancedWorkspaceLayout.current?.showLeftPanel!=false){
            Column(Modifier.width(57.dp).fillMaxHeight().verticalScroll(rememberScrollState()).testTag("advanced-layers-rail"),
                horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.SpaceEvenly){
                listOf("pan" to "MousePointer2","brush" to "Brush","eraser" to "Eraser","selection" to "Lasso",
                    "vector-paths" to "PenTool","typography" to "Type","layers" to "LayoutGrid").forEach{(id,icon)->
                    val picked=id=="layers"
                    Box(Modifier.size(48.dp).clip(RoundedCornerShape(11.dp))
                        .background(if(picked)p.tint else p.background)
                        .testTag("advanced-layers-rail-"+id).clickable(role=Role.Button){if(picked)onLayerActions()else s.navigate(id)},
                        contentAlignment=Alignment.Center){
                        GrapseePaperIcon(icon,id.replaceFirstChar{it.uppercase()},Modifier.size(20.dp),tint=if(picked)p.action else p.text)
                    }
                }
            }
            Box(Modifier.width(.7.dp).fillMaxHeight().background(p.divider))
        }
        Box(Modifier.weight(1f).fillMaxHeight().background(p.fill).padding(horizontal=25.dp,vertical=18.dp),
            contentAlignment=Alignment.Center){
            // Native coordinate mapping, zoom, pan, renderer, and stroke events
            // remain the original canvas. No sample drawing is loaded here.
            DrawingCanvas(s.engine,Modifier.fillMaxSize().clip(RoundedCornerShape(5.dp)).testTag("advanced-live-canvas"),s.zoom,
                onChanged={s.onMutation();s.engine.lastError?.let(s.report)},onZoomChanged=s.setZoom,modelRevision=s.revision,
                navigationOnly=s.panMode,showAdvancedGuides=LocalAdvancedWorkspaceLayout.current?.showGuides!=false)
        }
        if(showInspector){
            Box(Modifier.width(.7.dp).fillMaxHeight().background(p.divider))
            Column(Modifier.fillMaxHeight().fillMaxWidth(.31f).widthIn(min=216.dp).padding(horizontal=12.dp,vertical=6.dp)
                .testTag("advanced-layers-inspector")){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(horizontal=6.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("Layers",p,17f,true,Modifier.weight(1f))
                    PaperIconButton("Plus","Add Layer",p,Modifier.testTag("advanced-layer-create"),tint=p.action,action=onAdd)
                }
                Row(Modifier.fillMaxWidth().heightIn(min=42.dp).padding(horizontal=6.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("Blend mode",p,12.8f,modifier=Modifier.weight(1f))
                    Box{
                        Row(Modifier.heightIn(min=42.dp).testTag("advanced-layer-blend").clickable(enabled=!(folder?.locked?:layerLocked)){blendOpen=true},
                            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                            PaperText((folder?.blendMode?:active.blendMode).replaceFirstChar{it.uppercase()},p,12.6f,true,color=p.secondary)
                            GrapseePaperIcon("ChevronDown",null,Modifier.size(14.dp),tint=p.secondary)
                        }
                        DropdownMenu(blendOpen,{blendOpen=false}){
                            listOf("normal","multiply","screen","overlay","darken","lighten").forEach{id->
                                DropdownMenuItem(text={Text(id.replaceFirstChar{it.uppercase()})},onClick={
                                    s.perform{if(folder!=null)s.engine.setLayerFolder(folder.id,blendMode=id)else s.engine.setLayer(active.id,blendMode=id)};blendOpen=false
                                },modifier=Modifier.testTag("advanced-layer-blend-"+id))
                            }
                        }
                    }
                }
                val opacity=folder?.opacity?:active.opacity
                Row(Modifier.fillMaxWidth().padding(horizontal=6.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("Opacity",p,13f,modifier=Modifier.weight(1f))
                    PaperText("${(opacity*100).roundToInt()}%",p,12.5f,true,color=p.action)
                }
                Slider(value=opacity.toFloat(),onValueChange={value->s.perform{if(folder!=null)s.engine.setLayerFolder(folder.id,opacity=value.toDouble())else s.engine.setLayer(active.id,opacity=value.toDouble())}},
                    enabled=!(folder?.locked?:layerLocked),modifier=Modifier.fillMaxWidth().testTag("advanced-layer-opacity"),
                    colors=SliderDefaults.colors(thumbColor=p.action,activeTrackColor=p.action,inactiveTrackColor=p.divider))
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).testTag("advanced-layer-actual-list")){
                    val rows=buildList<Pair<AdvancedLayerNode,Int>>{
                        fun walk(nodes:List<AdvancedLayerNode>,depth:Int){nodes.reversed().forEach{node->
                            add(node to depth)
                            if(node.folderId!=null&&folders.none{it.id==node.folderId&&it.collapsed==true})walk(node.children,depth+1)
                        }};walk(AdvancedLayerTree.nodes(frame),0)
                    }
                    rows.forEach{(node,depth)->
                        val group=folders.firstOrNull{it.id==node.folderId}
                        val layer=frame.layers.firstOrNull{it.id==node.layerId}
                        val id=group?.id?:layer?.id
                        if(id!=null)key(id){
                            val chosen=if(group!=null)group.id==selectedFolderId else selectedFolderId==null&&layer?.id==active.id
                            val visible=group?.visible?:layer?.visible?:false
                            val locked=group?.locked?:layer?.let{AdvancedLayerTree.locked(it,frame)}?:false
                            fun selectLayerRow(){
                                if(group!=null)onFolderSelect(id)else if(s.perform{s.engine.selectLayer(id)})onLayerSelect()
                            }
                            fun toggleVisibility():Boolean=s.perform{if(group!=null)s.engine.setLayerFolder(id,visible=!visible)else s.engine.setLayer(id,visible=!visible)}
                            Row(Modifier.fillMaxWidth().heightIn(min=hit).clip(RoundedCornerShape(9.dp))
                                .background(if(chosen)p.tint else p.background)
                                .testTag(if(group!=null)"advanced-folder-"+id else"advanced-layer-"+id)
                                .semantics{selected=chosen;customActions=listOf(
                                    CustomAccessibilityAction("Toggle visibility"){toggleVisibility()},
                                    CustomAccessibilityAction("Layer options"){selectLayerRow();onLayerActions();true}
                                )}.padding(start=(depth*9).coerceAtMost(25).dp),verticalAlignment=Alignment.CenterVertically){
                                PaperIconButton(if(visible)"Eye"else"EyeOff","Toggle visibility",p,
                                    Modifier.testTag("advanced-layer-visibility-"+id),size=15.dp,tint=if(chosen)p.action else p.secondary,hit=hit){toggleVisibility()}
                                Row(Modifier.weight(1f).heightIn(min=hit).clickable{selectLayerRow()},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                                    if(group!=null){
                                        PaperIconButton(if(group.collapsed==true)"ChevronRight"else"ChevronDown","Toggle group",p,
                                            Modifier.testTag("advanced-folder-expand-"+id),size=15.dp,hit=hit){
                                            s.perform{s.engine.setLayerFolderExpanded(id,group.collapsed==true)}
                                        }
                                    }else PaperLayerThumbnail(doc,id,Modifier.size(33.dp,26.dp).testTag("advanced-layer-thumbnail-"+id))
                                    PaperText(group?.name?:layer?.name.orEmpty(),p,12.5f,true,Modifier.weight(1f),color=if(chosen)p.action else p.text,maxLines=2)
                                }
                                PaperIconButton(if(locked)"Lock"else"GripVertical","Layer options",p,Modifier.testTag("paper-layer-actions-"+id),size=15.dp,tint=p.secondary,hit=hit){
                                    selectLayerRow()
                                    onLayerActions()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    }
}
@Composable private fun PaperLayerThumbnail(doc:DrawingDocument,id:String,modifier:Modifier){
    val bitmap by produceState<Bitmap?>(null,doc,id){
        value=withContext(Dispatchers.Default){
            try{DrawingRaster.layerThumbnailData(doc,id,96).let{BitmapFactory.decodeByteArray(it,0,it.size)}}
            catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        }
    }
    Box(modifier.clip(RoundedCornerShape(4.dp)),contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),null,Modifier.fillMaxSize(),contentScale=ContentScale.Crop)}
    }
}
