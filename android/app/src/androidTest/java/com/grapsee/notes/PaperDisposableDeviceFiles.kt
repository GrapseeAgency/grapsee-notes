package com.grapsee.notes

import android.app.UiAutomation
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.system.Os
import android.system.OsConstants
import android.system.StructPollfd
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.platform.app.InstrumentationRegistry
import java.io.ByteArrayOutputStream

/** Explicit synthetic disposable API35 downloads only. UiAutomation's
 * string command is direct argv (Runtime.exec), NOT a shell script. No
 * quoted path, conditional, glob, redirect, or arbitrary command allowed. */
internal class PaperDisposableDeviceFile private constructor(
    val name:String,private val automation:UiAutomation,private val checkpoint:(String)->Unit
){
    internal data class StatIdentity(val kind:String,val device:Long,val inode:Long,val bytes:Long)
    internal data class StatResult(val identity:StatIdentity?,val explicitlyMissing:Boolean)
    companion object {
        private val uuid="[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
        private val accepted=Regex("(?:GrapseePaperC-$uuid-copy[.]png|Grapsee-notebook-qa-$uuid[.]json|GrapseePaperMP4-$uuid[.]mp4|GrapseePaperPNG-$uuid[.]png)")
        internal fun validName(value:String)=accepted.matches(value)
        private const val downloadDirectory="/sdcard/Download"
        // Toybox stat uses lstat by default (so an unexpected symlink is
        // never a regular file), and %F/%d/%i/%s are its real file type,
        // device, inode and length fields. A missing path is an explicit
        // exact path-specific ENOENT diagnostic, never merely empty stdout.
        internal fun classifyStat(path:String,stdout:String,stderr:String):StatResult?{
            val out=stdout.trimEnd('\r','\n');val err=stderr.trimEnd('\r','\n')
            if(out.isEmpty() && err in setOf("stat: '$path': No such file or directory","stat: $path: No such file or directory"))
                return StatResult(null,true)
            if(err.isNotEmpty())return null
            val parts=out.split(',');if(parts.size!=4)return null
            val kind=parts[0];if(kind !in setOf("directory","regular file"))return null
            val device=parts[1].toLongOrNull()?.takeIf{it>=0}?:return null
            val inode=parts[2].toLongOrNull()?.takeIf{it>0}?:return null
            val bytes=parts[3].toLongOrNull()?.takeIf{it>=0}?:return null
            return StatResult(StatIdentity(kind,device,inode,bytes),false)
        }
        fun begin(name:String,checkpoint:(String)->Unit={}):PaperDisposableDeviceFile{
            require(InstrumentationRegistry.getArguments().getString("paperDisposableAvd")=="true")
            require(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
            require(validName(name)){"Only exact unique synthetic test download names are allowed"}
            val result=PaperDisposableDeviceFile(name,InstrumentationRegistry.getInstrumentation().uiAutomation,checkpoint)
            result.assertAbsent()
            return result
        }
    }
    private val path="$downloadDirectory/$name"
    private var verifiedReadIdentity:StatIdentity?=null
    private data class DeviceOutput(val stdout:ByteArray,val stderr:ByteArray)
    /** Read stdout AND stderr using public API34+ pipe descriptors and
     * bounded poll, avoiding indefinite readBytes on a failed command. */
    private fun execute(command:String,maxBytes:Int):DeviceOutput{
        checkpoint("before actual direct device command: "+command.substringBefore(' '))
        val descriptors=automation.executeShellCommandRwe(command)
        require(descriptors.size==3)
        try{
            descriptors[1].close()
            val results=arrayOf(ByteArrayOutputStream(),ByteArrayOutputStream())
            val poll=arrayOf(descriptors[0],descriptors[2]).map{p->StructPollfd().apply{
                fd=p.fileDescriptor;events=(OsConstants.POLLIN or OsConstants.POLLHUP).toShort()
            }}.toTypedArray()
            val live=booleanArrayOf(true,true);val buffer=ByteArray(32*1024)
            val deadline=SystemClock.uptimeMillis()+20000
            while(live.any{it}){
                val remaining=deadline-SystemClock.uptimeMillis()
                require(remaining>0){"Actual device command output timed out"}
                val indices=live.indices.filter{live[it]}
                val ready=indices.map{poll[it]}.toTypedArray()
                Os.poll(ready,minOf(remaining,250L).toInt())
                for(i in indices){
                    val flags=poll[i].revents.toInt()
                    require(flags and (OsConstants.POLLERR or OsConstants.POLLNVAL)==0){"Actual device pipe failed"}
                    if(flags and (OsConstants.POLLIN or OsConstants.POLLHUP)==0)continue
                    val read=Os.read(poll[i].fd,buffer,0,buffer.size)
                    if(read==0){live[i]=false;continue}
                    val limit=if(i==0)maxBytes else 16*1024
                    require(read>0&&results[i].size()+read<=limit){"Actual device output exceeds its bounded size"}
                    results[i].write(buffer,0,read)
                }
            }
            val out=results[0].toByteArray();val err=results[1].toByteArray()
            checkpoint("actual direct device command returned: "+command.substringBefore(' ')+" stdoutBytes=${out.size} stderrBytes=${err.size}")
            return DeviceOutput(out,err)
        }finally{descriptors.forEach{runCatching{it.close()}}}
    }
    private fun stat(exactPath:String):StatResult{
        require(exactPath==downloadDirectory||exactPath==path)
        val actual=execute("stat -c %F,%d,%i,%s $exactPath",1024)
        val stdout=actual.stdout.decodeToString();val stderr=actual.stderr.decodeToString()
        // Only the directory and allowlisted synthetic UUID path are ever
        // queried; retain their actual bounded diagnostics, never list user
        // files or log the content of exported files.
        checkpoint("actual stat path=$exactPath stdout=${stdout.take(500).trimEnd()} stderr=${stderr.take(500).trimEnd()}")
        return checkNotNull(classifyStat(exactPath,stdout,stderr)){"Actual native stat result not verified for $exactPath"}
    }
    private fun verifyDownloadDirectory(){
        check(stat(downloadDirectory).identity?.kind=="directory"){"Actual native Downloads directory not verified"}
    }
    fun assertAbsent(){
        verifyDownloadDirectory()
        check(stat(path).explicitlyMissing){"Unique disposable destination already exists"}
    }
    /** Actual OS-owned visible filename, including provider variants that
     * hide the extension. The subsequent byte read requires exact full name. */
    fun renamePicker(defaultName:String){
        val packages=setOf("com.google.android.documentsui","com.android.documentsui")
        fun editable():List<AccessibilityNodeInfo>{
            val root=automation.rootInActiveWindow ?: return emptyList()
            if(root.packageName?.toString() !in packages)return emptyList()
            val queue=java.util.ArrayDeque<AccessibilityNodeInfo>();queue.add(root);val found=mutableListOf<AccessibilityNodeInfo>()
            while(queue.isNotEmpty()){
                val n=queue.removeFirst()
                if(n.isEditable&&n.isEnabled&&n.isVisibleToUser)found+=n
                for(i in 0 until n.childCount)n.getChild(i)?.let(queue::addLast)
            }
            return found
        }
        val end=SystemClock.uptimeMillis()+20000;var actual:String?=null
        val extensionless=defaultName.substringBeforeLast('.')
        while(SystemClock.uptimeMillis()<end&&actual==null){
            val shown=editable().filter{it.text?.toString() in setOf(defaultName,extensionless)}.singleOrNull()
            if(shown!=null){
                val requested=if(shown.text?.toString()==extensionless)name.substringBeforeLast('.')else name
                val args=Bundle().apply{putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,requested)}
                if(shown.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,args))actual=requested
            }
            if(actual==null)SystemClock.sleep(120)
        }
        val expected=checkNotNull(actual){"Actual native selected filename field missing or rejected"}
        val confirm=SystemClock.uptimeMillis()+8000
        while(SystemClock.uptimeMillis()<confirm){
            if(editable().count{it.text?.toString()==expected}==1){
                checkpoint("actual DocumentsUI unique filename verified: $expected");return
            }
            SystemClock.sleep(100)
        }
        error("Actual native filename field did not retain chosen name")
    }
    fun read():ByteArray{
        verifyDownloadDirectory()
        val before=checkNotNull(stat(path).identity){"Exact native selected output not found"}
        check(before.kind=="regular file"&&before.bytes in 1..64L*1024*1024){"Actual selected output is not a bounded nonempty regular file"}
        val actual=execute("cat $path",64*1024*1024)
        check(actual.stderr.isEmpty()){"Actual read failed: "+actual.stderr.decodeToString().take(500)}
        val bytes=actual.stdout
        check(bytes.size.toLong()==before.bytes && stat(path).identity==before){"Actual selected file length or identity changed during read"}
        verifiedReadIdentity=before
        checkpoint("actual exact selected output read: ${bytes.size} bytes, device=${before.device} inode=${before.inode}")
        return bytes
    }
    /** The unique actual filename was proved absent before use. Never
     * remove a different or preexisting device path. An already read file
     * must still have the exact verified identity before cleanup. */
    fun cleanup(){
        verifyDownloadDirectory()
        val current=stat(path)
        if(!current.explicitlyMissing){
            val identity=checkNotNull(current.identity)
            check(identity.kind=="regular file")
            check(verifiedReadIdentity==null||verifiedReadIdentity==identity){"Actual selected file identity changed before cleanup; not removing"}
            val removal=execute("rm -f -- $path",1024)
            check(removal.stdout.isEmpty()&&removal.stderr.isEmpty()){"Actual disposable file cleanup failed: "+removal.stderr.decodeToString().take(500)}
        }
        assertAbsent()
    }
}
