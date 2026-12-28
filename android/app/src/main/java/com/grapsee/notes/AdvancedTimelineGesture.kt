package com.grapsee.notes

import kotlin.math.roundToInt

internal data class TimelineDrag(val document:DrawingDocument,val state:AdvancedAnimationState,val selection:Set<AdvancedTimelineKeyRef>,val grabbed:AdvancedTimelineKeyRef,val delta:Int=0){
    /** Run for ghosts/preview and again on release; it never mutates the engine.
     * In particular, a background change, second release or undo during a drag
     * must not reapply the original snapshot over the new document. */
    fun proposed(current:DrawingDocument,replace:Boolean=false):AdvancedTimelineEdit{
        require(current===document){"Artwork changed during the drag. Nothing was moved."}
        return AdvancedTimelineEditing.move(state,state.activeSceneId,selection,delta,replace)
    }
}

internal fun timelineLaneDelta(grabbed:Int,delta:Int,fps:Int,snap:Boolean):Int=
    if(!snap||delta==0)delta else (((grabbed+delta)*fps/1000.0).roundToInt()*1000.0/fps).roundToInt()-grabbed
