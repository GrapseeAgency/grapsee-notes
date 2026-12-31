package com.grapsee.notes

import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperFolderAppearanceIntegrityTest {
    @get:Rule val temporary=TemporaryFolder()
    @Test fun appearanceOnlyPreservesHistoricalRecordAndExplicitNoArtwork(){
        val path=temporary.root.toPath().resolve("notes.json")
        val book=Notebook(path)
        book.saveSnapshot(book.snapshot(),null,"Keep","বাংলা",folderId="personal")
        val raw=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8))
        val row=raw.getJSONArray("folders").getJSONObject(0)
        row.put("name"," Personal ");row.put("description","Cafe\u0301 ")
        Files.write(path,raw.toString().toByteArray())
        val before=book.snapshot();val original=before.folders.first()
        val next=book.updateFolderAppearance(before,original,2,3,-1,-1,null)
        assertEquals(original.copy(color=2,icon=3,cover=-1,paperIllustration=-1),next.folders.first())
        assertEquals(before.notes,next.notes);assertEquals(next,Notebook(path).snapshot())
        val persisted=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getJSONArray("folders").getJSONObject(0)
        assertEquals(" Personal ",persisted.getString("name"))
        assertEquals("Cafe\u0301 ",persisted.getString("description"))
        assertEquals(-1,persisted.getInt("paperIllustration"))
        val bytes=Files.readAllBytes(path)
        try{book.updateFolderAppearance(next,original,0,0,-1,null,null);fail("Stale record") }catch(_:NotebookChanged){}
        assertArrayEquals(bytes,Files.readAllBytes(path))
        val auto=book.updateFolderAppearance(next,next.folders.first(),0,0,-1,null,null)
        assertNull(auto.folders.first().paperIllustration)
        assertEquals(" Personal ",auto.folders.first().name)
        assertEquals(before.notes,auto.notes)
    }

    @Test fun typedCompleteFolderArtworkIsPortableAndCannotDowngrade(){
        val path=temporary.root.toPath().resolve("catalog-notes.json")
        val book=Notebook(path)
        val before=book.saveSnapshot(book.snapshot(),null,"Keep","Text",folderId="personal")
        val png=java.util.Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")
        val cover=CustomNoteCover.fromPng(png,2,3);val digest=paperAssetSha256(png)
        val typed=book.updateFolderAppearance(before,before.folders.first(),0,0,-1,null,cover,"fixture:folder",digest)
        val actual=typed.folders.first()
        assertTrue(actual.hasCatalogArtwork);assertEquals("fixture:folder",actual.catalogArtworkID)
        assertArrayEquals(png,actual.customCover!!.bytes())
        assertEquals(11,JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version"))
        assertEquals(typed,Notebook(path).snapshot())
        assertArrayEquals(Files.readAllBytes(path),book.validatedExportBytes(typed))
        val color=book.updateFolderAppearance(typed,actual,2,0,-1,null,cover)
        assertEquals(actual.catalogArtworkID,color.folders.first().catalogArtworkID)
        val good=Files.readAllBytes(path)
        try{book.updateFolderAppearance(color,color.folders.first(),0,0,-1,null,cover,"fixture:folder","0".repeat(64));fail("Bad digest")}
        catch(_:Exception){}
        assertArrayEquals(good,Files.readAllBytes(path))
        val bad=JSONObject(String(good,Charsets.UTF_8)).put("version",10).toString().toByteArray()
        Files.write(path,bad);try{book.snapshot();fail("Downgraded artwork")}catch(_:Exception){}
        assertArrayEquals(bad,Files.readAllBytes(path));Files.write(path,good)
        val photo=book.updateFolderAppearance(color,color.folders.first(),2,0,-1,null,cover,null,null)
        assertFalse(photo.folders.first().hasCatalogArtwork);assertArrayEquals(png,photo.folders.first().customCover!!.bytes())
        assertEquals(before.notes,photo.notes)
        assertEquals(7,JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version"))
    }
}
