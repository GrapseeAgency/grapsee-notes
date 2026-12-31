package com.grapsee.notes

import java.util.UUID

/** These are exactly the preexisting automatic stationery folder identities.
 * A deliberate no-art selection uses -1 only for these legacy IDs; nil keeps
 * the previous automatic fallback and all nine actual illustration IDs stay. */
internal val paperAutomaticFolderArtworkIds=setOf("work","personal","journal","ideas","study","travel","projects","reading")

internal data class PaperFolderAppearanceChoice(val color:Int,val icon:Int,val cover:Int,val illustration:Int?,val custom:CustomNoteCover?,val catalogID:String?=null,val catalogSHA:String?=null){
    companion object{
        fun from(folder:NoteFolder)=PaperFolderAppearanceChoice(folder.color,folder.icon,folder.cover,folder.paperIllustration,folder.customCover,folder.catalogArtworkID,folder.catalogArtworkSHA256)
    }
    fun validFor(original:NoteFolder)=color in 0..31&&icon in 0..31&&cover in -1..15&&
        (illustration==null||illustration in 0 until paperFolderIllustrationCount||illustration==-1&&(original.id in paperAutomaticFolderArtworkIds||original.paperIllustration==-1))&&
        (custom==null||illustration==null&&custom.isValid)&&
        (catalogID==null&&catalogSHA==null||custom!=null&&illustration==null&&catalogID?.matches(Regex("[a-z0-9][a-z0-9:_-]{0,127}"))==true&&catalogSHA?.matches(Regex("[0-9a-f]{64}"))==true)
    fun applyTo(original:NoteFolder)=original.copy(color=color,icon=icon,cover=cover,paperIllustration=illustration,customCover=custom,catalogArtworkID=catalogID,catalogArtworkSHA256=catalogSHA)
    fun withoutArtwork(original:NoteFolder)=copy(cover=-1,illustration=if(original.id in paperAutomaticFolderArtworkIds)-1 else null,custom=null,catalogID=null,catalogSHA=null)
    fun withIllustration(value:Int)=copy(cover=-1,illustration=value,custom=null,catalogID=null,catalogSHA=null)
    fun withPhoto(value:CustomNoteCover)=copy(cover=-1,illustration=null,custom=value,catalogID=null,catalogSHA=null)
    fun withCatalog(entry:PaperAssetEntry,value:CustomNoteCover)=copy(cover=-1,illustration=null,custom=value,catalogID=entry.id,catalogSHA=entry.sha256)
    fun withLegacyCover(value:Int,original:NoteFolder)=if(value<0)withoutArtwork(original)else copy(cover=value,illustration=null,custom=null,catalogID=null,catalogSHA=null)
}

/** An exact route incarnation and full notebook snapshot, not an ID lookup at
 * Apply time. Activity recreation retains this owner; process death carries
 * only the route and will never commit an abandoned candidate. */
internal class PaperFolderAppearanceRequest(val owner:Any,val original:NoteFolder,val expected:NotebookSnapshot,val formId:String=UUID.randomUUID().toString()){
    fun canEdit(active:PaperFolderAppearanceRequest?,currentOwner:Any,route:ExpandedDestination?,current:NotebookSnapshot,available:Boolean)=
        active===this&&currentOwner===owner&&route==ExpandedDestination.FolderAppearance(original.id)&&available&&current==expected&&current.folders.any{it==original}
}
