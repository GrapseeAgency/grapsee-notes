package com.grapsee.notes

import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Process
import android.provider.MediaStore
import android.util.Log
import androidx.core.content.FileProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest
import java.util.UUID

/** Real disposable Android provider bytes; not a user's Downloads or notes. */
@RunWith(AndroidJUnit4::class)
class PaperAttachmentCopyIntegrityNativeTest {
    private fun hash(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it.toInt() and 255)}
    @Test fun testActualPrivateSourceToAuthorizedMediaStoreDestinationWithTruncationAndExactReadback(){
        check(InstrumentationRegistry.getArguments().getString("paperAttachmentCopyDisposable")=="true")
        check(Build.HARDWARE in setOf("ranchu","goldfish")&&Build.VERSION.SDK_INT>=29)
        val context=InstrumentationRegistry.getInstrumentation().targetContext;val resolver=context.contentResolver
        val token=UUID.randomUUID().toString();val owned=mutableListOf<Uri>();var staged:File?=null;var privateTarget:File?=null;var mappedVerified=false
        val diagnostics=File(requireNotNull(context.getExternalFilesDir(null)),"paper-data-safety-native/attachment")
        check(!diagnostics.exists()&&diagnostics.mkdirs())
        val files=JSONObject();val evidence=JSONObject().put("schemaVersion",1).put("sdk",Build.VERSION.SDK_INT).put("hardware",Build.HARDWARE).put("pid",Process.myPid()).put("syntheticToken",token)
        fun keep(name:String,actual:ByteArray){
            val target=File(diagnostics,name);check(!target.exists());target.writeBytes(actual)
            val saved=target.readBytes();assertArrayEquals(actual,saved)
            files.put(name,JSONObject().put("byteCount",saved.size).put("sha256",hash(saved)))
        }
        fun create(name:String,bytes:ByteArray):Uri{
            val values=ContentValues().apply{put(MediaStore.MediaColumns.DISPLAY_NAME,"Grapsee-copy-$token-$name.bin")
                put(MediaStore.MediaColumns.MIME_TYPE,"application/octet-stream");put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS)}
            val uri=requireNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,values));owned.add(uri)
            requireNotNull(resolver.openOutputStream(uri,"wt")).use{it.write(bytes)};return uri
        }
        fun read(uri:Uri)=requireNotNull(resolver.openInputStream(uri)).use{it.readBytes()}
        fun removeOwned(uri:Uri):Boolean{
            val deleted=resolver.delete(uri,null,null)==1
            val absent=resolver.query(uri,arrayOf(MediaStore.MediaColumns._ID),null,null,null)?.use{it.count==0}==true
            return deleted&&absent
        }
        val bytes=ByteArray(319){(it*37).toByte()}
        try{
            val source=create("source",bytes);val destination=create("destination",ByteArray(900){8})
            assertNotEquals(source,destination)
            evidence.put("sourceUri",source.toString()).put("destinationUri",destination.toString())
            val sourceBefore=read(source);val destinationBefore=read(destination)
            assertArrayEquals(bytes,sourceBefore);assertArrayEquals(ByteArray(900){8},destinationBefore)
            keep("source-before.bin",sourceBefore);keep("destination-before.bin",destinationBefore)
            val attachment=NoteAttachment(UUID.randomUUID().toString(),"Synthetic source.bin","application/octet-stream",bytes.size.toLong(),source.toString(),sourceKind=NoteAttachmentKind.FILE)
            val digest=paperAttachmentDigest(requireNotNull(resolver.openInputStream(source)),attachment.size)
            assertEquals(hash(sourceBefore),digest)
            val ticket=PaperAttachmentCopyTicket(UUID.randomUUID().toString(),attachment,0,digest)
            staged=paperAttachmentCopyStage(context,ticket);val actual=requireNotNull(staged)
            val stagedBefore=actual.readBytes();assertArrayEquals(sourceBefore,stagedBefore);keep("staged-before.bin",stagedBefore)
            val copy=writePaperAttachmentCopy(context,ticket,actual,destination)
            assertEquals(PaperAttachmentCopyResult.VERIFIED,copy);evidence.put("copyVerified",copy==PaperAttachmentCopyResult.VERIFIED).put("sourceSHA256",digest)
            assertArrayEquals(bytes,read(destination));assertArrayEquals(bytes,read(source));assertArrayEquals(bytes,actual.readBytes())
            assertTrue(paperAttachmentSameDestination(context,source,source))
            assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,source)}
            evidence.put("directAliasRejected",true)
            // The app's actual private FileProvider may never be chosen as a
            // destructive copy destination, even for a different existing file.
            val dir=File(context.filesDir,"editor-media").apply{mkdirs()}
            privateTarget=File.createTempFile("paper-copy-private-$token",".bin",dir)
            val privateFile=requireNotNull(privateTarget);val privateBytes=byteArrayOf(7,8,9,10);privateFile.writeBytes(privateBytes)
            val privateUri=FileProvider.getUriForFile(context,context.packageName+".editorfiles",privateFile)
            evidence.put("privateUri",privateUri.toString());val privateBefore=read(privateUri);assertArrayEquals(privateBytes,privateBefore);keep("private-before.bin",privateBefore)
            assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,privateUri)}
            val privateAfter=read(privateUri);assertArrayEquals(privateBefore,privateAfter);assertArrayEquals(privateBefore,privateFile.readBytes());keep("private-after.bin",privateAfter)
            evidence.put("privateDestinationRejected",true)
            // Only report a mapped alias if the real platform returned one and
            // the caller may actually read its exact bytes without another grant.
            val mapped=runCatching{MediaStore.getDocumentUri(context,source)}.getOrNull()
            val mappedBytes=if(mapped!=null&&mapped!=source)runCatching{read(mapped)}.getOrNull()else null
            evidence.put("mappedUri",mapped?.toString()?:JSONObject.NULL)
            if(mappedBytes!=null){
                val alias=requireNotNull(mapped);assertArrayEquals(sourceBefore,mappedBytes);assertTrue(paperAttachmentSameDestination(context,source,alias))
                assertThrows(IllegalArgumentException::class.java){writePaperAttachmentCopy(context,ticket,actual,alias)}
                keep("mapped-alias.bin",mappedBytes);mappedVerified=true
            }
            evidence.put("mappedAlias",if(mappedVerified)"PASS"else"UNAVAILABLE")
            val sourceAfter=read(source);val destinationAfter=read(destination);val stagedAfter=actual.readBytes()
            assertArrayEquals(sourceBefore,sourceAfter);assertArrayEquals(sourceBefore,destinationAfter);assertArrayEquals(sourceBefore,stagedAfter)
            keep("source-after.bin",sourceAfter);keep("destination-after.bin",destinationAfter);keep("staged-after.bin",stagedAfter)
            evidence.put("files",files)
        }finally{
            val cleaned=mutableListOf<Boolean>();val cleanup=JSONObject()
            staged?.let{val ok=runCatching{it.delete()&&!it.exists()}.getOrDefault(false);cleaned.add(ok);cleanup.put("stagedDeleted",ok)}
            privateTarget?.let{val ok=runCatching{it.delete()&&!it.exists()}.getOrDefault(false);cleaned.add(ok);cleanup.put("privateDeleted",ok)}
            // Attempt every exact synthetic row cleanup even if one fails.
            for((index,uri) in owned.withIndex().toList().asReversed()){
                val ok=runCatching{removeOwned(uri)}.getOrDefault(false);cleaned.add(ok);cleanup.put(if(index==0)"sourceDeletedAndAbsent"else"destinationDeletedAndAbsent",ok)
            }
            assertTrue("All exact synthetic copy files must be cleaned up",cleaned.all{it});evidence.put("cleanup",cleanup)
        }
        assertEquals(2,owned.size);assertEquals(4,evidence.getJSONObject("cleanup").length())
        val receipt=File(diagnostics,"receipt.json");receipt.writeText(evidence.toString());val exact=receipt.readBytes()
        Log.i("PaperAttachmentCopyIntegrity","sdk=${Build.VERSION.SDK_INT} real-provider-truncated+readback+source+direct-alias+private-destination+cleanup=PASS mapped-alias=${if(mappedVerified)"PASS"else"UNAVAILABLE"} receiptSHA256=${hash(exact)}")
    }
}
