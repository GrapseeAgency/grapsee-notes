package com.grapsee.notes

/** One actual Paper export request owns its feedback across both encoders and
 * the native destination picker. Neither a previous format nor a late
 * completion may replace a newer action's receipt. */
internal enum class PaperExportStage { PREPARING, CHOOSING, WRITING, COMPLETE, FAILED, CANCELLED }
internal data class PaperTransferFeedback(val token:String?=null,val stage:PaperExportStage?=null,val message:String?=null){
    val active:Boolean get()=stage in setOf(PaperExportStage.PREPARING,PaperExportStage.CHOOSING,PaperExportStage.WRITING)
    fun begin(request:String):PaperTransferFeedback{
        require(request.isNotBlank())
        return if(active)this else PaperTransferFeedback(request,PaperExportStage.PREPARING)
    }
    fun owns(request:String,phase:PaperExportStage)=token==request&&stage==phase
    fun advance(request:String,next:PaperExportStage,text:String?):PaperTransferFeedback{
        if(token!=request)return this
        val allowed=when(stage){
            PaperExportStage.PREPARING->next in setOf(PaperExportStage.CHOOSING,PaperExportStage.FAILED,PaperExportStage.CANCELLED)
            PaperExportStage.CHOOSING->next in setOf(PaperExportStage.WRITING,PaperExportStage.FAILED,PaperExportStage.CANCELLED)
            PaperExportStage.WRITING->next in setOf(PaperExportStage.COMPLETE,PaperExportStage.FAILED,PaperExportStage.CANCELLED)
            else->false
        }
        return if(allowed)PaperTransferFeedback(request,next,text)else this
    }
    /** Activity recreation can restore a pending actual chooser, but not a
     * private coroutine interrupted while preparing/writing its receipt. */
    fun restored():PaperTransferFeedback=
        if(stage==PaperExportStage.PREPARING||stage==PaperExportStage.WRITING)
            copy(stage=PaperExportStage.FAILED,message="Export interrupted before confirmation. Check the destination before retrying.")
        else this
}
