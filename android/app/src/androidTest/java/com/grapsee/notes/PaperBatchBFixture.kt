package com.grapsee.notes

import android.content.Context
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** Only instrumentation uses this fresh synthetic real notebook. */
internal object PaperBatchBFixture {
    fun uuid(n:Int)=String.format(Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    private fun pdf():ByteArray{
        val doc=PdfDocument()
        return try{
            for(i in 1..2){
                val page=doc.startPage(PdfDocument.PageInfo.Builder(180,240,i).create())
                page.canvas.drawText("Synthetic launch brief — page $i",12f,22f,Paint().apply{textSize=12f})
                doc.finishPage(page)
            }
            ByteArrayOutputStream().use{out->doc.writeTo(out);out.toByteArray()}
        }finally{doc.close()}
    }
    private fun body(id:Int)=when(id){
        2->"# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again, even without a connection.\n\n## Before we ship\n- [x] Test offline search\n- [x] Review the new folder icons\n- [x] Check the dark theme\n- [ ] Choose the launch cover\n- [ ] Record the walkthrough"
        5->"- [x] Choose a destination\n- [x] Pack the small bag\n- [ ] Book train tickets"
        6->"- [x] Prepare project\n- [x] Confirm release notes\n- [x] Review assets\n- [x] Confirm launch time\n- [ ] Test the offline editor\n- [ ] Check the final labels\n- [ ] Confirm the checklist\n- [ ] Prepare support notes"
        9->"- [x] Read chapter one\n- [ ] Finish A Room of One’s Own\n- [ ] Write a short reflection"
        else->"Synthetic note for a real local collection."
    }
    private val tags=listOf("design" to 6,"launch" to 2,"meeting" to 4,"personal" to 0,"travel" to 5,"reading" to 1,"ideas" to 7,"research" to 3)
    private fun membership(id:Int,create:Boolean):List<String>{
        val m=linkedMapOf("design" to setOf(2,3,4,8,6,7,9),"launch" to setOf(2,3,6,7),"meeting" to setOf(3,100,101),
            "personal" to setOf(5,10,102,103,104,105),"travel" to setOf(10,106),"reading" to setOf(9,107,108,109),
            "ideas" to setOf(4,110,111),"research" to setOf(2,7,112,113,114))
        return m.filter{(key,ids)->id in ids&&!(create&&key=="design")}.keys.toList()
    }
    private fun media(c:Context,id:Int):JSONArray{
        val rows=JSONArray()
        if(id!=2&&id !in setOf(3,4,6,8,100,101,102,103))return rows
        val isPdf=id==2;val aid=uuid(2000+id)
        val name=if(isPdf)"Launch brief.pdf"else"Synthetic file.txt";val bytes=if(isPdf)pdf()else"Local fixture text".toByteArray()
        val file=File(File(c.filesDir,"editor-media").apply{mkdirs()},aid+"."+name.substringAfterLast('.'))
        file.writeBytes(bytes);val uri=FileProvider.getUriForFile(c,c.packageName+".editorfiles",file)
        check(c.contentResolver.openInputStream(uri)!!.use{it.readBytes()}.contentEquals(bytes))
        rows.put(JSONObject().put("id",aid).put("name",name).put("mime",if(isPdf)"application/pdf"else"text/plain").put("size",bytes.size.toLong()).put("uri",uri.toString()))
        return rows
    }
    fun seed(c:Context,create:Boolean):NotebookSnapshot {
        val file=c.filesDir.toPath().resolve("notes-v1.json")
        check(!java.nio.file.Files.exists(file))
        check(!File(c.filesDir,"saved-editor-draft.json").exists())
        val folders=JSONArray();val notes=JSONArray();val tagRows=JSONArray();val collections=JSONArray()
        val fs=listOf("Work" to 6,"Personal" to 5,"Journal" to 3,"Ideas" to 4,"Study" to 4,"Travel" to 2)
        fs.forEachIndexed{i,(name,_)->folders.put(JSONObject().put("id",name.lowercase()).put("name",name).put("art",i).put("color",0).put("icon",0).put("description","").put("cover",-1))}
        tags.filterNot{create&&it.first=="design"}.forEach{(name,color)->tagRows.put(JSONObject().put("id",name).put("name",name).put("color",color))}
        fun collection(id:String,name:String,desc:String,rules:List<Pair<String,String>>){
            collections.put(JSONObject().put("id",id).put("name",name).put("description",desc).put("tagIds",JSONArray())
                .put("requireAll",true).put("hasAttachments",false)
                .put("rules",JSONArray().apply{rules.forEach{(kind,value)->put(JSONObject().put("kind",kind).put("value",value))}}))
        }
        if(!create)collection("open-tasks","Open tasks","Unchecked items",listOf("CHECKLIST" to "open","LOCATION" to "active"))
        collection("with-files","With files","Has an attachment",listOf("ATTACHMENT" to "has"))
        collection("this-week","This week","Edited in the last 7 days",listOf("EDITED_WITHIN_DAYS" to "7"))
        val today=LocalDate.now();val current=System.currentTimeMillis()
        fun stamp(days:Long,h:Int,m:Int):Long{
            val desired=today.minusDays(days).atTime(h,m).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            // Keep actual edited-within-days rule truthful relative to the
            // runner clock. Never alter the OS clock to match a mock caption.
            return if(days==0L)minOf(desired,current-if(h>=20)60_000L else 120_000L)else desired
        }
        val idsInFolder=mutableMapOf<String,Int>()
        fun add(id:Int,title:String,folder:String,edited:Long,cover:Int?=null,pinned:Boolean=false,favorite:Boolean=false){
            val raw=body(id);val checklist=id in setOf(2,5,6,9);val rich=importLegacyRich(raw,checklist)
            check(validRichRuns(rich.text,rich.runs))
            val row=JSONObject().put("id",uuid(id)).put("title",title).put("body",rich.text).put("updatedAt",edited).put("createdAt",edited)
                .put("folderId",folder).put("pinned",pinned).put("favorite",favorite).put("archived",false)
                .put("tags",JSONArray(membership(id,create))).put("attachments",media(c,id)).put("viewedAt",JSONObject.NULL)
                .put("artIndex",JSONObject.NULL).put("checklist",checklist).put("committedDraftId",JSONObject.NULL)
                .put("richVersion",1).put("runs",richRunsJson(rich.runs)).put("legacyTextSource",raw)
                .put("themeIndex",JSONObject.NULL).put("paperColor",JSONObject.NULL).put("penColor",JSONObject.NULL).put("customCover",JSONObject.NULL)
            cover?.let{row.put("paperCoverIndex",it)}
            notes.put(row);idsInFolder[folder]=(idsInFolder[folder]?:0)+1
        }
        add(2,"Product Roadmap","work",stamp(0,20,24),pinned=true)
        add(3,"Meeting Notes","work",stamp(0,15,10),pinned=true)
        add(4,"Ideas & Experiments","work",stamp(1,23,46),favorite=true)
        add(8,"A river in bloom","work",stamp(3,16,21),cover=0,favorite=true)
        add(6,"Launch checklist","work",stamp(4,17,42),cover=1)
        add(7,"Design review","work",stamp(5,9,15),cover=2)
        add(5,"Weekend Plans","personal",stamp(1,18,30),favorite=true)
        add(9,"Reading list","study",stamp(6,19,0),cover=4)
        add(10,"Birds of the wetlands","travel",stamp(2,11,15),cover=3,favorite=true)
        var next=100
        for((name,count) in fs){
            val key=name.lowercase();val existing=idsInFolder[key]?:0
            for(i in existing until count){
                add(next,"$name notebook ${i+1}",key,if(next<=102)stamp(2,9,next-100)else stamp(18,12,(next-100)%60));next++
            }
        }
        val data=JSONObject().put("version",8).put("folders",folders).put("notes",notes).put("tags",tagRows).put("collections",collections).put("recentSearches",JSONArray())
        java.nio.file.Files.write(file,data.toString().toByteArray(),java.nio.file.StandardOpenOption.CREATE_NEW)
        val actual=Notebook(file).snapshot()
        check(actual.notes.size==24&&actual.tags.size==(if(create)7 else 8)&&actual.collections.size==(if(create)2 else 3))
        check(actual.notes.count{it.attachments.isNotEmpty()}==9)
        check(paperCollectionPreview(actual,listOf(PaperCollectionRule(PaperCollectionRuleKind.CHECKLIST,"open"),PaperCollectionRule(PaperCollectionRuleKind.LOCATION,"active")),true).size==4)
        check(collectionNotes(actual,"this-week").size==12)
        val count=mapOf("design" to 7,"launch" to 4,"meeting" to 3,"personal" to 6,"travel" to 2,"reading" to 4,"ideas" to 3,"research" to 5)
        check(actual.tags.all{tag->actual.notes.count{tag.id in it.tags}==count[tag.id]})
        return actual
    }
}
