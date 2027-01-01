package com.grapsee.notes

import java.io.RandomAccessFile
import java.nio.file.Files
import java.nio.file.Path
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperIntegratedDeliveryTest {
    @get:Rule val temporary=TemporaryFolder()
    private val assets=Path.of("src/main/assets/paper_asset_catalog")
    private val plan=Files.readAllBytes(assets.resolve("integrated-default-artwork-manifest-v1.json"))
    private val hints=PaperSearchHints.decode(Files.readAllBytes(assets.resolve("paper-asset-search-metadata-v1.json")))
    private fun source(path:Path,size:Long):PaperIntegratedArt.PaperWireReader?=
        if(!Files.isRegularFile(path)||Files.size(path)!=size)null else PaperIntegratedArt.PaperWireReader{offset,count->
            RandomAccessFile(path.toFile(),"r").use{f->f.seek(offset);ByteArray(count).also(f::readFully)}
        }
    private fun art(open:(String,Long)->PaperIntegratedArt.PaperWireReader?)=PaperIntegratedArt(plan,open)
    private fun catalog(delivery:PaperIntegratedArt):PaperAssetCatalogStore=PaperAssetCatalogStore(
        temporary.root.toPath().resolve("compatibility"),Files.readAllBytes(assets.resolve("starter/manifest.json")),
        {name->Files.newInputStream(assets.resolve("starter/art").resolve(name))},
        Files.readAllBytes(assets.resolve("available-packs.json")),searchHints=hints,
        usableBytes={Long.MAX_VALUE},delivered=delivery)
    @Test fun missingFullDeliveryCannotCreateFakeEntriesOrPrivateStorage(){
        val missing=art{_,_->null};val c=catalog(missing)
        assertEquals(82,c.snapshot().items.size);assertEquals(55,c.missingDeliveryPacks())
        val originals=PaperHQCoverStore(temporary.root.resolve("hq"),missing)
        val styles=PaperStylePackStore(temporary.root.resolve("styles"),missing)
        assertTrue(originals.rows().isEmpty());assertEquals(60,originals.missingDeliveryPacks())
        assertTrue(styles.rows().isEmpty());assertEquals(17,styles.missingDeliveryPacks())
        assertTrue(temporary.root.listFiles().orEmpty().isEmpty())
        val altered=plan.clone().also{it[0]=(it[0].toInt() xor 1).toByte()}
        assertTrue(runCatching{PaperIntegratedArt(altered){_,_->null}}.isFailure)
    }
    @Test fun realSignedMailCollectionReadDirectlyWithoutImportAndBadHeaderWithheld(){
        val local=Path.of("src/androidTest/assets/paper_asset_fixture/sheet-mail100-001.gpaperpack")
        var corruptLeaf=false;var corruptHeader=false
        val opened=art{path,size->if(path!="grapsee_art_04/sheet-mail100-001.gpaperpack")null else source(local,size)?.let{reader->
            PaperIntegratedArt.PaperWireReader{offset,count->reader.read(offset,count).also{b->
                if((corruptHeader&&offset==0L)||(corruptLeaf&&offset>1000L))b[0]=(b[0].toInt() xor 1).toByte()
            }}
        }}
        val c=catalog(opened);val snapshot=c.snapshot();val pack=snapshot.packs.single{it.id=="sheet-mail100-001"}
        assertTrue(pack.bundled&&pack.installed);assertEquals(100,pack.entryCount)
        assertEquals(54,c.missingDeliveryPacks())
        val starterIDs=catalog(art{_,_->null}).snapshot().items.map{it.id}.toSet()
        val entry=snapshot.items.first{it.id !in starterIDs}
        assertEquals(entry.sha256,paperAssetSha256(c.load(entry)));assertFalse(c.remove(pack))
        assertTrue(temporary.root.listFiles().orEmpty().isEmpty())
        corruptLeaf=true;assertTrue(runCatching{c.load(entry)}.isFailure)
        corruptLeaf=false;corruptHeader=true;val invalid=catalog(opened)
        assertEquals(82,invalid.snapshot().items.size)
        assertEquals(55,invalid.missingDeliveryPacks())
    }
    @Test fun freshRetryRechecksTheActualSourceRatherThanRememberingAbsence(){
        val local=Path.of("src/androidTest/assets/paper_asset_fixture/sheet-mail100-001.gpaperpack")
        var present=false
        val sourceNow:(String,Long)->PaperIntegratedArt.PaperWireReader?={path,size->
            if(present&&path=="grapsee_art_04/sheet-mail100-001.gpaperpack")source(local,size)else null
        }
        val before=catalog(art(sourceNow));assertEquals(82,before.snapshot().items.size)
        present=true
        // Retry creates a new immutable source snapshot, never mutating a
        // stale picker or treating an absent path as an available asset.
        val retry=catalog(art(sourceNow));assertEquals(54,retry.missingDeliveryPacks())
        assertTrue(retry.snapshot().packs.single{it.id=="sheet-mail100-001"}.bundled)
        assertEquals(55,before.missingDeliveryPacks())
    }
    /** Explicit full-source gate; ordinary base-only CI does not masquerade as
     * a complete distribution. Run with the owner's exact staged-art root.
     * Every actual header/locator/leaf is verified without installation. */
    @Test fun fullDirectSourceAndEveryRoleMatchExactHints(){
        val path=System.getenv("GRAPSEE_DELIVERY_SOURCE")
        assumeTrue("Full payload source separately required",!path.isNullOrBlank())
        val stage=Path.of(requireNotNull(path));val delivery=art{rel,size->source(stage.resolve(rel),size)}
        val c=catalog(delivery);val items=c.snapshot().items
        val hq=PaperHQCoverStore(temporary.root.resolve("hq"),delivery)
        val style=PaperStylePackStore(temporary.root.resolve("styles"),delivery)
        val covers=hq.rows();val styles=style.rows()
        assertEquals(0,c.missingDeliveryPacks());assertEquals(0,hq.missingDeliveryPacks());assertEquals(0,style.missingDeliveryPacks())
        assertEquals(2044,covers.size);assertEquals(3615,styles.size);assertEquals(20851,hints.rows.size)
        val roles=linkedMapOf<String,MutableSet<String>>()
        fun register(id:String,sha:String,sourceRoles:Set<String>){
            val h=requireNotNull(hints.rows[id]){"No exact source hint $id"};assertEquals(id,h.sha,sha)
            assertTrue(id,h.roles.containsAll(sourceRoles));roles.getOrPut(id){mutableSetOf()}.addAll(sourceRoles)
        }
        for(e in items)register(e.id,e.sourceSHA256,e.roles)
        for(e in covers)register(e.id,e.sha,setOf("cover"))
        for(e in styles)register(e.id,e.sha,setOf(e.role))
        assertEquals(hints.rows.keys,roles.keys)
        for((id,row) in hints.rows)assertEquals(id,row.roles,roles[id])
        assertEquals(12688,roles.count{"sticker" in it.value});assertEquals(2947,roles.count{"folder" in it.value})
        assertEquals(2044,roles.count{"cover" in it.value});assertEquals(3565,roles.count{"widget" in it.value});assertEquals(50,roles.count{"surface" in it.value})
        assertTrue(temporary.root.listFiles().orEmpty().isEmpty())
        // The stores themselves choose exactly their current typed row, and
        // reject stale altered selection witnesses.
        for(role in listOf("sticker","folder")){val r=items.last{role in it.roles};assertEquals(r.sha256,paperAssetSha256(c.load(r)));assertTrue(runCatching{c.load(r.copy(title="wrong"))}.isFailure)}
        val cover=covers.single{it.id=="paper18:gp18-c12"};assertEquals(cover.sha,paperAssetSha256(requireNotNull(hq.original(cover))))
        assertNull(hq.original(cover.copy(title="wrong")))
        val widget=styles.single{it.id=="paper02:w01-01"};val paper=styles.single{it.id=="paper02:p01-01"}
        assertEquals(widget.sha,paperAssetSha256(requireNotNull(style.bytes(widget))));assertEquals(paper.sha,paperAssetSha256(requireNotNull(style.bytes(paper))))
        assertNull(style.bytes(widget.copy(title="wrong")))
        val search=PaperStationeryIndex(styles,hints,0)
        assertTrue(search.matching("crescent bus ticket", "widget","").any{it.id==widget.id})
        assertTrue(search.matching("marigold orange pruning", "surface","").any{it.id==paper.id})
        assertTrue(search.matching("crescent bus ticket", "surface","").isEmpty())
        // Check all leaf offsets, exact bytes and complete EOF of each wire,
        // not merely a metadata count. No bitmap predecode or duplicate extraction.
        var leaves=0
        for((kind,magic) in listOf("compatibility" to "GRAPSEE-PAPER-PACK\n","original cover" to "GRAPSEE-PAPER-HQ\n","stationery" to "GRAPSEE-PAPER-STYLES\n")){
            for(wire in delivery.wires(kind)){
                val (raw,start)=wire.header(magic.toByteArray(Charsets.US_ASCII),2*1024*1024)
                val entries=JSONObject(raw.toString(Charsets.UTF_8)).getJSONArray("entries")
                var offset=start
                for(i in 0 until entries.length()){
                    val e=entries.getJSONObject(i);val n=e.getInt(if(kind=="compatibility")"byteCount"else"bytes")
                    val digest=e.getString(if(kind=="compatibility")"sha256"else"sha")
                    assertEquals(n,wire.leaf(offset,n,digest).size);offset+=n;leaves++
                }
                assertEquals(wire.spec.bytes,offset)
            }
        }
        assertTrue(leaves>=20851)
        assertTrue(temporary.root.listFiles().orEmpty().isEmpty())
    }
}
