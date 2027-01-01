package com.grapsee.notes

import android.content.Context
import android.os.StatFs
import java.io.DataInputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardOpenOption.CREATE_NEW
import java.nio.file.StandardOpenOption.WRITE
import java.nio.file.attribute.BasicFileAttributes
import java.util.Locale
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

object PaperAssetPackLimits {
    const val entries=512
    const val bytes=128*1024*1024
    const val manifestBytes=2*1024*1024
}

data class PaperAssetEntry(val id:String,val title:String,val category:String,val roles:Set<String>,
    val sourceSHA256:String,val sourceName:String,val sha256:String,val width:Int,val height:Int,val byteCount:Int) {
    val isValid:Boolean get()=id.matches(Regex("[a-z0-9][a-z0-9:_-]{0,127}")) &&
        validAssetText(title,120) && category.matches(Regex("[a-z0-9][a-z0-9-]{0,63}")) &&
        roles.isNotEmpty()&&roles.all{it in setOf("sticker","folder","cover")} &&
        sourceSHA256.matches(Regex("[0-9a-f]{64}"))&&validAssetText(sourceName,240)&&sha256.matches(Regex("[0-9a-f]{64}")) &&
        if("sticker" in roles) width in 1..NoteStickerLimits.dimension && height in 1..NoteStickerLimits.dimension &&
            byteCount in 45..NoteStickerLimits.imageBytes
        else width in 1..768&&height in 1..768&&byteCount in 45..2*1024*1024
    fun matches(query:String):Boolean {
        val q=query.trim().lowercase(Locale.ROOT)
        return q.isEmpty() || listOf(title,category,sourceName,id).any{it.lowercase(Locale.ROOT).contains(q)}
    }
}
private fun validAssetText(value:String,max:Int)=value.isNotBlank()&&value.length<=max&&
    !value.any{it.isISOControl()}&&wellFormedStickerText(value)
private fun packId(value:String)=value.matches(Regex("[a-z0-9][a-z0-9-]{0,63}"))
data class PaperAssetPackStatus(val id:String,val title:String,val entryCount:Int,val byteCount:Long,
    val manifestSha256:String?,val bundled:Boolean,val installed:Boolean,val problem:String?=null)
data class PaperAssetCatalogSnapshot(val items:List<PaperAssetEntry>,val packs:List<PaperAssetPackStatus>,val searchHints:PaperSearchHints=PaperSearchHints.empty){
    private val prepared:PaperSearchIndex by lazy{PaperSearchIndex(items,searchHints)}
    fun search(query:String="",role:String?=null,category:String?=null):List<PaperAssetEntry> =
        if(query.isBlank())items.filter{(role==null||role in it.roles)&&(category==null||category==it.category)}
        else prepared.find(query,role,category)
}
private data class AssetPackManifest(val id:String,val title:String,val entries:List<PaperAssetEntry>,val digest:String){
    val byteCount:Long get()=entries.sumOf{it.byteCount.toLong()}
    fun status(bundled:Boolean)=PaperAssetPackStatus(id,title,entries.size,byteCount,digest,bundled,true)
}
private fun assetManifest(bytes:ByteArray):AssetPackManifest {
    if(bytes.size !in 1..PaperAssetPackLimits.manifestBytes)throw IOException("Invalid asset pack manifest.")
    val o=strictLocalJsonObject(bytes)
    fun exact(o:JSONObject,fields:Set<String>){if(o.keys().asSequence().toSet()!=fields)throw IOException("Unknown asset pack fields.")}
    fun str(o:JSONObject,k:String)=o.get(k) as? String?:throw IOException("Invalid asset pack text.")
    fun num(o:JSONObject,k:String)=o.get(k) as? Int?:throw IOException("Invalid asset pack number.")
    exact(o,setOf("format","version","packId","title","entries"))
    if(str(o,"format")!="grapsee-paper-asset-catalog"||num(o,"version")!=1)throw IOException("Unsupported asset pack format.")
    val id=str(o,"packId");val title=str(o,"title")
    if(!packId(id)||!validAssetText(title,120))throw IOException("Invalid asset pack identity.")
    val rows=o.get("entries") as? JSONArray?:throw IOException("Invalid asset catalog.")
    if(rows.length() !in 1..PaperAssetPackLimits.entries)throw IOException("Asset pack item limit exceeded.")
    val entries=List(rows.length()){i->
        val row=rows.get(i) as? JSONObject?:throw IOException("Invalid asset entry.")
        exact(row,setOf("id","title","category","roles","sourceSHA256","sourceName","sha256","width","height","byteCount"))
        val roleRows=row.get("roles") as? JSONArray?:throw IOException("Invalid asset roles.")
        val roles=List(roleRows.length()){n->roleRows.get(n) as? String?:throw IOException("Invalid asset role.")}
        if(roles.distinct().size!=roles.size)throw IOException("Duplicate asset role.")
        PaperAssetEntry(str(row,"id"),str(row,"title"),str(row,"category"),roles.toSet(),str(row,"sourceSHA256"),str(row,"sourceName"),
            str(row,"sha256"),num(row,"width"),num(row,"height"),num(row,"byteCount")).also{
            if(!it.isValid)throw IOException("Invalid asset entry.")
        }
    }
    if(entries.map{it.id}.distinct().size!=entries.size||entries.sumOf{it.byteCount.toLong()}>PaperAssetPackLimits.bytes)
        throw IOException("Asset pack has duplicate IDs or exceeds its byte budget.")
    return AssetPackManifest(id,title,entries,paperAssetSha256(bytes))
}
private fun readAssetBytes(input:InputStream,size:Int):ByteArray {
    val result=ByteArray(size);var offset=0
    while(offset<size){val n=input.read(result,offset,size-offset);if(n<=0)throw IOException("Incomplete asset pack payload.");offset+=n}
    return result
}
private fun readSmallAssetStream(input:InputStream,max:Int):ByteArray {
    val out=java.io.ByteArrayOutputStream();val buffer=ByteArray(16384)
    while(true){
        val n=input.read(buffer);if(n<0)break
        if(n==0 || out.size()+n>max)throw IOException("Asset manifest exceeds its budget.")
        out.write(buffer,0,n)
    }
    return out.toByteArray()
}
private fun exactAssetBytes(entry:PaperAssetEntry,bytes:ByteArray):Boolean =
    bytes.size==entry.byteCount&&paperAssetSha256(bytes)==entry.sha256&&validPaperAlphaPng(bytes,entry.width,entry.height)
