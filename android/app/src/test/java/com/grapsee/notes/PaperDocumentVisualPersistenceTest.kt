package com.grapsee.notes

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PaperDocumentVisualPersistenceTest{
 @get:Rule val tmp=TemporaryFolder()
 private fun fixture()=javaClass.getResourceAsStream("/paper/visual-interoperability.json")!!.use{JSONObject(it.bufferedReader().readText())}
 private fun fixtureDraft():Draft{
  val f=fixture();val o=DraftCheckpointCodec.encodeDraftObject(Draft(null,"Artwork","Body")).put("version",10).put("visualAssets",f.getJSONObject("visualAssets"))
  val v=f.getJSONObject("noteDeltaForTest");for(k in v.keys())o.put(k,v.get(k))
  return DraftCheckpointCodec.decodeDraftObject(o).first
 }
 @Test fun realArtVisualTableSurvivesSaveRevisionRestoreAndIndependentReopen(){
  val d=fixtureDraft();val v=d.documentVisuals
  assertEquals("Snowboarding kitten",v.inline.single().visual.alt);assertTrue(v.cover!!.source===v.paper!!.source)
  val checkpoint=DraftCheckpointCodec.encodeDraftObject(d);assertEquals(1,checkpoint.getJSONObject("visualAssets").length())
  val file=tmp.root.resolve("notes.json");val store=Notebook(file.toPath());val s1=store.commitDraft(store.snapshot(),d)
  val n=s1.notes.single();assertEquals(v,n.documentVisuals)
  val noArt=Draft(n,n.title,n.body,documentVisuals=PaperDocumentVisuals())
  val s2=store.commitDraft(s1,noArt);assertTrue(s2.notes.single().documentVisuals.empty);assertEquals(v,s2.revisions.single().note.documentVisuals)
  assertEquals(1,JSONObject(file.readText()).getJSONObject("visualAssets").length())
  val restored=store.restoreRevision(s2,n.id,s2.revisions.single().id)
  assertEquals(v,restored.notes.single().documentVisuals);assertEquals(restored,Notebook(file.toPath()).snapshot())
 }
 @Test fun refusesDowngradeOrphansDanglingBadDimensionsAndDuplicatePlacement(){
  val base=DraftCheckpointCodec.encodeDraftObject(fixtureDraft());fun invalid(mod:(JSONObject)->Unit){
   val x=JSONObject(base.toString());mod(x);assertTrue(runCatching{DraftCheckpointCodec.decodeDraftObject(x)}.isFailure)}
  invalid{it.put("version",9)}
  invalid{it.getJSONObject("visualAssets").remove(it.getJSONObject("visualAssets").keys().next())}
  invalid{it.getJSONObject("coverVisual").put("displayWidth",201)}
  invalid{val rows=it.getJSONArray("inlineVisuals");rows.put(rows.getJSONObject(0))}
  invalid{it.remove("inlineVisuals");it.remove("coverVisual");it.remove("paperVisual")}
  invalid{it.getJSONObject("paperVisual").put("href","not-a-visual-field")}
 }
}
