package com.grapsee.notes

import java.io.*
import java.security.MessageDigest
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONObject

/** First-party original cover packs, independent from legacy 768px compatibility previews. Obtain input only from a deliberate picker. */
data class PaperHQCoverRow(val id:String,val title:String,val sha:String,val type:String,val width:Int,val height:Int,val byteCount:Int)
private data class HQIndex(val pack:String,val rows:List<PaperHQCoverRow>,val dataStart:Long)
class PaperHQCoverStore(private val directory:File,private val delivered:PaperIntegratedArt?=null) {
    companion object {
        private val magic="GRAPSEE-PAPER-HQ\n".toByteArray(Charsets.US_ASCII)
        private val pins:Map<String,String> = mapOf("paper-cover-original-001" to "1ac6e128f7f43b8733d911a59a85e2fbc87562b6603afb6a3958e9ef2268b14e","paper-cover-original-002" to "f1b40ce1562cdaf6dd59cb56aedc2d61832bbae230aadfa35ad1ec5efd136149","paper-cover-original-003" to "4b75e260b057fa26c3b00f891525479299b8cba7da1d5af438f41de186248656","paper-cover-original-004" to "7c9f813f049f5cf6356d7bafac8d7abcc172b25600b6e9c5755fbde7aebba4ef","paper-cover-original-005" to "8beac7f2156765b1aa7564293bc94a22ccb8c5a08f7d59234ad954196faca343","paper-cover-original-006" to "a94fda16a327ca8b0ff853455dbc025319257ab53cd221be46092e4fcf43e262","paper-cover-original-007" to "b8fec2c346e54b46604157883279acde3e76078f567ad8c34afacf3920ff69b5","paper-cover-original-008" to "970e700a54ab25301d9b4d4754fe96509fac10462b15ff2feda1b479feaa15df","paper-cover-original-009" to "08ce7a5c96427d2fa92e6fde3d0afb2daf666aa3e6a8253893acf0abc0e924cd","paper-cover-original-010" to "39e38b0c07fe083840ecd638f05a9bf645d18c88aeb37d10e904267c59538db4","paper-cover-original-011" to "b24ed848deb133e4dc8e18d8c2d21ce307ce2556dd9019c0c1b42f37020d8b6b","paper-cover-original-012" to "bac14ef456b967f341ca46d279e3463911962c3862115f69f545a3a7518918eb","paper-cover-original-013" to "c4a4111ce9c2bea5142482285b97efd78efc54b25ebc2feeed0378f5e3721641","paper-cover-original-014" to "910a617dee2533ad8d93192ad37ad292a644fd033a11e9ec87fc93217208a27e","paper-cover-original-015" to "6dda452a3a0d5e052f11483314c324e2bd33d00ac1499023e7b418b4bfb63f3e","paper-cover-original-016" to "adf7717b973a698da1c3f8123c728c0ad230ddca85d9cc6349553b85755dba0d","paper-cover-original-017" to "f3bc386a17f139f1bc2379c58a1dbf41f262f78743e9662273d26e3e40079538","paper-cover-original-018" to "79e8cfb69a890761315abaf5da4a93bd7c36a6fbc6d064d81f38fb60a166c769","paper-cover-original-019" to "a269df352bc8e77b02fdbd810110d3668e8876aefb1ecd39f3aaba90116eb288","paper-cover-original-020" to "89ec2707acf553bcaf346281b5fea2488ba9f567767194de46cecd0334d661d4","paper-cover-original-021" to "159ce3d6e3c7a984de36518032409ef43e02e2b0d801083d704d5aaf4c14b343","paper-cover-original-022" to "bd3f74969f34e3a7211aaecf152349f57cef14b40d57901aaf350ece170549f0","paper-cover-original-023" to "04ebed62ec8eb2ef17dcad57b214fce405ad2c02f92c84fbe9699786f235d427","paper-cover-original-024" to "2d6f55a6e2d9847c118be182335b5e507097fbd7663c1c40f47e38d561a1b564","paper-cover-original-025" to "7b03378719fc5ccdd0d37a553658bc057244c4f625293408ac07418039a3e591","paper-cover-original-026" to "5516ee2685e046135f187bdb0f061a2d697f7e77ab69145e936fedc4e9529b04","paper-cover-original-027" to "4372228113af4650fd295cace6031e603119da62695508cb485001f1ebbd8738","paper-cover-original-028" to "7f944485907f9ce797b74cfbc9081c2cfeef4ffce30c20eee17c22d8a7a392a0","paper-cover-original-029" to "fb2ee05817a07a78df2e4954e5f88f7164448c4c5fb925c9ebe828dffb709a66","paper-cover-original-030" to "1cbc4e3406f8d7d43b34541806d2c73274063e5043f1edec634cb0633bf59457","paper-cover-original-031" to "9341705cb5773b2337dc4b2245766217e5ed5e1d5b044b19a88625f47d400976","paper-cover-original-032" to "3350d2546acd86e4002a57b5414d0717a3d2da80f21fe982386144a32f63e06d","paper-cover-original-033" to "2e21a965559f8a1d2906a69003e63ae3e14cbbe56747ab1584d563d8b1062e5c","paper-cover-original-034" to "d15f5c5d9bf97423b68dcced9a79af326628981fff23501192dc89a1de557d09","paper-cover-original-035" to "7700814962a7e01f390547ebe6f45e36e4ff3e28de1a9d382b1d2cefe5ba06c7","paper-cover-original-036" to "3c35aa11c97c4263aae12d28d110f91feb5648a04c07594c6c78a7de6e08da4b","paper-cover-original-037" to "8c6b8198a809ec02da4aedcab2d8eeca76d47f673abae5587327cc266e2c0cb5","paper-cover-original-038" to "674ae5fffdd1178cb906a7ad5141805fc6d7c4c436fb56175e0759aaed4f851c","paper-cover-original-039" to "fc7658666450acbf1fd4a980b910c0bf3c09f27337b12693b37793743d9121eb","paper-cover-original-040" to "d4b2f4fb5fb886416778228a44b758b34a56e099b6fd31e3b35f4d4c604850d8","paper-cover-original-041" to "f0919c783347a06e377e97ab8ce1728c62c4e2902da9839de29ea7947208cf8e","paper-cover-original-042" to "4da4c09236cb0dab4d4eb882d9608a8af27b1efb289c2a7b3d4f54b5877148c3","paper-cover-original-043" to "42d8624523a2b3280807ac5d4966c1f181423a9b33bfd42a02f3d36399073349","paper-cover-original-044" to "c0643a50f6e560b47df03af299cf4766666c4cb8cca5ca810c44f9ee3894a2ee","paper-cover-original-045" to "a5bd4bb0b376d9c55a07d799cf274dc25bb009cca4fd325b7e6161c8c43d8534","paper-cover-original-046" to "4aa39cf25ccba5065767dd8e7bf408f3c2faa9dae778470b8d20c0a241120769","paper-cover-original-047" to "d980268b367628b57a24b63b175faac170c60af2b9a9770b602aba02a99a7486","paper-cover-original-048" to "fa50504352d6485a5a06832e61a7783aff75c7db4bc528e6a10d05c01915b9fa","paper-cover-original-049" to "a95a1a3972cf20c9e283ff517e6a3de1698ab999f595b67b52e3e340bd4a3b59","paper-cover-original-050" to "bb17687e73ceb23ae90e88e8a22011172d84e316b1a88320ad8b467b6ee3d865","paper-cover-original-051" to "76cfdcd27b19586497ee3774ebad51f7d4e7466a13fafc28f3a5480528bc6661","paper-cover-original-052" to "b4e905b292628e827c0c83440f9055f2a4c75e988f689823ca2b565749a7d4a2","paper-cover-original-053" to "bb20640421d8135fc1f282d5c85aeee91c9bb7d8a79444196e4474bc6d034916","paper-cover-original-054" to "e8f36b3394482a6653cb545bcfcf16c1ea279d1fe05d8e37dc5616abcfe08911","paper-cover-original-055" to "60d04a6d874d473afd58694ba3373839a5a01b13bd8128cf38435d4a01d6fe3f","paper-cover-original-056" to "f5559b0a3975adc492f74a524be66eac4c25eca1a17f30f2883f02c50ea7ba02","paper-cover-original-057" to "b25a40086418c31f369ef711553a1cae3caf38e053376521bd84b55b72c01814","paper-cover-original-058" to "e65956cca542684652dd406ad03fbc06292df55e1d9c3522681e5776cb0991a5","paper-cover-original-059" to "acd9a5134ecb6f88575fb2debe1851d4990f7d077dd82bd86def6961b1b1aa00","paper-cover-original-060" to "6ea110c34486e897807ec46316573923aaed83be98514d1398320019feaed5fd")
        private fun digest(b:ByteArray):String = MessageDigest.getInstance("SHA-256").digest(b).joinToString(""){"%02x".format(it)}
        private fun header(stream:DataInputStream):HQIndex {
            val m=ByteArray(magic.size);stream.readFully(m);require(m.contentEquals(magic))
            val n=stream.readInt();require(n in 1..1048576);val raw=ByteArray(n);stream.readFully(raw)
            val sha=digest(raw);val matched=pins.entries.singleOrNull{it.value==sha}?.key ?: throw IOException("Unsupported original-cover pack")
            val obj=JSONObject(raw.toString(Charsets.UTF_8));require(obj.getString("id")==matched&&obj.getInt("version")==1&&obj.getString("format")=="grapsee-paper-cover-source-pack")
            val a=obj.getJSONArray("entries");require(a.length() in 1..512)
            val rows=(0 until a.length()).map { i -> val r=a.getJSONObject(i);PaperHQCoverRow(r.getString("id"),r.getString("title"),r.getString("sha"),r.getString("type"),r.getInt("width"),r.getInt("height"),r.getInt("bytes")) }
            require(rows.all{it.byteCount in 1..10485760} && rows.sumOf{it.byteCount.toLong()}<=67108864)
            return HQIndex(matched,rows,(m.size+4+n).toLong())
        }
    }
    private data class Delivered(val index:HQIndex,val wire:PaperIntegratedArt.Wire)
    private data class Leaf(val row:PaperHQCoverRow,val wire:PaperIntegratedArt.Wire,val offset:Long)
    private val deliveredPacks by lazy { delivered?.wires("original cover").orEmpty().mapNotNull{wire->runCatching{
        val (raw,start)=wire.header(magic,1048576)
        val prefix=java.nio.ByteBuffer.allocate(4).putInt(raw.size).array()
        val h=DataInputStream(ByteArrayInputStream(magic+prefix+raw)).use{header(it)}
        require(h.pack+".gpaperhq"==wire.spec.filename&&h.rows.size==wire.spec.entries&&h.dataStart==start&&start+h.rows.sumOf{it.byteCount.toLong()}==wire.spec.bytes)
        Delivered(h,wire)
    }.getOrNull()} }
    private val deliveredIDs by lazy{deliveredPacks.map{it.index.pack}.toSet()}
    private val deliveredRows by lazy{buildMap<String,Leaf>{
        for(p in deliveredPacks){var offset=p.index.dataStart
            for(r in p.index.rows){require(put(r.id,Leaf(r,p.wire,offset))==null);offset+=r.byteCount}
        }
    }}
    internal fun missingDeliveryPacks():Int=delivered?.missing("original cover",deliveredPacks.size)?:0
    private fun files():File{require((directory.isDirectory || directory.mkdirs()) && !Files.isSymbolicLink(directory.toPath()));return directory}
    private fun file(id:String):File{require(id in pins);return File(files(),id+".gpaperhq")}
    private fun load(f:File):HQIndex{require(f.isFile && !Files.isSymbolicLink(f.toPath()));val h=DataInputStream(BufferedInputStream(f.inputStream())).use{header(it)};require(file(h.pack)==f && f.length()==h.dataStart+h.rows.sumOf{it.byteCount.toLong()});return h}
    /** Stage the deliberately chosen stream, verify every pinned original and exact EOF, publish only after fsync. No live state change on malformed input. */
    @Synchronized fun install(input:InputStream):String {
        val tmp=File.createTempFile(".paperhq-", ".partial",files())
        try{
            input.use{src->FileOutputStream(tmp).use{dst->val b=ByteArray(65536);var count=0L;while(true){val n=src.read(b);if(n<0)break;if(n==0)throw IOException("Incomplete original-cover input");count+=n;require(count<=68157468L);dst.write(b,0,n)};dst.fd.sync()}}
            val h=DataInputStream(BufferedInputStream(tmp.inputStream())).use {s->val z=header(s);for(r in z.rows){val bytes=ByteArray(r.byteCount);s.readFully(bytes);require(digest(bytes)==r.sha)};require(s.read()==-1);z}
            Files.move(tmp.toPath(),file(h.pack).toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);return h.pack
        }finally{tmp.delete()}
    }
    @Synchronized fun rows():List<PaperHQCoverRow> = buildMap<String,PaperHQCoverRow>{
        deliveredRows.forEach{(id,leaf)->put(id,leaf.row)}
        if(directory.isDirectory)for(id in pins.keys.sorted().filter{it !in deliveredIDs}){
            val f=file(id);if(f.exists())for(r in load(f).rows){val prior=get(r.id);require(prior==null||prior==r);put(r.id,r)}
        }
    }.values.toList()
    /** Read only the chosen leaf; bind to the exact UI snapshot entry including its source digest. */
    @Synchronized fun original(expected:PaperHQCoverRow):ByteArray?{
        deliveredRows[expected.id]?.let{leaf->if(leaf.row!=expected)return null;return leaf.wire.leaf(leaf.offset,expected.byteCount,expected.sha)}
        if(!directory.isDirectory)return null
        for(id in pins.keys.filter{it !in deliveredIDs}){val f=file(id);if(!f.exists())continue;val h=load(f);var at=h.dataStart
            for(row in h.rows){if(row.id==expected.id){if(row!=expected)return null;return RandomAccessFile(f,"r").use{it.seek(at);val b=ByteArray(row.byteCount);it.readFully(b);require(digest(b)==row.sha);b}};at+=row.byteCount}}
        return null
    }
    @Synchronized fun remove(pack:String):Boolean=Files.deleteIfExists(file(pack).toPath())
}
