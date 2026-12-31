package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import java.util.Base64

class PaperFolderAppearanceOwnerTest {
    private val original=NoteFolder("work","Original name",2,0,0,"Exact description",-1,null,true,"parent")
    private val parent=NoteFolder("parent","Parent",1)
    private val note=Note("note","Title","Original text বসন্ত",10,original.id)
    private val current=NotebookSnapshot(listOf(note),listOf(parent,original))
    private val photo=CustomNoteCover.fromPng(Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4IKLxH4QBE0sEV4QcGWEAAAAASUVORK5CYII="),2,1)

    @Test fun explicitRemovalKeepsAutomaticLegacyIdentityDistinctFromNoArtwork(){
        val automatic=PaperFolderAppearanceChoice.from(original)
        val removed=automatic.withoutArtwork(original)
        assertNull(automatic.illustration);assertEquals(-1,removed.illustration)
        assertTrue(removed.validFor(original));assertEquals(original.copy(paperIllustration=-1),removed.applyTo(original))
        val uuid=original.copy(id="new-folder-uuid")
        assertNull(automatic.withoutArtwork(uuid).illustration);assertFalse(removed.validFor(uuid))
        val imported=uuid.copy(paperIllustration=-1)
        assertTrue(PaperFolderAppearanceChoice.from(imported).copy(icon=13).validFor(imported))
        assertNull(PaperFolderAppearanceChoice.from(imported).withoutArtwork(imported).illustration)
        assertEquals(8,removed.withIllustration(8).illustration)
    }
    @Test fun actualChoicePreservesEveryUnrelatedFieldAndOriginalImageBytes(){
        val selected=PaperFolderAppearanceChoice.from(original).withPhoto(photo).copy(color=5,icon=3)
        assertTrue(selected.validFor(original));assertEquals(original.copy(color=5,icon=3,customCover=photo),selected.applyTo(original))
        val changed=selected.withIllustration(2)
        assertEquals(original.copy(color=5,icon=3,paperIllustration=2),changed.applyTo(original))
        assertArrayEquals(photo.bytes(),selected.custom!!.bytes())
        assertEquals(original.copy(color=5,icon=3,paperIllustration=-1),changed.withoutArtwork(original).applyTo(original))
        assertFalse(changed.copy(custom=photo).validFor(original))
    }
    @Test fun onlyCurrentRouteRequestAndCompleteSnapshotMayApply(){
        val owner=Any();val r=PaperFolderAppearanceRequest(owner,original,current)
        val route=ExpandedDestination.FolderAppearance(original.id)
        assertTrue(r.canEdit(r,owner,route,current,true))
        assertFalse(r.canEdit(PaperFolderAppearanceRequest(owner,original,current),owner,route,current,true))
        assertFalse(r.canEdit(r,Any(),route,current,true))
        assertFalse(r.canEdit(r,owner,ExpandedDestination.FolderAppearance(parent.id),current,true))
        assertFalse(r.canEdit(r,owner,route,current.copy(notes=listOf(note.copy(body="Changed elsewhere"))),true))
        assertFalse(r.canEdit(r,owner,route,current.copy(folders=listOf(parent,original.copy(pinned=false))),true))
        assertFalse(r.canEdit(r,owner,route,current,false))
    }
    @Test fun typedArtKeepsExactImageIdentityAndAllActualLegacyIconIds(){
        val rgba=Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")
        val cover=CustomNoteCover.fromPng(rgba,2,3);val sha=paperAssetSha256(rgba)
        val entry=PaperAssetEntry("fixture:folder","Folder","illustrated-folders",setOf("folder"),sha,"folder.png",sha,2,3,rgba.size)
        val picked=PaperFolderAppearanceChoice.from(original).withCatalog(entry,cover)
        for(icon in 7..13){
            val changed=picked.copy(icon=icon)
            assertTrue(changed.validFor(original));assertEquals(original.copy(icon=icon,customCover=cover,catalogArtworkID=entry.id,catalogArtworkSHA256=sha),changed.applyTo(original))
        }
        assertNull(picked.withPhoto(cover).catalogID);assertNull(picked.withIllustration(3).catalogSHA);assertNull(picked.withoutArtwork(original).catalogID)
        assertFalse(picked.copy(catalogSHA=null).validFor(original))
    }
    @Test fun realRouteRestoresWithoutPersistingUnappliedCandidate(){
        val dest=ExpandedDestination.FolderAppearance(original.id)
        assertEquals(dest,ExpandedDestination.restoreValue(dest.saveValue()))
        assertTrue(useNativePaperExpandedRoute(false,dest))
        assertNull(ExpandedDestination.restoreValue("folderAppearance:"))
    }
}
