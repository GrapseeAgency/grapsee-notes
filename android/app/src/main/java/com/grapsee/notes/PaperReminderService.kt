package com.grapsee.notes

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import java.util.concurrent.Executors
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Local, one-shot Android reminder adapter. Permission is requested by the
 * actual explicit UI action only; this service never requests it itself.
 * The private sidecar and OS alarm contain IDs, never the user's note text. */
internal class PaperReminderService(context:Context){
    private val ctx=context.applicationContext
    private val store=PaperReminderStore(ctx.filesDir.toPath().resolve("reminders-v1.json"))
    private val book=Notebook(ctx.filesDir.toPath().resolve("notes-v1.json"))
    private val alarms get()=ctx.getSystemService(AlarmManager::class.java)
    private val notifications get()=ctx.getSystemService(NotificationManager::class.java)
    companion object{
        private val effectsLock=Any()
        private val deliveredRevision=MutableStateFlow(0L)
        // Process-local rendering signal only, no IDs or content, no OS
        // broadcast, permission prompt, alarm or due-time inference.
        internal val actualDeliveryRevision:StateFlow<Long> = deliveredRevision.asStateFlow()
        internal const val ALARM_ACTION="com.grapsee.notes.PAPER_REMINDER_ALARM"
        internal const val OPEN_ACTION="com.grapsee.notes.PAPER_REMINDER_OPEN"
        private const val CHANNEL="grapsee-note-reminders"
        private const val HOST="local-reminder"
        private const val GENERATION="grapsee-reminder-generation"
    }
    private fun notes()=book.snapshot().notes
    private fun liveNote(id:String)=notes().firstOrNull{it.id==id}
    fun hasPermission():Boolean{
        if(Build.VERSION.SDK_INT>=33&&ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return false
        val manager=notifications?:return false
        return manager.areNotificationsEnabled()&&manager.getNotificationChannel(CHANNEL)?.importance!=NotificationManager.IMPORTANCE_NONE
    }
    fun list():List<PaperReminder> = synchronized(effectsLock){store.list()}
    fun staged(draftId:String):PaperReminder?=synchronized(effectsLock){store.staged(draftId)}
    fun stage(draftId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false,
        repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,alertMinutes:Int=0,zoneId:String=ZoneId.systemDefault().id):PaperReminder=synchronized(effectsLock){
        store.stage(draftId,dueAtMillis,expected,checkExpected,repeatMode,alertMinutes,zoneId)
    }
    fun cancelDraft(draftId:String,expected:PaperReminder?=null,checkExpected:Boolean=false){synchronized(effectsLock){store.cancelDraft(draftId,expected,checkExpected)}}
    private fun uri(r:PaperReminder,generation:String=r.generation)=Uri.Builder().scheme("grapsee-notes").authority(HOST).appendPath(r.id).appendPath(generation).build()
    private fun token(intent:Intent,action:String):Pair<String,String>?{
        if(intent.action!=action)return null
        val u=intent.data?:return null
        if(u.scheme!="grapsee-notes"||u.authority!=HOST||u.pathSegments.size!=2)return null
        return u.pathSegments[0] to u.pathSegments[1]
    }
    private fun alarmIntent(r:PaperReminder,create:Boolean,generation:String=r.generation):PendingIntent?{
        val intent=Intent(ctx,PaperReminderReceiver::class.java).setAction(ALARM_ACTION).setData(uri(r,generation))
        val flags=PendingIntent.FLAG_IMMUTABLE or (if(create)PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE)
        return PendingIntent.getBroadcast(ctx,0,intent,flags)
    }
    private fun openIntent(r:PaperReminder,generation:String=r.generation):PendingIntent{
        val i=Intent(ctx,NotesActivity::class.java).setAction(OPEN_ACTION).setData(uri(r,generation)).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(ctx,0,i,PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
    private fun removeAlarm(r:PaperReminder,generation:String=r.generation){
        alarmIntent(r,false,generation)?.let{pending->alarms?.cancel(pending);pending.cancel()}
    }
    private fun removeOS(r:PaperReminder){
        listOfNotNull(r.generation,r.snoozeGeneration,r.lastDeliveredGeneration,r.unconfirmedGeneration).distinct().forEach{removeAlarm(r,it)}
        notifications?.cancel(r.id,0)
    }
    private fun ensureChannel(){
        notifications?.createNotificationChannel(NotificationChannel(CHANNEL,"Note reminders",NotificationManager.IMPORTANCE_DEFAULT).apply{
            description="Reminders explicitly chosen for your local notes"
            lockscreenVisibility=Notification.VISIBILITY_PRIVATE
        })
    }
    private fun update(r:PaperReminder,to:PaperReminderStatus,reason:String?=null):PaperReminder {
        val next=store.transition(r.id,r.generation,setOf(r.status),to,reason)?:throw IllegalStateException("Reminder changed while scheduling")
        if(to==PaperReminderStatus.DELIVERED)deliveredRevision.value=deliveredRevision.value+1L
        return next
    }
    private fun activate(initial:PaperReminder):PaperReminder{
        var r=initial
        if(r.status!=PaperReminderStatus.PENDING&&r.status!=PaperReminderStatus.SCHEDULED)return r
        if(r.triggerAtMillis<=System.currentTimeMillis()){
            removeAlarm(r)
            if(r.repeatMode!=PaperReminderRepeat.ONCE)
                r=store.advance(r.id,r.generation)?:throw IllegalStateException("Recurring reminder changed")
            else return update(r,PaperReminderStatus.EXPIRED,"The reminder time has passed; choose a new time")
        }
        if(!hasPermission()){
            removeAlarm(r);return update(r,PaperReminderStatus.FAILED,"Notifications are disabled. Enable them and retry.")
        }
        ensureChannel()
        val alarm=alarms?:return update(r,PaperReminderStatus.FAILED,"The Android alarm service is not available")
        val pi=alarmIntent(r,true)?:return update(r,PaperReminderStatus.FAILED,"The Android reminder request could not be created")
        try{
            // Inexact one-shot local scheduling. No exact-alarm privilege,
            // internet, long-running service or guaranteed delivery.
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,r.triggerAtMillis,pi)
        }catch(e:Exception){
            alarm.cancel(pi);pi.cancel()
            return update(r,PaperReminderStatus.FAILED,"Android could not schedule this reminder. Retry before the chosen time.")
        }
        if(r.status==PaperReminderStatus.SCHEDULED)return r
        return try{update(r,PaperReminderStatus.SCHEDULED)}catch(e:Exception){alarm.cancel(pi);pi.cancel();throw e}
    }
    private fun schedulePromotion(result:PaperReminderPromotion):PaperReminder{
        result.replaced.forEach(::removeOS)
        return if(result.current.status==PaperReminderStatus.PENDING)activate(result.current)else result.current
    }
    /** Only after a real note commit. Never publish a staged draft intention
     * merely because it has a due time or an unsaved title. */
    fun noteSaved(draftId:String,noteId:String):PaperReminder?=synchronized(effectsLock){
        if(store.staged(draftId)==null&&store.list().none{it.draftId==draftId&&it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED})return@synchronized null
        val actual=liveNote(noteId)?:throw IllegalStateException("The note is not saved; no reminder scheduled")
        require(actual.committedDraftId==draftId){"The saved note identity did not match the staged reminder"}
        store.promote(draftId,noteId)?.let(::schedulePromotion)
    }
    fun scheduleSaved(noteId:String,dueAtMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false,
        repeatMode:PaperReminderRepeat=PaperReminderRepeat.ONCE,alertMinutes:Int=0,zoneId:String=ZoneId.systemDefault().id):PaperReminder=synchronized(effectsLock){
        require(liveNote(noteId)!=null){"The note is not saved"}
        schedulePromotion(store.createSaved(noteId,dueAtMillis,expected,checkExpected,repeatMode,alertMinutes,zoneId))
    }
    fun cancel(id:String,expected:PaperReminder?=null,checkExpected:Boolean=false){synchronized(effectsLock){store.cancel(id,expected,checkExpected)?.let(::removeOS)}}
    fun retry(id:String,expectedGeneration:String?=null):PaperReminder=synchronized(effectsLock){
        val old=store.list().firstOrNull{it.id==id&&(expectedGeneration==null||it.generation==expectedGeneration)}?:throw IllegalStateException("Reminder changed before retry")
        require(old.noteId?.let{liveNote(it)}!=null){"The note no longer exists"}
        val next=store.retry(id,expectedGeneration);removeAlarm(old);activate(next)
    }
    fun acknowledge(id:String,expectedGeneration:String?=null){synchronized(effectsLock){
        if(store.acknowledge(id,expectedGeneration))notifications?.cancel(id,0)
    }}
    private fun activateSnooze(r:PaperReminder):PaperReminder{
        val generation=r.snoozeGeneration?:return r
        val time=r.snoozedUntilMillis?:return r
        if(r.snoozeStatus !in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED))return r
        val alarm=alarms
        if(time<=System.currentTimeMillis()||!hasPermission()||alarm==null){
            removeAlarm(r,generation);return store.settleSnooze(r.id,generation,false)?:r
        }
        ensureChannel()
        val token=alarmIntent(r,true,generation)?:return store.settleSnooze(r.id,generation,false)?:r
        try{alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,time,token)}
        catch(e:Exception){alarm.cancel(token);token.cancel();return store.settleSnooze(r.id,generation,false)?:r}
        return try{store.settleSnooze(r.id,generation,true)?:throw IllegalStateException("Snooze changed")}
        catch(e:Exception){alarm.cancel(token);token.cancel();throw e}
    }
    fun snooze(id:String,expectedGeneration:String,untilMillis:Long,expected:PaperReminder?=null,checkExpected:Boolean=false):PaperReminder=synchronized(effectsLock){
        val old=store.list().firstOrNull{it.id==id}?:throw IllegalStateException("Reminder changed")
        require(old.noteId?.let{liveNote(it)}!=null){"The note no longer exists"}
        val next=store.snooze(id,expectedGeneration,untilMillis,expected,checkExpected)
        old.snoozeGeneration?.let{removeAlarm(old,it)}
        activateSnooze(next)
    }
    fun noteDeleted(noteId:String){synchronized(effectsLock){
        if(liveNote(noteId)==null)store.cancelNote(noteId).forEach(::removeOS)
    }}
    private fun observedDelivery(r:PaperReminder,generation:String=r.generation):Long?=notifications?.activeNotifications?.firstOrNull{
        it.tag==r.id&&it.id==0&&it.notification.extras.getString(GENERATION)==generation
    }?.postTime
    private fun recordDelivery(r:PaperReminder,generation:String,observedAt:Long):PaperReminder?{
        val next=store.delivered(r.id,generation,observedAt)?:return null
        if(next!=r)deliveredRevision.value=deliveredRevision.value+1L
        if(next.status==PaperReminderStatus.PENDING)activate(next)
        return next
    }
    /** Recover exact committed staged intentions after a crash, rearm future
     * accepted alarms after the normal unlocked boot/package replacement;
     * failed/expired records do not silently prompt or schedule again. */
    fun reconcile():List<PaperReminder> = reconcile(false)
    internal fun reconcile(rearmAll:Boolean):List<PaperReminder> = synchronized(effectsLock){
        val initial=store.list();if(initial.isEmpty())return@synchronized initial
        val actual=notes();val ids=actual.map{it.id}.toSet()
        initial.filter{it.noteId!=null&&it.noteId !in ids&&it.status!=PaperReminderStatus.CANCELED}
            .mapNotNull{it.noteId}.distinct().forEach{store.cancelNote(it).forEach(::removeOS)}
        store.list().filter{it.status==PaperReminderStatus.CANCELED}.forEach(::removeOS)
        initial.filter{it.status==PaperReminderStatus.STAGED}.forEach{r->
            val match=actual.singleOrNull{it.committedDraftId==r.draftId}
            if(match!=null&&r.draftId!=null)store.promote(r.draftId,match.id)?.let(::schedulePromotion)
        }
        store.list().forEach{r->
            r.unconfirmedGeneration?.let{generation->observedDelivery(r,generation)?.let{recordDelivery(r,generation,it)}}
        }
        store.list().forEach{r->when(r.status){
            PaperReminderStatus.PENDING->activate(r)
            PaperReminderStatus.SCHEDULED->{
                val receipt=observedDelivery(r)
                if(receipt!=null)recordDelivery(r,r.generation,receipt)
                else if(!hasPermission()){removeAlarm(r);update(r,PaperReminderStatus.FAILED,"Notifications are disabled. Enable them and retry.")}
                else if(rearmAll||alarmIntent(r,false)==null)activate(r)
            }
            else->Unit
        }}
        store.list().forEach{r->
            val generation=r.snoozeGeneration
            if(r.status!=PaperReminderStatus.CANCELED&&generation!=null&&r.snoozeStatus in setOf(PaperReminderStatus.PENDING,PaperReminderStatus.SCHEDULED)){
                val receipt=observedDelivery(r,generation)
                if(receipt!=null)recordDelivery(r,generation,receipt)
                else if(rearmAll||r.snoozeStatus==PaperReminderStatus.PENDING||alarmIntent(r,false,generation)==null)activateSnooze(r)
            }
        }
        store.list()
    }
    /** Validate actual delivered ID/generation and real persisted note; the
     * Activity decides when safe to route, without replacing an active draft. */
    fun noteFromNotification(intent:Intent):String?=synchronized(effectsLock){
        val (id,generation)=token(intent,OPEN_ACTION)?:return@synchronized null
        val candidate=store.list().firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED}?:return@synchronized null
        if(candidate.unconfirmedGeneration==generation)observedDelivery(candidate,generation)?.let{recordDelivery(candidate,generation,it)}
        val r=store.list().firstOrNull{it.id==id&&it.receiptGeneration()==generation&&it.status!=PaperReminderStatus.CANCELED&&
            (it.status==PaperReminderStatus.DELIVERED||it.lastDeliveredAtMillis!=null)}?:return@synchronized null
        r.noteId?.takeIf{liveNote(it)!=null}
    }
    fun acknowledgeNotification(intent:Intent){synchronized(effectsLock){
        val (id,generation)=token(intent,OPEN_ACTION)?:return@synchronized
        val r=store.list().firstOrNull{it.id==id&&it.receiptGeneration()==generation&&it.status!=PaperReminderStatus.CANCELED&&
            (it.status==PaperReminderStatus.DELIVERED||it.lastDeliveredAtMillis!=null)}?:return@synchronized
        if(r.noteId?.let{liveNote(it)}!=null)acknowledge(id,generation)
    }}
    internal fun receive(intent:Intent){synchronized(effectsLock){
        val (id,generation)=token(intent,ALARM_ACTION)?:return@synchronized
        val row=store.list().firstOrNull{it.id==id&&it.status!=PaperReminderStatus.CANCELED}?:return@synchronized
        val snoozed=row.snoozeGeneration==generation&&row.snoozeStatus==PaperReminderStatus.SCHEDULED
        val regular=row.generation==generation&&row.status==PaperReminderStatus.SCHEDULED
        if(!snoozed&&!regular)return@synchronized
        val trigger=if(snoozed)row.snoozedUntilMillis?:return@synchronized else row.triggerAtMillis
        if(trigger>System.currentTimeMillis())return@synchronized
        if(row.noteId?.let{liveNote(it)}==null){store.cancel(id)?.let(::removeOS);return@synchronized}
        fun failed(reason:String){
            removeAlarm(row,generation)
            if(snoozed)store.settleSnooze(row.id,generation,false)
            else update(row,PaperReminderStatus.FAILED,reason)
        }
        if(!hasPermission()){failed("Notification permission or channel is disabled");return@synchronized}
        ensureChannel()
        val manager=notifications?:run{failed("Android notifications unavailable");return@synchronized}
        val previous=observedDelivery(row,generation)
        if(previous!=null){recordDelivery(row,generation,previous);return@synchronized}
        try{
            val n=Notification.Builder(ctx,CHANNEL).setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle("Grapsee Notes").setContentText("You have a note reminder.")
                .setCategory(Notification.CATEGORY_REMINDER).setVisibility(Notification.VISIBILITY_PRIVATE)
                .setExtras(Bundle().apply{putString(GENERATION,generation)})
                // Acknowledge only after the actual note route opens; keep
                // the posted notification available for the OS receipt.
                .setAutoCancel(false).setContentIntent(openIntent(row,generation)).build()
            manager.notify(row.id,0,n)
            // notify() alone is not evidence. Observe the actual posted app
            // notification; no fake unread count or inferred delivery.
            val deadline=SystemClock.elapsedRealtime()+750
            var seen:Long?=null
            do{seen=observedDelivery(row,generation);if(seen==null)SystemClock.sleep(50)}while(seen==null&&SystemClock.elapsedRealtime()<deadline)
            if(seen!=null)recordDelivery(row,generation,seen)
            else if(regular&&row.repeatMode!=PaperReminderRepeat.ONCE){
                // Continue the authorized recurring series even if this
                // particular occurrence wasn't confirmed. Never infer unread.
                store.advance(row.id,generation,retainUnconfirmed=true)?.let(::activate)
            }
        }catch(e:Exception){
            if(observedDelivery(row,generation)==null)failed("Android could not confirm notification delivery")
        }
    }}
}

/** Manifest receivers are nonexported. Only an OS alarm with matching private
 * ID, generation, real note and due time can post a generic reminder. */
class PaperReminderReceiver:BroadcastReceiver(){
    override fun onReceive(context:Context,intent:Intent){
        val pending=goAsync()
        reminderExecutor.execute{try{PaperReminderService(context).receive(intent)}catch(_:Exception){/* fail closed */}finally{pending.finish()}}
    }
}
class PaperReminderRestoreReceiver:BroadcastReceiver(){
    override fun onReceive(context:Context,intent:Intent){
        if(intent.action!=Intent.ACTION_BOOT_COMPLETED&&intent.action!=Intent.ACTION_MY_PACKAGE_REPLACED)return
        val pending=goAsync()
        reminderExecutor.execute{try{PaperReminderService(context).reconcile(true)}catch(_:Exception){/* preserve unreadable sidecar */}finally{pending.finish()}}
    }
}
private val reminderExecutor=Executors.newSingleThreadExecutor()
