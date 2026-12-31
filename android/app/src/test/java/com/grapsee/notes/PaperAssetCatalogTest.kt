package com.grapsee.notes

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.nio.file.Files
import java.nio.file.Path
import java.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperAssetCatalogTest {
    @get:Rule val temporary=TemporaryFolder()
    private val root get()=temporary.root.toPath().resolve("packs")
    private val base get()=listOf(Path.of("src/main/assets/paper_asset_catalog"),Path.of("android/app/src/main/assets/paper_asset_catalog")).first{Files.exists(it)}
    private val starter get()=base.resolve("starter")
    private val art=Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAGUlEQVR4nGP4z8AAREDAyMTcwMTCBuGAAABCygOQ36kGlwAAAABJRU5ErkJggg==")
    private fun store(free:Long=Long.MAX_VALUE)=PaperAssetCatalogStore(root,Files.readAllBytes(starter.resolve("manifest.json")),
        {name->Files.newInputStream(starter.resolve("art").resolve(name))},Files.readAllBytes(base.resolve("available-packs.json")),{free})
    private fun row(id:String="fixture:art",name:String="Synthetic fixture",png:ByteArray=art)=JSONObject()
        .put("id",id).put("title",name).put("category","fixture").put("roles",JSONArray(listOf("sticker")))
        .put("sourceSHA256",paperAssetSha256(png)).put("sourceName","Synthetic host test").put("sha256",paperAssetSha256(png))
        .put("width",2).put("height",3).put("byteCount",png.size)
    private fun pack(id:String="fixture-pack",rows:List<JSONObject> = listOf(row()),payload:List<ByteArray> = listOf(art),extra:ByteArray=byteArrayOf()):ByteArray {
        val manifest=JSONObject().put("format","grapsee-paper-asset-catalog").put("version",1).put("packId",id).put("title","Fixture pack")
            .put("entries",JSONArray(rows))
        val bytes=strictLocalJsonBytes(manifest)
        return ByteArrayOutputStream().also{out->DataOutputStream(out).use{d->d.write(PaperAssetCatalogStore.magic);d.writeInt(bytes.size);d.write(bytes);payload.forEach{d.write(it)};d.write(extra)}}.toByteArray()
    }
    private fun reject(block:()->Unit){try{block();fail("Expected pack rejection")}catch(_:Exception){}}
    private fun noPartial(){if(Files.exists(root))Files.newDirectoryStream(root).use{assertFalse(it.any{p->p.fileName.toString().startsWith(".stage-")})}}
    @Test fun actualBundledCatalogDecodesAllUniqueSourceArt(){
        val store=store();val s=store.snapshot()
        assertEquals(82,s.items.size);assertEquals(82,s.items.map{it.id}.distinct().size)
        assertEquals(25,s.search(category="winter-kittens").size)
        assertEquals(25,s.search(category="marine").size)
        assertEquals(12,s.search(role="folder").size);assertEquals(8,s.search(role="cover").size)
        assertEquals(74,s.search(role="sticker").size)
        assertTrue(s.search(query="snowboarding",role="sticker").any{it.title=="Snowboarding kitten"})
        assertEquals(10_158_410,s.items.sumOf{it.byteCount})
        for(e in s.items){
            val b=store.load(e);assertEquals(e.sha256,paperAssetSha256(b))
            if("sticker" in e.roles)assertEquals(e.sha256,store.loadSticker(e).sha256)
            if("folder" in e.roles||"cover" in e.roles)assertArrayEquals(b,store.loadCover(e).bytes())
        }
        assertFalse(Files.exists(root)) // read-only catalog does not create private storage
    }
    @Test fun actualInstallReopenSelectionAndRemoveKeepsEmbeddedBytes(){
        val catalog=store();val before=catalog.snapshot()
        val actual=catalog.install(ByteArrayInputStream(pack()))
        assertTrue(actual.installed);assertFalse(actual.bundled);assertEquals(1,actual.entryCount)
        val reopened=store()
        val after=reopened.snapshot();assertEquals(before.items.size+1,after.items.size)
        val e=after.items.single{it.id=="fixture:art"}
        val embedded=reopened.loadSticker(e);assertArrayEquals(art,embedded.bytes())
        val draft=Draft(null,"","").addSticker(embedded)!!
        reject{reopened.install(ByteArrayInputStream(pack()))}
        assertFalse(reopened.remove(actual.copy(title="Stale")))
        assertTrue(reopened.remove(actual))
        val fresh=store();assertEquals(before.items,fresh.snapshot().items)
        reject{fresh.load(e)}
        assertArrayEquals(art,draft.stickers.single().art.bytes())
        assertFalse(fresh.remove(actual));noPartial()
    }
    @Test fun malformedConflictTruncationTrailingAndLowStorageNeverPublish(){
        val catalog=store();val before=catalog.snapshot()
        val corrupt=art.copyOf();corrupt[30]=(corrupt[30].toInt() xor 1).toByte()
        val variants=listOf(
            pack(payload=listOf(corrupt)),
            pack(payload=listOf(art.copyOf(art.size-1))),
            pack(extra=byteArrayOf(0)),
            pack(rows=listOf(row(),row()),payload=listOf(art,art)),
            pack(rows=listOf(row(id="../outside"))),
            pack(rows=listOf(row().put("width",513))),
            pack(rows=listOf(row().put("byteCount",PaperAssetPackLimits.bytes))),
            pack(rows=listOf(row().put("path","../../outside"))),
            pack(id="starter")
        )
        for(bytes in variants){reject{catalog.install(ByteArrayInputStream(bytes))};assertEquals(before,catalog.snapshot());noPartial()}
        val real=before.items.first()
        reject{catalog.install(ByteArrayInputStream(pack(rows=listOf(row(id=real.id)))))}
        assertEquals(before,catalog.snapshot());assertFalse(Files.exists(temporary.root.toPath().resolve("outside")))
        val low=store(0)
        reject{low.install(ByteArrayInputStream(pack()))};assertEquals(before,low.snapshot());noPartial()
    }

    @Test fun exactConsumedNativeTinyPackRejectsCorruptThenInstallsAndReopens(){
        val path=listOf(Path.of("src/androidTest/assets/paper-qa-coastal-two.gpaperpack"),Path.of("android/app/src/androidTest/assets/paper-qa-coastal-two.gpaperpack")).first{Files.exists(it)}
        val bytes=Files.readAllBytes(path);assertEquals(63463,bytes.size);assertEquals("ad27408070a03ebfe754109f64200c3236896c0d7d3339fee58d9ce6d86b3e90",paperAssetSha256(bytes))
        val catalog=store();val before=catalog.snapshot()
        val corrupt=bytes.copyOf().also{it[it.lastIndex]=(it.last().toInt() xor 1).toByte()}
        reject{catalog.install(ByteArrayInputStream(corrupt))};assertEquals(before,catalog.snapshot());noPartial()
        val installed=catalog.install(ByteArrayInputStream(bytes));assertEquals("qa-coastal-two-001",installed.id);assertTrue(installed.installed)
        assertEquals(2,installed.entryCount);assertEquals(62394L,installed.byteCount);assertEquals("9601cfdd8127cfd30272c3bf434e819d2da34504f832b123ec1464e71301cb33",installed.manifestSha256)
        val reopened=store();val after=reopened.snapshot();assertEquals(before.items.size+2,after.items.size);assertEquals(installed,after.packs.single{it.id==installed.id})
        val sticker=after.items.single{it.id=="sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c01"}
        val folder=after.items.single{it.id=="sheet:44a2217105031f06680fe9cccf60995621ebcf43d7c4fc31c19bb769dde97835:r01c02"}
        assertEquals("3cb35766076d41aed378f93499eab6f183a4d190db65821d4b8febb9b844ea4e",paperAssetSha256(reopened.loadSticker(sticker).bytes()))
        assertEquals("181d65d5ec80d6332a5dc4d23c95db6611202e5439aaabfc19cbeb0fe7d6002a",paperAssetSha256(reopened.loadCover(folder).bytes()))
        assertTrue(reopened.remove(installed));assertEquals(before,store().snapshot());noPartial()
    }

    @Test fun actualSuppliedOfflinePacksInstallReopenRemoveWithoutLosingSelectedNoteOrFolderArt(){
        val catalog=store();val before=catalog.snapshot()
        val fixtureBase=listOf(Path.of("src/androidTest/assets/paper_asset_fixture"),Path.of("android/app/src/androidTest/assets/paper_asset_fixture")).first{Files.exists(it)}
        val knownMail=before.packs.single{it.id=="sheet-mail100-001"}
        assertFalse(knownMail.installed)
        val mail=Files.newInputStream(fixtureBase.resolve("sheet-mail100-001.gpaperpack")).use{catalog.install(it)}
        assertEquals(knownMail.copy(installed=true),mail)
        val after=catalog.snapshot();assertEquals(170,after.items.size)
        val originalIds=before.items.map{it.id}.toSet()
        val newSticker=after.items.first{it.id !in originalIds&&"sticker" in it.roles}
        val selected=catalog.loadSticker(newSticker)
        val bookPath=temporary.root.toPath().resolve("actual-selection.json")
        val book=Notebook(bookPath);val committed=book.commitDraft(book.snapshot(),Draft(null,"Real artwork","").addSticker(selected)!!)
        val knownFolder=catalog.snapshot().packs.single{it.id=="sheet-folder98-001"}
        assertFalse(knownFolder.installed)
        val folder=Files.newInputStream(fixtureBase.resolve("sheet-folder98-001.gpaperpack")).use{catalog.install(it)}
        assertEquals(knownFolder.copy(installed=true),folder)
        val afterFolder=catalog.snapshot();val mailIds=after.items.map{it.id}.toSet()
        val newFolder=afterFolder.items.first{it.id !in mailIds&&"folder" in it.roles}
        val cover=catalog.loadCover(newFolder);val exact=catalog.load(newFolder)
        val typed=book.updateFolderAppearance(committed,committed.folders.first(),0,0,-1,null,cover,newFolder.id,newFolder.sha256)
        assertEquals(newFolder.id,typed.folders.first().catalogArtworkID)
        assertArrayEquals(exact,typed.folders.first().customCover!!.bytes())
        val reopened=store();assertTrue(reopened.remove(mail));assertTrue(reopened.remove(folder))
        val finalCatalog=reopened.snapshot()
        assertEquals(before.items,finalCatalog.items)
        assertFalse(finalCatalog.packs.single{it.id==mail.id}.installed);assertFalse(finalCatalog.packs.single{it.id==folder.id}.installed)
        reject{reopened.load(newSticker)};reject{reopened.load(newFolder)}
        val persisted=Notebook(bookPath).snapshot()
        assertEquals(typed,persisted);assertArrayEquals(selected.bytes(),persisted.notes.single().stickers.single().art.bytes())
        assertArrayEquals(exact,persisted.folders.first().customCover!!.bytes())
        assertArrayEquals(Files.readAllBytes(bookPath),book.validatedExportBytes(persisted))
        noPartial()
    }

    @Test fun actualTwoInstancesReinstallSamePngDifferentRoleCannotAuthorizeOldSelection(){
        val first=store()
        val originalRow=row().put("roles",JSONArray(listOf("sticker","folder")))
        val installed=first.install(ByteArrayInputStream(pack(rows=listOf(originalRow))))
        val stale=first.snapshot().items.single{it.id=="fixture:art"}
        assertArrayEquals(art,first.loadSticker(stale).bytes())
        val other=store();assertTrue(other.remove(installed))
        val changed=row(name="Changed title").put("roles",JSONArray(listOf("cover")))
        other.install(ByteArrayInputStream(pack(rows=listOf(changed))))
        // Same file/digest may still satisfy a lazy thumbnail, but it cannot
        // authorize a stale explicit sticker/folder-cover Apply.
        assertArrayEquals(art,first.load(stale))
        reject{first.loadSticker(stale)}
        reject{first.loadCover(stale)}
        val current=first.snapshot().items.single{it.id=="fixture:art"}
        assertEquals(setOf("cover"),current.roles);assertEquals("Changed title",current.title)
        assertArrayEquals(art,first.loadCover(current).bytes())
    }

    @Test fun actualInterruptedPrivatePackStagesOnlyCleanOnExplicitInstall(){
        Files.createDirectories(root)
        val stage=root.resolve(".stage-"+java.util.UUID.randomUUID().toString())
        val removed=root.resolve(".removed-"+java.util.UUID.randomUUID().toString())
        val unrelated=root.resolve(".stage-not-a-uuid")
        listOf(stage,removed,unrelated).forEach{Files.createDirectory(it);Files.write(it.resolve("bytes"),byteArrayOf(7,8,9))}
        val note=temporary.root.toPath().resolve("user-note.json");Files.write(note,byteArrayOf(1,2,3,4))
        Files.createSymbolicLink(stage.resolve("nested-link"),note)
        val external=root.resolve(".stage-"+java.util.UUID.randomUUID().toString())
        Files.createSymbolicLink(external,temporary.root.toPath())
        val catalog=store()
        catalog.snapshot()
        assertTrue(Files.exists(stage));assertTrue(Files.exists(removed));assertTrue(Files.exists(unrelated));assertTrue(Files.isSymbolicLink(external))
        val pack=catalog.install(ByteArrayInputStream(pack()))
        assertFalse(Files.exists(stage));assertFalse(Files.exists(removed));assertTrue(Files.exists(unrelated));assertTrue(Files.isSymbolicLink(external))
        assertArrayEquals(byteArrayOf(7,8,9),Files.readAllBytes(unrelated.resolve("bytes")))
        assertArrayEquals(byteArrayOf(1,2,3,4),Files.readAllBytes(note))
        assertTrue(catalog.remove(pack));assertArrayEquals(byteArrayOf(1,2,3,4),Files.readAllBytes(note))
    }
    @Test fun laterKnownDescriptorConflictsKeepExactLocalPackAndEmbeddedArtworkUntilExplicitRemove(){
        val old=store();val localRow=row(id="fixture:local",name="Local alternate").put("roles",JSONArray(listOf("sticker","folder")))
        val local=old.install(ByteArrayInputStream(pack(rows=listOf(localRow))))
        val stale=old.snapshot().items.single{it.id=="fixture:local"}
        val selected=old.loadSticker(stale);val selectedCover=old.loadCover(stale)
        val bookPath=temporary.root.toPath().resolve("descriptor-upgrade-note.json")
        val book=Notebook(bookPath)
        val saved=book.commitDraft(book.snapshot(),Draft(null,"Preserved","Exact writing").addSticker(selected)!!.withCover(null,selectedCover)!!)
        val notebookBytes=Files.readAllBytes(bookPath)
        val oldDir=root.resolve("pack-fixture-pack")
        val manifestBytes=Files.readAllBytes(oldDir.resolve("manifest.json"))
        val imagePath=oldDir.resolve("art").resolve(stale.sha256+".png");val imageBytes=Files.readAllBytes(imagePath)
        val verifiedWire=pack(rows=listOf(row(id="fixture:official",name="Verified fixture")))
        val raw=java.io.DataInputStream(ByteArrayInputStream(verifiedWire)).use{
            val magic=ByteArray(PaperAssetCatalogStore.magic.size);it.readFully(magic)
            assertArrayEquals(PaperAssetCatalogStore.magic,magic)
            ByteArray(it.readInt()).also{bytes->it.readFully(bytes)}
        }
        val verifiedDigest=paperAssetSha256(raw);assertNotEquals(local.manifestSha256,verifiedDigest)
        val available=strictLocalJsonBytes(JSONObject().put("format","grapsee-paper-available-packs").put("version",1)
            .put("packs",JSONArray(listOf(JSONObject().put("packId",local.id).put("title","Fixture pack").put("entryCount",1)
                .put("byteCount",art.size).put("manifestSha256",verifiedDigest)))))
        val upgraded=PaperAssetCatalogStore(root,Files.readAllBytes(starter.resolve("manifest.json")),
            {name->Files.newInputStream(starter.resolve("art").resolve(name))},available)
        val snapshot=upgraded.snapshot();val conflict=snapshot.packs.single{it.id==local.id}
        assertTrue(conflict.installed);assertNotNull(conflict.problem);assertEquals(local.manifestSha256,conflict.manifestSha256)
        assertEquals(82,snapshot.items.size);assertFalse(snapshot.items.contains(stale))
        reject{upgraded.loadSticker(stale)};reject{upgraded.loadCover(stale)}
        reject{upgraded.install(ByteArrayInputStream(verifiedWire))}
        assertArrayEquals(manifestBytes,Files.readAllBytes(oldDir.resolve("manifest.json")));assertArrayEquals(imageBytes,Files.readAllBytes(imagePath))
        assertArrayEquals(notebookBytes,Files.readAllBytes(bookPath));assertEquals(saved,Notebook(bookPath).snapshot())
        assertFalse(upgraded.remove(local));assertTrue(upgraded.remove(conflict));assertFalse(Files.exists(oldDir))
        val current=upgraded.install(ByteArrayInputStream(verifiedWire));assertTrue(current.installed);assertNull(current.problem)
        assertEquals(verifiedDigest,current.manifestSha256)
        assertArrayEquals(art,upgraded.loadSticker(upgraded.snapshot().items.single{it.id=="fixture:official"}).bytes())
        reject{upgraded.loadSticker(stale)}
        val reopened=Notebook(bookPath).snapshot();assertEquals(saved,reopened)
        assertArrayEquals(selected.bytes(),reopened.notes.single().stickers.single().art.bytes())
        assertArrayEquals(selectedCover.bytes(),reopened.notes.single().customCover!!.bytes())
        assertArrayEquals(notebookBytes,Files.readAllBytes(bookPath));noPartial()
    }

}
