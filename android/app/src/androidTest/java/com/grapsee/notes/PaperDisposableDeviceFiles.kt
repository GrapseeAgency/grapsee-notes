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
    companion object {
        private val uuid="[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
        private val accepted=Regex("(?:GrapseePaperC-$uuid-copy[.]png|Grapsee-notebook-qa-$uuid[.]json|GrapseePaperMP4-$uuid[.]mp4)")
        internal fun validName(value:String)=accepted.matches(value)
        fun begin(name:String,checkpoint:(String)->Unit={}):PaperDisposableDeviceFile{
            require(InstrumentationRegistry.getArguments().getString("paperDisposableAvd")=="true")
            require(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
            require(validName(name)){"Only exact unique synthetic test download names are allowed"}
            val result=PaperDisposableDeviceFile(name,InstrumentationRegistry.getInstrumentation().uiAutomation,checkpoint)
            result.assertAbsent()
            return result
        }
    }
    private val path="/sdcard/Download/$name"
    /** Read stdout AND stderr using public API34+ pipe descriptors and
     * bounded poll, avoiding indefinite readBytes on a failed command. */
    private fun execute(command:String,maxBytes:Int):ByteArray{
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
            val err=results[1].toByteArray()
            check(err.isEmpty()){"Actual device command failed: "+err.decodeToString().take(500)}
            checkpoint("actual direct device command returned: "+command.substringBefore(' '))
            return results[0].toByteArray()
        }finally{descriptors.forEach{runCatching{it.close()}}}
    }
    private fun names():List<String>{
        val actual=execute("ls -1a /sdcard/Download",1024*1024).decodeToString().lineSequence().filter{it.isNotEmpty()}.toList()
        check("." in actual&&".." in actual){"Actual native Downloads directory listing not verified"}
        return actual
    }
    fun assertAbsent(){check(names().none{it==name}){"Unique disposable destination already exists"}}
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
        check(names().count{it==name}==1){"Exact native selected output not found"}
        val kind=execute("stat -c %F $path",1024).decodeToString().trim()
        check(kind=="regular file"){"Actual selected output is not a regular file: $kind"}
        val bytes=execute("cat $path",64*1024*1024)
        check(bytes.isNotEmpty()){"Actual native output is empty"}
        checkpoint("actual exact selected output read: ${bytes.size} bytes")
        return bytes
    }
    /** The unique actual filename was proved absent before use. Never
     * remove a different or preexisting device path. */
    fun cleanup(){
        if(names().any{it==name}){
            check(execute("stat -c %F $path",1024).decodeToString().trim()=="regular file")
            check(execute("rm -f -- $path",1024).isEmpty())
        }
        assertAbsent()
    }
}
