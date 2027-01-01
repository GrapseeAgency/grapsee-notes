package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

@Composable internal fun PaperFavoritesPage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val now=LocalDate.now();var alphabet by rememberSaveable{mutableStateOf(false)};var grid by rememberSaveable{mutableStateOf(m.paperDefaultGrid)};var editing by rememberSaveable{mutableStateOf(false)};var menu by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val shelf=paperMeasuredShelfOptics()&&!editing;val shelfEnd=if(shelf)9.dp else 0.dp
    val all=m.notes.filterNot{it.archived};val pinned=all.filter{it.pinned}.let{if(alphabet)it.sortedBy{n->n.displayTitle.lowercase(Locale.ROOT)}else it.sortedByDescending{n->n.updated}}
    val favorite=all.filter{it.favorite}.let{if(alphabet)it.sortedBy{n->n.displayTitle.lowercase(Locale.ROOT)}else it.sortedByDescending{n->n.updated}}
    PaperPortraitPage(p,"expanded-favorites",receiptInTabs=true){
        PaperPageHeader(p,"Pinned & favourites",onBack){PaperTextAction(p,if(editing)"Done"else"Edit","paper-favorite-edit"){editing=!editing}}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(start=22.dp,end=22.dp-shelfEnd)){
            item("pinned"){Spacer(Modifier.height(if(shelf)14.dp else if(paperBatchBOptics())20.dp else 10.dp));Row(Modifier.fillMaxWidth().padding(end=shelfEnd).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(shelf)8.dp else 9.dp)){
                GrapseePaperIcon("Pin",null,Modifier.size(20.dp),tint=p.action);PaperText("Pinned",p,18f,true,Modifier.weight(1f));Box{PaperIconButton("ArrowDownWideNarrow","Sort pinned notes",p,size=if(shelf)19.dp else 22.dp,tint=if(shelf)p.secondary else p.text,glyphOffsetX=if(shelf)11.dp else 0.dp){menu=true};PaperDropdownMenu(p,menu,{menu=false}){DropdownMenuItem(text={Text("Last edited")},onClick={alphabet=false;menu=false});DropdownMenuItem(text={Text("Name")},onClick={alphabet=true;menu=false})}}
            };if(shelf)Spacer(Modifier.height(8.dp))}
            if(pinned.isEmpty())item("no-pinned"){PaperText("Pin a note to keep it here.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))}
            items(pinned.chunked(2),key={"pinned-${it.first().id}"}){row->Row(Modifier.fillMaxWidth().padding(start=if(shelf)4.dp else 0.dp,bottom=if(shelf){if(row.last().id==pinned.lastOrNull()?.id)7.dp else 18.dp}else 20.dp),horizontalArrangement=Arrangement.spacedBy(if(shelf)9.dp else 5.dp)){
                row.forEach{n->Column(Modifier.weight(1f)){PaperBookCard(m,n,p,p.dark,now,Modifier.fillMaxWidth(),{it?.let{note->onNavigate(ExpandedDestination.Detail(note.id))}},{m.requestPageNoteDelete(it,destructiveOwner)},artInset=if(shelf)14.dp else 12.dp,tagPrefix="favorite-pinned-",folderGrid=shelf);if(editing)PaperTextAction(p,"Unpin","paper-unpin-${n.id}"){m.setNoteMetadata(n.id,pinned=false)}}};if(row.size==1)Spacer(Modifier.weight(1f))
            }}
            item("favorites"){Spacer(Modifier.height(if(shelf)4.dp else 8.dp));PaperRule(p,Modifier.padding(end=shelfEnd));if(shelf)Spacer(Modifier.height(17.dp));Row(Modifier.fillMaxWidth().padding(end=shelfEnd).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(shelf)8.dp else 9.dp)){
                GrapseePaperIcon("Star",null,Modifier.size(20.dp),tint=p.action);PaperText("Favourites",p,18f,true,Modifier.weight(1f));PaperIconButton(if(grid)"List"else"LayoutGrid",if(grid)"List favourites"else"Grid favourites",p,Modifier.testTag("paper-favorite-view"),size=if(shelf)18.dp else 22.dp,tint=if(shelf)p.secondary else p.text,glyphOffsetX=if(shelf)11.dp else 0.dp){grid=!grid}
            }}
            if(favorite.isEmpty())item("no-favorites"){PaperText("Star a note to keep it in your favourites.",p,14f,color=p.secondary,modifier=Modifier.padding(vertical=12.dp))}
            if(grid)items(favorite.chunked(2),key={"favorite-grid-${it.first().id}"}){row->Row(Modifier.fillMaxWidth().padding(end=shelfEnd),horizontalArrangement=Arrangement.spacedBy(5.dp)){row.forEach{n->PaperBookCard(m,n,p,p.dark,now,Modifier.weight(1f),{it?.let{note->onNavigate(ExpandedDestination.Detail(note.id))}},{m.requestPageNoteDelete(it,destructiveOwner)},artInset=12.dp,tagPrefix="favorite-note-")};if(row.size==1)Spacer(Modifier.weight(1f))}}
            else items(favorite,key={"favorite-${it.id}"}){n->Row(Modifier.fillMaxWidth().padding(end=shelfEnd).heightIn(min=if(shelf)76.dp else 77.dp),verticalAlignment=Alignment.CenterVertically){
                Row(Modifier.weight(1f).heightIn(min=72.dp).testTag("favorite-note-${n.id}").clickable{onNavigate(ExpandedDestination.Detail(n.id))},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
                    // Real bottom padding measures long titles instead of pulling
                    // their text across the preceding or following touch lane.
                    PaperNoteArt(n,p.dark,p,Modifier.padding(bottom=if(shelf)6.dp else 0.dp).size(55.dp,44.dp),false);Column(Modifier.weight(1f).padding(bottom=if(shelf)6.dp else 0.dp)){PaperText(n.displayTitle,p,14.8f,true,maxLines=2);PaperText(paperDate(n.updated,now),p,12.3f,color=p.secondary,maxLines=2)}
                };Box(Modifier.size(48.dp).testTag("paper-unfavorite-${n.id}").semantics{selected=n.favorite}.clickable(enabled=m.readable&&!m.busy,role=Role.Button){m.setNoteMetadata(n.id,favorite=false)},contentAlignment=Alignment.Center){GrapseePaperIcon("Star","Remove favourite",Modifier.offset(x=if(shelf)11.dp else 0.dp,y=if(shelf)(-3).dp else 0.dp).size(18.dp),tint=p.amber,fill=p.amber)}
            };if(!shelf||n.id!=favorite.lastOrNull()?.id)PaperRule(p,Modifier.padding(start=69.dp,end=shelfEnd))}
            if(editing)item("add"){Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){TextButton(onClick={m.openInCollection("pinned")},modifier=Modifier.weight(1f).heightIn(min=48.dp)){Text("New pinned note")};TextButton(onClick={m.openInCollection("favorites")},modifier=Modifier.weight(1f).heightIn(min=48.dp)){Text("New favourite note")}}}
        };PaperTabs(m,p,"notes",{m.openInCollection("favorites")},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    };m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
}
private fun paperDetailDate(timestamp:Long):String=Instant.ofEpochMilli(timestamp).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMMM yyyy   ·   h:mm a",Locale.getDefault()))
@Composable private fun PaperReadTask(p:GrapseePaperPalette,m:NotesModel,n:Note,index:Int,checked:Boolean,text:@Composable RowScope.()->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).padding(start=9.dp,end=22.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(paperMeasuredShelfOptics())0.dp else 2.dp)){
        Box(Modifier.size(48.dp).testTag("detail-check-$index").toggleable(checked,enabled=m.readable&&!m.busy,role=Role.Checkbox,onValueChange={m.toggleChecklist(n.id,index,n)}),contentAlignment=Alignment.Center){
            Box(Modifier.size(18.dp).clip(RoundedCornerShape(5.dp)).background(if(checked)p.primaryFill else Color.Transparent).then(if(checked)Modifier else Modifier.border(1.5.dp,p.muted,RoundedCornerShape(5.dp))),contentAlignment=Alignment.Center){if(checked)GrapseePaperIcon("Check",null,Modifier.size(13.dp),tint=p.onPrimary)}
        };text()
    }
}
@Composable private fun PaperReadOnlyBody(p:GrapseePaperPalette,m:NotesModel,n:Note,ink:Color,muted:Color,accent:Color){
    val uriHandler=LocalUriHandler.current;val context=LocalContext.current
    val reader=paperMeasuredShelfOptics()
    Column(Modifier.fillMaxWidth().testTag("detail-body"),verticalArrangement=Arrangement.spacedBy(0.dp)){
        n.templatePresentation?.takeIf{it.layoutAttached}?.let{shape->
            val recipe=m.paperTemplateRecipes[shape.templateId]?.definition?.takeIf{it.definitionSHA==shape.definitionSHA}
            PaperStructuredBody(p,shape,n.body,n.runs,recipe,Modifier.padding(horizontal=22.dp),
                documentVisuals=n.documentVisuals,onTask={f->val ix=n.body.substring(0,f.start).count{it=='\n'};m.toggleChecklist(n.id,ix,n)})
            return@Column
        }
        if(n.body.isBlank()&&!(n.rich&&n.runs.any{it.key=="callout"&&it.value=="true"})){PaperText("This note has no body.",p,14f,modifier=Modifier.padding(horizontal=22.dp),color=muted);return@Column}
        if(n.rich){val lines=remember(n.body,n.runs){projectReadOnlyRichLines(n.body,n.runs)};val numbers=WriterListCounter()
            lines.forEachIndexed{position,line->
                val block=line.runs.filter{it.start<line.end&&it.end>line.start}.associate{it.key to it.value};val indent=(block["indent"]?.toIntOrNull()?:0).coerceIn(0,4)
                val kind=block["list"];val number=numbers.next(if(kind=="numbered"||kind=="ordered")"numbered"else null,indent)
                val headingLevel=block["heading"]?.toIntOrNull()?.coerceIn(1,6)
                val readerSize=headingLevel?.let{listOf(19f,18f,17f,16f,15.5f,15.3f)[it-1]}?:if(reader&&n.checklist&&checklistTask(line.text)!=null)15f else 15.3f
                // The canonical heading run remains in the actual saved note;
                // only its default read-only Paper scale differs from the
                // writer. Keep every explicit inline style/size/link.
                val displayRuns=if(headingLevel!=null)line.runs.filterNot{it.key=="heading"}else line.runs
                val content=expandedRichLineContent(n,line.text,line.start,accent,readerSize.sp,displayRuns){url->if(validRichLink(url))try{uriHandler.openUri(url)}catch(_:Exception){android.widget.Toast.makeText(context,"No app can open this link.",android.widget.Toast.LENGTH_SHORT).show()}}
                if(line.text.isEmpty()&&!content.callout)Spacer(Modifier.height(if(reader)18.dp else 12.dp))else if(content.task!=null){PaperReadTask(p,m,n,line.index,content.task.checked){SelectionContainer(Modifier.weight(1f)){Text(content.text,style=GrapseePaperTypography.style(if(reader)15f else 15.3f).copy(lineHeight=24.sp),color=if(content.task.checked)muted else ink,textDecoration=content.baseDecoration)}}}
                else{val align=when(block["align"]){"center"->TextAlign.Center;"right"->TextAlign.End;"justify"->TextAlign.Justify;else->TextAlign.Start}
                    // Preserve explicit alignment, indent, code, quote, list and
                    // callout widths. Ordinary prose uses the approved relaxed
                    // reading measure rather than forcing fixture line breaks.
                    val prose=reader&&headingLevel==null&&kind==null&&indent==0&&block["align"]==null&&!content.callout&&block["quote"]!="true"&&block["code-block"]!="true"
                    Row(Modifier.fillMaxWidth().padding(start=22.dp,end=if(prose)52.dp else 22.dp).padding(start=(indent*12).dp).then(if(content.callout||block["quote"]=="true"||block["code-block"]=="true")Modifier.clip(RoundedCornerShape(8.dp)).background(p.fill).padding(8.dp)else Modifier),verticalAlignment=Alignment.Top,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                        if(content.callout)GrapseePaperIcon("CircleHelp",null,Modifier.size(18.dp),tint=accent)
                        if(block["quote"]=="true")Box(Modifier.width(3.dp).height(24.dp).background(accent))
                        if(kind=="bullet")Text("•",color=accent,fontSize=15.3.sp)else if(number>0)Text("$number.",color=accent,fontSize=15.3.sp)
                        SelectionContainer(Modifier.weight(1f)){Text(content.text,Modifier.fillMaxWidth().then(if(headingLevel!=null)Modifier.semantics{heading()}else Modifier),style=GrapseePaperTypography.style(readerSize,headingLevel!=null).copy(lineHeight=24.sp),color=ink,textAlign=align,textDecoration=content.baseDecoration)}
                    }
                    // Add paper breathing room only between an actual heading
                    // and its next actual prose paragraph. Checklist controls
                    // retain their independent non-overlapping 48dp targets.
                    if(reader&&headingLevel!=null){val next=lines.getOrNull(position+1);if(next!=null&&next.text.isNotBlank()&&(!n.checklist||checklistTask(next.text)==null)&&next.runs.none{it.key in setOf("heading","list","quote","code-block","callout")})Spacer(Modifier.height(12.dp))}
                }
            }
        }else n.body.split('\n').forEachIndexed{index,raw->val line=raw.trim();val task=checklistTask(raw)
            when{task!=null->PaperReadTask(p,m,n,index,task.checked){Text(renderNoteInline(task.text),Modifier.weight(1f),style=GrapseePaperTypography.style(15.3f).copy(lineHeight=24.sp),color=if(task.checked)muted else ink,textDecoration=if(task.checked)TextDecoration.LineThrough else null)}
                Regex("^#{1,6}\\s+").containsMatchIn(line)->PaperText(line.trimStart('#').trim(),p,listOf(19f,18f,17f,16f,15.5f,15.3f)[(line.takeWhile{it=='#'}.length-1).coerceIn(0,5)],true,Modifier.padding(horizontal=22.dp).semantics{heading()},color=ink,maxLines=5)
                line.isBlank()->Spacer(Modifier.height(12.dp))
                else->SelectionContainer{Text(renderNoteInline(raw),Modifier.padding(horizontal=22.dp),style=GrapseePaperTypography.style(15.3f).copy(lineHeight=24.sp),color=ink)}
            }
        }
    }
}
private fun noteAttachmentSizes(a:NoteAttachment):String=when{a.size<1024L->"${a.size} B";a.size<1024L*1024->"${a.size/1024} KB";else->String.format(Locale.getDefault(),"%.1f MB",a.size/(1024.0*1024))}
/** The destructive confirmation refers to the exact file and notebook
 * that were displayed, not merely a reusable attachment identifier. */
