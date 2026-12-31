package com.grapsee.notes

/** An exact rendered destructive request cannot be reused by an older
 * callback after dismissal, route replacement, or a fresh identical modal. */
internal data class SearchPageDeleteContext(val query:String,val snapshot:NotebookSnapshot,val scope:Int,val typeKey:String?)
internal class PageNoteDeleteRequest(val note:Note,val routeOwner:Any,val searchContext:SearchPageDeleteContext?=null){
    fun matches(active:PageNoteDeleteRequest?,owner:Any,routeCurrent:Boolean,current:Note?)=
        active===this&&owner===routeOwner&&routeCurrent&&current==note
    fun matchesSearch(query:String,snapshot:NotebookSnapshot)=searchContext==null||
        searchContext.query==query&&searchContext.snapshot==snapshot
    fun matchesSearchProjection(scope:Int,typeKey:String?,noteVisible:Boolean)=searchContext!=null&&
        searchContext.scope==scope&&searchContext.typeKey==typeKey&&noteVisible
}
internal class ReaderAttachmentRemovalRequest(val target:PaperReaderAttachmentRemoval,val routeOwner:Any,val paper:Boolean){
    fun matches(active:ReaderAttachmentRemovalRequest?,owner:Any,routeCurrent:Boolean,current:NotebookSnapshot)=
        active===this&&owner===routeOwner&&routeCurrent&&target.matches(current)
}
