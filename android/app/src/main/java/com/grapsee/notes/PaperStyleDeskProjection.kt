package com.grapsee.notes
import java.time.*
import java.time.temporal.ChronoUnit

internal data class PaperDeskConfig(val noteId:String?=null,val folderId:String?=null,val targetDay:LocalDate?=null,val focusUntil:Instant?=null,val revealTitle:Boolean=false)
internal data class PaperDeskAction(val kind:String,val owner:String?=null)
internal data class PaperDeskCard(val heading:String,val metric:String,val detail:String,val action:PaperDeskAction)
/** Input is the real private notebook plus actual reminder store; null means unreadable, never substitutes an empty successful read. On tap recompute and compare action and exact source identity. */
internal fun paperStyleDesk(row:PaperStyleRow,book:NotebookSnapshot?,reminders:List<PaperReminder>?,cfg:PaperDeskConfig,now:Instant,zone:ZoneId):PaperDeskCard?{
 if(row.role!="widget")return null
 fun card(metric:String,detail:String,kind:String,owner:String?=null)=PaperDeskCard(row.category,metric,detail,PaperDeskAction(kind,owner))
 val day=now.atZone(zone).toLocalDate()
 fun date(ms:Long)=Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()
 fun days(n:Long)=if(n==1L)"day" else "days"
 fun note(n:Note)=card(if(cfg.revealTitle)n.displayTitle else "Open note","Saved on this device","note",n.id)
 fun missing(kind:String)="Choose a $kind"
 val current=book?.notes?.filter{!it.archived}
 val chosen=current?.firstOrNull{it.id==cfg.noteId}
 fun inaccessible()=card("Unavailable","Notebook could not be read","retry")
 return when(row.purpose){
 "today-notes-and-due-reminders"->{if(current==null)inaccessible()else{val n=current.count{date(it.updated)==day};val owners=current.mapTo(hashSetOf()){it.id}
    val due=reminders?.count{it.noteId in owners&&it.status==PaperReminderStatus.SCHEDULED&&date(it.nextDueAtMillis?:it.dueAtMillis)==day}
    card("$n updated",due?.let{"$it reminders due today"}?:"Reminders unavailable","recent-notes")}}
 "draft-open-or-create"->card("Draft desk","Resume or start a private draft","draft-desk")
 "open-real-checklist"->{if(current==null)inaccessible()else{val n=chosen?.takeIf{it.checklist};if(n!=null)note(n)else card(missing("checklist"),"Only active checklists","choose-checklist")}}
 "actual-local-month-and-dated-notes"->{if(current==null)inaccessible()else {val count=current.count{it.checklistDueAt?.let{d->date(d)==day}==true};card(day.toString(),"$count dated checklists today","dated-checklists")}}
 "user-selected-reading-note","user-selected-habit-tracker","user-created-journal-entry","user-authored-daily-note"->{if(current==null)inaccessible()else chosen?.let(::note)?:card(missing("note"),"No note selected","choose-note")}
 "user-configured-local-focus-session"->{val until=cfg.focusUntil;when{until==null->card("Set duration","No focus session","configure-focus");!until.isAfter(now)->card("Finished","Session ended","configure-focus");else->{val s=Duration.between(now,until).seconds;card("%d:%02d".format(java.util.Locale.ROOT,s/60,s%60),"Time remaining","configure-focus")}}}
 "actual-local-reminders"->{if(current==null||reminders==null)card("Unavailable","Reminders could not be read","retry")else {val ids=current.mapTo(hashSetOf()){it.id};val active=reminders.filter{it.noteId in ids&&it.status==PaperReminderStatus.SCHEDULED};card("${active.size} scheduled","On this device","reminders")}}
 "user-pinned-active-note"->{if(current==null)inaccessible()else{val pinned=current.filter{it.pinned};val n=(if(cfg.noteId!=null)pinned.firstOrNull{it.id==cfg.noteId}else pinned.sortedWith(compareByDescending<Note>{it.updated}.thenBy{it.id}).firstOrNull());n?.let(::note)?:card("No pinned selection","Choose an active pinned note","choose-pinned")}}
 "user-configured-target-date"->{val target=cfg.targetDay;if(target==null)card("Set a date","No target date","configure-countdown")else{val d=ChronoUnit.DAYS.between(day,target);card(if(d==0L)"Today" else if(d>0)"$d ${days(d)} left" else "${-d} ${days(-d)} ago",target.toString(),"configure-countdown")}}
 "create-note-checklist-drawing"->card("Create","Note, checklist or drawing","quick-tools")
 "user-selected-live-folder"->{if(book==null)inaccessible()else{val f=book.folders.firstOrNull{it.id==cfg.folderId};if(f==null)card(missing("folder"),"No available folder selected","choose-folder")else card(if(cfg.revealTitle)f.name else "Open folder","${current.orEmpty().count{it.folderId==f.id}} active notes","folder",f.id)}}
 else->null
 }
}
