package com.grapsee.notes

/** Exact input ownership for real native educational brush previews. */
internal data class PaperBrushSampleRequest(
    val profile:AdvancedBrushProfile,val ink:String,val width:Int,val height:Int,val attempt:Int
)
internal sealed interface PaperBrushSampleOutcome<out T>{
    data object Rendering:PaperBrushSampleOutcome<Nothing>
    data class Ready<T>(val image:T):PaperBrushSampleOutcome<T>
    data class Failed(val reason:String):PaperBrushSampleOutcome<Nothing>
}
internal data class PaperBrushSampleReceipt<T>(val request:PaperBrushSampleRequest,val outcome:PaperBrushSampleOutcome<T>)

/** Accept native render completion once, only by its exact active request.
 * A late render cannot override a timeout/failure or another brush/ink/size. */
internal fun <T> paperCompleteBrushSample(
    current:PaperBrushSampleReceipt<T>,completed:PaperBrushSampleReceipt<T>
):PaperBrushSampleReceipt<T> =
    if(current.request==completed.request&&current.outcome==PaperBrushSampleOutcome.Rendering&&
        completed.outcome!=PaperBrushSampleOutcome.Rendering)completed else current
