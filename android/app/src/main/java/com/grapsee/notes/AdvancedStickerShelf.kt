package com.grapsee.notes
import java.io.File
import java.util.UUID

/** App-private, offline portable assets. Public names never become filenames. Each
 * installed sticker is a single atomic directory move; unfinished staging is hidden. */
internal class AdvancedStickerShelf(private val root:File){
    data class Entry(val id:String,val name:String)
    private fun entries():List<File> = root.listFiles()?.filter{it.isDirectory&&runCatching{UUID.fromString(it.name).toString()==it.name}.getOrDefault(false)}.orEmpty()
    fun list():List<Entry> = entries().sortedByDescending{it.lastModified()}.mapNotNull{dir->
        val f=File(dir,"name");if(!f.isFile||f.length()>512L||!File(dir,"artwork").isFile)null
        else Entry(dir.name,f.readText(Charsets.UTF_8)) }
    private fun dir(id:String):File{require(runCatching{UUID.fromString(id).toString()==id}.getOrDefault(false)){"Unknown sticker."};return File(root,id)}
    fun load(id:String):AdvancedSticker=File(dir(id),"artwork").inputStream().use{AdvancedSticker.decode(it.readBytesBounded(MAX_FILE))}
    fun add(sticker:AdvancedSticker):Entry = synchronized(lock){
        val bytes=sticker.encode()
        require(bytes.size in 1..MAX_FILE){"Sticker exceeds the editable shelf limit."}
        require(root.isDirectory||root.mkdirs()){"Cannot open the sticker shelf."}
        val existing=entries()
        require(existing.size<48&&existing.sumOf{File(it,"artwork").length()}+bytes.size<=64L*1024*1024){"The shelf is full. Export and remove a sticker first."}
        val id=UUID.randomUUID().toString();val tmp=File(root,".pending-"+id);check(tmp.mkdir())
        try{File(tmp,"name").writeText(sticker.name,Charsets.UTF_8);File(tmp,"artwork").outputStream().use{it.write(bytes);it.fd.sync()}
            check(tmp.renameTo(dir(id))){"Could not install sticker."};Entry(id,sticker.name)
        }finally{if(tmp.exists())tmp.deleteRecursively()}
    }
    fun remove(id:String):Boolean = synchronized(lock){val f=dir(id);if(!f.isDirectory)false else f.deleteRecursively()}
    companion object{const val MAX_FILE=AdvancedSticker.maximumBytes;private val lock=Any()}
}
