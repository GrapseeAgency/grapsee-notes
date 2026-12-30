package com.grapsee.notes

/** A transient destructive confirmation owns a real editor and a unique
 * request instance. It survives Activity recreation with the ViewModel, but
 * never leaks into a newly recovered editor after process death. */
internal enum class DraftExitAction { Discard, Delete }
internal enum class EditorExitDecision { Ignore, StopRecording, CloseClean, ConfirmDiscard }
internal fun editorExitDecision(owner:String?,live:Draft?,busy:Boolean,saving:Boolean,recording:Boolean):EditorExitDecision{
    if(owner==null||live==null||live.draftId!=owner||busy||saving)return EditorExitDecision.Ignore
    return if(recording)EditorExitDecision.StopRecording else if(live.changed)EditorExitDecision.ConfirmDiscard else EditorExitDecision.CloseClean
}
internal class DraftExitConfirmation private constructor(
    val draftId:String,val originalId:String?,val action:DraftExitAction
){
    fun matches(live:Draft?):Boolean=live!=null&&live.draftId==draftId&&live.original?.id==originalId&&
        (action!=DraftExitAction.Delete||originalId!=null)
    fun canApply(active:DraftExitConfirmation?,live:Draft?,busy:Boolean,saving:Boolean,recording:Boolean)=
        active===this&&matches(live)&&!busy&&!saving&&!recording
    companion object{
        fun forOwner(action:DraftExitAction,owner:String?,live:Draft?,busy:Boolean,saving:Boolean,recording:Boolean):DraftExitConfirmation?{
            if(owner==null||live==null||live.draftId!=owner||busy||saving||recording)return null
            if(action==DraftExitAction.Delete&&live.original==null)return null
            return DraftExitConfirmation(owner,live.original?.id,action)
        }
    }
}
