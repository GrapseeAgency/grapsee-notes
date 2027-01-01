package com.grapsee.notes

import java.io.*
import java.security.MessageDigest
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONObject

/** Optional first-party stationery, independent from sticker/cover art. Obtain input only from a deliberate picker. */
data class PaperStyleRow(val id:String,val title:String,val category:String,val role:String,val sha:String,val byteCount:Int,val width:Int,val height:Int,val type:String,val purpose:String?,val variant:Int?,val frameWidth:Int?,val frameHeight:Int?,val ink:String?,val terms:List<String>)
private data class StyleIndex(val pack:String,val rows:List<PaperStyleRow>,val dataStart:Long)
class PaperStylePackStore(private val directory:File,private val delivered:PaperIntegratedArt?=null) {
    companion object {
        private val magic="GRAPSEE-PAPER-STYLES\n".toByteArray(Charsets.US_ASCII)
        private val pins:Map<String,String> = mapOf("paper-style-desk-records" to "ef01cc2e2d311e4cba8531da2b0e479f56e41fdd751bf4b7b9b75d3005b123d2","paper-style-companion-authored" to "c5657b8974ce0167017fd88f88ac0d52064b05c6ea0854ad4ad8d8484ae60d0c","paper-style-calendar" to "1a421bde960182f798c48d50d509b7831e0a3240f5a44af5434a998238cc27cf","paper-style-checklist" to "487d4ba560f77e94d765628cea2d2ef2d2d4ee32ee4f02e680da6dbf2c95faba","paper-style-countdown" to "293ea2163d1f6f8185286a857d5894bb962511141a6bc095962eb58a6d2b4521","paper-style-daily-thought" to "e779f235bf4cee202f816cac36f60625da0fc29bed9defb1b962ab4e77b218cd","paper-style-focus" to "15ec540d7704a2bae07443dfa973588bded5602f20e4e2e32867d5c32c6ea82d","paper-style-folder" to "fb2bf48ee3547c698f24cbd0f4f6bf7eb928ec8404c48b11e96014a5d66d4f12","paper-style-habit" to "eb491403eeb5828e12a236693e17e10175deacefdc12e8b2026f8b58b88612f4","paper-style-mood-journal" to "b01abaa443241bf06d93920acf8e78bcab53dec9b216e5475b7845c7bfee7507","paper-style-pinned-note" to "52c1494a898f0e85275b323dd50baaf948d6760e9e10526ab1893267bd62fa78","paper-style-quick-note" to "6347c79b026dc18a5a1fd7f2e2c07aada51a5a10bebd077f618332eaf7aa010f","paper-style-quick-tools" to "5f24bf241e1ad6c54f6af843dc255dae0bceeccd69980489962df57ba306d504","paper-style-reading" to "1a30fe3e6c35cdc5762085a14efae1afc1ce909225e067c242f01a0e17925bc2","paper-style-reminder" to "ea0b4116345bcf590c88bc955fc3a4ba303934cd0082d53619e9772a1ff7abf0","paper-style-today" to "9c6257f4695f3cdbe39791f26eab101c5f9c823d19cf34fa78592904867da234","paper-style-writing-papers" to "3584fbb0e33c264d91d832156e036b195daea3157e1108f09d8b284b909f5814")
        private fun digest(b:ByteArray):String = MessageDigest.getInstance("SHA-256").digest(b).joinToString(""){"%02x".format(it)}
        private fun header(stream:DataInputStream):StyleIndex {
            val m=ByteArray(magic.size);stream.readFully(m);require(m.contentEquals(magic))
            val n=stream.readInt();require(n in 1..1048576);val raw=ByteArray(n);stream.readFully(raw)
            val sha=digest(raw);val matched=pins.entries.singleOrNull{it.value==sha}?.key ?: throw IOException("Unsupported stationery pack")
            val obj=JSONObject(raw.toString(Charsets.UTF_8));require(obj.getString("id")==matched&&obj.getInt("version")==1&&obj.getString("format")=="grapsee-paper-style-pack")
            val a=obj.getJSONArray("entries");require(a.length() in 1..512)
            val rows=(0 until a.length()).map { i -> val r=a.getJSONObject(i);val px=r.getJSONArray("pixels");val fr=r.optJSONArray("frame");val t=r.optJSONArray("terms");PaperStyleRow(r.getString("id"),r.getString("title"),r.getString("category"),r.getString("role"),r.getString("sha"),r.getInt("bytes"),px.getInt(0),px.getInt(1),r.getString("type"),if(r.has("purpose"))r.getString("purpose")else null,if(r.has("variant"))r.getInt("variant")else null,fr?.getInt(0),fr?.getInt(1),if(r.has("ink"))r.getString("ink")else null,t?.let{(0 until it.length()).map{j->it.getString(j)}}?:emptyList()) }
            require(rows.all{it.byteCount in 1..4194304} && rows.sumOf{it.byteCount.toLong()}<=67108864)
            return StyleIndex(matched,rows,(m.size+4+n).toLong())
        }
    }
    private data class Delivered(val index:StyleIndex,val wire:PaperIntegratedArt.Wire)
    private data class Leaf(val row:PaperStyleRow,val wire:PaperIntegratedArt.Wire,val offset:Long)
    private val deliveredPacks by lazy { delivered?.wires("stationery").orEmpty().mapNotNull{wire->runCatching{
        val (raw,start)=wire.header(magic,1048576)
        val prefix=java.nio.ByteBuffer.allocate(4).putInt(raw.size).array()
        val h=DataInputStream(ByteArrayInputStream(magic+prefix+raw)).use{header(it)}
        require(h.pack+".gpaperstyles"==wire.spec.filename&&h.rows.size==wire.spec.entries&&h.dataStart==start&&start+h.rows.sumOf{it.byteCount.toLong()}==wire.spec.bytes)
        Delivered(h,wire)
    }.getOrNull()} }
    private val deliveredIDs by lazy{deliveredPacks.map{it.index.pack}.toSet()}
    private val deliveredRows by lazy{buildMap<String,Leaf>{
        for(p in deliveredPacks){var offset=p.index.dataStart
            for(r in p.index.rows){require(put(r.id,Leaf(r,p.wire,offset))==null);offset+=r.byteCount}
        }
    }}
    internal fun missingDeliveryPacks():Int=delivered?.missing("stationery",deliveredPacks.size)?:0
    private fun files():File{require((directory.isDirectory || directory.mkdirs()) && !Files.isSymbolicLink(directory.toPath()));return directory}
    private fun file(id:String):File{require(id in pins);return File(files(),id+".gpaperstyles")}
    private fun load(f:File):StyleIndex{require(f.isFile && !Files.isSymbolicLink(f.toPath()));val h=DataInputStream(BufferedInputStream(f.inputStream())).use{header(it)};require(file(h.pack)==f && f.length()==h.dataStart+h.rows.sumOf{it.byteCount.toLong()});return h}
    /** Stage the deliberately chosen stream, verify every pinned original and exact EOF, publish only after fsync. No live state change on malformed input. */
    @Synchronized fun install(input:InputStream):String {
        val tmp=File.createTempFile(".paperstyle-", ".partial",files())
        try{
            input.use{src->FileOutputStream(tmp).use{dst->val b=ByteArray(65536);var count=0L;while(true){val n=src.read(b);if(n<0)break;if(n==0)throw IOException("Incomplete stationery input");count+=n;require(count<=68157468L);dst.write(b,0,n)};dst.fd.sync()}}
            val h=DataInputStream(BufferedInputStream(tmp.inputStream())).use {s->val z=header(s);for(r in z.rows){val bytes=ByteArray(r.byteCount);s.readFully(bytes);require(digest(bytes)==r.sha)};require(s.read()==-1);z}
            Files.move(tmp.toPath(),file(h.pack).toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);return h.pack
        }finally{tmp.delete()}
    }
    @Synchronized fun rows(role:String?=null):List<PaperStyleRow> = buildMap<String,PaperStyleRow>{
        deliveredRows.forEach{(id,leaf)->put(id,leaf.row)}
        if(directory.isDirectory)for(id in pins.keys.sorted().filter{it !in deliveredIDs}){
            val f=file(id);if(f.exists())for(r in load(f).rows){val prior=get(r.id);require(prior==null||prior==r);put(r.id,r)}
        }
    }.values.filter{role==null||it.role==role}
    /** Read only the chosen leaf; bind to the exact UI snapshot entry including its source digest. */
    @Synchronized fun bytes(expected:PaperStyleRow):ByteArray?{
        deliveredRows[expected.id]?.let{leaf->if(leaf.row!=expected)return null;return leaf.wire.leaf(leaf.offset,expected.byteCount,expected.sha)}
        if(!directory.isDirectory)return null
        for(id in pins.keys.filter{it !in deliveredIDs}){val f=file(id);if(!f.exists())continue;val h=load(f);var at=h.dataStart
            for(row in h.rows){if(row.id==expected.id){if(row!=expected)return null;return RandomAccessFile(f,"r").use{it.seek(at);val b=ByteArray(row.byteCount);it.readFully(b);require(digest(b)==row.sha);b}};at+=row.byteCount}}
        return null
    }
    @Synchronized fun remove(pack:String):Boolean=Files.deleteIfExists(file(pack).toPath())
}
