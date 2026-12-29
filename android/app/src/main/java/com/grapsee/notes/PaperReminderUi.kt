package com.grapsee.notes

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
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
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
    PaperPopupTheme(p){
        // The native default Material alert measured 0×0 after the
        // editor's actual IME dismissal. Use the same explicitly bounded,
        // nonzero native dialog shell as the production editor's other
        // overlays, with scrolling content and an independent live footer.
        Dialog(onDismissRequest={if(!controller.busy)onDismiss()},properties=DialogProperties(usePlatformDefaultWidth=false)){
            BoxWithConstraints(Modifier.fillMaxWidth(.92f).widthIn(max=460.dp)){
                val panelHeight=minOf(maxHeight*.90f,580.dp)
                Column(Modifier.fillMaxWidth().heightIn(min=minOf(220.dp,panelHeight),max=panelHeight)
                    .clip(RoundedCornerShape(22.dp)).background(p.surface).border(.7.dp,p.divider,RoundedCornerShape(22.dp))
                    .padding(18.dp).testTag("paper-reminder-setup")){
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                        GrapseePaperIcon("BellPlus",null,Modifier.size(25.dp),tint=p.action)
                        PaperText(title,p,20f,true,Modifier.weight(1f),maxLines=3)
                    }
                    Column(Modifier.fillMaxWidth().weight(1f,fill=false).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(8.dp)){
                PaperText(if(draft)"The reminder will be scheduled only after this note is saved." else "Choose when Grapsee should remind you about this saved note.",p,14f,maxLines=6)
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
                    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.End){
                        TextButton(onClick=onDismiss,enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-dismiss")){Text("Cancel")}
                        TextButton(enabled=enabled&&controller.loaded&&!controller.busy,onClick={
                            val actual=selectedDue(System.currentTimeMillis())
                // Pass the same exact visible row that supplied the fields.
                // The service atomically rejects a stale ID/generation or an
                // unexpected row that appeared after this confirmation UI.
                if(actual==null)validation=true else onConfirm(actual,initial)

                        },modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-confirm")){
                            PaperText(if(controller.busy)"Saving…"else if(draft)"Set reminder"else"Schedule",p,14f,true,color=p.action)
                        }
                    }
                }
            }
        }
    }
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
        },onRemove={if(m.draft?.draftId==draftId&&existing!=null){controller.cancel(existing.id)}})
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
    if(selected!=null){
        val existing=active.firstOrNull{it.noteId==selected.id}
        PaperReminderSetup(p,controller,"Reminder for ${selected.displayTitle}",existing,false,
            enabled=m.readable&&!m.busy,onDismiss={editingNote=null;choosing=false},onConfirm={due,expected->
                if(m.readable&&!m.busy&&m.notes.any{it.id==selected.id})controller.schedule(selected.id,due,expected){result->
                    if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED})
                    editingNote=null;choosing=false
                }
            })
    }else PaperPopupTheme(p){
        AlertDialog(onDismissRequest={if(!controller.busy)onDismiss()},modifier=Modifier.testTag("paper-reminder-inbox"),containerColor=p.surface,
            title={Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                GrapseePaperIcon("Bell","Notifications",Modifier.size(26.dp),tint=p.action)
                PaperText(if(choosing)"Choose a note"else"Notifications",p,20f,true,maxLines=2)
            }},text={LazyColumn(Modifier.heightIn(max=460.dp).testTag("paper-reminder-list"),verticalArrangement=Arrangement.spacedBy(10.dp)){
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
                                TextButton(onClick={if(m.openPaperReminderNote(note.id,r.id))onDismiss()},enabled=m.readable&&!m.busy&&!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-open-${r.id}")){Text("Open note")}
                                TextButton(onClick={editingNote=note.id},enabled=m.readable&&!m.busy&&!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-change-${r.id}")){Text("Change time")}
                            }
                            if(r.status==PaperReminderStatus.FAILED&&r.dueAtMillis>System.currentTimeMillis()&&note!=null){
                                TextButton(onClick={controller.retry(r){result->if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED})}},enabled=!controller.busy,
                                    modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-retry-${r.id}")){Text("Retry")}
                            }
                            TextButton(onClick={controller.cancel(r.id)},enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-cancel-${r.id}")){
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
                            TextButton(onClick={controller.cancel(r.id)},enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-cancel-${r.id}")){Text("Remove draft reminder")}
                        }
                    }
                }
                controller.error?.let{failure->item{Column{
                    PaperText(failure,p,13f,color=p.destructive,maxLines=6)
                    TextButton(onClick=controller::refresh,enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-refresh")){Text("Refresh reminders")}
                }}}
            }},confirmButton={if(!choosing)TextButton(onClick={choosing=true},enabled=m.readable&&!m.busy&&controller.loaded&&!controller.busy,
                modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-new")){Text("New reminder")}
                else TextButton(onClick={choosing=false},enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp)){Text("Back")}},
            dismissButton={TextButton(onClick=onDismiss,enabled=!controller.busy,modifier=Modifier.heightIn(min=48.dp).testTag("paper-reminder-inbox-close")){Text("Close")}})
    }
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
    },onRemove={existing?.let{controller.cancel(it.id)}})
}
