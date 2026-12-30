package com.grapsee.notes

import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.WindowInsets
import android.view.accessibility.AccessibilityWindowInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Noncanonical real UI ownership proof on a fresh disposable native guest.
 * Only actual displayed UI actions are captured; no direct model mutation,
 * fake note rows, dialog, or destructive action is injected. */
@RunWith(AndroidJUnit4::class)
class PaperDraftExitOwnerNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private val inst=InstrumentationRegistry.getInstrumentation()
    private val ctx get()=inst.targetContext
    private val book get()=File(ctx.filesDir,"notes-v1.json")
    private val dir get()=File(requireNotNull(ctx.getExternalFilesDir(null)),"paper-draft-exit-owner")
    private fun stage(value:String){val line="${SystemClock.uptimeMillis()} actual $value";File(dir,"native-stages.txt").appendText("$line\n");android.util.Log.i("PaperDraftExitOwner",line)}
    private fun node(id:String)=screen.onNodeWithTag(id,useUnmergedTree=true)
    private fun exists(id:String)=screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().size==1
    private fun shown(id:String)=runCatching{exists(id)&&node(id).isDisplayed()}.getOrDefault(false)
    private fun await(id:String)=screen.waitUntil(30000){shown(id)}
    private fun fullyVisible(id:String):Boolean{
        val n=node(id).fetchSemanticsNode();val r=n.boundsInRoot
        return r.width>=n.size.width-1f&&r.height>=n.size.height-1f&&r.width>0f&&r.height>0f
    }
    private fun realTarget(id:String){
        screen.waitUntil(30000){exists(id)}
        if(!shown(id)||!fullyVisible(id))node(id).performScrollTo()
        await(id);node(id).assertIsEnabled();assertTrue("Actual visible complete action $id",fullyVisible(id))
        val b=node(id).fetchSemanticsNode().boundsInRoot;val d=ctx.resources.displayMetrics.density
        assertTrue("Actual 48dp action $id ${b.width/d} x ${b.height/d}",b.width/d>=47.98f&&b.height/d>=47.98f)
    }
    private fun tap(id:String){realTarget(id);stage("touch $id");node(id).performTouchInput{click()}}
    private fun absent(id:String)=screen.waitUntil(25000){screen.onAllNodesWithTag(id,useUnmergedTree=true).fetchSemanticsNodes().isEmpty()}
    private fun <T> model(s:ActivityScenario<NotesActivity>,read:(NotesModel)->T):T{
        var result:Any?=null
        s.onActivity{result=read(ViewModelProvider(it)[NotesModel::class.java])}
        @Suppress("UNCHECKED_CAST") return result as T
    }
    private fun busyFree(s:ActivityScenario<NotesActivity>)=screen.waitUntil(30000){model(s){it.readable&&!it.busy&&!it.saveRequested}}
    private fun current(s:ActivityScenario<NotesActivity>)=requireNotNull(model(s){it.draft})
    private fun currentRequest(s:ActivityScenario<NotesActivity>)=requireNotNull(model(s){it.draftExitConfirmation})
    private fun nativeIme(s:ActivityScenario<NotesActivity>):Boolean{
        var shown=false;s.onActivity{a->
            val i=a.window.decorView.rootWindowInsets;val type=WindowInsets.Type.ime()
            shown=i?.isVisible(type)==true||(i?.getInsets(type)?.bottom?:0)>0
        };return shown||inst.uiAutomation.windows.any{it.type==AccessibilityWindowInfo.TYPE_INPUT_METHOD}
    }
    private fun hideIme(s:ActivityScenario<NotesActivity>){
        if(nativeIme(s)){
            ParcelFileDescriptor.AutoCloseInputStream(inst.uiAutomation.executeShellCommand("input keyevent 4")).use{it.readBytes()}
        }
        var hidden=0L;screen.waitUntil(20000){if(nativeIme(s)){hidden=0;false}else{
            val now=SystemClock.uptimeMillis();if(hidden==0L)hidden=now;now-hidden>=500
        }}
    }
    private fun type(s:ActivityScenario<NotesActivity>,id:String,text:String,owner:String){
        await(id);if(!fullyVisible(id))node(id).performScrollTo()
        node(id).assertIsEnabled();node(id).performTouchInput{click()}
        screen.waitUntil(15000){nativeIme(s)}
        node(id).performTextReplacement(text);node(id).assertTextContains(text)
        hideIme(s);assertEquals(owner,current(s).draftId)
    }
    private fun newDraft(s:ActivityScenario<NotesActivity>,title:String,body:String):Draft{
        tap("home-new-note");await("editor-title");val owner=current(s).draftId
        type(s,"editor-title",title,owner);type(s,"editor-body",body,owner)
        return current(s).also{assertEquals(title,it.title);assertEquals(body,it.body);assertTrue(it.changed);assertNull(it.original)}
    }
    private fun save(s:ActivityScenario<NotesActivity>,d:Draft):Note{
        tap("editor-save");screen.waitUntil(30000){model(s){m->m.draft==null&&!m.busy&&m.notes.any{it.committedDraftId==d.draftId}}}
        return model(s){m->m.notes.single{it.committedDraftId==d.draftId}}.also{
            assertEquals(d.title,it.title);assertEquals(d.body,it.body);assertTrue(Notebook(book.toPath()).snapshot().notes.contains(it))
        }
    }
    private fun openSaved(s:ActivityScenario<NotesActivity>,note:Note):Draft{
        tap("home-note-"+note.id);await("detail-edit")
        screen.waitUntil(30000){model(s){m->m.expandedDestination==ExpandedDestination.Detail(note.id)&&m.readable&&!m.busy&&m.draft==null}}
        tap("detail-edit");screen.waitUntil(30000){model(s){m->!m.busy&&m.draft?.original?.id==note.id}}
        await("editor-title");hideIme(s)
        return current(s).also{assertEquals(note.title,it.title);assertEquals(note.body,it.body);assertFalse(it.changed)}
    }
    private fun closeClean(s:ActivityScenario<NotesActivity>,note:Note){
        tap("editor-back");screen.waitUntil(30000){model(s){m->m.draft==null&&!m.busy&&m.expandedDestination==ExpandedDestination.Detail(note.id)}}
        absent("editor-exit-confirm");tap("paper-page-back");await("home-new-note");busyFree(s)
    }
    private fun modal(s:ActivityScenario<NotesActivity>,action:DraftExitAction):DraftExitConfirmation{
        realTarget("editor-exit-confirm");realTarget("editor-exit-keep")
        return currentRequest(s).also{assertEquals(action,it.action);assertTrue(it.matches(current(s)))}
    }
    private fun captureConfirm():()->Boolean{
        // This is the genuine semantics handler from the visible enabled UI,
        // not a new test action or an invocation of NotesModel methods.
        realTarget("editor-exit-confirm")
        return requireNotNull(node("editor-exit-confirm").fetchSemanticsNode().config[SemanticsActions.OnClick].action)
    }
    private fun keep(s:ActivityScenario<NotesActivity>,d:Draft){
        tap("editor-exit-keep");absent("editor-exit-confirm");absent("editor-exit-keep")
        assertNull(model(s){it.draftExitConfirmation});assertEquals(d,current(s))
    }
    private fun deleteModal(s:ActivityScenario<NotesActivity>):DraftExitConfirmation{
        tap("editor-more");tap("editor-delete");return modal(s,DraftExitAction.Delete)
    }
    private fun delayed(s:ActivityScenario<NotesActivity>,handler:()->Boolean,d:Draft,expectedRequest:DraftExitConfirmation?){
        val before=model(s){it.snapshot()};val bytes=book.takeIf{it.isFile}?.readBytes()
        screen.runOnIdle{handler()}
        screen.waitForIdle();busyFree(s)
        assertEquals("Stale real callback must not alter current draft",d,current(s))
        assertSame("Stale real callback must not dismiss/use current request",expectedRequest,model(s){it.draftExitConfirmation})
        assertEquals(before,model(s){it.snapshot()})
        if(bytes!=null)assertArrayEquals("Stale real callback must not mutate durable notebook",bytes,book.readBytes())else assertFalse(book.exists())
        if(expectedRequest==null)absent("editor-exit-confirm")else realTarget("editor-exit-confirm")
        stage("captured old actual UI callback rejected; exact current editor/request and notebook unchanged")
    }
    @Test fun testRealDraftExitOwnerAcrossRecreationAndNoteSwitch(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=InstrumentationRegistry.getArguments().getString("paperTheme")
        assertTrue(theme in listOf("Light","Dark"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse("Must be a disposable empty native guest",book.exists());assertTrue(dir.isDirectory||dir.mkdirs())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        val ui=inst.uiAutomation;val info=ui.serviceInfo;info.flags=info.flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;ui.serviceInfo=info
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            busyFree(s);assertTrue(model(s){it.notes.isEmpty()&&it.draft==null});await("home-new-note")
            s.onActivity{a->assertEquals(theme=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)}
            val a=newDraft(s,"Confirmation owner A","Unsaved A must not be mistaken for B.")
            tap("editor-back");val first=modal(s,DraftExitAction.Discard);val oldDiscard=captureConfirm()
            var firstActivity:NotesActivity?=null;s.onActivity{firstActivity=it}
            s.recreate();busyFree(s);s.onActivity{assertNotSame(firstActivity,it)}
            assertEquals(a,current(s));assertSame(first,modal(s,DraftExitAction.Discard));stage("actual recreation retained exact active modal and unsaved draft")
            keep(s,a);tap("editor-back");val second=modal(s,DraftExitAction.Discard);assertNotSame(first,second)
            delayed(s,oldDiscard,a,second)
            tap("editor-exit-confirm")
            screen.waitUntil(30000){model(s){m->m.draft==null&&!m.busy&&m.draftExitConfirmation==null&&m.notes.isEmpty()}}
            absent("editor-exit-confirm");await("home-new-note");stage("fresh real confirmation discarded only its own unsaved draft")

            val bDraft=newDraft(s,"Confirmation owner B","B must survive an earlier discard callback.")
            delayed(s,oldDiscard,bDraft,null)
            val b=save(s,bDraft);await("home-new-note")
            val c=save(s,newDraft(s,"Confirmation owner C","C must survive an earlier Delete callback."));await("home-new-note")
            val editB=openSaved(s,b);val oldDeleteRequest=deleteModal(s);val oldDelete=captureConfirm()
            assertEquals(b.id,oldDeleteRequest.originalId);keep(s,editB);closeClean(s,b)

            val editC=openSaved(s,c);delayed(s,oldDelete,editC,null)
            val currentDelete=deleteModal(s);assertEquals(c.id,currentDelete.originalId)
            delayed(s,oldDelete,editC,currentDelete);keep(s,editC);closeClean(s,c)

            val freshB=openSaved(s,b);val realDelete=deleteModal(s)
            assertNotSame(oldDeleteRequest,realDelete);s.recreate();busyFree(s)
            assertEquals(freshB,current(s));assertSame(realDelete,modal(s,DraftExitAction.Delete))
            delayed(s,oldDelete,freshB,realDelete)
            tap("editor-exit-confirm")
            screen.waitUntil(30000){model(s){m->m.draft==null&&!m.busy&&m.draftExitConfirmation==null&&m.notes.none{it.id==b.id}&&m.deletedNotes.any{it.id==b.id}}}
            absent("editor-exit-confirm");val stored=Notebook(book.toPath()).snapshot()
            assertEquals(setOf(c.id),stored.notes.map{it.id}.toSet());assertEquals(c.title,stored.notes.single().title);assertEquals(c.body,stored.notes.single().body)
            val trashed=stored.deletedNotes.single();assertEquals(b.id,trashed.id);assertEquals(b.title,trashed.note.title);assertEquals(b.body,trashed.note.body)
            stage("fresh actual recreated Delete moved only B to durable Bin; C and both original bodies exact")
        }
    }

    private fun namedControl(label:String):SemanticsNodeInteraction{
        val matching=hasClickAction() and (hasText(label,substring=false) or hasAnyDescendant(hasText(label,substring=false)))
        screen.waitUntil(25000){runCatching{screen.onAllNodes(matching,useUnmergedTree=true).fetchSemanticsNodes().size==1&&screen.onNode(matching,useUnmergedTree=true).isDisplayed()}.getOrDefault(false)}
        val n=screen.onNode(matching,useUnmergedTree=true);n.assertIsEnabled()
        val actual=n.fetchSemanticsNode();val b=actual.boundsInRoot;val d=ctx.resources.displayMetrics.density
        assertTrue("Actual complete named action $label",b.height>=actual.size.height-1f&&b.width>=actual.size.width-1f&&b.width/d>=47.98f&&b.height/d>=47.98f)
        return n
    }
    private fun homeModal(s:ActivityScenario<NotesActivity>,note:Note):Pair<HomeNoteDeleteRequest,()->Boolean>{
        tap("paper-note-options-"+note.id);val menu=namedControl("Delete")
        val oldMenu=requireNotNull(menu.fetchSemanticsNode().config[SemanticsActions.OnClick].action)
        stage("actual uniquely enabled Home menu Delete");menu.performTouchInput{click()}
        realTarget("home-delete-confirm");realTarget("home-delete-cancel")
        val request=requireNotNull(model(s){it.homeDeleteRequest})
        assertEquals(note.id,request.note.id);assertEquals(note.title,request.note.title);assertEquals(note.body,request.note.body)
        assertNull(model(s){it.draft});assertTrue(model(s){it.homeDeleteRouteCurrent})
        return request to oldMenu
    }
    private fun actualAction(tag:String):()->Boolean{
        realTarget(tag);return requireNotNull(node(tag).fetchSemanticsNode().config[SemanticsActions.OnClick].action)
    }
    private fun homeCancel(s:ActivityScenario<NotesActivity>){
        tap("home-delete-cancel");absent("home-delete-confirm");absent("home-delete-cancel")
        assertNull(model(s){it.homeDeleteRequest});assertFalse(model(s){it.homeDeletePending})
    }
    private fun staleHomeAction(s:ActivityScenario<NotesActivity>,old:()->Boolean,active:HomeNoteDeleteRequest?){
        busyFree(s);val before=model(s){it.snapshot()};val bytes=book.readBytes()
        screen.runOnIdle{old()};screen.waitForIdle();busyFree(s)
        assertSame(active,model(s){it.homeDeleteRequest});assertFalse(model(s){it.homeDeletePending})
        assertNull(model(s){it.draft});assertTrue(model(s){it.homeDeleteRouteCurrent})
        assertEquals(before,model(s){it.snapshot()});assertArrayEquals(bytes,book.readBytes())
        if(active==null){absent("home-delete-confirm");absent("home-delete-cancel")}else{
            realTarget("home-delete-confirm");realTarget("home-delete-cancel")
        }
        stage("captured old actual Home action rejected with exact current modal/route and notebook bytes")
    }
    /** Separate fresh disposable AVD invocation, never sharing the prior
     * editor owner's notes. Real menu/Cancel/recreation/Delete/restore. */
    @Test fun testRealHomeDeleteOwnerAcrossCancelAndNavigation(){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        val theme=InstrumentationRegistry.getArguments().getString("paperTheme");assertTrue(theme in listOf("Light","Dark"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse("Must be a disposable empty native guest",book.exists());assertTrue(dir.isDirectory||dir.mkdirs())
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style","paper").putString("mode","system").commit())
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            busyFree(s);await("home-new-note");assertTrue(model(s){it.notes.isEmpty()&&it.draft==null})
            s.onActivity{a->assertEquals(theme=="Dark",(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES)}
            val a=save(s,newDraft(s,"Home deletion owner A","A must survive cancellation and stale callbacks."));await("home-new-note")
            val b=save(s,newDraft(s,"Home deletion owner B","B must survive any stale A request."));await("home-new-note")
            val (first,oldMenu)=homeModal(s,a)
            val oldConfirm=actualAction("home-delete-confirm");val oldCancel=actualAction("home-delete-cancel")
            homeCancel(s);staleHomeAction(s,oldConfirm,null);staleHomeAction(s,oldCancel,null)
            val (again,_)=homeModal(s,a);assertNotSame(first,again)
            staleHomeAction(s,oldConfirm,again);staleHomeAction(s,oldCancel,again);homeCancel(s)

            val oldRoute=model(s){it.homeDeleteRouteOwner}
            tap("tab-folders");screen.waitUntil(30000){model(s){it.foldersOpen&&!it.homeDeleteRouteCurrent}}
            tap("tab-notes");await("home-new-note");busyFree(s)
            assertTrue(model(s){it.homeDeleteRouteCurrent});assertNotSame(oldRoute,model(s){it.homeDeleteRouteOwner})
            staleHomeAction(s,oldMenu,null)
            val (other,_)=homeModal(s,b)
            assertNotSame(first,other);staleHomeAction(s,oldConfirm,other);staleHomeAction(s,oldCancel,other);homeCancel(s)

            val (fresh,_)=homeModal(s,a);assertNotSame(first,fresh)
            var priorActivity:NotesActivity?=null;s.onActivity{priorActivity=it}
            s.recreate();busyFree(s);s.onActivity{assertNotSame(priorActivity,it)}
            assertSame(fresh,model(s){it.homeDeleteRequest});realTarget("home-delete-confirm");realTarget("home-delete-cancel")
            staleHomeAction(s,oldConfirm,fresh);staleHomeAction(s,oldCancel,fresh)
            tap("home-delete-confirm")
            screen.waitUntil(30000){model(s){m->!m.busy&&!m.homeDeletePending&&m.homeDeleteRequest==null&&m.notes.none{it.id==a.id}&&m.deletedNotes.any{it.id==a.id}}}
            absent("home-delete-confirm");absent("home-delete-cancel")
            val deleted=Notebook(book.toPath()).snapshot();val original=deleted.deletedNotes.single().note
            assertEquals(a.id,original.id);assertEquals(a.title,original.title);assertEquals(a.body,original.body)
            val untouched=deleted.notes.single();assertEquals(b.id,untouched.id);assertEquals(b.title,untouched.title);assertEquals(b.body,untouched.body)
            stage("fresh actual Home Delete moved only A to real durable Bin")
            tap("tab-more");tap("more-bin");await("paper-bin")
            tap("paper-bin-restore-"+a.id);namedControl("Restore").performTouchInput{click()}
            screen.waitUntil(30000){model(s){m->!m.busy&&m.notes.any{it.id==a.id}&&m.deletedNotes.none{it.id==a.id}}}
            val restored=Notebook(book.toPath()).snapshot()
            assertTrue(restored.deletedNotes.isEmpty());assertEquals(original,restored.notes.single{it.id==a.id});assertEquals(untouched,restored.notes.single{it.id==b.id})
            stage("actual native Bin Restore durably preserved both exact note records")
        }
    }
}