private fun ownedDirectory(path:Path):Boolean =
    runCatching{Files.readAttributes(path,BasicFileAttributes::class.java,NOFOLLOW_LINKS).isDirectory}.getOrDefault(false)
private fun writeNewAsset(path:Path,bytes:ByteArray) {
    FileChannel.open(path,CREATE_NEW,WRITE).use{channel->
        val buffer=ByteBuffer.wrap(bytes)
        while(buffer.hasRemaining())if(channel.write(buffer)<=0)throw IOException("Could not write asset.")
        channel.force(true)
    }
}

/** Fixed diagnostic phases only; never record art identity or user content. */
internal enum class PaperAssetPackInstallPhase {
    MAGIC, MANIFEST_LENGTH, MANIFEST_BYTES, MANIFEST_VALIDATION, CURRENT_CATALOG,
    STORAGE_PREPARATION, STORAGE_ROOT_READY, STORAGE_CLEANUP_COMPLETE, STORAGE_AVAILABLE_BYTES,
    STORAGE_SPACE_VALIDATED, STAGING_DIRECTORY, PAYLOAD_READ, PAYLOAD_VALIDATION,
    PAYLOAD_WRITE, TRAILING_BYTES, MANIFEST_WRITE, ATOMIC_COMMIT, COMMITTED, STAGING_CLEANUP
}

/** Actual local catalog, separate from user notes. Bundle bytes and exact
 * installed manifests describe the art. Optional packs never hold references
 * needed by saved notes: selections copy validated immutable PNG bytes. */
