package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** The Activity supplies a real permission request. Only a confirmed
 * reminder setup/retry invokes it; merely opening the Bell never does. */
internal val LocalPaperReminderPermission=staticCompositionLocalOf<(PaperReminder?)->Unit>{{}}
internal val LocalPaperReminderSettings=staticCompositionLocalOf<()->Unit>{{}}

private fun reminderDate(millis:Long):String=Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault())
    .format(DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM,FormatStyle.SHORT))
private fun reminderLocal(millis:Long)=Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault())
private val reminderTimeFormat=DateTimeFormatter.ofPattern("HH:mm",java.util.Locale.ROOT)

@Composable private fun PaperReminderPermissionInfo(p:GrapseePaperPalette,controller:PaperReminderController){
    if(controller.loaded&&!controller.allowed){
        val settings=LocalPaperReminderSettings.current
        PaperText("Notifications are off. The note can still be saved. Enable notifications to schedule or retry a reminder.",p,13f,color=p.secondary,maxLines=8)
        TextButton(onClick=settings,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-settings")){
            PaperText("Notification settings",p,13f,true,color=p.action)
        }
    }
}

@Composable private fun PaperReminderSetup(p:GrapseePaperPalette,controller:PaperReminderController,title:String,
    initial:PaperReminder?,draft:Boolean,enabled:Boolean=true,onDismiss:()->Unit,onConfirm:(Long,PaperReminder?)->Unit,onRemove:(()->Unit)?=null){
    val zone=ZoneId.systemDefault()
    val default=remember(initial?.id,initial?.generation,initial?.dueAtMillis,zone.id){
        Instant.ofEpochMilli(initial?.dueAtMillis?:System.currentTimeMillis()+60*60*1000L).atZone(zone)
    }
    val initialDate=default.toLocalDate().toString();val initialTime=default.toLocalTime().format(reminderTimeFormat)
    var date by rememberSaveable(initial?.id,initial?.generation,initial?.dueAtMillis,zone.id){mutableStateOf(initialDate)}
    var time by rememberSaveable(initial?.id,initial?.generation,initial?.dueAtMillis,zone.id){mutableStateOf(initialTime)}
    var validation by rememberSaveable{mutableStateOf(false)}
    fun selectedDue(now:Long):Long?=if(initial!=null&&date==initialDate&&time==initialTime)initial.dueAtMillis.takeIf{it>now}
        else paperReminderDue(date,time,zone,now)
    val due=selectedDue(System.currentTimeMillis())
    fun preset(minutes:Long){val whenDue=reminderLocal(System.currentTimeMillis()+minutes*60_000L);date=whenDue.toLocalDate().toString();time=whenDue.toLocalTime().format(reminderTimeFormat);validation=false}
    // Real Activity content rather than a second wrap-content Compose
    // Dialog. On native devices a focused 0×0 window after IME dismissal
    // hid the complete reminder form. The app owns this full-page route,
    // while genuine OS system bars and the IME remain native.
    BackHandler { if(!controller.busy)onDismiss() }
    PaperPopupTheme(p){PaperPortraitPage(p,"paper-reminder-setup"){
        PaperPageHeader(p,title,onDismiss,backEnabled=!controller.busy)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp,vertical=14.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=55.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                Box(Modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon("BellPlus",null,Modifier.size(25.dp),tint=p.action)}
                PaperText(if(draft)"The reminder will be scheduled only after this note is saved." else "Choose when Grapsee should remind you about this saved note.",p,14f,modifier=Modifier.weight(1f),maxLines=8)
            }
            initial?.let{PaperText("${it.status.displayLabel} · ${reminderDate(it.dueAtMillis)}",p,13f,color=p.action,maxLines=4)}
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                OutlinedButton(onClick={preset(15)},enabled=enabled&&!controller.busy,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-reminder-in-15")){Text("15 min")}
                OutlinedButton(onClick={preset(60)},enabled=enabled&&!controller.busy,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-reminder-in-hour")){Text("1 hour")}
            }
            OutlinedTextField(date,{date=it.take(10);validation=false},Modifier.fillMaxWidth().testTag("paper-reminder-date"),
                enabled=enabled&&!controller.busy,singleLine=true,label={Text("Date (YYYY-MM-DD)")},isError=validation&&due==null)
            OutlinedTextField(time,{time=it.take(5);validation=false},Modifier.fillMaxWidth().testTag("paper-reminder-time"),
                enabled=enabled&&!controller.busy,singleLine=true,label={Text("Time (24-hour HH:mm)")},isError=validation&&due==null)
            PaperText("Local time · ${zone.id}. Android may deliver a reminder later than the chosen time. Notifications are private and do not include note text.",p,12.3f,color=p.secondary,maxLines=8)
            if(validation&&due==null)PaperText("Choose a valid future date and time. Ambiguous or skipped local times are not accepted.",p,13f,color=p.destructive,maxLines=5)
            PaperReminderPermissionInfo(p,controller)
            controller.error?.let{
                PaperText(it,p,13f,color=p.destructive,maxLines=6)
                TextButton(onClick=controller::refresh,enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-refresh")){Text("Refresh reminder")}
            }
            if(onRemove!=null&&initial!=null)TextButton(onClick=onRemove,enabled=enabled&&!controller.busy,
                modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-remove")){PaperText("Remove reminder",p,13f,true,color=p.destructive)}
        }
        PaperRule(p)
        Row(Modifier.fillMaxWidth().heightIn(min=60.dp).padding(horizontal=22.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
            PaperTextAction(p,"Cancel","paper-reminder-dismiss",!controller.busy,onDismiss)
            Box(Modifier.weight(1f)){
                PaperPrimary(p,if(controller.busy)"Saving…"else if(draft)"Set reminder"else"Schedule","paper-reminder-confirm",enabled&&controller.loaded&&!controller.busy,"BellPlus"){
                    val actual=selectedDue(System.currentTimeMillis())
                    // The same exact displayed row is checked under the
                    // actual private reminder store's atomic CAS.
                    if(actual==null)validation=true else onConfirm(actual,initial)
                }
            }
        }
    }}

}

@Composable internal fun PaperDraftReminderDialog(p:GrapseePaperPalette,m:NotesModel,draftId:String,onDismiss:()->Unit){
    val controller=m.paperReminders
    val permission=LocalPaperReminderPermission.current
    val existing=controller.items.firstOrNull{it.draftId==draftId&&it.status==PaperReminderStatus.STAGED}
    LaunchedEffect(draftId){controller.refresh()}
    PaperReminderSetup(p,controller,"Note reminder",existing,true,
        enabled=m.draft?.draftId==draftId&&!m.busy&&!m.saveRequested&&!m.conflict,
        onDismiss=onDismiss,onConfirm={due,expected->
            if(m.draft?.draftId==draftId&&!m.busy&&!m.saveRequested&&!m.conflict){
                controller.stage(draftId,due,expected){
                    if(m.draft?.draftId==draftId){if(!controller.allowed)permission(null);onDismiss()}
                }
            }
        },onRemove={if(m.draft?.draftId==draftId&&existing!=null){controller.cancel(existing)}})
}

@Composable internal fun PaperReminderInbox(p:GrapseePaperPalette,m:NotesModel,onDismiss:()->Unit){
    val controller=m.paperReminders
    val permission=LocalPaperReminderPermission.current
    var choosing by rememberSaveable{mutableStateOf(false)}
    var editingNote by rememberSaveable{mutableStateOf<String?>(null)}
    val notes=m.notes
    val active=controller.items.filter{it.status!=PaperReminderStatus.CANCELED&&it.status!=PaperReminderStatus.STAGED}
    val selected=editingNote?.let{id->notes.firstOrNull{it.id==id}}
    LaunchedEffect(Unit){controller.refresh()}
    val inboxScroll=androidx.compose.foundation.lazy.rememberLazyListState()
    val notePickerScroll=androidx.compose.foundation.lazy.rememberLazyListState()
    BackHandler{if(!controller.busy){if(choosing){choosing=false;editingNote=null}else onDismiss()}}
    if(selected!=null){
        val existing=active.firstOrNull{it.noteId==selected.id}
        PaperReminderSetup(p,controller,"Reminder for ${selected.displayTitle}",existing,false,
            enabled=m.readable&&!m.busy,onDismiss={editingNote=null;choosing=false},onConfirm={due,expected->
                if(m.readable&&!m.busy&&m.notes.any{it.id==selected.id})controller.schedule(selected.id,due,expected){result->
                    if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED})
                    editingNote=null;choosing=false
                }
            })
    }else PaperPopupTheme(p){PaperPortraitPage(p,"paper-reminder-inbox"){
        PaperPageHeader(p,if(choosing)"Choose a note"else"Notifications",{if(choosing){choosing=false;editingNote=null}else onDismiss()},backEnabled=!controller.busy)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp).testTag("paper-reminder-list"),
            state=if(choosing)notePickerScroll else inboxScroll,verticalArrangement=Arrangement.spacedBy(10.dp)){
                if(choosing){
                    if(notes.isEmpty())item{PaperText("Save a note first to set its reminder.",p,14f,maxLines=4)}
                    items(notes,key={"note-${it.id}"}){note->
                        OutlinedButton(onClick={editingNote=note.id},enabled=m.readable&&!m.busy&&!controller.busy,
                            modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-reminder-select-${note.id}")){
                            GrapseePaperIcon("FileText",null,Modifier.size(17.dp),tint=p.action);Spacer(Modifier.width(8.dp));PaperText(note.displayTitle,p,13f,maxLines=3)
                        }
                    }
                }else{
                    if(!controller.loaded)item{PaperText(if(controller.busy)"Opening reminders…"else"Reminders could not be loaded.",p,14f,maxLines=3)}
                    else if(active.isEmpty())item{PaperText("No note reminders yet.",p,14f,maxLines=3)}
                    item{Column{PaperReminderPermissionInfo(p,controller)}}
                    items(active,key={"active-${it.id}"}){r->
                        val note=notes.firstOrNull{it.id==r.noteId}
                        Column(Modifier.fillMaxWidth().testTag("paper-reminder-${r.id}"),verticalArrangement=Arrangement.spacedBy(3.dp)){
                            PaperText(note?.displayTitle?:"Saved note",p,15f,true,maxLines=3)
                            PaperText(reminderDate(r.dueAtMillis),p,13f,maxLines=2)
                            val status=when{
                                r.status==PaperReminderStatus.DELIVERED&&r.acknowledged->r.status.displayLabel+" · Read"
                                r.status==PaperReminderStatus.SCHEDULED&&r.dueAtMillis<=System.currentTimeMillis()->"Scheduled · delivery not confirmed"
                                else->r.status.displayLabel
                            }
                            PaperText(status,p,12.8f,color=p.action,maxLines=3)
                            r.failure?.let{PaperText(it,p,12.8f,color=p.destructive,maxLines=5)}
                            if(note!=null){
                                TextButton(onClick={if(m.openPaperReminderNote(note.id,r.id,r.receiptGeneration()))onDismiss()},enabled=m.readable&&!m.busy&&!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-open-${r.id}")){Text("Open note")}
                                TextButton(onClick={editingNote=note.id},enabled=m.readable&&!m.busy&&!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-change-${r.id}")){Text("Change time")}
                            }
                            if(r.status==PaperReminderStatus.FAILED&&r.dueAtMillis>System.currentTimeMillis()&&note!=null){
                                TextButton(onClick={controller.retry(r){result->if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED})}},enabled=!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-retry-${r.id}")){Text("Retry")}
                            }
                            TextButton(onClick={controller.cancel(r)},enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-cancel-${r.id}")){
                                PaperText("Cancel reminder",p,13f,true,color=p.destructive)
                            }
                            HorizontalDivider(color=p.divider)
                        }
                    }
                    // A staged intention without a currently open/recoverable
                    // draft has no alarm; it can be explicitly cleared here.
                    items(controller.items.filter{it.status==PaperReminderStatus.STAGED},key={"staged-${it.id}"}){r->
                        Column(Modifier.fillMaxWidth().testTag("paper-reminder-${r.id}"),verticalArrangement=Arrangement.spacedBy(3.dp)){
                            PaperText("Draft reminder · ${reminderDate(r.dueAtMillis)}",p,13f,true,maxLines=3)
                            PaperText("Not scheduled until the note is saved.",p,12.8f,color=p.secondary,maxLines=3)
                            TextButton(onClick={controller.cancel(r)},enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-cancel-${r.id}")){Text("Remove draft reminder")}
                        }
                    }
                }
                controller.error?.let{failure->item{Column{
                    PaperText(failure,p,13f,color=p.destructive,maxLines=6)
                    TextButton(onClick=controller::refresh,enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-refresh")){Text("Refresh reminders")}
                }}}
        }
        PaperRule(p)
        Row(Modifier.fillMaxWidth().heightIn(min=60.dp).padding(horizontal=22.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
            PaperTextAction(p,"Close","paper-reminder-inbox-close",!controller.busy,onDismiss)
            Box(Modifier.weight(1f)){
                if(!choosing)PaperPrimary(p,"New reminder","paper-reminder-new",m.readable&&!m.busy&&controller.loaded&&!controller.busy,"BellPlus"){choosing=true}
                else PaperPrimary(p,"Back","paper-reminder-choose-back",!controller.busy,"ChevronLeft"){choosing=false;editingNote=null}
            }
        }
    }}
}

/** Saved-note entry uses the same actual scheduler and exact displayed
 * reminder identity as Notifications. */
@Composable internal fun PaperSavedReminderDialog(p:GrapseePaperPalette,m:NotesModel,noteId:String,onDismiss:()->Unit){
    val controller=m.paperReminders;val permission=LocalPaperReminderPermission.current
    val note=m.notes.firstOrNull{it.id==noteId}?:return
    val existing=controller.items.firstOrNull{it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}
    LaunchedEffect(noteId){controller.refresh()}
    PaperReminderSetup(p,controller,"Reminder for ${note.displayTitle}",existing,false,enabled=m.readable&&!m.busy,onDismiss=onDismiss,onConfirm={due,expected->
        if(m.readable&&!m.busy&&m.notes.any{it.id==noteId})controller.schedule(noteId,due,expected){result->
            if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED});onDismiss()
        }
    },onRemove={existing?.let{controller.cancel(it)}})
}
