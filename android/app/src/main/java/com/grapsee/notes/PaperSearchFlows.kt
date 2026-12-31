package com.grapsee.notes

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.text.Normalizer
import java.time.LocalDate
import java.util.Locale

internal enum class PaperSearchType(val label:String,val icon:String){Images("Images","Image"),Checklists("Checklists","ListChecks"),Scans("Scans","ScanLine"),Recordings("Recordings","Mic"),Drawings("Drawings","PenTool"),Files("Files","Paperclip")}
private fun paperScanAttachment(a:NoteAttachment)=a.sourceKind==NoteAttachmentKind.SCAN
/** Every displayed type count and corresponding result uses the same actual
 * note predicate. No invented attachment count, scan or recording. */
internal fun paperSearchTypeMatches(n:Note,type:PaperSearchType):Boolean=when(type){
    PaperSearchType.Images->n.attachments.any{it.mime.startsWith("image/")&&!paperScanAttachment(it)}
    PaperSearchType.Checklists->n.checklist||(!n.rich&&n.body.lineSequence().any{checklistTask(it)!=null})
    PaperSearchType.Scans->n.attachments.any(::paperScanAttachment)
    PaperSearchType.Recordings->n.attachments.any{it.sourceKind==NoteAttachmentKind.AUDIO}
    PaperSearchType.Drawings->n.attachments.any(::isDrawingNoteAttachment)
    PaperSearchType.Files->n.attachments.any{!it.mime.startsWith("image/")&&it.sourceKind!=NoteAttachmentKind.AUDIO&&!paperScanAttachment(it)&&!isDrawingNoteAttachment(it)}
}
private fun normalizedPaperSearch(s:String)=Normalizer.normalize(s,Normalizer.Form.NFC).lowercase(Locale.ROOT)
/** Match highlighting is computed from live text. Use an NFC normalized
 * display excerpt so multilingual literal matches retain correct offsets. */
internal fun paperSearchExcerpt(n:Note,query:String):String{
    val body=Normalizer.normalize(expandedNoteExcerpt(n).replace(Regex("\\s+")," "),Normalizer.Form.NFC)
    val term=normalizedPaperSearch(query.trim());val lower=normalizedPaperSearch(body);val at=if(term.isBlank())-1 else lower.indexOf(term)
    // A title/tag/filter-only hit and a case-fold expansion still need a
    // valid display prefix. Never cut a surrogate, flag or combining cluster.
    if(at<0||lower.length!=body.length)return paperSearchPrefix(body)
    // Match/context offsets use the same native grapheme boundaries as the
    // editor, not merely surrogate pairs. The original note never changes.
    val start=(at-45).coerceAtLeast(0);val end=(at+term.length+85).coerceAtMost(body.length)
    val (safeStart,safeEnd)=richExcerptWindowBounds(body,start,end)
    return (if(safeStart>0)"…"else"")+body.substring(safeStart,safeEnd)+(if(safeEnd<body.length)"…"else"")
}
/** Keep the ordinary 160 UTF-16 prefix budget, dropping a partial final
 * grapheme rather than publishing broken text; a pathological single cluster
 * exceeding the entire budget is represented by an honest ellipsis. */
private fun paperSearchPrefix(body:String):String{
    val limit=160
    if(body.length<=limit)return body
    val (clusterStart,clusterEnd)=richExcerptWindowBounds(body,limit-1,limit)
    if(clusterEnd<=limit)return body.substring(0,limit)
    return if(clusterStart==0)"…"else body.substring(0,clusterStart)
}
@Composable private fun PaperHighlighted(p:GrapseePaperPalette,text:String,query:String,modifier:Modifier=Modifier){
    val normalized=Normalizer.normalize(text,Normalizer.Form.NFC);val lower=normalizedPaperSearch(normalized);val term=normalizedPaperSearch(query.trim())
    val styled=buildAnnotatedString{
        append(normalized)
        if(term.isNotEmpty()&&lower.length==normalized.length){var at=lower.indexOf(term)
            while(at>=0){addStyle(SpanStyle(background=Color(if(p.dark)0xff846528 else 0xffffe493),color=if(p.dark)Color(0xfffff4d0)else p.text,fontWeight=FontWeight.Bold),at,at+term.length);at=lower.indexOf(term,at+term.length)}
        }
    }
    Text(styled,modifier=modifier,style=GrapseePaperTypography.style(12.8f),color=p.secondary,maxLines=2,overflow=TextOverflow.Ellipsis)
}

