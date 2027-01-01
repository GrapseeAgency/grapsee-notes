package com.grapsee.notes
import android.content.Context
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import java.io.File
import java.time.*
import org.json.JSONObject

private fun stationeryStore(context:Context)=PaperStylePackStore(File(context.filesDir,"paper-stationery-packs"),PaperIntegratedArt.open(context))
@Composable internal fun PaperStationeryPicker(role:String,p:GrapseePaperPalette,onClose:()->Unit,choose:suspend(PaperStyleRow,ByteArray)->Boolean){
    val context=LocalContext.current.applicationContext
    var revision by remember{mutableIntStateOf(0)};val store=remember(context,revision){stationeryStore(context)}
    var query by remember{mutableStateOf("")};var category by remember{mutableStateOf("")}
    var selected by remember{mutableStateOf<PaperStyleRow?>(null)};var error by remember{mutableStateOf<String?>(null)}
    var busy by remember{mutableStateOf(false)};val scope=rememberCoroutineScope()
    val indexState=remember(store){mutableStateOf<PaperStationeryIndex?>(null)}
    val all by indexState
    LaunchedEffect(indexState){
        try{indexState.value=withContext(Dispatchers.IO){val hints=context.assets.open("paper_asset_catalog/paper-asset-search-metadata-v1.json").use{PaperSearchHints.decode(it.readBytes())}
            PaperStationeryIndex(store.rows(role),hints,store.missingDeliveryPacks())}}
        catch(e:CancellationException){throw e}catch(_:Exception){error="The artwork library could not be opened."}
    }
    val displayState=remember(all,category,query){mutableStateOf<List<PaperStyleRow>?>(null)}
    val displayed by displayState
    LaunchedEffect(displayState){
        val exact=all?:return@LaunchedEffect
        displayState.value=withContext(Dispatchers.Default){exact.matching(query,role,category)}
    }
    PaperFullPageDialog(p,{if(!busy)onClose()}){Column(Modifier.fillMaxSize().padding(16.dp)){
        PaperText(if(role=="surface")"Writing paper" else "Widget styles",p,24f,true)
        PaperTextAction(p,"Back","style-back",!busy,onClose)
        error?.let{PaperText(it,p,13f);PaperTextAction(p,"Retry library","style-retry-error",!busy){error=null;selected=null;revision++}}
        OutlinedTextField(query,{query=it;selected=null},label={Text("Describe what you are looking for")},singleLine=true,enabled=!busy,modifier=Modifier.fillMaxWidth())
        val categories=remember(all){all?.rows.orEmpty().map{it.category}.distinct().sorted()}
        LazyRow{items(listOf("")+categories){c->TextButton({category=c;selected=null},enabled=!busy){Text(c.ifEmpty{"All"})}}}
        if((all?.missing?:0)>0){PaperText("Some artwork is unavailable in this installation. Only verified styles are shown.",p,13f);PaperTextAction(p,"Retry library","style-retry",!busy){error=null;selected=null;revision++}}
        val results=displayed
        if(results==null)PaperText("Finding styles…",p,14f)else{
            PaperText("${results.size} styles",p,12f,color=p.secondary)
            if(results.isEmpty())PaperText("No matching styles.",p,14f)
        }
        LazyVerticalGrid(GridCells.Adaptive(106.dp),Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(6.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)){
            gridItems(results.orEmpty(),key={it.id}){r->Column(Modifier.fillMaxWidth().background(if(r==selected)p.tint else p.surface).clickable(enabled=!busy){selected=r}.padding(7.dp)){
                PaperDeliveredTile(r,r.title,r.width,r.height,p,Modifier.fillMaxWidth().aspectRatio(1f)){store.bytes(r)}
                PaperText(r.title,p,13f,bold=selected==r,maxLines=3);PaperText(r.category,p,11f,maxLines=2)
            }}
        }
        val row=selected?.takeIf{it in results.orEmpty()}
        val previewState=remember(row){mutableStateOf<android.graphics.Bitmap?>(null)}
        val preview by previewState
        LaunchedEffect(previewState){
            if(row!=null)try{previewState.value=withContext(Dispatchers.IO){store.bytes(row)?.let{b->BitmapFactory.decodeByteArray(b,0,b.size,BitmapFactory.Options().apply{inSampleSize=4})}}}
            catch(e:CancellationException){throw e}catch(_:Exception){error="This artwork is unavailable."}
        }
        if(row!=null){preview?.let{Image(remember(it){it.asImageBitmap()},row.title,Modifier.fillMaxWidth().height(110.dp),contentScale=ContentScale.Fit)}
            PaperTextAction(p,"Use "+row.title,"style-apply",!busy&&preview!=null){busy=true;scope.launch{try{
                 val b=withContext(Dispatchers.IO){requireNotNull(store.bytes(row))}
                 if(selected==row&&row in displayed.orEmpty()&&choose(row,b))onClose()else error="This selection changed. Open it again."
                 }catch(e:CancellationException){throw e}catch(_:Exception){error="The original artwork is no longer available."}finally{busy=false}}}}
    }}
}
@Composable internal fun PaperSurfaceChooser(m:NotesModel,d:Draft,owner:Any,p:GrapseePaperPalette){
    var open by remember(d.draftId){mutableStateOf(false)};var expected by remember(d.draftId){mutableStateOf<Draft?>(null)}
    PaperTextAction(p,"Choose writing paper","paper-select-writing-surface",!m.busy){expected=d;open=true}
    if(open)PaperStationeryPicker("surface",p,{open=false}){r,b->
        val original=expected
        if(original==null||r.role!="surface")false else{
            val art=withContext(Dispatchers.Default){paperCreateVisual(b,r.type,r.title,r.id)}
            art.source.sha==r.sha&&m.changeDocumentVisuals(original,owner){v->v.copy(paper=art)}
        }}
}

