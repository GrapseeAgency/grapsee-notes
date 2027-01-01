package com.grapsee.notes

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import java.time.*
import java.util.UUID

/** Reusable native form controls. No record is authored by opening a style. */
private fun deskWrite(command:String,vararg pairs:Pair<String,Any?>)=PaperDeskWrite(command,mapOf(*pairs))
private fun uid()=UUID.randomUUID().toString()
private typealias Fields=Map<String,String?>
internal data class DeskReport(val rev:Long,val rows:Map<String,List<Map<String,String?>>>)
private fun reports(action:String)=when(action){
    "edit-mood","edit-gratitude","edit-water"->listOf("day-inputs")
    "check-habit"->listOf("manage-habits","selected-habit")
    "edit-book"->listOf("manage-books","book")
    "reading-log"->listOf("manage-sessions","manage-books","book")
    "edit-event"->listOf("manage-events")
    "edit-focus"->listOf("focus-config")
    "edit-stopwatch"->listOf("watch-config")
    "edit-rows","edit-writing-goal"->listOf("cfg")
    "study-card"->listOf("manage-cards")
    "choose-idea"->listOf("manage-ideas","idea")
    "task-list","edit-task"->listOf("manage-tasks")
    "show-hashtag"->listOf("manage-tags")
    else->emptyList()
}
@Composable private fun deskField(name:String,initial:String="",multiline:Boolean=false):String{
    var s by remember(initial){mutableStateOf(initial)}
    OutlinedTextField(s,{s=it},label={Text(name)},singleLine=!multiline,modifier=Modifier.fillMaxWidth().padding(vertical=3.dp))
    return s
}
@Composable private fun deskClick(label:String,ok:Boolean=true,doIt:()->Unit){TextButton(doIt,enabled=ok,modifier=Modifier.heightIn(min=48.dp)){Text(label)}}
private typealias SaveDesk=(List<PaperDeskWrite>)->Unit
@Composable internal fun PaperDeskRecordManager(m:NotesModel,p:GrapseePaperPalette,db:PaperDeskDatabase,frame:PaperDeskFrame,
    ownerOK:()->Boolean,selectNote:(String)->Boolean,close:()->Unit,refresh:()->Unit,
    noteRev:(Note)->String,editTask:(Fields,String,String?,Long)->Unit,backup:@Composable ()->Unit){
    val scope=rememberCoroutineScope();var action by remember(frame.action){mutableStateOf(frame.action)}
    var epoch by remember(action){mutableIntStateOf(0)};var offset by remember(action){mutableIntStateOf(0)}
    var busy by remember{mutableStateOf(false)};var err by remember{mutableStateOf<String?>(null)}
    var selected by remember(action,offset){mutableStateOf<Fields?>(null)}
    var confirm by remember{mutableStateOf<List<PaperDeskWrite>?>(null)}
    val date=remember(epoch){LocalDate.now().toString()}
    val report by produceState<DeskReport?>(null,action,epoch,offset){value=null
        try{value=withContext(Dispatchers.IO){
            val rev=db.currentRevision();val rows=reports(action).associateWith{db.readCurrent(it,offset=offset).also{r->if(r.revision!=rev)throw PaperDeskStale()}.rows}.toMutableMap()
            if(action=="check-habit"){val id=rows["selected-habit"]?.firstOrNull()?.get("id");if(id!=null)rows["day-habit"]=db.readCurrent("day-habit",owner=id).also{if(it.revision!=rev)throw PaperDeskStale()}.rows}
            require(db.currentRevision()==rev);DeskReport(rev,rows)
        }}catch(x:CancellationException){throw x}catch(_:Exception){err="The desk changed or could not be read. Refresh to continue."}
    }
    val r=report
    val expectedBook=m.snapshot()
    val save:SaveDesk={commands->if(!busy&&r!=null&&ownerOK()){
        if(date!=LocalDate.now().toString()){err="The local date changed. Refresh before saving."}
        else{busy=true;scope.launch{try{withContext(Dispatchers.IO){m.withExactDeskNotebook(expectedBook){db.transact(r.rev,commands)}};selected=null;confirm=null;err=null;epoch++;refresh()}
           catch(x:CancellationException){throw x}catch(_:PaperDeskStale){err="The saved record changed. Your input was not applied."}
           catch(_:Exception){err="These values could not be saved. Check the fields; linked records must be removed separately."}finally{busy=false}}}
    }}
    PaperFullPageDialog(p,{if(!busy)close()}){Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(18.dp)){
        PaperText(frame.heading,p,22f,true);Row{deskClick("Close",!busy,close);deskClick("Refresh",!busy){selected=null;epoch++;err=null}}
        if(frame.action=="reading-log"){
            Row{deskClick("Reading sessions",!busy&&action!="reading-log"){action="reading-log";offset=0;selected=null}
                deskClick("Manage books",!busy&&action!="edit-book"){action="edit-book";offset=0;selected=null}}
        }
        err?.let{PaperText(it,p,14f)};if(r==null){PaperText("Loading local records…",p,14f);return@Column}
        val rows=r.rows;val snap=m.notes.filterNot{it.archived}
        if(confirm!=null){val reset=confirm?.firstOrNull()?.command=="timer.reset";PaperText(if(reset)"Reset this timer?"else "Remove this record from your local desk?",p,16f,true);Row{deskClick("Keep",!busy){confirm=null};deskClick(if(reset)"Reset timer" else "Remove record",!busy){confirm?.let(save)}};return@Column}
        key(action,r.rev,selected?.get("id"),offset){
          when(action){
           "edit-gratitude","edit-mood","edit-water"->{val d=rows["day-inputs"]?.firstOrNull().orEmpty()
             PaperText("For "+date,p,14f)
             if(action=="edit-water"){val n=d["water"]?.toIntOrNull()?:0;PaperText("$n glasses recorded",p,18f,true)
               Row{deskClick("One less",n>0&&!busy){save(listOf(deskWrite("daily.water","day" to date,"value" to n-1)))}
                 deskClick("Add a glass",n<32&&!busy){save(listOf(deskWrite("daily.water","day" to date,"value" to n+1)))}}}
             else{val mood=action=="edit-mood";val value=deskField(if(mood)"Mood" else "What are you grateful for?",d[if(mood)"mood" else "thanks"].orEmpty(),!mood)
              deskClick("Save for today",!busy){save(listOf(deskWrite(if(mood)"daily.mood" else "daily.gratitude","day" to date,"value" to value)))}}
           }
           "check-habit"->{val current=rows["selected-habit"]?.firstOrNull();val done=rows["day-habit"]?.firstOrNull()?.get("completed")=="1"
             current?.get("id")?.let{id->deskClick((if(done)"Uncheck " else "Check ")+current["label"]+" for today",!busy){save(listOf(deskWrite("daily.check","id" to id,"day" to date,"value" to if(done)0 else 1)))}}
             rows["manage-habits"].orEmpty().forEach{v->deskClick(v["label"].orEmpty(),!busy){selected=v}}
             val id=selected?.get("id");val label=deskField("Habit name",selected?.get("label").orEmpty())
             deskClick(if(id==null)"Create and select habit" else "Rename and select",label.isNotBlank()&&!busy){
               val use=id?:uid();save(listOf(deskWrite("settings.habit","id" to use,"value" to label),deskWrite("habit.choose","id" to use)))}
             if(id!=null){deskClick("New habit",!busy){selected=null};deskClick("Remove habit",!busy){confirm=listOf(deskWrite("habit.remove","id" to id))}}
           }
           "edit-book","reading-log"->{PaperDeskBookForms(action,rows,selected,{selected=it},date,busy,save,{confirm=it})}
           "edit-event"->{rows["manage-events"].orEmpty().forEach{v->deskClick(v["title"].orEmpty(),!busy){selected=v}}
             val id=selected?.get("id");val zoneText=deskField("Time zone",selected?.get("zone")?:ZoneId.systemDefault().id)
             val zone=runCatching{ZoneId.of(zoneText)}.getOrNull();val initial=selected?.get("at")?.toLongOrNull()?.let{Instant.ofEpochMilli(it).atZone(zone?:ZoneId.systemDefault()).toOffsetDateTime().toString()}.orEmpty()
             val title=deskField("Event title",selected?.get("title").orEmpty());val place=deskField("Place (optional)",selected?.get("place").orEmpty())
             val local=deskField("Date and time, e.g. 2027-01-02T09:30+06:00",initial)
             val exact=runCatching{val d=OffsetDateTime.parse(local);require(zone!=null&&zone.rules.getValidOffsets(d.toLocalDateTime()).contains(d.offset));d.toInstant().toEpochMilli()}.getOrNull()
             deskClick(if(id==null)"Add local event" else "Save event",!busy&&title.isNotBlank()&&exact!=null){save(listOf(deskWrite("event.put","id" to (id?:uid()),"title" to title,"place" to place,"zone" to zoneText,"at" to exact)))}
             if(id!=null){deskClick("New event",!busy){selected=null};deskClick("Remove event",!busy){confirm=listOf(deskWrite("event.remove","id" to id))}}
           }
           "edit-focus","edit-stopwatch"->{val focus=action=="edit-focus";val id=if(focus)"focus" else "watch";val cfg=rows[if(focus)"focus-config" else "watch-config"]?.firstOrNull()
             val running=cfg?.get("running")=="1";if(focus){
                 val n=deskField("Session length in minutes (1–180)",cfg?.get("duration")?.toLongOrNull()?.div(60000)?.toString().orEmpty()).toLongOrNull()
                 deskClick("Set duration",!busy&&!running&&n!=null&&n in 1..180){save(listOf(deskWrite("timer.configure","duration" to n!!*60000)))}}
             deskClick(if(running)"Pause" else "Start",!busy&&cfg!=null){save(listOf(PaperDeskWrite(if(running)"timer.pause" else "timer.start",db.timerArgs()+("id" to id))))}
             deskClick("Reset timer",!busy&&cfg!=null){confirm=listOf(deskWrite("timer.reset","id" to id))}
           }
           "edit-rows","edit-writing-goal"->{val cfg=rows["cfg"]?.firstOrNull().orEmpty()
              if(action=="edit-rows"){val label=deskField("Row counter label",cfg["rowLabel"].orEmpty());val goal=deskField("Row goal",cfg["rowGoal"].orEmpty()).toIntOrNull();val n=deskField("Current row",cfg["rowNow"].orEmpty()).toIntOrNull()
                deskClick("Save counter",!busy&&goal!=null&&n!=null){save(listOf(deskWrite("settings.rows","label" to label,"goal" to goal,"current" to n)))}
                Row{deskClick("Previous row",!busy&&(cfg["rowNow"]?.toIntOrNull()?:0)>0){save(listOf(deskWrite("rows.step","delta" to -1)))};deskClick("Next row",!busy){save(listOf(deskWrite("rows.step","delta" to 1)))}}}
              else{val goal=deskField("Daily word goal",cfg["goal"].orEmpty()).toIntOrNull()
                var track by remember{mutableStateOf(cfg["trackWriting"]=="1")};Row{Checkbox(track,{track=it});PaperText("Track future committed writing only",p,14f)}
                deskClick("Save writing preference",!busy&&goal!=null){save(listOf(deskWrite("settings.writing","enabled" to if(track)1 else 0,"goal" to goal)))}}}
           "study-card"->{PaperDeskStudyForms(db,r,selected,{selected=it},busy,save,{confirm=it})}
           "classify-note","select-note","choose-idea","all-active-notes","new-note","show-hashtag","task-list","edit-task"->{
             PaperDeskNoteForms(m,p,db,action,rows,snap,r.rev,selected,{selected=it},ownerOK,selectNote,noteRev,editTask,busy,save)}
          }
        }
        if(reports(action).any{it.startsWith("manage-")}){Row{deskClick("Previous 100",offset>=100&&!busy){offset-=100}
          deskClick("Next 100",!busy&&rows.any{it.key.startsWith("manage-")&&it.value.size==100}){offset+=100}}}
        backup()
    }}
}

