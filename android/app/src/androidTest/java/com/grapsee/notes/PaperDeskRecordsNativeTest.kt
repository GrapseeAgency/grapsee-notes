package com.grapsee.notes
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID
import java.time.*

/** Invokes production Android SQLite and native file APIs, in a new isolated test
 * database and notebook, never the installed user's desk, notes, or settings. */
@RunWith(AndroidJUnit4::class)
class PaperDeskRecordsNativeTest{
    @Test fun allFortyAreActualSqliteFacesWithAtomicRollbackAndPortableOwnership(){
        val app=InstrumentationRegistry.getInstrumentation().targetContext.applicationContext
        val u=UUID.randomUUID().toString();val name="desk-proof-$u.db"
        var db=PaperDeskDatabase.isolated(app,name)
        val tmp=File(app.cacheDir,"desk-proof-"+u);require(tmp.mkdir())
        try{
            val art=app.assets.open("desk-records/slots-v1.json").use{strictLocalJsonObject(it.readBytes())}.getJSONArray("entries")
            assertEquals(40,art.length());for(i in 0 until art.length()){
                val f=db.face(art.getJSONObject(i).getString("id"),null,false);assertTrue(f.heading.isNotBlank());assertTrue(f.action.isNotBlank())}
            val aid=UUID.randomUUID().toString();val bid=UUID.randomUUID().toString()
            fun w(s:String,vararg a:Pair<String,Any?>)=PaperDeskWrite(s,mapOf(*a))
            var rev=db.currentRevision();rev=db.transact(rev,listOf(
                w("book.put","id" to bid,"title" to "Actual chosen book","page" to 3,"total" to 8),w("book.choose","id" to bid),
                w("session.add","id" to aid,"book" to bid,"day" to "2027-01-01","minutes" to 27)))
            val before=db.face("paper03:w02-09",null,false);assertEquals(.375,before.series.single(),.00001)
            assertTrue(runCatching{db.transact(rev-1,listOf(w("book.page","id" to bid,"page" to 4,"prior" to 3)))}.isFailure)
            assertTrue(runCatching{db.transact(rev,listOf(w("book.page","id" to bid,"page" to 4,"prior" to 3),w("book.remove","id" to bid)))}.isFailure)
            assertEquals(before,db.face("paper03:w02-09",null,false));db.close();db=PaperDeskDatabase.isolated(app,name)
            assertEquals(before,db.face("paper03:w02-09",null,false))
            val bridge=PaperDeskNoteBridge(app,db,File(tmp,"hooks"));bridge.enable()
            val book=Notebook(File(tmp,"note.json").toPath()).also{it.deskBeforeWrite=bridge::before}
            val initial=book.snapshot()
            val draft=Draft(null,"Actual chosen notebook","- [ ] First #Work\n- [ ] First #Work",checklist=true)
            val saved=book.commitDraft(initial,draft);val note=saved.notes.single();bridge.reconcile(saved)
            assertEquals(1,db.readCurrent("tag-notes",tag="#work").rows.size)
            val linked=book.linkOrdinaryRows(saved,note);bridge.reconcile(linked);val active=linked.notes.single()
            val tasks=bridge.tasks(active);assertEquals(2,tasks.map{it.id}.distinct().size);assertEquals(listOf(0,1),tasks.map{it.line})
            val next=book.setDeskTask(linked,active,1,"done","2027-01-10",tasks[1].id)
            bridge.reconcile(next);val n2=next.notes.single();val ts=db.tasksForNote(note.id)
            assertEquals("done",ts.single{it["id"]==tasks[1].id}["stage"]);assertNotNull(ts.single{it["id"]==tasks[1].id}["doneAt"])
            assertEquals("unknown",ts.single{it["id"]==tasks[0].id}["stage"])
            val portable=PaperDeskPortable(app);val bytes=portable.export(db,paperDeskOwners(next));val now=db.currentRevision()
            assertTrue(runCatching{portable.prepare(db,bytes,mapOf(note.id to paperDeskNoteRevision(note)),now)}.isFailure)
            assertEquals(now,db.currentRevision());val owners=mapOf(n2.id to paperDeskNoteRevision(n2))
            val tampered=JSONObject(String(bytes)).also{payload->
                val array=payload.getJSONObject("data").getJSONArray("tasks")
                val t=(0 until array.length()).map{array.getJSONArray(it)}.single{it.getString(0)==tasks[1].id}
                t.put(7,t.getLong(7)-1L)
            }
            assertTrue(runCatching{portable.prepare(db,strictLocalJsonBytes(tampered),owners,now,paperDeskOwners(next))}.isFailure)
            assertEquals(now,db.currentRevision())
            val proposal=portable.prepare(db,bytes,owners,now,paperDeskOwners(next));assertTrue(portable.apply(db,proposal,owners,paperDeskOwners(next)))
            assertArrayEquals(bytes,portable.export(db));assertTrue(runCatching{portable.apply(db,proposal,owners)}.isFailure)
            val corrupt=JSONObject(String(bytes)).apply{put("unexpected","no")}.toString().toByteArray()
            assertTrue(runCatching{portable.prepare(db,corrupt,owners,db.currentRevision())}.isFailure)
            assertArrayEquals(bytes,portable.export(db))
        }finally{db.close();app.deleteDatabase(name);tmp.deleteRecursively()}
    }
}
