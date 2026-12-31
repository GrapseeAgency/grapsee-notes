package com.grapsee.notes

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.text.style.TextOverflow
import java.text.DateFormat
import java.time.LocalDate
import java.time.Instant
import java.time.Duration
import java.util.Date
import java.util.Locale

internal val LocalPaperShowCovers=staticCompositionLocalOf{true}
internal val LocalPaperIllustrations=staticCompositionLocalOf{true}
private fun paperTimeLabel(time:Long)=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(Date(time))
@Composable internal fun PaperManagementHero(p:GrapseePaperPalette,title:String,summary:String,art:Int?,modifier:Modifier=Modifier){
    Row(modifier.fillMaxWidth().heightIn(min=108.dp),verticalAlignment=Alignment.CenterVertically){
        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)){PaperText(summary,p,13f,color=p.secondary,maxLines=3);PaperText(title,p,29f,true,maxLines=3);PaperHomeArt("greeting_stroke",p.dark,Modifier.size(73.dp,9.dp))}
        if(art!=null&&LocalPaperIllustrations.current)Image(painterResource(art),null,Modifier.size(107.dp,88.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
    }
}
/** The normal reference viewport has measured paper group spacing. Compact,
 * keyboard and enlarged-type layouts retain their existing adaptive rows. */
@Composable internal fun paperDMeasuredOptics():Boolean{
    val cfg=LocalConfiguration.current;val density=LocalDensity.current
    return cfg.screenWidthDp>=380&&cfg.screenHeightDp>=800&&density.fontScale<=1.05f&&WindowInsets.ime.getBottom(density)==0
}
@Composable internal fun PaperLibrarySettingsRow(p:GrapseePaperPalette,label:String,icon:String,detail:String="",tag:String,enabled:Boolean=true,onClick:()->Unit){
    PaperMeasuredSettingsRow(p,label,icon,detail,tag,enabled,onClick=onClick)
}
/** Same real route/click/AX control; optional measured group separators are
 * purely native presentation, and the true target never falls below 48dp. */
