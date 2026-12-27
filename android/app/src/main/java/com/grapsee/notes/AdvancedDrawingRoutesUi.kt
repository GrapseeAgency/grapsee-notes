package com.grapsee.notes

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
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
    CompositionLocalProvider(LocalAdvancedWorkspaceLayout provides layout){when(page){
        AdvancedDrawingPage.BrushLibrary,AdvancedDrawingPage.BrushEditor->
            AdvancedBrushWorkspace(engine,dark,page==AdvancedDrawingPage.BrushEditor,revision,onMutation,
                {onPageChange(AdvancedDrawingPage.BrushLibrary)},{onPageChange(AdvancedDrawingPage.BrushEditor)},onClose,onSave,modifier)
        AdvancedDrawingPage.ColourStudio->AdvancedColourWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Layers->AdvancedLayersWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Selection->AdvancedSelectionWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.CanvasPaper->AdvancedPaperWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Shapes->AdvancedShapeWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.VectorPaths->AdvancedVectorWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Transform->AdvancedTransformWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Guides->AdvancedGuidesWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Typography->AdvancedTypographyWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Materials->AdvancedMaterialsWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Effects->AdvancedEffectsWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Diagrams->AdvancedDiagramsWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Stylus->AdvancedStylusWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Animation->AdvancedAnimationWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.ImportExport->AdvancedImportExportWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
        AdvancedDrawingPage.Presets->AdvancedPresetsWorkspace(engine,dark,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier)
    }}
}
