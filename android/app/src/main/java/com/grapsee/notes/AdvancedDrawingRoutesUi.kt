package com.grapsee.notes

import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier

/** Only the completed native workspaces are made reachable. The existing
 * working portrait tool routes remain available while later supplied
 * landscape inspectors are implemented and validated. */
internal val readyAdvancedDrawingPages=setOf(
    AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor,AdvancedDrawingPage.ColourStudio,
    AdvancedDrawingPage.Layers,AdvancedDrawingPage.Selection,AdvancedDrawingPage.CanvasPaper,
    AdvancedDrawingPage.Shapes,AdvancedDrawingPage.VectorPaths,AdvancedDrawingPage.Transform,AdvancedDrawingPage.Guides,AdvancedDrawingPage.Typography,
    AdvancedDrawingPage.Materials,AdvancedDrawingPage.Effects,AdvancedDrawingPage.Diagrams,AdvancedDrawingPage.Stylus,AdvancedDrawingPage.Animation,AdvancedDrawingPage.ImportExport,AdvancedDrawingPage.Presets
)
internal fun advancedPortraitTool(page:AdvancedDrawingPage):String=when(page){
    AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor->"pencil.graphite"
    AdvancedDrawingPage.ColourStudio->"color.palette"
    AdvancedDrawingPage.Layers->"layer.manage"
    AdvancedDrawingPage.Selection->"select.rect"
    AdvancedDrawingPage.Shapes->"shape.rectangle"
    AdvancedDrawingPage.VectorPaths->"path.pen"
    AdvancedDrawingPage.Transform->"transform.move"
    AdvancedDrawingPage.Guides->"guide.grid"
    AdvancedDrawingPage.CanvasPaper->"paper.size"
    AdvancedDrawingPage.Typography->"text.insert"
    AdvancedDrawingPage.Materials->"texture.grain"
    AdvancedDrawingPage.Effects->"effect.grayscale"
    AdvancedDrawingPage.Diagrams->"diagram.note"
    AdvancedDrawingPage.Stylus->"stylus.shortcuts"
    AdvancedDrawingPage.Animation->"frame.manage"
    AdvancedDrawingPage.ImportExport->"import.image"
    AdvancedDrawingPage.Presets->"preset.manage"
}
@Composable internal fun AdvancedDrawingWorkspace(engine:DrawingEngine,dark:Boolean,page:AdvancedDrawingPage,revision:Int,
    onMutation:()->Unit,onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onSave:()->Unit,
    modifier:Modifier=Modifier,onPortraitTool:(String)->Unit){
    val layout=engine.advancedToolPresetState.let{state->state.layoutPresets.find{it.id==state.activeLayoutId}?.layout?.takeIf{it.routeId==page.id&&page in advancedLayoutPages}}
    // Exact Paper reference landing views retain a reachable full-detail
    // inspector, so earlier P0-P3 controls are never removed by the redesign.
    val paper=LocalGrapseePaper.current
    var detailed by rememberSaveable(engine.document.id,page.id){mutableStateOf(false)}
    val paperF=paper&&layout==null&&page in setOf(AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor,
        AdvancedDrawingPage.ColourStudio,AdvancedDrawingPage.Selection)
    val paperG=paper&&layout==null&&page in setOf(AdvancedDrawingPage.Shapes,AdvancedDrawingPage.VectorPaths,
        AdvancedDrawingPage.Transform,AdvancedDrawingPage.Guides,AdvancedDrawingPage.CanvasPaper)
    val paperH=paper&&layout==null&&page in setOf(AdvancedDrawingPage.Typography,AdvancedDrawingPage.Materials,
        AdvancedDrawingPage.Effects,AdvancedDrawingPage.Diagrams)
    val paperI=paper&&layout==null&&page in setOf(AdvancedDrawingPage.Stylus,AdvancedDrawingPage.Animation,
        AdvancedDrawingPage.ImportExport,AdvancedDrawingPage.Presets)
    val closeDetailed:()->Unit={if((paperF||paperG||paperH||paperI)&&detailed)detailed=false else onClose()}
    CompositionLocalProvider(LocalAdvancedWorkspaceLayout provides layout,
        LocalPaperDrawingHand provides (if(paper)engine.advancedInputSettings.drawingHand?:"right" else "right")){
        if(paperF&&!detailed&&page in setOf(AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor)){
            PaperAdvancedBrushWorkspace(engine,dark,page,revision,onMutation,onPageChange,onClose,onSave,onPortraitTool,{detailed=true},modifier)
        }else if(paperF&&!detailed&&page==AdvancedDrawingPage.ColourStudio){
            PaperAdvancedColourWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,{detailed=true},modifier)
        }else if(paperI&&!detailed&&page==AdvancedDrawingPage.Stylus){
            PaperAdvancedStylusWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,{detailed=true},modifier)
        }else if(paperI&&!detailed&&page==AdvancedDrawingPage.Animation){
            PaperAdvancedAnimationWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,{detailed=true},modifier)
        }else if(paperI&&!detailed&&page==AdvancedDrawingPage.Presets){
            PaperAdvancedPresetsWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,{detailed=true},modifier)
        }else when(page){
        AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor->
            AdvancedBrushWorkspace(engine,dark,page==AdvancedDrawingPage.BrushEditor,revision,onMutation,
                {onPageChange(AdvancedDrawingPage.BrushLibrary)},{onPageChange(AdvancedDrawingPage.BrushEditor)},closeDetailed,onSave,modifier)
        AdvancedDrawingPage.ColourStudio->AdvancedColourWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Layers->AdvancedLayersWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Selection->AdvancedSelectionWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperF&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.CanvasPaper->AdvancedPaperWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperG&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Shapes->AdvancedShapeWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperG&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.VectorPaths->AdvancedVectorWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperG&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Transform->AdvancedTransformWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperG&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Guides->AdvancedGuidesWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperG&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Typography->AdvancedTypographyWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperH&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Materials->AdvancedMaterialsWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperH&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Effects->AdvancedEffectsWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperH&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Diagrams->AdvancedDiagramsWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperH&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Stylus->AdvancedStylusWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Animation->AdvancedAnimationWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.ImportExport->AdvancedImportExportWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier,
            paperNative=paperI&&!detailed,onFullControls={detailed=true})
        AdvancedDrawingPage.Presets->AdvancedPresetsWorkspace(engine,dark,revision,onMutation,onPageChange,closeDetailed,onPortraitTool,onSave,modifier)
    }}
}