@Composable internal fun PaperMeasuredSettingsRow(p:GrapseePaperPalette,label:String,icon:String,detail:String="",tag:String,enabled:Boolean=true,
    rowHeight:Dp=52.dp,showDivider:Boolean=true,onClick:()->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=rowHeight.coerceAtLeast(48.dp)).testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=onClick),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
        GrapseePaperIcon(icon,null,Modifier.size(20.dp),tint=p.text);PaperText(label,p,14.8f,modifier=Modifier.weight(1f),maxLines=3)
        if(detail.isNotBlank())PaperText(detail,p,12.5f,color=p.secondary,maxLines=3)
        GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=p.muted)
    };if(showDivider)PaperRule(p,Modifier.padding(start=33.dp))
}
@Composable private fun PaperMoreProfileName(name:String,summary:String,p:GrapseePaperPalette,regular:Boolean,modifier:Modifier){
    val density=LocalDensity.current
    var lineRight by remember(name,density){mutableStateOf(0.dp)}
    var lineWidth by remember(name,density){mutableStateOf(0.dp)}
    Column(modifier.padding(top=if(regular)14.dp else 0.dp)){
        if(regular){
            Text(name,style=GrapseePaperTypography.style(27f,true),color=p.text,maxLines=4,overflow=TextOverflow.Ellipsis,onTextLayout={layout->
                val last=(layout.lineCount-1).coerceAtLeast(0)
                if(layout.lineCount>0){val l=minOf(layout.getLineLeft(last),layout.getLineRight(last));val r=maxOf(layout.getLineLeft(last),layout.getLineRight(last))
                    lineRight=with(density){r.toDp()};lineWidth=with(density){(r-l).coerceAtLeast(0f).toDp()}}
            })
            BoxWithConstraints(Modifier.fillMaxWidth().height(9.dp)){
                val width=minOf(44.dp,lineWidth*.6f,maxWidth)
                if(width>0.dp)PaperHomeArt("greeting_stroke",p.dark,Modifier.absoluteOffset(x=(lineRight-width).coerceIn(0.dp,(maxWidth-width).coerceAtLeast(0.dp))).size(width,9.dp))
            }
        }else PaperText(name,p,27f,true,maxLines=4)
        Spacer(Modifier.height(if(regular)11.dp else 5.dp));PaperText(summary,p,13f,color=p.secondary)
    }
}
@Composable internal fun PaperMorePage(m:NotesModel,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot();val active=s.notes.filterNot{it.archived};val name=m.paperDisplayName.trim();val context=LocalContext.current;val catalog=m.noteCatalog
    val regular=paperDMeasuredOptics()
    val templateCount by produceState<Int?>(null,catalog){value=catalog?.let{actual->withContext(Dispatchers.IO){runCatching{val built=actual.templates+paperAdditionalTemplates;PaperTemplateStore(context.filesDir.toPath().resolve("paper-templates-v1.json"),built).snapshot().templates(built).size}.getOrNull()}}}
    PaperPortraitPage(p,"expanded-more",receiptInTabs=true){
        PaperHomeHeader(p,p.dark,{onNavigate(ExpandedDestination.Search)},{onNavigate(ExpandedDestination.Notifications)},title="Grapsee More",unread=m.paperReminders.unreadCount)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=139.dp).padding(end=if(regular)9.dp else 0.dp),verticalAlignment=Alignment.CenterVertically){
                PaperMoreProfileName(name.ifBlank{"My notebook"},"${active.size} notes · ${s.folders.size} folders",p,regular,Modifier.weight(1f))
                if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k8),null,Modifier.padding(bottom=if(regular)6.dp else 0.dp).size(109.dp,95.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
            }
            if(regular){Spacer(Modifier.height(4.dp));PaperRule(p)}
            Spacer(Modifier.height(if(regular)22.dp else 18.dp));PaperText("Library",p,19f,true,Modifier.padding(bottom=if(regular)6.dp else 10.dp))
            listOf(
                Triple("All notes","BookOpen",ExpandedDestination.AllNotes to active.size),
                Triple("Pinned & favourites","Pin",ExpandedDestination.Favorites to active.count{it.pinned||it.favorite}),
                Triple("Collections","Layers",ExpandedDestination.CollectionsLibrary to s.collections.size),
                Triple("Templates","LayoutTemplate",ExpandedDestination.Templates to ((m.noteCatalog?.templates?.size?:0)+paperAdditionalTemplates.size)),
                Triple("Attachments","Paperclip",ExpandedDestination.Attachments to s.notes.sumOf{it.attachments.size}),
                Triple("Archive","Archive",ExpandedDestination.Archive to s.notes.count{it.archived}),
                Triple("Recently deleted","Trash2",ExpandedDestination.Bin to s.deletedNotes.size)
            ).forEachIndexed{i,(label,icon,destination)->PaperMeasuredSettingsRow(p,label,icon,if(i==3)templateCount?.toString().orEmpty()else destination.second.toString(),listOf("paper-more-all-notes","more-favorites","paper-more-collections","more-templates","more-attachments","more-archive","more-bin")[i],rowHeight=if(regular)54.dp else 52.dp,showDivider=!regular||i!=6){onNavigate(destination.first)}}
            if(regular){Spacer(Modifier.height(8.dp));PaperRule(p)}
            Spacer(Modifier.height(if(regular)22.dp else 18.dp));PaperMeasuredSettingsRow(p,"Settings","Settings","",tag="paper-more-settings",showDivider=!regular){onNavigate(ExpandedDestination.Settings)}
            Spacer(Modifier.height(14.dp))
            PaperMeasuredSettingsRow(p,"Draft widget","FileText","",tag="paper-more-draft-desk"){onNavigate(ExpandedDestination.DraftDesk)}
            Spacer(Modifier.height(14.dp))
        }
        PaperTabs(m,p,"more",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
}
@Composable internal fun PaperAllNotesPage(m:NotesModel,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val active=m.notes.filterNot{it.archived}
    var grid by rememberSaveable{mutableStateOf(m.paperDefaultGrid)};var sort by rememberSaveable{mutableIntStateOf(0)};var menu by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val sorted=when(sort){1->active.sortedBy{it.displayTitle.lowercase(Locale.ROOT)};2->active.sortedBy{it.updated};else->active.sortedByDescending{it.updated}}
    val today=LocalDate.now()
    PaperPortraitPage(p,"paper-all-notes",receiptInTabs=true){
        PaperHomeHeader(p,p.dark,{onNavigate(ExpandedDestination.Search)},{onNavigate(ExpandedDestination.Notifications)},unread=m.paperReminders.unreadCount)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("hero"){PaperManagementHero(p,"All notes","${active.size} notes · ${m.folders.size} folders",R.drawable.paper_k0);PaperRule(p);Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                Box(Modifier.weight(1f)){Row(Modifier.heightIn(min=48.dp).clickable{menu=true}.testTag("paper-all-sort"),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){GrapseePaperIcon("ArrowDownWideNarrow",null,Modifier.size(20.dp),tint=p.action);PaperText(listOf("Last edited","Name","Oldest")[sort],p,13f,color=p.secondary)};PaperDropdownMenu(p,menu,{menu=false}){listOf("Last edited","Name","Oldest").forEachIndexed{i,label->DropdownMenuItem(text={Text(label)},onClick={sort=i;menu=false})}}}
                PaperIconButton("LayoutGrid","Grid view",p,Modifier.testTag("paper-all-grid").semantics{selected=grid},tint=if(grid)p.action else p.secondary){grid=true}
                PaperIconButton("List","List view",p,Modifier.testTag("paper-all-list").semantics{selected=!grid},tint=if(!grid)p.action else p.secondary){grid=false}
            }}
            if(grid){items(sorted.chunked(2),key={it.first().id}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(12.dp)){row.forEach{n->PaperBookCard(m,n,p,p.dark,today,Modifier.weight(1f),{onNavigate(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)},tagPrefix="paper-all-note-")};repeat(2-row.size){Spacer(Modifier.weight(1f))}}}}
            else items(sorted,key={it.id}){n->PaperFolderNoteRow(p,m,n,today,{onNavigate(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)},77.dp)}
            if(sorted.isEmpty())item("empty"){PaperText("No notes yet.",p,14f,color=p.secondary)}
        }
        PaperTabs(m,p,"notes",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
}
/** All menu actions carry the exact real archived record shown when opened.
 * A stale same-ID replacement cannot receive a restore/delete/metadata action. */