private class PaperVoiceHandle{
    var recognizer:SpeechRecognizer?=null;var generation=0;var permissionToken:Int?=null;var live=false
    fun stop(){generation++;permissionToken=null;val old=recognizer;recognizer=null;runCatching{old?.cancel()};runCatching{old?.destroy()}}
}
/** A real offline-only Android recognizer. Never instantiate a network
 * recognizer or ask permission before the user taps this microphone. */
@Composable private fun PaperSearchVoice(p:GrapseePaperPalette,onText:(String)->Unit){
    val context=LocalContext.current;val owner=LocalLifecycleOwner.current
    val handle=remember{PaperVoiceHandle()};var listening by remember{mutableStateOf(false)};var message by remember{mutableStateOf<String?>(null)}
    val latest by rememberUpdatedState(onText)
    fun available()=Build.VERSION.SDK_INT>=31&&runCatching{SpeechRecognizer.isOnDeviceRecognitionAvailable(context)}.getOrDefault(false)
    fun stop(){handle.stop();listening=false}
    fun start(){
        if(!handle.live||!owner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED))return
        if(!available()){message="Offline voice search isn't available on this device. Typed search still works.";return}
        stop();message=null
        try{
            val generation=++handle.generation
            val recognizer=if(Build.VERSION.SDK_INT>=31)SpeechRecognizer.createOnDeviceSpeechRecognizer(context)else null
            if(recognizer==null){message="Offline voice search unavailable.";return}
            handle.recognizer=recognizer
            recognizer.setRecognitionListener(object:RecognitionListener{
                override fun onReadyForSpeech(params:Bundle?){}
                override fun onBeginningOfSpeech(){}
                override fun onRmsChanged(rmsdB:Float){}
                override fun onBufferReceived(buffer:ByteArray?){}
                override fun onEndOfSpeech(){}
                override fun onError(error:Int){if(handle.generation==generation){stop();message="Offline speech wasn't recognised. Try again or type your search."}}
                override fun onResults(results:Bundle?){if(handle.generation==generation){val phrase=results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim().orEmpty();stop();if(phrase.isNotBlank())latest(phrase)else message="No speech was recognised."}}
                override fun onPartialResults(partialResults:Bundle?){}
                override fun onEvent(eventType:Int,params:Bundle?){}
            })
            recognizer.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true).putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS,false).putExtra(RecognizerIntent.EXTRA_MAX_RESULTS,1))
            listening=true
        }catch(_:Exception){stop();message="Offline voice search isn't available. Typed search still works."}
    }
    val permission=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){granted->
        val accepted=handle.permissionToken==handle.generation&&handle.live&&owner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        handle.permissionToken=null
        if(accepted){if(granted)start()else message="Microphone permission was declined. Typed search still works."}
    }
    DisposableEffect(owner){
        handle.live=owner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        val observer=LifecycleEventObserver{_,event->when(event){Lifecycle.Event.ON_START->handle.live=true;Lifecycle.Event.ON_STOP->{handle.live=false;stop()};else->Unit}}
        owner.lifecycle.addObserver(observer)
        onDispose{owner.lifecycle.removeObserver(observer);handle.live=false;handle.stop()}
    }
    PaperIconButton(if(listening)"Square"else"Mic",if(listening)"Stop voice search"else"Offline voice search",p,Modifier.testTag("paper-search-voice"),size=18.dp,tint=p.secondary){
        if(listening)stop()else if(!available())message="Offline voice search isn't available on this device. Typed search still works."
        else if(context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED)start()
        else if(handle.live){
            handle.permissionToken=++handle.generation
            try{permission.launch(Manifest.permission.RECORD_AUDIO)}catch(_:Exception){handle.permissionToken=null;message="Microphone permission is unavailable. Typed search still works."}
        }
    }
    message?.let{feedback->PaperPopupTheme(p){AlertDialog(onDismissRequest={message=null},containerColor=p.surface,title={PaperText("Voice search",p,18f,true)},text={PaperText(feedback,p,14f,maxLines=6)},confirmButton={TextButton(onClick={message=null}){Text("OK")}})}}
}

