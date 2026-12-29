package com.grapsee.notes

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private tailrec fun Context.paperLayersActivity():Activity?=when(this){
    is Activity->this
    is ContextWrapper->if(baseContext===this)null else baseContext.paperLayersActivity()
    else->null
}

/** Only the actual landscape Paper Layers route uses its reference's
 * full-screen top edge. Leave Android's real gesture/navigation bar intact
 * and restore the previous status-bar state on every actual route exit. */
@Composable private fun PaperLayersSystemBars(){
    val context=LocalContext.current
    val window=remember(context){context.paperLayersActivity()?.window}
    var restoreVisibility by rememberSaveable{mutableStateOf<Boolean?>(null)}
    var restoreBehavior by rememberSaveable{mutableIntStateOf(-1)}
    DisposableEffect(window){
        if(window==null)onDispose{} else{
            val controller=WindowCompat.getInsetsController(window,window.decorView)
            val status=WindowInsetsCompat.Type.statusBars()
            val wasVisible=restoreVisibility?:ViewCompat.getRootWindowInsets(window.decorView)?.isVisible(status)?:true
            val behavior=restoreBehavior.takeIf{it>=0}?:controller.systemBarsBehavior
            restoreVisibility=wasVisible
            restoreBehavior=behavior
            controller.systemBarsBehavior=WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(status)
            onDispose{
                controller.systemBarsBehavior=behavior
                if(wasVisible)controller.show(status)else controller.hide(status)
            }
        }
    }
}