@Composable private fun PaperArchivedNoteMenu(m:NotesModel,n:Note,p:GrapseePaperPalette,
    onOpen:(String)->Unit,onTrash:(NotebookSnapshot,Note)->Unit,onError:(String)->Unit){
    var shown by remember(n.id){mutableStateOf<Pair<NotebookSnapshot,Note>?>(null)}
    fun act(action:(NotebookSnapshot,Note)->Unit){
        val target=shown;shown=null
        if(target==null||m.busy||!m.readable||m.snapshot()!=target.first||target.first.notes.firstOrNull{it.id==target.second.id}!=target.second||!target.second.archived){
            onError("The archived note changed. Open its options again.");return
        }
        action(target.first,target.second)
    }
    Box{
        PaperIconButton("Ellipsis","Options for "+n.displayTitle,p,Modifier.testTag("paper-archive-options-${n.id}"),size=20.dp,enabled=m.readable&&!m.busy){
            val snapshot=m.snapshot()
            if(snapshot.notes.firstOrNull{it.id==n.id}==n&&n.archived)shown=snapshot to n
            else onError("The archived note changed. Open its options again.")
        }
        val live=shown?.second
        PaperDropdownMenu(p,shown!=null,{shown=null}){
            if(live!=null){
                DropdownMenuItem(text={Text("Open note")},modifier=Modifier.heightIn(min=48.dp).testTag("paper-archive-open-${live.id}"),onClick={act{_,note->onOpen(note.id)}})
                DropdownMenuItem(text={Text("Edit")},modifier=Modifier.heightIn(min=48.dp),onClick={act{_,note->m.open(note)}})
                DropdownMenuItem(text={Text(if(live.pinned)"Unpin"else"Pin")},modifier=Modifier.heightIn(min=48.dp),onClick={act{_,note->m.setNoteMetadata(note.id,pinned=!note.pinned)}})
                DropdownMenuItem(text={Text(if(live.favorite)"Remove from favourites"else"Add to favourites")},modifier=Modifier.heightIn(min=48.dp),onClick={act{_,note->m.setNoteMetadata(note.id,favorite=!note.favorite)}})
                DropdownMenuItem(text={Text("Restore")},modifier=Modifier.heightIn(min=48.dp).testTag("paper-archive-restore-${live.id}"),onClick={act{s,note->if(!m.restorePaperArchived(s,listOf(note)))onError("The note changed. Try again.")}})
                DropdownMenuItem(text={Text("Move to Bin",color=p.destructive)},modifier=Modifier.heightIn(min=48.dp).testTag("paper-archive-trash-${live.id}"),onClick={act{s,note->onTrash(s,note)}})
            }
        }
    }
}

/** Archive dates are separate from edit dates. Undated legacy records
 * remain honestly undated and follow all dated records in both directions. */