class PaperAssetCatalogStore(
    private val root:Path,
    private val bundledManifest:ByteArray,
    private val bundledOpen:(String)->InputStream,
    private val availableManifest:ByteArray?=null,
    private val searchHints:PaperSearchHints=PaperSearchHints.empty,
    private val usableBytes:(Path)->Long={Files.getFileStore(it).usableSpace},
    private val delivered:PaperIntegratedArt?=null
) {
    constructor(root:Path,bundledManifest:ByteArray,bundledOpen:(String)->InputStream,availableManifest:ByteArray?,usableBytes:(Path)->Long):this(root,bundledManifest,bundledOpen,availableManifest,PaperSearchHints.empty,usableBytes)
    private data class Location(val entry:PaperAssetEntry,val pack:Path?,val wire:PaperIntegratedArt.Wire?=null,val offset:Long=0)
    private data class Index(val snapshot:PaperAssetCatalogSnapshot,val locations:Map<String,List<Location>>)
    private var index:Index?=null
    private val starter=assetManifest(bundledManifest).also{require(it.id=="starter")}
    private data class DeliveredPack(val manifest:AssetPackManifest,val wire:PaperIntegratedArt.Wire,val start:Long)
    private val deliveredPacks by lazy { delivered?.wires("compatibility").orEmpty().mapNotNull{wire->runCatching{
        val (raw,start)=wire.header(magic,PaperAssetPackLimits.manifestBytes);val manifest=assetManifest(raw)
        require(wire.spec.filename==manifest.id+".gpaperpack"&&manifest.entries.size==wire.spec.entries&&start+manifest.byteCount==wire.spec.bytes)
        DeliveredPack(manifest,wire,start)
    }.getOrNull()} }
    internal fun missingDeliveryPacks():Int=delivered?.missing("compatibility",deliveredPacks.size)?:0
    private fun ensureRoot(){
        if(Files.exists(root,NOFOLLOW_LINKS)){if(!ownedDirectory(root))throw IOException("Asset storage is unreadable.")}
        else{Files.createDirectories(root);if(!ownedDirectory(root))throw IOException("Asset storage is unreadable.")}
    }
    private fun readAvailable():List<PaperAssetPackStatus> {
        val bytes=availableManifest?:return emptyList()
        if(bytes.size !in 1..PaperAssetPackLimits.manifestBytes)throw IOException("Invalid available asset list.")
        val root=strictLocalJsonObject(bytes)
        if(root.keys().asSequence().toSet()!=setOf("format","version","packs") ||
            root.get("format")!="grapsee-paper-available-packs" || root.get("version")!=1)throw IOException("Invalid available asset list.")
        val arr=root.get("packs") as? JSONArray?:throw IOException("Invalid available asset list.")
        val statuses=List(arr.length()){i->
            val o=arr.get(i) as? JSONObject?:throw IOException("Invalid available pack.")
            if(o.keys().asSequence().toSet()!=setOf("packId","title","entryCount","byteCount","manifestSha256"))throw IOException("Invalid available pack.")
            val id=o.get("packId") as? String?:throw IOException("Invalid available pack.")
            val title=o.get("title") as? String?:throw IOException("Invalid available pack.")
            val count=o.get("entryCount") as? Int?:throw IOException("Invalid available pack.")
            val size=o.get("byteCount") as? Int?:throw IOException("Invalid available pack.")
            val hash=o.get("manifestSha256") as? String?:throw IOException("Invalid available pack.")
            if(!packId(id)||id=="starter"||!validAssetText(title,120)||count !in 1..PaperAssetPackLimits.entries||
                size !in 1..PaperAssetPackLimits.bytes||!hash.matches(Regex("[0-9a-f]{64}")))throw IOException("Invalid available pack.")
            PaperAssetPackStatus(id,title,count,size.toLong(),hash,false,false)
        }
        if(statuses.map{it.id}.distinct().size!=statuses.size)throw IOException("Duplicate available pack.")
        return statuses
    }
    private fun scan():Index {
        val available=readAvailable()
        val knownById=available.associateBy{it.id}
        val locations=linkedMapOf<String,MutableList<Location>>()
        val statuses=linkedMapOf(starter.id to starter.status(true))
        fun append(m:AssetPackManifest,dir:Path?){
            for(e in m.entries){
                val prior=locations[e.id]?.firstOrNull()
                if(prior!=null&&prior.entry!=e)throw IOException("Conflicting asset identity: ${e.id}")
            }
            m.entries.forEach{locations.getOrPut(it.id){mutableListOf()}.add(Location(it,dir))}
        }
        append(starter,null)
        for(p in deliveredPacks){
            val known=knownById[p.manifest.id];require(known?.manifestSha256==p.manifest.digest)
            var at=p.start
            for(e in p.manifest.entries){
                val list=locations.getOrPut(e.id){mutableListOf()}
                require(list.firstOrNull()?.entry?.let{it==e}!=false)
                list.add(Location(e,null,p.wire,at));at+=e.byteCount
            }
            statuses[p.manifest.id]=p.manifest.status(true)
        }
        // Read-only snapshot never creates or rewrites user directories.
        if(Files.exists(root,NOFOLLOW_LINKS)){
            if(!ownedDirectory(root))throw IOException("Asset storage is unreadable.")
            Files.newDirectoryStream(root,"pack-*").use{dirs->dirs.toList().sortedBy{it.fileName.toString()}.forEach{dir->
                val id=dir.fileName.toString().removePrefix("pack-")
                if(!packId(id)||id=="starter")throw IOException("Invalid installed pack path.")
                if(statuses[id]?.bundled==true)return@forEach
                var digest:String?=null
                try{
                    if(!ownedDirectory(dir)||!ownedDirectory(dir.resolve("art")))throw IOException("Installed asset folder is unreadable.")
                    val raw=readLocalRegularFile(dir.resolve("manifest.json"),PaperAssetPackLimits.manifestBytes)?:throw IOException("Installed asset manifest is missing.")
                    digest=paperAssetSha256(raw);val m=assetManifest(raw)
                    if(m.id!=id)throw IOException("Installed pack identity changed.")
                    for(e in m.entries){
                        val attrs=Files.readAttributes(dir.resolve("art").resolve(e.sha256+".png"),BasicFileAttributes::class.java,NOFOLLOW_LINKS)
                        if(!attrs.isRegularFile||attrs.size()!=e.byteCount.toLong())throw IOException("Installed art is incomplete.")
                    }
                    val installed=m.status(false)
                    val known=knownById[id]
                    if(known!=null&&known.manifestSha256!=m.digest){
                        // An earlier unlisted local pack may now collide with
                        // a verified available ID. Keep its bytes for explicit
                        // review/removal, never authorize its art as current.
                        statuses[id]=installed.copy(problem="Installed local pack differs from the verified collection. Remove it to install the verified pack.")
                    }else{
                        append(m,dir);statuses[id]=installed
                    }
                }catch(e:Exception){
                    statuses[id]=PaperAssetPackStatus(id,id,0,0,digest,false,true,e.message?:"Installed pack needs repair.")
                }
            }}
        }
        available.forEach{known->if(known.id !in statuses)statuses[known.id]=known}
        val items=locations.values.map{it.first().entry}
        return Index(PaperAssetCatalogSnapshot(items,statuses.values.toList(),searchHints),locations)
    }
    fun snapshot():PaperAssetCatalogSnapshot=synchronized(lock){scan().also{index=it}.snapshot}
    /** Load only the chosen asset, verify actual bytes on read, never decode
     * the entire catalog to display a search result. */
    fun load(entry:PaperAssetEntry):ByteArray=synchronized(lock){
        val list=(index?:scan().also{index=it}).locations[entry.id].orEmpty().filter{it.entry==entry}
        for(loc in list){
            val bytes=runCatching{
                if(loc.wire!=null)loc.wire.leaf(loc.offset,entry.byteCount,entry.sha256)
                else if(loc.pack==null)bundledOpen(entry.sha256+".png").use{src->
                    readAssetBytes(src,entry.byteCount).also{if(src.read()!=-1)throw IOException("Unexpected asset bytes.")}
                }
                else{
                    if(!ownedDirectory(loc.pack)||!ownedDirectory(loc.pack.resolve("art")))throw IOException("Asset pack was changed.")
                    readLocalRegularFile(loc.pack.resolve("art").resolve(entry.sha256+".png"),entry.byteCount)?:throw IOException("Missing asset.")
                }
            }.getOrNull()
            if(bytes!=null&&exactAssetBytes(entry,bytes))return@synchronized bytes
        }
        throw IOException("Selected artwork is unavailable or changed.")
    }
    /** Deliberate Apply re-reads exact current installed manifests under
     * the same lock used by install/remove. Lazy preview decoding may reuse
     * the index; an old picker may not authorize an obsolete role/entry. */
    fun loadSticker(entry:PaperAssetEntry):NoteStickerArt=synchronized(lock){
        require("sticker" in entry.roles)
        index=scan()
        NoteStickerArt.fromPng(entry.id,entry.title,load(entry),entry.width,entry.height)
    }
    fun loadCover(entry:PaperAssetEntry):CustomNoteCover=synchronized(lock){
        require("folder" in entry.roles||"cover" in entry.roles)
        index=scan()
        CustomNoteCover.fromPng(load(entry),entry.width,entry.height)
    }

    /** .gpaperpack wire format: fixed magic, u32 big-endian bounded manifest
     * size, exact UTF-8 manifest, ordered PNG payloads. No executable URLs,
     * archive member paths, extraction path names, or network. */
    fun install(input:InputStream):PaperAssetPackStatus=installActual(input,null)
    internal fun installWithNativeDiagnostic(input:InputStream,trace:(PaperAssetPackInstallPhase)->Unit):PaperAssetPackStatus=
        installActual(input,trace)
    private fun installActual(input:InputStream,trace:((PaperAssetPackInstallPhase)->Unit)?):PaperAssetPackStatus=synchronized(lock){
        fun mark(phase:PaperAssetPackInstallPhase){if(trace!=null)runCatching{trace(phase)}}
        val source=DataInputStream(input)
        mark(PaperAssetPackInstallPhase.MAGIC)
        if(!readAssetBytes(source,magic.size).contentEquals(magic))throw IOException("Not a Grapsee Paper asset pack.")
        mark(PaperAssetPackInstallPhase.MANIFEST_LENGTH)
        val n=source.readInt()
        if(n !in 1..PaperAssetPackLimits.manifestBytes)throw IOException("Asset pack manifest exceeds its budget.")
        mark(PaperAssetPackInstallPhase.MANIFEST_BYTES)
        val raw=readAssetBytes(source,n)
        mark(PaperAssetPackInstallPhase.MANIFEST_VALIDATION)
        val m=assetManifest(raw)
        if(m.id=="starter")throw IOException("The bundled collection cannot be replaced.")
        mark(PaperAssetPackInstallPhase.CURRENT_CATALOG)
        val before=scan()
        if(before.snapshot.packs.any{it.installed&&it.problem!=null})throw IOException("An installed pack needs repair before another can be installed.")
        val prior=before.snapshot.packs.firstOrNull{it.id==m.id}
        if(prior?.installed==true)throw IOException("This asset pack is already installed.")
        if(prior!=null&&prior.manifestSha256!=m.digest)throw IOException("This pack does not match the known manifest.")
        for(e in m.entries)if(before.locations[e.id]?.firstOrNull()?.entry?.let{it!=e}==true)throw IOException("Conflicting asset identity: ${e.id}")
        mark(PaperAssetPackInstallPhase.STORAGE_PREPARATION)
        ensureRoot()
        mark(PaperAssetPackInstallPhase.STORAGE_ROOT_READY)
        cleanupInterruptedWrites()
        mark(PaperAssetPackInstallPhase.STORAGE_CLEANUP_COMPLETE)
        mark(PaperAssetPackInstallPhase.STORAGE_AVAILABLE_BYTES)
        if(usableBytes(root)<m.byteCount+raw.size+65536L)throw IOException("Not enough local storage for this asset pack.")
        mark(PaperAssetPackInstallPhase.STORAGE_SPACE_VALIDATED)
        val stage=root.resolve(".stage-"+UUID.randomUUID().toString())
        val destination=root.resolve("pack-"+m.id)
        mark(PaperAssetPackInstallPhase.STAGING_DIRECTORY)
        Files.createDirectory(stage)
        try{
            val art=stage.resolve("art");Files.createDirectory(art)
            for(e in m.entries){
                mark(PaperAssetPackInstallPhase.PAYLOAD_READ)
                val exact=readAssetBytes(source,e.byteCount)
                mark(PaperAssetPackInstallPhase.PAYLOAD_VALIDATION)
                if(!exactAssetBytes(e,exact))throw IOException("Artwork bytes do not match the manifest.")
                mark(PaperAssetPackInstallPhase.PAYLOAD_WRITE)
                val path=art.resolve(e.sha256+".png")
                if(Files.exists(path,NOFOLLOW_LINKS)){
                    val previous=readLocalRegularFile(path,e.byteCount)?:throw IOException("Missing staged image.")
                    if(!previous.contentEquals(exact))throw IOException("Conflicting asset content digest.")
                }else writeNewAsset(path,exact)
            }
            mark(PaperAssetPackInstallPhase.TRAILING_BYTES)
            if(source.read()!=-1)throw IOException("Unexpected trailing asset pack bytes.")
            mark(PaperAssetPackInstallPhase.MANIFEST_WRITE)
            writeNewAsset(stage.resolve("manifest.json"),raw)
            mark(PaperAssetPackInstallPhase.ATOMIC_COMMIT)
            if(Files.exists(destination,NOFOLLOW_LINKS))throw IOException("Asset pack appeared during installation.")
            Files.move(stage,destination,ATOMIC_MOVE)
            index=null
            mark(PaperAssetPackInstallPhase.COMMITTED)
            return@synchronized m.status(false)
        }finally{
            if(Files.exists(stage,NOFOLLOW_LINKS)){
                mark(PaperAssetPackInstallPhase.STAGING_CLEANUP)
                try{deleteOwnedPackDirectory(stage)}catch(e:Exception){throw IOException("Pack was not installed; temporary local cleanup did not finish.",e)}
            }
        }
    }

    /** Only an explicitly selected current, non-bundled pack may be removed.
     * Atomic catalog removal precedes local deletion; notes are never touched. */
    fun remove(expected:PaperAssetPackStatus):Boolean=synchronized(lock){
        if(expected.bundled||!expected.installed||!packId(expected.id)||expected.id=="starter")return@synchronized false
        val actual=scan().snapshot.packs.singleOrNull{it.id==expected.id}
        if(actual!=expected)return@synchronized false
        val old=root.resolve("pack-"+expected.id)
        if(!ownedDirectory(old))throw IOException("Cannot safely remove this pack.")
        cleanupInterruptedWrites()
        val removed=root.resolve(".removed-"+UUID.randomUUID().toString())
        Files.move(old,removed,ATOMIC_MOVE)
        index=null
        // A failed cleanup is reported, not mistaken for a successful freed space claim.
        try{deleteOwnedPackDirectory(removed)}catch(e:Exception){throw IOException("Pack removed from the catalog, but local file cleanup did not finish.",e)}
        return@synchronized true
    }
    /** Only exact private store-created staging/tombstone UUID directories;
     * called during explicit install/remove under the shared lock, never a
     * read-only catalog snapshot or note open. Never follow a symlink. */
    private fun cleanupInterruptedWrites(){
        try{
            Files.newDirectoryStream(root).use{paths->paths.forEach{dir->
                val name=dir.fileName.toString()
                val suffix=when{ name.startsWith(".stage-")->name.removePrefix(".stage-")
                    name.startsWith(".removed-")->name.removePrefix(".removed-");else->null}
                if(suffix!=null&&runCatching{UUID.fromString(suffix).toString()==suffix}.getOrDefault(false)&&ownedDirectory(dir))
                    deleteOwnedPackDirectory(dir)
            }}
        }catch(e:Exception){throw IOException("Could not clean up an earlier interrupted asset pack.",e)}
    }
    private fun deleteOwnedPackDirectory(dir:Path){
        // walk does not follow symbolic links. The exact temporary directory
        // is created/renamed by this invocation, never a caller-supplied path.
        if(!ownedDirectory(dir))throw IOException("Temporary asset directory is unreadable.")
        Files.walk(dir).use{paths->paths.sorted(Comparator.reverseOrder()).forEach{Files.deleteIfExists(it)}}
    }

    companion object {
        private val lock=Any()
        @Volatile private var bundledHints:PaperSearchHints?=null
        private fun hints(context:Context):PaperSearchHints=bundledHints?:synchronized(lock){bundledHints?:runCatching{context.assets.open("paper_asset_catalog/paper-asset-search-metadata-v1.json").use{PaperSearchHints.decode(readSmallAssetStream(it,8*1024*1024))}}.getOrDefault(PaperSearchHints.empty).also{bundledHints=it}}
        internal val magic="GRAPSEE-PAPER-PACK\n".toByteArray(Charsets.US_ASCII)
        fun open(context:Context):PaperAssetCatalogStore {
            val base="paper_asset_catalog/"
            val manifest=context.assets.open(base+"starter/manifest.json").use{readSmallAssetStream(it,PaperAssetPackLimits.manifestBytes)}
            val available=try{context.assets.open(base+"available-packs.json").use{readSmallAssetStream(it,PaperAssetPackLimits.manifestBytes)}}catch(_:java.io.FileNotFoundException){null}
            return PaperAssetCatalogStore(context.filesDir.toPath().resolve("paper-asset-packs"),manifest,
                {name->context.assets.open(base+"starter/art/"+name)},available,searchHints=hints(context),
                // Android FileStore access always throws SecurityException.
                // Measure actual app-available bytes on our exact privately
                // owned directory, after ensureRoot, with the native API.
                usableBytes={ownedPrivatePath->StatFs(ownedPrivatePath.toString()).availableBytes},delivered=PaperIntegratedArt.open(context))
        }
    }
}
