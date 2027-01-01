package com.grapsee.notes

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.util.Date

private fun draftSourceLabel(source:DraftDeskSource)=if(source==DraftDeskSource.Explicit)"Saved draft"else"Media recovery"
private data class DraftDeskMetricReceipt(val draft:Draft,val metrics:DraftDeskMetrics)

/** Exact blank user-provided Typewriter artwork. The real current word count
 * is drawn as native text over the measured175×175 slots, not sample pixels.
 * When larger accessibility text cannot fit, actual full counts remain
 * available immediately alongside the art and in all widget details. */
@Composable private fun PaperDraftWidgetArt(wordCount:Int?,hasDraft:Boolean,actionLabel:String,enabled:Boolean,onOpen:()->Unit){
    val regular=LocalDensity.current.fontScale<=1.05f
    val count=when{wordCount!=null->wordCount.toString();hasDraft->"…";else->"—"}
    val description="Draft widget. "+when{wordCount!=null->"$wordCount words. ";hasDraft->"Counting the selected draft. ";else->"No selected saved draft. "}+actionLabel
    Box(Modifier.size(175.dp).testTag("paper-draft-desk-tile").clip(RoundedCornerShape(10.dp))
        .clickable(enabled=enabled,role=Role.Button,onClick=onOpen).semantics{contentDescription=description},contentAlignment=Alignment.Center){
        Image(painterResource(R.drawable.paper_widget_draft_typewriter),null,Modifier.fillMaxSize(),contentScale=ContentScale.Fit)
        if(regular){
            @Composable fun Slot(text:String,centerY:Float,size:Float,color:Color,height:Float){
                Box(Modifier.align(Alignment.TopStart).offset(x=29.587.dp,y=(centerY-height/2f).dp).width(91.98.dp).height(height.dp),contentAlignment=Alignment.Center){
                    Text(text,style=GrapseePaperTypography.style(size,true),color=color,textAlign=TextAlign.Center,maxLines=1)
                }
            }
            Slot("Draft",36.878f,11.333f,Color(0xff8c3544),20f)
            Slot(count,64.107f,if(count.length<=5)23.667f else 15f,Color(0xff262039),34f)
            Slot("words",88.614f,10.667f,Color(0xff8c3544),19f)
        }
    }
}