internal data class PaperReaderAttachmentRemoval(val snapshot:NotebookSnapshot,val noteId:String,val attachment:NoteAttachment){
    fun matches(current:NotebookSnapshot):Boolean=current==snapshot&&
        current.notes.any{it.id==noteId&&attachment in it.attachments}
}
@OptIn(ExperimentalLayoutApi::class)
@Composable internal fun PaperNoteDetail(m:NotesModel,noteId:String,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onPickAttachment:(String)->Unit,onOpenAttachment:(NoteAttachment)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val n=m.notes.firstOrNull{it.id==noteId}?:run{PaperPortraitPage(p,"expanded-detail"){PaperPageHeader(p,"Note",onBack);PaperText("This note is unavailable.",p,14f,modifier=Modifier.padding(22.dp))};return}
    val colors=noteWritingColors(m.noteTheme(n.themeIndex),p.dark,n.checklist,n.paperColor,n.penColor);val ink=if(colors.customized)colors.pen else p.text;val muted=if(colors.customBackground)colors.muted else p.secondary
    val reader=paperMeasuredShelfOptics()
    var menu by rememberSaveable{mutableStateOf(false)};var tags by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    PaperPortraitPage(p,"expanded-detail"){
        PaperPageHeader(p,"Note",onBack){
            PaperIconButton("Pin",if(n.pinned)"Unpin"else"Pin",p,Modifier.testTag("detail-pin").semantics{selected=n.pinned},size=19.dp,tint=if(n.pinned)p.action else p.text,enabled=!m.busy,glyphOffsetX=if(reader)8.dp else 0.dp){m.setNoteMetadata(n.id,pinned=!n.pinned)}
            PaperIconButton("Share","Share note",p,Modifier.testTag("detail-share"),size=20.dp,glyphOffsetX=if(reader)6.dp else 0.dp){onNavigate(ExpandedDestination.ShareNote(n.id))}
            Box{PaperIconButton("Ellipsis","Note options",p,Modifier.testTag("detail-options"),size=20.dp){menu=true};PaperDropdownMenu(p,menu,{menu=false}){
                DropdownMenuItem(text={Text("Version history")},modifier=Modifier.testTag("detail-history"),onClick={menu=false;onNavigate(ExpandedDestination.History(n.id))});DropdownMenuItem(text={Text("Edit tags")},onClick={menu=false;tags=true});DropdownMenuItem(text={Text("Add attachment")},modifier=Modifier.testTag("detail-add-attachment"),onClick={menu=false;onPickAttachment(n.id)});DropdownMenuItem(text={Text(if(n.archived)"Restore from archive"else"Archive")},onClick={menu=false;m.setNoteMetadata(n.id,archived=!n.archived)});DropdownMenuItem(text={Text("Delete",color=p.destructive)},onClick={menu=false;m.requestPageNoteDelete(n,destructiveOwner)})}}
        }
        Box(Modifier.weight(1f).fillMaxWidth().then(if(colors.customBackground)Modifier.background(colors.background)else Modifier)){
            n.documentVisuals.paper?.let{PaperWritingSurface(it,Modifier.matchParentSize())}
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())){
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            if(paperBatchBOptics())Spacer(Modifier.height(5.dp))
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("detail-folder").clickable{onNavigate(ExpandedDestination.MoveNote(n.id))},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(reader)9.dp else 6.dp)){
                GrapseePaperIcon("Folder",null,Modifier.size(if(reader)16.dp else 17.dp),tint=muted);PaperText(m.folders.firstOrNull{it.id==n.folderId}?.name?:"Notes",p,13f,bold=reader,color=muted,maxLines=2);GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=muted)
            };Box(Modifier.size(48.dp).testTag("detail-favorite").semantics{selected=n.favorite}.clickable(enabled=m.readable&&!m.busy,role=Role.Button){m.setNoteMetadata(n.id,favorite=!n.favorite)},contentAlignment=Alignment.Center){GrapseePaperIcon("Star",if(n.favorite)"Remove favourite"else"Favourite",Modifier.offset(x=if(reader)11.dp else 0.dp).size(20.dp),tint=if(n.favorite)p.amber else muted,fill=if(n.favorite)p.amber else Color.Unspecified)}}
            if(paperBatchBOptics())Spacer(Modifier.height(9.dp))
            n.paperDocumentCoverChoice()?.let{cover->
                val key=when(cover){
                    is PaperDocumentCoverChoice.Embedded->"document"
                    is PaperDocumentCoverChoice.Custom->"custom"
                    is PaperDocumentCoverChoice.Paper->cover.index.toString()
                    is PaperDocumentCoverChoice.Legacy->cover.index.toString()
                }
                fun editCurrentCover(){
                    if(m.homeDeleteRouteOwner===destructiveOwner&&m.notes.firstOrNull{it.id==n.id}==n&&!m.busy)m.open(n)
                }
                PaperDocumentCoverBanner(cover,p,"detail-cover-art-$key","Selected note cover",
                    Modifier.paperDocumentBleed(22.dp).testTag("detail-cover-$key").clickable(enabled=!m.busy,role=Role.Button,onClick=::editCurrentCover)
                        .semantics{contentDescription="Note cover. Edit note to change."})
                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.End){
                    PaperTextAction(p,"Edit cover","detail-document-cover-edit",!m.busy,::editCurrentCover)
                }
                Spacer(Modifier.height(8.dp))
            }
            val headingDef=n.templatePresentation?.let{shape->m.paperTemplateRecipes[shape.templateId]?.definition?.takeIf{it.definitionSHA==shape.definitionSHA}}
            PaperTemplateTitle(headingDef,n.displayTitle,p,28f,ink);Spacer(Modifier.height(if(reader)9.dp else 5.dp));PaperText(paperDetailDate(n.updated),p,if(reader)12.8f else 12.3f,color=muted,maxLines=2)
            if(reader)Spacer(Modifier.height(9.dp))
            Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("detail-tags").clickable{tags=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                val selected=m.tags.filter{it.id in n.tags}
                val tagContent:@Composable ()->Unit={if(selected.isEmpty())PaperText("Add tags",p,13f,color=p.action)else selected.take(4).forEach{t->Box(Modifier.clip(RoundedCornerShape(9.dp)).background(p.tint).padding(horizontal=if(reader)11.dp else 9.dp,vertical=if(reader)6.dp else 5.dp)){PaperText("#${t.name}",p,12.5f,true,color=p.action,maxLines=2)}};if(selected.size>4)PaperText("+${selected.size-4}",p,12f,color=p.action)}
                // A long title or additional real tags must expand the same
                // clickable region, not disappear beyond the right edge.
                if(reader)FlowRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(7.dp),verticalArrangement=Arrangement.spacedBy(6.dp)){tagContent()}else tagContent()
            }
            Spacer(Modifier.height(if(reader)21.dp else 18.dp))
            }
            PaperReadOnlyBody(p,m,n,ink,muted,if(colors.customBackground)colors.accent else p.action)
            PaperEndVisuals(n.documentVisuals,n.templatePresentation,p,Modifier.padding(horizontal=22.dp))
            if(n.stickers.isNotEmpty()){
                Spacer(Modifier.height(12.dp));PaperNoteStickerSpace(n.stickers,p,Modifier.padding(horizontal=22.dp))
            }
            Column(Modifier.fillMaxWidth().padding(horizontal=22.dp)){
            Spacer(Modifier.height(if(reader)8.dp else 18.dp));PaperRule(p)
            n.attachments.forEach{a->
                val drawing=isDrawingNoteAttachment(a);val metadataUi=if(drawing)PaperAttachmentMetadataUi("Editable drawing")else paperAttachmentMetadata(a)
                Row(Modifier.fillMaxWidth().heightIn(min=59.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                Row(Modifier.weight(1f).heightIn(min=59.dp).testTag(if(isDrawingNoteAttachment(a))"detail-drawing-${a.id}"else"detail-attachment-${a.id}").clickable{if(isDrawingNoteAttachment(a))onOpenAttachment(a)else onNavigate(ExpandedDestination.AttachmentPreview(n.id,a.id))},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                    val metadata=metadataUi.label
                    GrapseePaperIcon(if(drawing)"PenTool"else"Paperclip",null,Modifier.size(if(reader)18.dp else 20.dp),tint=if(reader&&!drawing)muted else p.action)
                    BoxWithConstraints(Modifier.weight(1f)){
                        val density=LocalDensity.current;val measurer=rememberTextMeasurer()
                        val inline=reader&&with(density){
                            measurer.measure(AnnotatedString(a.name),GrapseePaperTypography.style(14f,true),maxLines=1,softWrap=false).size.width+
                                measurer.measure(AnnotatedString(metadata),GrapseePaperTypography.style(12f),maxLines=1,softWrap=false).size.width+8.dp.roundToPx()<=maxWidth.roundToPx()
                        }
                        // Real filenames and metadata choose their native
                        // inline/stacked layout from their measured width.
                        if(inline)Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            PaperText(a.name,p,14f,true,Modifier.weight(1f),color=ink,maxLines=3)
                            PaperText(metadata,p,12f,color=muted)
                        }else Column{PaperText(a.name,p,14f,true,color=ink,maxLines=3);PaperText(metadata,p,12.3f,color=muted)}
                    }
                    GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=muted)
                };PaperIconButton("CircleX","Remove attachment",p,Modifier.testTag("detail-attachment-remove-${a.id}"),size=17.dp,tint=p.muted,enabled=!m.busy){
                    m.requestReaderRemoval(n,a,destructiveOwner,paper=true)
                }
            };metadataUi.retry?.let{retry->PaperTextAction(p,"Retry file details","detail-attachment-metadata-retry-${a.id}",enabled=!m.busy){if(m.notes.any{it.id==n.id&&a in it.attachments})retry()}};if(!reader||a.id!=n.attachments.lastOrNull()?.id)PaperRule(p)}
            if(n.attachments.isEmpty())PaperTextAction(p,"Add attachment","detail-add-attachment",enabled=!m.busy){onPickAttachment(n.id)}
            Spacer(Modifier.height(15.dp))
            }
        }
        }
        PaperRule(p);Row(Modifier.fillMaxWidth().heightIn(min=if(reader)73.dp else 64.dp).padding(horizontal=if(reader)18.dp else 10.dp),verticalAlignment=Alignment.CenterVertically){
            val actions=listOf(Triple("Edit","Pencil",{m.open(n)}),Triple("Remind","Bell",{onNavigate(ExpandedDestination.Reminder(n.id))}),Triple("Move","FolderInput",{onNavigate(ExpandedDestination.MoveNote(n.id))}),Triple(if(n.archived)"Restore"else"Archive","Archive",{m.setNoteMetadata(n.id,archived=!n.archived)}),Triple("Delete","Trash2",{m.requestPageNoteDelete(n,destructiveOwner)}))
            actions.forEachIndexed{i,(label,icon,action)->Column(Modifier.weight(1f).heightIn(min=54.dp).testTag(listOf("detail-edit","detail-remind","detail-move",if(n.archived)"detail-restore"else"detail-archive","detail-delete")[i]).clickable(enabled=m.readable&&!m.busy,onClick=action),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                GrapseePaperIcon(icon,null,Modifier.size(20.dp),tint=if(i==4)p.destructive else if(reader&&i==0)p.action else p.text);Spacer(Modifier.height(5.dp));PaperText(label,p,11.2f,color=if(i==4)p.destructive else if(reader&&i==0)p.action else p.secondary,maxLines=2)
            }}
        }
    }
    m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
    m.readerRemovalFor(destructiveOwner,n.id)?.let{request->
        val target=request.target;val pending=m.readerRemovalPending
        val current=target.matches(m.snapshot())
        PaperPopupTheme(p){AlertDialog(onDismissRequest={m.dismissReaderRemoval(request)},containerColor=p.surface,title={PaperText("Remove attachment?",p,18f,true)},
            text={Column{
                PaperText(target.attachment.name,p,14f,true,maxLines=3)
                PaperText("The original file is kept.",p,14f)
                if((!current&&!pending)||m.readerRemovalError!=null)PaperText(m.readerRemovalError?:"The attachment or notebook changed. Close and reopen the exact file.",p,13f,color=p.destructive,maxLines=5)
            }},confirmButton={TextButton(onClick={m.confirmReaderRemoval(request)},enabled=m.canConfirmReaderRemoval(request),
                modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("confirm-remove-attachment")){Text(if(pending)"Removing…"else"Remove")}},
            dismissButton={TextButton(onClick={m.dismissReaderRemoval(request)},enabled=!pending,
                modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("cancel-remove-attachment")){Text("Cancel")}})}
    }
    if(tags){var chosen by remember(n.id){mutableStateOf(n.tags.toSet())};var pending by rememberSaveable{mutableStateOf(false)}
        LaunchedEffect(pending,m.busy,n.tags){if(pending&&!m.busy){if(n.tags.toSet()==chosen)tags=false;pending=false}}
        PaperPopupTheme(p){AlertDialog(onDismissRequest={if(!pending)tags=false},containerColor=p.surface,title={PaperText("Note tags",p,18f,true)},text={LazyColumn(Modifier.heightIn(max=400.dp)){items(m.tags,key={it.id}){t->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("note-tag-${t.name}").toggleable(t.id in chosen,enabled=!pending,role=Role.Checkbox,onValueChange={chosen=if(it)chosen+t.id else chosen-t.id}),verticalAlignment=Alignment.CenterVertically){Checkbox(t.id in chosen,onCheckedChange=null);Text(t.name)}};m.error?.let{failure->item{PaperText(failure,p,13f,color=p.destructive)}}}},confirmButton={TextButton(onClick={if(n.tags.toSet()==chosen)tags=false else{pending=true;m.setNoteMetadata(n.id,tags=chosen.toList())}},enabled=!m.busy&&!pending,modifier=Modifier.testTag("save-note-tags")){Text(if(pending)"Saving…"else"Save")}},dismissButton={TextButton(onClick={tags=false},enabled=!pending){Text("Cancel")}})}}
}
@Composable private fun PaperMoveSelection(p:GrapseePaperPalette,chosen:Boolean){
    Box(Modifier.width(30.dp).height(48.dp),contentAlignment=Alignment.Center){
        Box(Modifier.size(20.dp).clip(CircleShape).then(if(chosen)Modifier.background(p.primaryFill)else Modifier.border(1.3.dp,p.muted,CircleShape)),contentAlignment=Alignment.Center){
            if(chosen)GrapseePaperIcon("Check",null,Modifier.size(13.dp),tint=p.onPrimary)
        }
    }
}
@Composable internal fun PaperMoveNote(m:NotesModel,id:String,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val n=m.notes.firstOrNull{it.id==id}?:run{PaperPortraitPage(p,"paper-move-note"){PaperPageHeader(p,"Move note",onBack);PaperText("This note is unavailable.",p,14f)};return}
    var selected by rememberSaveable(id){mutableStateOf(n.folderId)};var query by rememberSaveable{mutableStateOf("")};var seq by rememberSaveable{mutableStateOf<Long?>(null)};var error by rememberSaveable{mutableStateOf<String?>(null)}
    val folders=remember(m.folders,query){buildList<Pair<NoteFolder,Int>>{fun walk(parent:String?,depth:Int){orderedChildFolders(m.folders,parent).forEach{f->add(f to depth);walk(f.id,depth+1)}};walk(null,0)}.filter{it.first.name.contains(query,true)}}
    val targetName=m.folders.firstOrNull{it.id==selected}?.name?:"Unfiled"
    LaunchedEffect(seq,m.lastMutation,m.busy,m.readable,m.notes){val expected=seq?:return@LaunchedEffect;val receipt=m.lastMutation;if(!m.busy&&(m.readable||receipt?.state==NotesMutationState.FAILED)){
        if(m.notes.any{it.id==id&&it.folderId==selected}){seq=null;onBack()}else if(receipt==null||receipt.sequence>=expected){seq=null;error=m.error?:"Move could not be confirmed. Try again."}
    }}
    BackHandler{if(seq==null&&!m.busy)onBack()}
    PaperPortraitPage(p,"paper-move-note"){
        PaperPageHeader(p,"Move note",onBack,backEnabled=seq==null&&!m.busy)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("header"){Column{Spacer(Modifier.height(15.dp));Row(Modifier.fillMaxWidth().heightIn(min=55.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(15.dp)){
                PaperNoteArt(n,p.dark,p,Modifier.size(50.dp,49.dp),false);Column(Modifier.weight(1f)){PaperText(n.displayTitle,p,15f,true,maxLines=3);PaperText("Currently in ${m.folders.firstOrNull{it.id==n.folderId}?.name?:"Unfiled"}",p,12.3f,color=p.secondary,maxLines=2)}
            };Spacer(Modifier.height(22.dp));PaperInputField(p,query,{query=it},"Find a folder","paper-move-query","Search");Spacer(Modifier.height(24.dp));PaperText("My folders",p,18f,true,modifier=Modifier.padding(bottom=12.dp))}}
            items(folders,key={it.first.id}){(folder,depth)->Row(Modifier.fillMaxWidth().heightIn(min=74.dp).testTag("paper-move-folder-${folder.id}").semantics{this.selected=selected==folder.id}.clickable(enabled=seq==null){selected=folder.id}.padding(start=(depth*10).coerceAtMost(40).dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                PaperFolderArtwork(folder,p,Modifier.size(53.dp,46.dp));Column(Modifier.weight(1f)){PaperText(folder.name,p,14.8f,true,maxLines=2);PaperText("${m.notes.count{it.folderId==folder.id&&!it.archived}} notes",p,12.3f,color=p.secondary)}
                if(n.folderId==folder.id)PaperText("Current",p,12f,true,color=p.secondary);if(n.folderId!=folder.id||selected==folder.id)PaperMoveSelection(p,selected==folder.id)
            };PaperRule(p,Modifier.padding(start=66.dp))}
            if(query.isBlank())item("unfiled"){Row(Modifier.fillMaxWidth().heightIn(min=60.dp).testTag("paper-move-unfiled").clickable(enabled=seq==null){selected=null}.semantics{this.selected=selected==null},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                GrapseePaperIcon("FileText",null,Modifier.size(40.dp),tint=p.secondary);PaperText("Unfiled",p,14.8f,true,Modifier.weight(1f));if(n.folderId==null)PaperText("Current",p,12f,true,color=p.secondary);if(n.folderId!=null||selected==null)PaperMoveSelection(p,selected==null)
            }}
            error?.let{message->item("error"){PaperText(message,p,13f,color=p.destructive)}}
        };Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){
            PaperPrimary(p,if(seq!=null)"Moving…"else"Move to $targetName","paper-move-confirm",enabled=seq==null&&!m.busy&&selected!=n.folderId&&(selected==null||m.folders.any{it.id==selected})){
                val before=m.lastMutation?.sequence;m.movePaperNote(n,selected);val receipt=m.lastMutation;if(receipt!=null&&receipt.sequence!=before)seq=receipt.sequence else error=m.error?:"Could not move note."
            }
        }
    }
}
