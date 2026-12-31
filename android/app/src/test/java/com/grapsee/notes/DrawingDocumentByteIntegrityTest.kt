package com.grapsee.notes

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DrawingDocumentByteIntegrityTest {
    @get:Rule val temporary=TemporaryFolder()
    private fun replaceTitle(bytes:ByteArray,replacement:ByteArray):ByteArray {
        val needle="EXACT_TEST_TITLE".toByteArray(Charsets.US_ASCII)
        val hits=(0..bytes.size-needle.size).filter{offset->needle.indices.all{bytes[offset+it]==needle[it]}}
        assertEquals(1,hits.size);val start=hits.single()
        return bytes.copyOfRange(0,start)+replacement+bytes.copyOfRange(start+needle.size,bytes.size)
    }
    private fun malformed(valid:ByteArray):List<ByteArray> = listOf(
        replaceTitle(valid,byteArrayOf(0xc3.toByte(),0x28)),
        replaceTitle(valid,"\\ud83d".toByteArray(Charsets.US_ASCII)),
        "{\"title\":\"Other title\",".toByteArray(Charsets.US_ASCII)+valid.copyOfRange(1,valid.size),
        "{\"t\\u0069tle\":\"Other title\",".toByteArray(Charsets.US_ASCII)+valid.copyOfRange(1,valid.size),
        valid+byteArrayOf(0),valid+byteArrayOf(0)+"{}".toByteArray(),valid+"{}".toByteArray())

    @Test fun validLegacyUnicodeEscapesAndExistingByteBudgetRemainCompatible(){
        val title="বসন্ত 🌊 \"a\" \\ path\n\u0000"
        val document=DrawingDocument(title=title)
        val valid=DrawingDocumentCodec.encode(document)
        val bytes=valid.toByteArray(Charsets.UTF_8)
        val escaped=valid.replace("🌊","\\ud83c\\udf0a")
        assertEquals(1,document.schemaVersion)
        assertEquals(document,DrawingDocumentCodec.decode(bytes))
        assertEquals(document,DrawingDocumentCodec.decode(escaped))
        assertEquals(valid,DrawingDocumentCodec.encode(DrawingDocumentCodec.decode(bytes)))
        val exactLimit=bytes+ByteArray(DrawingDocumentCodec.maximumBytes-bytes.size){32}
        assertEquals(document,DrawingDocumentCodec.decode(exactLimit))
        assertThrows(Exception::class.java){DrawingDocumentCodec.decode(exactLimit+byteArrayOf(32))}
    }

    @Test fun malformedOriginalBytesCannotReplaceAnActualUnsavedCanvasOrSavedSource(){
        val document=DrawingDocument(title="EXACT_TEST_TITLE")
        val original=drawingDocumentBytes(document)
        val source=NoteAttachment(document.id,drawingAttachmentName(document.title),drawingAttachmentMime,original.size.toLong(),"content://grapsee.test/strict-gdraw",sourceKind=NoteAttachmentKind.DRAWING)
        val path=temporary.root.toPath().resolve("notes.json")
        val book=Notebook(path)
        val saved=book.commitDraft(book.snapshot(),makeDrawingNoteDraft(document,source,null))
        val durable=Files.readAllBytes(path)
        val engine=DrawingEngine(document)
        assertTrue(engine.begin(DrawingPoint(.15,.3)));engine.append(DrawingPoint(.8,.6));assertTrue(engine.end())
        val unsaved=engine.document;assertTrue(engine.canUndo);assertFalse(engine.canRedo)
        val sourcePath=temporary.root.toPath().resolve("selected.gdraw")
        for(bad in malformed(original)){
            Files.write(sourcePath,bad);val exact=Files.readAllBytes(sourcePath).copyOf()
            // Same production decode-before-replacement sequence as both actual
            // import routes. No replacement can be staged from malformed bytes.
            assertThrows(Exception::class.java){engine.replaceDocument(DrawingDocumentCodec.decode(Files.readAllBytes(sourcePath)))}
            assertEquals(unsaved,engine.document);assertTrue(engine.canUndo);assertFalse(engine.canRedo)
            assertThrows(Exception::class.java){decodeDrawingNoteEngine(source.copy(size=bad.size.toLong()),Files.readAllBytes(sourcePath))}
            assertArrayEquals(exact,Files.readAllBytes(sourcePath));assertArrayEquals(durable,Files.readAllBytes(path))
            assertEquals(saved,Notebook(path).snapshot())
        }
        assertEquals(document,decodeDrawingNoteAttachment(saved.notes.single().attachments.single(),original))
        assertTrue(engine.undo());assertEquals(document,engine.document)
    }

    @Test fun malformedUtf16StringInputAndWriterFailWithoutReplacement(){
        val document=DrawingDocument(title="EXACT_TEST_TITLE")
        val source=DrawingDocumentCodec.encode(document)
        val invalid=source.replace("EXACT_TEST_TITLE","Broken\ud83d")
        assertThrows(Exception::class.java){DrawingDocumentCodec.decode(invalid)}
        assertThrows(Exception::class.java){DrawingDocumentCodec.encode(document.copy(title="Broken\ud83d"))}
        assertEquals(document,DrawingDocumentCodec.decode(source))
    }
}
