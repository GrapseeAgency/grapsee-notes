package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp

/** OS may deny landscape in multi-window/accessibility mode. Keep the exact
 * real workspace accessible in a scrollable horizontal viewport, with a
 * sticky exit and an explicit switch between viewport navigation and drawing.
 * No default changes to approved portrait studio. */
@Composable internal fun AdvancedCompactWorkspace(page:AdvancedDrawingPage,engine:DrawingEngine,dark:Boolean,revision:Int,
    onMutation:()->Unit,onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onSave:()->Unit,onPortraitTool:(String)->Unit){
    var useCompact by rememberSaveable(engine.document.id){mutableStateOf(false)}
    var scrollWorkspace by rememberSaveable{mutableStateOf(true)}
    val paper=LocalGrapseePaper.current
    val p=if(paper)paperAdvancedDialogPalette(dark)else advancedStudioPalette(dark,page.modern)
    BoxWithConstraints(Modifier.fillMaxSize().then(if(paper)Modifier.background(p.background)else Modifier).testTag("advanced-drawing-orientation-wait")){
        val m=AdvancedStudioMeasure((maxWidth.value/934).coerceIn(.32f,.8f),maxWidth,maxHeight,false)
        val paperStack=paper&&(maxWidth<300.dp||LocalDensity.current.fontScale>1.2f)
        if(!useCompact)Column(Modifier.fillMaxSize().then(if(paper)Modifier.verticalScroll(rememberScrollState()).heightIn(min=maxHeight)else Modifier).padding(20.dp),
            verticalArrangement=Arrangement.Center,horizontalAlignment=Alignment.CenterHorizontally){
            StudioGlyphView(StudioGlyph.Rotate,p.gold,Modifier.size(44.dp))
            AdvText(page.title,p,m,28,strong=true,center=true,maxLines=4)
            AdvText("Opening landscape. If rotation is unavailable, use the same workspace in a scrollable window.",p,m,20,muted=true,maxLines=6,center=true)
            Spacer(Modifier.height(12.dp))
            AdvButton(p,m,"Use compact workspace","advanced-drawing-use-compact",{useCompact=true},Modifier.fillMaxWidth(),StudioGlyph.Fit,chosen=true)
            AdvButton(p,m,"Back to Drawing Studio","advanced-drawing-cancel-rotation",onClose,Modifier.fillMaxWidth(),StudioGlyph.Back)
        }else Column(Modifier.fillMaxSize()){
            if(paper){
                Column(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    if(paperStack){
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
                            AdvButton(p,m,"Back","advanced-compact-back",onClose,Modifier.weight(1f).widthIn(min=48.dp),glyph=StudioGlyph.Back)
                            AdvButton(p,m,"Save","paper-compact-save",onSave,Modifier.weight(1f).widthIn(min=48.dp),chosen=true)
                        }
                        PaperCompactPanButton(p,m,scrollWorkspace,{scrollWorkspace=!scrollWorkspace},Modifier.fillMaxWidth())
                    }else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
                        AdvButton(p,m,"Back","advanced-compact-back",onClose,Modifier.widthIn(min=48.dp),glyph=StudioGlyph.Back)
                        PaperCompactPanButton(p,m,scrollWorkspace,{scrollWorkspace=!scrollWorkspace},Modifier.weight(1f).widthIn(min=48.dp))
                        // Real app save remains reachable even when viewport pan is locked.
                        AdvButton(p,m,"Save","paper-compact-save",onSave,Modifier.widthIn(min=48.dp),chosen=true)
                    }
                }
            }else Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
                AdvButton(p,m,"Back","advanced-compact-back",onClose,glyph=StudioGlyph.Back)
                AdvButton(p,m,if(scrollWorkspace)"Pan workspace"else"Draw / edit","advanced-compact-pan-toggle",{scrollWorkspace=!scrollWorkspace},Modifier.weight(1f),glyph=if(scrollWorkspace)StudioGlyph.Transform else StudioGlyph.Brush,chosen=true)
            }
            AdvText(if(scrollWorkspace)"Scroll to any panel · switch to Draw / edit for canvas gestures"else"Canvas gestures enabled · switch to Pan workspace to reach other panels",p,m,16,Modifier.padding(horizontal=6.dp),muted=true,maxLines=2)
            val hs=rememberScrollState();val vs=rememberScrollState()
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().testTag("advanced-compact-viewport")){
                val w=maxOf(maxWidth,930.dp);val h=maxOf(maxHeight,540.dp)
                Box(Modifier.fillMaxSize().horizontalScroll(hs,enabled=scrollWorkspace).verticalScroll(vs,enabled=scrollWorkspace)){
                    AdvancedDrawingWorkspace(engine,dark,page,revision,onMutation,onPageChange,onClose,onSave,
                        Modifier.requiredSize(w,h),onPortraitTool)
                }
            }
        }
    }
}

@Composable private fun PaperCompactPanButton(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,scrollWorkspace:Boolean,onToggle:()->Unit,modifier:Modifier){
    AdvButton(p,m,if(scrollWorkspace)"Pan workspace"else"Draw / edit","advanced-compact-pan-toggle",onToggle,
        modifier.semantics{stateDescription=if(scrollWorkspace)"Viewport scrolling enabled"else"Canvas gestures enabled"},
        glyph=if(scrollWorkspace)StudioGlyph.Transform else StudioGlyph.Brush,chosen=true)
}
