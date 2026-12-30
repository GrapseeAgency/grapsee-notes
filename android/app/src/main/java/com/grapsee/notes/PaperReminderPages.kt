package com.grapsee.notes

import android.app.TimePickerDialog
import androidx.compose.foundation.Image
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.util.Locale

private val reminderClock=DateTimeFormatter.ofPattern("HH:mm",Locale.ROOT)
private fun reminderDateTime(value:Long)=Instant.ofEpochMilli(value).atZone(ZoneId.systemDefault())
private fun reminderDateLabel(value:Long,zoneId:String?=null)=Instant.ofEpochMilli(value).atZone(zoneId?.let{runCatching{ZoneId.of(it)}.getOrNull()}?:ZoneId.systemDefault()).format(DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM,FormatStyle.SHORT))
@Composable internal fun PaperNotificationsPage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val controller=m.paperReminders;val permission=LocalPaperReminderPermission.current;val settings=LocalPaperReminderSettings.current
    var choosing by rememberSaveable{mutableStateOf(false)};var inboxOptions by rememberSaveable{mutableStateOf(false)};var snooze by remember{mutableStateOf<PaperReminder?>(null)}
    LaunchedEffect(Unit){controller.refresh()}
    val active=controller.items.filter{it.status!=PaperReminderStatus.CANCELED&&it.status!=PaperReminderStatus.STAGED}.sortedByDescending{it.dueAtMillis}
    val today=LocalDate.now();val groups=active.groupBy{val date=reminderDateTime(it.lastDeliveredAtMillis?:it.nextDueAtMillis?:it.dueAtMillis).toLocalDate();when(date){today->"Today";today.minusDays(1)->"Yesterday";else->if(date>today)"Upcoming"else"Earlier"}}
    PaperPortraitPage(p,"paper-reminder-inbox",receiptInTabs=true){
        PaperPageHeader(p,"Notifications",onBack){Box{
            PaperIconButton("Settings2","Notification options",p,Modifier.testTag("paper-reminder-inbox-options"),enabled=!controller.busy){inboxOptions=true}
            PaperDropdownMenu(p,inboxOptions,{inboxOptions=false}){
                DropdownMenuItem(text={Text("New reminder")},leadingIcon={GrapseePaperIcon("BellPlus",null,tint=p.action)},modifier=Modifier.testTag("paper-reminder-new"),enabled=m.readable&&!m.busy&&controller.loaded&&!controller.busy,onClick={inboxOptions=false;choosing=true})
                DropdownMenuItem(text={Text("Notification settings")},leadingIcon={GrapseePaperIcon("Settings2",null,tint=p.text)},onClick={inboxOptions=false;settings()})
            }
        }}
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal=22.dp)){
            item("hero"){PaperManagementHero(p,"Updates","${controller.unreadCount} unread",R.drawable.paper_k7);if(controller.loaded&&!controller.allowed){PaperText("Notifications are off. Saved reminder choices remain on this device.",p,13f,color=p.secondary);PaperTextAction(p,"Notification settings","paper-reminder-settings",onClick=settings)};PaperRule(p)}
            listOf("Today","Upcoming","Yesterday","Earlier").forEach{label->val group=groups[label].orEmpty();if(group.isNotEmpty()||label=="Today"){
                item("heading-$label"){Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
                    PaperText(label,p,18f,true,Modifier.weight(1f));if(label=="Today")PaperTextAction(p,"Mark all read","paper-notifications-mark-all",controller.unreadCount>0&&!controller.busy){controller.items.filter{it.hasUnread}.forEach{controller.acknowledge(it.id,it.receiptGeneration())}}
                }}
                items(group,key={it.id}){r->
                    val note=m.notes.firstOrNull{it.id==r.noteId};val status=when{r.status==PaperReminderStatus.SCHEDULED&&r.triggerAtMillis<=System.currentTimeMillis()->"Scheduled · delivery not confirmed";r.status==PaperReminderStatus.DELIVERED&&r.acknowledged->"Delivered · Read";else->r.status.displayLabel}
                    Row(Modifier.fillMaxWidth().testTag("paper-reminder-${r.id}").padding(vertical=10.dp),horizontalArrangement=Arrangement.spacedBy(14.dp)){
                        Box(Modifier.size(44.dp).clip(RoundedCornerShape(13.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon("Bell",null,Modifier.size(22.dp),tint=p.action)}
                        Column(Modifier.weight(1f)){
                            Row(verticalAlignment=Alignment.CenterVertically){PaperText(note?.displayTitle?:"Saved note",p,15f,true,Modifier.weight(1f),maxLines=3);if(r.hasUnread)Box(Modifier.size(8.dp).clip(CircleShape).background(p.action))}
                            PaperText(status,p,13f,color=p.secondary,maxLines=3);val latest=r.lastDeliveredAtMillis
                            PaperText(if(latest!=null)"Delivered "+reminderDateLabel(latest,r.zoneId)else reminderDateLabel(r.nextDueAtMillis?:r.dueAtMillis,r.zoneId),p,12f,color=p.secondary)
                            if(r.repeatMode!=PaperReminderRepeat.ONCE&&r.nextDueAtMillis!=null)PaperText("Next · "+reminderDateLabel(r.nextDueAtMillis!!,r.zoneId)+" · "+r.repeatMode.name.lowercase(),p,12f,color=p.secondary)
                            r.snoozedUntilMillis?.let{PaperText((when(r.snoozeStatus){PaperReminderStatus.SCHEDULED->"Snoozed until ";PaperReminderStatus.FAILED->"Snooze not scheduled · ";PaperReminderStatus.PENDING->"Snooze pending · ";else->"Snooze · "})+reminderDateLabel(it,r.zoneId),p,12f,color=if(r.snoozeStatus==PaperReminderStatus.FAILED)p.destructive else p.action)}
                            r.failure?.let{PaperText(it,p,12.5f,color=p.destructive,maxLines=5)}
                            if(note!=null)Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                                PaperTextAction(p,"Open note","paper-reminder-open-${r.id}",m.readable&&!m.busy&&!controller.busy){m.openPaperReminderNote(note.id,r.id,r.receiptGeneration())}
                                val canSnooze=r.status==PaperReminderStatus.DELIVERED||r.lastDeliveredAtMillis!=null
                                PaperTextAction(p,if(canSnooze)"Snooze"else"Change time","paper-reminder-change-${r.id}",!m.busy&&!controller.busy){if(canSnooze)snooze=r else onNavigate(ExpandedDestination.Reminder(note.id))}
                            }
                            if(note!=null&&(r.status==PaperReminderStatus.DELIVERED||r.lastDeliveredAtMillis!=null))PaperTextAction(p,"Change time","paper-reminder-edit-${r.id}",!controller.busy&&!m.busy){onNavigate(ExpandedDestination.Reminder(note.id))}
                            if(r.status==PaperReminderStatus.FAILED&&r.triggerAtMillis>System.currentTimeMillis())PaperTextAction(p,"Retry","paper-reminder-retry-${r.id}",!controller.busy){controller.retry(r){result->if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED})}}
                            PaperTextAction(p,"Cancel reminder","paper-reminder-cancel-${r.id}",!controller.busy){controller.cancel(r)}
                        }
                    };PaperRule(p,Modifier.padding(start=58.dp))
                }
            }}
            if(controller.loaded&&active.isEmpty())item("empty"){PaperText("No reminders yet. Choose a note to set one.",p,14f,color=p.secondary)}
            if(!controller.loaded)item("loading"){PaperText("Opening local reminders…",p,14f,color=p.secondary)}
            items(controller.items.filter{it.status==PaperReminderStatus.STAGED},key={"draft-"+it.id}){r->Column(Modifier.fillMaxWidth().testTag("paper-reminder-${r.id}")){PaperText("Draft reminder",p,14.8f,true);PaperText("Not scheduled until this draft is saved · "+reminderDateLabel(r.dueAtMillis),p,12.5f,color=p.secondary,maxLines=4);PaperTextAction(p,"Remove draft reminder","paper-reminder-cancel-${r.id}",!controller.busy){controller.cancel(r)}}}
            controller.error?.let{message->item("error"){PaperText(message,p,13f,color=p.destructive);PaperTextAction(p,"Refresh reminders","paper-reminder-refresh",!controller.busy,controller::refresh)}}
        }
        PaperTabs(m,p,"notes",{m.open(null)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    if(choosing)PaperPopupTheme(p){AlertDialog(onDismissRequest={choosing=false},title={Text("Choose a note")},text={LazyColumn(Modifier.heightIn(max=430.dp)){
        items(m.notes,key={it.id}){n->PaperLibrarySettingsRow(p,n.displayTitle,"FileText",tag="paper-reminder-select-${n.id}"){choosing=false;onNavigate(ExpandedDestination.Reminder(n.id))}}
    }},confirmButton={TextButton(onClick={choosing=false}){Text("Cancel")}})}
    snooze?.let{r->PaperPopupTheme(p){AlertDialog(onDismissRequest={snooze=null},title={Text("Snooze reminder")},text={Column{
        controller.error?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)}
        listOf(15L,60L,24L*60L).forEach{minutes->PaperTextAction(p,when(minutes){15L->"15 minutes";60L->"1 hour";else->"Tomorrow"},"paper-snooze-$minutes",!controller.busy){
            if(r.noteId!=null)controller.snooze(r,System.currentTimeMillis()+minutes*60_000){result->if(!controller.allowed)permission(null);snooze=null}
        }}
    }},confirmButton={TextButton(onClick={snooze=null}){Text("Cancel")}})}}
}
/** The actual ISO Monday-first calendar includes real adjacent dates,
 * completing its leading and trailing weeks rather than blank placeholders. */