@Composable internal fun PaperLayersFrame(dark:Boolean,s:AdvancedCanvasSession,modifier:Modifier,
    focus:()->Unit,onZoom:()->Unit,onMore:()->Unit,
    content:@Composable (AdvancedStudioPalette,AdvancedStudioMeasure)->Unit){
    // The compact fallback also composes this frame inside a virtual
    // landscape-sized panel. Never hide bars unless the OS actually rotated.
    val realLandscape=LocalConfiguration.current.orientation==Configuration.ORIENTATION_LANDSCAPE
    if(realLandscape)PaperLayersSystemBars()
    val p=GrapseePaperPalette(dark)
    val legacyDialogPalette=AdvancedStudioPalette(dark,p.background,p.fill,p.surface,p.divider,p.action,p.text,p.secondary,
        p.action,p.primaryFill,p.primaryFill,p.divider,p.destructive,true)
    BoxWithConstraints(modifier.fillMaxSize().background(p.background).testTag("advanced-drawing-layers")){
        val m=AdvancedStudioMeasure((maxWidth.value/1536).coerceIn(.32f,1.25f),maxWidth,maxHeight)
        val reference=realLandscape&&maxWidth>=760.dp&&LocalDensity.current.fontScale<=1.15f
        Column(Modifier.fillMaxSize()){
            Row(Modifier.fillMaxWidth().heightIn(min=54.dp).padding(start=4.dp,end=if(reference)20.dp else 5.dp),verticalAlignment=Alignment.CenterVertically){
                PaperIconButton("ChevronLeft","Back to Drawing Studio",p,Modifier.testTag("advanced-drawing-back"),action=s.onClose)
                PaperHomeArt("feather",dark,Modifier.offset(x=(-3).dp).size(30.25.dp,28.79.dp))
                Spacer(Modifier.width(7.dp))
                PaperText("Layers & compositing",p,17.5f,true,Modifier.weight(1f),maxLines=2)
                Row(Modifier.widthIn(max=m.width*.59f).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically){
                    PaperIconButton("Undo2","Undo drawing edit",p,Modifier.testTag("advanced-drawing-undo"),size=19.dp,
                        glyphOffsetX=if(reference)4.dp else 0.dp,enabled=s.engine.canUndo){s.perform{s.engine.undo()}}
                    PaperIconButton("Redo2","Redo drawing edit",p,Modifier.testTag("advanced-drawing-redo"),size=19.dp,
                        glyphOffsetX=if(reference)(-1).dp else 0.dp,enabled=s.engine.canRedo){s.perform{s.engine.redo()}}
                    Box(Modifier.width(1.dp).height(24.dp).background(p.divider))
                    Spacer(Modifier.width(if(reference)18.dp else 8.dp))
                    Box(Modifier.heightIn(min=48.dp).widthIn(min=84.dp).testTag("advanced-drawing-zoom")
                        .clickable(role=Role.Button,onClick=onZoom),contentAlignment=Alignment.Center){
                        Row(Modifier.heightIn(min=32.dp).widthIn(min=84.dp).clip(RoundedCornerShape(11.dp))
                            .background(p.fill).padding(horizontal=8.dp),verticalAlignment=Alignment.CenterVertically,
                            horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.CenterHorizontally)){
                            GrapseePaperIcon("ZoomIn",null,Modifier.size(15.dp),tint=p.secondary)
                            PaperText("${(s.zoom*100).roundToInt()}%",p,12f,true)
                            GrapseePaperIcon("ChevronDown",null,Modifier.size(11.dp),tint=p.secondary)
                        }
                    }
                    if(reference)Spacer(Modifier.width(3.dp))
                    PaperIconButton("Maximize","Focus actual canvas",p,Modifier.testTag("advanced-drawing-fit"),size=17.dp,
                        glyphOffsetX=if(reference)(-3).dp else 0.dp,action=focus)
                    PaperIconButton("Layers","Layers",p,Modifier.testTag("advanced-drawing-layers-button"),size=19.dp){s.onPageChange(AdvancedDrawingPage.Layers)}
                    PaperIconButton("Share","Import and export",p,size=18.dp,glyphOffsetX=if(reference)(-1).dp else 0.dp){s.onPageChange(AdvancedDrawingPage.ImportExport)}
                    PaperIconButton("Ellipsis","Open drawing workspaces",p,Modifier.testTag("advanced-drawing-more"),size=20.dp,
                        glyphOffsetX=if(reference)(-7).dp else 0.dp,action=onMore)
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

/** Keep the selected workspace control visible at a full 48dp touch
 * target; the six other tools retain their own independent 48dp targets
 * in a scroll lane when a short display cannot contain all seven. */
@Composable private fun PaperLayersRail(p:GrapseePaperPalette,s:AdvancedCanvasSession,reference:Boolean,onLayerActions:()->Unit){
    val scroll=rememberScrollState()
    val tools=listOf("pan" to "MousePointer2","brush" to "Brush","eraser" to "Eraser","selection" to "Lasso",
        "vector-paths" to "PenTool","typography" to "Type")
    Column(Modifier.width(57.dp).fillMaxHeight().testTag("advanced-layers-rail"),horizontalAlignment=Alignment.CenterHorizontally){
        Box(Modifier.weight(1f).fillMaxWidth()){
            Column(Modifier.fillMaxSize().verticalScroll(scroll).testTag("advanced-layers-rail-scroll"),
                horizontalAlignment=Alignment.CenterHorizontally){
                tools.forEachIndexed{i,(id,icon)->
                    Box(Modifier.size(48.dp).testTag("advanced-layers-rail-"+id).clickable(role=Role.Button){s.navigate(id)},
                        contentAlignment=Alignment.Center){
                        // The glyphs can be optically centred within their
                        // own full hit areas; never compress the hit regions.
                        val optical=if(reference)(3-4*i).coerceAtLeast(-14).dp else 0.dp
                        GrapseePaperIcon(icon,id.replaceFirstChar{it.uppercase()},Modifier.offset(y=optical).size(19.dp),tint=p.text)
                    }
                }
            }
            if(scroll.maxValue in 1 until Int.MAX_VALUE)Canvas(Modifier.align(Alignment.CenterEnd).fillMaxHeight().width(2.dp)){
                val thumb=(size.height*size.height/(size.height+scroll.maxValue)).coerceAtLeast(12.dp.toPx()).coerceAtMost(size.height)
                val top=(size.height-thumb)*(scroll.value.toFloat()/scroll.maxValue)
                drawLine(p.secondary.copy(alpha=.32f),Offset(size.width/2,top),Offset(size.width/2,top+thumb),1.dp.toPx(),StrokeCap.Round)
            }
        }
        Box(Modifier.size(48.dp).testTag("advanced-layers-rail-layers").semantics{selected=true}
            .clickable(role=Role.Button,onClick=onLayerActions),contentAlignment=Alignment.Center){
            Box(Modifier.offset(y=if(reference)(-2).dp else 0.dp).size(36.dp,35.dp)
                .clip(RoundedCornerShape(11.dp)).background(p.tint),contentAlignment=Alignment.Center){
                GrapseePaperIcon("LayoutGrid","Layers",Modifier.size(19.dp),tint=p.action)
            }
        }
    }
}

private class PaperOpacityInteraction{
    var active=false
    var disposed=false
    var edit:LayerOpacityEdit?=null
}
private class PaperBlendInteraction{
    var disposed=false
    var edit by mutableStateOf<LayerBlendEdit?>(null)
}

/** Material's real continuous Slider supplies platform keyboard, pointer,
 * progress and accessibility actions. Only its visual track/thumb differ.
 * The same native release callback commits one captured drawing gesture. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun PaperLayerOpacity(p:GrapseePaperPalette,opacity:Float,enabled:Boolean,reference:Boolean,onFinished:()->Unit,onValue:(Float)->Unit){
    val current=opacity.coerceIn(0f,1f)
    val rtl=LocalLayoutDirection.current==LayoutDirection.Rtl
    val percent="${(current*100).roundToInt()}%"
    Box(Modifier.fillMaxWidth().heightIn(min=if(reference)52.dp else 72.dp)){
        Slider(value=current,onValueChange=onValue,onValueChangeFinished=onFinished,enabled=enabled,valueRange=0f..1f,steps=0,
            modifier=Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(start=4.dp,end=6.dp).height(48.dp)
                .testTag("advanced-layer-opacity").semantics{contentDescription="Opacity";stateDescription=percent},
            // Material3 measures its real Slider interaction/semantics
            // node from max(thumb.height, track.height), independently of
            // the outer minimumInteractiveComponentSize padding. Give both
            // actual slots a full 48dp height; paint only the thin artwork
            // inside those slots. No extra fake hit target or semantics.
            thumb={
                Canvas(Modifier.size(12.2.dp,48.dp)){
                    val outline=1.7.dp.toPx()
                    val radius=(size.minDimension-outline)/2f
                    val center=Offset(size.width/2f,size.height/2f+if(reference)7.dp.toPx() else 0f)
                    drawCircle(p.surface,radius,center)
                    drawCircle(if(enabled)p.action else p.muted,radius,center,style=Stroke(outline))
                }
            },
            track={state->
                Canvas(Modifier.fillMaxWidth().height(48.dp)){
                    val y=size.height/2f+if(reference)7.dp.toPx() else 0f
                    val thickness=3.6.dp.toPx()
                    drawLine(p.divider,Offset(0f,y),Offset(size.width,y),thickness,StrokeCap.Round)
                    val portion=state.value.coerceIn(0f,1f)
                    val start=if(rtl)size.width else 0f
                    val end=if(rtl)size.width*(1f-portion) else size.width*portion
                    drawLine(if(enabled)p.action else p.muted,Offset(start,y),Offset(end,y),thickness,StrokeCap.Round)
                }
            })
        Row(Modifier.align(Alignment.TopCenter).fillMaxWidth().heightIn(min=30.dp).padding(start=9.dp,end=11.dp),
            verticalAlignment=Alignment.CenterVertically){
            PaperText("Opacity",p,13f,modifier=Modifier.weight(1f))
            PaperText(percent,p,12.2f,true,color=p.action)
        }
    }
}

@Composable internal fun PaperLayersBody(p:GrapseePaperPalette,s:AdvancedCanvasSession,selectedFolderId:String?,
    onFolderSelect:(String)->Unit,onLayerSelect:()->Unit,onAdd:()->Unit,onLayerActions:()->Unit){
    val doc=s.document;val frame=doc.activeFrame;val folders=frame.layerFolders.orEmpty()
    val folder=folders.firstOrNull{it.id==selectedFolderId};val active=doc.activeLayer
    val layerLocked=AdvancedLayerTree.locked(active,frame)
    val opacityTarget=LayerOpacityTarget(frame.id,folder?.id?:active.id,folder!=null)
    val opacityLocked=if(folder!=null)AdvancedLayerTree.ancestors(folder.id,folders).any{it.locked}else layerLocked
    val showInspector=LocalAdvancedWorkspaceLayout.current?.showRightPanel!=false
    // Hiding the real inspector disposes its gesture owner, just like
    // leaving the workspace. Delayed callbacks retain the disposed owner.
    val opacityOwner=remember(s.engine,showInspector){PaperOpacityInteraction()}
    val latestTarget by rememberUpdatedState(opacityTarget)
    val latestSession by rememberUpdatedState(s)
    DisposableEffect(opacityOwner){
        onDispose{opacityOwner.disposed=true;opacityOwner.edit?.let{s.engine.cancelLayerOpacityEdit(it)};opacityOwner.edit=null;opacityOwner.active=false}
    }
    LaunchedEffect(opacityTarget){
        // A row change while a drag is still in flight cancels that captured
        // target; do not let the next delayed tick begin on the new row.
        opacityOwner.edit?.takeIf{it.target!=opacityTarget}?.let{edit->
            s.engine.cancelLayerOpacityEdit(edit);opacityOwner.edit=null;s.onMutation()
        }
    }
    // The native popup may outlive a recomposition. Capture its target while
    // opening and close its owner on selection/inspector/engine changes.
    val blendOwner=remember(s.engine,showInspector,opacityTarget){PaperBlendInteraction()}
    val latestInspector by rememberUpdatedState(showInspector)
    DisposableEffect(blendOwner){onDispose{blendOwner.disposed=true;blendOwner.edit=null}}
    val blendEdit=blendOwner.edit
    val realLandscape=LocalConfiguration.current.orientation==Configuration.ORIENTATION_LANDSCAPE
    BoxWithConstraints(Modifier.fillMaxSize()){
    // Reference layer rows are 40 logical units. On compact viewports and
    // accessibility text scaling increase the targets to 48, with a scrollable
    // inspector; reference-size rows also expose the same actions to TalkBack.
    val viewportWidth=maxWidth
    val reference=realLandscape&&viewportWidth>=760.dp&&maxHeight>=310.dp&&LocalDensity.current.fontScale<=1.15f
    val hit=if(reference)40.dp else 48.dp
    val inspectorWidth=(viewportWidth*(270f/880f)).coerceAtLeast(216.dp)
    PaperHandedWorkspaceRow(Modifier.fillMaxSize()){natural->
        if(LocalAdvancedWorkspaceLayout.current?.showLeftPanel!=false){
            CompositionLocalProvider(LocalLayoutDirection provides natural){PaperLayersRail(p,s,reference,onLayerActions)}
            Box(Modifier.width(.7.dp).fillMaxHeight().background(p.divider))
        }
        CompositionLocalProvider(LocalLayoutDirection provides natural){
        Box(Modifier.weight(1f).fillMaxHeight().background(p.fill)
            .padding(start=25.dp,end=25.dp,top=18.dp,bottom=if(reference)15.dp else 18.dp),
            contentAlignment=Alignment.Center){
            // Native coordinate mapping, zoom, pan, renderer, and stroke events
            // remain the original canvas. No sample drawing is loaded here.
            DrawingCanvas(s.engine,Modifier.fillMaxSize().clip(RoundedCornerShape(5.dp)).testTag("advanced-live-canvas"),s.zoom,
                onChanged={s.onMutation();s.engine.lastError?.let(s.report)},onZoomChanged=s.setZoom,modelRevision=s.revision,
                navigationOnly=s.panMode,showAdvancedGuides=LocalAdvancedWorkspaceLayout.current?.showGuides!=false)
        }
        }
        if(showInspector){
            Box(Modifier.width(.7.dp).fillMaxHeight().background(p.divider))
            CompositionLocalProvider(LocalLayoutDirection provides natural){
            Column(Modifier.fillMaxHeight().then(if(reference)Modifier.width(inspectorWidth)
                    else Modifier.fillMaxWidth(.31f).widthIn(min=216.dp))
                .padding(start=12.dp,end=if(reference)19.dp else 12.dp,top=6.dp,bottom=6.dp)
                .testTag("advanced-layers-inspector")){
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(start=8.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("Layers",p,16.5f,true,Modifier.weight(1f))
                    PaperIconButton("Plus","Add Layer",p,Modifier.testTag("advanced-layer-create"),size=19.dp,tint=p.action,
                        glyphOffsetX=if(reference)11.dp else 0.dp,action=onAdd)
                }
                val blendY=if(reference)(-4).dp else 0.dp
                Row(Modifier.fillMaxWidth().heightIn(min=if(reference)42.dp else 48.dp).padding(start=8.dp,end=8.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("Blend mode",p,13f,modifier=Modifier.weight(1f).offset(y=blendY))
                    Box{
                        Row(Modifier.heightIn(min=if(reference)42.dp else 48.dp).testTag("advanced-layer-blend").clickable(enabled=!(folder?.locked?:layerLocked)){
                            if(!blendOwner.disposed&&latestInspector&&latestTarget==opacityTarget&&latestSession.engine===s.engine){
                                blendOwner.edit=s.engine.captureLayerBlendEdit(opacityTarget)
                                if(blendOwner.edit==null)s.engine.lastError?.let(s.report)
                            }
                        },
                            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                            PaperText((folder?.blendMode?:active.blendMode).replaceFirstChar{it.uppercase()},p,12.5f,true,
                                Modifier.offset(y=blendY),color=p.secondary)
                            GrapseePaperIcon("ChevronDown",null,Modifier.offset(y=blendY).size(13.dp),tint=p.secondary)
                        }
                        PaperDropdownMenu(p,blendEdit!=null,{if(blendOwner.edit===blendEdit)blendOwner.edit=null}){
                            listOf("normal","multiply","screen","overlay","darken","lighten").forEach{id->
                                DropdownMenuItem(text={Text(id.replaceFirstChar{it.uppercase()})},onClick={
                                    val session=latestSession
                                    if(blendEdit!=null&&!blendOwner.disposed&&latestInspector&&blendOwner.edit===blendEdit){
                                        blendOwner.edit=null
                                        session.perform{session.engine.applyLayerBlendEdit(blendEdit,latestTarget,id)}
                                    }
                                },modifier=Modifier.testTag("advanced-layer-blend-"+id))
                            }
                        }
                    }
                }
                val opacity=s.engine.layerOpacityPreviewValue(opacityTarget)?:folder?.opacity?:active.opacity
                PaperLayerOpacity(p,opacity.toFloat(),enabled=!opacityLocked,reference=reference,onFinished={
                    val session=latestSession
                    val edit=opacityOwner.edit
                    opacityOwner.edit=null;opacityOwner.active=false
                    if(edit!=null&&!opacityOwner.disposed){
                        if(edit.target==latestTarget)session.perform{session.engine.finishLayerOpacityEdit(edit)}
                        else{session.engine.cancelLayerOpacityEdit(edit);session.onMutation()}
                    }
                }){value->
                    val session=latestSession
                    val target=latestTarget
                    if(!opacityOwner.disposed&&!opacityOwner.active){
                        opacityOwner.active=true
                        opacityOwner.edit=session.engine.beginLayerOpacityEdit(target)
                        if(opacityOwner.edit==null){session.engine.lastError?.let(session.report);session.onMutation()}
                    }
                    opacityOwner.edit?.takeIf{!opacityOwner.disposed}?.let{edit->
                        if(edit.target==target)session.perform{session.engine.previewLayerOpacity(edit,value.toDouble())}
                        else{session.engine.cancelLayerOpacityEdit(edit);opacityOwner.edit=null;session.onMutation()}
                    }
                }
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
                                blendOwner.edit=null
                                if(group!=null)onFolderSelect(id)else if(s.perform{s.engine.selectLayer(id)})onLayerSelect()
                            }
                            fun toggleVisibility():Boolean=s.perform{if(group!=null)s.engine.setLayerFolder(id,visible=!visible)else s.engine.setLayer(id,visible=!visible)}
                            val opticalY=if(reference)(-2).dp else 0.dp
                            Box(Modifier.fillMaxWidth().heightIn(min=hit)){
                                if(chosen)Box(Modifier.matchParentSize().padding(vertical=if(reference)2.dp else 0.dp)
                                    .offset(y=if(reference)(-1.5).dp else 0.dp).clip(RoundedCornerShape(9.dp)).background(p.tint))
                                Row(Modifier.fillMaxWidth().heightIn(min=hit)
                                    .testTag(if(group!=null)"advanced-folder-"+id else"advanced-layer-"+id)
                                    .semantics{selected=chosen;customActions=listOf(
                                        CustomAccessibilityAction("Toggle visibility"){toggleVisibility()},
                                        CustomAccessibilityAction("Layer options"){selectLayerRow();onLayerActions();true}
                                    )}.padding(start=(depth*9).coerceAtMost(25).dp),verticalAlignment=Alignment.CenterVertically){
                                PaperIconButton(if(visible)"Eye"else"EyeOff","Toggle visibility",p,
                                    Modifier.testTag("advanced-layer-visibility-"+id),size=15.dp,tint=if(chosen)p.action else p.secondary,hit=hit,
                                    glyphOffsetX=if(reference)(-2).dp else 0.dp,glyphOffsetY=opticalY){toggleVisibility()}
                                Row(Modifier.weight(1f).heightIn(min=hit).clickable{selectLayerRow()},verticalAlignment=Alignment.CenterVertically,
                                    horizontalArrangement=Arrangement.spacedBy(if(reference)11.dp else 8.dp)){
                                    if(group!=null){
                                        PaperIconButton(if(group.collapsed==true)"ChevronRight"else"ChevronDown","Toggle group",p,
                                            Modifier.testTag("advanced-folder-expand-"+id),size=15.dp,hit=hit,glyphOffsetY=opticalY){
                                            s.perform{s.engine.setLayerFolderExpanded(id,group.collapsed==true)}
                                        }
                                    }else PaperLayerThumbnail(doc,id,Modifier.offset(y=opticalY).size(33.dp,26.dp).testTag("advanced-layer-thumbnail-"+id))
                                    PaperText(group?.name?:layer?.name.orEmpty(),p,12.6f,true,Modifier.weight(1f).offset(y=opticalY),color=if(chosen)p.action else p.text,maxLines=2)
                                }
                                PaperIconButton(if(locked)"Lock"else"GripVertical","Layer options",p,Modifier.testTag("paper-layer-actions-"+id),size=15.dp,tint=p.secondary,hit=hit,
                                    glyphOffsetX=if(reference)5.dp else 0.dp,glyphOffsetY=opticalY){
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
