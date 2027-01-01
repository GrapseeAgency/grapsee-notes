package com.grapsee.notes

import java.util.UUID

internal data class PaperBookLayoutEdit(val shape:PaperTemplatePresentation,val body:String,val runs:List<RichRun>)
/** Operates on the canonical document. Deletion is explicitly confirmed by
 * the caller and keeps all neighboring separators and rich runs unchanged. */
internal fun paperAddReadingEntry(shape:PaperTemplatePresentation,body:String,runs:List<RichRun>):PaperBookLayoutEdit? {
    if(!shape.layoutAttached||shape.templateId!="paper-reading-log"||shape.groups.size>=128||!shape.isValid(body))return null
    fun id()=UUID.randomUUID().toString()
    val fields=listOf("book-title","author","started","finished","thoughts","favorite-passage","what-i-learned")
        .map{PaperTemplateField(id(),it,"text",1)}
    val row=PaperTemplateGroup(id(),"entry-"+id(),"editable-book-card",fields)
    val next=body+"\n".repeat(fields.size)
    val updated=shape.copy(groups=shape.groups+row)
    if(!updated.isValid(next))return null
    // Newly inserted blank entry is deliberately plain, even if the previous
    // last field ended bold. All old runs and exact writing are untouched.
    return PaperBookLayoutEdit(updated,next,runs.toList())
}
internal fun paperRemoveReadingEntry(shape:PaperTemplatePresentation,body:String,runs:List<RichRun>,groupId:String):PaperBookLayoutEdit? {
    if(!shape.layoutAttached||shape.templateId!="paper-reading-log"||shape.groups.size<=1)return null
    val row=shape.groups.singleOrNull{it.id==groupId&&it.kind=="editable-book-card"}?:return null
    val ranges=shape.fieldRanges(body)?:return null
    val begin=ranges[row.fields.first().id]?.first?:return null
    val end=ranges[row.fields.last().id]?.second?:return null
    val start=if(end==body.length && begin>0)begin-1 else begin
    val exclusive=if(end<body.length)end+1 else end
    val next=body.removeRange(start,exclusive)
    val updated=shape.copy(groups=shape.groups.filterNot{it.id==groupId},ratings=shape.ratings-groupId)
    if(!updated.isValid(next))return null
    return PaperBookLayoutEdit(updated,next,replaceRichText(body,next,runs,editStart=start,editEnd=exclusive).runs)
}
