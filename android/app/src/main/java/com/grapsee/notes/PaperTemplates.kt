package com.grapsee.notes

import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.nio.file.StandardOpenOption.WRITE
import java.text.Normalizer
import java.util.Locale
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/** Extra Paper stationery templates; the original 20 built-in IDs/content remain untouched. */
val paperAdditionalTemplates:List<NoteTemplate> by lazy {
    fun template(id:String,title:String,description:String,noteTitle:String,body:String,headings:Set<String>,checklist:Boolean=false):NoteTemplate {
        var start=0
        val runs=body.split('\n').mapNotNull{line->
            val from=start;val until=(from+line.length+1).coerceAtMost(body.length);start=until
            if(line in headings)RichRun(from,until,"heading","2")else null
        }
        return NoteTemplate("paper-$id",title,description,noteTitle,body,checklist,runs).also{require(validNoteTemplate(it))}
    }
    listOf(
        template("weekly-planner","Weekly planner","Plan each day and choose this week's priorities.","My week",
            "My priorities\n1. \n2. \n3. \nMonday\nTuesday\nWednesday\nThursday\nFriday\nSaturday\nSunday",
            setOf("My priorities","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday")),
        template("meeting-notes","Meeting notes","Record an actual meeting, agenda and follow-up actions.","Team sync",
            "Date: \nAttendees: \nAgenda\nTopics: \nDecisions\nNotes: \nActions\nOwner: \nDue date: ",
            setOf("Agenda","Decisions","Actions")),
        template("daily-journal","Daily journal","A quiet page for thoughts, memories and reflection.","Dear diary",
            "Today\nHow I feel: \nWhat happened: \nSomething beautiful\nWhat I want to remember: \nTomorrow\n",
            setOf("Today","Something beautiful","Tomorrow")),
        template("habit-tracker","Habit tracker","Use real tasks for habits you want to practice this month.","This month",
            "My habit: \n- [ ] Monday\n- [ ] Tuesday\n- [ ] Wednesday\n- [ ] Thursday\n- [ ] Friday\n- [ ] Saturday\n- [ ] Sunday\nReflection: ",
            emptySet(),true),
        template("reading-log","Reading log","Keep your books, memorable passages and reflections.","My bookshelf",
            "Book title: \nAuthor: \nStarted: \nFinished: \nThoughts\nFavorite passage: \nWhat I learned: ",
            setOf("Thoughts")),
        template("project-brief","Project brief","Define a goal, milestones, owners and a due date.","Project brief",
            "Goal\nOutcome: \nScope\nMilestones\nOwner: \nDue date: \nSuccess criteria\n",
            setOf("Goal","Scope","Milestones","Success criteria"))
    )
}

data class PaperTemplateSnapshot(val favoriteIds:List<String> = emptyList(),val customTemplates:List<NoteTemplate> = emptyList()) {
    fun templates(builtIns:List<NoteTemplate>):List<NoteTemplate> = builtIns+customTemplates
}

/** Private local template metadata/content. No note edits, share or network side effects.
 * Explicit template application remains the existing real EditorDraft transaction. */
