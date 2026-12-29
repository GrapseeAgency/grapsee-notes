package com.grapsee.notes

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.io.InputStream
import java.nio.file.NoSuchFileException
import java.security.MessageDigest
import java.util.UUID

internal const val PAPER_NOTEBOOK_EXPORT_NAME="Grapsee-notebook.json"

internal enum class PaperNotebookExportPhase { IDLE, PREPARING, READY, PICKER_OPEN, WRITING }
internal data class PaperNotebookExportState(
    val phase:PaperNotebookExportPhase=PaperNotebookExportPhase.IDLE,
    val token:String?=null,
    val message:String?=null,
    val verifiedBytes:Int?=null,
    val verifiedSha256:String?=null
)

internal fun paperNotebookSha256(bytes:ByteArray):String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it.toInt() and 255)}

/** Read back the actual chosen destination, rejecting any short, changed or
 * extra bytes. Never write, delete or repair a provider file here. */
internal fun verifyPaperNotebookExport(input:InputStream,expectedSize:Int,expectedSha256:String):Boolean{
    require(expectedSize in 1..MAX_PAPER_NOTEBOOK_EXPORT_BYTES&&expectedSha256.matches(Regex("[0-9a-f]{64}")))
    return input.use{source->
        val digest=MessageDigest.getInstance("SHA-256");val buffer=ByteArray(32768);var count=0
        while(true){
            val n=source.read(buffer)
            if(n<0)break
            if(n==0||n>expectedSize-count)return@use false
            count+=n;digest.update(buffer,0,n)
        }
        count==expectedSize&&digest.digest().joinToString(""){"%02x".format(it.toInt() and 255)}==expectedSha256
    }
}

/** The ViewModel owns one bounded immutable snapshot until the user returns
 * from the actual Android document picker. A configuration change retains
 * it in memory; process death loses it and an old picker result fails closed.
 * No storage permission, network operation, backup restore, or external
 * deletion can originate from this controller. */
internal class PaperNotebookExportController(
    private val context:Context,private val notebook:Notebook,private val scope:CoroutineScope
){
    private class Payload(val token:String,val bytes:ByteArray,val sha256:String)
    private var payload:Payload?=null
    private var prepareJob:Job?=null
    private var pickerLease:String?=null
    var state by mutableStateOf(PaperNotebookExportState());private set

    fun prepare(expected:NotebookSnapshot):Boolean{
        if(state.phase!=PaperNotebookExportPhase.IDLE||pickerLease!=null)return false
        val token=UUID.randomUUID().toString()
        state=PaperNotebookExportState(PaperNotebookExportPhase.PREPARING,token)
        prepareJob=scope.launch{
            try{
                val prepared=withContext(Dispatchers.IO){
                    val bytes=notebook.validatedExportBytes(expected)
                    Payload(token,bytes,paperNotebookSha256(bytes))
                }
                if(state.token==token&&state.phase==PaperNotebookExportPhase.PREPARING){
                    payload=prepared;state=PaperNotebookExportState(PaperNotebookExportPhase.READY,token)
                }
            }catch(e:CancellationException){throw e}
            catch(e:Exception){
                if(state.token==token){
                    payload=null
                    state=PaperNotebookExportState(message=when(e){
                        is NoSuchFileException->"No saved notebook file exists yet. Save a note or folder first."
                        is NotebookChanged->"The saved notebook changed. Review it and export again."
                        else->"Couldn't read a complete, validated notebook file within the 64 MB export limit. The original is unchanged."
                    })
                }
            }
        }
        return true
    }

    fun claimPicker(token:String):Boolean{
        if(state.phase!=PaperNotebookExportPhase.READY||state.token!=token||payload?.token!=token||pickerLease!=null)return false
        pickerLease=token
        state=PaperNotebookExportState(PaperNotebookExportPhase.PICKER_OPEN,token)
        return true
    }

    fun pickerFailed(token:String){
        if(pickerLease!=token)return
        pickerLease=null;payload=null
        state=PaperNotebookExportState(message="The Android file picker could not be opened. No copy was written.")
    }

    /** A popped route invalidates any uncommitted copy. Keep an outstanding
     * picker lease until its actual result returns, so it cannot target a
     * later export request. Once a destination is selected, finish the
     * authorized write rather than interrupting it mid-file. */
    fun cancelUnwritten(){
        if(state.phase==PaperNotebookExportPhase.IDLE||state.phase==PaperNotebookExportPhase.WRITING)return
        prepareJob?.cancel();prepareJob=null;payload=null
        val lease=pickerLease
        state=if(lease==null)PaperNotebookExportState(message="Export canceled. No copy was written.")
            else PaperNotebookExportState(PaperNotebookExportPhase.PICKER_OPEN,lease,"Export canceled. Close the file picker.")
    }

    fun destination(token:String?,uri:Uri?,callerIsCurrent:Boolean){
        val lease=pickerLease
        // A restored OS result without a live lease after process death is
        // not permitted to copy today's notebook into yesterday's selection.
        if(lease==null){
            if(token!=null&&state.phase==PaperNotebookExportPhase.IDLE)state=PaperNotebookExportState(
                message=if(uri==null)"Export canceled."else"Export was interrupted. No notebook bytes were written; the selected file may be empty.")
            return
        }
        if(token!=lease)return
        pickerLease=null
        val exact=payload;payload=null
        if(uri==null){
            state=PaperNotebookExportState(message="Export canceled. No copy was written.");return
        }
        val authority=uri.authority
        if(!callerIsCurrent||exact==null||exact.token!=lease||state.token!=lease||
            uri.scheme!=ContentResolver.SCHEME_CONTENT||authority.isNullOrBlank()||
            authority==context.packageName||authority.startsWith(context.packageName+".")){
            state=PaperNotebookExportState(message="Export was interrupted or the chosen destination is unavailable. No notebook bytes were written; the selected file may be empty.");return
        }
        state=PaperNotebookExportState(PaperNotebookExportPhase.WRITING,lease)
        scope.launch{
            var completeWrite=false
            try{
                val verified=withContext(Dispatchers.IO){
                    val output=context.contentResolver.openOutputStream(uri,"wt")?:throw IOException("Destination unavailable")
                    output.use{it.write(exact.bytes)}
                    completeWrite=true
                    val input=context.contentResolver.openInputStream(uri)?:throw IOException("Readback unavailable")
                    verifyPaperNotebookExport(input,exact.bytes.size,exact.sha256)
                }
                state=if(verified)PaperNotebookExportState(message="Notebook copy saved and verified.",
                    verifiedBytes=exact.bytes.size,verifiedSha256=exact.sha256)
                else PaperNotebookExportState(message="The selected copy was written, but its exact bytes could not be verified. Check the destination. Your original notebook is unchanged.")
            }catch(e:CancellationException){throw e}
            catch(_:Exception){
                state=PaperNotebookExportState(message=if(completeWrite)
                    "The selected copy was written, but readback verification was unavailable. Check the destination. Your original notebook is unchanged."
                    else "Couldn't write a complete copy. The selected file may be incomplete. Your original notebook is unchanged.")
            }
        }
    }
}
