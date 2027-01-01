package com.grapsee.notes
import java.nio.file.Files
import java.nio.file.Path
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
class PaperDescriptiveSearchTest {
 @Test fun realStarterMatchesDescriptionsAndCannotUseConflictingIdentity(){
  val base=listOf(Path.of("src/main/assets/paper_asset_catalog"),Path.of("android/app/src/main/assets/paper_asset_catalog")).first{Files.exists(it)}
  val h=PaperSearchHints.decode(Files.readAllBytes(base.resolve("paper-asset-search-metadata-v1.json")))
  val arr=JSONObject(String(Files.readAllBytes(base.resolve("starter/manifest.json")), Charsets.UTF_8)).getJSONArray("entries")
  val entries=(0 until arr.length()).map{i->val o=arr.getJSONObject(i);val a=o.getJSONArray("roles");PaperAssetEntry(o.getString("id"),o.getString("title"),o.getString("category"),(0 until a.length()).map{a.getString(it)}.toSet(),o.getString("sourceSHA256"),o.getString("sourceName"),o.getString("sha256"),o.getInt("width"),o.getInt("height"),o.getInt("byteCount"))}
  val s=PaperAssetCatalogSnapshot(entries,emptyList(),h);val q=s.search("snowbaording kitty","sticker").first()
  assertEquals("Snowboarding kitten",q.title);assertEquals(q.id,s.search("স্নোবোর্ডিং বিড়াল","sticker").first().id)
  assertEquals(s.search("CAFÉ balcony","folder"),s.search("balcony cafe","folder"));assertTrue(s.search("balcony cafe","folder").isNotEmpty())
  assertTrue(s.search("snowboarding kitten","cover").isEmpty());assertTrue(s.search("qzxv wvvj").isEmpty())
  val conflict=q.copy(title="An untouched note",sourceSHA256="a".repeat(64),sourceName="Local handdrawn")
  assertTrue(PaperAssetCatalogSnapshot(listOf(conflict),emptyList(),h).search("snowboarding").isEmpty())
  assertTrue(runCatching{PaperSearchHints.decode("{\"version\":1,\"version\":1}".toByteArray())}.isFailure)
 }
}
