package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** Instrumentation-only real local data. No production sample/fixture route. */
internal object PaperBatchCFixture {
    fun uuid(n:Int)=String.format(Locale.ROOT,"00000000-0000-4000-8000-%012x",n)
    private fun sha(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    private fun fixtureAsset(test:Context,name:String,expect:String):ByteArray=
        test.assets.open(name).use{it.readBytes()}.also{check(sha(it)==expect)}
    private fun png(bitmap:Bitmap):ByteArray=try{
        ByteArrayOutputStream().use{out->check(bitmap.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}
    }finally{bitmap.recycle()}
    private fun smallImage(index:Int):ByteArray{
        val b=Bitmap.createBitmap(96,96,Bitmap.Config.ARGB_8888)
        val c=Canvas(b);c.drawColor(Color.rgb(225-index*3,238-index,217+index))
        val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.rgb(28+index*8,80+index*7,135);style=Paint.Style.FILL}
        c.drawCircle(30f+index,46f,17f,paint)
        return png(b)
    }
    private fun pdf(name:String,pages:Int):ByteArray{
        val doc=PdfDocument()
        return try{
            val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.rgb(35,52,65);textSize=22f}
            for(i in 1..pages){
                val page=doc.startPage(PdfDocument.PageInfo.Builder(612,792,i).create())
                page.canvas.drawText(name,36f,70f,paint);page.canvas.drawText("Synthetic local document — page $i of $pages",36f,110f,paint)
                doc.finishPage(page)
            }
            ByteArrayOutputStream().use{out->doc.writeTo(out);out.toByteArray()}
        }finally{doc.close()}
    }
    /** Real synthetic document image input for native scanner import / OCR.
     * Not a baked camera or a copy of a reference UI. */
    fun scanPages():List<ByteArray> = (1..2).map{page->
        val b=Bitmap.createBitmap(1100,1510,Bitmap.Config.ARGB_8888)
        val c=Canvas(b);c.drawColor(Color.rgb(121,118,108))
        val ink=Color.rgb(35,52,65)
        val brush=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.rgb(255,254,249)}
        c.drawRect(45f,55f,1055f,1455f,brush)
        fun line(value:String,x:Float,y:Float,size:Float,bold:Boolean=false,serif:Boolean=false){
            brush.color=ink;brush.textSize=size
            brush.typeface=Typeface.create(if(serif)"serif" else "sans-serif",if(bold)Typeface.BOLD else Typeface.NORMAL)
            c.drawText(value,x,y,brush)
        }
        line("Grapsee",105f,140f,43f,true);line("28 DEC 2026",790f,140f,24f,true)
        brush.color=ink;brush.strokeWidth=3f;c.drawLine(105f,180f,995f,180f,brush)
        line("Launch brief",105f,295f,82f,true,true)
        line("Grapsee Notes   /   January release",105f,365f,34f,true)
        line("What we are testing",105f,500f,44f,true)
        line("Can a new reader find a page from last week?",105f,570f,32f)
        line("Try the folder view, search and tags with a full library.",105f,620f,31f)
        line("Repeat the same steps without a connection.",105f,670f,32f)
        line("Final review",105f,805f,44f,true)
        listOf("Readability in both themes","Pen pressure and palm rejection","Opening a scan from a note").forEachIndexed{i,t->
            val y=880f+i*82
            brush.style=Paint.Style.STROKE;brush.strokeWidth=3f;c.drawRect(108f,y-25,134f,y+1,brush);brush.style=Paint.Style.FILL
            line(t,158f,y,34f)
        }
        line("Ready for review",105f,1240f,41f,true,true)
        brush.color=ink;c.drawLine(105f,1310f,995f,1310f,brush)
        line("Product team",105f,1390f,29f,true);line("$page / 2",930f,1390f,29f)
        png(b)
    }
    private data class Media(val id:Int,val name:String,val mime:String,val bytes:ByteArray,val kind:NoteAttachmentKind,val added:Long)
    fun seed(c:Context,test:Context):NotebookSnapshot {
        val path=c.filesDir.toPath().resolve("notes-v1.json")
        check(!Files.exists(path));check(!File(c.filesDir,"saved-editor-draft.json").exists())
        // Actual fixture timestamps use the approved historical date, paired
        // with the iPhone fixture. The production clock and OS are unchanged.
        val today=LocalDate.of(2026,12,28);val zone=ZoneId.systemDefault()
        fun stamp(dayOffset:Long,h:Int,m:Int):Long=
            today.minusDays(dayOffset).atTime(h,m).atZone(zone).toInstant().toEpochMilli()
        val folders=JSONArray()
        listOf("Work","Personal","Journal","Ideas","Study","Travel").forEachIndexed{i,name->
            folders.put(JSONObject().put("id",name.lowercase()).put("name",name).put("art",i)
                .put("color",0).put("icon",0).put("description","").put("cover",-1))
        }
        val tags=JSONArray().put(JSONObject().put("id","launch").put("name","launch").put("color",2))
            .put(JSONObject().put("id","design").put("name","design").put("color",6))
        val notes=JSONArray()
        val imageA=fixtureAsset(test,"paper-batch-c-kingfisher.png","4522a32629318ea8ea895a7dfe6a017f0036885513a3317636580d2938b027ca")
        val imageB=fixtureAsset(test,"paper-batch-c-boat.png","066c616e52e85a0b7d30bdd468fccb02f6150686a3d336d68c7a5562d722794c")
        val audio=fixtureAsset(test,"paper-batch-c-audio.m4a","6f4ba31d549d7550c1de6de51a55771f7529c0fcff58ae77a626818fa604a1d8")
        val daisy=c.resources.openRawResource(R.drawable.paper_book1l).use{it.readBytes()}
        val mediaDir=File(c.filesDir,"editor-media").apply{mkdirs()}
        fun attachments(media:List<Media>):JSONArray=JSONArray().apply{
            media.forEach{item->
                val id=uuid(item.id)
                val file=File(mediaDir,id+"."+item.name.substringAfterLast('.'));file.writeBytes(item.bytes)
                val uri=FileProvider.getUriForFile(c,c.packageName+".editorfiles",file)
                check(c.contentResolver.openInputStream(uri)!!.use{it.readBytes()}.contentEquals(item.bytes))
                put(JSONObject().put("id",id).put("name",item.name).put("mime",item.mime)
                    .put("size",item.bytes.size.toLong()).put("uri",uri.toString()).put("addedAt",item.added).put("sourceKind",item.kind.name))
            }
        }
        fun add(id:Int,title:String,folder:String,edited:Long,raw:String,kind:Boolean=false,cover:Int?=null,
                pinned:Boolean=false,tagIds:List<String> = emptyList(),media:List<Media> = emptyList(),due:Long?=null){
            val rich=importLegacyRich(raw,kind);check(validRichRuns(rich.text,rich.runs))
            val row=JSONObject().put("id",uuid(id)).put("title",title).put("body",rich.text).put("updatedAt",edited).put("createdAt",edited)
                .put("folderId",folder).put("pinned",pinned).put("favorite",false).put("archived",false).put("tags",JSONArray(tagIds))
                .put("attachments",attachments(media)).put("viewedAt",JSONObject.NULL).put("artIndex",JSONObject.NULL)
                .put("checklist",kind).put("committedDraftId",JSONObject.NULL).put("richVersion",1).put("runs",richRunsJson(rich.runs))
                .put("legacyTextSource",raw).put("themeIndex",JSONObject.NULL).put("paperColor",JSONObject.NULL).put("penColor",JSONObject.NULL).put("customCover",JSONObject.NULL)
            cover?.let{row.put("paperCoverIndex",it)};due?.let{row.put("checklistDueAt",it)}
            notes.put(row)
        }
        val product="# January release\nThe launch date is 15 January. The first release should make it easy to capture an idea and find it again, even without a connection.\n\n## Before we ship\n- [x] Test offline search\n- [x] Review the new folder icons\n- [x] Check the dark theme\n- [ ] Choose the launch cover\n- [ ] Record the walkthrough"
        val launch="- [ ] Test the offline editor\n- [ ] Export a notebook as a PDF\n- [ ] Check the app icon on Android\n- [ ] Schedule the launch post\n- [x] Review the privacy notice\n- [x] Check search results\n- [x] Finalise the colour palette\n- [x] Share the beta build"
        val due=LocalDate.of(2027,1,7).atStartOfDay(zone).toInstant().toEpochMilli()
        add(2,"Product Roadmap","work",stamp(0,20,24),product,true,5,true,listOf("launch","design"),
            listOf(Media(2002,"Launch brief.pdf","application/pdf",pdf("Launch brief",2),NoteAttachmentKind.FILE,stamp(0,20,24))))
        add(6,"Launch checklist","work",stamp(0,19,50),launch,true,tagIds=listOf("launch"),due=due)
        add(3,"Meeting Notes","work",stamp(0,17,0),"Team sync. Local media.",cover=6,media=listOf(
            Media(2003,"Monday stand-up.m4a","audio/mp4",audio,NoteAttachmentKind.AUDIO,stamp(0,20,20)),
            Media(3003,"Daisy.png","image/png",daisy,NoteAttachmentKind.IMAGE,stamp(0,21,10))))
        add(7,"Design review","work",stamp(0,16,0),"Real local cover samples.",media=listOf(
            Media(2007,"Cover options.pdf","application/pdf",pdf("Cover options",4),NoteAttachmentKind.FILE,stamp(0,20,19))))
        add(8,"A river in bloom","ideas",stamp(0,14,0),"A real attached illustration.",cover=0,media=listOf(
            Media(3008,"Sailboat.png","image/png",imageB,NoteAttachmentKind.IMAGE,stamp(0,21,12))))
        add(10,"Birds of the wetlands","study",stamp(0,13,0),"Local field notebook.",cover=3,media=listOf(
            Media(3010,"Kingfisher.png","image/png",imageA,NoteAttachmentKind.IMAGE,stamp(0,21,14)),
            Media(2010,"Field notes.pdf","application/pdf",pdf("Field notes",3),NoteAttachmentKind.SCAN,stamp(0,20,14))))
        for(i in 0..10) add(100+i,"Local photo "+(i+1),"personal",stamp(3,9,i),"Synthetic private test image.",media=listOf(
            Media(3100+i,"Local image "+(i+1)+".png","image/png",smallImage(i),NoteAttachmentKind.IMAGE,stamp(3,9,i))))
        val root=JSONObject().put("version",9).put("folders",folders).put("notes",notes).put("tags",tags)
            .put("collections",JSONArray()).put("recentSearches",JSONArray())
        Files.write(path,root.toString().toByteArray(),StandardOpenOption.CREATE_NEW)
        val result=Notebook(path).snapshot()
        check(result.notes.size==17)
        val files=result.notes.flatMap{it.attachments}
        check(files.count{it.sourceKind==NoteAttachmentKind.IMAGE}==14)
        check(files.count{it.sourceKind==NoteAttachmentKind.FILE}==2&&files.count{it.sourceKind==NoteAttachmentKind.AUDIO}==1&&files.count{it.sourceKind==NoteAttachmentKind.SCAN}==1)
        check(result.notes.single{it.id==uuid(6)}.checklistDueAt==due)
        check(result.notes.single{it.id==uuid(2)}.paperCoverIndex==5)
        return result
    }
}
