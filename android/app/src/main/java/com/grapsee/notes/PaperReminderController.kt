package com.grapsee.notes

import android.app.Application
import android.content.Intent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** UI-side serialisation around the private reminder sidecar. Notebook
 * mutations and their receipts remain independent from reminder failures. */
internal class PaperReminderController(app:Application,private val scope:CoroutineScope){
    private val service=PaperReminderService(app)
    private val mutex=Mutex()
    var items by mutableStateOf<List<PaperReminder>>(emptyList());private set
    val unreadCount get()=items.count{it.hasUnread}
    var allowed by mutableStateOf(false);private set
    var loaded by mutableStateOf(false);private set
    var busy by mutableStateOf(false);private set
    var error by mutableStateOf<String?>(null);private set
    private var retryAfterPermission:PaperReminder?=null
    init{
        // Foreground unread state follows a verified local receipt. Queue
        // behind any in-flight action rather than losing a delivery update.
        scope.launch{PaperReminderService.actualDeliveryRevision.drop(1).collect{independent{transaction{reconcile()}}}}
    }
    private suspend fun <T> transaction(action:PaperReminderService.()->T):T=mutex.withLock{
        val (result,rows,enabled)=withContext(Dispatchers.IO){
            val result=service.action()
            Triple(result,service.list(),service.hasPermission())
        }
        items=rows;allowed=enabled;loaded=true;result
    }
    private fun <T> run(action:PaperReminderService.()->T,complete:(T)->Unit={}){
        if(busy)return
        busy=true;error=null
        scope.launch{
            val result=try{transaction(action)}catch(e:CancellationException){throw e}
            catch(_:Exception){error="Couldn't confirm this reminder action. Your notes are unchanged; refresh reminders.";return@launch}
            finally{busy=false}
            complete(result)
        }
    }
    fun refresh(){run({reconcile()})}
    fun stage(draftId:String,due:Long,expected:PaperReminder?,repeat:PaperReminderRepeat=expected?.repeatMode?:PaperReminderRepeat.ONCE,alertMinutes:Int=expected?.alertMinutes?:0,zoneId:String=expected?.zoneId?:java.time.ZoneId.systemDefault().id,complete:(PaperReminder)->Unit){
        run({stage(draftId,due,expected=expected,checkExpected=true,repeatMode=repeat,alertMinutes=alertMinutes,zoneId=zoneId)},complete)
    }
    fun schedule(noteId:String,due:Long,expected:PaperReminder?,repeat:PaperReminderRepeat=expected?.repeatMode?:PaperReminderRepeat.ONCE,alertMinutes:Int=expected?.alertMinutes?:0,zoneId:String=expected?.zoneId?:java.time.ZoneId.systemDefault().id,complete:(PaperReminder)->Unit){
        run({
            // An explicit unchanged failed-time confirmation is a retry of
            // this exact record. Other unchanged times preserve their ID.
            if(expected?.status==PaperReminderStatus.FAILED&&expected.plan==PaperReminderPlan.create(due,repeat,alertMinutes,zoneId))retry(expected.id,expected.generation)
            else scheduleSaved(noteId,due,expected=expected,checkExpected=true,repeatMode=repeat,alertMinutes=alertMinutes,zoneId=zoneId)
        },complete)
    }
    fun retry(reminder:PaperReminder,complete:(PaperReminder)->Unit){run({retry(reminder.id,reminder.generation)},complete)}
    fun cancel(reminder:PaperReminder){run({cancel(reminder.id,expected=reminder,checkExpected=true)})}
    fun acknowledge(id:String,expectedGeneration:String?=items.firstOrNull{it.id==id}?.receiptGeneration()){scope.launch{independent{transaction{acknowledge(id,expectedGeneration)}}}}
    fun snooze(reminder:PaperReminder,untilMillis:Long,complete:(PaperReminder)->Unit){run({snooze(reminder.id,reminder.receiptGeneration(),untilMillis,expected=reminder,checkExpected=true)},complete)}
    fun preparePermission(reminder:PaperReminder?){retryAfterPermission=reminder?.takeIf{it.status==PaperReminderStatus.FAILED}}
    fun permissionResult(granted:Boolean){
        val expected=retryAfterPermission;retryAfterPermission=null
        if(granted&&expected!=null){
            // Retry only the exact reminder from the explicit setup, never
            // other denied/stale reminders or a newly replaced record.
            scope.launch{independent{transaction{
                val actual=list().firstOrNull{it.id==expected.id&&it.generation==expected.generation&&it.status==PaperReminderStatus.FAILED&&it.triggerAtMillis>System.currentTimeMillis()}
                if(actual!=null)retry(actual.id,actual.generation)else null
            }}}
        }else refresh()
    }
    private suspend fun <T> independent(action:suspend ()->T):T?=try{action()}
        catch(e:CancellationException){throw e}
        catch(_:Exception){error="Reminder status needs attention. Your notebook change is independent.";null}
    /** Called only after the matching real notebook commit. */
    suspend fun saved(draftId:String,noteId:String):String?{
        var failed=false
        val reminder=try{transaction{noteSaved(draftId,noteId)}}catch(e:CancellationException){throw e}
        catch(_:Exception){failed=true;error="Reminder status needs attention. The note was saved.";null}
        if(failed)return "Review the reminder in Notifications."
        return when(reminder?.status){
            PaperReminderStatus.SCHEDULED->"Reminder scheduled. Android may deliver it later."
            PaperReminderStatus.FAILED,PaperReminderStatus.EXPIRED,PaperReminderStatus.PENDING->"Reminder not confirmed; review Notifications."
            else->null
        }
    }
    /** A conflicted draft given a new ID never silently transfers an old
     * reminder to the new saved note. Remove only the old staged intent. */
    suspend fun rekeyed(oldId:String):String?=independent{
        transaction{
            if(staged(oldId)!=null){cancelDraft(oldId);"Set a new reminder for the saved copy in Notifications."}else null
        }
    }
    suspend fun discarded(draftId:String){independent{transaction{cancelDraft(draftId)}}}
    suspend fun deleted(noteId:String){independent{transaction{noteDeleted(noteId)}}}
    suspend fun resolve(intent:Intent):String?=independent{
        mutex.withLock{withContext(Dispatchers.IO){service.noteFromNotification(intent)}}
    }
    fun acknowledge(intent:Intent){scope.launch{independent{transaction{acknowledgeNotification(intent)}}}}
}