class PaperTemplateStore(private val path:Path,builtIns:List<NoteTemplate>) {
    private val builtIns=builtIns.toList()
    private companion object {
        val lock=Any()
        const val maxCustom=200
        const val maxBytes=32L*1024*1024
        val customID=Regex("^paper-custom-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
    }
    init{require(builtIns.map{it.id}.distinct().size==builtIns.size&&builtIns.all(::validNoteTemplate))}
    private fun key(s:String)=Normalizer.normalize(s.trim(),Normalizer.Form.NFC).lowercase(Locale.ROOT)
    private fun validCustom(t:NoteTemplate):Boolean=
        customID.matches(t.id)&&t.title==t.title.trim()&&t.title.length in 1..120&&t.description.length in 1..240&&
            t.noteTitle.length in 1..120&&validNoteTemplate(t)
    private fun valid(s:PaperTemplateSnapshot):Boolean{
        val all=s.templates(builtIns)
        val ids=all.map{it.id}
        val builtNames=builtIns.map{key(it.title)}.toSet()
        val customNames=s.customTemplates.map{key(it.title)}
        return s.customTemplates.size<=maxCustom&&s.customTemplates.all(::validCustom)&&
            ids.distinct().size==ids.size&&customNames.distinct().size==customNames.size&&customNames.none{it in builtNames}&&
            s.favoriteIds.distinct().size==s.favoriteIds.size&&s.favoriteIds.all{it in ids}
    }
    private fun JSONObject.string(k:String)=get(k) as? String?:throw InvalidNotebook()
    private fun JSONObject.bool(k:String)=get(k) as? Boolean?:throw InvalidNotebook()
    private fun readLocked():PaperTemplateSnapshot {
        if(Files.isSymbolicLink(path))throw InvalidNotebook()
        val bytes=try{if(Files.size(path)>maxBytes)throw InvalidNotebook();Files.readAllBytes(path)}catch(_:NoSuchFileException){return PaperTemplateSnapshot()}
        if(bytes.size>maxBytes)throw InvalidNotebook()
        val text=StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        val reader=JSONTokener(text);val root=reader.nextValue() as? JSONObject?:throw InvalidNotebook()
        if(reader.nextClean()!='\u0000'||root.get("version")!=1||root.keys().asSequence().toSet()!=setOf("version","favoriteIds","customTemplates"))throw InvalidNotebook()
        val f=root.get("favoriteIds") as? JSONArray?:throw InvalidNotebook()
        val t=root.get("customTemplates") as? JSONArray?:throw InvalidNotebook()
        if(f.length()>builtIns.size+maxCustom||t.length()>maxCustom)throw InvalidNotebook()
        val snapshot=PaperTemplateSnapshot(List(f.length()){f.get(it) as? String?:throw InvalidNotebook()},List(t.length()){i->
            val v=t.get(i) as? JSONObject?:throw InvalidNotebook()
            if(v.keys().asSequence().toSet()!=setOf("id","title","description","noteTitle","body","checklist","runs"))throw InvalidNotebook()
            NoteTemplate(v.string("id"),v.string("title"),v.string("description"),v.string("noteTitle"),v.string("body"),v.bool("checklist"),richRunsFromJson(v))
        })
        if(!valid(snapshot))throw InvalidNotebook()
        return snapshot
    }
    fun snapshot():PaperTemplateSnapshot=synchronized(lock){readLocked()}
    private fun change(expected:PaperTemplateSnapshot,transform:(PaperTemplateSnapshot)->PaperTemplateSnapshot):PaperTemplateSnapshot=synchronized(lock){
        val old=readLocked();if(old!=expected)throw NotebookChanged()
        val next=transform(old);require(valid(next))
        if(next==old)return@synchronized old
        val rows=JSONArray().apply{next.customTemplates.forEach{t->put(JSONObject().put("id",t.id).put("title",t.title)
            .put("description",t.description).put("noteTitle",t.noteTitle).put("body",t.body).put("checklist",t.checklist).put("runs",richRunsJson(t.runs)))}}
        val bytes=JSONObject().put("version",1).put("favoriteIds",JSONArray(next.favoriteIds)).put("customTemplates",rows)
            .toString().toByteArray(Charsets.UTF_8)
        require(bytes.size<=maxBytes)
        val dir=path.toAbsolutePath().parent;Files.createDirectories(dir);val tmp=Files.createTempFile(dir,".templates-",".tmp")
        try{
            FileChannel.open(tmp,WRITE).use{ch->val b=ByteBuffer.wrap(bytes);while(b.hasRemaining())ch.write(b);ch.force(true)}
            Files.move(tmp,path,REPLACE_EXISTING,ATOMIC_MOVE)
        }finally{Files.deleteIfExists(tmp)}
        next
    }
    fun setFavorite(expected:PaperTemplateSnapshot,id:String,favorite:Boolean):PaperTemplateSnapshot=change(expected){s->
        require(s.templates(builtIns).any{it.id==id})
        s.copy(favoriteIds=if(favorite)(s.favoriteIds+id).distinct() else s.favoriteIds.filterNot{it==id})
    }
    fun saveCustom(expected:PaperTemplateSnapshot,id:String?=null,title:String,description:String,noteTitle:String,body:String,checklist:Boolean,runs:List<RichRun>):PaperTemplateSnapshot=change(expected){s->
        if(id!=null&&s.customTemplates.none{it.id==id})throw NotebookChanged()
        val t=NoteTemplate(id?:"paper-custom-"+UUID.randomUUID(),title.trim(),description.trim(),noteTitle,body,checklist,runs.toList())
        s.copy(customTemplates=if(id==null)s.customTemplates+t else s.customTemplates.map{if(it.id==id)t else it})
    }
    fun deleteCustom(expected:PaperTemplateSnapshot,id:String):PaperTemplateSnapshot=change(expected){s->
        if(s.customTemplates.none{it.id==id})throw NotebookChanged()
        s.copy(customTemplates=s.customTemplates.filterNot{it.id==id},favoriteIds=s.favoriteIds.filterNot{it==id})
    }
}
