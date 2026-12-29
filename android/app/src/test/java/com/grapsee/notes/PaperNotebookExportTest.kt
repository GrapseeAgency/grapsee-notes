package com.grapsee.notes

import java.io.ByteArrayInputStream
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperNotebookExportTest {
    @get:Rule val folder=TemporaryFolder()
    @Test fun exactSavedBytesAreValidatedWithoutMutatingOriginalOrSidecars(){
        val path=folder.root.toPath().resolve("notes-v1.json")
        val book=Notebook(path,now={1234L})
        val before=book.snapshot()
        assertThrows(java.nio.file.NoSuchFileException::class.java){book.validatedExportBytes(before)}
        val saved=book.saveSnapshot(before,null,"Real private note","Actual written content")
        val exact=Files.readAllBytes(path)
        val sidecar=folder.root.toPath().resolve("paper-templates-v1.json")
        val sidecarBytes="Separate private template".toByteArray()
        Files.write(sidecar,sidecarBytes)
        assertArrayEquals(exact,book.validatedExportBytes(saved))
        assertArrayEquals(exact,Files.readAllBytes(path))
        assertArrayEquals(sidecarBytes,Files.readAllBytes(sidecar))
        assertEquals(saved,book.snapshot())
        assertThrows(InvalidNotebook::class.java){book.validatedExportBytes(saved,exact.size-1)}
        assertThrows(NotebookChanged::class.java){book.validatedExportBytes(before)}
        val newer=book.saveSnapshot(saved,null,"Newer note","Never substitute this for captured copy")
        assertThrows(NotebookChanged::class.java){book.validatedExportBytes(saved)}
        assertArrayEquals(Files.readAllBytes(path),book.validatedExportBytes(newer))
    }
    @Test fun exactLegacyFileRepresentationIsNotReserializedAndUnknownSchemaFailsClosed(){
        val path=folder.root.toPath().resolve("notes-v1.json")
        val actual="""  { "version":1, "notes":[{"id":"00000000-0000-4000-8000-000000000001","title":"Legacy","body":"Real note","updatedAt":1}] }  """.toByteArray()
        Files.write(path,actual)
        val book=Notebook(path)
        assertArrayEquals(actual,book.validatedExportBytes(book.snapshot()))
        val invalid="""{"version":999,"notes":[]}""".toByteArray()
        val old=book.snapshot()
        Files.write(path,invalid,StandardOpenOption.TRUNCATE_EXISTING)
        assertThrows(InvalidNotebook::class.java){book.validatedExportBytes(old)}
        assertArrayEquals(invalid,Files.readAllBytes(path))
    }
    @Test fun actualDigestReadbackRejectsChangedTruncatedAndTrailingBytes(){
        val bytes="Actual selected notebook bytes".toByteArray()
        val digest=paperNotebookSha256(bytes)
        assertTrue(verifyPaperNotebookExport(ByteArrayInputStream(bytes),bytes.size,digest))
        assertFalse(verifyPaperNotebookExport(ByteArrayInputStream(bytes.copyOf().apply{this[1]=0}),bytes.size,digest))
        assertFalse(verifyPaperNotebookExport(ByteArrayInputStream(bytes.copyOf(bytes.size-1)),bytes.size,digest))
        assertFalse(verifyPaperNotebookExport(ByteArrayInputStream(bytes+0.toByte()),bytes.size,digest))
    }
}