@Composable internal fun PaperSearchPage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onRoot:(String)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val snap=m.snapshot();val query=m.query;val today=LocalDate.now()
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    var scope by rememberSaveable{mutableIntStateOf(0)};var typeKey by rememberSaveable{mutableStateOf<String?>(null)}
    val type=typeKey?.let{key->PaperSearchType.entries.firstOrNull{it.name==key}}
    var titleSort by rememberSaveable{mutableStateOf(false)};var filterOpen by rememberSaveable{mutableStateOf(false)};var sortOpen by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val active=remember(snap.notes){snap.notes.filterNot{it.archived}}
    val input=remember(snap.notes,snap.folders,snap.tags,snap.collections){searchMatchingSnapshot(snap)}
    data class Projection(val query:String,val snap:NotebookSnapshot,val result:NotebookSearchResult)
    val computed by produceState<Projection?>(null,query,input){value=null;if(query.isNotBlank())delay(60);value=withContext(Dispatchers.Default){Projection(query,input,searchNotebook(input,query))}}
    val result=computed?.takeIf{it.query==query&&it.snap==input}?.result
    val showResults=query.isNotBlank()||type!=null||scope!=0
    val noteMatches=if(scope==0||scope==1)(result?.notes.orEmpty()).filter{type==null||paperSearchTypeMatches(it,type)}.let{if(titleSort)it.sortedBy{n->n.displayTitle.lowercase(Locale.ROOT)}else it}else emptyList()
    val displayedScope=scope;val displayedType=typeKey;val liveNoteMatches by rememberUpdatedState(noteMatches)
    fun requestDelete(note:Note){
        if(scope==displayedScope&&typeKey==displayedType&&m.query==query&&liveNoteMatches.any{it==note})
            m.requestPageNoteDelete(note,destructiveOwner,SearchPageDeleteContext(query,snap,displayedScope,displayedType))
    }
    val folderMatches=if(type==null&&(scope==0||scope==2))result?.folders.orEmpty()else emptyList()
    val tagMatches=if(type==null&&(scope==0||scope==3))result?.tags.orEmpty()else emptyList()
    val collectionMatches=if(type==null&&(scope==0||scope==4))result?.collections.orEmpty()else emptyList()
    val counts by produceState<Map<PaperSearchType,Int>?>(null,active){value=null;value=withContext(Dispatchers.Default){PaperSearchType.entries.associateWith{t->active.count{paperSearchTypeMatches(it,t)}}}}
    val ime=WindowInsets.ime.getBottom(LocalDensity.current)>0
    fun blur(){focus.clearFocus(force=true);keyboard?.hide()}
    fun submit(){if(query.isNotBlank())m.recordSearch(query);blur()}
    fun openNote(n:Note){submit();onNavigate(ExpandedDestination.Detail(n.id))}
    BackHandler{blur();onBack()}
    val nonNoteEmpty=scope>1&&type==null&&folderMatches.isEmpty()&&tagMatches.isEmpty()&&collectionMatches.isEmpty()
    val entries=if(result==null)null else if(!showResults)2 else 2+
        (if(scope==0||scope==1||type!=null)1+noteMatches.size.coerceAtLeast(1)else 0)+
        (if(folderMatches.isNotEmpty())1+folderMatches.size else 0)+(if(tagMatches.isNotEmpty())2 else 0)+
        (if(collectionMatches.isNotEmpty())1+collectionMatches.size else 0)+(if(nonNoteEmpty)1 else 0)
    // Per-route saveable scroll plus actual result projection identity. Do
    // not clamp a saved result anchor against the temporary loading list.
    val scroll=rememberProjectionScroll("$scope:$typeKey:$titleSort:$query",entries)
    PaperPortraitPage(p,"expanded-search",receiptInTabs=!ime){
        PaperPageHeader(p,"Search",{blur();onBack()}){PaperTextAction(p,"Done","search-submit"){if(query.isBlank()&&!showResults){blur();onBack()}else submit()}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp).testTag("paper-search-list"),state=scroll){
            item("header"){Column{
                Spacer(Modifier.height(18.dp));PaperInputField(p,query,{m.query=it;typeKey=null},"Search your notes","search-input","Search",imeAction=ImeAction.Search,onSubmit=::submit){
                    if(query.isNotEmpty())PaperIconButton("CircleX","Clear query",p,Modifier.testTag("search-clear-query"),size=18.dp,tint=p.secondary){m.query="";typeKey=null}
                    else PaperSearchVoice(p){phrase->m.query=phrase;typeKey=null;m.recordSearch(phrase);blur()}
                }
                Spacer(Modifier.height(8.dp))
                PaperSearchScopes(p,scope,{scope=it;typeKey=null},{blur();filterOpen=true})
                Spacer(Modifier.height(12.dp))
            }}
            if(!showResults)item("rest"){Column{
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Recent searches",p,18f,true,Modifier.weight(1f));PaperTextAction(p,"Clear","search-clear-history",enabled=snap.recentSearches.isNotEmpty()&&!m.busy){m.clearSearches()}}
                if(snap.recentSearches.isEmpty())PaperText("No recent searches",p,13f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))
                else snap.recentSearches.take(8).forEach{term->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-search-history-$term").clickable{m.query=term;m.recordSearch(term);typeKey=null;scope=0;blur()},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                    GrapseePaperIcon("History",null,Modifier.size(17.dp),tint=p.secondary);PaperText(term,p,14f,modifier=Modifier.weight(1f),maxLines=2);GrapseePaperIcon("ArrowUpLeft",null,Modifier.size(16.dp),tint=p.muted)
                }}
                Spacer(Modifier.height(7.dp));PaperRule(p);Spacer(Modifier.height(15.dp))
                Row(Modifier.fillMaxWidth().heightIn(min=78.dp),verticalAlignment=Alignment.CenterVertically){
                    Column(Modifier.weight(1f)){PaperText("Find by type",p,21f,true,maxLines=2);PaperHomeArt("greeting_stroke",p.dark,Modifier.align(Alignment.CenterHorizontally).size(55.dp,8.dp))}
                    if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k1),null,Modifier.size(112.dp,78.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
                };Spacer(Modifier.height(13.dp))
                PaperSearchType.entries.chunked(if(LocalDensity.current.fontScale>1.4f)1 else 2).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
                    row.forEach{t->Row(Modifier.weight(1f).heightIn(min=56.dp).clip(RoundedCornerShape(15.dp)).background(p.fill).testTag("paper-search-type-${t.name.lowercase()}").clickable{typeKey=t.name;scope=1;blur()}.padding(horizontal=14.dp,vertical=8.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                        GrapseePaperIcon(t.icon,null,Modifier.size(20.dp),tint=p.action);PaperText(t.label,p,13.5f,true,Modifier.weight(1f),maxLines=2);PaperText(counts?.get(t)?.toString()?:"…",p,12.5f,color=p.secondary)
                    }}
                };Spacer(Modifier.height(15.dp))}
                Spacer(Modifier.height(5.dp));PaperSearchTagChips(p,snap.tags){tag->m.query=tag.name;scope=0;typeKey=null;submit()};Spacer(Modifier.height(12.dp))
            }}else{
                if(scope==0||scope==1||type!=null){
                    item("notes-heading"){Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(if(result==null)"search-results-loading"else"search-results-ready"),verticalAlignment=Alignment.CenterVertically){
                        PaperText(if(result==null)"Searching…"else "${noteMatches.size} ${if(noteMatches.size==1)"note"else"notes"}",p,18f,true,Modifier.weight(1f))
                        if(type!=null)PaperTextAction(p,"${type.label} ×","paper-search-clear-type"){typeKey=null;scope=0}
                        Box{PaperIconButton("ArrowDownWideNarrow","Sort results",p,Modifier.testTag("paper-search-sort"),size=20.dp,tint=p.secondary){sortOpen=true};PaperDropdownMenu(p,sortOpen,{sortOpen=false}){
                            DropdownMenuItem(text={Text("Last edited")},onClick={titleSort=false;sortOpen=false});DropdownMenuItem(text={Text("Name")},onClick={titleSort=true;sortOpen=false})}}
                    }}
                    if(result!=null&&noteMatches.isEmpty())item("no-notes"){PaperText("No matching notes.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))}
                    items(noteMatches,key={"search-note-${it.id}"}){n->PaperResultRow(p,m,n,query,today,{openNote(n)},{requestDelete(n)})}
                }
                if(folderMatches.isNotEmpty()){
                    item("folder-heading"){PaperText("${folderMatches.size} ${if(folderMatches.size==1)"folder"else"folders"}",p,18f,true,Modifier.padding(vertical=12.dp))}
                    items(folderMatches,key={"search-folder-${it.id}"}){f->Row(Modifier.fillMaxWidth().heightIn(min=65.dp).testTag("search-folder-${f.id}").clickable{submit();onRoot("folder:${f.id}")},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                        PaperFolderArtwork(f,p,Modifier.size(55.dp,44.dp));PaperText(f.name,p,14.8f,true,Modifier.weight(1f),maxLines=2);GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
                    };PaperRule(p)}
                }
                if(tagMatches.isNotEmpty()){item("tag-heading"){PaperText("${tagMatches.size} ${if(tagMatches.size==1)"tag"else"tags"}",p,18f,true,Modifier.padding(top=24.dp,bottom=12.dp))};item("tag-results"){PaperSearchTagChips(p,tagMatches){tag->submit();onNavigate(ExpandedDestination.Collection("tag:${tag.id}"))}}}
                if(collectionMatches.isNotEmpty()){item("collection-heading"){PaperText("${collectionMatches.size} collections",p,18f,true,Modifier.padding(vertical=12.dp))};items(collectionMatches,key={"search-collection-${it.id}"}){c->Row(Modifier.fillMaxWidth().heightIn(min=54.dp).clickable{submit();onNavigate(if(c.id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(c.id))},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                    GrapseePaperIcon("Layers",null,Modifier.size(21.dp),tint=p.action);Column(Modifier.weight(1f)){PaperText(c.name,p,14.8f,true,maxLines=2);PaperText(c.description,p,12.3f,color=p.secondary,maxLines=2)};GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
                };PaperRule(p)}}
                if(nonNoteEmpty)item("scope-empty"){PaperText(if(result==null)"Searching…"else"No matching results.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp).testTag(if(result==null)"search-results-loading"else"search-results-ready"))}
                item("tail"){Spacer(Modifier.height(18.dp))}
            }
        }
        if(!ime)PaperTabs(m,p,"notes",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(filterOpen)PaperPopupTheme(p){AlertDialog(onDismissRequest={filterOpen=false},containerColor=p.surface,title={PaperText("Search filters",p,18f,true)},text={Column(Modifier.heightIn(max=400.dp).verticalScroll(androidx.compose.foundation.rememberScrollState())){
        listOf("All","Notes","Folders","Tags","Collections").forEachIndexed{i,label->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("search-option-$i").clickable{scope=i;typeKey=null},verticalAlignment=Alignment.CenterVertically){RadioButton(scope==i,onClick=null);Text(label)}}
        PaperRule(p);PaperSearchType.entries.forEach{t->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable{typeKey=t.name;scope=1},verticalAlignment=Alignment.CenterVertically){RadioButton(type==t,onClick=null);Text(t.label)}}
    }},confirmButton={TextButton(onClick={filterOpen=false}){Text("Done")}})}
    m.pageNoteDeleteFor(destructiveOwner)?.let{request->
        PaperDeleteNoteDialog(p,m,request){
            request.matchesSearchProjection(scope,typeKey,liveNoteMatches.any{it==request.note})
        }
    }
}
@Composable private fun PaperSearchScopes(p:GrapseePaperPalette,scope:Int,onSelect:(Int)->Unit,onMore:()->Unit){
    val labels=listOf("All","Notes","Folders","Tags");val icons=listOf(null,"FileText","Folder","Tag");val weights=listOf(.62f,.95f,1.12f,.91f)
    BoxWithConstraints(Modifier.fillMaxWidth().testTag("search-pills")){
        val compact=maxWidth<330.dp||LocalDensity.current.fontScale>1.25f
        Column{
            labels.indices.chunked(if(compact)2 else 4).forEachIndexed{row,indices->Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){
                indices.forEach{i->Box(Modifier.weight(if(compact)1f else weights[i]).heightIn(min=48.dp).testTag("search-filter-${labels[i].lowercase()}").semantics{selected=scope==i}.clickable(role=Role.Tab){onSelect(i)},contentAlignment=Alignment.Center){
                    Row(Modifier.fillMaxWidth().heightIn(min=31.dp).clip(RoundedCornerShape(18.dp)).background(if(scope==i)p.tint else p.fill).padding(horizontal=5.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp,Alignment.CenterHorizontally)){
                        icons[i]?.let{GrapseePaperIcon(it,null,Modifier.size(15.dp),tint=if(scope==i)p.action else p.secondary)}
                        PaperText(labels[i],p,12.5f,true,color=if(scope==i)p.action else p.secondary,maxLines=2)
                    }
                }}
                if(!compact||row==1)PaperIconButton("SlidersHorizontal","Search filters",p,Modifier.testTag("search-filter-more"),size=19.dp,tint=p.secondary,action=onMore)
            }}
        }
    }
}
@Composable private fun PaperSearchTagChips(p:GrapseePaperPalette,tags:List<NoteTag>,onTag:(NoteTag)->Unit){
    LazyRow(Modifier.fillMaxWidth().heightIn(min=48.dp),horizontalArrangement=Arrangement.spacedBy(7.dp)){
        items(tags,key={it.id}){tag->Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("paper-search-tag-${tag.id}").clickable{onTag(tag)},contentAlignment=Alignment.Center){
            Box(Modifier.heightIn(min=28.dp).clip(RoundedCornerShape(9.dp)).background(p.tint).padding(horizontal=11.dp,vertical=4.dp)){PaperText("#${tag.name}",p,12.5f,true,color=p.action,maxLines=2)}
        }}
    }
}
@Composable private fun PaperResultRow(p:GrapseePaperPalette,m:NotesModel,n:Note,query:String,today:LocalDate,onOpen:()->Unit,onDelete:()->Unit){
    Column(Modifier.fillMaxWidth().heightIn(min=95.dp)){
        Row(Modifier.fillMaxWidth().heightIn(min=85.dp),verticalAlignment=Alignment.Top){
            Row(Modifier.weight(1f).heightIn(min=85.dp).testTag("search-note-${n.id}").clickable(role=Role.Button,onClick=onOpen).padding(top=4.dp),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                PaperNoteArt(n,p.dark,p,Modifier.size(57.dp,57.dp),false)
                Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(3.dp)){
                    PaperText(n.displayTitle,p,15f,true,maxLines=3);val excerpt=remember(n,query){paperSearchExcerpt(n,query)};PaperHighlighted(p,excerpt,query)
                    val folder=m.folders.firstOrNull{it.id==n.folderId}?.name?:"Notes";PaperText("$folder · ${paperDate(n.updated,today)}",p,11.5f,color=p.secondary,maxLines=2)
                }
            };PaperNoteMenu(m,n,p,{onDelete()})
        };PaperRule(p,Modifier.padding(start=70.dp))
    }
}
