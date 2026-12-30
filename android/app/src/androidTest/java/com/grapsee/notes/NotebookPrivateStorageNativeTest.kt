package com.grapsee.notes

import android.os.Build
import android.os.SystemClock
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.nio.file.Files
import java.nio.file.Path
import java.util.Comparator
import java.util.UUID
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Actual target app private-file NIO and platform JSON on a disposable
 * official emulator. No production notebook, existing draft, device media,
 * network or permissions are touched. */
@RunWith(AndroidJUnit4::class)
class NotebookPrivateStorageNativeTest {
    private fun refusal(block:()->Unit){
        try{block();fail("Corrupt private file was accepted")}catch(_:Exception){}
    }

    @Test fun testActualPrivateStoreNoFollowRoundtripAndCorruptionRollback(){
        val instrument=InstrumentationRegistry.getInstrumentation()
        val parent=Files.createTempDirectory(instrument.targetContext.cacheDir.toPath(),"paper-storage-integrity-")
        try{
            val file=parent.resolve("notebook.json")
            val initial=Notebook(file)
            assertTrue(initial.snapshot().notes.isEmpty())
            assertFalse(Files.exists(file))
            val body="Synthetic বাংলা 🪴\n".repeat(35_000)
            val beginWrite=SystemClock.elapsedRealtime()
            val saved=initial.saveSnapshot(initial.snapshot(),null,"Local large Unicode",body)
            val writeMs=SystemClock.elapsedRealtime()-beginWrite
            val bytes=Files.readAllBytes(file)
            assertTrue(bytes.size>500_000)
            val beginRead=SystemClock.elapsedRealtime()
            val reopened=Notebook(file).snapshot()
            val readMs=SystemClock.elapsedRealtime()-beginRead
            assertEquals(saved,reopened)
            assertEquals(body,reopened.notes.single().body)
            assertArrayEquals(bytes,Notebook(file).validatedExportBytes(reopened))
            assertArrayEquals(bytes,Files.readAllBytes(file))

            // Raw NUL and real duplicate decoded key are corrupt input, not
            // equivalent to the previously validated saved notebook.
            val nul=bytes+byteArrayOf(0)+"{\"hidden\":\"synthetic\"}".toByteArray()
            Files.write(file,nul)
            refusal{Notebook(file).snapshot()}
            refusal{Notebook(file).saveSnapshot(saved,saved.notes.single().id,"No","Overwrite")}
            assertArrayEquals(nul,Files.readAllBytes(file))
            val duplicate="{\"vers\\u0069on\":6,".toByteArray()+bytes.copyOfRange(1,bytes.size)
            Files.write(file,duplicate)
            refusal{Notebook(file).snapshot()}
            refusal{Notebook(file).saveSnapshot(saved,saved.notes.single().id,"No","Overwrite")}
            assertArrayEquals(duplicate,Files.readAllBytes(file))

            // Restoring our own synthetic original is a test action only.
            Files.write(file,bytes)
            assertEquals(saved,Notebook(file).snapshot())
            val draftPath=parent.resolve("editor-draft.json")
            val draft=Draft(null,"Draft 🇧🇩","Keep actual text")
            DraftFileStore(draftPath).writeExpected(null,draft)
            assertEquals(draft,DraftFileStore(draftPath).load())
            val oldDraft=Files.readAllBytes(draftPath)
            refusal{DraftFileStore(draftPath).writeExpected(draft,draft.copy(title="bad "+0xd800.toChar()))}
            assertArrayEquals(oldDraft,Files.readAllBytes(draftPath))

            val token=UUID.randomUUID().toString()
            val marker=parent.resolve("$token.json")
            val absent:Path=parent.resolve("absent.json")
            Files.createSymbolicLink(marker,absent)
            val queue=PaperScanQueue(UUID.randomUUID().toString(),token)
            val scans=PaperScanQueueFileStore(parent.toFile()){false}
            refusal{scans.load(token)}
            refusal{scans.saveExpected(null,queue)}
            assertTrue(Files.isSymbolicLink(marker))
            assertEquals(absent,Files.readSymbolicLink(marker))
            assertFalse(Files.exists(absent))

            val proof="actual-sdk=${Build.VERSION.SDK_INT} notebook-bytes=${bytes.size} write-ms=$writeMs read-ms=$readMs exact-roundtrip+export+corruption-rollback+draft+symlink=PASS"
            Log.i("PaperStorageIntegrity",proof)
        }finally{
            // This exact unique runner-owned parent only, no link following.
            Files.walk(parent).use{paths->paths.sorted(Comparator.reverseOrder()).forEach{Files.deleteIfExists(it)}}
        }
    }
}