@Composable private fun PaperDeskBookForms(action:String,rows:Map<String,List<Fields>>,selected:Fields?,sel:(Fields?)->Unit,
    date:String,busy:Boolean,save:SaveDesk,remove:(List<PaperDeskWrite>)->Unit){
    val sessions=action=="reading-log";val selectedBook=rows["book"]?.firstOrNull();val bookId=selectedBook?.get("id")
    if(sessions){Text("Reading log");if(bookId==null)Text("Select a book before logging time.")
        rows["manage-books"].orEmpty().forEach{b->deskClick("Use "+b["title"],!busy){save(listOf(deskWrite("book.choose","id" to b["id"])))}}
        rows["manage-sessions"].orEmpty().forEach{s->deskClick(s["title"]+" · "+s["day"]+" · "+s["minutes"]+" min",!busy){sel(s)}}
        val id=selected?.get("id");val chosen=if(id!=null)selected["book"]else bookId
        val whenDay=deskField("Reading date (YYYY-MM-DD)",selected?.get("day")?:date)
        val mins=deskField("Minutes actually read",selected?.get("minutes").orEmpty()).toIntOrNull()
        deskClick(if(id==null)"Log reading time" else "Save reading time",!busy&&chosen!=null&&mins!=null){
            save(listOf(deskWrite(if(id==null)"session.add" else "session.edit","id" to (id?:uid()),"book" to chosen,"day" to whenDay,"minutes" to mins)))}
        if(id!=null){deskClick("New session",!busy){sel(null)};deskClick("Remove session",!busy){remove(listOf(deskWrite("session.remove","id" to id,"book" to chosen)))}}
    }else{rows["manage-books"].orEmpty().forEach{b->deskClick(b["title"].orEmpty(),!busy){sel(b)}}
        val id=selected?.get("id");val title=deskField("Book title",selected?.get("title").orEmpty());val page=deskField("Current page",selected?.get("page")?:"0").toIntOrNull()
        val total=deskField("Total pages",selected?.get("total").orEmpty()).toIntOrNull()
        deskClick(if(id==null)"Add and select book"else "Save and select book",!busy&&title.isNotBlank()&&page!=null&&total!=null&&page in 0..total){val u=id?:uid()
            save(listOf(deskWrite("book.put","id" to u,"title" to title,"page" to page,"total" to total),deskWrite("book.choose","id" to u)))}
        if(id!=null){val prior=selected["page"]?.toIntOrNull()?:0
            Row{deskClick("Previous page",!busy&&prior>0){save(listOf(deskWrite("book.page","id" to id,"prior" to prior,"page" to prior-1)))}
                deskClick("Next page",!busy&&prior<(selected["total"]?.toIntOrNull()?:0)){save(listOf(deskWrite("book.page","id" to id,"prior" to prior,"page" to prior+1)))}}
            deskClick("New book",!busy){sel(null)};deskClick("Remove book",!busy){remove(listOf(deskWrite("book.remove","id" to id)))}
        }
    }
}
@Composable private fun PaperDeskStudyForms(db:PaperDeskDatabase,r:DeskReport,selected:Fields?,sel:(Fields?)->Unit,busy:Boolean,save:SaveDesk,remove:(List<PaperDeskWrite>)->Unit){
    r.rows["manage-cards"].orEmpty().forEach{v->deskClick(v["front"].orEmpty(),!busy){sel(v)}}
    val id=selected?.get("id");var reveal by remember(id){mutableStateOf(false)};var problem by remember(id){mutableStateOf(false)}
    val full by produceState<Fields?>(null,id,reveal,r.rev){value=null;if(reveal&&id!=null)try{value=withContext(Dispatchers.IO){
        db.readCurrent("reveal-card",owner=id,allow=true).also{require(it.revision==r.rev)}.rows.single()}}
        catch(e:CancellationException){throw e}catch(_:Exception){problem=true}}
    if(id!=null&&!reveal)deskClick("Reveal answer",!busy){reveal=true}
    if(problem)Text("This card changed. Refresh before continuing.")
    if(id==null||full!=null){val front=deskField("Question",full?.get("front").orEmpty());val back=deskField("Answer",full?.get("back").orEmpty(),true)
        deskClick(if(id==null)"Add study card" else "Save card",!busy&&front.isNotBlank()&&back.isNotBlank()){
            save(listOf(deskWrite("card.put","id" to (id?:uid()),"front" to front,"back" to back)))}
    }
    if(id!=null){if(full!=null){val known=full?.get("known")=="1"
        deskClick(if(known)"Mark for review" else "Mark as learned",!busy){save(listOf(deskWrite("card.review","id" to id,"known" to if(known)0 else 1)))}}
        deskClick("New card",!busy){sel(null)};deskClick("Remove card",!busy){remove(listOf(deskWrite("card.remove","id" to id)))}
    }
}

