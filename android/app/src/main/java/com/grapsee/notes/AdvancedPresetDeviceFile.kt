package com.grapsee.notes

import java.io.File
import java.util.UUID
import java.security.MessageDigest
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** One private, atomic library file. Check the opened revision again inside the
 * write lock; an old dialog must never overwrite an intervening edit. No URI,
 * network account, cloud or automatic cross-drawing state is retained. */
internal class AdvancedPresetDeviceFile(private val file:File){
    data class Snapshot(val revision:String,val library:AdvancedStudioPresetLibrary?,val problem:String?=null)
    private fun readUnsafe():Snapshot{
        if(!file.exists())return Snapshot(ABSENT,AdvancedStudioPresetLibrary.empty)
        require(file.isFile){"The device library is not a regular file."}
        val limit=AdvancedStudioPresetLibrary.MAX_BYTES
        if(file.length()>limit)return Snapshot("oversized:${file.length()}:${file.lastModified()}",null,"The saved library exceeds its size limit.")
        val data=file.inputStream().use{it.readBytesBounded(limit)}
        val digest=MessageDigest.getInstance("SHA-256").digest(data).joinToString(""){b->"%02x".format(java.util.Locale.ROOT,b.toInt() and 255)}
        return try{Snapshot(digest,AdvancedStudioPresetLibrary.decode(data))}
        catch(e:Exception){Snapshot(digest,null,e.message?:"The saved library is unreadable.")}
    }
    fun read():Snapshot=synchronized(lock){readUnsafe()}
    fun change(revision:String,operation:(AdvancedStudioPresetLibrary?)->AdvancedStudioPresetLibrary):Snapshot=synchronized(lock){
        val before=readUnsafe();require(before.revision==revision){"The device library changed. Refresh before retrying."}
        val after=operation(before.library)
        if(after==before.library)return before
        val data=after.encoded();require(data.size in 1..AdvancedStudioPresetLibrary.MAX_BYTES){"Device library is too large."}
        val parent=requireNotNull(file.parentFile);check(parent.isDirectory||parent.mkdirs()){"Cannot open private preset storage."}
        val tmp=File(parent,".library-"+UUID.randomUUID()+".tmp")
        try{
            tmp.outputStream().use{out->out.write(data);out.fd.sync()}
            // Same private filesystem; reject a provider that cannot overwrite atomically.
            Files.move(tmp.toPath(),file.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)
        }finally{if(tmp.exists())tmp.delete()}
        readUnsafe()
    }
    fun clear(revision:String):Snapshot=synchronized(lock){
        val current=readUnsafe();require(current.revision==revision){"The device library changed. Refresh before clearing."}
        if(file.exists())Files.delete(file.toPath());readUnsafe()
    }
    companion object{private val lock=Any();const val ABSENT="missing"}
}
