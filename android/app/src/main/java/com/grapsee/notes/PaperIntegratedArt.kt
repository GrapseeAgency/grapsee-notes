package com.grapsee.notes

import android.content.Context
import android.content.res.AssetManager
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import org.json.JSONObject

/** Build-owned artwork is read in place from signed install-time resources.
 * External document providers and user-controlled app storage are never used
 * to satisfy these first-party delivery paths. No network or duplicate
 * multi-gigabyte extraction. A picked leaf is verified again at Apply. */
class PaperIntegratedArt internal constructor(plan:ByteArray,private val source:(String,Long)->PaperWireReader?) {
    internal data class Spec(val path:String,val kind:String,val filename:String,val bytes:Long,val entries:Int,val headerSHA:String)
    internal class Wire(val spec:Spec,private val reader:PaperWireReader){
        fun read(offset:Long,count:Int):ByteArray{
            require(offset>=0&&count>=0&&offset<=spec.bytes-count.toLong())
            return reader.read(offset,count).also{require(it.size==count)}
        }
        fun header(magic:ByteArray,max:Int):Pair<ByteArray,Long>{
            val prefix=read(0,magic.size+4)
            require(prefix.copyOfRange(0,magic.size).contentEquals(magic))
            val n=ByteBuffer.wrap(prefix,magic.size,4).int;require(n in 1..max)
            val raw=read((magic.size+4).toLong(),n)
            require(paperAssetSha256(raw)==spec.headerSHA)
            return raw to (magic.size+4+n).toLong()
        }
        fun leaf(offset:Long,count:Int,sha:String):ByteArray=read(offset,count).also{require(paperAssetSha256(it)==sha)}
    }
    internal fun interface PaperWireReader{fun read(offset:Long,count:Int):ByteArray}
    init{require(paperAssetSha256(plan)==PLAN_SHA)}
    private val specs:List<Spec> by lazy{
        val o=JSONObject(plan.toString(Charsets.UTF_8))
        require(o.getString("format")=="grapsee-integrated-default-artwork-plan"&&o.getInt("version")==1)
        val groups=o.getJSONArray("assetGroups");require(groups.length()==4)
        val result=buildList<Spec>{for(i in 0 until groups.length()){
            val group=groups.getJSONObject(i);val name=group.getString("id")
            require(name=="grapsee_art_"+(i+1).toString().padStart(2,'0'))
            val rows=group.getJSONArray("files");var total=0L
            for(j in 0 until rows.length()){
                val r=rows.getJSONObject(j);val filename=r.getString("filename")
                val kind=r.getString("kind");val n=r.getLong("bytes");val count=r.getInt("entries");val hash=r.getString("manifestSHA256")
                require(filename.matches(Regex("[a-z0-9][a-z0-9_-]*[.](gpaperpack|gpaperhq|gpaperstyles)"))&&n in 1..137_000_000L&&count in 1..512&&hash.matches(Regex("[0-9a-f]{64}")))
                add(Spec("$name/$filename",kind,filename,n,count,hash));total+=n
            }
            require(total==group.getLong("bytes")&&total<=800_000_000L)
        }}
        require(result.size==132&&result.map{it.path}.distinct().size==132&&result.sumOf{it.bytes}==o.getLong("totalArtWireBytes"))
        result
    }
    /** Missing groups are absent, not phantom ready rows. Successful
     * package assets are immutable for the current application process. */
    private val wires by lazy{specs.mapNotNull{s->runCatching{source(s.path,s.bytes)?.let{Wire(s,it)}}.getOrNull()}}
    internal fun wires(kind:String)=wires.filter{it.spec.kind==kind}
    internal fun missing(kind:String,verified:Int)=specs.count{it.kind==kind}-verified
    companion object {
        const val PLAN_SHA="942813f45e77a7038e222426464179927782588cee59ab22367af9bafdfc30e5"
        private const val PLAN="paper_asset_catalog/integrated-default-artwork-manifest-v1.json"
        @Volatile private var sharedPlan:ByteArray?=null
        fun open(context:Context):PaperIntegratedArt{
            val plan=sharedPlan?:synchronized(this){sharedPlan?:context.assets.open(PLAN).use{it.readBytes()}.also{sharedPlan=it}}
            // Each fresh picker/retry owns a fresh source snapshot. Cache only
            // the signed immutable plan bytes, never an absent wire decision.
            return PaperIntegratedArt(plan){path,length->assetReader(context.assets,path,length)}
        }
        /** Uncompressed resources get direct positional reads. A compressed
         * asset still has Android's package-owned stream with checked declared
         * length and bounded native seek. No cache directory or permissions. */
        private fun assetReader(assets:AssetManager,path:String,length:Long):PaperWireReader?{
            val uncompressed=runCatching{assets.openFd(path).use{it.length==length}}.getOrDefault(false)
            if(uncompressed)return PaperWireReader{offset,count->
                assets.openFd(path).use{fd->
                    require(fd.length==length)
                    fd.createInputStream().use{input->input.readExactAt(offset,count)}
                }
            }
            val actual=runCatching{assets.open(path,AssetManager.ACCESS_RANDOM).use{it.available().toLong()}}.getOrNull()
            if(actual!=length)return null
            return PaperWireReader{offset,count->assets.open(path,AssetManager.ACCESS_RANDOM).use{
                require(it.available().toLong()==length);it.readExactAt(offset,count)}}
        }
        private fun InputStream.readExactAt(offset:Long,count:Int):ByteArray{
            var remain=offset
            while(remain>0){val n=skip(remain);if(n<=0)throw IOException("Truncated installed artwork");remain-=n}
            val b=ByteArray(count);var at=0
            while(at<count){val n=read(b,at,count-at);if(n<=0)throw IOException("Truncated installed artwork");at+=n}
            return b
        }
    }
}