private data class DeskSelection(val id:String,val sha:String,val purpose:String,val cfg:PaperDeskConfig){
    fun json()=JSONObject().put("id",id).put("sha",sha).put("purpose",purpose).put("reveal",cfg.revealTitle)
      .apply{cfg.noteId?.let{put("note",it)};cfg.folderId?.let{put("folder",it)};cfg.focusUntil?.let{put("focus",it.toEpochMilli())};cfg.targetDay?.let{put("day",it.toString())}}.toString()
    companion object{fun read(raw:String?):DeskSelection?=if(raw==null)null else runCatching{val o=JSONObject(raw)
      DeskSelection(o.getString("id"),o.getString("sha"),o.getString("purpose"),PaperDeskConfig(
        if(o.has("note"))o.getString("note")else null,if(o.has("folder"))o.getString("folder")else null,
        if(o.has("day"))LocalDate.parse(o.getString("day"))else null,if(o.has("focus"))Instant.ofEpochMilli(o.getLong("focus"))else null,o.getBoolean("reveal")))}.getOrNull()}
}
@Composable internal fun PaperStationeryDesk(m:NotesModel,p:GrapseePaperPalette,owner:Any,draftAction:()->Unit,enabled:Boolean,words:Int?){
    val context=LocalContext.current.applicationContext
    val prefs=remember(context){context.getSharedPreferences("paper-selected-widget-v1",Context.MODE_PRIVATE)}
    var state by remember{mutableStateOf(prefs.getString("state",null))};val selection=remember(state){DeskSelection.read(state)}
    var choose by remember{mutableStateOf(false)};var panel by remember{mutableStateOf("")};var error by remember{mutableStateOf<String?>(null)};var reload by remember{mutableIntStateOf(0)}
    fun save(next:DeskSelection?):Boolean{
        if(!enabled||m.homeDeleteRouteOwner!==owner||m.expandedDestination!=ExpandedDestination.DraftDesk||prefs.getString("state",null)!=state)return false
        val raw=next?.json();val ok=prefs.edit().putString("state",raw).commit()
        if(ok){state=raw;panel="";reload++}else error="The widget preference could not be saved.";return ok
    }
    PaperTextAction(p,if(selection==null)"Add a stationery widget"else"Change widget style","desk-style-select",enabled){choose=true}
    if(choose)PaperStationeryPicker("widget",p,{choose=false}){r,_->
       r.role=="widget"&&r.purpose!=null&&save(DeskSelection(r.id,r.sha,r.purpose,if(r.purpose==selection?.purpose)selection.cfg else PaperDeskConfig()))
    }
    if(selection==null){if(state!=null)PaperTextAction(p,"Clear invalid widget selection","desk-invalid-reset"){save(null)};return}
    data class Receipt(val row:PaperStyleRow,val art:android.graphics.Bitmap)
    val loaded by produceState<Receipt?>(null,selection.id,selection.sha,reload){value=null
       value=withContext(Dispatchers.IO){runCatching{val store=stationeryStore(context);val r=store.rows("widget").single{it.id==selection.id&&it.sha==selection.sha&&it.purpose==selection.purpose}
         val b=requireNotNull(store.bytes(r));Receipt(r,requireNotNull(BitmapFactory.decodeByteArray(b,0,b.size)))}.getOrNull()}}
    var manualRaw by remember(selection.id){mutableStateOf(prefs.getString("manual."+selection.id,null))}
    val manual=remember(manualRaw){runCatching{val o=JSONObject(requireNotNull(manualRaw));PaperDeskManual(o.getString("label"),o.getString("value"),o.getString("detail")).takeIf{it.valid()}}.getOrNull()}
    fun saveManual(value:PaperDeskManual?):Boolean{
        if(!enabled||m.homeDeleteRouteOwner!==owner||prefs.getString("state",null)!=state||prefs.getString("manual."+selection.id,null)!=manualRaw||value?.valid()==false)return false
        val raw=value?.let{JSONObject().put("label",it.label).put("value",it.value).put("detail",it.detail).toString()}
        if(!prefs.edit().putString("manual."+selection.id,raw).commit())return false
        manualRaw=raw;panel="";return true
    }
    val live=loaded
    if(live==null){PaperText("Loading widget artwork, or this style is currently unavailable.",p,13f)
       PaperTextAction(p,"Remove selected widget","desk-style-clear-missing",enabled){save(null)};return}
    if(live.row.purpose?.startsWith("record-")==true){
        PaperDeskRecordsTile(m,p,live.row,live.art,selection.cfg.noteId,
          {enabled&&!m.busy&&m.homeDeleteRouteOwner===owner&&m.expandedDestination==ExpandedDestination.DraftDesk&&prefs.getString("state",null)==state},
          {id->save(selection.copy(cfg=selection.cfg.copy(noteId=id)))},{save(null)})
        return
    }
    var now by remember{mutableStateOf(Instant.now())}
    LaunchedEffect(selection.purpose){while(true){now=Instant.now();delay(if(selection.purpose=="user-configured-local-focus-session")1000 else 30000)}}
    val row=live.row;val book=if(m.readable)m.snapshot()else null;val reminders=if(m.paperReminders.loaded&&m.paperReminders.error==null)m.paperReminders.items else null
    val excerptAllowed=m.paperDraftDeskShowPreview
    val projectionKey=listOf(row,book,reminders,selection,now,words,excerptAllowed,manual)
    val receipt by produceState<Pair<List<Any?>,PaperDeskCard?>?>(null,projectionKey){value=null
        val c=withContext(Dispatchers.Default){paperCompanionDesk(row,book,selection.cfg,now,ZoneId.systemDefault(),words,excerptAllowed,manual)
            ?:paperStyleDesk(row,book,reminders,selection.cfg,now,ZoneId.systemDefault())};value=projectionKey to c}
    val card=receipt?.takeIf{it.first==projectionKey}?.second?:return
    val execute={if(enabled&&m.homeDeleteRouteOwner===owner&&prefs.getString("state",null)==state&&prefs.getString("manual."+selection.id,null)==manualRaw&&book==(if(m.readable)m.snapshot()else null)&&reminders==(if(m.paperReminders.loaded&&m.paperReminders.error==null)m.paperReminders.items else null)){
        when(card.action.kind){
            "note"->card.action.owner?.let{m.showExpanded(ExpandedDestination.Detail(it))}
            "folder"->card.action.owner?.let{m.showExpanded(ExpandedDestination.Folder(it))}
            "favorites"->m.showExpanded(ExpandedDestination.Favorites)
            "all-active-notes"->panel="all-notes"
            "recent-notes"->panel=if(row.purpose?.startsWith("authored-")==true&&row.purpose!="authored-civil-today")"all-notes" else "recent-notes"
            "draft-desk"->draftAction()
            "reminders"->m.showExpanded(ExpandedDestination.Notifications)
            "retry"->{m.reload();m.paperReminders.refresh()}
            else->panel=card.action.kind
        };Unit
    }else Unit}
    val fw=row.frameWidth?:175;val fh=row.frameHeight?:175
    BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(fw.toFloat()/fh).clickable(enabled=enabled){execute()}){
       Image(remember(live.art){live.art.asImageBitmap()},row.title,Modifier.fillMaxSize(),contentScale=ContentScale.Fit,filterQuality=FilterQuality.High)
       val slots=PaperAuthoredGeometry.slots(row.id)
       if(slots.isNotEmpty()){for(slot in slots){
           val w=maxWidth*(slot.width/fw).toFloat();val fontScaled=maxWidth.value*(slot.font/fw).toFloat()
           val x=when(slot.align){"center"->slot.x-slot.width/2;"right"->slot.x-slot.width;else->slot.x}.coerceIn(0.0,(fw-slot.width).coerceAtLeast(0.0))
           val align=when(slot.align){"center"->androidx.compose.ui.text.style.TextAlign.Center;"right"->androidx.compose.ui.text.style.TextAlign.Right;else->androidx.compose.ui.text.style.TextAlign.Left}
           val txt=when(slot.role){"heading"->card.heading;"metric"->card.metric;"detail"->card.detail;"action"->when(card.action.kind){"draft-desk"->"Open draft";"favorites"->"Open favorites";"configure-manual"->"Edit";"note"->"Open note";else->"Open"};else->""}
           val h=fontScaled*1.42f
           Box(Modifier.offset(x=maxWidth*(x/fw).toFloat(),y=maxHeight*(slot.y/fh).toFloat()-h.dp/2).width(w).height(h.dp),contentAlignment=androidx.compose.ui.Alignment.Center){
                Text(txt,Modifier.fillMaxWidth(),style=GrapseePaperTypography.style(fontScaled,slot.role=="metric"),color=androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor(slot.ink)),textAlign=align,maxLines=1,softWrap=false,overflow=androidx.compose.ui.text.style.TextOverflow.Ellipsis)
           }
       }}else{
       val frac=when(row.variant){0,1->15f/fw;2->21f/fw;3->28f/fw;else->18f/fw}
       val textMax=when(row.variant){0,1->98f/fw;2->(fw-162f)/fw;3->(fw-179f)/fw;else->.78f}
       val ink=remember(row.ink){runCatching{androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor(row.ink))}.getOrDefault(p.text)}
       Column(Modifier.offset(x=maxWidth*frac,y=maxHeight*(if(row.variant==4).19f else .3f)).width(maxWidth*textMax)){
           PaperText(card.heading,p,12f,true,color=ink,maxLines=1);PaperText(card.metric,p,16f,true,color=ink,maxLines=2)}
       }
    }
    PaperText(card.metric+" · "+card.detail,p,15f,maxLines=4);PaperTextAction(p,card.metric,"desk-widget-activate",enabled,execute)
    Row{PaperTextAction(p,"Configure","desk-widget-config",enabled){panel="configure"};PaperTextAction(p,"Remove","desk-style-remove",enabled){save(null)}}
    if(panel.isNotEmpty())PaperFullPageDialog(p,{panel=""}){Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(18.dp)){
      PaperText(row.title,p,22f,true);PaperTextAction(p,"Done","desk-config-done"){panel=""};error?.let{PaperText(it,p,14f)}
      val all=m.notes.filter{!it.archived};val today=LocalDate.now()
      when{
        panel=="configure-manual"||row.purpose=="authored-manual-source"->{
          PaperText("Manual widget content",p,17f,true);PaperText("Only the text you enter here is shown. This is not live data.",p,13f)
          var title by remember(selection.id){mutableStateOf(manual?.label.orEmpty())};var value by remember(selection.id){mutableStateOf(manual?.value.orEmpty())};var detail by remember(selection.id){mutableStateOf(manual?.detail.orEmpty())}
          OutlinedTextField(title,{title=it},label={Text("Label")},singleLine=true);OutlinedTextField(value,{value=it},label={Text("Value")},singleLine=true);OutlinedTextField(detail,{detail=it},label={Text("Detail")},singleLine=true)
          val edit=PaperDeskManual(title,value,detail);PaperTextAction(p,"Save widget text","desk-save-manual",edit.valid()){if(!saveManual(edit))error="Widget has changed. Open it again."}
          PaperTextAction(p,"Clear widget text","desk-clear-manual",manual!=null){saveManual(null)}
        }
        panel=="all-notes"->{if(all.isEmpty())PaperText("No active notes yet.",p,14f);all.sortedByDescending{it.updated}.forEach{n->PaperTextAction(p,n.displayTitle,"desk-all-"+n.id){if(m.notes.any{it==n})m.showExpanded(ExpandedDestination.Detail(n.id))}}}
        panel=="quick-tools"->{PaperTextAction(p,"Create note","desk-create"){m.open(null)};PaperTextAction(p,"Create checklist","desk-checklist"){m.openChecklist()};PaperTextAction(p,"Create drawing","desk-drawing"){m.openDrawing(p.dark)}}
        panel=="recent-notes"||panel=="dated-checklists"->{val dated=panel=="dated-checklists";val list=all.filter{n->val ts=if(dated)n.checklistDueAt else n.updated;ts?.let{Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).toLocalDate()==today}==true}
          if(list.isEmpty())PaperText("No matching notes today.",p,14f);list.sortedByDescending{it.updated}.forEach{n->PaperTextAction(p,n.displayTitle,"desk-date-"+n.id){if(m.notes.any{it==n})m.showExpanded(ExpandedDestination.Detail(n.id))}}
          if(!dated){PaperText("Reminders due today",p,15f,true);val reminders=m.paperReminders
              if(!reminders.loaded||reminders.error!=null)PaperText("Reminders unavailable.",p,14f)
              else{val ids=all.associateBy{it.id};val due=reminders.items.filter{it.noteId in ids&&it.status==PaperReminderStatus.SCHEDULED&&Instant.ofEpochMilli(it.nextDueAtMillis?:it.dueAtMillis).atZone(ZoneId.systemDefault()).toLocalDate()==today}
                  if(due.isEmpty())PaperText("No reminders due today.",p,14f)
                  due.sortedBy{it.nextDueAtMillis?:it.dueAtMillis}.forEach{r->val note=ids[r.noteId];if(note!=null)PaperTextAction(p,note.displayTitle,"desk-due-"+r.id){if(reminders.items.any{it==r}&&m.notes.any{it==note})m.showExpanded(ExpandedDestination.Detail(note.id))}}
              }}
          }
        panel=="configure-countdown"||row.purpose in setOf("user-configured-target-date","authored-selected-countdown")->{var text by remember{mutableStateOf(selection.cfg.targetDay?.toString().orEmpty())}
          OutlinedTextField(text,{text=it},label={Text("Target date (YYYY-MM-DD)")});val target=runCatching{LocalDate.parse(text)}.getOrNull()
          PaperTextAction(p,"Save date","desk-set-date",target!=null){save(selection.copy(cfg=selection.cfg.copy(targetDay=target)))}}
        panel=="configure-focus"||row.purpose=="user-configured-local-focus-session"->{var text by remember{mutableStateOf("25")};OutlinedTextField(text,{text=it},label={Text("Focus minutes (1–240)")});val min=text.toIntOrNull()?.takeIf{it in 1..240}
          PaperTextAction(p,"Start focus session","desk-start-focus",min!=null){save(selection.copy(cfg=selection.cfg.copy(focusUntil=Instant.now().plusSeconds(min!!*60L))))}
          PaperTextAction(p,"Clear session","desk-clear-focus",selection.cfg.focusUntil!=null){save(selection.copy(cfg=selection.cfg.copy(focusUntil=null)))}}
        row.purpose=="user-selected-live-folder"->{m.folders.forEach{f->PaperTextAction(p,f.name,"desk-choose-folder-"+f.id){if(m.folders.any{it==f})save(selection.copy(cfg=selection.cfg.copy(folderId=f.id)))}}}
        panel in setOf("choose-note","choose-pinned","choose-checklist")||row.purpose in setOf("authored-pinned-note","authored-pinned-excerpt","user-selected-reading-note","user-selected-habit-tracker","user-created-journal-entry","user-authored-daily-note","user-pinned-active-note","open-real-checklist")->{
          val eligible=all.filter{(row.purpose !in setOf("user-pinned-active-note","authored-pinned-note","authored-pinned-excerpt")&&panel!="choose-pinned"||it.pinned)&&(row.purpose!="open-real-checklist"&&panel!="choose-checklist"||it.checklist)}
          if(eligible.isEmpty())PaperText("No eligible notes yet.",p,14f)
          eligible.forEach{n->PaperTextAction(p,n.displayTitle,"desk-choose-note-"+n.id){if(m.notes.any{it==n})save(selection.copy(cfg=selection.cfg.copy(noteId=n.id)))}}}
        else->PaperText(card.detail,p,15f)
      }
      PaperTextAction(p,if(selection.cfg.revealTitle)"Hide note and folder titles on widget"else"Show note and folder titles on widget","desk-widget-privacy"){
         save(selection.copy(cfg=selection.cfg.copy(revealTitle=!selection.cfg.revealTitle)))}
    }}
}