internal fun orderPaperArchiveNotes(notes:List<Note>,sort:Int):List<Note> = when(sort){
    1->notes.sortedWith(compareBy<Note>{it.displayTitle.lowercase(Locale.ROOT)}.thenBy{it.id})
    2->notes.sortedWith(compareBy<Note>{it.archivedAt==null}.thenBy{it.archivedAt}.thenBy{it.id})
    else->notes.sortedWith(compareBy<Note>{it.archivedAt==null}.thenByDescending{it.archivedAt}.thenBy{it.id})
}
@Composable internal fun PaperArchivePage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val archived=m.notes.filter{it.archived}
    var query by rememberSaveable{mutableStateOf("")};var selecting by rememberSaveable{mutableStateOf(false)}
    val selectionSnapshots=remember{mutableStateMapOf<String,Note>()}
    var grid by rememberSaveable{mutableStateOf(m.paperDefaultGrid)};var sort by rememberSaveable{mutableIntStateOf(0)}
    var sortMenu by rememberSaveable{mutableStateOf(false)};var filterMenu by rememberSaveable{mutableStateOf(false)}
    // null is every actual folder, empty means real unfiled notes.
    var folderFilter by rememberSaveable{mutableStateOf<String?>(null)}
    var confirm by remember{mutableStateOf<Pair<NotebookSnapshot,List<Note>>?>(null)};var failure by remember{mutableStateOf<String?>(null)}
    var pendingSelection by remember{mutableStateOf<Pair<Set<String>,Boolean>?>(null)}
    LaunchedEffect(m.busy,m.notes,m.deletedNotes,pendingSelection){
        val pending=pendingSelection
        if(pending!=null&&!m.busy){
            val (ids,toBin)=pending
            val done=if(toBin)ids.all{id->m.deletedNotes.any{it.id==id}&&m.notes.none{it.id==id}}
                else ids.all{id->m.notes.any{it.id==id&&!it.archived}}
            if(done){selectionSnapshots.clear();selecting=false}
            else failure=m.error?:"The selected notes could not be changed. Review the selection."
            pendingSelection=null
        }
    }
    val sortLabels=listOf("Date archived","Name","Oldest archived")
    val filtered=orderPaperArchiveNotes(archived.filter{(folderFilter==null||it.folderId.orEmpty()==folderFilter)&&(it.displayTitle.contains(query,true)||visibleNoteBody(it).contains(query,true))},sort)
    val today=LocalDate.now()
    fun selectedRows():Pair<NotebookSnapshot,List<Note>>?{
        val s=m.snapshot();val chosen=selectionSnapshots.values.toList()
        if(chosen.isEmpty()||chosen.any{!it.archived||s.notes.firstOrNull{n->n.id==it.id}!=it}){failure="Selected notes changed. Select again.";return null}
        return s to chosen
    }
    fun open(n:Note){onNavigate(ExpandedDestination.Detail(n.id))}
    fun toggle(n:Note){if(n.id in selectionSnapshots)selectionSnapshots.remove(n.id)else selectionSnapshots[n.id]=n}
    @Composable fun options(n:Note){PaperArchivedNoteMenu(m,n,p,{onNavigate(ExpandedDestination.Detail(it))},{s,note->confirm=s to listOf(note)},{failure=it})}
    PaperPortraitPage(p,"paper-archive",receiptInTabs=!selecting){
        PaperPageHeader(p,"Archive",onBack){PaperTextAction(p,if(selecting)"Done"else"Select","paper-archive-select",!m.busy){selecting=!selecting;selectionSnapshots.clear()}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("hero"){
                PaperManagementHero(p,"Archived notes","${archived.size} notes",R.drawable.paper_k4)
                PaperInputField(p,query,{query=it},"Search archive","paper-archive-query","Search"){
                    Box{
                        PaperIconButton("SlidersHorizontal","Filter archived notes by folder",p,Modifier.testTag("paper-archive-filter"),tint=if(folderFilter==null)p.secondary else p.action){filterMenu=true}
                        PaperDropdownMenu(p,filterMenu,{filterMenu=false}){
                            val choices=listOf(null to "All folders","" to "Unfiled")+m.folders.map{it.id to it.name}
                            choices.forEach{(id,label)->
                                DropdownMenuItem(text={Text(label)},leadingIcon={if(folderFilter==id)GrapseePaperIcon("Check",null,tint=p.action)},modifier=Modifier.heightIn(min=48.dp).testTag("paper-archive-filter-"+when(id){null->"all";""->"unfiled";else->"folder-$id"}),onClick={folderFilter=id;filterMenu=false})
                            }
                        }
                    }
                }
                Spacer(Modifier.height(14.dp))
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.weight(1f)){
                        Row(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("paper-archive-sort").clickable{sortMenu=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                            GrapseePaperIcon("ArrowDownWideNarrow",null,Modifier.size(18.dp),tint=p.action);PaperText(sortLabels[sort],p,13f,color=p.secondary,maxLines=2);GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
                        }
                        PaperDropdownMenu(p,sortMenu,{sortMenu=false}){sortLabels.forEachIndexed{i,label->DropdownMenuItem(text={Text(label)},leadingIcon={if(sort==i)GrapseePaperIcon("Check",null,tint=p.action)},modifier=Modifier.heightIn(min=48.dp).testTag("paper-archive-sort-$i"),onClick={sort=i;sortMenu=false})}}
                    }
                    PaperIconButton("LayoutGrid","Grid",p,Modifier.testTag("paper-archive-grid").semantics{selected=grid},tint=if(grid)p.action else p.secondary){grid=true}
                    PaperIconButton("List","List",p,Modifier.testTag("paper-archive-list").semantics{selected=!grid},tint=if(!grid)p.action else p.secondary){grid=false}
                }
            }
            if(grid&&!selecting)items(filtered.chunked(2),key={it.first().id}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(12.dp)){
                row.forEach{n->PaperBookCard(m,n,p,p.dark,today,Modifier.weight(1f),{open(n)},{confirm=m.snapshot() to listOf(n)},tagPrefix="paper-archive-note-",menuOverride={options(n)},metadataOverride=n.archivedAt?.let{"Archived "+paperTimeLabel(it)}?:"Archive date unavailable")}
                repeat(2-row.size){Spacer(Modifier.weight(1f))}
            }}
            else items(filtered,key={it.id}){n->
                val picked=n.id in selectionSnapshots
                Row(Modifier.fillMaxWidth().heightIn(min=77.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    Row(Modifier.weight(1f).heightIn(min=77.dp).testTag("paper-archive-note-${n.id}").then(
                        if(selecting)Modifier.toggleable(picked,enabled=!m.busy,role=Role.Checkbox,onValueChange={toggle(n)}) else Modifier.clickable(role=Role.Button){open(n)}
                    ),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
                        PaperNoteArt(n,p.dark,p,Modifier.size(55.dp,44.dp),false)
                        Column(Modifier.weight(1f)){PaperText(n.displayTitle,p,14.8f,true,maxLines=3);PaperText(n.archivedAt?.let{"Archived "+paperTimeLabel(it)}?:"Archive date unavailable",p,12.3f,color=p.secondary,maxLines=2)}
                        if(selecting)Checkbox(picked,onCheckedChange=null,colors=CheckboxDefaults.colors(checkedColor=p.action,uncheckedColor=p.muted))
                    }
                    if(!selecting)options(n)
                };PaperRule(p,Modifier.padding(start=69.dp))
            }
            if(filtered.isEmpty())item("empty"){PaperText(if(archived.isEmpty())"No archived notes."else"No matching archived notes.",p,14f,color=p.secondary)}
            item("error"){failure?.let{PaperText(it,p,13f,color=p.destructive)};m.error?.let{PaperText(it,p,13f,color=p.destructive)}}
        }
        if(selecting)Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            val count=selectionSnapshots.size
            PaperPrimary(p,"Restore $count selected","paper-archive-restore-selected",count>0&&!m.busy,"RotateCcw"){selectedRows()?.let{(snap,rows)->if(m.restorePaperArchived(snap,rows)){pendingSelection=rows.map{it.id}.toSet() to false}else failure="Selection changed. Try again."}}
            PaperTextAction(p,"Move selected to recently deleted","paper-archive-trash-selected",count>0&&!m.busy){confirm=selectedRows()}
        }else PaperTabs(m,p,"more",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    confirm?.let{(s,rows)->PaperPopupTheme(p){AlertDialog(onDismissRequest={confirm=null},title={Text("Move ${rows.size} notes to recently deleted?")},text={Text("The originals and their attachments can be restored from Recently deleted.")},confirmButton={TextButton(onClick={if(m.trashPaperNotes(s,rows)){if(selecting)pendingSelection=rows.map{it.id}.toSet() to true;confirm=null}else{failure="Notebook changed; review again.";confirm=null}},enabled=!m.busy){Text("Move")}},dismissButton={TextButton(onClick={confirm=null}){Text("Cancel")}})}}
}
private fun missingTrashPlacement(s:NotebookSnapshot,row:DeletedNote)=row.note.folderId?.let{id->s.folders.none{it.id==id}}==true||row.note.tags.any{id->s.tags.none{it.id==id}}
/** Informational threshold only. No clock-driven deletion or scheduling. */
internal fun paperTrashEligibilityLabel(row:DeletedNote,now:Long=System.currentTimeMillis()):String{
    if(row.eligibleForPermanentDelete(now))return "Eligible for permanent deletion"
    val left=Duration.between(Instant.ofEpochMilli(now),Instant.ofEpochMilli(row.deletedAt).plus(Duration.ofDays(30)))
    val days=left.seconds/86_400L+if(left.seconds%86_400L!=0L||left.nano!=0)1L else 0L
    return "$days ${if(days==1L)"day"else"days"} until eligible"
}
@Composable private fun PaperBinRestoreAction(p:GrapseePaperPalette,label:String,tag:String,enabled:Boolean,action:()->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=49.dp).testTag(tag).clip(RoundedCornerShape(15.dp)).background(if(enabled)p.tint else p.fill)
        .clickable(enabled=enabled,role=Role.Button,onClick=action).padding(horizontal=12.dp,vertical=8.dp),contentAlignment=Alignment.Center){
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
            GrapseePaperIcon("RotateCcw",null,Modifier.size(20.dp),tint=if(enabled)p.action else p.muted);PaperText(label,p,15f,true,color=if(enabled)p.action else p.muted,maxLines=3)
        }
    }
}
@Composable internal fun PaperBinPage(m:NotesModel,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot()
    var selecting by rememberSaveable{mutableStateOf(false)};val selectionSnapshots=remember{mutableStateMapOf<String,DeletedNote>()}
    var sort by rememberSaveable{mutableIntStateOf(0)};var sortMenu by rememberSaveable{mutableStateOf(false)}
    val rows=when(sort){1->s.deletedNotes.sortedWith(compareBy<DeletedNote>{it.deletedAt}.thenBy{it.id});2->s.deletedNotes.sortedWith(compareBy<DeletedNote>{it.note.displayTitle.lowercase(Locale.ROOT)}.thenBy{it.id});else->s.deletedNotes.sortedWith(compareByDescending<DeletedNote>{it.deletedAt}.thenBy{it.id})}
    var restore by remember{mutableStateOf<Pair<NotebookSnapshot,DeletedNote>?>(null)}
    var delete by remember{mutableStateOf<Pair<NotebookSnapshot,List<DeletedNote>>?>(null)}
    var all by remember{mutableStateOf<Pair<NotebookSnapshot,List<DeletedNote>>?>(null)}
    var pendingSelection by remember{mutableStateOf<Set<String>?>(null)};var message by remember{mutableStateOf<String?>(null)}
    LaunchedEffect(m.busy,s.deletedNotes,pendingSelection){
        val pending=pendingSelection
        if(pending!=null&&!m.busy){
            if(s.deletedNotes.none{it.id in pending}){selectionSnapshots.clear();selecting=false}
            else message=m.error?:"The selected notes could not be changed. Review the selection."
            pendingSelection=null
        }
    }
    fun selectedRows():Pair<NotebookSnapshot,List<DeletedNote>>?{
        val snapshot=m.snapshot();val chosen=selectionSnapshots.values.toList()
        if(chosen.isEmpty()||chosen.any{row->snapshot.deletedNotes.firstOrNull{it.id==row.id}!=row}){message="Selected notes changed. Select again.";return null}
        return snapshot to chosen
    }
    fun prepareRestore(snapshot:NotebookSnapshot,selected:List<DeletedNote>){
        if(selected.any{missingTrashPlacement(snapshot,it)})message="Some original folders or tags are missing. Restore those notes individually and choose their new location."
        else all=snapshot to selected
    }
    PaperPortraitPage(p,"paper-bin"){
        PaperPageHeader(p,"Bin",onBack){PaperTextAction(p,if(selecting)"Done"else"Select","paper-bin-select",!m.busy){selecting=!selecting;selectionSnapshots.clear()}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            item("hero"){
                Spacer(Modifier.height(25.dp));if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k4),null,Modifier.size(126.dp,94.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
                Spacer(Modifier.height(24.dp));PaperText("Recently deleted",p,23f,true);Spacer(Modifier.height(12.dp))
                PaperText("After 30 days notes are marked eligible for permanent deletion. Nothing is deleted automatically. Restore or explicitly delete at any time.",p,13.5f,color=p.secondary,maxLines=6)
                Spacer(Modifier.height(24.dp));PaperRule(p)
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText("${rows.size} notes",p,18f,true,Modifier.weight(1f))
                    Box{
                        PaperIconButton("ArrowDownWideNarrow","Sort deleted notes",p,Modifier.testTag("paper-bin-sort"),tint=p.secondary){sortMenu=true}
                        PaperDropdownMenu(p,sortMenu,{sortMenu=false}){listOf("Recently deleted","Oldest first","Name").forEachIndexed{i,label->
                            DropdownMenuItem(text={Text(label)},leadingIcon={if(sort==i)GrapseePaperIcon("Check",null,tint=p.action)},modifier=Modifier.heightIn(min=48.dp).testTag("paper-bin-sort-$i"),onClick={sort=i;sortMenu=false})
                        }}
                    }
                }
            }
            items(rows,key={it.id}){row->
                val picked=row.id in selectionSnapshots
                Row(Modifier.fillMaxWidth().heightIn(min=80.dp).testTag("paper-bin-note-${row.id}").then(
                    if(selecting)Modifier.toggleable(picked,enabled=!m.busy,role=Role.Checkbox,onValueChange={if(picked)selectionSnapshots.remove(row.id)else selectionSnapshots[row.id]=row})else Modifier
                ),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(selecting)12.dp else 4.dp)){
                    PaperNoteArt(row.note,p.dark,p,Modifier.size(55.dp,44.dp),false)
                    Column(Modifier.weight(1f)){PaperText(row.note.displayTitle,p,14.8f,true,maxLines=3);PaperText(paperTrashEligibilityLabel(row),p,12f,color=p.secondary,maxLines=2)}
                    if(selecting)Checkbox(picked,onCheckedChange=null,colors=CheckboxDefaults.colors(checkedColor=p.action,uncheckedColor=p.muted))
                    else{
                        PaperIconButton("RotateCcw","Restore",p,Modifier.testTag("paper-bin-restore-${row.id}"),size=20.dp,tint=p.action,enabled=!m.busy){restore=s to row}
                        PaperIconButton("Trash2","Delete permanently",p,Modifier.testTag("paper-bin-delete-${row.id}"),size=20.dp,tint=p.destructive,enabled=!m.busy){delete=s to listOf(row)}
                    }
                };PaperRule(p,Modifier.padding(start=69.dp))
            }
            if(rows.isEmpty())item("empty"){PaperText("No deleted notes.",p,14f,color=p.secondary)}
            item("message"){message?.let{PaperText(it,p,13f,color=p.destructive)};m.error?.let{PaperText(it,p,13f,color=p.destructive)}}
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            if(selecting){
                val count=selectionSnapshots.size
                PaperBinRestoreAction(p,"Restore $count selected","paper-bin-restore-selected",count>0&&!m.busy){selectedRows()?.let{(snapshot,chosen)->prepareRestore(snapshot,chosen)}}
                Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-bin-delete-selected").clickable(enabled=count>0&&!m.busy,role=Role.Button){delete=selectedRows()},contentAlignment=Alignment.Center){PaperText("Delete $count selected permanently",p,14f,true,color=p.destructive,maxLines=3)}
            }else{
                PaperBinRestoreAction(p,"Restore all","paper-bin-restore-all",rows.isNotEmpty()&&!m.busy){prepareRestore(s,rows)}
                Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-bin-delete-all").clickable(enabled=rows.isNotEmpty()&&!m.busy,role=Role.Button){delete=s to rows},contentAlignment=Alignment.Center){PaperText("Delete all permanently",p,14f,true,color=p.destructive)}
            }
        }
    }
    restore?.let{(snapshot,row)->
        val missing=missingTrashPlacement(snapshot,row);var folder by remember(row.id){mutableStateOf(row.note.folderId?.takeIf{id->snapshot.folders.any{it.id==id}})};var tags by remember(row.id){mutableStateOf(row.note.tags.filter{id->snapshot.tags.any{it.id==id}}.toSet())}
        PaperPopupTheme(p){AlertDialog(onDismissRequest={restore=null},title={Text("Restore ${row.note.displayTitle}?")},text={Column(Modifier.verticalScroll(rememberScrollState())){
            if(missing){PaperText("The original folder or tags no longer exist. Choose the restored note's location and tags.",p,13f,color=p.secondary)
                (listOf(null to "All notes")+snapshot.folders.map{it.id to it.name}).forEach{(id,label)->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable{folder=id},verticalAlignment=Alignment.CenterVertically){RadioButton(folder==id,onClick=null);Text(label)}}
                snapshot.tags.forEach{t->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable{tags=if(t.id in tags)tags-t.id else tags+t.id},verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in tags,onCheckedChange=null);Text(t.name)}}
            }else Text("Restore the original note, folder, tags and attachments.")
        }},confirmButton={TextButton(onClick={if(m.restorePaperDeleted(snapshot,row,missing,if(missing)folder else null,if(missing)tags.toList()else null))restore=null else{message="Notebook changed. Review again.";restore=null}},enabled=!m.busy,modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("paper-bin-restore-confirm")){Text("Restore")}},dismissButton={TextButton(onClick={restore=null},modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("paper-bin-restore-cancel")){Text("Cancel")}})}
    }
    all?.let{(snapshot,chosen)->
        val subset=selecting
        PaperPopupTheme(p){AlertDialog(onDismissRequest={all=null},title={Text(if(subset)"Restore ${chosen.size} selected notes?"else"Restore all ${chosen.size} notes?")},text={Text("Original note locations, tags and attachments will be restored together.")},confirmButton={TextButton(onClick={if(m.restorePaperDeletedBatch(snapshot,chosen)){if(subset)pendingSelection=chosen.map{it.id}.toSet()}else message="Notebook changed. Review again.";all=null},enabled=!m.busy){Text(if(subset)"Restore selected"else"Restore all")}},dismissButton={TextButton(onClick={all=null}){Text("Cancel")}})}
    }
    delete?.let{(snapshot,chosen)->PaperPopupTheme(p){AlertDialog(onDismissRequest={delete=null},title={Text("Delete ${chosen.size} notes permanently?")},text={Text("This permanently removes the selected notes and their version history. It cannot be undone. External original files are not deleted.")},confirmButton={TextButton(onClick={if(m.deletePaperTrash(snapshot,chosen)){if(selecting)pendingSelection=chosen.map{it.id}.toSet()}else message="Notebook changed. Review again.";delete=null},enabled=!m.busy){Text("Delete permanently",color=p.destructive)}},dismissButton={TextButton(onClick={delete=null}){Text("Cancel")}})}}
}
@Composable internal fun PaperVersionHistory(m:NotesModel,noteId:String,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot();val note=s.notes.firstOrNull{it.id==noteId}
    if(note==null){PaperPortraitPage(p,"paper-version-history"){PaperPageHeader(p,"Version history",onBack);PaperText("Note unavailable.",p,14f)};return}
    val revisions=s.revisions.filter{it.noteId==note.id}.sortedByDescending{it.capturedAt}
    var selected by rememberSaveable(noteId){mutableStateOf<String?>(null)};var compare by rememberSaveable{mutableStateOf(false)};var confirm by remember{mutableStateOf<Triple<NotebookSnapshot,Note,NoteRevision>?>(null)};var remove by remember{mutableStateOf<Pair<NotebookSnapshot,NoteRevision>?>(null)}
    val revision=revisions.firstOrNull{it.id==selected};val showing=revision?.note?:note
    PaperPortraitPage(p,"paper-version-history"){
        PaperPageHeader(p,"Version history",onBack)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("summary"){Spacer(Modifier.height(24.dp));PaperText(note.displayTitle,p,23f,true,maxLines=3);PaperText("${revisions.size+1} saved versions including current",p,13f,color=p.secondary);Spacer(Modifier.height(24.dp))
                Column(Modifier.fillMaxWidth().heightIn(min=226.dp).clip(RoundedCornerShape(16.dp)).background(p.fill).padding(16.dp)){
                    PaperText(if(revision==null)"Current version"else paperTimeLabel(revision.capturedAt),p,12.5f,color=p.action);Spacer(Modifier.height(10.dp));PaperText(showing.displayTitle,p,19f,true,maxLines=3);Spacer(Modifier.height(8.dp));PaperText(visibleNoteBody(showing,true),p,14f,maxLines=8)
                    if(showing.stickers.isNotEmpty())PaperNoteStickerSpace(showing.stickers,p)
                    if(revision!=null)PaperTextAction(p,"Compare with current","paper-history-compare"){compare=true}
                };Spacer(Modifier.height(32.dp));PaperText("Timeline",p,18f,true);Spacer(Modifier.height(10.dp))
                Row(Modifier.fillMaxWidth().heightIn(min=55.dp).testTag("paper-history-current").clickable{selected=null},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(15.dp)){GrapseePaperIcon("Check",null,Modifier.size(21.dp),tint=p.action);Column(Modifier.weight(1f)){PaperText("Current",p,14.8f,true);PaperText(paperTimeLabel(note.updated),p,12f,color=p.secondary)};if(selected==null)PaperText("Selected",p,12f,color=p.action)}
            }
            items(revisions,key={it.id}){r->Row(Modifier.fillMaxWidth().heightIn(min=55.dp).testTag("paper-history-revision-${r.id}").clickable{selected=r.id},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(15.dp)){
                GrapseePaperIcon("History",null,Modifier.size(20.dp),tint=if(selected==r.id)p.action else p.muted);Column(Modifier.weight(1f)){PaperText(paperTimeLabel(r.capturedAt),p,14.8f,true);PaperText(r.note.displayTitle,p,12f,color=p.secondary,maxLines=1)};if(selected==r.id)PaperText("Selected",p,12f,color=p.action)
                PaperIconButton("Trash2","Delete revision",p,Modifier.testTag("paper-history-delete-${r.id}"),size=18.dp,tint=p.destructive,enabled=!m.busy){remove=s to r}
            };PaperRule(p)}
            if(revisions.isEmpty())item("empty"){PaperText("Previous versions appear when a note's saved content changes.",p,13f,color=p.secondary)}
            item("error"){m.error?.let{PaperText(it,p,13f,color=p.destructive)}}
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){PaperPrimary(p,"Restore this version","paper-history-restore",revision!=null&&!m.busy,"History"){if(revision!=null)confirm=Triple(s,note,revision)}}
    }
    if(compare&&revision!=null)PaperPopupTheme(p){AlertDialog(onDismissRequest={compare=false},title={Text("Compare versions")},text={Column(Modifier.verticalScroll(rememberScrollState())){
        PaperText("Current",p,15f,true,color=p.action);PaperText(note.displayTitle,p,15f,true);PaperText(visibleNoteBody(note,true),p,13f,maxLines=200);if(note.stickers.isNotEmpty())PaperNoteStickerSpace(note.stickers,p);PaperRule(p);PaperText("Selected version",p,15f,true,color=p.action);PaperText(showing.displayTitle,p,15f,true);PaperText(visibleNoteBody(showing,true),p,13f,maxLines=200);if(showing.stickers.isNotEmpty())PaperNoteStickerSpace(showing.stickers,p)
    }},confirmButton={TextButton(onClick={compare=false}){Text("Done")}})}
    confirm?.let{(snap,n,r)->PaperPopupTheme(p){AlertDialog(onDismissRequest={confirm=null},title={Text("Restore this version?")},text={Text("Your current version is retained in history. The selected version's content and attachments become current.")},confirmButton={TextButton(onClick={if(m.restorePaperRevision(snap,n,r)){selected=null;confirm=null}},enabled=!m.busy){Text("Restore")}},dismissButton={TextButton(onClick={confirm=null}){Text("Cancel")}})}}
    remove?.let{(snap,r)->PaperPopupTheme(p){AlertDialog(onDismissRequest={remove=null},title={Text("Delete saved version?")},text={Text("This permanently removes only the selected historical version. The current note is unchanged.")},confirmButton={TextButton(onClick={if(m.deletePaperRevision(snap,r)){remove=null;if(selected==r.id)selected=null}},enabled=!m.busy){Text("Delete",color=p.destructive)}},dismissButton={TextButton(onClick={remove=null}){Text("Cancel")}})}}
}
