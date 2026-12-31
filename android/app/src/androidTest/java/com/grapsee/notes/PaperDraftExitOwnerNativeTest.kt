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
    private fun staleHomeAction(s:ActivityScenario<NotesActivity>,old:()->Boolean,active:HomeNoteDeleteRequest?,opener:Boolean=false){
        busyFree(s);val before=model(s){it.snapshot()};val bytes=book.readBytes()
        screen.runOnIdle{old()};screen.waitForIdle();busyFree(s)
        assertSame(active,model(s){it.homeDeleteRequest});assertFalse(model(s){it.homeDeletePending})
        assertNull(model(s){it.draft});assertTrue(model(s){it.homeDeleteRouteCurrent})
        assertEquals(before,model(s){it.snapshot()});assertArrayEquals(bytes,book.readBytes())
        if(active==null){absent("home-delete-confirm");absent("home-delete-cancel")}else{
            realTarget("home-delete-confirm");realTarget("home-delete-cancel")
        }
        stage(if(opener)"captured old actual Home opener rejected while fresh real modal retains its request and bytes" else "captured old actual Home action rejected with exact current modal/route and notebook bytes")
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
            staleHomeAction(s,oldMenu,again,opener=true)
            staleHomeAction(s,oldConfirm,again);staleHomeAction(s,oldCancel,again);homeCancel(s)

            val oldRoute=model(s){it.homeDeleteRouteOwner}
            val (other,_)=homeModal(s,b)
            assertNotSame(first,other);assertSame(oldRoute,model(s){it.homeDeleteRouteOwner})
            staleHomeAction(s,oldMenu,other,opener=true)
            staleHomeAction(s,oldConfirm,other);staleHomeAction(s,oldCancel,other);homeCancel(s)
            tap("tab-folders");screen.waitUntil(30000){model(s){it.foldersOpen&&!it.homeDeleteRouteCurrent}}
            tap("tab-notes");await("home-new-note");busyFree(s)
            assertTrue(model(s){it.homeDeleteRouteCurrent});assertNotSame(oldRoute,model(s){it.homeDeleteRouteOwner})
            staleHomeAction(s,oldMenu,null)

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
            tap("paper-bin-restore-"+a.id)
            try{
                for(tag in listOf("paper-bin-restore-confirm","paper-bin-restore-cancel")){
                    screen.waitUntil(25000){exists(tag)}
                    val n=node(tag).fetchSemanticsNode();val bounds=n.boundsInRoot;val density=ctx.resources.displayMetrics.density
                    stage("actual Bin modal $tag widthDp=${bounds.width/density} heightDp=${bounds.height/density} visibleBounds=${bounds.width}x${bounds.height} semanticSize=${n.size.width}x${n.size.height}")
                    realTarget(tag)
                }
                val actual=namedControl("Restore")
                assertEquals(node("paper-bin-restore-confirm").fetchSemanticsNode().id,actual.fetchSemanticsNode().id)
                node("paper-bin-restore-cancel").assertIsEnabled()
                stage("one actual confirmed Bin Restore touch after both genuine full48 actions")
                actual.performTouchInput{click()}
            }catch(t:Throwable){
                inst.uiAutomation.takeScreenshot()?.let{image->try{
                    File(dir,"diagnostic-real-bin-restore-dialog.png").outputStream().use{image.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it)}
                }finally{image.recycle()}}
                throw t
            }
            screen.waitUntil(30000){model(s){m->!m.busy&&m.notes.any{it.id==a.id}&&m.deletedNotes.none{it.id==a.id}}}
            val restored=Notebook(book.toPath()).snapshot()
            assertTrue(restored.deletedNotes.isEmpty());assertEquals(original,restored.notes.single{it.id==a.id});assertEquals(untouched,restored.notes.single{it.id==b.id})
            stage("actual native Bin Restore durably preserved both exact note records")
        }
    }

    private fun pageDeleteModal(s:ActivityScenario<NotesActivity>,noteId:String):PageNoteDeleteRequest{
        realTarget("confirm-delete-note");realTarget("cancel-delete-note")
        return requireNotNull(model(s){it.pageNoteDeleteRequest}).also{assertEquals(noteId,it.note.id)}
    }
    private fun pageCancel(s:ActivityScenario<NotesActivity>){
        tap("cancel-delete-note");absent("confirm-delete-note");absent("cancel-delete-note")
        assertNull(model(s){it.pageNoteDeleteRequest});assertFalse(model(s){it.pageNoteDeletePending})
    }
    private fun stalePageAction(s:ActivityScenario<NotesActivity>,old:()->Boolean,current:PageNoteDeleteRequest?){
        busyFree(s);val before=model(s){it.snapshot()};val bytes=book.readBytes()
        screen.runOnIdle{old()};screen.waitForIdle();busyFree(s)
        assertEquals(before,model(s){it.snapshot()});assertArrayEquals(bytes,book.readBytes())
        assertSame(current,model(s){it.pageNoteDeleteRequest});assertFalse(model(s){it.pageNoteDeletePending});assertNull(model(s){it.draft})
        if(current==null){absent("confirm-delete-note");absent("cancel-delete-note")}else pageDeleteModal(s,current.note.id)
        stage("old actual page Delete action rejected with exact current route/request and notebook bytes")
    }
    private fun readerRemovalModal(s:ActivityScenario<NotesActivity>,noteId:String,file:NoteAttachment):ReaderAttachmentRemovalRequest{
        realTarget("confirm-remove-attachment");realTarget("cancel-remove-attachment")
        return requireNotNull(model(s){it.readerRemovalRequest}).also{assertEquals(noteId,it.target.noteId);assertEquals(file,it.target.attachment)}
    }
    private fun readerRemovalCancel(s:ActivityScenario<NotesActivity>){
        tap("cancel-remove-attachment");absent("confirm-remove-attachment");absent("cancel-remove-attachment")
        assertNull(model(s){it.readerRemovalRequest});assertFalse(model(s){it.readerRemovalPending})
    }
    private fun staleReaderRemoval(s:ActivityScenario<NotesActivity>,old:()->Boolean,current:ReaderAttachmentRemovalRequest?){
        busyFree(s);val before=model(s){it.snapshot()};val bytes=book.readBytes()
        screen.runOnIdle{old()};screen.waitForIdle();busyFree(s)
        assertEquals(before,model(s){it.snapshot()});assertArrayEquals(bytes,book.readBytes())
        assertSame(current,model(s){it.readerRemovalRequest});assertFalse(model(s){it.readerRemovalPending});assertNull(model(s){it.draft})
        if(current==null){absent("confirm-remove-attachment");absent("cancel-remove-attachment")}else readerRemovalModal(s,current.target.noteId,current.target.attachment)
        stage("old actual reader Remove action rejected with exact current route/file/request and notebook bytes")
    }
    private fun pageFixture(style:GrapseeAppearanceStyle){
        assertEquals("true",InstrumentationRegistry.getArguments().getString("paperDisposableAvd"))
        assertTrue(Build.VERSION.SDK_INT==35&&(Build.FINGERPRINT.contains("sdk_gphone")||Build.FINGERPRINT.contains("generic")))
        assertFalse("Must be a fresh disposable guest",book.exists());assertTrue(dir.isDirectory||dir.mkdirs())
        PaperBatchCFixture.seed(ctx,inst.context)
        assertTrue(ctx.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE).edit().putString("style",style.storedValue).putString("mode","system").commit())
    }
    private fun actualRouteOwnerTheme(s:ActivityScenario<NotesActivity>,style:GrapseeAppearanceStyle){
        val theme=requireNotNull(InstrumentationRegistry.getArguments().getString("paperTheme"))
        assertTrue(theme in listOf("Light","Dark"))
        s.onActivity{a->
            val night=(a.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES
            assertEquals(theme=="Dark",night)
        }
        assertEquals(style,model(s){it.appearanceStyle})
        stage("actual native route owner theme $theme family ${style.storedValue}")
    }
    private fun pageMenuDelete():()->Boolean{
        val action=namedControl("Delete");val before=requireNotNull(action.fetchSemanticsNode().config[SemanticsActions.OnClick].action)
        action.performTouchInput{click()};return before
    }
    private fun readerAndDeleteProof(s:ActivityScenario<NotesActivity>,paper:Boolean,previous:Pair<()->Boolean,()->Boolean>?){
        val noteId=PaperBatchCFixture.uuid(2);val fileId=PaperBatchCFixture.uuid(2002)
        busyFree(s);screen.waitUntil(30000){model(s){m->m.expandedDestination==ExpandedDestination.Detail(noteId)&&!m.busy}}
        val initial=model(s){m->m.notes.single{it.id==noteId}}
        val file=initial.attachments.single{it.id==fileId}
        val sourceUri=android.net.Uri.parse(file.uri);val reader=ctx.contentResolver
        val source=requireNotNull(reader.openInputStream(sourceUri)).use{it.readBytes()}
        assertEquals(file.size,source.size.toLong());assertTrue(source.isNotEmpty())
        fun deleteFromReader():()->Boolean{
            if(!paper)tap("detail-options")
            val opener=actualAction("detail-delete")
            tap("detail-delete");return opener
        }
        val oldDeleteOpener=deleteFromReader();val first=pageDeleteModal(s,noteId)
        val oldDelete=actualAction("confirm-delete-note");val oldDeleteCancel=actualAction("cancel-delete-note")
        pageCancel(s);stalePageAction(s,oldDelete,null);stalePageAction(s,oldDeleteCancel,null)
        deleteFromReader();val second=pageDeleteModal(s,noteId);assertNotSame(first,second)
        stalePageAction(s,oldDeleteOpener,second)
        stage("old actual reader Delete opener could not replace the fresh real modal")
        stalePageAction(s,oldDelete,second);stalePageAction(s,oldDeleteCancel,second)
        previous?.let{(confirm,cancel)->stalePageAction(s,confirm,second);stalePageAction(s,cancel,second)}
        pageCancel(s)

        val removeTag="detail-attachment-remove-"+file.id
        val oldRemoveOpener=actualAction(removeTag);tap(removeTag);val firstRemove=readerRemovalModal(s,noteId,file)
        assertEquals(paper,firstRemove.paper)
        val oldRemove=actualAction("confirm-remove-attachment");val oldRemoveCancel=actualAction("cancel-remove-attachment")
        readerRemovalCancel(s);staleReaderRemoval(s,oldRemove,null);staleReaderRemoval(s,oldRemoveCancel,null)
        tap(removeTag);val secondRemove=readerRemovalModal(s,noteId,file);assertNotSame(firstRemove,secondRemove)
        staleReaderRemoval(s,oldRemoveOpener,secondRemove)
        stage("old actual reader Remove opener could not replace the fresh real same-file modal")
        staleReaderRemoval(s,oldRemove,secondRemove);staleReaderRemoval(s,oldRemoveCancel,secondRemove)
        var priorActivity:NotesActivity?=null;s.onActivity{priorActivity=it}
        s.recreate();busyFree(s);s.onActivity{assertNotSame(priorActivity,it)}
        assertSame(secondRemove,readerRemovalModal(s,noteId,file))
        staleReaderRemoval(s,oldRemove,secondRemove);staleReaderRemoval(s,oldRemoveCancel,secondRemove)
        tap("confirm-remove-attachment")
        screen.waitUntil(30000){model(s){m->!m.busy&&!m.readerRemovalPending&&m.readerRemovalRequest==null&&m.notes.single{it.id==noteId}.attachments.none{it.id==file.id}}}
        absent("confirm-remove-attachment");absent("cancel-remove-attachment")
        val detached=Notebook(book.toPath()).snapshot()
        val changed=detached.notes.single{it.id==noteId}
        assertEquals(initial.body,changed.body);assertEquals(initial.title,changed.title)
        assertEquals(initial.attachments.filterNot{it.id==fileId},changed.attachments)
        assertTrue(detached.revisions.any{it.note.id==noteId&&file in it.note.attachments})
        assertArrayEquals(source,requireNotNull(reader.openInputStream(sourceUri)).use{it.readBytes()})
        stage("fresh actual reader Remove unlinked exact attachment once; original file bytes protected by actual history")

        deleteFromReader();val fresh=pageDeleteModal(s,noteId)
        assertNotSame(first,fresh);assertEquals(changed,fresh.note)
        stalePageAction(s,oldDelete,fresh);stalePageAction(s,oldDeleteCancel,fresh)
        previous?.let{(confirm,cancel)->stalePageAction(s,confirm,fresh);stalePageAction(s,cancel,fresh)}
        tap("confirm-delete-note")
        screen.waitUntil(30000){model(s){m->!m.busy&&!m.pageNoteDeletePending&&m.pageNoteDeleteRequest==null&&m.deletedNotes.any{it.id==noteId}&&m.notes.none{it.id==noteId}}}
        val final=Notebook(book.toPath()).snapshot()
        assertEquals(changed,final.deletedNotes.single{it.id==noteId}.note)
        assertEquals(detached.notes.filterNot{it.id==noteId},final.notes)
        assertTrue(final.revisions.any{it.note.id==noteId&&file in it.note.attachments})
        assertArrayEquals(source,requireNotNull(reader.openInputStream(sourceUri)).use{it.readBytes()})
        stage("fresh actual reader Delete moved only exact changed note to durable Bin and kept original attachment history")
    }
    @Test fun testPaperFolderFavoritesAndReaderDestructiveOwners(){
        pageFixture(GrapseeAppearanceStyle.Paper)
        val id=PaperBatchCFixture.uuid(2)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            busyFree(s);actualRouteOwnerTheme(s,GrapseeAppearanceStyle.Paper)
            tap("tab-folders");await("folders-heading");tap("paper-folder-work");await("paper-folder-detail")
            tap("paper-note-options-"+id);val oldMenu=pageMenuDelete();val folderRequest=pageDeleteModal(s,id)
            val folderConfirm=actualAction("confirm-delete-note");val folderCancel=actualAction("cancel-delete-note")
            pageCancel(s);stalePageAction(s,folderConfirm,null);stalePageAction(s,folderCancel,null)
            tap("paper-note-options-"+id);pageMenuDelete();val again=pageDeleteModal(s,id);assertNotSame(folderRequest,again)
            stalePageAction(s,oldMenu,again);stage("old actual Folder Delete opener could not replace the fresh real modal")
            stalePageAction(s,folderConfirm,again);stalePageAction(s,folderCancel,again);pageCancel(s)
            tap("tab-notes");await("home-new-note");tap("tab-more");tap("more-favorites");await("expanded-favorites");busyFree(s)
            stalePageAction(s,oldMenu,null)
            tap("paper-note-options-"+id);pageMenuDelete();val favoriteRequest=pageDeleteModal(s,id);assertNotSame(folderRequest,favoriteRequest)
            stalePageAction(s,folderConfirm,favoriteRequest);stalePageAction(s,folderCancel,favoriteRequest);pageCancel(s)
            tap("favorite-pinned-"+id);await("expanded-detail")
            readerAndDeleteProof(s,true,folderConfirm to folderCancel)
        }
    }
    @Test fun testLegacyReaderDestructiveOwners(){
        pageFixture(GrapseeAppearanceStyle.Legacy)
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            busyFree(s);actualRouteOwnerTheme(s,GrapseeAppearanceStyle.Legacy)
            tap("home-note-"+PaperBatchCFixture.uuid(2));await("detail-options")
            readerAndDeleteProof(s,false,null)
        }
    }

    private fun actualSearchText(s:ActivityScenario<NotesActivity>,value:String){
        await("search-input");node("search-input").performTouchInput{click()}
        screen.waitUntil(15000){nativeIme(s)};node("search-input").performTextReplacement(value);node("search-input").assertTextContains(value)
        hideIme(s);await("expanded-search");tap("search-submit")
        screen.waitUntil(30000){model(s){m->m.expandedDestination==ExpandedDestination.Search&&m.query==value&&!m.busy}}
        await("search-results-ready")
    }
    private fun actualPageRouteModalProof(s:ActivityScenario<NotesActivity>,id:String,label:String,earlier:(()->Boolean)?=null):()->Boolean{
        tap("paper-note-options-"+id);val oldOpener=pageMenuDelete();val old=pageDeleteModal(s,id)
        val oldConfirm=actualAction("confirm-delete-note");val oldCancel=actualAction("cancel-delete-note")
        pageCancel(s);stalePageAction(s,oldConfirm,null);stalePageAction(s,oldCancel,null)
        tap("paper-note-options-"+id);pageMenuDelete();val fresh=pageDeleteModal(s,id);assertNotSame(old,fresh)
        stalePageAction(s,oldOpener,fresh);stalePageAction(s,oldConfirm,fresh);stalePageAction(s,oldCancel,fresh)
        earlier?.let{stalePageAction(s,it,fresh)}
        stage("actual $label result menu, canceled opener, same-owner fresh exact 48dp confirm/cancel proved")
        pageCancel(s);return oldOpener
    }
    @Test fun testPaperAllNotesSearchTagAndCollectionDeleteOwners(){
        pageFixture(GrapseeAppearanceStyle.Paper)
        val id=PaperBatchCFixture.uuid(2)
        // The built-in Favorites row intentionally opens the separate Favorites route.
        // Seed one genuine custom collection only in this disposable fixture so the
        // Collection Detail destructive-owner proof exercises the actual collection route.
        val fixtureBook=Notebook(book.toPath())
        val fixtureBefore=fixtureBook.snapshot()
        val collectionName="Owner proof collection"
        assertTrue(fixtureBefore.collections.none{it.name==collectionName})
        val fixtureAfter=fixtureBook.saveCollection(fixtureBefore,name=collectionName,
            description="Synthetic route ownership fixture",tagIds=listOf("launch","design"),requireAll=true)
        val collection=fixtureAfter.collections.single{it.name==collectionName}
        assertEquals(fixtureBefore,fixtureAfter.copy(collections=fixtureBefore.collections))
        assertEquals(fixtureAfter,Notebook(book.toPath()).snapshot())
        assertEquals(listOf(id),collectionNotes(fixtureAfter,collection.id).map{it.id})
        ActivityScenario.launch(NotesActivity::class.java).use{s->
            busyFree(s);actualRouteOwnerTheme(s,GrapseeAppearanceStyle.Paper)
            tap("tab-more");tap("paper-more-all-notes");await("paper-all-notes")
            val fromAll=actualPageRouteModalProof(s,id,"All Notes")
            tap("paper-search");await("expanded-search")
            actualSearchText(s,"Product Roadmap");await("search-note-"+id)
            val fromSearch=actualPageRouteModalProof(s,id,"Search",fromAll)
            val oldFolderFilter=actualAction("search-filter-folders")
            tap("paper-note-options-"+id);pageMenuDelete();val filteredRequest=pageDeleteModal(s,id)
            val oldFilteredConfirm=actualAction("confirm-delete-note")
            val filteredBefore=model(s){it.snapshot()};val filteredBytes=book.readBytes()
            // A retained actual filter changes the Search result while the dialog is open.
            screen.runOnIdle{oldFolderFilter()};screen.waitForIdle()
            node("search-filter-folders").assertIsSelected()
            assertSame(filteredRequest,model(s){it.pageNoteDeleteRequest})
            node("confirm-delete-note").assertIsNotEnabled()
            realTarget("cancel-delete-note")
            screen.runOnIdle{oldFilteredConfirm()};screen.waitForIdle();busyFree(s)
            assertSame(filteredRequest,model(s){it.pageNoteDeleteRequest})
            assertFalse(model(s){it.pageNoteDeletePending})
            node("confirm-delete-note").assertIsNotEnabled()
            assertEquals(filteredBefore,model(s){it.snapshot()});assertArrayEquals(filteredBytes,book.readBytes())
            stage("actual retained Search confirm rejected after same-route scope excluded note; exact bytes preserved")
            pageCancel(s);tap("search-filter-all");await("search-note-"+id)
            actualPageRouteModalProof(s,id,"Search restored current filter")
            actualSearchText(s,"No matching synthetic owner query xyz")
            screen.waitUntil(30000){!exists("search-note-"+id)}
            stalePageAction(s,fromSearch,null)
            stage("actual changed Search query no longer allowed old result opener")
            tap("tab-tags");await("expanded-tags");tap("tag-chip-launch");await("paper-tag-detail")
            val fromTag=actualPageRouteModalProof(s,id,"Tag",fromSearch)
            tap("tab-more");tap("paper-more-collections");await("paper-collections-library")
            tap("paper-collection-"+collection.id);await("paper-collection-detail")
            screen.waitUntil(30000){model(s){m->m.expandedDestination==ExpandedDestination.Collection(collection.id)&&!m.busy}}
            assertEquals(listOf(id),model(s){m->collectionNotes(m.snapshot(),collection.id).map{it.id}})
            val fromCollection=actualPageRouteModalProof(s,id,"Collection",fromTag)
            tap("tab-more");tap("paper-more-all-notes");await("paper-all-notes");busyFree(s)
            stalePageAction(s,fromCollection,null)
            val before=Notebook(book.toPath()).snapshot();val note=before.notes.single{it.id==id}
            tap("paper-note-options-"+id);pageMenuDelete();val current=pageDeleteModal(s,id);assertEquals(note,current.note)
            stalePageAction(s,fromAll,current)
            tap("confirm-delete-note")
            screen.waitUntil(30000){model(s){m->!m.busy&&!m.pageNoteDeletePending&&m.pageNoteDeleteRequest==null&&m.deletedNotes.any{it.id==id}}}
            val after=Notebook(book.toPath()).snapshot()
            assertEquals(note,after.deletedNotes.single{it.id==id}.note);assertEquals(before.notes.filterNot{it.id==id},after.notes)
            stage("fresh actual All Notes Delete moved only its exact note to real durable Bin")
        }
    }
}
