package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.util.Locale

@Composable internal fun paperBatchBOptics():Boolean=LocalConfiguration.current.screenWidthDp>=380&&LocalDensity.current.fontScale<=1.2f

internal val paperTagColors=listOf(0xfffc8a98,0xffee9c60,0xffedbd39,0xff6bc49a,0xff4caabd,0xff6799e7,0xff9360ed,0xffce79c6).map{Color(it)}
private fun tagTint(t:NoteTag)=paperTagColors[t.color.coerceIn(paperTagColors.indices)]
private fun noteTagCount(s:NotebookSnapshot,id:String)=s.notes.count{!it.archived&&id in it.tags}
private fun collectionGlyph(c:NoteCollection)=when(c.rules?.firstOrNull()?.kind){
    PaperCollectionRuleKind.CHECKLIST->"ListChecks";PaperCollectionRuleKind.ATTACHMENT->"Paperclip";PaperCollectionRuleKind.EDITED_WITHIN_DAYS->"CalendarDays";PaperCollectionRuleKind.TAG->"Tag";PaperCollectionRuleKind.LOCATION->"Folder";else->when(c.id){"today"->"CalendarDays";"favorites"->"Star";"recent"->"History";"archived"->"Archive";else->if(c.hasAttachments)"Paperclip"else"Layers"}
}
internal fun paperCollectionRuleLabel(rule:PaperCollectionRule,s:NotebookSnapshot):String=when(rule.kind){
    PaperCollectionRuleKind.TAG->s.tags.firstOrNull{it.id==rule.value}?.let{"#${it.name}"}?:"Unavailable tag"
    PaperCollectionRuleKind.ATTACHMENT->if(rule.value=="has")"Has an attachment"else"No attachments"
    PaperCollectionRuleKind.CHECKLIST->when(rule.value){"open"->"Has open items";"complete"->"All items completed";else->"Has a checklist"}
    PaperCollectionRuleKind.LOCATION->when(rule.value){"active"->"All active notes";"all"->"All notes";"archived"->"Archived notes";"unfiled"->"Unfiled notes";else->s.folders.firstOrNull{"folder:${it.id}"==rule.value}?.name?:"Unavailable folder"}
    PaperCollectionRuleKind.EDITED_WITHIN_DAYS->"Edited in the last ${rule.value} days"
}
private fun collectionSubtitle(c:NoteCollection,s:NotebookSnapshot)=c.description.ifBlank{c.rules?.joinToString(if(c.requireAll)" · "else" or "){paperCollectionRuleLabel(it,s)}?:if(c.hasAttachments)"Has an attachment"else if(c.tagIds.isNotEmpty())c.tagIds.mapNotNull{id->s.tags.firstOrNull{it.id==id}?.name}.joinToString(", "){"#$it"}else"Matching notes"}
@Composable private fun PaperTagHero(p:GrapseePaperPalette,title:String,count:String){
    Row(Modifier.fillMaxWidth().heightIn(min=108.dp),verticalAlignment=Alignment.CenterVertically){
        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)){
            PaperText(count,p,13f,color=p.secondary,maxLines=3);PaperText(title,p,29f,true,maxLines=3);PaperHomeArt("greeting_stroke",p.dark,Modifier.align(Alignment.CenterHorizontally).size(55.dp,8.dp))
        };if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k2),null,Modifier.size(107.dp,88.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
    }
}
@Composable private fun PaperSection(p:GrapseePaperPalette,title:String,icon:String?,actionLabel:String?=null,tag:String="",onAction:(()->Unit)?=null){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
        icon?.let{GrapseePaperIcon(it,null,Modifier.size(21.dp),tint=p.action)};PaperText(title,p,18f,true,Modifier.weight(1f),maxLines=2)
        if(onAction!=null)PaperIconButton(actionLabel?:"Plus",if(tag.contains("tag"))"Create tag"else"Create collection",p,Modifier.testTag(tag),tint=p.action,action=onAction)
    }
}
@Composable private fun PaperTagCard(p:GrapseePaperPalette,t:NoteTag,count:Int,modifier:Modifier,onOpen:()->Unit){
    Box(modifier.heightIn(min=48.dp).testTag("tag-chip-${t.id}").clickable(role=Role.Button,onClick=onOpen),contentAlignment=Alignment.Center){
        Row(Modifier.fillMaxWidth().heightIn(min=40.dp).clip(RoundedCornerShape(12.dp)).background(p.fill).padding(horizontal=12.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            GrapseePaperIcon("Hash",null,Modifier.size(18.dp),tint=tagTint(t));PaperText(t.name,p,14.8f,true,Modifier.weight(1f),maxLines=2)
            if(t.pinned)GrapseePaperIcon("Pin",null,Modifier.size(12.dp),tint=p.action)
            PaperText(count.toString(),p,12.5f,color=p.secondary)
        }
    }
}
@Composable private fun PaperCollectionRow(p:GrapseePaperPalette,c:NoteCollection,s:NotebookSnapshot,preview:Boolean,onOpen:()->Unit){
    val matches by produceState<List<Note>?>(null,s.notes,s.tags,s.folders,s.collections,c.id){value=null;value=withContext(Dispatchers.Default){collectionNotes(s,c.id)}}
    Column(Modifier.fillMaxWidth().testTag("paper-collection-${c.id}").clickable(role=Role.Button,onClick=onOpen)){
        Row(Modifier.fillMaxWidth().heightIn(min=if(preview&&paperBatchBOptics())80.dp else 69.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
            Box(Modifier.size(43.dp).clip(RoundedCornerShape(13.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon(collectionGlyph(c),null,Modifier.size(22.dp),tint=p.action)}
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)){
                PaperText(c.name,p,15f,true,maxLines=2);PaperText(collectionSubtitle(c,s),p,12.3f,color=p.secondary,maxLines=3)
            };PaperText(matches?.let{"${it.size} notes"}?:"…",p,12.3f,color=p.secondary,maxLines=2);GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=p.secondary)
        }
        if(preview&&matches?.isNotEmpty()==true)Row(Modifier.fillMaxWidth().padding(start=57.dp,bottom=10.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
            matches.orEmpty().take(4).forEach{note->PaperNoteArt(note,p.dark,p,Modifier.weight(1f,fill=false).size(56.dp,46.dp),false)}
        }
        PaperRule(p,Modifier.padding(start=57.dp));Spacer(Modifier.height(5.dp))
    }
}
@Composable internal fun PaperTagsPage(m:NotesModel,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot()
    val tags=s.tags.sortedByDescending{it.pinned};val columns=if(LocalDensity.current.fontScale>1.4f)1 else 2
    val counts=remember(s.notes){s.notes.filterNot{it.archived}.flatMap{it.tags}.groupingBy{it}.eachCount()}
    PaperPortraitPage(p,"expanded-tags",receiptInTabs=true){
        PaperHomeHeader(p,p.dark,{onNavigate(ExpandedDestination.Search)},{onNavigate(ExpandedDestination.Notifications)},title="Grapsee Tags",unread=m.paperReminders.unreadCount)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("hero"){PaperTagHero(p,"My tags","${tags.size} tags · ${s.collections.size} collections");Spacer(Modifier.height(10.dp));PaperSection(p,"Tags","Tag","Plus","add-tag"){onNavigate(ExpandedDestination.CreateTag())}}
            items(tags.chunked(columns),key={"tag-row-${it.first().id}"}){row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
                row.forEach{t->PaperTagCard(p,t,counts[t.id]?:0,Modifier.weight(1f)){onNavigate(ExpandedDestination.Collection("tag:${t.id}"))}};repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            };Spacer(Modifier.height(4.dp))}
            if(tags.isEmpty())item("empty-tags"){PaperText("Create your first tag.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))}
            item("collections-heading"){Spacer(Modifier.height(20.dp));PaperRule(p);Spacer(Modifier.height(14.dp));PaperSection(p,"Smart collections","Layers","Plus","add-collection"){onNavigate(ExpandedDestination.CreateCollection())}}
            items(s.collections,key={it.id}){c->PaperCollectionRow(p,c,s,false){onNavigate(ExpandedDestination.Collection(c.id))}}
            if(s.collections.isEmpty())item("empty-collections"){PaperText("Create a collection using your own rules.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=10.dp))}
            item("library"){PaperTextAction(p,"All collections","paper-collections-library"){onNavigate(ExpandedDestination.CollectionsLibrary)};Spacer(Modifier.height(12.dp))}
        }
        PaperTabs(m,p,"tags",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
}
@Composable internal fun PaperCollectionsLibrary(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot();var query by rememberSaveable{mutableStateOf("")};var sorted by rememberSaveable{mutableStateOf(false)};var options by rememberSaveable{mutableStateOf(false)}
    val actual=s.collections.filter{it.name.contains(query,true)||collectionSubtitle(it,s).contains(query,true)}.let{if(sorted)it.sortedBy{c->c.name.lowercase(Locale.ROOT)}else it}
    val builtIn=smartCollections.filter{it.name.contains(query,true)||it.description.contains(query,true)}
    PaperPortraitPage(p,"paper-collections-library",receiptInTabs=true){
        PaperPageHeader(p,"Library",onBack){PaperIconButton("Plus","New collection",p,Modifier.testTag("add-collection"),tint=p.action){onNavigate(ExpandedDestination.CreateCollection())}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("header"){if(paperBatchBOptics())Spacer(Modifier.height(10.dp));PaperTagHero(p,"Collections","${s.collections.size} smart collections");Spacer(Modifier.height(12.dp));PaperInputField(p,query,{query=it},"Search collections","paper-collections-query","Search"){
                PaperIconButton("SlidersHorizontal","Collection filters",p,tint=p.secondary){options=true}
            };Spacer(Modifier.height(if(paperBatchBOptics())26.dp else 12.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Smart collections",p,18f,true,Modifier.weight(1f));PaperIconButton("ArrowDownWideNarrow","Sort collections",p){options=true}}}
            items(actual,key={it.id}){c->PaperCollectionRow(p,c,s,true){onNavigate(ExpandedDestination.Collection(c.id))}}
            if(actual.isEmpty())item("empty"){PaperText("No matching smart collections.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=10.dp))}
            item("built-in"){PaperSection(p,"Built-in collections",null)}
            items(builtIn,key={"builtin-${it.id}"}){c->PaperCollectionRow(p,c,s,false){onNavigate(if(c.id=="favorites")ExpandedDestination.Favorites else ExpandedDestination.Collection(c.id))}}
            item("tail"){Spacer(Modifier.height(12.dp))}
        };PaperTabs(m,p,"tags",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(options)PaperPopupTheme(p){AlertDialog(onDismissRequest={options=false},containerColor=p.surface,title={PaperText("Sort collections",p,18f,true)},text={Column{listOf(false to "Original order",true to "Name").forEach{(value,label)->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable{sorted=value;options=false},verticalAlignment=Alignment.CenterVertically){RadioButton(sorted==value,onClick=null);Text(label)}}}},confirmButton={TextButton(onClick={options=false}){Text("Done")}})}
}
@Composable internal fun PaperEditTag(m:NotesModel,editId:String?,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val original=m.tags.firstOrNull{it.id==editId};val s=m.snapshot()
    var name by rememberSaveable(editId){mutableStateOf(original?.name.orEmpty())};var color by rememberSaveable(editId){mutableIntStateOf(original?.color?:6)};var pinned by rememberSaveable(editId){mutableStateOf(original?.pinned?:false)}
    var chosen by rememberSaveable(editId){mutableStateOf(ArrayList(s.notes.filter{editId!=null&&editId in it.tags}.map{it.id}))}
    var assign by rememberSaveable{mutableStateOf(false)};var seq by rememberSaveable{mutableStateOf<Long?>(null)};var error by rememberSaveable{mutableStateOf<String?>(null)}
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    LaunchedEffect(seq,m.lastMutation,m.busy,m.readable,m.tags,m.notes,m.lastCreatedPaperCatalog){val expected=seq?:return@LaunchedEffect;val receipt=m.lastMutation;if(!m.busy&&(m.readable||receipt?.state==NotesMutationState.FAILED)){
        val target=editId?:m.lastCreatedPaperCatalog?.takeIf{it.kind=="tag"&&it.sequence==expected}?.id
        val actual=m.tags.firstOrNull{target!=null&&it.id==target&&it.name==name.trim()&&it.color==color&&it.pinned==pinned}
        val saved=actual!=null&&m.notes.filter{actual.id in it.tags}.map{it.id}.toSet()==chosen.toSet()
        if(saved){seq=null;onBack()}else if(receipt==null||receipt.sequence>=expected){seq=null;error=m.error?:"Tag save could not be confirmed. Your choices are kept."}
    }}
    BackHandler{if(seq==null&&!m.busy)onBack()}
    PaperPortraitPage(p,"paper-create-tag"){
        PaperPageHeader(p,if(editId==null)"Create tag"else"Edit tag",onBack,backEnabled=seq==null&&!m.busy)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(25.dp));if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k2),null,Modifier.size(126.dp,98.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
            Spacer(Modifier.height(17.dp));val chipColor=if(color==6)p.tint else paperTagColors[color.coerceIn(paperTagColors.indices)].copy(alpha=if(p.dark).24f else .20f)
            Box(Modifier.heightIn(min=37.dp).clip(RoundedCornerShape(12.dp)).background(chipColor).padding(horizontal=17.dp,vertical=8.dp)){PaperText("#${name.ifBlank{"tag"}}",p,18f,true,color=if(color==6)p.action else p.text,maxLines=2)}
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            Spacer(Modifier.height(42.dp));PaperText("Tag name",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(12.dp));PaperInputField(p,name,{name=it.takeCompleteGraphemes(120);error=null},"Tag name","paper-tag-name","Hash",enabled=seq==null&&!m.busy){
                if(name.isNotEmpty())PaperIconButton("CircleX","Clear tag name",p,size=18.dp,tint=p.secondary,enabled=seq==null&&!m.busy){name=""}
            }
            Spacer(Modifier.height(43.dp));PaperText("Colour",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(18.dp))
            }
            BoxWithConstraints(Modifier.fillMaxWidth(),contentAlignment=Alignment.Center){val cols=if(maxWidth<384.dp||LocalDensity.current.fontScale>1.4f)4 else 8
                Column{paperTagColors.indices.chunked(cols).forEach{row->Row(Modifier.width((cols*48).dp),horizontalArrangement=Arrangement.Center){row.forEach{i->Box(Modifier.size(48.dp).testTag("paper-tag-colour-$i").semantics{selected=color==i}.clickable(enabled=seq==null&&!m.busy){color=i},contentAlignment=Alignment.Center){
                    if(color==i)Box(Modifier.size(38.dp).border(1.8.dp,p.action,CircleShape));Box(Modifier.size(30.dp).clip(CircleShape).background(paperTagColors[i]),contentAlignment=Alignment.Center){if(color==i)GrapseePaperIcon("Check",null,Modifier.size(18.dp),tint=Color.White)}
                }}}}}
            }
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            Spacer(Modifier.height(23.dp));PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=70.dp).testTag("paper-tag-assign").clickable(enabled=seq==null&&!m.busy){focus.clearFocus();keyboard?.hide();assign=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                GrapseePaperIcon("FilePlus",null,Modifier.size(20.dp),tint=p.text);PaperText("Add to notes",p,14.8f,modifier=Modifier.weight(1f));PaperText(if(chosen.isEmpty())"Choose notes"else"${chosen.size} selected",p,13f,color=p.secondary);GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.muted)
            };PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=70.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                GrapseePaperIcon("Pin",null,Modifier.size(20.dp),tint=p.text);PaperText("Pin tag",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,pinned,seq==null&&!m.busy){pinned=it}
            }
            error?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)}
            }
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){PaperPrimary(p,if(seq!=null)"Saving…"else if(editId==null)"Create tag"else"Save tag","paper-tag-save",enabled=seq==null&&!m.busy,icon=if(editId==null)"Plus"else"Check"){
            val clean=name.trim();if(clean.isEmpty())error="Enter a tag name."else if(m.tags.any{it.id!=editId&&it.name.equals(clean,true)})error="A tag with this name already exists."else{
                focus.clearFocus();keyboard?.hide();val before=m.lastMutation?.sequence
                if(editId==null)m.createTag(clean,color,pinned,chosen)else m.updateTag(editId,clean,color,pinned,chosen)
                val receipt=m.lastMutation;if(receipt!=null&&receipt.sequence!=before)seq=receipt.sequence else error=m.error?:"Could not save tag."
            }
        }}
    }
    if(assign)PaperPopupTheme(p){AlertDialog(onDismissRequest={assign=false},containerColor=p.surface,title={PaperText("Choose notes",p,18f,true)},text={LazyColumn(Modifier.heightIn(max=420.dp)){
        items(s.notes,key={it.id}){n->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-tag-assign-${n.id}").toggleable(n.id in chosen,role=Role.Checkbox,onValueChange={checked->chosen=ArrayList(if(checked)chosen+n.id else chosen-n.id)}),verticalAlignment=Alignment.CenterVertically){Checkbox(n.id in chosen,onCheckedChange=null);PaperText(n.displayTitle,p,14f,modifier=Modifier.weight(1f),maxLines=2)}}
    }},confirmButton={TextButton(onClick={assign=false}){Text("Done")}})}
}

private fun initialPaperRules(c:NoteCollection?):List<PaperCollectionRule>{
    if(c?.rules!=null)return c.rules
    val before=c?:return listOf(PaperCollectionRule(PaperCollectionRuleKind.LOCATION,"active"))
    return before.tagIds.map{PaperCollectionRule(PaperCollectionRuleKind.TAG,it)}+
        (if(before.hasAttachments)listOf(PaperCollectionRule(PaperCollectionRuleKind.ATTACHMENT,"has"))else emptyList())
}
private fun ruleEncode(rule:PaperCollectionRule)="${rule.kind.name}|${rule.value}"
private fun ruleDecode(s:String):PaperCollectionRule?=runCatching{PaperCollectionRule(PaperCollectionRuleKind.valueOf(s.substringBefore('|')),s.substringAfter('|'))}.getOrNull()
private fun ruleTitle(k:PaperCollectionRuleKind)=when(k){PaperCollectionRuleKind.TAG->"Tag";PaperCollectionRuleKind.ATTACHMENT->"Attachment";PaperCollectionRuleKind.CHECKLIST->"Checklist";PaperCollectionRuleKind.LOCATION->"Location";PaperCollectionRuleKind.EDITED_WITHIN_DAYS->"Edited"}
private fun ruleIcon(k:PaperCollectionRuleKind)=when(k){PaperCollectionRuleKind.TAG->"Tag";PaperCollectionRuleKind.ATTACHMENT->"Paperclip";PaperCollectionRuleKind.CHECKLIST->"ListChecks";PaperCollectionRuleKind.LOCATION->"Folder";PaperCollectionRuleKind.EDITED_WITHIN_DAYS->"CalendarDays"}
private fun ruleOptions(k:PaperCollectionRuleKind,s:NotebookSnapshot):List<PaperCollectionRule> =(when(k){
    PaperCollectionRuleKind.TAG->s.tags.map{it.id}
    PaperCollectionRuleKind.ATTACHMENT->listOf("has","none")
    PaperCollectionRuleKind.CHECKLIST->listOf("open","complete","any")
    PaperCollectionRuleKind.LOCATION->listOf("active","all","archived","unfiled")+s.folders.map{"folder:${it.id}"}
    PaperCollectionRuleKind.EDITED_WITHIN_DAYS->listOf("1","7","14","30","90","365")
}).map{PaperCollectionRule(k,it)}
@Composable private fun PaperCollectionRuleCard(p:GrapseePaperPalette,rule:PaperCollectionRule,s:NotebookSnapshot,index:Int,enabled:Boolean,onEdit:()->Unit,onRemove:()->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=54.dp).clip(RoundedCornerShape(14.dp)).background(p.surface).border(.8.dp,p.divider,RoundedCornerShape(14.dp)).padding(start=12.dp),verticalAlignment=Alignment.CenterVertically){
        GrapseePaperIcon(ruleIcon(rule.kind),null,Modifier.size(18.dp),tint=p.action);Spacer(Modifier.width(10.dp));PaperText(ruleTitle(rule.kind),p,14f,true,Modifier.weight(1f),maxLines=2)
        Row(Modifier.weight(1.45f).heightIn(min=48.dp).testTag("paper-rule-value-$index").clickable(enabled=enabled,onClick=onEdit),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp,Alignment.End)){
            PaperText(paperCollectionRuleLabel(rule,s),p,12.8f,color=p.secondary,modifier=Modifier.weight(1f,fill=false),maxLines=3);GrapseePaperIcon("ChevronDown",null,Modifier.size(14.dp),tint=p.secondary)
        }
        PaperIconButton("CircleMinus","Remove rule",p,Modifier.testTag("paper-rule-remove-$index"),size=17.dp,tint=p.muted,enabled=enabled,action=onRemove)
    }
}
@Composable internal fun PaperEditCollection(m:NotesModel,editId:String?,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot();val original=s.collections.firstOrNull{it.id==editId}
    var name by rememberSaveable(editId){mutableStateOf(original?.name.orEmpty())};var all by rememberSaveable(editId){mutableStateOf(original?.requireAll?:true)}
    var encoded by rememberSaveable(editId){mutableStateOf(ArrayList(initialPaperRules(original).map(::ruleEncode)))}
    val rules=encoded.mapNotNull(::ruleDecode)
    val legacyUntouched=original!=null&&original.rules==null&&rules==initialPaperRules(original)&&all==original.requireAll
    val expectedRules=if(legacyUntouched)null else rules
    var adding by rememberSaveable{mutableStateOf(false)};var editingRule by rememberSaveable{mutableStateOf<Int?>(null)};var preview by rememberSaveable{mutableStateOf(false)}
    var seq by rememberSaveable{mutableStateOf<Long?>(null)};var error by rememberSaveable{mutableStateOf<String?>(null)}
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current;val nameFocus=remember{FocusRequester()}
    val matches by produceState<List<Note>?>(null,s.notes,s.folders,s.tags,encoded,all,legacyUntouched){value=null;value=withContext(Dispatchers.Default){if(legacyUntouched&&original!=null)collectionNotes(s,original.id)else paperCollectionPreview(s,rules,all,System.currentTimeMillis())}}
    LaunchedEffect(seq,m.lastMutation,m.busy,m.readable,m.collections,m.lastCreatedPaperCatalog){val expected=seq?:return@LaunchedEffect;val receipt=m.lastMutation;if(!m.busy&&(m.readable||receipt?.state==NotesMutationState.FAILED)){
        val target=editId?:m.lastCreatedPaperCatalog?.takeIf{it.kind=="collection"&&it.sequence==expected}?.id
        val saved=target!=null&&m.collections.any{it.id==target&&it.name==name.trim()&&it.requireAll==all&&it.rules==expectedRules}
        if(saved){seq=null;onBack()}else if(receipt==null||receipt.sequence>=expected){seq=null;error=m.error?:"Collection save could not be confirmed. Your rules are kept."}
    }}
    BackHandler{if(seq==null&&!m.busy)onBack()}
    PaperPortraitPage(p,"paper-create-collection"){
        PaperPageHeader(p,"Smart collection",onBack,backEnabled=seq==null&&!m.busy)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(25.dp));Box(Modifier.size(66.dp).clip(RoundedCornerShape(20.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon(rules.firstOrNull()?.let{ruleIcon(it.kind)}?:"Layers",null,Modifier.size(32.dp),tint=p.action)}
            Spacer(Modifier.height(10.dp));PaperText(name.ifBlank{"New collection"},p,23f,true,maxLines=3)
            Spacer(Modifier.height(35.dp));PaperText("Collection name",p,14.5f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(10.dp));PaperInputField(p,name,{name=it.takeCompleteGraphemes(120);error=null},"Collection name","paper-collection-name","Layers",enabled=seq==null&&!m.busy,focusRequester=nameFocus){PaperIconButton("Pencil","Edit collection name",p,Modifier.testTag("paper-collection-name-edit"),size=18.dp,tint=p.secondary,enabled=seq==null&&!m.busy){nameFocus.requestFocus();keyboard?.show()}}
            Spacer(Modifier.height(32.dp));PaperText("Match notes",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(11.dp));PaperSegment(p,listOf("All rules","Any rule"),if(all)0 else 1,"paper-collection-match",enabled=seq==null&&!m.busy){all=it==0}
            Spacer(Modifier.height(12.dp));rules.forEachIndexed{i,r->PaperCollectionRuleCard(p,r,s,i,seq==null&&!m.busy,{editingRule=i},{encoded=ArrayList(encoded.filterIndexed{index,_->index!=i})});Spacer(Modifier.height(12.dp))}
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-collection-add-rule").clickable(enabled=seq==null&&!m.busy&&rules.size<20){focus.clearFocus();keyboard?.hide();adding=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                GrapseePaperIcon("Plus",null,Modifier.size(20.dp),tint=p.action);PaperText("Add rule",p,15f,true,color=p.action)
            }
            Spacer(Modifier.height(15.dp));PaperRule(p);Row(Modifier.fillMaxWidth().heightIn(min=69.dp).testTag("paper-collection-preview").clickable(enabled=matches!=null){preview=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){
                matches?.take(2)?.forEach{n->PaperNoteArt(n,p.dark,p,Modifier.size(37.dp,34.dp),false)}
                PaperText(matches?.let{"${it.size} matching notes"}?:"Checking matches…",p,14f,true,Modifier.weight(1f),maxLines=3);GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=p.secondary)
            }
            if(original!=null&&original.rules==null&&original.hasAttachments&&!original.requireAll&&original.tagIds.size>1)PaperText("These legacy rules used an attachment requirement plus any tag. Review the new All/Any selection before saving.",p,12.5f,color=p.secondary,maxLines=6)
            error?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)};Spacer(Modifier.height(10.dp))
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){PaperPrimary(p,if(seq!=null)"Saving…"else if(editId==null)"Create collection"else"Save collection","paper-collection-save",enabled=seq==null&&!m.busy&&matches!=null){
            val clean=name.trim();when{clean.isEmpty()->error="Enter a collection name.";s.collections.any{it.id!=editId&&it.name.equals(clean,true)}||smartCollections.any{it.name.equals(clean,true)}->error="Choose a unique collection name.";rules.isEmpty()&&!legacyUntouched->error="Add at least one rule.";else->{focus.clearFocus();keyboard?.hide();val before=m.lastMutation?.sequence
                m.saveCollection(editId,clean,original?.description.orEmpty(),if(legacyUntouched)original?.tagIds.orEmpty()else rules.filter{it.kind==PaperCollectionRuleKind.TAG}.map{it.value},all,
                    if(legacyUntouched)original?.hasAttachments==true else rules.any{it.kind==PaperCollectionRuleKind.ATTACHMENT&&it.value=="has"},expectedRules)
                val receipt=m.lastMutation;if(receipt!=null&&receipt.sequence!=before)seq=receipt.sequence else error=m.error?:"Could not save collection."
            }}
        }}
    }
    if(adding)PaperPopupTheme(p){AlertDialog(onDismissRequest={adding=false},containerColor=p.surface,title={PaperText("Add rule",p,18f,true)},text={Column{PaperCollectionRuleKind.entries.forEach{k->val available=ruleOptions(k,s).filterNot{it in rules};Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-rule-kind-${k.name.lowercase()}").clickable(enabled=available.isNotEmpty()){encoded=ArrayList(encoded+ruleEncode(available.first()));adding=false;editingRule=encoded.lastIndex},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){GrapseePaperIcon(ruleIcon(k),null,Modifier.size(20.dp),tint=p.action);Text(ruleTitle(k))}}}},confirmButton={TextButton(onClick={adding=false}){Text("Cancel")}})}
    editingRule?.let{i->rules.getOrNull(i)?.let{rule->PaperPopupTheme(p){AlertDialog(onDismissRequest={editingRule=null},containerColor=p.surface,title={PaperText(ruleTitle(rule.kind),p,18f,true)},text={LazyColumn(Modifier.heightIn(max=420.dp)){
        items(ruleOptions(rule.kind,s).filter{option->option==rule||option !in rules},key={it.value}){option->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-rule-option-${option.value}").clickable{encoded=ArrayList(encoded.mapIndexed{index,v->if(index==i)ruleEncode(option)else v});editingRule=null},verticalAlignment=Alignment.CenterVertically){RadioButton(option==rule,onClick=null);PaperText(paperCollectionRuleLabel(option,s),p,14f,maxLines=3)}}
    }},confirmButton={TextButton(onClick={editingRule=null}){Text("Cancel")}})}}}
    if(preview)PaperPopupTheme(p){AlertDialog(onDismissRequest={preview=false},containerColor=p.surface,title={PaperText("Matching notes",p,18f,true)},text={LazyColumn(Modifier.heightIn(max=420.dp)){
        items(matches.orEmpty(),key={it.id}){n->Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){PaperNoteArt(n,p.dark,p,Modifier.size(42.dp,36.dp),false);PaperText(n.displayTitle,p,14f,true,maxLines=3)}}
    }},confirmButton={TextButton(onClick={preview=false}){Text("Done")}})}
}

/** Real note list/grid state shared by tag and collection routes. */
@Composable private fun PaperCollectionSort(p:GrapseePaperPalette,grid:Boolean,alphabetical:Boolean,onGrid:(Boolean)->Unit,onSort:(Boolean)->Unit){
    var menu by remember{mutableStateOf(false)}
    Row(Modifier.fillMaxWidth().heightIn(min=51.dp),verticalAlignment=Alignment.CenterVertically){
        Box(Modifier.weight(1f)){Row(Modifier.heightIn(min=48.dp).testTag("paper-collection-sort").clickable{menu=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
            GrapseePaperIcon("ArrowDownWideNarrow",null,Modifier.size(18.dp),tint=p.secondary);PaperText(if(alphabetical)"Name"else"Last edited",p,13f,true,color=p.secondary);GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
        };PaperDropdownMenu(p,menu,{menu=false}){DropdownMenuItem(text={Text("Last edited")},onClick={onSort(false);menu=false});DropdownMenuItem(text={Text("Name")},onClick={onSort(true);menu=false})}}
        PaperIconButton("LayoutGrid","Grid view",p,Modifier.testTag("paper-collection-grid").semantics{selected=grid},size=18.dp,tint=if(grid)p.action else p.muted){onGrid(true)}
        PaperIconButton("List","List view",p,Modifier.testTag("paper-collection-list").semantics{selected=!grid},size=21.dp,tint=if(!grid)p.action else p.muted){onGrid(false)}
    }
}
@Composable internal fun PaperTagDetail(m:NotesModel,id:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());var deletePending by rememberSaveable(id){mutableStateOf(false)}
    LaunchedEffect(deletePending,m.busy,m.tags){if(deletePending&&!m.busy){if(m.tags.none{it.id==id})onBack();deletePending=false}}
    val tag=m.tags.firstOrNull{it.id==id}?:run{PaperPortraitPage(p,"paper-tag-missing"){PaperPageHeader(p,"Tag",onBack);PaperText("This tag is unavailable.",p,14f,modifier=Modifier.padding(22.dp))};return}
    var grid by rememberSaveable(id){mutableStateOf(m.paperDefaultGrid)};var alphabetical by rememberSaveable(id){mutableStateOf(false)};var menu by rememberSaveable{mutableStateOf(false)};var deleteTag by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val notes=m.notes.filter{!it.archived&&id in it.tags}.let{if(alphabetical)it.sortedBy{n->n.displayTitle.lowercase(Locale.ROOT)}else it.sortedByDescending{n->n.updated}}
    val today=LocalDate.now()
    PaperPortraitPage(p,"paper-tag-detail",receiptInTabs=true){
        PaperPageHeader(p,"Tag",onBack){Box{PaperIconButton("Ellipsis","Tag options",p,Modifier.testTag("paper-tag-options")){menu=true};PaperDropdownMenu(p,menu,{menu=false}){
            DropdownMenuItem(text={Text("Edit tag")},onClick={menu=false;onNavigate(ExpandedDestination.CreateTag(id))});DropdownMenuItem(text={Text(if(tag.pinned)"Unpin tag"else"Pin tag")},onClick={menu=false;m.updateTag(id,tag.name,tag.color,!tag.pinned,null)});DropdownMenuItem(text={Text("Delete tag",color=p.destructive)},onClick={menu=false;deleteTag=true})}}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp),state=rememberLazyListState()){
            item("hero"){if(paperBatchBOptics())Spacer(Modifier.height(12.dp));Row(Modifier.fillMaxWidth().heightIn(min=108.dp),verticalAlignment=Alignment.CenterVertically){
                Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(8.dp)){PaperText("#${tag.name}",p,29f,true,color=p.action,maxLines=3);PaperText("${notes.size} notes",p,13f,color=p.secondary)}
                if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k2),null,Modifier.size(100.dp,84.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
            };Spacer(Modifier.height(if(paperBatchBOptics())11.dp else 15.dp));PaperRule(p);PaperCollectionSort(p,grid,alphabetical,{grid=it},{alphabetical=it})}
            if(notes.isEmpty())item("empty"){PaperText("No notes with this tag.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))}
            if(grid)items(notes.chunked(2),key={"grid-${it.first().id}"}){row->Row(Modifier.fillMaxWidth().padding(bottom=20.dp),horizontalArrangement=Arrangement.spacedBy(5.dp)){row.forEach{n->PaperBookCard(m,n,p,p.dark,today,Modifier.weight(1f),{it?.let{note->onNavigate(ExpandedDestination.Detail(note.id))}},{m.requestPageNoteDelete(it,destructiveOwner)},artInset=12.dp,tagPrefix="paper-tag-note-")};if(row.size==1)Spacer(Modifier.weight(1f))}}
            else items(notes,key={it.id}){n->PaperFolderNoteRow(p,m,n,today,{onNavigate(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)},rowHeight=75.dp)}
        };PaperTabs(m,p,"tags",{m.openInCollection("tag:$id")},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(deleteTag)PaperPopupTheme(p){AlertDialog(onDismissRequest={if(!deletePending)deleteTag=false},containerColor=p.surface,title={PaperText("Delete tag?",p,18f,true)},text={PaperText("Remove this tag from your notes and collection rules. The notes themselves are kept.",p,14f)},confirmButton={TextButton(onClick={deletePending=true;m.deleteTag(id)},enabled=!m.busy&&!deletePending){Text("Delete")}},dismissButton={TextButton(onClick={deleteTag=false},enabled=!deletePending){Text("Cancel")}})}
    m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
}
@Composable private fun PaperTaskProgressRow(p:GrapseePaperPalette,m:NotesModel,n:Note,onOpen:()->Unit,onDelete:()->Unit){
    val tasks=remember(n.body,n.richVersion,n.checklist){if(!n.rich||n.checklist)draftChecklistLines(n.body).filter{it.second.text.isNotBlank()}else emptyList()}
    val done=tasks.count{it.second.checked};val first=tasks.firstOrNull{!it.second.checked}
    val optics=paperBatchBOptics();var menu by remember(n.id){mutableStateOf(false)}
    Box(Modifier.fillMaxWidth().heightIn(min=121.dp).testTag("paper-collection-note-${n.id}").clickable(role=Role.Button,onClick=onOpen).padding(top=if(optics)12.dp else 8.dp,bottom=6.dp)){
        PaperNoteArt(n,p.dark,p,Modifier.align(Alignment.TopStart).size(53.dp,50.dp),false)
        Column(Modifier.fillMaxWidth()){
            Box(Modifier.fillMaxWidth().padding(start=68.dp,end=48.dp).heightIn(min=27.dp),contentAlignment=Alignment.CenterStart){
                PaperText(n.displayTitle,p,15f,true,Modifier.offset(y=if(optics)(-2).dp else 0.dp),maxLines=2)
            }
            if(first!=null)Row(Modifier.fillMaxWidth().padding(start=53.dp,end=4.dp).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                Box(Modifier.size(48.dp).testTag("paper-collection-task-${n.id}-${first.first}").toggleable(false,enabled=m.readable&&!m.busy,role=Role.Checkbox,onValueChange={m.toggleChecklist(n.id,first.first,n)}),contentAlignment=Alignment.Center){
                    Box(Modifier.offset(y=if(optics)(-9).dp else 0.dp).size(18.dp).border(1.5.dp,p.muted,RoundedCornerShape(5.dp)))
                }
                PaperText(first.second.text,p,13.5f,modifier=Modifier.weight(1f).offset(y=if(optics)(-8).dp else 0.dp),color=p.secondary,maxLines=2)
            }
            if(tasks.isNotEmpty())Row(Modifier.fillMaxWidth().heightIn(min=18.dp).padding(start=68.dp).offset(y=if(optics)(-7).dp else 0.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                Box(Modifier.weight(1f).height(5.dp).clip(RoundedCornerShape(3.dp)).background(p.fill)){Box(Modifier.fillMaxHeight().fillMaxWidth(done.toFloat()/tasks.size).background(p.primaryFill))}
                PaperText("$done of ${tasks.size}",p,11.6f,color=p.secondary)
            }
        }
        Box(Modifier.align(Alignment.TopEnd)){
            PaperIconButton("Ellipsis","Note options",p,Modifier.testTag("paper-collection-note-options-${n.id}"),size=19.dp,glyphOffsetY=if(optics)(-12).dp else 0.dp,enabled=m.readable&&!m.busy){menu=true}
            PaperDropdownMenu(p,menu,{menu=false}){
                DropdownMenuItem(text={Text("Open note")},onClick={menu=false;onOpen()})
                DropdownMenuItem(text={Text(if(n.pinned)"Unpin"else"Pin")},onClick={menu=false;m.setNoteMetadata(n.id,pinned=!n.pinned)})
                DropdownMenuItem(text={Text(if(n.favorite)"Remove favourite"else"Favourite")},onClick={menu=false;m.setNoteMetadata(n.id,favorite=!n.favorite)})
                DropdownMenuItem(text={Text(if(n.archived)"Restore"else"Archive")},onClick={menu=false;m.setNoteMetadata(n.id,archived=!n.archived)})
                DropdownMenuItem(text={Text("Delete",color=p.destructive)},onClick={menu=false;onDelete()})
            }
        }
        PaperRule(p,Modifier.align(Alignment.BottomCenter).padding(start=68.dp))
    }
}
@Composable internal fun PaperCollectionDetail(m:NotesModel,id:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val s=m.snapshot();var deletePending by rememberSaveable(id){mutableStateOf(false)}
    LaunchedEffect(deletePending,m.busy,m.collections){if(deletePending&&!m.busy){if(m.collections.none{it.id==id})onBack();deletePending=false}}
    val collection=(smartCollections+s.collections).firstOrNull{it.id==id}?:run{PaperPortraitPage(p,"paper-collection-missing"){PaperPageHeader(p,"Smart collection",onBack);PaperText("This collection is unavailable.",p,14f,modifier=Modifier.padding(22.dp))};return}
    var grid by rememberSaveable(id){mutableStateOf(m.paperDefaultGrid)};var alphabetical by rememberSaveable(id){mutableStateOf(false)};var find by rememberSaveable{mutableStateOf(false)};var query by rememberSaveable{mutableStateOf("")};var menu by rememberSaveable{mutableStateOf(false)};var delete by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val all=remember(s,id){collectionNotes(s,id)};val notes=remember(all,query,alphabetical){searchNotes(all,query).let{if(alphabetical)it.sortedBy{n->n.displayTitle.lowercase(Locale.ROOT)}else it}}
    val tasksLeft=all.sumOf{n->if(!n.rich||n.checklist)draftChecklistLines(n.body).count{!it.second.checked&&it.second.text.isNotBlank()}else 0}
    val isTask=collection.rules?.any{it.kind==PaperCollectionRuleKind.CHECKLIST}==true;val custom=s.collections.any{it.id==id};val today=LocalDate.now()
    PaperPortraitPage(p,"paper-collection-detail",receiptInTabs=true){
        PaperPageHeader(p,"Smart collection",onBack){PaperIconButton("Search","Search collection",p){find=!find;if(!find)query=""};Box{PaperIconButton("Ellipsis","Collection options",p){menu=true};PaperDropdownMenu(p,menu,{menu=false}){if(custom){DropdownMenuItem(text={Text("Edit rules")},onClick={menu=false;onNavigate(ExpandedDestination.CreateCollection(id))});DropdownMenuItem(text={Text("Delete collection",color=p.destructive)},onClick={menu=false;delete=true})};DropdownMenuItem(text={Text("New note")},onClick={menu=false;m.openInCollection(id)})}}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("hero"){Column{Spacer(Modifier.height(20.dp));Row(Modifier.fillMaxWidth().heightIn(min=58.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(16.dp)){
                Box(Modifier.size(52.dp).clip(RoundedCornerShape(16.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon(collectionGlyph(collection),null,Modifier.size(27.dp),tint=p.action)}
                Column(Modifier.weight(1f)){PaperText(collection.name,p,25f,true,maxLines=3);PaperText("${all.size} notes"+(if(isTask)" · $tasksLeft tasks left"else""),p,13f,color=p.secondary,maxLines=2)}
            };Spacer(Modifier.height(if(paperBatchBOptics())21.dp else 15.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                GrapseePaperIcon("ListFilter",null,Modifier.size(18.dp),tint=p.secondary);PaperText(collectionSubtitle(collection,s),p,13f,modifier=Modifier.weight(1f),color=p.secondary,maxLines=3)
                if(custom)PaperTextAction(p,"Edit rules","paper-edit-rules"){onNavigate(ExpandedDestination.CreateCollection(id))}
            };PaperRule(p);if(paperBatchBOptics())Spacer(Modifier.height(10.dp));if(find)PaperInputField(p,query,{query=it},"Search collection","paper-collection-query","Search");PaperCollectionSort(p,grid,alphabetical,{grid=it},{alphabetical=it})}}
            if(notes.isEmpty())item("empty"){PaperText("No matching notes.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=15.dp))}
            if(grid)items(notes.chunked(2),key={"grid-${it.first().id}"}){row->Row(Modifier.fillMaxWidth().padding(bottom=20.dp),horizontalArrangement=Arrangement.spacedBy(5.dp)){row.forEach{n->PaperBookCard(m,n,p,p.dark,today,Modifier.weight(1f),{it?.let{note->onNavigate(ExpandedDestination.Detail(note.id))}},{m.requestPageNoteDelete(it,destructiveOwner)},artInset=12.dp,tagPrefix="paper-collection-note-")};if(row.size==1)Spacer(Modifier.weight(1f))}}
            else items(notes,key={it.id}){n->if(isTask)PaperTaskProgressRow(p,m,n,{onNavigate(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)})else PaperFolderNoteRow(p,m,n,today,{onNavigate(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)})}
        };PaperTabs(m,p,"tags",{m.openInCollection(id)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(delete)PaperPopupTheme(p){AlertDialog(onDismissRequest={if(!deletePending)delete=false},containerColor=p.surface,title={PaperText("Delete collection?",p,18f,true)},text={PaperText("Delete these collection rules. Your notes are kept.",p,14f)},confirmButton={TextButton(onClick={deletePending=true;m.deleteCollection(id)},enabled=!m.busy&&!deletePending){Text("Delete")}},dismissButton={TextButton(onClick={delete=false},enabled=!deletePending){Text("Cancel")}})}
    m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
}
