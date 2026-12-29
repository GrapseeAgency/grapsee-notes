package com.grapsee.notes

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DrawingNotesBridgeTest {
    @get:Rule val tmp=TemporaryFolder()
    private val path get()=tmp.root.toPath().resolve("notes.json")
    private fun attachment(doc:DrawingDocument, version:Int):Pair<NoteAttachment,ByteArray>{
        val bytes=drawingDocumentBytes(doc)
        return NoteAttachment(doc.id,drawingAttachmentName(doc.title),drawingAttachmentMime,bytes.size.toLong(),"content://grapsee.test/drawing-$version") to bytes
    }
    @Test fun actualDrawingNoteCreatesOneIdentityAndReopensEditableDocument(){
        val notebook=Notebook(path)
        val blank=DrawingDocument()
        val (source,bytes)=attachment(blank,1)
        val initial=notebook.snapshot()
        val draft=makeDrawingNoteDraft(blank,source,null)
        val first=notebook.commitDraft(initial,draft)
        assertEquals(1,first.notes.size)
        assertEquals(blank.id,first.notes.single().id)
        assertEquals(listOf(source),first.notes.single().attachments)
        assertEquals(blank,decodeDrawingNoteAttachment(notebook.snapshot().notes.single().attachments.single(),bytes))
        val durable=Files.readAllBytes(path)
        assertEquals(first,notebook.commitDraft(initial,draft))
        assertArrayEquals(durable,Files.readAllBytes(path))
    }

    @Test fun actualEditedDrawingUpdatesOnlyItsAttachmentAndKeepsSurroundingNote(){
        val notebook=Notebook(path)
        val document=DrawingDocument()
        val (source,bytes)=attachment(document,1)
        val first=notebook.commitDraft(notebook.snapshot(),makeDrawingNoteDraft(document,source,null))
        assertEquals(document,decodeDrawingNoteAttachment(source,bytes))
        val other=NoteAttachment("other-file","Reference.txt","text/plain",4,"content://grapsee.test/other")
        val withMetadata=notebook.updateNoteMetadata(first,document.id,pinned=true,favorite=true,attachments=listOf(source,other))
        val withWriting=notebook.saveSnapshot(withMetadata,document.id,"Original note","Actual private writing",folderId="personal")
        val original=withWriting.notes.single()
        val renamed=document.copy(title="Updated drawing")
        val (nextSource,nextBytes)=attachment(renamed,2)
        val edited=makeDrawingNoteDraft(renamed,nextSource,original,document.title)
        val next=notebook.commitDraft(withWriting,edited)
        val saved=notebook.snapshot().notes.single()
        assertEquals(next.notes.single(),saved)
        assertEquals(original.id,saved.id)
        assertEquals("Original note",saved.title)
        assertEquals("Updated drawing.gdraw",saved.attachments[0].name)
        assertEquals("Actual private writing",saved.body)
        assertEquals("personal",saved.folderId)
        assertTrue(saved.pinned&&saved.favorite)
        assertEquals(listOf(nextSource,other),saved.attachments)
        assertEquals(renamed,decodeDrawingNoteAttachment(nextSource,nextBytes))
        assertThrows(IllegalArgumentException::class.java){makeDrawingNoteDraft(renamed,nextSource,original.copy(attachments=listOf(other)))}
        assertThrows(IllegalArgumentException::class.java){decodeDrawingNoteAttachment(nextSource.copy(id=java.util.UUID.randomUUID().toString()),nextBytes)}
        val changed=notebook.updateNoteMetadata(next,saved.id,favorite=false)
        val durable=Files.readAllBytes(path)
        assertThrows(NotebookChanged::class.java){notebook.commitDraft(next,makeDrawingNoteDraft(renamed,nextSource,saved))}
        assertEquals(changed,notebook.snapshot())
        assertArrayEquals(durable,Files.readAllBytes(path))
    }

    @Test fun standaloneDrawingRenameMirrorsOnlyAnUntouchedNoteTitle(){
        val notebook=Notebook(path)
        val doc=DrawingDocument()
        val (firstSource,_)=attachment(doc,1)
        val first=notebook.commitDraft(notebook.snapshot(),makeDrawingNoteDraft(doc,firstSource,null))
        val renamed=doc.copy(title="Illustration Study")
        val (source,bytes)=attachment(renamed,2)
        val second=notebook.commitDraft(first,makeDrawingNoteDraft(renamed,source,first.notes.single(),doc.title))
        assertEquals(doc.id,second.notes.single().id)
        assertEquals("Illustration Study",second.notes.single().title)
        assertEquals("Illustration Study.gdraw",second.notes.single().attachments.single().name)
        assertEquals(renamed,decodeDrawingNoteAttachment(source,bytes))
    }

    @Test fun drawingFromFolderRemainsInActualFolderAcrossSaveReopenAndSubsequentEdit(){
        val book=Notebook(path)
        val origin=book.snapshot().folders.single{it.id=="work"}
        val engine=DrawingEngine()
        assertTrue(engine.begin(DrawingPoint(.2,.2)));engine.append(DrawingPoint(.7,.7));assertTrue(engine.end())
        val actual=engine.document;assertTrue(actual.activeLayer.objects.isNotEmpty())
        val (source,bytes)=attachment(actual,1)
        val first=book.commitDraft(book.snapshot(),makeDrawingNoteDraft(actual,source,null,initialFolderId=origin.id))
        val saved=Notebook(path).snapshot().notes.single()
        assertEquals(origin.id,saved.folderId)
        assertEquals(actual,decodeDrawingNoteAttachment(saved.attachments.single(),bytes))
        val edited=actual.copy(title="Actual edited drawing")
        val (nextSource,nextBytes)=attachment(edited,2)
        val next=book.commitDraft(first,makeDrawingNoteDraft(edited,nextSource,saved,actual.title,initialFolderId="personal"))
        assertEquals(origin.id,next.notes.single().folderId)
        assertEquals(edited,decodeDrawingNoteAttachment(next.notes.single().attachments.single(),nextBytes))
        val global=DrawingDocument();val (globalSource,_)=attachment(global,3)
        val both=book.commitDraft(next,makeDrawingNoteDraft(global,globalSource,null))
        assertNull(both.notes.single{it.id==global.id}.folderId)
        val globalSaved=both.notes.single{it.id==global.id}
        assertNull(makeDrawingNoteDraft(global,globalSource,globalSaved,global.title,initialFolderId=origin.id).folderId)
    }
    @Test fun deletedCreationFolderRejectsActualSaveWithoutSilentlyMovingOrChangingData(){
        val book=Notebook(path)
        val initial=book.snapshot()
        val engine=DrawingEngine();assertTrue(engine.begin(DrawingPoint(.1,.2)));engine.append(DrawingPoint(.4,.6));assertTrue(engine.end())
        val actual=engine.document;val (source,bytes)=attachment(actual,1)
        val pending=makeDrawingNoteDraft(actual,source,null,initialFolderId="work")
        assertTrue(drawingOriginFolderAvailable("work",initial.folders))
        val removed=book.deleteEmptyFolder(initial,"work")
        val durable=Files.readAllBytes(path)
        assertFalse(drawingOriginFolderAvailable("work",removed.folders))
        assertTrue(drawingOriginFolderAvailable(null,removed.folders))
        assertThrows(NotebookChanged::class.java){book.commitDraft(initial,pending)}
        assertThrows(IllegalArgumentException::class.java){book.commitDraft(removed,pending)}
        assertEquals(removed,Notebook(path).snapshot())
        assertArrayEquals(durable,Files.readAllBytes(path))
        assertEquals("work",pending.folderId)
        assertEquals(actual,engine.document)
        assertEquals(actual,decodeDrawingNoteAttachment(source,bytes))
    }

    @Test fun largeActualSavedDrawingConstructsEditableEngineOnWorkerWithoutChangingItsSource(){
        val layers=(0 until 4).map{index->DrawingLayer(name="Synthetic layer $index",objects=(0 until 1800).map{i->
            DrawingObject(kind="stroke",toolId="pencil.graphite",points=listOf(DrawingPoint(((i%100)+.5)/100.0,((i/100)+.5)/100.0)))
        })}
        val frame=DrawingFrame(layers=layers)
        val actual=DrawingDocument(frames=listOf(frame),activeFrameId=frame.id,activeLayerId=layers.first().id)
        val (source,bytes)=attachment(actual,1)
        val original=bytes.copyOf();val caller=Thread.currentThread()
        val worker=java.util.concurrent.Executors.newSingleThreadExecutor()
        try{
            val engine=worker.submit<DrawingEngine>{
                assertNotSame(caller,Thread.currentThread())
                checkNotNull(decodeDrawingNoteEngine(source,bytes))
            }.get(30,java.util.concurrent.TimeUnit.SECONDS)
            assertEquals(actual,engine.document)
            assertEquals(7200,engine.document.frames.sumOf{it.layers.sumOf{it.objects.size}})
            assertArrayEquals(original,bytes)
            assertTrue(engine.begin(DrawingPoint(.3,.3)));engine.append(DrawingPoint(.6,.6));assertTrue(engine.end())
            assertTrue(engine.canUndo)
            assertEquals(7201,engine.document.frames.sumOf{it.layers.sumOf{it.objects.size}})
            assertTrue(engine.undo());assertEquals(actual,engine.document)
        }finally{worker.shutdownNow()}
    }

    @Test fun nonDrawingAttachmentsNeverDecodeAndCorruptBytesFailClosed(){
        val doc=DrawingDocument()
        val (source,bytes)=attachment(doc,1)
        assertNull(decodeDrawingNoteAttachment(source.copy(mime="text/plain"),bytes))
        assertThrows(Exception::class.java){decodeDrawingNoteAttachment(source,ByteArray(bytes.size){0})}
        assertTrue(drawingAttachmentName("a/b\\c").endsWith(".gdraw"))
    }
    @Test fun actualDrawingReplacementRetainsOriginalAttachmentTimestampAndSource(){
        val doc=DrawingDocument()
        val first=attachment(doc,1).first.copy(addedAt=1_800_000_000_000L,sourceKind=NoteAttachmentKind.DRAWING)
        val b=Notebook(path);val initial=b.commitDraft(b.snapshot(),makeDrawingNoteDraft(doc,first,null))
        val renamed=doc.copy(title="Actual edit")
        val nextSource=attachment(renamed,2).first.copy(addedAt=1_900_000_000_000L,sourceKind=NoteAttachmentKind.DRAWING)
        val next=b.commitDraft(initial,makeDrawingNoteDraft(renamed,nextSource,initial.notes.single(),doc.title))
        val saved=next.notes.single().attachments.single()
        assertEquals(nextSource.copy(addedAt=first.addedAt,sourceKind=first.sourceKind),saved)
        assertEquals(next,Notebook(path).snapshot())
    }

}
