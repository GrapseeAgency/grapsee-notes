package com.grapsee.notes
import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AdvancedStickerShelfTest {
    @get:Rule val folder=TemporaryFolder()
    @Test fun persistentOfflineShelfInstallsIndependentEditableAssetsAndRemovesOnlySelectedEntry(){
        val e=DrawingEngine();val r=GeometryRegion(listOf(DrawingGeometry.shape("star",GeometryRect(100.0,100.0,170.0,170.0))))
        assertTrue(e.insertAdvancedVector(r,AdvancedVectorStyle(fillColor="#BE5700")));val sourceId=e.selection.single()
        val sticker=AdvancedSticker.capture(e,"Star / ink");val root=File(folder.root,"store");val shelf=AdvancedStickerShelf(root)
        val a=shelf.add(sticker);val b=shelf.add(sticker);assertNotEquals(a.id,b.id)
        val reopened=AdvancedStickerShelf(root);assertEquals(setOf(a,b),reopened.list().toSet())
        assertTrue(reopened.load(a.id).insert(e));assertEquals(2,e.document.activeLayer.objects.size)
        assertTrue(reopened.remove(a.id));assertEquals(listOf(b),reopened.list())
        assertTrue(e.undo());assertEquals(sourceId,e.document.activeLayer.objects.single().id)
        assertThrows(IllegalArgumentException::class.java){reopened.load("../"+b.id)}
        assertEquals(b.name,reopened.load(b.id).name)
    }
}
