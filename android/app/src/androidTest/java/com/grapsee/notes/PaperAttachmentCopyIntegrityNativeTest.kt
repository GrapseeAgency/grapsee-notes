package com.grapsee.notes

import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import androidx.core.content.FileProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID

/** Real disposable Android provider bytes; not a user's Downloads or notes. */
@RunWith(AndroidJUnit4::class)
class PaperAttachmentCopyIntegrityNativeTest {
    @Test fun testActualPrivateSourceToAuthorizedMediaStoreDestinationWithTruncationAndExactReadback(){
        check(InstrumentationRegistry.getArguments().getString("paperAttachmentCopyDisposable")=="true")
        check(Build.HARDWARE in setOf("ranchu","goldfish")&&Build.VERSION.SDK_INT>=29)
        val context=InstrumentationRegistry.getInstrumentation().targetContext;val resolver=context.contentResolver
        val token=UUID.randomUUID().toString();val owned=mutableListOf<Uri>();var staged:File?=null;var privateTarget:File?=null;var mappedVerified=false
        fun create(name:String,bytes:ByteArray):Uri{
            val values=ContentValues().apply{put(MediaStore.MediaColumns.DISPLAY_NAME,"Grapsee-copy-$token-$name.bin")
                put(MediaStore.MediaColumns.MIME_TYPE,"application/octet-stream");put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS)}
            val uri=requireNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,values));owned.add(uri)
            requireNotNull(resolver.openOutputStream(uri,"wt")).use{it.write(bytes)};return uri
        }
        fun read(uri:Uri)=requireNotNull(resolver.openInputStream(uri)).use{it.readBytes()}
        val bytes=ByteArray(319){(it*37).toByte()}
        try{
            val source=create("source",bytes);val destination=create("destination",ByteArray(900){8})
            val attachment=NoteAttachment(UUID.randomUUID().toString(),"Synthetic source.bin","application/octet-stream",bytes.size.toLong(),source.toString(),sourceKind=NoteAttachmentKind.FILE)
            val digest=paperAttachmentDigest(requireNotNull(resolver.openInputStream(source)),attachment.size)
            val ticket=PaperAttachmentCopyTicket(UUID.randomUUID().toString(),attachment,0,digest)
            staged=paperAttachmentCopyStage(context,ticket);val actual=requireNotNull(staged)
            assertEquals(PaperAttachmentCopyResult.VERIFIED,writePaperAttachmentCopy(context,ticket,actual,destination))
            assertArrayEquals(bytes,read(destination));assertArrayEquals(bytes,read(source));assertArrayEquals(bytes,actual.readBytes())
            assertTrue(paperAttachmentSameDestination(context,source,source))
            assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,source)}
            // The app's actual private FileProvider may never be chosen as a
            // destructive copy destination, even for a different existing file.
            val dir=File(context.filesDir,"editor-media").apply{mkdirs()}
            privateTarget=File.createTempFile("paper-copy-private-$token",".bin",dir)
            val privateFile=requireNotNull(privateTarget);val privateBytes=byteArrayOf(7,8,9,10);privateFile.writeBytes(privateBytes)
            val privateUri=FileProvider.getUriForFile(context,context.packageName+".editorfiles",privateFile)
            assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,privateUri)}
            assertArrayEquals(privateBytes,privateFile.readBytes())
            // Only report a mapped alias if the real platform returned one and
            // the caller may actually read its exact bytes without another grant.
            val mapped=runCatching{MediaStore.getDocumentUri(context,source)}.getOrNull()
            val mappedReadable=mapped!=null&&mapped!=source&&runCatching{read(mapped).contentEquals(bytes)}.getOrDefault(false)
            if(mappedReadable){
                val alias=requireNotNull(mapped);assertTrue(paperAttachmentSameDestination(context,source,alias))
                assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,alias)}
                mappedVerified=true
            }
            assertArrayEquals(bytes,read(source));assertArrayEquals(bytes,read(destination))
        }finally{
            val cleaned=mutableListOf<Boolean>()
            staged?.let{cleaned.add(runCatching{it.delete()}.getOrDefault(false))}
            privateTarget?.let{cleaned.add(runCatching{it.delete()}.getOrDefault(false))}
            // Attempt every exact synthetic row cleanup even if one fails.
            for(uri in owned.asReversed())cleaned.add(runCatching{resolver.delete(uri,null,null)==1}.getOrDefault(false))
            assertTrue("All exact synthetic copy files must be cleaned up",cleaned.all{it})
        }
        Log.i("PaperAttachmentCopyIntegrity","sdk=${Build.VERSION.SDK_INT} real-provider-truncated+readback+source+direct-alias+private-destination+cleanup=PASS mapped-alias=${if(mappedVerified)"PASS"else"UNAVAILABLE"}")
    }
}
