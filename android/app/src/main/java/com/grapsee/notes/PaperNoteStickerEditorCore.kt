package com.grapsee.notes

/** Exactly one visible editor incarnation and literal slash range. Cancelling
 * this request changes neither writing, rich runs, sticker placements, nor Undo. */
internal class PaperStickerInsertRequest(val owner:Any,val expected:Draft,val start:Int?,val end:Int?,val literal:String?){
    val validSlash:Boolean get()=if(start==null&&end==null&&literal==null)true else start!=null&&end!=null&&literal!=null&&
        start>=0&&end>start&&end<=expected.body.length&&literal.startsWith('/')&&expected.body.substring(start,end)==literal
    fun matches(active:PaperStickerInsertRequest?,currentOwner:Any,current:Draft?,available:Boolean)=active===this&&owner===currentOwner&&current===expected&&available&&validSlash
    fun prepare(art:NoteStickerArt):PaperStickerInsertPrepared{
        if(!validSlash)return PaperStickerInsertPrepared.Failed("The original slash command changed.")
        val collapsed=if(start!=null&&end!=null)consumeRichSlashCore(expected.body,expected.runs,start,end,literal)?:return PaperStickerInsertPrepared.Failed("The original slash command changed.")else null
        val candidate=if(collapsed!=null)expected.copy(body=collapsed.text,runs=collapsed.runs,richVersion=1)else expected
        val next=candidate.addSticker(art)?:return PaperStickerInsertPrepared.Failed(when(candidate.stickerAddProblem(art)){
            NoteStickerAddProblem.LIMIT->"This note has reached its sticker storage or count limit. Remove an existing sticker first."
            NoteStickerAddProblem.NO_ROOM->"There is no room for another sticker. Move or resize an existing sticker first."
            else->"This artwork could not be verified. Your draft is unchanged."
        })
        val placed=next.stickers.lastOrNull()?.takeIf{it.id !in expected.stickers.map{old->old.id}}?:return PaperStickerInsertPrepared.Failed("A new sticker could not be created.")
        return PaperStickerInsertPrepared.Ready(next,placed,collapsed?.selectionStart)
    }
}
internal sealed interface PaperStickerInsertPrepared {
    data class Ready(val next:Draft,val placement:NoteStickerPlacement,val caret:Int?):PaperStickerInsertPrepared
    data class Failed(val message:String):PaperStickerInsertPrepared
}
internal class PaperStickerEditRequest(val owner:Any,val draftId:String){
    fun matches(active:PaperStickerEditRequest?,currentOwner:Any,current:Draft?,shown:Draft,available:Boolean)=
        active===this&&owner===currentOwner&&current===shown&&shown.draftId==draftId&&available
}
internal sealed interface PaperStickerInsertResult {
    data class Inserted(val placementId:String,val caret:Int?,val edit:PaperStickerEditRequest):PaperStickerInsertResult
    data class Failed(val message:String):PaperStickerInsertResult
}
internal fun paperStickerRegionHeight(stickers:List<NoteStickerPlacement>):Double =
    if(stickers.isEmpty())0.0 else (stickers.maxOf{it.bottom}+.025).coerceIn(0.0,NoteStickerLimits.maximumHeight)
/** Hit the actual transformed rectangle, not its empty AABB corners. */
internal fun paperStickerHitAt(items:List<NoteStickerPlacement>,x:Double,y:Double):NoteStickerPlacement?=items.asReversed().firstOrNull{p->
    val radians=-p.rotationDegrees*Math.PI/180;val dx=x-p.centerX;val dy=y-p.centerY
    val lx=dx*kotlin.math.cos(radians)-dy*kotlin.math.sin(radians)
    val ly=dx*kotlin.math.sin(radians)+dy*kotlin.math.cos(radians)
    kotlin.math.abs(lx)<=p.width/2&&kotlin.math.abs(ly)<=p.height/2
}

internal fun paperStickerTextDisclosure(note:Note):String=if(note.stickers.isEmpty())""else
    "Stickers (artwork not embedded in text; choose PDF or PNG for images):\n"+note.stickers.joinToString("\n"){"• "+it.art.title}

/** The authenticated artwork is only a chooser candidate. Actual note mutation
 * remains the existing exact draft cover Apply action. */
internal class PaperCatalogCoverRequest(val owner:Any,val draft:Draft){
    fun matches(active:PaperCatalogCoverRequest?,currentOwner:Any,current:Draft?,available:Boolean)=active===this&&owner===currentOwner&&current===draft&&available
}

/** One actually composed cover chooser incarnation. A delayed native action
 * must not apply/cancel a different chooser after a catalog return, reopen or
 * Activity recreation, even if the same saved draft ID remains active. */
internal class PaperCoverChooserOwner(val owner:Any,val draftId:String){
    fun matches(active:PaperCoverChooserOwner?,currentOwner:Any,current:Draft?,shown:Draft,shownRevision:Long,currentRevision:Long,shownCandidate:CustomNoteCover?,currentCandidate:CustomNoteCover?)=
        active===this&&owner===currentOwner&&current===shown&&shown.draftId==draftId&&shownRevision==currentRevision&&shownCandidate==currentCandidate
}
