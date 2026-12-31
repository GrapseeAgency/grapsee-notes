package com.grapsee.notes

import java.nio.file.Files
import java.util.Base64
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NoteStickersTest {
    @get:Rule val temporary=TemporaryFolder()
    private val valid="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg=="
    private val invisible="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAC0lEQVR4nGNgwAkAABsAAco8Sg0AAAAASUVORK5CYII="
    private val badStream="iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAA0lEQVRiYWSEoK5LAAAAAElFTkSuQmCC"
    private fun art()=NoteStickerArt.fromPng("fixture:rgba","Pixel test",Base64.getDecoder().decode(valid),2,3)
    private fun version(path:java.nio.file.Path)=JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getInt("version")
    private fun reject(block:()->Unit){try{block();fail("Expected exact rejection")}catch(_:Exception){}}

    @Test fun actualPngIntegrityAndTransformBounds(){
        val art=art()
        assertEquals("57547d979d6de16d801c1dfc720f4a2edce432b675f0be208e28ce09c478e0aa",art.sha256)
        for(b in listOf(invisible,badStream)) {
            val raw=Base64.getDecoder().decode(b)
            assertFalse(NoteStickerArt("fixture:invalid","Test",paperAssetSha256(raw),b,2,3).isValid)
        }
        assertFalse(art.copy(data=art.data+"=").isValid)
        assertFalse(art.copy(sha256="0".repeat(64)).isValid)
        assertFalse(art.copy(pixelWidth=3).isValid)
        assertFalse(art.copy(title="broken "+0xd800.toChar()).isValid)
        assertTrue(art.copy(title="বাংলা 🪴").isValid)
        val start=Draft(null,"","")
        val a=start.addSticker(art)!!
        assertTrue(a.valid);assertTrue(a.changed);assertFalse(a.hasWrittenContent)
        val placement=a.stickers.single()
        val rotated=placement.moved(-99.0,99.0,0.95,73.0)!!
        assertTrue(rotated.isValid)
        assertTrue(rotated.centerX-rotated.halfExtentX>=-1e-9)
        assertTrue(rotated.bottom<=NoteStickerLimits.maximumHeight+1e-9)
        assertNull(placement.moved(0.5,0.5,Double.NaN,0.0))
        val changed=a.replaceSticker(placement,rotated)!!
        assertNull(changed.replaceSticker(placement,rotated))
        assertNull(changed.removeSticker(placement))
        assertEquals(start,changed.removeSticker(rotated))
        assertFalse(validNoteStickers(listOf(placement,placement)))
        assertFalse(validNoteStickers(List(65){placement.copy(id=UUID.randomUUID().toString())}))
        val second=a.addSticker(art)!!.stickers.last()
        assertTrue(second.centerY-second.halfExtentY>placement.bottom)
        val full=start.copy(stickers=List(11){i->NoteStickerPlacement(UUID.randomUUID().toString(),art,.5,minOf(.75+i*1.5,15.25),1.0,0.0)})
        assertTrue(validNoteStickers(full.stickers))
        assertEquals(NoteStickerAddProblem.NO_ROOM,full.stickerAddProblem(art))
        assertNull(full.addSticker(art))
        assertEquals(11,full.stickers.size)

    }

    @Test fun realDraftMediaNotebookRestoreRevisionAndCopy(){
        val path=temporary.root.toPath().resolve("book.json")
        val dp=temporary.root.toPath().resolve("draft.json")
        val mp=temporary.root.toPath().resolve("media.json")
        val book=Notebook(path);val drafts=DraftFileStore(dp);val media=DraftFileStore(mp)
        val old=book.saveSnapshot(book.snapshot(),null,"Existing","বাংলা 🪴")
        assertEquals(6,version(path));assertFalse(String(Files.readAllBytes(path),Charsets.UTF_8).contains("stickerPlacements"))
        val previous=Draft(old.notes.single(),"Existing","বাংলা 🪴")
        val draft=previous.addSticker(art())!!
        drafts.writeExpected(null,draft)
        assertEquals(9,version(dp));assertEquals(draft,DraftFileStore(dp).load())
        val ticket=MediaHandoffTicket(UUID.randomUUID().toString(),draft.draftId,"picker")
        media.writeHandoffExpected(null,MediaHandoffRecord(draft,ticket))
        assertEquals(9,version(mp));assertEquals(MediaHandoffRecord(draft,ticket),DraftFileStore(mp).loadHandoff())
        val first=book.commitDraft(old,draft)
        assertEquals(11,version(path));assertEquals(first,Notebook(path).snapshot())
        assertEquals(draft.stickers,first.notes.single().stickers)
        assertEquals(old.notes.single().body,first.notes.single().body)
        assertTrue(committedDraftMatches(first.notes.single(),draft))
        val copy=draft.copy(draftId=UUID.randomUUID().toString())
        val withCopy=book.commitDraft(first,copy,copyAsNew=true)
        assertEquals(2,withCopy.notes.size);assertEquals(draft.stickers,withCopy.notes.last().stickers)
        val n=withCopy.notes.first();val edit=Draft(n,n.title,n.body)
        val p=edit.stickers.single();val rotated=p.moved(.7,.8,.3,35.0)!!
        val changed=book.commitDraft(withCopy,edit.replaceSticker(p,rotated)!!)
        assertEquals(listOf(rotated),changed.notes.first().stickers)
        val previousRevision=changed.revisions.first{it.noteId==n.id&&it.note.stickers==draft.stickers}
        val restored=book.restoreRevision(changed,n.id,previousRevision.id)
        assertEquals(draft.stickers,restored.notes.first().stickers)
        val trashed=book.moveToTrash(restored,n.id)
        assertEquals(draft.stickers,trashed.deletedNotes.single().note.stickers)
        val recovered=book.restoreDeleted(trashed,n.id)
        assertEquals(draft.stickers,recovered.notes.first{it.id==n.id}.stickers)
        assertEquals(recovered,Notebook(path).snapshot())
    }

    @Test fun malformedOrDowngradedStickerFilesCannotOverwrite(){
        val path=temporary.root.toPath().resolve("book.json")
        val book=Notebook(path);val d=Draft(null,"","").addSticker(art())!!
        val saved=book.commitDraft(book.snapshot(),d)
        val validBytes=Files.readAllBytes(path)
        fun bad(mutate:(JSONObject)->Unit){
            val root=JSONObject(String(validBytes,Charsets.UTF_8));mutate(root)
            val bytes=root.toString().toByteArray();Files.write(path,bytes)
            reject{book.snapshot()}
            reject{book.commitDraft(saved,d.copy(title="No"))}
            assertArrayEquals(bytes,Files.readAllBytes(path))
        }
        bad{it.put("version",10)}
        bad{it.remove("stickerAssets")}
        bad{it.getJSONObject("stickerAssets").getJSONObject(d.stickers.single().art.sha256).put("pixelWidth",4)}
        bad{val extra=largePng();it.getJSONObject("stickerAssets").put(paperAssetSha256(extra),JSONObject().put("data",Base64.getEncoder().encodeToString(extra)).put("pixelWidth",256).put("pixelHeight",256))}
        bad{it.getJSONArray("notes").getJSONObject(0).put("stickerPlacements",JSONObject.NULL)}
        bad{it.getJSONArray("notes").getJSONObject(0).put("stickerPlacements",org.json.JSONArray())}
        bad{val row=it.getJSONArray("notes").getJSONObject(0);val items=row.getJSONArray("stickerPlacements");items.put(items.getJSONObject(0))}
        bad{it.getJSONArray("notes").getJSONObject(0).getJSONArray("stickerPlacements").getJSONObject(0).put("centerX",1.5)}
        bad{it.getJSONArray("notes").getJSONObject(0).getJSONArray("stickerPlacements").getJSONObject(0).getJSONObject("art").put("sha256","0".repeat(64))}
        Files.write(path,validBytes);assertEquals(saved,book.snapshot())
        val dp=temporary.root.toPath().resolve("draft.json");val store=DraftFileStore(dp)
        store.writeExpected(null,d)
        val old=JSONObject(String(Files.readAllBytes(dp),Charsets.UTF_8)).put("version",8).toString().toByteArray();Files.write(dp,old)
        reject{store.load()};reject{store.writeExpected(d,d.copy(title="No"))}
        assertArrayEquals(old,Files.readAllBytes(dp))
    }

    /** Actual RGBA8 PNG with a deliberately uncompressed complete zlib
     * payload, so repeated-history storage would be large without dedup. */
    private fun largePng():ByteArray {
        val width=256;val height=256
        val raw=java.io.ByteArrayOutputStream()
        for(y in 0 until height){
            raw.write(0)
            for(x in 0 until width){
                raw.write((x*13+y*7) and 255);raw.write((x*5+y*11) and 255)
                raw.write(x xor y);raw.write(if((x+y)%4==0)0 else 255)
            }
        }
        val data=raw.toByteArray();val z=java.io.ByteArrayOutputStream()
        z.write(0x78);z.write(1)
        var offset=0
        while(offset<data.size){
            val n=minOf(65535,data.size-offset);z.write(if(offset+n==data.size)1 else 0)
            z.write(n and 255);z.write(n ushr 8);val inv=n xor 65535;z.write(inv and 255);z.write(inv ushr 8)
            z.write(data,offset,n);offset+=n
        }
        val adler=java.util.zip.Adler32().apply{update(data)}.value.toInt()
        java.io.DataOutputStream(z).writeInt(adler)
        val out=java.io.ByteArrayOutputStream();val writer=java.io.DataOutputStream(out)
        writer.write(byteArrayOf(-119,80,78,71,13,10,26,10))
        fun chunk(type:String,bytes:ByteArray){
            val tag=type.toByteArray(Charsets.US_ASCII)
            writer.writeInt(bytes.size);writer.write(tag);writer.write(bytes)
            val crc=java.util.zip.CRC32().apply{update(tag);update(bytes)}.value
            writer.writeInt(crc.toInt())
        }
        val header=java.nio.ByteBuffer.allocate(13).putInt(width).putInt(height).put(byteArrayOf(8,6,0,0,0)).array()
        chunk("IHDR",header);chunk("IDAT",z.toByteArray());chunk("IEND",byteArrayOf())
        return out.toByteArray()
    }
    @Test fun realRepeatedHistoryDeduplicatesPortablePayloadWithoutLosingAnyRevision(){
        val path=temporary.root.toPath().resolve("history.json")
        val png=largePng();val a=NoteStickerArt.fromPng("fixture:large","Synthetic high entropy",png,256,256)
        assertTrue(png.size>250000)
        val placements=List(24){NoteStickerPlacement(UUID.randomUUID().toString(),a,.5,.5,.3,0.0)}
        val start=System.nanoTime();val book=Notebook(path)
        var snapshot=book.commitDraft(book.snapshot(),Draft(null,"Initial","",stickers=placements))
        repeat(8){n->
            val old=snapshot.notes.single()
            snapshot=book.commitDraft(snapshot,Draft(old,"Revision ${n+1}",old.body))
        }
        assertEquals(8,snapshot.revisions.size)
        val bytes=Files.readAllBytes(path);val root=JSONObject(String(bytes,Charsets.UTF_8))
        assertEquals(1,root.getJSONObject("stickerAssets").length())
        val persisted=root.getJSONObject("stickerAssets").getJSONObject(a.sha256)
        assertArrayEquals(png,Base64.getDecoder().decode(persisted.getString("data")))
        val live=root.getJSONArray("notes").getJSONObject(0).getJSONArray("stickerPlacements")
        assertFalse(live.getJSONObject(0).getJSONObject("art").has("data"))
        val expectedInline=(snapshot.revisions.size+1).toLong()*placements.size*a.data.length
        assertTrue("Dedup size ${bytes.size} vs ${expectedInline}",bytes.size<1_000_000&&expectedInline>64L*1024*1024)
        val reopened=Notebook(path).snapshot()
        assertEquals(snapshot,reopened)
        assertEquals(placements,reopened.notes.single().stickers)
        assertTrue(reopened.revisions.all{it.note.stickers==placements})
        assertArrayEquals(bytes,book.validatedExportBytes(snapshot))
        val trashed=book.moveToTrash(snapshot,snapshot.notes.single().id)
        assertEquals(1,JSONObject(String(Files.readAllBytes(path),Charsets.UTF_8)).getJSONObject("stickerAssets").length())
        assertEquals(placements,Notebook(path).snapshot().deletedNotes.single().note.stickers)
        val recovered=book.restoreDeleted(trashed,trashed.deletedNotes.single().id)
        assertEquals(placements,recovered.notes.single().stickers)
        assertEquals(8,recovered.revisions.size)
        println("PAPER_STICKER_DEDUP_HOST bytes=${bytes.size} uniquePNG=${png.size} inlineBase64Expected=${expectedInline} revisions=8 placements=24 durationMS=${(System.nanoTime()-start)/1000000}")
    }
}
