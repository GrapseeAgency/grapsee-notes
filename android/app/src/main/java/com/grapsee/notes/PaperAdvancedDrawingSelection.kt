package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** Bound to the SAME live selection/mask operations as the existing advanced
 * selection workspace. Refine/lift/mask execution remains owned by the
 * stale-safe P3 worker, no duplicated raster effects or sample documents. */
@Composable internal fun PaperSelectionWorkspaceBody(p:GrapseePaperPalette,regular:Boolean,s:AdvancedCanvasSession,
    tab:String,onTab:(String)->Unit,settings:AdvancedSelectionSettings,edge:Double,
    selected:Boolean,rasterSelected:Boolean,busy:Boolean,layer:DrawingLayer,pixels:Int?,onPick:(String)->Unit,onFeather:(Double)->Unit,
    onMask:(String)->Unit,onFullControls:()->Unit,onRefine:()->Unit,onClear:()->Unit,onTransform:()->Unit,
    onActualCanvasChanged:()->Unit){
    PaperAdvancedSplit(p,regular,"selection",{id->when(id){
        "selection"->onTab("selection")
        "workspaces"->onFullControls()
        else->s.navigate(id)
    }},main={
        // Native document geometry is fit by the renderer, never stretched.
        // A blank user document remains blank; supplied bird is test fixture
        // artwork only, selected outline is the genuine user's raster/vector.
        Box(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
            .clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("advanced-live-canvas")){
            DrawingCanvas(s.engine,Modifier.fillMaxSize(),s.zoom,
                onChanged={onActualCanvasChanged();s.onMutation();s.engine.lastError?.let(s.report)},
                onZoomChanged=s.setZoom,modelRevision=s.revision,navigationOnly=s.panMode,
                showAdvancedGuides=LocalAdvancedWorkspaceLayout.current?.showGuides!=false)
        }
    },inspector={
        PaperAdvancedSegment(p,listOf("selection" to "Select","masking" to "Mask"),tab,"advanced-selection-tab",onTab)
        Spacer(Modifier.height(8.dp))
        PaperAdvancedChoice(p,"Tool",settings.mode,listOf(
            "rectangle" to "Rectangle","ellipse" to "Ellipse","freehand" to "Freehand","polygon" to "Polygon",
            "magic" to "Magic wand","colour-range" to "Colour range","subject" to "Subject (local)","quick" to "Quick select"),
            "paper-selection-tool",enabled=!busy,onPick=onPick)
        PaperAdvancedChoice(p,"Mode",settings.combine,listOf("replace" to "Replace","add" to "Add","subtract" to "Subtract","intersect" to "Intersect"),
            "paper-selection-mode",enabled=!busy,onPick=onPick)
        PaperAdvancedRange(p,"Feather",edge,0.0..64.0,"advanced-selection-feather",display={"${it.roundToInt()} px"},enabled=!busy,onChange=onFeather)
        if(settings.mode in setOf("magic","colour-range","subject","quick")){
            PaperAdvancedRange(p,"Tolerance",settings.tolerance.toDouble(),0.0..64.0,"advanced-selection-tolerance",display={it.roundToInt().toString()},enabled=!busy){
                s.perform{s.engine.setAdvancedSelection(tolerance=it.roundToInt())}
            }
        }
        if(settings.mode=="subject")PaperText("Tap a foreground interior. Offline alpha and edge selection, not semantic AI.",p,11.5f,color=p.secondary,maxLines=4)
        PaperAdvancedToggle(p,"Anti-alias",settings.antiAlias,"paper-selection-antialias",enabled=!busy){enabled->
            s.perform{s.engine.setAdvancedSelection(antiAlias=enabled)}
        }
        Spacer(Modifier.height(if(regular)3.dp else 7.dp))
        if(tab=="selection"){
            PaperAdvancedPrimary(p,"Create mask","advanced-selection-add-mask",selected&&!busy&&!layer.locked){onMask("add")}
            if(selected)Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                TextButton(onClick=onTransform,enabled=!busy,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("advanced-selection-transform")){
                    PaperText("Transform",p,12f,true,color=p.action,maxLines=2)
                }
                TextButton(onClick=onClear,enabled=!busy,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("advanced-selection-clear")){
                    PaperText("Clear",p,12f,true,color=p.secondary,maxLines=2)
                }
            }
        }else{
            PaperAdvancedPrimary(p,"Create mask","advanced-selection-add-mask",selected&&!busy&&!layer.locked){onMask("add")}
            PaperAdvancedPrimary(p,"Subtract mask","advanced-selection-subtract-mask",rasterSelected&&!busy&&!layer.locked){onMask("subtract")}
            PaperAdvancedPrimary(p,"Refine mask","advanced-selection-refine-mask",
                rasterSelected&&!busy&&!layer.locked&&(layer.rasterMaskBase64!=null||layer.mask.isNotEmpty())){onMask("intersect")}
            if(layer.rasterMaskBase64!=null||layer.mask.isNotEmpty())
                TextButton(onClick={s.perform{s.engine.clearLayerMask()}},enabled=!busy&&!layer.locked,modifier=Modifier.heightIn(min=48.dp).testTag("advanced-selection-clear-mask")){
                    PaperText("Clear layer mask",p,13f,color=p.destructive)
                }
        }
        pixels?.let{PaperText("$it selected pixels",p,11.5f,color=p.secondary)}
        if(rasterSelected){
            TextButton(onClick=onRefine,enabled=!busy,modifier=Modifier.heightIn(min=48.dp).testTag("advanced-selection-refine")){PaperText("Refine selected pixels",p,12f,color=p.action)}
        }
        if(busy)PaperText("Updating selected pixels…",p,12f,color=p.secondary)
    })
}