@Composable internal fun PaperDraftDeskPage(m:NotesModel,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val owner=m.homeDeleteRouteOwner
    LaunchedEffect(owner,m.busy,m.showRecoveryPrompt){if(!m.busy&&!m.showRecoveryPrompt)m.ensurePaperDraftDesk(owner)}
    val lifecycleOwner=LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner,owner){
        val observer=LifecycleEventObserver{_,event->if(event==Lifecycle.Event.ON_RESUME)m.refreshPaperDraftDesk(owner)}
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose{lifecycleOwner.lifecycle.removeObserver(observer)}
    }
    val read=m.paperDraftDeskReadFor(owner)
    val ready=read as? DraftDeskRead.Ready
    val observed=ready?.observation;val choice=ready?.snapshot?.choice(m.paperDraftDeskSelected)
    val active=m.activeRecoveryRead
    val actionIncarnation=DraftDeskActionIncarnation(owner,read,choice?.source,active)
    val journal=active as? ActiveRecoveryRead.Available
    val activeNeedsReview=active!=ActiveRecoveryRead.Missing&&active!=ActiveRecoveryRead.Loading
    val displayedDraft=choice?.draft?:journal?.record?.draft
    val computed by produceState<DraftDeskMetricReceipt?>(null,displayedDraft){
        value=null
        if(displayedDraft!=null)value=withContext(Dispatchers.Default){DraftDeskMetricReceipt(displayedDraft,draftDeskMetrics(displayedDraft))}
    }
    val metrics=computed?.takeIf{it.draft==displayedDraft}?.metrics
    val enabled=m.paperDraftDeskActionsEnabled(owner)&&active!=ActiveRecoveryRead.Loading
    val config=m.paperDraftDeskConfigFor(owner)
    val primaryLabel=when{
        ready==null||active==ActiveRecoveryRead.Loading->"Reading draft"
        ready.observation.canStartNew&&activeNeedsReview->"Review interrupted draft"
        ready.observation.canStartNew->"New note"
        ready.observation.canResumeExplicit(choice?.source)->"Resume draft"
        else->"Review recovery"
    }
    fun primaryAction(){
        val shown=ready?:return
        when{
            shown.observation.canStartNew&&activeNeedsReview->m.reviewActiveRecoveryFromDesk(owner,active)
            shown.observation.canStartNew->m.newPaperDraftDeskNote(owner,shown)
            shown.observation.canResumeExplicit(choice?.source)->m.resumePaperDraftDesk(owner,shown,DraftDeskSource.Explicit)
            else->m.reviewPaperDraftDeskRecovery(owner,shown,choice?.source)
        }
    }
    PaperPortraitPage(p,"paper-draft-desk"){
        PaperPageHeader(p,"My desk",onBack){key(actionIncarnation){
            PaperTextAction(p,"Refresh","paper-draft-desk-refresh",enabled){m.refreshPaperDraftDesk(owner)}
        }}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),
            verticalArrangement=Arrangement.spacedBy(14.dp)){
            Spacer(Modifier.height(7.dp))
            PaperText("Widget desk",p,29f,true,maxLines=3)
            PaperText("Tap a widget to open it. Use the action beneath for a quick update.",p,14f,color=p.secondary,maxLines=5)
            PaperStationeryDesk(m,p,owner,::primaryAction,enabled,metrics?.words)
            if(ready!=null&&ready.snapshot.choices.size>1){
                PaperText("Choose a recovery copy",p,17f,true)
                ready.snapshot.choices.forEach{candidate->
                    val selected=choice?.source==candidate.source
                    key(DraftDeskActionIncarnation(owner,read,candidate.source)){Row(Modifier.fillMaxWidth().heightIn(min=48.dp)
                        .testTag("paper-draft-desk-source-"+candidate.source.name.lowercase(java.util.Locale.ROOT))
                        .selectable(selected=selected,enabled=enabled,role=Role.RadioButton){m.choosePaperDraftDesk(owner,ready,candidate.source)}
                        .clip(RoundedCornerShape(10.dp)).background(if(selected)p.tint else p.fill).padding(horizontal=10.dp,vertical=5.dp),
                        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){
                        GrapseePaperIcon(if(selected)"Check"else"FileText",null,Modifier.size(19.dp),tint=if(selected)p.action else p.secondary)
                        Column(Modifier.weight(1f)){
                            PaperText(draftSourceLabel(candidate.source),p,14f,true,color=if(selected)p.action else p.text)
                            PaperText(candidate.draft.title.ifBlank{"Untitled draft"},p,12.5f,color=p.secondary,maxLines=2)
                        }
                        if(candidate.source in (observed?.alreadyCommitted.orEmpty()))PaperText("Saved",p,12f,color=p.secondary)
                    }}
                }
            }
            val shape=RoundedCornerShape(18.dp)
            Column(Modifier.fillMaxWidth().clip(shape).background(p.surface).border(1.dp,p.divider,shape).padding(12.dp),
                verticalArrangement=Arrangement.spacedBy(12.dp)){
                BoxWithConstraints(Modifier.fillMaxWidth()){
                    val side=maxWidth>=334.dp&&LocalDensity.current.fontScale<=1.15f
                    @Composable fun Detail(){
                        Column(verticalArrangement=Arrangement.spacedBy(7.dp)){
                            PaperText("Draft",p,18f,true,maxLines=2)
                            when{
                                read==DraftDeskRead.Loading->PaperText("Reading the actual saved draft…",p,13f,color=p.secondary)
                                ready==null->PaperText("Draft not available yet. Refresh to try again.",p,13f,color=p.secondary,maxLines=4)
                                choice!=null->{
                                    PaperText(draftSourceLabel(choice.source),p,12.5f,color=p.action)
                                    PaperText(choice.draft.title.ifBlank{"Untitled draft"},p,17f,true,Modifier.testTag("paper-draft-desk-title"),maxLines=5)
                                    if(choice.source in observed?.alreadyCommitted.orEmpty())PaperText("Already saved in the notebook. A recovery copy remains.",p,13f,color=p.secondary,maxLines=4)
                                    PaperText(if(metrics!=null)"${metrics.words} words"else"Counting words…",p,13f,modifier=Modifier.testTag("paper-draft-desk-words"),color=p.secondary)
                                    PaperText(if(metrics!=null)"${metrics.characters} characters"else"Counting characters…",p,13f,modifier=Modifier.testTag("paper-draft-desk-characters"),color=p.secondary)
                                    val stickerCount=choice.draft.stickers.size
                                    if(stickerCount>0)PaperText("$stickerCount ${if(stickerCount==1)"sticker"else"stickers"}",p,13f,modifier=Modifier.testTag("paper-draft-desk-stickers"),color=p.secondary)
                                    PaperText("Updated "+DateFormat.getDateTimeInstance(DateFormat.SHORT,DateFormat.SHORT).format(Date(choice.draft.modified)),p,12f,modifier=Modifier.testTag("paper-draft-desk-updated"),color=p.secondary,maxLines=3)
                                }
                                journal!=null->{
                                    val actual=journal.record.draft
                                    PaperText("Interrupted editor recovery",p,12.5f,color=p.action)
                                    PaperText(actual.title.ifBlank{"Untitled draft"},p,17f,true,Modifier.testTag("paper-draft-desk-active-title"),maxLines=5)
                                    if(journal.notebookStatus==ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED)PaperText("Already saved in the notebook. A recovery copy remains.",p,13f,color=p.secondary,maxLines=4)
                                    PaperText(if(metrics!=null)"${metrics.words} words"else"Counting words…",p,13f,modifier=Modifier.testTag("paper-draft-desk-active-words"),color=p.secondary)
                                    PaperText(if(metrics!=null)"${metrics.characters} characters"else"Counting characters…",p,13f,modifier=Modifier.testTag("paper-draft-desk-active-characters"),color=p.secondary)
                                    val count=actual.stickers.size
                                    if(count>0)PaperText("$count ${if(count==1)"sticker"else"stickers"}",p,13f,modifier=Modifier.testTag("paper-draft-desk-active-stickers"),color=p.secondary)
                                    PaperText("Updated "+DateFormat.getDateTimeInstance(DateFormat.SHORT,DateFormat.SHORT).format(Date(actual.modified)),p,12f,modifier=Modifier.testTag("paper-draft-desk-active-updated"),color=p.secondary,maxLines=3)
                                }
                                active==ActiveRecoveryRead.Unreadable->PaperText("Interrupted editor recovery needs attention. The file has been kept.",p,13f,color=p.destructive,maxLines=5)
                                observed?.needsAttention==true->PaperText("A recovery file needs attention. Existing content is kept.",p,13f,color=p.destructive,maxLines=5)
                                else->PaperText("No saved draft",p,14f,true,color=p.secondary)
                            }
                        }
                    }
                    if(side){
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                            key(actionIncarnation){PaperDraftWidgetArt(metrics?.words,displayedDraft!=null,primaryLabel,enabled&&ready!=null,::primaryAction)}
                            Box(Modifier.weight(1f)){Detail()}
                        }
                    }else Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(12.dp)){
                        key(actionIncarnation){PaperDraftWidgetArt(metrics?.words,displayedDraft!=null,primaryLabel,enabled&&ready!=null,::primaryAction)}
                        Box(Modifier.fillMaxWidth()){Detail()}
                    }
                }
                if(displayedDraft!=null){
                    if(!m.paperDraftDeskShowPreview){
                        PaperText("Body preview is hidden.",p,13f,modifier=Modifier.testTag("paper-draft-desk-preview-hidden"),color=p.secondary)
                    }else if(metrics!=null){
                        PaperText(metrics.preview.ifEmpty{if(metrics.characters==0)"No written body in this draft."else"Preview unavailable at this size. Resume to read the full draft."},p,14f,modifier=Modifier.fillMaxWidth().background(p.fill,RoundedCornerShape(10.dp)).padding(10.dp).testTag("paper-draft-desk-preview"),maxLines=5)
                    }else PaperText("Preparing the selected draft preview…",p,13f,color=p.secondary)
                }
                if(observed?.needsAttention==true)PaperText("A durable file could not be read. Your files have not been changed.",p,13f,color=p.destructive,maxLines=5)
                if(ready!=null){
                    val current=ready.observation
                    key(actionIncarnation){when{
                        current.canStartNew&&activeNeedsReview->PaperPrimary(p,primaryLabel,"paper-draft-desk-active-review",enabled,icon="FileText",onClick=::primaryAction)
                        current.canStartNew->PaperPrimary(p,primaryLabel,"paper-draft-desk-new",enabled,icon="Plus",onClick=::primaryAction)
                        current.canResumeExplicit(choice?.source)->PaperPrimary(p,primaryLabel,"paper-draft-desk-resume",enabled,icon="Pencil",onClick=::primaryAction)
                        else->PaperPrimary(p,primaryLabel,"paper-draft-desk-review",enabled,icon="FileText",onClick=::primaryAction)
                    }}
                    if(!current.canStartNew){
                        PaperText("Resolve the existing recovery copy before creating another draft. Nothing will be overwritten.",p,12.5f,color=p.secondary,maxLines=5)
                        if(choice?.source==DraftDeskSource.Explicit&&!current.canResumeExplicit(choice.source)&&!ready.snapshot.needsAttention&&ready.snapshot.media.available()!=null)
                            PaperText("Review the interrupted media recovery first.",p,13f,color=p.action,maxLines=4)
                        if(current.canResumeExplicit(choice?.source)&&ready.snapshot.media.available()!=null)
                            PaperText("The matching media checkpoint is kept until the existing editor resolves it.",p,12.5f,color=p.secondary,maxLines=4)
                    }
                }else key(actionIncarnation){PaperPrimary(p,"Refresh","paper-draft-desk-retry",enabled,icon="RotateCcw"){m.refreshPaperDraftDesk(owner)}}
                if(activeNeedsReview&&choice!=null){
                    PaperRule(p)
                    PaperText("Interrupted editor recovery",p,15f,true)
                    if(journal!=null)PaperText(journal.record.draft.title.ifBlank{"Untitled draft"},p,13f,color=p.secondary,maxLines=3)
                    else PaperText("A separate recovery file needs attention. Existing copies are kept.",p,13f,color=p.destructive,maxLines=4)
                    key(actionIncarnation){PaperTextAction(p,"Review interrupted draft","paper-draft-desk-active-review",enabled){m.reviewActiveRecoveryFromDesk(owner,active)}}
                }
                key(actionIncarnation){PaperTextAction(p,"Configure widget","paper-draft-desk-config",enabled){m.openPaperDraftDeskConfig(owner)}}
                m.paperDraftDeskMessageFor(owner)?.let{message->
                    PaperText(message,p,13f,color=p.destructive,modifier=Modifier.testTag("paper-draft-desk-feedback"),maxLines=6)
                    if(ready!=null)key(actionIncarnation){PaperTextAction(p,"Reload recovery state","paper-draft-desk-review-current",enabled){m.reviewPaperDraftDeskRecovery(owner,ready,choice?.source)}}
                }
            }
            Spacer(Modifier.height(14.dp))
        }
    }
    if(config!=null)key(owner,config){PaperPopupTheme(p){
        AlertDialog(onDismissRequest={m.closePaperDraftDeskConfig(owner,config)},containerColor=p.surface,title={PaperText("Configure Draft widget",p,19f,true)},
            text={Column(verticalArrangement=Arrangement.spacedBy(12.dp)){
                PaperText("Artwork: Typewriter",p,14f,true)
                PaperText("The desk shows your actual local draft. Body text is hidden unless you turn on the preview.",p,13f,color=p.secondary,maxLines=7)
                val shown=m.paperDraftDeskShowPreview
                Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-draft-desk-privacy-toggle")
                    .toggleable(shown,role=Role.Switch){m.setPaperDraftDeskPreview(owner,config,shown,it)},
                    verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){
                    PaperText("Show body preview",p,14f,modifier=Modifier.weight(1f),maxLines=3)
                    Switch(checked=shown,onCheckedChange=null)
                }
            }},confirmButton={PaperTextAction(p,"Done","paper-draft-desk-config-done"){m.closePaperDraftDeskConfig(owner,config)}})
    }}
}
