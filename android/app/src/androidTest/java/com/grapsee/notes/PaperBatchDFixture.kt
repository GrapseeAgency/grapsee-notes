package com.grapsee.notes

import android.content.Context
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** Disposable instrumentation data: actual archived records, trash snapshots and
 * material versions. Never injects a notification/delivery, nor changes OS time. */
internal object PaperBatchDFixture {
    const val priorBody="# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again."
    const val currentBody="# January release\nThe first release should be available offline. The launch date is 15 January. Choose the final cover before shipping."
    fun uuid(n:Int)=String.format(Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    val archivedTitles=listOf("Summer ferry times","Bedtime stories","Lake house booking","Wetland field trip","Café shortlist","Notes from the cabin")
    val deletedTitles=listOf("Winter break","Breakfast club","Postcards from home","Habit tracker")
    val recentTitles=listOf("Product Roadmap","Meeting Notes","Ideas & Experiments","Weekend Plans","Birds of the wetlands","A river in bloom","Launch checklist")
    val recentIds=listOf(2,3,4,5,10,8,6)
    private val zone get()=ZoneId.systemDefault()
    fun stamp(day:Int,h:Int,m:Int)=LocalDate.of(2026,12,day).atTime(h,m).atZone(zone).toInstant().toEpochMilli()
    fun seed(c:Context):NotebookSnapshot{
        val path=c.filesDir.toPath().resolve("notes-v1.json")
        check(!Files.exists(path));check(!File(c.filesDir,"saved-editor-draft.json").exists())
        check(!File(c.filesDir,"reminders-v1.json").exists())
        val folders=JSONArray()
        val names=listOf("Work","Personal","Journal","Ideas","Study","Travel")
        names.forEachIndexed{i,name->folders.put(JSONObject().put("id",name.lowercase()).put("name",name).put("art",i).put("color",0).put("icon",0).put("description","").put("cover",-1))}
        val tags=JSONArray().put(JSONObject().put("id","launch").put("name","launch").put("color",2)).put(JSONObject().put("id","design").put("name","design").put("color",6))
        val collections=JSONArray()
        listOf(Triple("launch-plan","Launch plan",listOf("launch")),Triple("design-notes","Design notes",listOf("design")),Triple("open-tasks","Open checklists",emptyList())).forEach{(id,name,t)->
            val row=JSONObject().put("id",id).put("name",name).put("description","Local test collection").put("tagIds",JSONArray(t)).put("requireAll",false).put("hasAttachments",false)
            if(id=="open-tasks")row.put("rules",JSONArray().put(JSONObject().put("kind","CHECKLIST").put("value","open")))
            collections.put(row)
        }
        fun media(id:Int,name:String,value:String,added:Long):JSONObject{
            val bytes=value.toByteArray(Charsets.UTF_8)
            val f=File(File(c.filesDir,"editor-media").apply{mkdirs()},uuid(id)+".txt")
            f.writeBytes(bytes)
            val uri=FileProvider.getUriForFile(c,c.packageName+".editorfiles",f)
            check(c.contentResolver.openInputStream(uri)!!.use{it.readBytes()}.contentEquals(bytes))
            return JSONObject().put("id",uuid(id)).put("name",name).put("mime","text/plain").put("size",bytes.size.toLong()).put("uri",uri.toString()).put("addedAt",added).put("sourceKind","FILE")
        }
        val currentFile=media(2002,"Current launch.txt","Current launch attachment — v5",stamp(28,20,24))
        val oldFile=media(2102,"Prior launch.txt","Prior launch attachment — v4",stamp(28,18,10))
        val archivedFile=media(2040,"Ferry ticket.txt","Synthetic ferry booking attachment",stamp(1,8,0))
        val deletedFile=media(2060,"Winter itinerary.txt","Synthetic deleted note attachment — restore retains bytes",stamp(25,10,0))
        fun row(id:Int,title:String,folder:String,edited:Long,raw:String,cover:Int?=null,star:Boolean=false,
                pinned:Boolean=false,archivedAt:Long?=null,checklist:Boolean=false,tagIds:List<String> = emptyList(),
                files:List<JSONObject> = emptyList()):JSONObject{
            val rich=importLegacyRich(raw,checklist);check(validRichRuns(rich.text,rich.runs))
            return JSONObject().put("id",uuid(id)).put("title",title).put("body",rich.text).put("updatedAt",edited).put("createdAt",edited)
                .put("folderId",folder).put("pinned",pinned).put("favorite",star).put("archived",archivedAt!=null).put("tags",JSONArray(tagIds))
                .put("attachments",JSONArray(files)).put("viewedAt",JSONObject.NULL).put("artIndex",JSONObject.NULL)
                .put("checklist",checklist).put("committedDraftId",JSONObject.NULL).put("richVersion",1).put("runs",richRunsJson(rich.runs))
                .put("legacyTextSource",raw).put("themeIndex",JSONObject.NULL).put("paperColor",JSONObject.NULL).put("penColor",JSONObject.NULL).put("customCover",JSONObject.NULL)
                .apply{cover?.let{put("paperCoverIndex",it)};archivedAt?.let{put("archivedAt",it)}}
        }
        val notes=JSONArray()
        notes.put(row(2,recentTitles[0],"work",stamp(28,20,24),currentBody,5,pinned=true,tagIds=listOf("launch","design"),files=listOf(currentFile)))
        notes.put(row(3,recentTitles[1],"work",stamp(28,15,10),"Discuss the product review. Check local version history.",6,pinned=true,tagIds=listOf("design")))
        notes.put(row(4,recentTitles[2],"ideas",stamp(27,23,46),"Explore a new local notebook idea.",7,star=true))
        notes.put(row(5,recentTitles[3],"personal",stamp(27,18,30),"Book train tickets and set a private local reminder.",8,star=true))
        notes.put(row(10,recentTitles[4],"study",stamp(26,11,15),"Kingfisher field note.",3,star=true))
        notes.put(row(8,recentTitles[5],"journal",stamp(25,16,21),"A quiet river in bloom.",0,star=true))
        notes.put(row(6,recentTitles[6],"work",stamp(24,17,42),"- [ ] Choose the final launch cover\n- [ ] Check offline search\n- [x] Review the beta\n- [x] Confirm the first release",1,checklist=true,tagIds=listOf("launch")))
        for(i in 0..16)notes.put(row(100+i,"Local page "+(i+1),names[i%6].lowercase(),stamp(20-i,9,i),"Private synthetic notebook page "+(i+1)))
        val archiveDays=listOf(22,19,18,15,11,7);val archiveCovers=listOf(0,4,10,3,9,7)
        archivedTitles.forEachIndexed{i,title->
            val date=stamp(archiveDays[i],9,15)
            // Distinct truthful fixture edit timestamps in the opposite
            // order; actual archive chronology is the approved six dates.
            val edited=stamp(1+i,8,0)
            notes.put(row(40+i,title,if(i==0)"travel"else "journal",edited,"Archived synthetic page: "+title,archiveCovers[i],archivedAt=date,
                files=if(i==0)listOf(archivedFile)else emptyList()))
        }
        val deleted=JSONArray()
        val daysAgo=listOf(3L,11L,19L,28L);val deletedCovers=listOf(7,9,10,6)
        deletedTitles.forEachIndexed{i,title->
            val time=LocalDate.now(zone).minusDays(daysAgo[i]).atTime(10,0).atZone(zone).toInstant().toEpochMilli()
            deleted.put(JSONObject().put("note",row(60+i,title,"personal",time,"Deleted synthetic page: "+title,deletedCovers[i],tagIds=if(i==0)listOf("design")else emptyList(),files=if(i==0)listOf(deletedFile)else emptyList())).put("deletedAt",time))
        }
        val revisions=JSONArray()
        val times=listOf(stamp(28,18,10),stamp(27,16,17),stamp(24,9,0),stamp(22,14,20))
        val bodies=listOf(priorBody,"# January release\nPrepare a native review.","# Product direction\nReview the first local prototype.","# Draft\nCapture ideas in the notebook.")
        times.forEachIndexed{i,time->
            revisions.put(JSONObject().put("id",uuid(500+i)).put("capturedAt",time)
                .put("note",row(2,recentTitles[0],"work",time,bodies[i],5,pinned=true,tagIds=listOf("launch","design"),files=if(i==0)listOf(oldFile)else emptyList())))
        }
        val root=JSONObject().put("version",10).put("folders",folders).put("notes",notes).put("tags",tags).put("collections",collections)
            .put("recentSearches",JSONArray()).put("deletedNotes",deleted).put("revisions",revisions)
        Files.write(path,root.toString().toByteArray(),StandardOpenOption.CREATE_NEW)
        val s=Notebook(path).snapshot()
        check(s.notes.count{!it.archived}==24&&s.notes.count{it.archived}==6&&s.deletedNotes.size==4&&s.revisions.size==4&&s.collections.size==3)
        check(s.notes.count{!it.archived&&(it.pinned||it.favorite)}==6)
        check(s.revisions.first().note.attachments.single().id==uuid(2102))
        check(!File(c.filesDir,"reminders-v1.json").exists())
        return s
    }
}