internal fun paperReminderCalendarDays(month:YearMonth):List<LocalDate>{
    val first=month.atDay(1)
    val offset=first.dayOfWeek.value-1
    val count=(offset+month.lengthOfMonth()+6)/7*7
    val start=first.minusDays(offset.toLong())
    return List(count){start.plusDays(it.toLong())}
}
internal fun paperReminderCalendarLabel(date:LocalDate,locale:Locale):String=
    date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).withLocale(locale))

@Composable private fun PaperReminderCalendar(p:GrapseePaperPalette,selected:LocalDate,onSelect:(LocalDate)->Unit,enabled:Boolean,zone:ZoneId){
    var month by rememberSaveable(selected.toString()){mutableStateOf(YearMonth.from(selected).toString())};val actual=YearMonth.parse(month)
    val days=remember(actual){paperReminderCalendarDays(actual)}
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        PaperText(actual.month.getDisplayName(TextStyle.FULL,Locale.getDefault())+" "+actual.year,p,17f,true,Modifier.weight(1f),maxLines=2)
        PaperIconButton("ChevronLeft","Previous month",p,Modifier.testTag("paper-reminder-month-prev"),enabled=enabled){month=actual.minusMonths(1).toString()}
        PaperIconButton("ChevronRight","Next month",p,Modifier.testTag("paper-reminder-month-next"),enabled=enabled){month=actual.plusMonths(1).toString()}
    }
    BoxWithConstraints(Modifier.fillMaxWidth()){
        val calendarWidth=maxOf(maxWidth,336.dp)
        Column(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())){
            Row(Modifier.width(calendarWidth)){
                DayOfWeek.entries.forEach{day->Box(Modifier.weight(1f).height(34.dp),contentAlignment=Alignment.Center){
                    PaperText(day.getDisplayName(TextStyle.SHORT,Locale.getDefault()),p,11.5f,color=p.secondary,maxLines=1)
                }}
            }
            val today=paperReminderCalendarToday(System.currentTimeMillis(),zone)
            days.chunked(7).forEach{week->Row(Modifier.width(calendarWidth)){
                week.forEach{date->
                    val picked=date==selected;val adjacent=YearMonth.from(date)!=actual
                    Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("paper-reminder-day-$date").semantics{
                        this.selected=picked;contentDescription=paperReminderCalendarLabel(date,Locale.getDefault())
                    }.clickable(enabled=enabled&&!date.isBefore(today),role=Role.Button){onSelect(date)},contentAlignment=Alignment.Center){
                        Box(Modifier.size(36.dp).clip(CircleShape).then(if(picked)Modifier.background(p.primaryFill)else Modifier),contentAlignment=Alignment.Center){
                            PaperText(date.dayOfMonth.toString(),p,14f,picked,color=if(picked)p.onPrimary else if(adjacent||date.isBefore(today))p.muted else p.text)
                        }
                    }
                }
            }}
        }
    }
}
@Composable private fun PaperReminderFullForm(p:GrapseePaperPalette,m:NotesModel,note:Note?,draft:Draft?,onClose:()->Unit){
    val controller=m.paperReminders;val permission=LocalPaperReminderPermission.current;val context=LocalContext.current
    BackHandler{if(!controller.busy)onClose()}
    val staged=controller.items.firstOrNull{draft!=null&&it.draftId==draft.draftId&&it.status==PaperReminderStatus.STAGED}
    val alreadySaved=controller.items.firstOrNull{it.noteId==(note?.id?:draft?.original?.id)&&(note!=null||draft?.original!=null)&&it.status!=PaperReminderStatus.CANCELED&&it.status!=PaperReminderStatus.STAGED}
    val existing=staged?:alreadySaved
    LaunchedEffect(note?.id,draft?.draftId){controller.refresh()}
    val zone=remember(existing?.id,existing?.generation){existing?.zoneId?.let{runCatching{ZoneId.of(it)}.getOrNull()}?:ZoneId.systemDefault()}
    val original=remember(existing?.id,existing?.generation,zone.id){Instant.ofEpochMilli(existing?.nextDueAtMillis?:existing?.dueAtMillis?:System.currentTimeMillis()+3600_000).atZone(zone)}
    var repeat by rememberSaveable(existing?.id,existing?.generation){mutableStateOf(existing?.repeatMode?.name?:PaperReminderRepeat.ONCE.name)}
    var alert by rememberSaveable(existing?.id,existing?.generation){mutableIntStateOf(existing?.alertMinutes?:0)}
    var repeatPicker by rememberSaveable{mutableStateOf(false)};var alertPicker by rememberSaveable{mutableStateOf(false)}
    val selectedRepeat=PaperReminderRepeat.valueOf(repeat)
    var date by rememberSaveable(existing?.id,existing?.generation){mutableStateOf(original.toLocalDate().toString())}
    var time by rememberSaveable(existing?.id,existing?.generation){mutableStateOf(original.toLocalTime().format(reminderClock))}
    var validation by rememberSaveable{mutableStateOf(false)};var manual by rememberSaveable{mutableStateOf(false)}
    val parsedDate=runCatching{LocalDate.parse(date)}.getOrNull()?:original.toLocalDate()
    val enabled=m.readable&&!m.busy&&!controller.busy&&controller.loaded&&(draft==null||m.draft?.draftId==draft.draftId&&!m.saveRequested)
    fun due():Long? {
        val unchanged=existing!=null&&date==original.toLocalDate().toString()&&time==original.toLocalTime().format(reminderClock)&&selectedRepeat==existing.repeatMode&&alert==existing.alertMinutes
        if(unchanged)return existing!!.dueAtMillis.takeIf{existing.repeatMode!=PaperReminderRepeat.ONCE||existing.triggerAtMillis>System.currentTimeMillis()}
        val now=System.currentTimeMillis()
        return paperReminderDue(date,time,zone,now)?.takeIf{it-alert*60_000L>now}
    }
    fun confirm(){
        if(!enabled)return
        val whenDue=due();if(whenDue==null){validation=true;return}
        if(draft!=null&&staged==null&&alreadySaved!=null&&whenDue==alreadySaved.dueAtMillis&&selectedRepeat==alreadySaved.repeatMode&&alert==alreadySaved.alertMinutes){onClose();return}
        if(draft!=null)controller.stage(draft.draftId,whenDue,staged,selectedRepeat,alert,zone.id){if(m.draft?.draftId==draft.draftId){if(!controller.allowed)permission(null);onClose()}}
        else if(note!=null&&m.notes.any{it.id==note.id})controller.schedule(note.id,whenDue,existing,selectedRepeat,alert,zone.id){result->if(!controller.allowed)permission(result.takeIf{it.status==PaperReminderStatus.FAILED});onClose()}
    }
    PaperPortraitPage(p,"paper-reminder-setup"){
        PaperPageHeader(p,"Reminder",onClose,backEnabled=!controller.busy){PaperTextAction(p,if(controller.busy)"Saving…"else if(note!=null)"Save"else"Done","paper-reminder-confirm",enabled,::confirm)}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=75.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){if(note!=null)PaperNoteArt(note,p.dark,p,Modifier.size(54.dp,48.dp),false)else Box(Modifier.size(54.dp,48.dp).clip(RoundedCornerShape(8.dp)).background(p.tint),contentAlignment=Alignment.Center){GrapseePaperIcon("FileText",null,Modifier.size(24.dp),tint=p.action)}
                Column(Modifier.weight(1f)){PaperText(note?.displayTitle?:draft?.title?.ifBlank{"Untitled note"}?:"Note",p,15f,true,maxLines=3);PaperText(if(draft!=null&&alreadySaved!=null&&staged==null)"Existing saved reminder"else if(draft!=null)"Schedule after saving"else"Local note reminder",p,12.5f,color=p.secondary)}
            }
            Spacer(Modifier.height(18.dp));PaperRule(p);PaperReminderCalendar(p,parsedDate,{date=it.toString();validation=false},enabled,zone)
            Spacer(Modifier.height(16.dp));PaperRule(p)
            PaperLibrarySettingsRow(p,"Time","Clock3",time,"paper-reminder-time-picker",enabled){val t=runCatching{LocalTime.parse(time)}.getOrDefault(LocalTime.NOON);TimePickerDialog(context,{_,hour,min->time=LocalTime.of(hour,min).format(reminderClock);validation=false},t.hour,t.minute,true).show()}
            PaperLibrarySettingsRow(p,"Repeat","Repeat",when(selectedRepeat){PaperReminderRepeat.ONCE->"Does not repeat";PaperReminderRepeat.DAILY->"Daily";PaperReminderRepeat.WEEKLY->"Weekly"},"paper-reminder-repeat",enabled){repeatPicker=true}
            PaperLibrarySettingsRow(p,"Alert","Bell",if(alert==0)"At time of event"else if(alert==60)"1 hour before"else"$alert minutes before","paper-reminder-alert",enabled){alertPicker=true}
            if(manual){PaperText("Enter an exact local date and time below. Repeating reminders keep the chosen wall-clock time in the displayed timezone.",p,13f,color=p.secondary)
                OutlinedTextField(date,{date=it.take(10);validation=false},Modifier.fillMaxWidth().testTag("paper-reminder-date"),label={Text("Date (YYYY-MM-DD)")},singleLine=true,enabled=enabled)
                OutlinedTextField(time,{time=it.take(5);validation=false},Modifier.fillMaxWidth().testTag("paper-reminder-time"),label={Text("Time (HH:mm)")},singleLine=true,enabled=enabled)
            }else PaperTextAction(p,"Enter exact date and time","paper-reminder-manual",enabled){manual=true}
            PaperText("Local time · ${zone.id}. Android may deliver a reminder later. Notifications are private.",p,12.2f,color=p.secondary,maxLines=5)
            if(validation)PaperText("Choose a valid future alert time. A skipped or ambiguous local time cannot be used.",p,13f,color=p.destructive,maxLines=4)
            if(!controller.allowed&&controller.loaded)PaperText("Notifications are disabled. Your confirmed choice will still be retained; scheduling can be retried explicitly.",p,13f,color=p.secondary,maxLines=5)
            controller.error?.let{PaperText(it,p,13f,color=p.destructive);PaperTextAction(p,"Refresh reminders","paper-reminder-refresh",!controller.busy,controller::refresh)}
            if(staged!=null||draft==null&&existing!=null)Box(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-reminder-remove").clickable(enabled=enabled){(staged?:existing)?.let{controller.cancel(it)}},contentAlignment=Alignment.Center){PaperText("Remove reminder",p,14f,true,color=p.destructive)}
        }
    }
    if(repeatPicker)PaperPopupTheme(p){AlertDialog(onDismissRequest={repeatPicker=false},title={Text("Repeat reminder")},text={Column{PaperReminderRepeat.entries.forEach{value->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-reminder-repeat-${value.name.lowercase()}").clickable(enabled=enabled){repeat=value.name;validation=false;repeatPicker=false},verticalAlignment=Alignment.CenterVertically){RadioButton(selectedRepeat==value,onClick=null);Text(when(value){PaperReminderRepeat.ONCE->"Does not repeat";PaperReminderRepeat.DAILY->"Daily";PaperReminderRepeat.WEEKLY->"Weekly"})}}}},confirmButton={TextButton(onClick={repeatPicker=false}){Text("Cancel")}})}
    if(alertPicker)PaperPopupTheme(p){AlertDialog(onDismissRequest={alertPicker=false},title={Text("Alert time")},text={Column{listOf(0,5,15,60).forEach{minutes->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-reminder-alert-$minutes").clickable(enabled=enabled){alert=minutes;validation=false;alertPicker=false},verticalAlignment=Alignment.CenterVertically){RadioButton(alert==minutes,onClick=null);Text(if(minutes==0)"At time of event"else if(minutes==60)"1 hour before"else"$minutes minutes before")}}}},confirmButton={TextButton(onClick={alertPicker=false}){Text("Cancel")}})}

}
@Composable internal fun PaperDraftReminderFullPage(p:GrapseePaperPalette,m:NotesModel,draftId:String,onClose:()->Unit){
    val d=m.draft?.takeIf{it.draftId==draftId}?:return
    PaperReminderFullForm(p,m,null,d,onClose)
}
@Composable internal fun PaperSavedReminderPage(p:GrapseePaperPalette,m:NotesModel,noteId:String,onClose:()->Unit){
    val note=m.notes.firstOrNull{it.id==noteId}
    if(note!=null)PaperReminderFullForm(p,m,note,null,onClose)
    else PaperPortraitPage(p,"paper-reminder-setup"){PaperPageHeader(p,"Reminder",onClose);PaperText("Note unavailable.",p,14f)}
}