@Composable private fun PaperDeskNoteForms(m:NotesModel,p:GrapseePaperPalette,db:PaperDeskDatabase,action:String,rows:Map<String,List<Fields>>,notes:List<Note>,
    rev:Long,selected:Fields?,sel:(Fields?)->Unit,ownerOK:()->Boolean,select:(String)->Boolean,noteRev:(Note)->String,editTask:(Fields,String,String?,Long)->Unit,busy:Boolean,save:SaveDesk){
    var q by remember{mutableStateOf("")};OutlinedTextField(q,{q=it},label={Text("Filter")},singleLine=true)
    fun current(n:Note)=!busy&&ownerOK()&&m.notes.any{it==n&&!it.archived}
    val sorted=remember(notes,q){notes.filter{it.displayTitle.contains(q,true)}.sortedByDescending{it.updated}}
    var page by remember(q){mutableIntStateOf(0)}
    when(action){
      "show-hashtag"->{val chosen=selected?.get("tag");rows["manage-tags"].orEmpty().filter{it["tag"]?.contains(q,true)==true}.forEach{r->
          deskClick(r["tag"]+" · "+r["n"],!busy){sel(r+("id" to r["tag"]))}}
        if(chosen!=null){var offset by remember(chosen){mutableIntStateOf(0)}
            val matches by produceState<List<String>?>(null,chosen,offset,rev){value=null
                try{value=withContext(Dispatchers.IO){db.readCurrent("tag-notes",tag=chosen,offset=offset).also{require(it.revision==rev)}.rows.mapNotNull{it["note"]}}}catch(x:CancellationException){throw x}catch(_:Exception){value=null}}
            if(matches==null)Text("Tag matches aren’t available yet. Refresh if the desk changed.")
            val byId=notes.associateBy{it.id};matches.orEmpty().forEach{id->byId[id]?.let{n->deskClick(n.displayTitle,!busy){if(current(n))m.showExpanded(ExpandedDestination.Detail(id))}}}
            Row{deskClick("Earlier matches",offset>=100){offset-=100};deskClick("More matches",matches?.size==100){offset+=100}}
        }}
      "task-list","edit-task"->{val tasks=rows["manage-tasks"].orEmpty()
          if(tasks.isEmpty())Text("No linked checklist items yet. Choose a note and explicitly link a checkbox below.")
          tasks.filter{it["label"]?.contains(q,true)==true}.forEach{rr->deskClick(rr["label"]+" · "+rr["stage"],!busy){sel(rr)}}
          val item=selected;if(item!=null&&item["kind"]!="link"){val n=notes.firstOrNull{it.id==item["note"]&&noteRev(it)==item["rev"]}
              val due=deskField("Due date (YYYY-MM-DD or blank)",item["due"].orEmpty());val valid=due.isEmpty()||runCatching{LocalDate.parse(due).toString()==due}.getOrDefault(false)
              Text("Change task stage");listOf("queued","active","waiting","done").forEach{stage->deskClick(stage.replaceFirstChar{it.uppercase()},valid&&n!=null&&!busy){
                 if(n!=null&&current(n))editTask(item,stage,due.ifEmpty{null},rev)}}
              n?.let{deskClick("Open owning note"){if(current(it))m.showExpanded(ExpandedDestination.Detail(it.id))}}
          }
          sorted.filter{it.checklist||it.templatePresentation!=null}.drop(page*100).take(100).forEach{n->
              deskClick("Choose tasks from "+n.displayTitle,!busy){if(current(n))sel(mapOf("id" to n.id,"kind" to "link","rev" to noteRev(n)))}
              if(selected?.get("kind")=="link"&&selected["id"]==n.id&&selected["rev"]==noteRev(n)){
                val actual=remember(n){draftChecklistLines(n.body).filter{it.second.text.isNotBlank()}}
                Text("Link "+actual.size+" real checkbox rows in this note. Existing rows retain unknown dates.")
                deskClick("Link this checklist",!busy&&n.checklistRows==null&&n.templatePresentation?.layoutAttached!=true&&actual.isNotEmpty()){
                    if(current(n)){val b=m.snapshot();if(n in b.notes)m.linkDeskChecklistRows(b,n,rev)}
                }
              }}
      }
      "choose-idea"->{val idea=rows["idea"]?.firstOrNull()?.get("id")
          notes.firstOrNull{it.id==idea}?.let{n->deskClick("Open "+n.displayTitle,!busy){if(current(n))m.showExpanded(ExpandedDestination.Detail(n.id))}}
          deskClick("Next idea",!busy&&rows["manage-ideas"].orEmpty().isNotEmpty()){save(listOf(deskWrite("idea.next")))}
          Text("Choose a note to classify as an idea.");sorted.drop(page*100).take(100).forEach{n->deskClick(n.displayTitle,!busy){if(current(n))save(listOf(deskWrite("note.kind","id" to n.id,"rev" to noteRev(n),"kind" to "Idea")))}}}
      "new-note"->deskClick("Write a new note",!busy){if(ownerOK())m.open(null)}
      else->{sorted.drop(page*100).take(100).forEach{n->deskClick(n.displayTitle,!busy){if(current(n))when(action){
            "select-note"->select(n.id);"classify-note"->sel(mapOf("id" to n.id,"rev" to noteRev(n)));else->m.showExpanded(ExpandedDestination.Detail(n.id))}}}
        if(action=="classify-note"){val n=notes.firstOrNull{it.id==selected?.get("id")&&noteRev(it)==selected?.get("rev")};if(n!=null){
            Text("Classify "+n.displayTitle);listOf("Diary","Idea","Study","Travel","Unclassified").forEach{kind->deskClick(kind,!busy){if(current(n))
            save(listOf(deskWrite("note.kind","id" to n.id,"rev" to noteRev(n),"kind" to kind.takeUnless{it=="Unclassified"})))}}}}
      }
    }
    if(action !in setOf("show-hashtag","new-note"))Row{deskClick("Previous notes",page>0){page--};deskClick("More notes",(page+1)*100<sorted.size){page++}}
}
