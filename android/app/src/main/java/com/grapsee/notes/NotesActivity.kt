package com.grapsee.notes

import android.app.Application
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.content.Intent
import android.content.SharedPreferences
import android.Manifest
import android.content.pm.PackageManager
import android.media.MediaRecorder
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import android.net.Uri
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import java.util.UUID
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class NotesActivity : ComponentActivity() {
    private var recorder:MediaRecorder?=null
    private var voiceFile:File?=null
    private var voiceDraft:String?=null
    private var voiceModel:NotesModel?=null
    private var reminderModel:NotesModel?=null
    private fun mediaFile(extension:String):File=File(File(filesDir,"editor-media").apply{mkdirs()},UUID.randomUUID().toString()+"."+extension)
    private fun mediaUri(file:File):Uri=FileProvider.getUriForFile(this,packageName+".editorfiles",file)
    private fun pickedAttachment(uri:Uri,model:NotesModel):NoteAttachment {
        // Claim before acquiring the real app-wide grant. Another live
        // editor cannot release this URI between acquisition and association.
        model.claimPickerUri(uri.toString()){
            contentResolver.takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        var name=uri.lastPathSegment?:"Attachment"
        var size=0L
        contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE),null,null,null)?.use{c->
            if(c.moveToFirst()){
                val i=c.getColumnIndex(OpenableColumns.DISPLAY_NAME);val j=c.getColumnIndex(OpenableColumns.SIZE)
                if(i>=0&&!c.isNull(i))name=c.getString(i)
                if(j>=0&&!c.isNull(j))size=c.getLong(j).coerceAtLeast(0)
            }
        }
        val mime=contentResolver.getType(uri)?.ifBlank{"application/octet-stream"}?:"application/octet-stream"
        return NoteAttachment(UUID.randomUUID().toString(),name.ifBlank{"Attachment"},mime,size,uri.toString(),addedAt=System.currentTimeMillis(),sourceKind=if(mime.startsWith("image/"))NoteAttachmentKind.IMAGE else NoteAttachmentKind.FILE)
    }
    @Suppress("DEPRECATION")
    private fun startVoice(model:NotesModel,draftId:String){
        if(model.draft?.draftId!=draftId||model.busy||recorder!=null)return
        val file=mediaFile("m4a")
        var candidate:MediaRecorder?=null
        try{
            val r=if(android.os.Build.VERSION.SDK_INT>=31)MediaRecorder(this)else MediaRecorder()
            candidate=r
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setOutputFile(file.absolutePath)
            r.prepare();r.start()
            recorder=r;voiceFile=file;voiceDraft=draftId;voiceModel=model;model.isRecordingVoice=true
        }catch(_:Exception){
            runCatching{candidate?.release()};file.delete()
            Toast.makeText(this,"Voice recording is unavailable.",Toast.LENGTH_SHORT).show()
        }
    }
    private fun stopVoice(){
        val r=recorder?:return
        val file=voiceFile;val id=voiceDraft;val model=voiceModel
        recorder=null;voiceFile=null;voiceDraft=null;voiceModel=null
        val saved=runCatching{r.stop()}.isSuccess
        runCatching{r.release()}
        model?.isRecordingVoice=false
        if(saved&&file!=null&&file.length()>0&&id!=null&&model!=null){
            try{
                model.addDraftAttachment(id,NoteAttachment(UUID.randomUUID().toString(),"Voice recording.m4a","audio/mp4",file.length(),mediaUri(file).toString(),addedAt=System.currentTimeMillis(),sourceKind=NoteAttachmentKind.AUDIO))
            }catch(_:Exception){file.delete();Toast.makeText(this,"Couldn't keep the recording.",Toast.LENGTH_SHORT).show()}
        }else{file?.delete();Toast.makeText(this,"No recording was saved.",Toast.LENGTH_SHORT).show()}
    }
    override fun onStop(){stopVoice();reminderModel?.checkpointActiveRecoveryNow();super.onStop()}
    override fun onResume(){super.onResume();reminderModel?.takeIf{it.readable}?.paperReminders?.refresh()}
    override fun onNewIntent(intent:Intent){
        super.onNewIntent(intent);setIntent(intent)
        reminderModel?.acceptPaperReminderIntent(intent)
    }
    override fun onDestroy(){stopVoice();super.onDestroy()}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Preserve real Android navigation controls while the Home backdrop extends behind them.
        if (android.os.Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        val model = ViewModelProvider(this)[NotesModel::class.java]
        reminderModel=model
        if(savedInstanceState==null)model.acceptPaperReminderIntent(intent)
        val picker=registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val noteId=model.pendingAttachment
            model.pendingAttachment=null
            if(uri!=null && noteId!=null) {
                try {
                    model.addAttachment(noteId,pickedAttachment(uri,model))
                } catch (_:Exception) {
                    model.discardUnusedGrant(uri.toString())
                    Toast.makeText(this,"Couldn't keep this attachment.",Toast.LENGTH_SHORT).show()
                }finally{model.finishPickerClaim(uri.toString())}
            }
        }
        val draftPicker=registerForActivityResult(ActivityResultContracts.OpenDocument()){uri->
            val id=model.pendingDraftPickerId;val token=model.pendingDraftPickerToken
            model.pendingDraftPickerId=null;model.pendingDraftPickerToken=null
            try{
                val attachment=if(uri!=null&&id!=null)try{pickedAttachment(uri,model)}catch(_:Exception){
                    Toast.makeText(this,"Couldn't keep this attachment.",Toast.LENGTH_SHORT).show();null
                }else null
                if(id!=null)model.finishMediaHandoff("picker",id,token,attachment)
            }finally{if(uri!=null&&id!=null)model.finishPickerClaim(uri.toString())}
        }
        val scanContract=object:ActivityResultContracts.TakePicture(){
            override fun createIntent(context:android.content.Context,input:Uri):Intent =
                super.createIntent(context,input).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    .apply{clipData=android.content.ClipData.newRawUri("Document photo",input)}
        }
        val scan=registerForActivityResult(scanContract){success->
            val path=model.pendingScanPath;val id=model.pendingScanDraftId;val token=model.pendingScanToken
            model.pendingScanPath=null;model.pendingScanDraftId=null;model.pendingScanToken=null
            val file=path?.let{File(it)}
            if(success&&file!=null&&id!=null&&file.isFile&&file.length()>0){
                val attachment=try{NoteAttachment(UUID.randomUUID().toString(),"Document photo.jpg","image/jpeg",file.length(),mediaUri(file).toString(),addedAt=System.currentTimeMillis(),sourceKind=NoteAttachmentKind.SCAN)}
                catch(_:Exception){file.delete();Toast.makeText(this,"Couldn't keep the document photo.",Toast.LENGTH_SHORT).show();null}
                model.finishMediaHandoff("scan",id,token,attachment)
            }else {file?.delete();if(id!=null)model.finishMediaHandoff("scan",id,token,null)}
        }
        val microphone=registerForActivityResult(ActivityResultContracts.RequestPermission()){granted->
            val id=model.pendingVoiceDraftId;model.pendingVoiceDraftId=null
            if(granted&&id!=null)startVoice(model,id)
            else if(!granted)Toast.makeText(this,"Microphone permission is needed to record audio.",Toast.LENGTH_SHORT).show()
        }
        // Append this to established result registrations so a pending
        // attachment/scan/voice result retains its prior launcher identity.
        val customCoverPicker=registerForActivityResult(ActivityResultContracts.OpenDocument()){uri->
            model.finishCustomCoverPicker(uri)
        }
        // Appended result registration preserves all established picker IDs.
        // A permission prompt can originate only in the explicit setup/retry.
        val reminderPermission=registerForActivityResult(ActivityResultContracts.RequestPermission()){granted->
            model.paperReminders.permissionResult(granted)
        }
        val requestReminderPermission:(PaperReminder?)->Unit={reminder->
            if(android.os.Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){
                model.paperReminders.preparePermission(reminder)
                try{reminderPermission.launch(Manifest.permission.POST_NOTIFICATIONS)}catch(_:Exception){model.paperReminders.permissionResult(false)}
            }else model.paperReminders.refresh()
        }
        val openReminderSettings:()->Unit={
            try{startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,packageName))}
            catch(_:Exception){Toast.makeText(this,"Notification settings are unavailable.",Toast.LENGTH_SHORT).show()}
        }
        // Append to the existing actual Activity result registrations. A
        // CreateDocument request is launched only for an explicit export tap.
        val notebookExportPicker=registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")){uri->
            model.finishPaperNotebookExportPicker(uri)
        }
        setContent {
            val exportState=model.paperNotebookExport.state
            LaunchedEffect(exportState.token,exportState.phase,model.expandedDestination){
                val token=exportState.token
                if(token!=null&&exportState.phase==PaperNotebookExportPhase.READY&&model.claimPaperNotebookExportPicker(token)){
                    try{notebookExportPicker.launch(PAPER_NOTEBOOK_EXPORT_NAME)}
                    catch(_:Exception){model.failPaperNotebookExportPicker(token)}
                }
            }
            // Collect the VM's actual presentation state at the Activity root,
            // rather than relying on an implicit child snapshot read to switch
            // from the preserved Detail route into the drawing workspace.
            val activeDrawing by model.drawingPresentation.collectAsState()
            // A legitimate delivered reminder opens its actual note only
            // when the user's current draft/drawing/recovery is safe.
            val pendingDetailPicker by model.pendingAttachmentPresentation.collectAsState()
            LaunchedEffect(model.pendingPaperReminderIntent,model.readable,model.busy,model.draft?.draftId,activeDrawing,
                model.showRecoveryPrompt,model.activeRecoveryPrompt,pendingDetailPicker,model.reminderDrawingOpenPending){
                model.openPendingPaperReminder()
            }
            val dark = model.appearanceMode.resolveDark(isSystemInDarkTheme())
            val paper = model.appearanceStyle == GrapseeAppearanceStyle.Paper
            val palette = if (dark) darkColorScheme(primary = Color(0xffa1cfbb))
                          else lightColorScheme(primary = Color(0xff285f4d))
            // The genuine platform may temporarily fit the editor's root
            // between the actual system bars when its keyboard is dismissed.
            // Paint only the exposed app-owned window backdrop for this Paper
            // route, preserving the user's explicit writing surface if chosen.
            val activeDraft=model.draft
            val paperEditor=paper&&activeDraft!=null
            val editorBackdrop=if(paperEditor&&activeDraft!=null){
                val colors=noteWritingColors(model.noteTheme(activeDraft.themeIndex),dark,activeDraft.checklist,activeDraft.paperColor,activeDraft.penColor)
                if(colors.customBackground)colors.background else GrapseePaperPalette(dark).background
            }else null
            DisposableEffect(editorBackdrop){
                val previous=window.decorView.background
                if(editorBackdrop!=null)window.setBackgroundDrawable(ColorDrawable(editorBackdrop.toArgb()))
                onDispose{if(editorBackdrop!=null)window.setBackgroundDrawable(previous)}
            }
            SideEffect {
                // The OS still paints its actual status and navigation icons.
                // The optional writing surface can differ from the app mode.
                val lightBars=editorBackdrop?.let{noteContrast(Color.Black,it)>=noteContrast(Color.White,it)}?:!dark
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    isAppearanceLightStatusBars = lightBars
                    isAppearanceLightNavigationBars = lightBars
                }
            }
            // Do not key/recreate the route, draft, or drawing session on mode
            // changes. Preserve the legacy colour scheme for the other screens.
            val physicalDensity=androidx.compose.ui.platform.LocalDensity.current
            val effectiveDensity=if(paper)androidx.compose.ui.unit.Density(physicalDensity.density,physicalDensity.fontScale*listOf(.9f,1f,1.15f)[model.paperTextSize])else physicalDensity
            CompositionLocalProvider(LocalGrapseePaper provides paper, LocalNotesDark provides dark,
                androidx.compose.ui.platform.LocalDensity provides effectiveDensity,LocalPaperShowCovers provides (!paper||model.paperShowCovers),LocalPaperIllustrations provides (!paper||model.paperShowIllustrations),
                LocalPaperReminderPermission provides requestReminderPermission,LocalPaperReminderSettings provides openReminderSettings) {
            MaterialTheme(colorScheme = palette) { NotesScreen(model,drawing=activeDrawing,
                onPickAttachment=pick@{ id->
                    if(model.pendingAttachment!=null||model.busy||!model.readable||model.notes.none{it.id==id})return@pick
                    model.pendingAttachment=id
                    try { picker.launch(arrayOf("*/*")) } catch(_:Exception) {
                        model.pendingAttachment=null
                        Toast.makeText(this,"No document picker is available.",Toast.LENGTH_SHORT).show()
                    }
                },
                onPickDraftAttachment=pickDraft@{images->
                    val id=model.draft?.draftId?:return@pickDraft
                    if(model.busy||model.isRecordingVoice||model.pendingDraftPickerId!=null)return@pickDraft
                    model.prepareMediaHandoff("picker",id){token->
                        model.pendingDraftPickerId=id;model.pendingDraftPickerToken=token
                        try{draftPicker.launch(arrayOf(if(images)"image/*" else "*/*"))}
                        catch(_:Exception){model.pendingDraftPickerId=null;model.pendingDraftPickerToken=null;model.finishMediaHandoff("picker",id,token,null);Toast.makeText(this,"No document picker is available.",Toast.LENGTH_SHORT).show()}
                    }
                },
                onPickCover={
                    // Explicitly invoked from the cover chooser only. The
                    // selected image is normalized into a private bounded copy.
                    model.prepareCustomCoverPicker{
                        customCoverPicker.launch(arrayOf("image/*"))
                    }
                },
                onScan=scanDraft@{
                    val id=model.draft?.draftId?:return@scanDraft
                    if(model.busy||model.isRecordingVoice||model.pendingScanPath!=null)return@scanDraft
                    model.prepareMediaHandoff("scan",id){token->
                        var file:File?=null
                        try{
                            val target=mediaFile("jpg");file=target
                            model.pendingScanPath=target.absolutePath;model.pendingScanDraftId=id;model.pendingScanToken=token
                            scan.launch(mediaUri(target))
                        }catch(_:Exception){
                            model.pendingScanPath=null;model.pendingScanDraftId=null;model.pendingScanToken=null;file?.delete()
                            model.finishMediaHandoff("scan",id,token,null,
                                failure="No camera is available for a document photo. Your draft is still here.")
                        }
                    }
                },
                onVoice=voice@{
                    if(recorder!=null){stopVoice();return@voice}
                    val id=model.draft?.draftId?:return@voice
                    if(model.busy)return@voice
                    if(checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED)startVoice(model,id)
                    else {model.pendingVoiceDraftId=id;try{microphone.launch(Manifest.permission.RECORD_AUDIO)}
                        catch(_:Exception){model.pendingVoiceDraftId=null;Toast.makeText(this,"Microphone permission is unavailable.",Toast.LENGTH_SHORT).show()}}
                },
                onOpenAttachment=openAttachment@{ attachment->
                    if(model.openDrawingAttachment(attachment))return@openAttachment
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(attachment.uri),attachment.mime)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                    } catch(_:Exception) { Toast.makeText(this,"No app can open this attachment.",Toast.LENGTH_SHORT).show() }
                }) }
            }
        }
    }
}

sealed interface ExpandedDestination {
    data object CreateFolder:ExpandedDestination
    data class FolderAppearance(val id:String):ExpandedDestination
    data class CreateTag(val id:String?=null):ExpandedDestination
    data class CreateCollection(val id:String?=null):ExpandedDestination
    data object CollectionsLibrary:ExpandedDestination
    data object AllNotes:ExpandedDestination
    data object Archive:ExpandedDestination
    data object Bin:ExpandedDestination
    data class History(val noteId:String):ExpandedDestination
    data object Notifications:ExpandedDestination
    data object Settings:ExpandedDestination
    data object Appearance:ExpandedDestination
    data class Reminder(val noteId:String):ExpandedDestination
    data object Create:ExpandedDestination
    data object Attachments:ExpandedDestination
    data class AttachmentPreview(val noteId:String,val attachmentId:String,val sort:Int=0):ExpandedDestination
    data object Templates:ExpandedDestination
    data class ShareNote(val id:String):ExpandedDestination
    data class MoveNote(val id:String):ExpandedDestination
    data object Search:ExpandedDestination
    data object Tags:ExpandedDestination
    data class Collection(val id:String):ExpandedDestination
    data object Favorites:ExpandedDestination
    data object More:ExpandedDestination
    data object DraftDesk:ExpandedDestination
    data object FolderLibrary:ExpandedDestination
    data class Folder(val id:String):ExpandedDestination
    data class Detail(val id:String):ExpandedDestination
    fun saveValue():String=when(this){
        is FolderAppearance->"folderAppearance:$id"
        CreateFolder->"createFolder";Search->"search";Tags->"tags";Favorites->"favorites";More->"more";DraftDesk->"draftDesk";FolderLibrary->"folderLibrary"
        is CreateTag->if(id==null)"createTag"else"createTag:$id"
        is CreateCollection->if(id==null)"createCollection"else"createCollection:$id"
        CollectionsLibrary->"collectionsLibrary"
        AllNotes->"allNotes";Archive->"archive";Bin->"bin";is History->"history:$noteId";Notifications->"notifications";Settings->"settings";Appearance->"appearance";is Reminder->"reminder:$noteId";Create->"createPaper"
        Attachments->"attachments";Templates->"templates";is ShareNote->"shareNote:$id";is AttachmentPreview->"attachmentPreview:$noteId:$attachmentId:$sort"
        is MoveNote->"moveNote:$id"
        is Collection->"collection:"+id
        is Detail->"detail:"+id
        is Folder->"folder:"+id
    }
    companion object {
        fun restoreValue(value:String):ExpandedDestination?=when {
            value=="createFolder"->CreateFolder
            value.startsWith("folderAppearance:")&&value.length>17->FolderAppearance(value.substringAfter(':'))
            value=="createTag"->CreateTag()
            value.startsWith("createTag:")&&value.length>10->CreateTag(value.substringAfter(':'))
            value=="createCollection"->CreateCollection()
            value.startsWith("createCollection:")&&value.length>17->CreateCollection(value.substringAfter(':'))
            value=="collectionsLibrary"->CollectionsLibrary
            value=="allNotes"->AllNotes
            value=="archive"->Archive
            value=="bin"->Bin
            value=="notifications"->Notifications
            value=="settings"->Settings
            value=="appearance"->Appearance
            value=="createPaper"->Create
            value.startsWith("history:")&&value.length>8->History(value.substringAfter(':'))
            value.startsWith("reminder:")&&value.length>9->Reminder(value.substringAfter(':'))
            value=="attachments"->Attachments
            value=="templates"->Templates
            value.startsWith("shareNote:")&&value.length>10->ShareNote(value.substringAfter(':'))
            value.startsWith("attachmentPreview:")->value.split(':').takeIf{it.size in 3..4&&it[1].isNotBlank()&&it[2].isNotBlank()}?.let{AttachmentPreview(it[1],it[2],it.getOrNull(3)?.toIntOrNull()?.coerceIn(0,2)?:0)}
            value.startsWith("moveNote:")&&value.length>9->MoveNote(value.substringAfter(':'))
            value=="search"->Search
            value=="tags"->Tags
            value=="favorites"->Favorites
            value=="more"->More
            value=="draftDesk"->DraftDesk
            value=="folderLibrary"->FolderLibrary
            value.startsWith("collection:")&&value.length>11->Collection(value.substringAfter(':'))
            value.startsWith("detail:")&&value.length>7->Detail(value.substringAfter(':'))
            value.startsWith("folder:")&&value.length>7->Folder(value.substringAfter(':'))
            else->null
        }
    }
}


enum class NotesMutationState { RUNNING, SUCCEEDED, FAILED }
internal data class PaperFolderCreateReceipt(val sequence:Long,val id:String)
internal data class PaperCatalogCreateReceipt(val kind:String,val sequence:Long,val id:String)
data class NotesMutationReceipt(val sequence:Long,val operation:String,val target:String?,val state:NotesMutationState)
internal data class NotesDrawingSession(
    val engine:DrawingEngine,
    val original:Note?=null,
    val baseline:DrawingDocument=engine.document,
    /** Location is captured only for a new unsaved drawing opened from Create. */
    val initialFolderId:String?=null
)
class NotesModel(app: Application, private val savedState:SavedStateHandle) : AndroidViewModel(app) {
    private val appearancePreferences = app.getSharedPreferences("grapsee.appearance", android.content.Context.MODE_PRIVATE)
    internal var appearanceStyle by mutableStateOf(readAppearanceStyle()); private set
    internal var appearanceMode by mutableStateOf(readAppearanceMode()); private set
    private fun readAppearanceStyle() = GrapseeAppearanceStyle.fromStored(appearancePreferences.all["style"] as? String)
    private fun readAppearanceMode() = GrapseeAppearanceMode.fromStored(appearancePreferences.all["mode"] as? String)
    private val appearanceListener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == null || key == "style") appearanceStyle = readAppearanceStyle()
        if (key == null || key == "mode") appearanceMode = readAppearanceMode()
    }
    init { appearancePreferences.registerOnSharedPreferenceChangeListener(appearanceListener) }
    // The future Appearance settings use these independent preferences.
    // They do not mutate authored note themes or the offline notebook.
    internal fun setAppearanceStyle(style: GrapseeAppearanceStyle) {
        appearanceStyle = style
        appearancePreferences.edit().putString("style", style.storedValue).apply()
    }
    internal fun setAppearanceMode(mode: GrapseeAppearanceMode) {
        appearanceMode = mode
        appearancePreferences.edit().putString("mode", mode.storedValue).apply()
    }
    private val draftDeskPreferences=app.getSharedPreferences("paper-draft-desk",android.content.Context.MODE_PRIVATE)
    internal var paperDraftDeskShowPreview by mutableStateOf(draftDeskPreviewEnabled(draftDeskPreferences.all["show-body-preview"]));private set
    private val paperProfilePreferences=app.getSharedPreferences("paper-profile",android.content.Context.MODE_PRIVATE)
    private val initialPaperPreferences=PaperStoredPreferences.fromValues(appearancePreferences.all,paperProfilePreferences.all)
    internal var paperDisplayName by mutableStateOf(initialPaperPreferences.displayName);private set
    internal var paperTextSize by mutableIntStateOf(initialPaperPreferences.textSize);private set
    internal var paperDefaultGrid by mutableStateOf(initialPaperPreferences.defaultGrid);private set
    internal var paperShowCovers by mutableStateOf(initialPaperPreferences.showCovers);private set
    internal var paperShowIllustrations by mutableStateOf(initialPaperPreferences.showIllustrations);private set
    internal var paperEditorFormatting by mutableStateOf(initialPaperPreferences.editorFormatting);private set
    internal var paperOcrLanguage by mutableStateOf(initialPaperPreferences.ocrLanguage);private set
    internal fun setPaperDisplayName(name:String){paperDisplayName=name.trim().takeCompleteGraphemes(120);paperProfilePreferences.edit().putString("display-name",paperDisplayName).apply()}
    internal fun setPaperTextSize(value:Int){paperTextSize=value.coerceIn(0,2);appearancePreferences.edit().putInt("paper-text-size",paperTextSize).apply()}
    internal fun setPaperGrid(value:Boolean){paperDefaultGrid=value;appearancePreferences.edit().putBoolean("paper-grid",value).apply()}
    internal fun setPaperCovers(value:Boolean){paperShowCovers=value;appearancePreferences.edit().putBoolean("paper-covers",value).apply()}
    internal fun setPaperIllustrations(value:Boolean){paperShowIllustrations=value;appearancePreferences.edit().putBoolean("paper-illustrations",value).apply()}
    internal fun setPaperEditorFormatting(value:Boolean){paperEditorFormatting=value;appearancePreferences.edit().putBoolean("paper-direct-formatting",value).apply()}
    internal fun setPaperOcrLanguage(value:String){if(value in setOf("eng","ben","eng+ben")){paperOcrLanguage=value;appearancePreferences.edit().putString("paper-ocr-language",value).apply()}}
    internal val deskBridge=PaperDeskNoteBridge(app)
    private val book = Notebook(app.filesDir.toPath().resolve("notes-v1.json")).also{it.deskBeforeWrite=deskBridge::before}
    internal fun <T> withExactDeskNotebook(expected:NotebookSnapshot,action:()->T):T=book.withDeskExpected(expected,action)
    internal fun linkDeskChecklistRows(expected:NotebookSnapshot,n:Note,expectedRev:Long){
        if(busy||!readable||snapshot()!=expected||expandedDestination!=ExpandedDestination.DraftDesk)return
        val database=PaperDeskDatabase.get(getApplication<Application>())
        perform("link-checklist-rows",n.id){val out=withContext(Dispatchers.IO){book.withDeskExpected(expected){
            require(database.currentRevision()==expectedRev);book.linkOrdinaryRows(expected,n).also{deskBridge.reconcile(it)}
        }};publish(out)}
    }
    internal fun applyDeskTask(expected:NotebookSnapshot,n:Note,id:String,stage:String,due:String?,deskRev:Long){
        if(busy||!readable||snapshot()!=expected||expandedDestination!=ExpandedDestination.DraftDesk)return
        val database=PaperDeskDatabase.get(getApplication<Application>())
        perform("desk-task",id){
            val next=withContext(Dispatchers.IO){book.withDeskExpected(expected){
                require(database.currentRevision()==deskRev);val t=deskBridge.tasks(n).single{it.id==id}
                if(t.checked==(stage=="done")){deskBridge.setTaskMeta(n,deskRev,id,stage,due);expected}
                else{val out=book.setDeskTask(expected,n,t.line,stage,due,id);deskBridge.reconcile(out);out}
            }};publish(next)
        }
    }

    internal val paperNotebookExport=PaperNotebookExportController(app,book,viewModelScope)
    private var pendingNotebookExportPicker:String?
        get()=savedState["paper.notebook-export-picker"]
        set(value){savedState["paper.notebook-export-picker"]=value}
    private fun paperNotebookExportRouteIsCurrent()=expandedDestination==ExpandedDestination.Settings&&readable&&!busy&&draft==null&&drawingSession==null&&!showRecoveryPrompt&&activeRecoveryPrompt==null
    internal val paperNotebookExportAwaitingRestoredPicker:Boolean
        get()=pendingNotebookExportPicker!=null&&paperNotebookExport.state.phase==PaperNotebookExportPhase.IDLE
    internal val paperNotebookExportCanStart:Boolean
        get()=paperNotebookExportRouteIsCurrent()&&pendingNotebookExportPicker==null&&paperNotebookExport.state.phase==PaperNotebookExportPhase.IDLE
    internal fun preparePaperNotebookExport():Boolean{
        if(!paperNotebookExportCanStart)return false
        return paperNotebookExport.prepare(snapshot())
    }
    internal fun claimPaperNotebookExportPicker(token:String):Boolean{
        if(!paperNotebookExportRouteIsCurrent()||pendingNotebookExportPicker!=null){paperNotebookExport.cancelUnwritten();return false}
        if(!paperNotebookExport.claimPicker(token))return false
        pendingNotebookExportPicker=token;return true
    }
    internal fun finishPaperNotebookExportPicker(uri:Uri?){
        val token=pendingNotebookExportPicker;pendingNotebookExportPicker=null
        paperNotebookExport.destination(token,uri,paperNotebookExportRouteIsCurrent())
    }
    internal fun failPaperNotebookExportPicker(token:String){
        if(pendingNotebookExportPicker==token){pendingNotebookExportPicker=null;paperNotebookExport.pickerFailed(token)}
    }
    internal val paperReminders=PaperReminderController(app,viewModelScope)
    internal var pendingPaperReminderIntent by mutableStateOf<Intent?>(null);private set
    private var pendingReminderReloaded=false
    internal fun acceptPaperReminderIntent(intent:Intent){
        if(intent.action==PaperReminderService.OPEN_ACTION&&intent.data!=null){
            pendingReminderReloaded=false
            pendingPaperReminderIntent=Intent(intent.action).setData(intent.data)
        }
    }
    private fun reminderNavigationSafe()=readable&&!busy&&draft==null&&drawingSession==null&&!drawingOpenPending&&!showRecoveryPrompt&&activeRecoveryPrompt==null&&pendingAttachment==null
    internal suspend fun openPendingPaperReminder(){
        val intent=pendingPaperReminderIntent?:return
        if(!reminderNavigationSafe())return
        val target=paperReminders.resolve(intent)
        if(pendingPaperReminderIntent!==intent||!reminderNavigationSafe())return
        if(target==null){pendingPaperReminderIntent=null;return}
        // A note committed by another window may exist on disk but not in
        // this snapshot yet. Reload once without replacing active work.
        if(notes.none{it.id==target}){
            if(!pendingReminderReloaded){pendingReminderReloaded=true;reload()}else pendingPaperReminderIntent=null
            return
        }
        pendingPaperReminderIntent=null
        showExpanded(ExpandedDestination.Detail(target))
        if(expandedDestination==ExpandedDestination.Detail(target))paperReminders.acknowledge(intent)
    }
    internal fun openPaperReminderNote(noteId:String,reminderId:String,expectedReceipt:String):Boolean{
        if(!reminderNavigationSafe()||notes.none{it.id==noteId})return false
        val reminder=paperReminders.items.firstOrNull{it.id==reminderId&&it.noteId==noteId&&it.status!=PaperReminderStatus.CANCELED}?:return false
        showExpanded(ExpandedDestination.Detail(noteId))
        val opened=expandedDestination==ExpandedDestination.Detail(noteId)
        if(opened&&reminder.hasUnread&&reminder.receiptGeneration()==expectedReceipt)paperReminders.acknowledge(reminderId,expectedReceipt)
        return opened
    }
    private val draftStore=DraftFileStore(app.filesDir.toPath().resolve("saved-editor-draft.json"))
    internal var noteCatalog by mutableStateOf<NotePersonalizationCatalog?>(null);private set
    internal fun noteTheme(index:Int?):NoteTheme?=noteCatalog?.themes?.firstOrNull{it.index==index}
    var noteCatalogError by mutableStateOf<String?>(null);private set
    internal var paperTemplateRecipes by mutableStateOf<Map<String,PaperTemplateRecipe>>(emptyMap());private set
    private fun loadNoteCatalog(){
        viewModelScope.launch{
            try{
                noteCatalog=withContext(Dispatchers.IO){
                    val bytes=getApplication<Application>().assets.open("note-personalization.json").use{it.readBytes()}
                    val json=Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString()
                    parseNotePersonalizationCatalog(json)
                }
                val actual=noteCatalog?:return@launch
                paperTemplateRecipes=withContext(Dispatchers.IO){
                    val json=getApplication<Application>().assets.open("template-definitions-v1.json").use{it.readBytes()}
                    loadPaperTemplateRecipes(json,actual.templates+paperAdditionalTemplates)
                }
                noteCatalogError=null
            }catch(e:CancellationException){throw e}
            catch(_:Exception){noteCatalogError="Note themes and templates could not be opened."}
        }
    }
    // Deliberately distinct from the user's explicit Save Draft checkpoint.
    private val handoffStore=DraftFileStore(app.filesDir.toPath().resolve("handoff-editor-draft.json"))
    // Ordinary interrupted editing is a distinct app-private recovery slot.
    // The actual explicit Save Draft and media checkpoints remain authoritative
    // for their existing actions; an unresolved older journal is never evicted.
    private val activeRecoveryStore=ActiveDraftRecoveryStore(app.filesDir.toPath().resolve("editor-active-recovery.json"))
    private val activeRecoveryMutex=Mutex()
    private var activeRecoveryDriver:ActiveDraftRecoveryDriver?=null
    private var activeRecoveryDebounce:Job?=null
    private var activeRecoveryPaused=false
    private var activeRecoveryLater=false
    private var activeRecoveryReviewRequest:Any?=null
    internal var activeRecoveryRead by activeRecoveryReadState();private set
    internal var activeRecoveryPrompt by mutableStateOf<ActiveRecoveryPrompt?>(null);private set
    internal var activeEditorRecoveryStatus by mutableStateOf<ActiveEditorRecoveryStatus>(ActiveEditorRecoveryStatus.Idle);private set
    internal var activeRecoveryLastDurable by mutableStateOf<ActiveDraftRecovery?>(null);private set
    private fun activeRecoverySameOwner(driver:ActiveDraftRecoveryDriver,shown:Draft):Boolean=
        activeRecoveryDriver===driver&&draft?.draftId==shown.draftId
    private fun publishActiveRecoveryResult(driver:ActiveDraftRecoveryDriver,shown:Draft,result:ActiveRecoveryWrite,mediaKept:Boolean=false){
        if(!activeRecoverySameOwner(driver,shown))return
        if(result.state==ActiveRecoveryWriteState.DURABLE)activeRecoveryLastDurable=result.record
        if(result.state==ActiveRecoveryWriteState.DURABLE&&draft!==shown){
            activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Waiting;return
        }
        activeEditorRecoveryStatus=when(result.state){
            ActiveRecoveryWriteState.DURABLE->result.record?.let{ActiveEditorRecoveryStatus.Durable(it)}?:ActiveEditorRecoveryStatus.Failed
            ActiveRecoveryWriteState.UNCHANGED->if(mediaKept)ActiveEditorRecoveryStatus.MediaKept else ActiveEditorRecoveryStatus.Idle
            ActiveRecoveryWriteState.OCCUPIED->if(mediaKept)ActiveEditorRecoveryStatus.MediaKept else ActiveEditorRecoveryStatus.EarlierCopyKept
            ActiveRecoveryWriteState.CHANGED->if(mediaKept)ActiveEditorRecoveryStatus.MediaKept else ActiveEditorRecoveryStatus.Changed
            ActiveRecoveryWriteState.FAILED->if(mediaKept)ActiveEditorRecoveryStatus.MediaKept else ActiveEditorRecoveryStatus.Failed
        }
    }
    private fun beginActiveRecoveryDriver(value:Draft){
        activeRecoveryDebounce?.cancel()
        activeRecoveryDriver=ActiveDraftRecoveryDriver(activeRecoveryStore,draftStore,handoffStore,value.draftId)
        activeRecoveryPrompt=null;activeRecoveryLastDurable=null
        activeEditorRecoveryStatus=if(activeRecoveryRead is ActiveRecoveryRead.Available||activeRecoveryRead==ActiveRecoveryRead.Unreadable)
            ActiveEditorRecoveryStatus.EarlierCopyKept else ActiveEditorRecoveryStatus.Idle
    }
    // A debounce can be canceled, but an already begun actual IO operation is
    // never canceled to make newer input look saved. The same mutex serializes
    // true Save/Discard and media operations with those writes.
    private fun scheduleActiveRecovery(shown:Draft?,immediate:Boolean=false){
        activeRecoveryDebounce?.cancel();activeRecoveryDebounce=null
        val driver=activeRecoveryDriver?:return
        if(shown==null||activeRecoveryPaused||!activeRecoverySameOwner(driver,shown)||(!shown.changed&&activeEditorRecoveryStatus==ActiveEditorRecoveryStatus.Idle))return
        if(activeEditorRecoveryStatus==ActiveEditorRecoveryStatus.Idle||activeEditorRecoveryStatus is ActiveEditorRecoveryStatus.Durable)
            activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Waiting
        activeRecoveryDebounce=viewModelScope.launch{
            if(!immediate)kotlinx.coroutines.delay(350)
            if(activeRecoveryPaused||draft!==shown||!activeRecoverySameOwner(driver,shown))return@launch
            // This inner job is not the cancelable debounce job.
            viewModelScope.launch{
                activeRecoveryMutex.withLock{
                    if(activeRecoveryPaused||draft!==shown||!activeRecoverySameOwner(driver,shown))return@withLock
                    val saved=savedDraft;val media=handoffRecord
                    if(savedDraftBroken||handoffBroken||savedCheckpointConflict||handoffCheckpointConflict){
                        activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Changed;return@withLock
                    }
                    val result=withContext(Dispatchers.IO){driver.checkpoint(shown,saved,media)}
                    // A genuine retained media checkpoint remains visible
                    // after this ordinary debounce even when an earlier
                    // journal still owns the independent recovery slot.
                    publishActiveRecoveryResult(driver,shown,result,mediaKept=verifiedOccupiedMediaKept(result,shown,media))
                }
            }
        }
    }
    internal fun checkpointActiveRecoveryNow(){scheduleActiveRecovery(draft,immediate=true)}
    private suspend fun <T> withActiveRecoveryPaused(action:suspend ()->T):T{
        activeRecoveryPaused=true;activeRecoveryDebounce?.cancel();activeRecoveryDebounce=null
        return try{activeRecoveryMutex.withLock{action()}}finally{
            activeRecoveryPaused=false;draft?.let{scheduleActiveRecovery(it)}
        }
    }
    private fun performWithActiveRecoveryPaused(operation:String,target:String?,action:suspend ()->Unit){
        perform(operation,target){withActiveRecoveryPaused(action)}
    }
    private suspend fun <T> guardActiveCheckpointMutation(affectedDraftIds:Set<String>,replacingExistingBase:Boolean,action:()->T):T{
        val driver=activeRecoveryDriver
        return withContext(Dispatchers.IO){
            // Obtain the in-memory owned receipt before the shared writer lock;
            // the driver uses the forward driver→checkpoint→journal lock order.
            val owned=driver?.ownedRecord()
            draftStore.guardActiveRecoveryMutation(activeRecoveryStore,owned,affectedDraftIds,replacingExistingBase,action)
        }
    }
    private suspend fun finishOwnedActiveRecovery():Boolean{
        val driver=activeRecoveryDriver?:return true
        return withContext(Dispatchers.IO){driver.finishOwned()}
    }
    private suspend fun activeRecoveryAfterDurableMedia(current:Draft,expectedSaved:Draft?,record:MediaHandoffRecord){
        val driver=activeRecoveryDriver?:return
        if(!activeRecoverySameOwner(driver,current))return
        val written=withContext(Dispatchers.IO){driver.afterDurableMedia(current,expectedSaved,record)}
        publishActiveRecoveryResult(driver,current,written,mediaKept=true)
    }
    private suspend fun observeActiveRecovery(fresh:NotebookSnapshot):ActiveRecoveryRead{
        val saved=savedDraft;val media=handoffRecord;val known=!savedDraftBroken&&!handoffBroken
        return withContext(Dispatchers.IO){
            val journal=try{activeRecoveryStore.load()}catch(e:CancellationException){throw e}catch(_:Exception){return@withContext ActiveRecoveryRead.Unreadable}
                ?:return@withContext ActiveRecoveryRead.Missing
            val base=if(known)try{draftStore.withActiveRecoveryBase(handoffStore,saved,media){it}}
                catch(e:CancellationException){throw e}catch(_:Exception){null}else null
            val sameOwners=(saved==null||saved.draftId==journal.draft.draftId&&saved.original==journal.draft.original)&&
                (media==null||media.draft.draftId==journal.draft.draftId&&media.draft.original==journal.draft.original)
            ActiveRecoveryRead.Available(journal,journal.baseStatus(fresh),base!=null&&journal.matchesCheckpointBase(base),sameOwners)
        }
    }
    private suspend fun refreshActiveRecoveryRead(fresh:NotebookSnapshot?=null){
        activeRecoveryRead=observeActiveRecovery(fresh?:withContext(Dispatchers.IO){book.snapshot()})
        if(draft==null&&!activeRecoveryLater&&!showRecoveryPrompt&&activeRecoveryRead!=ActiveRecoveryRead.Missing&&activeRecoveryRead!=ActiveRecoveryRead.Loading)
            activeRecoveryPrompt=ActiveRecoveryPrompt(activeRecoveryRead)
        else if(activeRecoveryRead==ActiveRecoveryRead.Missing)activeRecoveryPrompt=null
    }
    internal fun reviewActiveRecovery(prompt:ActiveRecoveryPrompt?=null,routeOwner:Any?=null){
        if(busy||draft!=null||drawingSession!=null||!readable||showRecoveryPrompt||activeRecoveryPrompt!==prompt||
            (routeOwner!=null&&(routeOwner!==homeDeleteRouteOwner||expandedDestination!=ExpandedDestination.DraftDesk)))return
        val owner=homeDeleteRouteOwner;val ticket=Any();activeRecoveryReviewRequest=ticket
        viewModelScope.launch{
            val read=try{observeActiveRecovery(withContext(Dispatchers.IO){book.snapshot()})}
                catch(e:CancellationException){throw e}catch(_:Exception){ActiveRecoveryRead.Unreadable}
            if(activeRecoveryReviewRequest!==ticket||owner!==homeDeleteRouteOwner||draft!=null||busy||showRecoveryPrompt||activeRecoveryPrompt!==prompt)return@launch
            activeRecoveryLater=false;activeRecoveryReviewRequest=null;activeRecoveryRead=read
            activeRecoveryPrompt=if(read==ActiveRecoveryRead.Missing)null else ActiveRecoveryPrompt(read)
        }
    }
    internal fun reviewActiveRecoveryFromDesk(owner:Any,shown:ActiveRecoveryRead){
        if(!paperDraftDeskActionsEnabled(owner)||activeRecoveryRead!==shown)return
        reviewActiveRecovery(routeOwner=owner)
    }
    internal fun laterActiveRecovery(prompt:ActiveRecoveryPrompt){
        if(activeRecoveryPrompt!==prompt||busy)return
        activeRecoveryLater=true;activeRecoveryReviewRequest=null;activeRecoveryPrompt=null
    }
    internal fun resumeActiveRecovery(prompt:ActiveRecoveryPrompt){
        if(activeRecoveryPrompt!==prompt||busy||draft!=null||!readable||drawingSession!=null||showRecoveryPrompt)return
        val shown=prompt.shown as? ActiveRecoveryRead.Available?:return
        if(!shown.canResume||activeRecoveryRead!==shown||savedDraftBroken||handoffBroken)return
        val saved=savedDraft;val media=handoffRecord
        perform("resume-active-recovery",shown.record.draft.draftId){
            val before=withContext(Dispatchers.IO){book.snapshot()}
            val claimed=try{withContext(Dispatchers.IO){ActiveDraftRecoveryDriver.claim(activeRecoveryStore,draftStore,handoffStore,shown.record,saved,media,before)}}
                catch(e:CancellationException){throw e}catch(_:Exception){refreshActiveRecoveryRead(before);throw ActiveDraftRecoveryChanged()}
            val actual=claimed.ownedRecord()?:throw ActiveDraftRecoveryChanged()
            // No stale base is presented merely because its journal claim
            // succeeded. Reread current durable notebook and raw checkpoints.
            val fresh=withContext(Dispatchers.IO){book.snapshot()}
            val exact=withContext(Dispatchers.IO){
                runCatching{draftStore.withActiveRecoveryBase(handoffStore,saved,media){base->actual.matchesCheckpointBase(base)&&activeRecoveryStore.load()==actual}}.getOrDefault(false)
            }
            if(!exact||actual.baseStatus(fresh)!=ActiveDraftRecoveryBaseStatus.EDITABLE||activeRecoveryPrompt!==prompt){
                claimed.relinquish();refreshActiveRecoveryRead(fresh);throw ActiveDraftRecoveryChanged()
            }
            publish(fresh);beginDraft(actual.draft);activeRecoveryDriver=claimed
            activeRecoveryLastDurable=actual;activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Durable(actual)
            activeRecoveryPrompt=null;activeRecoveryLater=false;showRecoveryPrompt=false;conflict=false
        }
    }
    internal fun discardActiveRecovery(prompt:ActiveRecoveryPrompt){
        if(activeRecoveryPrompt!==prompt||busy||draft!=null||!readable||showRecoveryPrompt)return
        val shown=prompt.shown as? ActiveRecoveryRead.Available?:return
        if(activeRecoveryRead!==shown)return
        perform("discard-active-recovery",shown.record.draft.draftId){
            // Explicit destructive action targets only the exact shown journal.
            try{withContext(Dispatchers.IO){activeRecoveryStore.removeExpected(shown.record)}}
                catch(e:CancellationException){throw e}catch(_:Exception){refreshActiveRecoveryRead();throw ActiveDraftRecoveryChanged()}
            activeRecoveryPrompt=null;activeRecoveryLater=false
            (shown.record.draft.attachments+shown.record.draft.original?.attachments.orEmpty()).map{it.uri}.distinct().forEach{releaseIfUnused(it)}
            // Do not cancel a staged reminder here: another exact same-ID
            // committed or checkpoint owner could have appeared. A dedicated
            // atomic retention proof is required; leaving staged is fail-closed.
            refreshActiveRecoveryRead()
        }
    }
    private var handoffRecord by mutableStateOf<MediaHandoffRecord?>(null)
    private var handoffBroken by mutableStateOf(false)
    private var savedCheckpointConflict=false
    private var handoffCheckpointConflict=false
    private val checkpointConflictMessage="Another editor changed the draft checkpoint. Your active text is kept; the newer recovery draft will not be overwritten."
    private var pendingMediaTicket=MediaHandoffTicket.decode(savedState.get<ArrayList<String>>("editor.mediaHandoff"))
    private data class PendingMediaResult(val ticket:MediaHandoffTicket,val attachment:NoteAttachment?,val failure:String?=null)
    private var pendingMediaResult:PendingMediaResult?=savedState.get<ArrayList<String>>("editor.mediaHandoffResult")?.let{fields->
        decodePaperMediaHandoffResult(fields)?.let{(ticket,attachment)->
            val failure=savedState.get<ArrayList<String>>("editor.mediaHandoffResultFailure")?.takeIf{it.size==2&&it[0]==ticket.token}?.get(1)
            PendingMediaResult(ticket,attachment,failure)
        }
    }
    private val deferredUnusedMediaUris=linkedSetOf<String>()
    private val liveAttachmentOwner=Any()
    private val pickerClaimUris=linkedSetOf<String>()
    private fun refreshLiveAttachmentReferences(){
        val visible=stagedGrantUris+liveEditorAttachmentUris(draft,undoStack,redoStack)+
            pickerClaimUris+pendingAttachments.map{it.second.uri}+listOfNotNull(pendingMediaResult?.attachment?.uri)
        liveAttachmentReferences.publish(liveAttachmentOwner,visible.toSet())
    }
    internal fun <T> claimPickerUri(uri:String,acquire:()->T):T{
        pickerClaimUris.add(uri)
        return liveAttachmentReferences.claim(liveAttachmentOwner,uri,acquire)
    }
    internal fun finishPickerClaim(uri:String){
        pickerClaimUris.remove(uri);refreshLiveAttachmentReferences()
        if(readable)releaseIfUnused(uri)else deferredUnusedMediaUris.add(uri)
    }
    override fun onCleared(){
        appearancePreferences.unregisterOnSharedPreferenceChangeListener(appearanceListener)
        liveAttachmentReferences.forget(liveAttachmentOwner)
        super.onCleared()
    }
    private fun setPendingMedia(ticket:MediaHandoffTicket?){
        pendingMediaTicket=ticket;savedState["editor.mediaHandoff"]=ticket?.encode()
    }
    private fun setPendingMediaResult(result:PendingMediaResult?){
        pendingMediaResult=result
        savedState["editor.mediaHandoffResultFailure"]=result?.let{r->r.failure?.let{arrayListOf(r.ticket.token,it)}}
        savedState["editor.mediaHandoffResult"]=result?.let{
            ArrayList(it.ticket.encode()+if(it.attachment==null)emptyList()else encodePendingAttachments(listOf(it.ticket.draftId to it.attachment)))
        }
        refreshLiveAttachmentReferences()
    }
    private var savedDraft by mutableStateOf<Draft?>(null)
    private var savedDraftBroken by mutableStateOf(false)
    private val savedCheckpointReviewScope=SavedCheckpointReviewScope()
    var showRecoveryPrompt:Boolean
        get()=savedCheckpointReviewScope.visible
        private set(value){savedCheckpointReviewScope.setVisible(value)}
    internal val savedCheckpointReviewToken get()=savedCheckpointReviewScope.token
    internal val savedCheckpointSelection get()=savedCheckpointResumeSelection(notes,savedDraft,handoffRecord,savedDraftBroken,handoffBroken)
    val recoverableDraft get()=savedCheckpointSelection.needsReview
    val canResumeSavedDraft get()=savedCheckpointSelection.resume!=null
    // New-only in-app Draft Desk reads the existing two private checkpoints.
    // It owns no parallel draft store, and cannot commit or discard a note.
    internal var paperDraftDeskRead by mutableStateOf<DraftDeskRead>(DraftDeskRead.Idle);private set
    internal var paperDraftDeskSelected by mutableStateOf<DraftDeskSource?>(null);private set
    internal var paperDraftDeskMessage by mutableStateOf<String?>(null);private set
    internal var paperDraftDeskConfig by mutableStateOf<Any?>(null);private set
    private val draftDeskReadScope=DraftDeskObservableOwner()
    private var draftDeskReadOwner:Any?
        get()=draftDeskReadScope.value
        set(value){draftDeskReadScope.value=value}
    private val draftDeskConfigScope=DraftDeskObservableOwner()
    private var draftDeskConfigOwner:Any?
        get()=draftDeskConfigScope.value
        set(value){draftDeskConfigScope.value=value}
    private var draftDeskReadRequest:Any?=null
    private var draftDeskActionOwner:Any?=null
    private var draftDeskActionRequest by mutableStateOf<Any?>(null)
    private fun draftDeskRouteCurrent(owner:Any)=owner===homeDeleteRouteOwner&&expandedDestination==ExpandedDestination.DraftDesk&&
        draft==null&&drawingSession==null&&!drawingOpenPending&&!showRecoveryPrompt&&activeRecoveryPrompt==null&&readable
    internal fun paperDraftDeskReadFor(owner:Any):DraftDeskRead=
        if(draftDeskReadScope.matches(owner,homeDeleteRouteOwner))paperDraftDeskRead else DraftDeskRead.Idle
    internal fun paperDraftDeskMessageFor(owner:Any)=paperDraftDeskMessage.takeIf{draftDeskReadScope.matches(owner,homeDeleteRouteOwner)}
    internal fun paperDraftDeskConfigFor(owner:Any)=paperDraftDeskConfig.takeIf{draftDeskConfigScope.matches(owner,homeDeleteRouteOwner)}
    internal fun paperDraftDeskActionsEnabled(owner:Any)=draftDeskRouteCurrent(owner)&&draftDeskReadOwner===owner&&!busy&&draftDeskActionRequest==null&&paperDraftDeskConfig==null
    private suspend fun inspectCurrentDraftDesk():DraftDeskObservation=withContext(Dispatchers.IO){
        val slots=draftStore.inspectDraftDesk(handoffStore)
        val durable=try{book.snapshot()}catch(e:CancellationException){throw e}catch(_:Exception){null}
        observeDraftDesk(slots,durable)
    }
    private fun publishDraftDeskRead(owner:Any,observed:DraftDeskObservation){
        draftDeskReadOwner=owner
        paperDraftDeskRead=DraftDeskRead.Ready(observed)
        if(observed.snapshot.choice(paperDraftDeskSelected)==null)paperDraftDeskSelected=observed.snapshot.choices.firstOrNull()?.source
    }
    internal fun ensurePaperDraftDesk(owner:Any){
        if(!draftDeskRouteCurrent(owner)||busy)return
        if(draftDeskReadOwner!==owner)refreshPaperDraftDesk(owner)
    }
    internal fun refreshPaperDraftDesk(owner:Any){
        if(!draftDeskRouteCurrent(owner)||busy)return
        if(draftDeskReadOwner!==owner){
            paperDraftDeskSelected=null;paperDraftDeskConfig=null;draftDeskConfigOwner=null
            if(draftDeskActionOwner!==owner){draftDeskActionRequest=null;draftDeskActionOwner=null}
        }
        if(draftDeskActionRequest!=null||paperDraftDeskConfig!=null)return
        val request=Any();draftDeskReadOwner=owner;draftDeskReadRequest=request
        paperDraftDeskRead=DraftDeskRead.Loading;paperDraftDeskMessage=null
        viewModelScope.launch{
            try{
                val actual=inspectCurrentDraftDesk()
                val recovery=observeActiveRecovery(withContext(Dispatchers.IO){book.snapshot()})
                if(draftDeskReadRequest===request&&draftDeskRouteCurrent(owner)){activeRecoveryRead=recovery;publishDraftDeskRead(owner,actual)}
            }catch(e:CancellationException){throw e}
            catch(_:Exception){
                if(draftDeskReadRequest===request&&draftDeskRouteCurrent(owner)){
                    paperDraftDeskRead=DraftDeskRead.Idle
                    paperDraftDeskMessage="Could not read the saved draft. Existing content is kept."
                }
            }
        }
    }
    internal fun choosePaperDraftDesk(owner:Any,shown:DraftDeskRead.Ready,source:DraftDeskSource){
        if(paperDraftDeskActionsEnabled(owner)&&paperDraftDeskRead===shown&&shown.snapshot.choice(source)!=null)paperDraftDeskSelected=source
    }
    internal fun openPaperDraftDeskConfig(owner:Any){
        if(paperDraftDeskActionsEnabled(owner)){draftDeskConfigOwner=owner;paperDraftDeskConfig=Any()}
    }
    internal fun closePaperDraftDeskConfig(owner:Any,request:Any){
        if(draftDeskRouteCurrent(owner)&&draftDeskConfigOwner===owner&&paperDraftDeskConfig===request){paperDraftDeskConfig=null;draftDeskConfigOwner=null}
    }
    internal fun setPaperDraftDeskPreview(owner:Any,request:Any,expected:Boolean,show:Boolean){
        if(!draftDeskRouteCurrent(owner)||busy||draftDeskConfigOwner!==owner||paperDraftDeskConfig!==request||paperDraftDeskShowPreview!=expected)return
        paperDraftDeskShowPreview=show
        draftDeskPreferences.edit().putBoolean("show-body-preview",show).apply()
    }
    private fun deskModelMatches(actual:DraftDeskSnapshot)=
        savedDraft==actual.explicit.available()&&savedDraftBroken==(actual.explicit==DraftDeskCheckpoint.Unreadable)&&
        handoffRecord==actual.media.available()&&handoffBroken==(actual.media==DraftDeskCheckpoint.Unreadable)
    private fun withCurrentDraftDeskRead(owner:Any,shown:DraftDeskRead.Ready,source:DraftDeskSource?,action:(DraftDeskObservation)->Unit){
        if(!paperDraftDeskActionsEnabled(owner)||paperDraftDeskRead!==shown||paperDraftDeskSelected!=source)return
        val ticket=Any();draftDeskActionOwner=owner;draftDeskActionRequest=ticket;paperDraftDeskMessage=null
        viewModelScope.launch{
            try{
                val actual=inspectCurrentDraftDesk()
                val recovery=observeActiveRecovery(withContext(Dispatchers.IO){book.snapshot()})
                if(draftDeskActionRequest!==ticket||!draftDeskRouteCurrent(owner)||busy||paperDraftDeskConfig!=null)return@launch
                activeRecoveryRead=recovery
                if(!draftDeskRequestCurrent(shown,paperDraftDeskRead,owner,homeDeleteRouteOwner,true,source,paperDraftDeskSelected,actual)){
                    publishDraftDeskRead(owner,actual)
                    paperDraftDeskMessage="The recovery copies changed. Review the current draft before continuing."
                    return@launch
                }
                action(actual)
            }catch(e:CancellationException){throw e}
            catch(_:Exception){if(draftDeskActionRequest===ticket&&draftDeskRouteCurrent(owner))paperDraftDeskMessage="Could not verify the exact recovery copy. Existing content is kept."}
            finally{
                if(draftDeskActionRequest===ticket){draftDeskActionRequest=null;draftDeskActionOwner=null}
            }
        }
    }
    internal fun newPaperDraftDeskNote(owner:Any,shown:DraftDeskRead.Ready){
        if(!shown.observation.canStartNew)return
        withCurrentDraftDeskRead(owner,shown,null){actual->
            if(!actual.canStartNew||!deskModelMatches(actual.snapshot)||recoverableDraft){
                paperDraftDeskMessage="A recovery copy needs review before creating another note. Existing content is kept."
            }else if(activeRecoveryRead!=ActiveRecoveryRead.Missing){
                paperDraftDeskMessage="Review the interrupted editor recovery before creating another draft. Existing content is kept."
                reviewActiveRecovery(routeOwner=owner)
            }else open(null,newFolder=null)
        }
    }
    internal fun resumePaperDraftDesk(owner:Any,shown:DraftDeskRead.Ready,source:DraftDeskSource){
        if(!shown.observation.canResumeExplicit(source))return
        withCurrentDraftDeskRead(owner,shown,source){actual->
            if(!actual.canResumeExplicit(source)||!deskModelMatches(actual.snapshot)||!canResumeSavedDraft){
                paperDraftDeskMessage="Reload the existing recovery state before resuming. Nothing was overwritten."
            }else resumeSavedDraft()
        }
    }
    internal fun reviewPaperDraftDeskRecovery(owner:Any,shown:DraftDeskRead.Ready,source:DraftDeskSource?){
        // A distinct pending media/scan checkpoint goes through canonical
        // actual reload and recovery/permission routing, never a second editor.
        withCurrentDraftDeskRead(owner,shown,source){draftDeskReadOwner=null;reload()}
    }
    var isRecordingVoice by mutableStateOf(false);internal set
    private var undoStack by mutableStateOf<List<Draft>>(emptyList())
    private var redoStack by mutableStateOf<List<Draft>>(emptyList())
    private val stagedGrantUris=linkedSetOf<String>()
    val canUndo get()=undoStack.isNotEmpty()&&!busy
    val canRedo get()=redoStack.isNotEmpty()&&!busy
    var pendingRichStyles by mutableStateOf<Map<String,String>>(emptyMap());private set
    private var richSelectionStart=-1
    private var richSelectionEnd=-1
    val richCommands get()=com.grapsee.notes.richCommands
    private fun resetRichTyping(){
        pendingRichStyles=emptyMap();richSelectionStart=-1;richSelectionEnd=-1
    }
    fun richSelectionMoved(start:Int,end:Int){
        val (a,b)=draft?.let{richSelectionBounds(it.body,start,end)}?: (start to end)
        if(a!=richSelectionStart||b!=richSelectionEnd){
            pendingRichStyles=emptyMap();richSelectionStart=a;richSelectionEnd=b
        }
    }
    private fun beginDraft(value:Draft){
        paperStickerInsertRequest=null;paperStickerEditRequest=null;paperCoverChooserOwner=null
        invalidateHomeDeleteRoute()
        if(customCoverCandidateDraftId!=null&&customCoverCandidateDraftId!=value.draftId ||
            previousCustomCoverDraftId!=null&&previousCustomCoverDraftId!=value.draftId ||
            coverRequestDraftId!=null&&coverRequestDraftId!=value.draftId)clearPendingCustomCover()
        dismissSaveFeedback();emptySavePrompt=false
        draft=richEditorDraft(value);beginActiveRecoveryDriver(value);undoStack=emptyList();redoStack=emptyList();resetRichTyping()
        savedCheckpointConflict=false;handoffCheckpointConflict=false
        stagedGrantUris.clear();stagedGrantUris.addAll(value.attachments.map{it.uri})
        refreshLiveAttachmentReferences()
        error=null
    }
    internal fun changeDocumentVisuals(expected:Draft,owner:Any,change:(PaperDocumentVisuals)->PaperDocumentVisuals):Boolean{
        if(homeDeleteRouteOwner!==owner||draft!==expected||busy||saveRequested||isRecordingVoice)return false
        val next=runCatching{change(expected.documentVisuals).also{it.checked()}}.getOrNull()?:return false
        if(next==expected.documentVisuals)return false
        val proposed=expected.copy(documentVisuals=next,hideCover=if(next.cover!=null&&next.cover!=expected.documentVisuals.cover)null else expected.hideCover)
        if(runCatching{PaperVisualTable.encode(listOfNotNull(next,expected.original?.documentVisuals))}.isFailure)return false
        return editDraft{proposed}
    }
    private fun editDraft(change:(Draft)->Draft):Boolean{
        if(busy||draft==null)return false
        val old=draft?:return false
        val changed=change(old)
        if(old.checklistRows!=null&&changed.body!=old.body&&(paperCanonicalTasks(changed.body)?.size?:0)>4096){error="This tracked checklist supports up to 4,096 rows.";return false}
        val proposed=if(old.body!=changed.body&&old.checklistRows!=null&&old.checklistRows===changed.checklistRows)changed.copy(checklistRows=null)else changed
        val next=if(proposed.body!=old.body&&old.templatePresentation!=null&&
            old.templatePresentation===proposed.templatePresentation&&old.templatePresentation.layoutAttached){
            val shape=old.templatePresentation
            val edit=resolveRichReplacement(old.body,proposed.body)
            val ranges=shape.fieldRanges(old.body).orEmpty()
            val field=ranges.entries.singleOrNull{(_,w)->edit.oldStart>=w.first&&edit.oldEnd<=w.second}
            val actual=field?.let{(id,w)->
                val newEnd=proposed.body.length-(old.body.length-w.second)
                if(newEnd<w.first)null else shape.replacingField(id,old.body.substring(w.first,w.second),proposed.body.substring(w.first,newEnd),old.body,old.runs)?.third
            }
            proposed.copy(templatePresentation=actual?:shape.detached())
        }else proposed
        if(next.checklistRows?.valid(next.body,next.checklist,next.templatePresentation?.layoutAttached==true)==false)return false
        if(next.templatePresentation?.isValid(next.body)==false){error="The template changed. Your writing is unchanged.";return false}
        if(next==old)return true
        if(next.rich&&!validRichRuns(next.body,next.runs)){
            error="The requested formatting could not be applied. Your draft is unchanged.";return false
        }
        undoStack=(undoStack+old).takeLast(60);redoStack=emptyList()
        val attachmentsChanged=old.attachments!=next.attachments
        if(attachmentsChanged){
            stagedGrantUris.addAll(old.attachments.map{it.uri});stagedGrantUris.addAll(next.attachments.map{it.uri})
        }
        draft=next.copy(modified=System.currentTimeMillis())
        reconcileEditorFeedback(next)
        // Text-only history changes cannot add a URI. Removed/evicted
        // history is already protected by the staged union until close.
        if(attachmentsChanged)refreshLiveAttachmentReferences()
        return true
    }
    private var paperStickerInsertRequest by mutableStateOf<PaperStickerInsertRequest?>(null)
    private var paperStickerEditRequest by mutableStateOf<PaperStickerEditRequest?>(null)
    internal fun paperStickerInsertFor(draftId:String):PaperStickerInsertRequest?=paperStickerInsertRequest?.takeIf{it.owner===homeDeleteRouteOwner&&it.expected.draftId==draftId&&draft?.draftId==draftId}
    internal fun currentPaperStickerInsert(request:PaperStickerInsertRequest):Boolean=request.matches(paperStickerInsertRequest,homeDeleteRouteOwner,draft,!busy&&!saveRequested&&!isRecordingVoice)
    internal fun beginPaperStickerInsert(shown:Draft,owner:Any,start:Int?,end:Int?,literal:String?):PaperStickerInsertRequest?{
        if(owner!==homeDeleteRouteOwner||draft!==shown||busy||saveRequested||isRecordingVoice||paperStickerInsertRequest?.owner===owner)return null
        val request=PaperStickerInsertRequest(owner,shown,start,end,literal)
        if(!request.validSlash)return null
        paperStickerInsertRequest=request;return request
    }
    internal fun cancelPaperStickerInsert(request:PaperStickerInsertRequest):Boolean{
        if(paperStickerInsertRequest!==request||request.owner!==homeDeleteRouteOwner)return false
        paperStickerInsertRequest=null;return true
    }
    internal suspend fun commitPaperStickerInsert(request:PaperStickerInsertRequest,art:NoteStickerArt):PaperStickerInsertResult{
        if(!currentPaperStickerInsert(request))return PaperStickerInsertResult.Failed("The draft changed. Reopen Stickers to insert artwork.")
        // The actual bounded placement search and literal-rich slash operation
        // run against the immutable captured draft off the main thread.
        val prepared=withContext(Dispatchers.Default){request.prepare(art)}
        if(!currentPaperStickerInsert(request))return PaperStickerInsertResult.Failed("The draft changed. No sticker or writing was modified.")
        val ready=prepared as? PaperStickerInsertPrepared.Ready?:return PaperStickerInsertResult.Failed((prepared as PaperStickerInsertPrepared.Failed).message)
        if(!editDraft{ready.next})return PaperStickerInsertResult.Failed("The artwork could not be inserted. Your draft is unchanged.")
        paperStickerInsertRequest=null
        if(ready.caret!=null){resetRichTyping();richSelectionStart=ready.caret;richSelectionEnd=ready.caret}
        val edit=paperStickerEditFor(request.expected.draftId)?:PaperStickerEditRequest(request.owner,request.expected.draftId).also{paperStickerEditRequest=it}
        return PaperStickerInsertResult.Inserted(ready.placement.id,ready.caret,edit)
    }
    internal fun paperStickerEditFor(draftId:String):PaperStickerEditRequest?=paperStickerEditRequest?.takeIf{it.owner===homeDeleteRouteOwner&&it.draftId==draftId&&draft?.draftId==draftId}
    internal fun beginPaperStickerEdit(shown:Draft,owner:Any):PaperStickerEditRequest?{
        if(owner!==homeDeleteRouteOwner||draft!==shown||busy||saveRequested||isRecordingVoice||paperStickerEditFor(shown.draftId)!=null)return null
        return PaperStickerEditRequest(owner,shown.draftId).also{paperStickerEditRequest=it}
    }
    internal fun endPaperStickerEdit(request:PaperStickerEditRequest):Boolean{
        if(paperStickerEditFor(request.draftId)!==request)return false
        paperStickerEditRequest=null;return true
    }
    internal fun replacePaperSticker(request:PaperStickerEditRequest,shown:Draft,old:NoteStickerPlacement,next:NoteStickerPlacement):Boolean{
        if(!request.matches(paperStickerEditFor(request.draftId),homeDeleteRouteOwner,draft,shown,!busy&&!saveRequested&&!isRecordingVoice))return false
        val changed=shown.replaceSticker(old,next)?:return false
        if(changed==shown)return false
        return editDraft{changed}
    }
    internal fun removePaperSticker(request:PaperStickerEditRequest,shown:Draft,old:NoteStickerPlacement):Boolean{
        if(!request.matches(paperStickerEditFor(request.draftId),homeDeleteRouteOwner,draft,shown,!busy&&!saveRequested&&!isRecordingVoice))return false
        val changed=shown.removeSticker(old)?:return false
        return editDraft{changed}
    }
    /** Only clear validation feedback made obsolete by the actual current
     * document. Never erase IO/CAS/conflict errors on a text/history edit. */
    private fun reconcileEditorFeedback(value:Draft){
        if(value.valid){emptySavePrompt=false;if(error==noteSaveEmptyMessage)error=null}
        if(error==openingLeadNeedsWordMessage&&hasOpeningLeadWord(value.body,value.checklist))error=null
    }
    fun undoDraft(){
        if(!canUndo)return
        val current=draft?:return
        val previous=undoStack.last()
        undoStack=undoStack.dropLast(1);redoStack=redoStack+current
        draft=previous.copy(modified=System.currentTimeMillis());resetRichTyping();reconcileEditorFeedback(previous);refreshLiveAttachmentReferences()
    }
    fun redoDraft(){
        if(!canRedo)return
        val current=draft?:return
        val next=redoStack.last()
        redoStack=redoStack.dropLast(1);undoStack=undoStack+current
        draft=next.copy(modified=System.currentTimeMillis());resetRichTyping();reconcileEditorFeedback(next);refreshLiveAttachmentReferences()
    }
    private fun offerRecovery():Boolean{
        if(recoverableDraft){showRecoveryPrompt=true;return true}
        if(activeRecoveryPrompt!=null)return true
        if(!activeRecoveryLater&&(activeRecoveryRead is ActiveRecoveryRead.Available||activeRecoveryRead==ActiveRecoveryRead.Unreadable)){
            activeRecoveryPrompt=ActiveRecoveryPrompt(activeRecoveryRead);return true
        }
        return false
    }
    internal fun dismissRecoveryPrompt(token:Any,owner:Any){
        if(busy||draft!=null||!savedCheckpointReviewScope.matches(token,owner,homeDeleteRouteOwner))return
        showRecoveryPrompt=false
        if(!activeRecoveryLater&&(activeRecoveryRead is ActiveRecoveryRead.Available||activeRecoveryRead==ActiveRecoveryRead.Unreadable))
            activeRecoveryPrompt=ActiveRecoveryPrompt(activeRecoveryRead)
    }
    internal fun resumeSavedDraft(token:Any?=null,shownOwner:Any?=null){
        if(busy||!readable||draft!=null)return
        val owner=homeDeleteRouteOwner
        if(token==null){if(showRecoveryPrompt)return}
        else if(shownOwner==null||!savedCheckpointReviewScope.matches(token,shownOwner,owner))return
        val shown=savedCheckpointSelection;val recovered=shown.resume?:return
        perform("resume-saved-draft",recovered.draftId){
            // A retained duplicate must not reopen as unsaved just because
            // the old prompt predates another process's actual note commit.
            val (fresh,actual)=withContext(Dispatchers.IO){book.snapshot() to draftStore.inspectDraftDesk(handoffStore)}
            if(owner!==homeDeleteRouteOwner||draft!=null||!deskModelMatches(actual)||
                (token!=null&&(shownOwner==null||!savedCheckpointReviewScope.matches(token,shownOwner,homeDeleteRouteOwner))))throw ActiveDraftRecoveryChanged()
            publish(fresh)
            val current=savedCheckpointSelection
            if(current!=shown){
                showRecoveryPrompt=current.needsReview
                throw ActiveDraftRecoveryChanged()
            }
            val folder=recovered.folderId?.takeIf{id->folders.any{it.id==id}}
            val retained=recovered.tags.filter{id->tags.any{it.id==id}}
            beginDraft(recovered.copy(folderId=folder,tags=retained))
            val media=current.resumeMedia
            if(current.resumeExplicit!=null&&media!=null&&media.draft!=recovered)handoffCheckpointConflict=true
            if(media?.draft==recovered){
                richSelectionStart=media.ticket.selectionStart;richSelectionEnd=media.ticket.selectionEnd
            }
            val old=recovered.original
            conflict=(old!=null&&notes.firstOrNull{it.id==old.id}?.let{it.copy(viewed=old.viewed)}!=old)||
                notes.any{it.committedDraftId==recovered.draftId&&!committedDraftMatches(it,recovered)}
            showRecoveryPrompt=false
        }
    }
    private suspend fun cancelDiscardedPaperReminder(id:String){
        if(draft?.draftId==id||savedDraft?.draftId==id||handoffRecord?.draft?.draftId==id||savedDraftBroken||handoffBroken)return
        val retained=withContext(Dispatchers.IO){
            try{draftStore.load()?.draftId==id||handoffStore.loadHandoff()?.draft?.draftId==id||
                activeRecoveryStore.load()?.draft?.draftId==id||book.snapshot().notes.any{it.committedDraftId==id}}
            catch(e:CancellationException){throw e}catch(_:Exception){true}
        }
        if(!retained)paperReminders.discarded(id)
    }
    internal fun discardSavedDraft(shown:SavedCheckpointResumeSelection,owner:Any,token:Any){
        if(busy||draft!=null||!savedCheckpointReviewScope.matches(token,owner,homeDeleteRouteOwner)||savedCheckpointSelection!=shown)return
        savedCheckpointConflict=false;handoffCheckpointConflict=false
        val previous=savedDraft
        val media=handoffRecord
        perform("discard-draft",previous?.draftId?:media?.draft?.draftId){
            if(previous!=null||savedDraftBroken){
                if(previous!=null)guardActiveCheckpointMutation(setOf(previous.draftId),true){draftStore.removeExpected(previous)}
                else guardActiveCheckpointMutation(emptySet(),true){draftStore.discardUnreadableExpected()}
                // Discard only the selected explicit checkpoint. A distinct
                // same-ID media snapshot may contain newer unsaved text.
                if(previous!=null&&media?.draft==previous)clearMediaHandoffFor(previous.draftId)
                savedDraft=null;savedDraftBroken=false
                previous?.attachments?.forEach{releaseIfUnused(it.uri)}
            }else if(media!=null){
                clearMediaHandoffFor(media.draft.draftId)
                media.draft.attachments.forEach{releaseIfUnused(it.uri)}
            }else if(handoffBroken){
                guardActiveCheckpointMutation(emptySet(),true){handoffStore.discardUnreadableExpected()}
                handoffBroken=false;setPendingMedia(null);setPendingMediaResult(null)
            }
            listOfNotNull(previous?.draftId,media?.draft?.draftId).distinct().forEach{cancelDiscardedPaperReminder(it)}
            showRecoveryPrompt=false
        }
    }
    fun saveDraft(){
        val current=draft?:return
        if(busy)return
        if(isRecordingVoice){error="Stop voice recording before saving the draft.";return}
        if(savedCheckpointConflict){error=checkpointConflictMessage;return}
        val expected=savedDraft
        performWithActiveRecoveryPaused("save-draft",current.draftId){
            guardActiveCheckpointMutation(setOfNotNull(expected?.draftId,current.draftId),expected!=null){draftStore.writeExpected(expected,current)}
            savedDraft=current;savedDraftBroken=false
            val journalFinished=finishOwnedActiveRecovery()
            val mediaRetained=try{clearMediaHandoffFor(current.draftId);false}catch(_:ActiveDraftRecoveryChanged){true}
            draft=null;conflict=false;showRecoveryPrompt=false
            savedCheckpointConflict=false;handoffCheckpointConflict=false
            clearEditorHistory();refreshActiveRecoveryRead()
            setSaveFeedback(if(journalFinished&&!mediaRetained)"Draft saved. Resume it from Notes." else "Draft saved. Recovery copies remain for review.",requiresDismissal=!journalFinished||mediaRetained)
        }
    }
    private fun clearEditorHistory(){
        activeRecoveryDebounce?.cancel();activeRecoveryDebounce=null;activeRecoveryDriver=null
        activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Idle;activeRecoveryLastDurable=null
        paperStickerInsertRequest=null;paperStickerEditRequest=null;paperCoverChooserOwner=null
        clearPendingCustomCover()
        undoStack=emptyList();redoStack=emptyList();resetRichTyping()
        val uris=stagedGrantUris.toList();stagedGrantUris.clear()
        refreshLiveAttachmentReferences()
        uris.forEach{releaseIfUnused(it)}
    }
    var notes by mutableStateOf<List<Note>>(emptyList()); private set
    internal var deletedNotes by mutableStateOf<List<DeletedNote>>(emptyList());private set
    internal var revisions by mutableStateOf<List<NoteRevision>>(emptyList());private set
    var folders by mutableStateOf<List<NoteFolder>>(emptyList()); private set
    var tags by mutableStateOf<List<NoteTag>>(emptyList()); private set
    var collections by mutableStateOf<List<NoteCollection>>(emptyList()); private set
    var recentSearches by mutableStateOf<List<String>>(emptyList()); private set
    fun snapshot()=NotebookSnapshot(notes,folders,tags,collections,recentSearches,deletedNotes,revisions)
    // One authoritative session for open/save/close and root presentation.
    // In particular, opening a saved attachment must never leave a live
    // engine hidden behind its owning note's separate navigation destination.
    private val mutableDrawingPresentation=MutableStateFlow<NotesDrawingSession?>(null)
    internal val drawingPresentation=mutableDrawingPresentation.asStateFlow()
    internal var drawingSession:NotesDrawingSession?
        get()=mutableDrawingPresentation.value
        private set(value){mutableDrawingPresentation.value=value}
    private var drawingOpenPending by mutableStateOf(false)
    internal val reminderDrawingOpenPending get()=drawingOpenPending

    /** The actual Home Draw action creates an untouched native canvas. */
    internal fun openDrawing(dark:Boolean,initialFolderId:String?=null){
        if(drawingSession!=null||drawingOpenPending)return
        if(draft!=null){error="Finish or close your current note to open the Drawing Studio.";return}
        val origin=visiblePageStateKey
        invalidateHomeDeleteRoute()
        drawingOpenPending=true
        viewModelScope.launch {
            try{
                var waits=0
                while(busy&&waits++<200&&visiblePageStateKey==origin)kotlinx.coroutines.delay(25)
                if(visiblePageStateKey!=origin||draft!=null||drawingSession!=null)return@launch
                if(busy||!readable){error="Notes are still loading or unavailable. Try Draw again after reloading.";return@launch}
                if(!drawingOriginFolderAvailable(initialFolderId,folders)){error="This folder is no longer available. Choose an existing folder before starting a drawing.";return@launch}
                error=null
                val document=if(appearanceStyle==GrapseeAppearanceStyle.Paper)paperDrawingDocument(dark) else if(dark)DrawingDocument() else DrawingDocument(background="#F4E9D2",brush=DrawingBrushPreset(color="#3D4922"))
                drawingSession=NotesDrawingSession(DrawingEngine(document),initialFolderId=initialFolderId)
            }finally{drawingOpenPending=false;flushPending()}
        }
    }

    /** Return to the exact underlying Home/detail route. The studio itself
     * confirms discarding dirty work; a pending durable Save may not close. */
    internal fun closeDrawing(){
        if(busy)return
        drawingSession=null
        flushPending()
    }

    private fun readDrawingBytes(attachment:NoteAttachment):ByteArray{
        require(isDrawingNoteAttachment(attachment)&&attachment.size in 1L..drawingAttachmentMaxBytes.toLong())
        val resolver=getApplication<Application>().contentResolver
        val input=resolver.openInputStream(Uri.parse(attachment.uri))?:throw IOException("Drawing file is unavailable.")
        return input.use{stream->
            val out=java.io.ByteArrayOutputStream(minOf(attachment.size.toInt(),65536))
            val chunk=ByteArray(16*1024)
            while(true){
                val count=stream.read(chunk)
                if(count<0)break
                if(count==0)continue
                if(out.size()+count>drawingAttachmentMaxBytes)throw IOException("Drawing exceeds the editable size limit.")
                out.write(chunk,0,count)
            }
            val bytes=out.toByteArray()
            require(bytes.size.toLong()==attachment.size)
            bytes
        }
    }

    /** Recognize only our actual editable attachment. File reading and
     * decoding stay off the UI thread; no download/provider spoof or
     * unrelated Note is opened. A harmless pending view write is allowed
     * to finish without losing the user's real tap. */
    internal fun openDrawingAttachment(attachment:NoteAttachment):Boolean{
        if(!isDrawingNoteAttachment(attachment))return false
        if(drawingSession!=null||drawingOpenPending)return true
        if(draft!=null){
            error="Finish saving or close this note, then open its drawing from Note Details. Your current writing is kept."
            return true
        }
        val owner=notes.singleOrNull{it.attachments.contains(attachment)}
        if(owner==null||!readable){error="This saved drawing is unavailable. Reload Notes before opening it.";return true}
        val origin=visiblePageStateKey
        invalidateHomeDeleteRoute()
        drawingOpenPending=true
        viewModelScope.launch{
            try{
                // Exact current page/attachment must still be present after
                // any harmless history write.
                var waits=0
                while(busy&&waits++<200&&visiblePageStateKey==origin)kotlinx.coroutines.delay(25)
                if(visiblePageStateKey!=origin||draft!=null||drawingSession!=null)return@launch
                if(busy||!readable){error="Notebook is still working. Tap the drawing again when it finishes.";return@launch}
                val latest=notes.singleOrNull{it.id==owner.id&&it.attachments.contains(attachment)}
                if(latest==null){error="This drawing changed. Reopen its note.";return@launch}
                busy=true;error=null
                try{
                    // The engine validates the complete decoded document
                    // again. Build it inside the same worker rather than
                    // blocking the UI with a large saved drawing's objects.
                    val engine=withContext(Dispatchers.IO){
                        decodeDrawingNoteEngine(attachment,readDrawingBytes(attachment))
                            ?:throw IOException("This attachment is not an editable drawing.")
                    }
                    if(visiblePageStateKey==origin&&draft==null&&drawingSession==null){
                        if(notes.any{it.id==latest.id&&attachment in it.attachments})
                            drawingSession=NotesDrawingSession(engine,latest)
                        else error="This drawing changed. Reopen its note."
                    }
                }catch(e:CancellationException){throw e}
                catch(_:Exception){error="Couldn't open this editable drawing. Its original file is kept."}
                finally{busy=false}
            }finally{drawingOpenPending=false;flushPending()}
        }
        return true
    }

    /** Actual Save: private source bytes are fsynced first, followed by one
     * compare-and-swap Notes commit. A drawing remains editable after reopen;
     * a failed write never creates a fake note, or overwrites existing prose.
     * Identical source/label is an actual no-op, not a duplicate attachment. */
    internal suspend fun saveDrawing(document:DrawingDocument):Unit=withContext(kotlinx.coroutines.NonCancellable){
        // An accepted explicit Save completes its atomic storage/publish even
        // when the view composition is recreated while the write is running.
        val session=drawingSession?:throw IOException("This drawing is no longer open.")
        if(!readable||busy||draft!=null||session.engine.document.id!=document.id)
            throw IOException("The notebook is busy or this drawing changed. Your work remains open.")
        if(session.original==null&&!drawingOriginFolderAvailable(session.initialFolderId,folders))
            throw IOException(missingDrawingOriginFolderMessage)
        busy=true
        var file:File?=null
        var attemptedCommit=false
        var committed=false
        try{
            val expected=snapshot()
            val original=session.original
            if(original!=null&&expected.notes.none{it.id==original.id&&it.copy(viewed=original.viewed)==original})
                throw NotebookChanged()
            val bytes=withContext(Dispatchers.IO){drawingDocumentBytes(document)}
            val title=document.title.trim().ifBlank{"Untitled Drawing"}
            val existing=original?.attachments?.firstOrNull{it.id==document.id&&isDrawingNoteAttachment(it)}
            if(existing!=null){
                val same=withContext(Dispatchers.IO){readDrawingBytes(existing).contentEquals(bytes)}
                if(same){
                    if(drawingSession?.engine===session.engine)drawingSession=session.copy(baseline=document)
                    return@withContext
                }
            }
            val app=getApplication<Application>()
            val attachment=withContext(Dispatchers.IO){
                val dir=File(app.filesDir,"editor-media").apply{mkdirs()}
                val next=File(dir,UUID.randomUUID().toString()+".$drawingAttachmentExtension")
                file=next
                FileOutputStream(next).use{out->out.write(bytes);out.fd.sync()}
                val uri=FileProvider.getUriForFile(app,app.packageName+".editorfiles",next)
                NoteAttachment(document.id,drawingAttachmentName(title),drawingAttachmentMime,bytes.size.toLong(),uri.toString(),addedAt=existing?.addedAt?:if(existing==null)System.currentTimeMillis()else null,sourceKind=existing?.sourceKind?:if(existing==null)NoteAttachmentKind.DRAWING else null)
            }
            val edit=withContext(Dispatchers.IO){makeDrawingNoteDraft(document,attachment,original,session.baseline.title,session.initialFolderId)}
            attemptedCommit=true
            val next=withContext(Dispatchers.IO){book.commitDraft(expected,edit)}
            committed=true
            val saved=next.notes.single{it.id==(original?.id?:document.id)&&it.attachments.any{a->a==attachment}}
            publish(next)
            if(drawingSession?.engine===session.engine)drawingSession=session.copy(original=saved,baseline=document)
        }catch(e:CancellationException){
            // Before a notebook commit starts, there's no durable reference.
            if(!attemptedCommit)withContext(kotlinx.coroutines.NonCancellable+Dispatchers.IO){file?.delete()}
            throw e
        }catch(e:Exception){
            // A compare-and-swap/validation rejection occurs before the write.
            // In ambiguous IO failure keep the private source rather than risk
            // deleting a file that an actual durable note already references.
            if(!committed&&(!attemptedCommit||e is NotebookChanged||e is IllegalArgumentException))
                withContext(Dispatchers.IO){file?.delete()}
            // The cached folder catalogue can lag an actual concurrent
            // deletion. Never silently relocate an unsaved drawing.
            val missingOrigin=e is NotebookChanged&&session.original==null&&session.initialFolderId!=null&&
                withContext(Dispatchers.IO){runCatching{!drawingOriginFolderAvailable(session.initialFolderId,book.snapshot().folders)}.getOrDefault(false)}
            throw IOException(when{
                missingOrigin->missingDrawingOriginFolderMessage
                e is NotebookChanged&&session.original==null->"The notebook changed on disk. Your canvas is kept open. Export the editable drawing before closing."
                e is NotebookChanged->"This drawing note changed on disk. Close and reopen it before saving. Your drawing is kept open."
                else->"Couldn't save this drawing. Your canvas remains open."
            },e)
        }finally{
            busy=false
            flushPending()
        }
    }

    private fun publish(s:NotebookSnapshot) {
        val removedUris=unreferencedAttachmentUris(snapshot(),s)
        notes=s.notes; folders=s.folders; tags=s.tags; collections=s.collections; recentSearches=s.recentSearches;deletedNotes=s.deletedNotes;revisions=s.revisions
        removedUris.forEach { releaseIfUnused(it) }
    }
    private fun releaseIfUnused(uri:String){
        if(uri in snapshot().referencedAttachmentUris()||pendingAttachments.any{it.second.uri==uri}||
            draft?.attachments?.any{it.uri==uri}==true||savedDraft?.attachments?.any{it.uri==uri}==true||
            handoffRecord?.draft?.attachments?.any{it.uri==uri}==true||pendingMediaResult?.attachment?.uri==uri||
            undoStack.any{d->d.attachments.any{it.uri==uri}}||redoStack.any{d->d.attachments.any{it.uri==uri}})return
        val app=getApplication<Application>()
        viewModelScope.launch(Dispatchers.IO){
            draftStore.releaseIfUnreferenced(handoffStore,uri){
                // Another Activity may have committed a note since this VM
                // last loaded. Unknown/corrupt persisted state fails closed.
                val durableRef=runCatching{uri in book.snapshot().referencedAttachmentUris()}.getOrDefault(true)
                if(durableRef)return@releaseIfUnreferenced
                activeRecoveryStore.releaseIfUnreferenced(uri){liveAttachmentReferences.releaseIfUnreferenced(uri){
                val parsed=Uri.parse(uri)
                if(parsed.authority==app.packageName+".editorfiles"&&parsed.pathSegments.firstOrNull()=="editor_media"){
                    val name=parsed.lastPathSegment.orEmpty()
                    if(name.matches(Regex("[0-9a-f-]{36}\\.(jpg|m4a|gdraw|pdf)"))){
                        val privateDir=File(app.filesDir,"editor-media")
                        val file=File(privateDir,name)
                        runCatching{if(file.canonicalFile.parentFile==privateDir.canonicalFile)file.delete()}
                    }
                }else try{app.contentResolver.releasePersistableUriPermission(parsed,Intent.FLAG_GRANT_READ_URI_PERMISSION)}
                catch(_:Exception){/* Grant already missing or revoked; never delete provider data. */}
                }}
            }
        }
    }
    fun discardUnusedGrant(uri:String){if(readable)releaseIfUnused(uri)}
    fun addAttachment(noteId:String,attachment:NoteAttachment){
        if(!attachment.uri.startsWith("content://")||attachment.name.isBlank()||attachment.mime.isBlank()||attachment.size<0) {
            discardUnusedGrant(attachment.uri);error="This attachment is not available.";return
        }
        pendingAttachments.add(noteId to attachment)
        persistPendingAttachments()
        flushPending()
    }
    // Custom cover is a separate staged image, not an attachment and not
    // a replacement for the previously selected artwork until explicit Apply.
    internal var pendingCustomCover by mutableStateOf<CustomNoteCover?>(null);private set
    internal var customCoverImportBusy by mutableStateOf(savedState.get<String>("editor.coverRequestToken")!=null);private set
    internal var customCoverImportError by mutableStateOf<String?>(null);private set
    // SavedState carries only the tiny import sequence, never image bytes.
    // A recreated process must not collide with the chooser's already-handled
    // revision when the user explicitly picks a new photo after recovery.
    internal var customCoverCandidateRevision by mutableLongStateOf(savedState.get<Long>("editor.coverCandidateRevision")?:0L);private set
    internal val chooserCustomCover:CustomNoteCover? get(){
        val id=draft?.draftId?:return null
        return pendingCustomCover?.takeIf{customCoverCandidateDraftId==id}?:
            previousCustomCoverCandidate?.takeIf{previousCustomCoverDraftId==id}
    }
    private var customCoverCandidateDraftId:String?=null
    private data class StagedPaperOriginal(val draftId:String,val owner:Any,val candidate:CustomNoteCover,val visual:PaperVisualRef)
    private var stagedPaperOriginal:StagedPaperOriginal?=null
    // Keep the actual previous staged image eligible to Apply if a deliberate
    // replacement picker is cancelled or fails. Do not republish it to the
    // chooser and override a manually selected preset.
    private var previousCustomCoverCandidate:CustomNoteCover?=null
    private var previousCustomCoverDraftId:String?=null
    private var catalogCoverRequest by mutableStateOf<PaperCatalogCoverRequest?>(null)
    private var paperCoverChooserOwner by mutableStateOf<PaperCoverChooserOwner?>(null)
    internal fun registerPaperCoverChooser(owner:PaperCoverChooserOwner){
        if(owner.owner===homeDeleteRouteOwner&&draft?.draftId==owner.draftId)paperCoverChooserOwner=owner
    }
    internal fun unregisterPaperCoverChooser(owner:PaperCoverChooserOwner){if(paperCoverChooserOwner===owner)paperCoverChooserOwner=null}
    internal fun currentPaperCoverChooser(owner:PaperCoverChooserOwner,shown:Draft,revision:Long,candidate:CustomNoteCover?)=owner.matches(paperCoverChooserOwner,homeDeleteRouteOwner,draft,shown,revision,customCoverCandidateRevision,candidate,chooserCustomCover)
    internal fun catalogCoverFor(draftId:String):PaperCatalogCoverRequest?=catalogCoverRequest?.takeIf{it.owner===homeDeleteRouteOwner&&it.draft.draftId==draftId&&draft?.draftId==draftId}
    internal fun beginPaperCatalogCover(shown:Draft,owner:Any):PaperCatalogCoverRequest?{
        if(owner!==homeDeleteRouteOwner||draft!==shown||busy||saveRequested||customCoverImportBusy||isRecordingVoice||catalogCoverFor(shown.draftId)!=null)return null
        return PaperCatalogCoverRequest(owner,shown).also{catalogCoverRequest=it}
    }
    internal fun cancelPaperCatalogCover(request:PaperCatalogCoverRequest):Boolean{
        if(catalogCoverFor(request.draft.draftId)!==request)return false
        catalogCoverRequest=null;return true
    }
    internal suspend fun stagePaperCatalogCover(request:PaperCatalogCoverRequest,entry:PaperAssetEntry,cover:CustomNoteCover):Boolean{
        fun current()=request.matches(catalogCoverFor(request.draft.draftId),homeDeleteRouteOwner,draft,!busy&&!saveRequested&&!customCoverImportBusy&&!isRecordingVoice)
        if(!current()||"cover" !in entry.roles||cover.width!=entry.width||cover.height!=entry.height)return false
        val authenticated=withContext(Dispatchers.Default){cover.isValid&&paperAssetSha256(cover.bytes())==entry.sha256}
        if(!authenticated||!current())return false
        // For bundled/installed originals the ordinary catalog chooser must select
        // the same original as the dedicated picker. The legacy thumbnail is
        // only retained for compatibility, never enlarged in place of original art.
        val original=try{withContext(Dispatchers.IO){
            val store=PaperOriginalCoverLibrary(getApplication<Application>())
            val row=store.rows().singleOrNull{it.id==entry.id}
            row?.let{
                require(it.sha==entry.sourceSHA256)
                val source=requireNotNull(store.original(it))
                paperCreateVisual(source,it.type,it.title,it.id).also{v->require(v.source.sha==it.sha&&v.sourceWidth==it.width&&v.sourceHeight==it.height)}
            }
        }}catch(e:CancellationException){throw e}catch(_:Exception){
            if(current())customCoverImportError="Could not read this original artwork. Your cover was not changed."
            return false
        }
        if(!current())return false
        // This is only a staged current editor candidate, never a note write.
        stagedPaperOriginal=original?.let{StagedPaperOriginal(request.draft.draftId,request.owner,cover,it)}
        pendingCustomCover=cover;customCoverCandidateDraftId=request.draft.draftId
        previousCustomCoverCandidate=null;previousCustomCoverDraftId=null
        customCoverCandidateRevision++;savedState["editor.coverCandidateRevision"]=customCoverCandidateRevision
        customCoverImportError=null;catalogCoverRequest=null;return true
    }
    private var customCoverGeneration=0L
    private var customCoverImportJob:Job?=null
    private var coverRequestDraftId:String?
        get()=savedState["editor.coverRequestDraft"]
        set(value){savedState["editor.coverRequestDraft"]=value}
    private var coverRequestToken:String?
        get()=savedState["editor.coverRequestToken"]
        set(value){savedState["editor.coverRequestToken"]=value}
    private fun clearCoverRequest(){
        coverRequestDraftId=null;coverRequestToken=null
    }
    internal fun clearPendingCustomCover(){
        stagedPaperOriginal=null;catalogCoverRequest=null
        customCoverGeneration++
        customCoverImportJob?.cancel();customCoverImportJob=null
        val ticket=pendingMediaTicket?.takeIf{it.kind=="cover"}
        val id=ticket?.draftId;val token=ticket?.token
        clearCoverRequest()
        pendingCustomCover=null;customCoverCandidateDraftId=null
        previousCustomCoverCandidate=null;previousCustomCoverDraftId=null
        customCoverImportBusy=false;customCoverImportError=null
        // Cancelled/late image work never becomes an attachment or overwrites
        // a different draft's transient checkpoint.
        if(id!=null&&token!=null&&draft?.draftId==id)
            finishMediaHandoff("cover",id,token,null)
    }
    internal fun prepareCustomCoverPicker(launch:()->Unit){
        val current=draft?:return
        if(customCoverImportBusy||busy||isRecordingVoice){
            customCoverImportError="Wait for the current change before choosing a cover.";return
        }
        if(pendingCustomCover!=null&&customCoverCandidateDraftId==current.draftId){
            previousCustomCoverCandidate=pendingCustomCover;previousCustomCoverDraftId=current.draftId
        }
        pendingCustomCover=null;customCoverCandidateDraftId=null
        customCoverImportError=null;customCoverImportBusy=true
        val generation=++customCoverGeneration
        val id=current.draftId
        val accepted=prepareMediaHandoff("cover",id,onFailure={
            if(customCoverGeneration==generation){
                customCoverImportBusy=false;customCoverImportError="Could not protect this draft before opening the image picker."
            }
        }){token->
            if(generation!=customCoverGeneration||draft?.draftId!=id){
                finishMediaHandoff("cover",id,token,null)
                return@prepareMediaHandoff
            }
            coverRequestDraftId=id;coverRequestToken=token
            try{launch()}catch(_:Exception){
                finishCustomCoverPicker(null,"No image picker is available.")
            }
        }
        if(!accepted&&generation==customCoverGeneration){
            customCoverImportBusy=false
            customCoverImportError=error?:"The draft is not ready for a new cover yet."
        }
    }
    internal fun finishCustomCoverPicker(uri:Uri?,failureMessage:String?=null){
        val id=coverRequestDraftId?:return
        val token=coverRequestToken?:return
        val ticket=pendingMediaTicket
        if(ticket==null||ticket.token!=token||ticket.draftId!=id||ticket.kind!="cover"||draft?.draftId?.let{it!=id}==true){
            clearPendingCustomCover();return
        }
        if(uri==null){
            clearCoverRequest();customCoverImportBusy=false;customCoverImportError=failureMessage
            // Keep the exact pre-picker draft checkpoint while the chooser
            // remains open. A later Cancel/Apply or Save cleans it.
            return
        }
        if(customCoverImportJob?.isActive==true)return
        val generation=customCoverGeneration
        customCoverImportBusy=true
        customCoverImportJob=viewModelScope.launch{
            var failure:String?=null
            val gathered=try{
                withContext(Dispatchers.IO){normalizePaperDeviceCover(getApplication<Application>(),uri)}
            }catch(cancel:CancellationException){throw cancel}
            catch(_:Exception){failure="This image could not be opened. Choose another photo.";null}
            val normalized=gathered?.first
            if(generation!=customCoverGeneration||coverRequestDraftId!=id||coverRequestToken!=token)return@launch
            if(pendingMediaTicket?.token!=token||draft?.draftId?.let{it!=id}==true){
                clearCoverRequest();customCoverImportBusy=false
                customCoverImportError="The selected image no longer belongs to this draft."
                return@launch
            }
            clearCoverRequest()
            if(gathered!=null){
                stagedPaperOriginal=StagedPaperOriginal(id,homeDeleteRouteOwner,gathered.first,gathered.second)
                previousCustomCoverCandidate=null;previousCustomCoverDraftId=null
                customCoverCandidateRevision++
                savedState["editor.coverCandidateRevision"]=customCoverCandidateRevision
            }
            pendingCustomCover=normalized
            customCoverCandidateDraftId=if(normalized!=null)id else null
            customCoverImportBusy=false;customCoverImportError=failure
            // Candidate bytes are staged only in memory, never SavedState.
            // Retain the exact pre-picker draft checkpoint until explicit
            // Apply/Cancel; process death cannot lose that protected writing.
        }
    }
    internal fun changeHiddenCover():Boolean{
        val current=draft?:return false
        if(busy||customCoverImportBusy||saveRequested)return false
        val next=current.withoutCover()?:return false
        if(!editDraft{next})return false
        clearPendingCustomCover();return true
    }
    internal fun changePaperCover(index:Int?):Boolean{
        val current=draft?:return false
        if(busy||customCoverImportBusy)return false
        val next=current.withPaperCover(index)?:return false
        if(!editDraft{next})return false
        clearPendingCustomCover();return true
    }
    internal fun changeCover(index:Int?,custom:CustomNoteCover?):Boolean{
        val current=draft?:return false
        if(busy||customCoverImportBusy)return false
        // A new custom image must be the actual candidate for this editor,
        // or identical to the already owned note cover. No bypass to an
        // external URI or arbitrary unattached payload.
        val candidateMatches=custom==pendingCustomCover&&customCoverCandidateDraftId==current.draftId ||
            custom==previousCustomCoverCandidate&&previousCustomCoverDraftId==current.draftId
        if(custom!=null&&custom!=current.customCover&&!candidateMatches){
            customCoverImportError="Choose an image for this note before applying it.";return false
        }
        val base=current.withCover(index,custom)?:run{
            customCoverImportError="This cover is not valid. Choose another image.";return false
        }
        val original=if(custom!=null&&index==null){
            stagedPaperOriginal?.takeIf{candidateMatches&&it.owner===homeDeleteRouteOwner&&it.draftId==current.draftId&&it.candidate==custom}?.visual
                ?:current.documentVisuals.cover?.takeIf{!candidateMatches&&custom==current.customCover}
        }else null
        val next=if(original==null)base else base.copy(documentVisuals=base.documentVisuals.copy(cover=original))
        if(original!=null&&runCatching{PaperVisualTable.encode(listOfNotNull(next.documentVisuals,current.original?.documentVisuals))}.isFailure){
            customCoverImportError="This cover exceeds the note's media limit. Your earlier cover was kept.";return false
        }
        if(!editDraft{next})return false
        clearPendingCustomCover()
        return true
    }

    /** Checkpoint exactly once before launching an external Activity. There
     * is no background autosave and the explicit saved draft is untouched. */
    fun prepareMediaHandoff(kind:String,draftId:String,onFailure:()->Unit={},launch:(String)->Unit):Boolean{
        val current=draft?:return false
        val oldTicket=pendingMediaTicket
        val replaceCoverTicket=kind=="cover"&&oldTicket!=null&&oldTicket.kind=="cover"&&oldTicket.draftId==draftId&&
            coverRequestToken==null&&pendingMediaResult==null
        if(busy||!readable||(oldTicket!=null&&!replaceCoverTicket)||current.draftId!=draftId)return false
        if(handoffBroken||handoffCheckpointConflict||savedCheckpointConflict||handoffRecord?.draft?.draftId?.let{it!=draftId}==true){
            error="A previous media draft needs recovery before another file can be opened.";return false
        }
        val selection=if(richSelectionStart<0||richSelectionEnd<0)(-1 to -1)
            else richSelectionBounds(current.body,richSelectionStart,richSelectionEnd)
        val expected=handoffRecord;val expectedSaved=savedDraft
        performWithActiveRecoveryPaused("prepare-editor-media",draftId){
            try{
                val digest=withContext(Dispatchers.IO){draftStore.explicitFingerprint(expectedSaved)}
                val ticket=MediaHandoffTicket(UUID.randomUUID().toString(),draftId,kind,selection.first,selection.second,digest)
                val next=MediaHandoffRecord(current,ticket)
                guardActiveCheckpointMutation(setOfNotNull(expected?.draft?.draftId,next.draft.draftId),expected!=null){handoffStore.writeHandoffExpected(expected,next)}
                handoffRecord=next
                activeRecoveryAfterDurableMedia(current,expectedSaved,next)
                setPendingMedia(ticket)
                launch(ticket.token)
            }catch(e:Exception){onFailure();throw e}
        }
        return true
    }
    fun finishMediaHandoff(kind:String,draftId:String,token:String?,attachment:NoteAttachment?,failure:String?=null){
        val ticket=pendingMediaTicket
        if(ticket==null||ticket.token!=token||ticket.draftId!=draftId||ticket.kind!=kind){
            // Never import a delayed result into a different editor.
            if(attachment!=null){
                if(readable)releaseIfUnused(attachment.uri)else deferredUnusedMediaUris.add(attachment.uri)
            }
            return
        }
        setPendingMediaResult(PendingMediaResult(ticket,attachment,failure))
        flushPending()
    }
    private fun restoreMediaDraft(record:MediaHandoffRecord){
        beginDraft(record.draft)
        richSelectionStart=record.ticket.selectionStart
        richSelectionEnd=record.ticket.selectionEnd
        showRecoveryPrompt=false
    }
    private suspend fun clearMediaHandoffFor(id:String){
        val record=handoffRecord?:return
        if(record.draft.draftId!=id||handoffCheckpointConflict)return
        guardActiveCheckpointMutation(setOf(record.draft.draftId),true){handoffStore.removeHandoffExpected(record)}
        handoffRecord=null
        if(pendingMediaTicket?.draftId==id)setPendingMedia(null)
        if(pendingMediaResult?.ticket?.draftId==id){
            val uri=pendingMediaResult?.attachment?.uri;setPendingMediaResult(null)
            uri?.let{releaseIfUnused(it)}
        }
    }
    private fun drainMediaHandoff():Boolean{
        val result=pendingMediaResult?:return false
        val record=handoffRecord
        val current=draft
        if(handoffCheckpointConflict||record==null||record.ticket!=result.ticket||current==null||current.draftId!=result.ticket.draftId){
            setPendingMediaResult(null)
            if(pendingMediaTicket==result.ticket)setPendingMedia(null)
            result.attachment?.let{releaseIfUnused(it.uri)}
            error="The media result did not match an open draft.";return true
        }
        val merged=try{mergeHandoffAttachment(MediaHandoffRecord(current,record.ticket),result.ticket,result.attachment)}
            catch(_:IllegalArgumentException){null}
        if(merged==null){
            setPendingMediaResult(null);setPendingMedia(null)
            result.attachment?.let{releaseIfUnused(it.uri)}
            error="This attachment is not available.";return true
        }
        performWithActiveRecoveryPaused("finish-editor-media",result.ticket.draftId){
            if(result.attachment==null){
                val driver=activeRecoveryDriver
                if(driver==null){
                    // Unknown session: retain the real media checkpoint rather
                    // than removing the only exact durable recovery source.
                    activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.MediaKept
                }else{
                    val canceled=withContext(Dispatchers.IO){driver.cancelMedia(current,savedDraft,record)}
                    if(canceled.mediaKnown){handoffRecord=canceled.media;handoffBroken=false}
                    else{handoffBroken=true;handoffCheckpointConflict=true}
                    publishActiveRecoveryResult(driver,current,canceled.write,mediaKept=canceled.mediaKnown&&canceled.media!=null)
                }
                setPendingMediaResult(null);setPendingMedia(null)
                // The actual latest journal or retained media identity decides
                // recovery safety, never just the canceled picker token.
                if(draft?.draftId==result.ticket.draftId)result.failure?.let{error=it}
            }else{
                val updated=if(merged!=current)merged.copy(modified=System.currentTimeMillis())else current
                // Persist the selected attachment before publishing it to the
                // active draft. Keep this snapshot until explicit save/discard.
                val next=MediaHandoffRecord(updated,result.ticket)
                guardActiveCheckpointMutation(setOf(record.draft.draftId,next.draft.draftId),true){handoffStore.writeHandoffExpected(record,next)}
                handoffRecord=next
                if(updated!=current){
                    undoStack=(undoStack+current).takeLast(60);redoStack=emptyList()
                    stagedGrantUris.addAll(updated.attachments.map{it.uri})
                    draft=updated
                    refreshLiveAttachmentReferences()
                }
                activeRecoveryAfterDurableMedia(updated,savedDraft,next)
                setPendingMediaResult(null);setPendingMedia(null)
            }
        }
        return true
    }
    var pendingDraftPickerId:String?
        get()=savedState["editor.pendingPicker"]
        set(value){savedState["editor.pendingPicker"]=value}
    var pendingDraftPickerToken:String?
        get()=savedState["editor.pendingPickerToken"]
        set(value){savedState["editor.pendingPickerToken"]=value}
    var pendingScanToken:String?
        get()=savedState["editor.pendingScanToken"]
        set(value){savedState["editor.pendingScanToken"]=value}
    var pendingScanPath:String?
        get()=savedState["editor.pendingScanPath"]
        set(value){savedState["editor.pendingScanPath"]=value}
    var pendingScanDraftId:String?
        get()=savedState["editor.pendingScanDraft"]
        set(value){savedState["editor.pendingScanDraft"]=value}
    var pendingVoiceDraftId:String?
        get()=savedState["editor.pendingVoiceDraft"]
        set(value){savedState["editor.pendingVoiceDraft"]=value}
    internal val pendingAttachmentPresentation=savedState.getStateFlow<String?>("notes.pendingAttachment",null)
    var pendingAttachment:String?
        get()=savedState["notes.pendingAttachment"]
        set(value){savedState["notes.pendingAttachment"]=value}
    private var expandedStack by mutableStateOf(savedState.get<ArrayList<String>>("notes.expanded")?.mapNotNull { ExpandedDestination.restoreValue(it) }?:emptyList())
    val expandedDestination get()=expandedStack.lastOrNull()
    private val expandedStateKeys get()=expandedPageStateKeys(destination,expandedStack)
    val folderBaseStateKey get()=if(destination is NotesDestination.Folder)"folder-base:"+destination.savedValue() else "folder-base:library"
    val visiblePageStateKey get()=expandedStateKeys.lastOrNull()?:folderBaseStateKey
    val livePageStateKeys get()=expandedStateKeys+if(destination!=NotesDestination.Home)
        listOf("folder-base:library",folderBaseStateKey).distinct() else emptyList()
    private fun setExpanded(stack:List<ExpandedDestination>){
        if(expandedDestination is ExpandedDestination.FolderAppearance&&stack.lastOrNull()!=expandedDestination)clearPaperFolderAppearance()
        if(stack!=expandedStack)invalidateHomeDeleteRoute()
        if(stack.lastOrNull()!=ExpandedDestination.Settings)paperNotebookExport.cancelUnwritten()
        expandedStack=stack; savedState["notes.expanded"]=ArrayList(stack.map { it.saveValue() })
        pruneSearchQueries()
        pendingEdit=null // A popped/replaced page must never launch a delayed editor.
    }
    fun showExpanded(d:ExpandedDestination){
        if(draft!=null||activeRecoveryPrompt!=null||expandedDestination==d)return
        setExpanded(expandedStack+d)
        if(d is ExpandedDestination.Detail) {
            queueViewed(d.id)
            flushPending()
        }
    }
    internal fun replacePaperAttachmentPreview(oldNote:String,oldAttachment:String,noteId:String,attachmentId:String,sort:Int=0){
        if(draft!=null||expandedDestination!=ExpandedDestination.AttachmentPreview(oldNote,oldAttachment,sort)||notes.none{it.id==noteId&&it.attachments.any{a->a.id==attachmentId}})return
        setExpanded(expandedStack.dropLast(1)+ExpandedDestination.AttachmentPreview(noteId,attachmentId,sort))
    }
    fun expandedBack(){if(activeRecoveryPrompt==null&&expandedStack.isNotEmpty())setExpanded(expandedStack.dropLast(1))}
    // One idempotent selection replaces the root and stack together. Nested
    // search results use a pushed destination, not a root-tab reset.
    fun root(root:String){
        if(draft!=null||activeRecoveryPrompt!=null)return
        val selected=selectNotesRoot(root,destination,expandedStack,folders.map { it.id }.toSet())?:return
        if(selected.base!=destination){
            invalidateHomeDeleteRoute()
            pendingEdit=null
            destination=selected.base
            savedState["notes.destination"]=destination.savedValue()
        }
        if(selected.stack!=expandedStack)setExpanded(selected.stack) else pruneSearchQueries()
        listOpen=false
    }
    private var destination by mutableStateOf(NotesDestination.restore(savedState.get<String>("notes.destination")))
    val foldersOpen get() = destination != NotesDestination.Home || expandedDestination is ExpandedDestination.Folder || expandedDestination==ExpandedDestination.FolderLibrary
    val activeFolder get() = if(expandedDestination==ExpandedDestination.FolderLibrary)null else (expandedDestination as? ExpandedDestination.Folder)?.id ?: (destination as? NotesDestination.Folder)?.id
    private fun navigate(event:NotesNavigation) {
        val next=destination.navigate(event)
        if(next!=destination) {
            invalidateHomeDeleteRoute()
            pendingEdit=null
            val oldKeys=expandedStateKeys
            savedState["notes.destination"]=next.savedValue()
            destination=next
            if(expandedStack.isNotEmpty())saveSearchQueries(rebaseSearchQueries(oldKeys,expandedStateKeys,routeSearchQueries))
        }
    }
    fun showFolders() { root("folders") }
    fun showNotes() { root("notes") }
    internal val paperCreateParent get()=(expandedStack.dropLast(1).lastOrNull{it is ExpandedDestination.Folder} as? ExpandedDestination.Folder)?.id?:activeFolder
    internal val folderParentForCreate get()=(expandedStack.dropLast(1).lastOrNull{it is ExpandedDestination.Folder} as? ExpandedDestination.Folder)?.id
        ?:(destination as? NotesDestination.Folder)?.id
    fun showFolder(id:String) {
        if(draft!=null||!readable||folders.none{it.id==id})return
        val parent=activeFolder
        if(expandedDestination==ExpandedDestination.FolderLibrary||parent!=null&&folders.any{it.id==id&&it.parentId==parent})showExpanded(ExpandedDestination.Folder(id))
        else if(expandedDestination==null)navigate(NotesNavigation.OpenFolder(id))
    }
    fun backFromFolders() {
        if(draft!=null)return
        if(expandedDestination is ExpandedDestination.Folder||expandedDestination==ExpandedDestination.FolderLibrary)expandedBack()
        else if(expandedDestination==null&&foldersOpen)navigate(NotesNavigation.Back)
    }
    var busy by mutableStateOf(false); private set
    var readable by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    private var mutationSequence=0L
    var lastMutation by mutableStateOf<NotesMutationReceipt?>(null); private set
    // One accepted Save intent is owned by the model, not a composition
    // frame or screen coroutine. Media checkpoint completion cannot lose it.
    private var acceptedSave by mutableStateOf<AcceptedDraftSave?>(null)
    private var acceptedSaveReady=false
    val saveRequested get()=acceptedSave!=null
    var emptySavePrompt by mutableStateOf(false);private set
    fun dismissEmptySavePrompt(){emptySavePrompt=false}
    private data class SaveFeedback(val message:String,val requiresDismissal:Boolean)
    private var activeSaveFeedback by mutableStateOf<SaveFeedback?>(null)
    val saveFeedback get()=activeSaveFeedback?.message
    val saveFeedbackRequiresDismissal get()=activeSaveFeedback?.requiresDismissal==true
    private fun setSaveFeedback(message:String?,requiresDismissal:Boolean=false){
        activeSaveFeedback=message?.let{SaveFeedback(it,requiresDismissal)}
    }
    fun dismissSaveFeedback(){setSaveFeedback(null)}
    fun requestSave(asDraft:Boolean=false):Boolean{
        val running=lastMutation?.takeIf{busy&&it.state==NotesMutationState.RUNNING}?.operation
        val request=acceptDraftSave(draft,acceptedSave,running,asDraft)?:return false
        acceptedSave=request;acceptedSaveReady=false
        dismissSaveFeedback();emptySavePrompt=false
        // Focus loss / IME commits are native input events; settle them with
        // a bounded model-owned delay, independent of composition frames.
        viewModelScope.launch{
            kotlinx.coroutines.delay(48)
            if(acceptedSave===request){acceptedSaveReady=true;drainAcceptedSave()}
        }
        return true
    }
    private fun drainAcceptedSave():Boolean{
        val request=acceptedSave?:return false
        if(busy||!acceptedSaveReady)return false
        // Any actual returned media result belongs to the draft before Save.
        if(pendingMediaResult!=null){
            drainMediaHandoff()
            if(busy)return true
            if(error!=null){
                acceptedSave=null;acceptedSaveReady=false
                error=error+" Save has not run. Your draft is still here."
                return true
            }
        }
        acceptedSave=null;acceptedSaveReady=false
        if(!request.belongsTo(draft))return false
        if(request.asDraft)saveDraft()else save()
        return true
    }
    // The active confirmation is transient ViewModel state: a real Activity
    // recreation keeps the same displayed request, process death never
    // revives an unowned destructive action from an older saved UI bundle.
    internal var draftExitConfirmation by mutableStateOf<DraftExitConfirmation?>(null); private set
    // Initialized before the model's initial reload/navigation.
    internal var homeDeleteRouteOwner by mutableStateOf(Any());private set
    internal var homeDeleteRequest by mutableStateOf<HomeNoteDeleteRequest?>(null);private set
    internal var homeDeletePending by mutableStateOf(false);private set
    internal var pageNoteDeleteRequest by mutableStateOf<PageNoteDeleteRequest?>(null);private set
    internal var pageNoteDeletePending by mutableStateOf(false);private set
    internal var readerRemovalRequest by mutableStateOf<ReaderAttachmentRemovalRequest?>(null);private set
    internal var readerRemovalPending by mutableStateOf(false);private set
    internal var readerRemovalError by mutableStateOf<String?>(null);private set
    internal fun requestDraftExit(action:DraftExitAction,owner:String?){
        DraftExitConfirmation.forOwner(action,owner,draft,busy,saveRequested,isRecordingVoice)?.let{
            draftExitConfirmation=it
        }
    }
    internal fun dismissDraftExit(request:DraftExitConfirmation){
        if(draftExitConfirmation===request)draftExitConfirmation=null
    }
    internal fun confirmDraftExit(request:DraftExitConfirmation):Boolean{
        if(!request.canApply(draftExitConfirmation,draft,busy,saveRequested,isRecordingVoice))return false
        draftExitConfirmation=null
        when(request.action){DraftExitAction.Discard->close();DraftExitAction.Delete->delete()}
        return true
    }
    fun dismissEditorError(){if(readable&&!busy)error=null}
    fun dismissMutationError(){
        if(readable && !busy){error=null;flushPending()}
    }
    var draft by mutableStateOf<Draft?>(null); private set
    var conflict by mutableStateOf(false); private set
    private var searchText by mutableStateOf(savedState.get<String>("notes.query")?:"")
    private var routeSearchQueries by mutableStateOf(
        savedState.get<ArrayList<String>>("notes.routeSearchQueries")?.chunked(2)
            ?.filter{it.size==2}?.associate{it[0] to it[1]}?:emptyMap()
    )
    private fun saveSearchQueries(value:Map<String,String>){
        routeSearchQueries=value
        savedState["notes.routeSearchQueries"]=ArrayList(value.flatMap{listOf(it.key,it.value)})
    }
    private fun pruneSearchQueries(){
        val valid=expandedStateKeys.toSet()
        val retained=routeSearchQueries.filterKeys{it in valid}
        if(retained!=routeSearchQueries)saveSearchQueries(retained)
    }
    var query:String
        get()=if(expandedDestination==ExpandedDestination.Search)routeSearchQueries[visiblePageStateKey].orEmpty() else searchText
        set(value){
            if(expandedDestination==ExpandedDestination.Search)saveSearchQueries(routeSearchQueries+(visiblePageStateKey to value))
            else{searchText=value;savedState["notes.query"]=value}
        }
    var listOpen by mutableStateOf(false)

    // A view opened while another atomic write is active still counts.
    // Coalesce repeated IDs and drain against the freshly published snapshot.
    private val pendingViewed=linkedMapOf<String,Long>().apply {
        (expandedDestination as? ExpandedDestination.Detail)?.id?.let { put(it,System.currentTimeMillis()) }
    }
    private fun queueViewed(id:String){
        val stamp=System.currentTimeMillis()
        pendingViewed[id]=maxOf(stamp,pendingViewed[id]?:Long.MIN_VALUE)
    }
    private var pendingHistory:List<SearchHistoryWrite> = emptyList()
    private var pendingEdit:PendingNoteEdit?=null
    private val pendingAttachments=decodePendingAttachments(savedState.get<ArrayList<String>>("notes.pendingAttachments"))
    private fun persistPendingAttachments(){
        savedState["notes.pendingAttachments"]=encodePendingAttachments(pendingAttachments)
        refreshLiveAttachmentReferences()
    }
    init {
        refreshLiveAttachmentReferences();reload();loadNoteCatalog()
        viewModelScope.launch{snapshotFlow{draft}.collect{scheduleActiveRecovery(it)}}
    }

    private fun flushPending(){
        if(busy||!readable)return
        if(drainMediaHandoff())return
        if(draft!=null||drawingSession!=null||drawingOpenPending)return
        // A real row Edit tap takes precedence over background history/view
        // writes, after any already accepted media handoff. The route and
        // selected note must still be current; actual navigation clears it.
        val edit=pendingEdit
        if(edit!=null){
            pendingEdit=null
            if(edit.matches(destination,expandedStack)){
                notes.firstOrNull{it.id==edit.noteId}?.let{open(it)}
                if(draft!=null||showRecoveryPrompt||activeRecoveryPrompt!=null)return
            }
        }
        // A picker may return while a search/view write is in progress.
        // Commit its URI metadata against the latest complete notebook.
        while(pendingAttachments.isNotEmpty()){
            val item=pendingAttachments.first()
            val note=notes.firstOrNull{it.id==item.first}
            if(note==null){
                pendingAttachments.removeAt(0);persistPendingAttachments();releaseIfUnused(item.second.uri);continue
            }
            if(note.attachments.any{it.id==item.second.id}){
                pendingAttachments.removeAt(0);persistPendingAttachments();continue
            }
            val expected=snapshot()
            perform("add-attachment",item.second.id) {
                val next=try {
                    withContext(Dispatchers.IO){book.updateNoteMetadata(expected,note.id,attachments=note.attachments+item.second)}
                }catch(e:IllegalArgumentException){
                    pendingAttachments.removeAt(0);persistPendingAttachments();releaseIfUnused(item.second.uri);throw e
                }
                pendingAttachments.removeAt(0)
                persistPendingAttachments()
                publish(next)
            }
            return
        }
        // Search controls remain usable through harmless history writes.
        // Keep the user's actual submission/Clear ordering instead of dropping taps.
        while(pendingHistory.isNotEmpty()){
            val write=pendingHistory.first()
            pendingHistory=pendingHistory.drop(1)
            val expected=snapshot()
            when(write){
                SearchHistoryWrite.Clear->{
                    if(expected.recentSearches.isEmpty())continue
                    perform("clear-searches"){publish(withContext(Dispatchers.IO){book.clearSearches(expected)})}
                }
                is SearchHistoryWrite.Record->{
                    if(expected.recentSearches.firstOrNull().equals(write.query,true))continue
                    perform("record-search",write.query){publish(withContext(Dispatchers.IO){book.recordSearch(expected,write.query)})}
                }
            }
            return
        }
        while(pendingViewed.isNotEmpty()){
            val item=pendingViewed.entries.first()
            val id=item.key
            val observedAt=item.value
            if(notes.none{it.id==id}){pendingViewed.remove(id);continue}
            val expected=snapshot()
            perform {
                val next=withContext(Dispatchers.IO){book.markViewed(expected,id,observedAt)}
                publish(next)
                // The same note may have been opened again while this write ran.
                if(pendingViewed[id]==observedAt)pendingViewed.remove(id)
            }
            return
        }
    }

    private suspend fun refreshCheckpointConflict(){
        val previous=savedDraft;val previousMedia=handoffRecord
        try{
            val actual=withContext(Dispatchers.IO){draftStore.load()}
            if(draft!=null&&actual!=null&&actual!=previous)savedCheckpointConflict=true
            savedDraft=actual;savedDraftBroken=false
        }catch(_:Exception){savedDraftBroken=true;savedCheckpointConflict=true}
        try{
            val actual=withContext(Dispatchers.IO){handoffStore.loadHandoff()}
            if(draft!=null&&actual!=null&&actual!=previousMedia)handoffCheckpointConflict=true
            handoffRecord=actual;handoffBroken=false
        }catch(_:Exception){handoffBroken=true;handoffCheckpointConflict=true}
        if(draft==null&&recoverableDraft)showRecoveryPrompt=true
        error=checkpointConflictMessage
    }

    private fun perform(operation:String?=null,target:String?=null,action: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = null
        val ticket=operation?.let{NotesMutationReceipt(++mutationSequence,it,target,NotesMutationState.RUNNING)}
        if(ticket!=null)lastMutation=ticket
        viewModelScope.launch {
            var success=false
            try { action();success=true }
            catch (e: CancellationException) { throw e }
            catch (_: DraftCheckpointChanged) {
                refreshCheckpointConflict()
            }
            catch (_: ActiveDraftRecoveryChanged) {
                error="Another recovery owner or unreadable copy must be reviewed. Existing content is kept."
                activeEditorRecoveryStatus=ActiveEditorRecoveryStatus.Changed
            }
            catch (_: NotebookChanged) {
                readable = false
                error = "The notebook changed on disk. Reload it, then retry the requested change. Your unsaved draft is kept."
            }
            catch (_: IllegalArgumentException) {
                error = "This change is not valid. Check the name, fields or selection and try again."
            }
            catch (_: Exception) {
                readable = false
                error = if (draft == null) "Couldn't update or open this notebook. Its contents haven't been replaced. Reload it, then retry."
                        else "Couldn't save the change. Your draft is still here. Reload the notebook to try again."
            }
            finally {
                if(ticket!=null)lastMutation=ticket.copy(state=if(success)NotesMutationState.SUCCEEDED else NotesMutationState.FAILED)
                busy = false
                // Keep the exact failure visible; background history writes
                // cannot clear it or accidentally make a failed action appear successful.
                if(success){
                    if(acceptedSave!=null)drainAcceptedSave()else flushPending()
                }else{
                    pendingEdit=null
                    // Do not let an unrelated failed IO operation silently
                    // consume an already accepted Save. Preserve the actual
                    // failure when recovery is required; otherwise run the
                    // normal guarded save against the still-active draft.
                    if(acceptedSave!=null){
                        if(!readable||savedCheckpointConflict||handoffCheckpointConflict){
                            acceptedSave=null;acceptedSaveReady=false
                            error=(error?:"The previous change could not be completed.")+" Save has not run. Your draft is still here."
                        }else drainAcceptedSave()
                    }
                }
            }
        }
    }

    fun reload() = perform {
        val fresh = withContext(Dispatchers.IO) { book.snapshot() }
        publish(fresh)
        if(draft==null){
            val journalMayExist=withContext(Dispatchers.IO){try{activeRecoveryStore.load()!=null}catch(e:CancellationException){throw e}catch(_:Exception){true}}
            try{
                val recovered=withContext(Dispatchers.IO){draftStore.load()}
                // An exact already-committed recovery copy remains a real
                // private record, even after a separate journal was discarded.
                // Never silently clean it during a reload; review can offer
                // deliberate removal without reopening it as unsaved.
                savedDraft=recovered
                savedDraftBroken=false
            }catch(_:Exception){savedDraftBroken=true;savedDraft=null}
            try{
                val record=withContext(Dispatchers.IO){handoffStore.loadHandoff()}
                handoffRecord=record;handoffBroken=false
                if(record!=null){
                    val app=getApplication<Application>()
                    val scannerQueue=if(record.ticket.kind=="scan")withContext(Dispatchers.IO){runCatching{PaperScanQueueStore.load(app,record.ticket.token)}.getOrNull()}else null
                    if(scannerQueue!=null&&scannerQueue.draftId==record.draft.draftId&&pendingScanToken==null&&pendingScanPath==null){
                        if(scannerQueue.committedIn(record.draft)){
                            withContext(Dispatchers.IO){PaperScanQueueStore.remove(app,scannerQueue)}
                            if(pendingMediaTicket==record.ticket)setPendingMedia(null)
                        }else setPendingMedia(record.ticket)
                    }
                    val committed=fresh.notes.any{committedDraftMatches(it,record.draft)}
                    val explicit=savedDraft
                    val sameExplicit=pendingMediaTicket!=record.ticket&&explicit==record.draft
                    if(!journalMayExist&&!committed&&sameExplicit){
                        // Existing matching *unsaved* explicit checkpoint is
                        // still a safe ordinary media deduplication. A real
                        // committed copy instead stays for explicit review.
                        try{clearMediaHandoffFor(record.draft.draftId)}catch(_:DraftCheckpointChanged){refreshCheckpointConflict()}
                    }else if(!committed&&(!journalMayExist||pendingMediaTicket==record.ticket||pendingMediaResult?.ticket==record.ticket)&&
                        !savedDraftBroken&&(explicit==null||explicit.draftId==record.draft.draftId)){
                        val unchanged=try{withContext(Dispatchers.IO){draftStore.explicitFingerprint(explicit)}==record.ticket.expectedSavedFingerprint}
                            catch(_:DraftCheckpointChanged){refreshCheckpointConflict();false}
                        // Active picker restoration is useful even when the
                        // other window saved a newer explicit checkpoint;
                        // keep that newer file protected from subsequent Save.
                        restoreMediaDraft(record)
                        if(!unchanged&&savedDraft!=null){savedCheckpointConflict=true;error=checkpointConflictMessage}
                    }
                }else if(pendingMediaResult==null)setPendingMedia(null)
            }catch(_:Exception){handoffBroken=true;handoffRecord=null}
            if(draft==null&&recoverableDraft)showRecoveryPrompt=true
        }
        // A restored folder might have been removed in a newer notebook.
        // Recover to the real folder list, never an unexpected Home redirect.
        val nested=expandedDestination as? ExpandedDestination.Folder
        if(nested!=null && fresh.folders.none{it.id==nested.id}) expandedBack()
        val baseFolder=destination as? NotesDestination.Folder
        if(baseFolder!=null&&fresh.folders.none{it.id==baseFolder.id})navigate(NotesNavigation.FoldersTab)
        val original = draft?.original
        conflict = (original != null && fresh.notes.firstOrNull { it.id == original.id }?.let{it.copy(viewed=original.viewed)} != original)||
            draft?.let{d->fresh.notes.any{it.committedDraftId==d.draftId&&!committedDraftMatches(it,d)}}==true
        draft=draft?.let {edit->
            val folder=edit.folderId?.takeIf{id->fresh.folders.any{it.id==id}}
            val retained=edit.tags.filter{id->fresh.tags.any{it.id==id}}
            val changedContext=folder!=edit.folderId||retained!=edit.tags
            if(changedContext)error="A folder or tag changed on disk; unavailable assignments were removed from your draft. Text is kept."
            edit.copy(folderId=folder,tags=retained,newTags=edit.newTags.filter{id->fresh.tags.any{it.id==id}})
        }
        readable = true
        if(draft==null)refreshActiveRecoveryRead(fresh)
        val unused=deferredUnusedMediaUris.toList();deferredUnusedMediaUris.clear()
        unused.forEach{releaseIfUnused(it)}
        paperReminders.refresh()
    }

    fun open(note: Note?, newFolder: String? = if(expandedDestination==null||expandedDestination is ExpandedDestination.Folder)activeFolder else null) {
        if(!readable||draft!=null)return
        if(offerRecovery())return
        if(busy){
            // Preserve a real Edit tap from Home, Search, Folders or
            // Collections just as from Detail, without a stale route launch.
            if(note!=null&&notes.any{it.id==note.id})pendingEdit=PendingNoteEdit(note.id,destination,expandedStack.toList())
            return
        }
        val latest=if(note==null)null else (notes.firstOrNull{it.id==note.id}?:return)
        val actual=if(latest!=null)Draft(latest,latest.title,latest.body,latest.folderId)
            else newDraftAtCapturedFolder(newFolder,folders)?:run{error=missingNoteOriginFolderMessage;return}
        beginDraft(actual)
        if(latest!=null&&expandedDestination!=ExpandedDestination.Detail(latest.id))queueViewed(latest.id)
        conflict = false; error = null
    }
    fun openChecklist(folderId:String?=null){
        if(busy||!readable||draft!=null)return
        if(offerRecovery())return
        val actual=newDraftAtCapturedFolder(folderId,folders,checklist=true)?:run{error=missingNoteOriginFolderMessage;return}
        beginDraft(actual)
        conflict=false
    }
    fun openInCollection(id:String) {
        if(busy||!readable||draft!=null)return
        if(offerRecovery())return
        val custom=collections.firstOrNull{it.id==id}
        val known=id=="pinned"||smartCollections.any{it.id==id}||custom!=null||tags.any{"tag:"+it.id==id}
        if(!known)return
        val assigned=when {
            id.startsWith("tag:")->tags.filter{"tag:"+it.id==id}.map{it.id}
            custom!=null->custom.initialTagIds
            else->emptyList()
        }
        beginDraft(Draft(null,"","",null,assigned,id=="favorites",id=="archived",custom?.rules==null&&custom?.hasAttachments==true,id=="pinned"))
        conflict=false
    }
    fun changeTitle(s:String):Boolean=editDraft{it.copy(title=s)}
    fun changeBody(s:String){changeRichBody(s)}
    fun changeRichBody(text:String,editStart:Int?=null,editEnd:Int?=null,newSelectionStart:Int?=null,newSelectionEnd:Int?=null,taskOwner:Draft?=null,taskLine:Int?=null,virtual:Boolean=false):RichWritingChange?{
        val old=draft?:return null
        if((taskOwner!=null&&(taskOwner.draftId!=old.draftId||taskOwner.body!=old.body||taskOwner.checklistRows!=old.checklistRows))||busy||old.body==text)return null
        val result=if(!old.checklist)replaceRichWritingText(old.body,text,old.runs,pendingRichStyles,editStart,editEnd,newSelectionStart,newSelectionEnd)
            else {
                val changed=replaceRichText(old.body,text,old.runs,pendingRichStyles,editStart,editEnd)
                val caret=resolveRichReplacement(old.body,text,editStart,editEnd).newEnd
                val selection=richSelectionBounds(text,newSelectionStart?:caret,newSelectionEnd?:caret)
                RichWritingChange(changed.text,changed.runs,pendingRichStyles,selection.first,selection.second)
            }
        if(!editDraft{paperRowsEdit(it,it.copy(body=result.text,runs=result.runs,richVersion=1),if(taskLine==null)"prose"else if(virtual)"append"else "edit",taskLine?:-1)})return null
        pendingRichStyles=result.pending
        richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result
    }
    internal fun changePaperBookRows(expected:Draft,removeId:String?=null):Boolean{
        if(busy||draft!=expected)return false
        val shape=expected.templatePresentation?:return false
        val update=if(removeId==null)paperAddReadingEntry(shape,expected.body,expected.runs)
            else paperRemoveReadingEntry(shape,expected.body,expected.runs,removeId)
        return update!=null&&editDraft{it.copy(body=update.body,runs=update.runs,templatePresentation=update.shape)}
    }
    internal fun changePaperTemplateState(expected:Draft,shape:PaperTemplatePresentation):Boolean{
        val live=draft?:return false;val prior=live.templatePresentation?:return false
        if(live!=expected||!prior.layoutAttached||shape.copy(selectedMonth=prior.selectedMonth,completedDates=prior.completedDates,ratings=prior.ratings,hiddenDefaultMedia=prior.hiddenDefaultMedia)!=prior||!shape.isValid(live.body))return false
        return editDraft{it.copy(templatePresentation=shape)}
    }
    internal fun changePaperTemplateField(expected:Draft,field:PaperVisibleTemplateField,old:String,next:String,
        start:Int?,end:Int?,selA:Int,selB:Int):PaperTemplateFieldEditResult?{
        val live=draft?:return null;val prior=live.templatePresentation?:return null
        if(live!=expected||field!=paperVisibleTemplateField(prior,live.body,field.field.id)||old!=field.visible)return null
        val result=paperReplaceTemplateField(live.body,live.runs,
            PaperTemplateEditWindow(field.field.id,field.origin,field.start+field.raw.length),old,next,pendingRichStyles,start,end,selA,selB)?:return null
        val raw=field.raw.take(field.hidden)+result.fieldText
        val after=prior.replacingField(field.field.id,field.raw,raw,live.body,live.runs)?.third?:return null
        if(!editDraft{it.copy(body=result.body,runs=result.runs,templatePresentation=after,richVersion=1)})return null
        pendingRichStyles=result.pending;richSelectionStart=field.origin+result.selectionStart;richSelectionEnd=field.origin+result.selectionEnd
        return result
    }
    internal fun togglePaperTemplateTask(expected:Draft,f:PaperVisibleTemplateField):Boolean{
        val shape=expected.templatePresentation?:return false
        if(draft!=expected||f.task==null||f!=paperVisibleTemplateField(shape,expected.body,f.field.id))return false
        val line=expected.body.substring(0,f.start).count{it=='\n'}
        val replacement=changeChecklistLine(expected.body,line){it.copy(checked=!it.checked)}
        if(replacement==expected.body)return false
        return editDraft{it.copy(body=replacement,runs=replaceRichText(it.body,replacement,it.runs).runs)}
    }
    fun changeFolder(id:String?):Boolean=(id==null||folders.any{it.id==id})&&editDraft{it.copy(folderId=id)}
    fun changeArtwork(index:Int?){changeCover(index,null)}
    fun changeNoteAppearance(themeIndex:Int?,paperColor:String?,penColor:String?):Boolean{
        val paper=paperColor?.let(::canonicalNoteColor);val pen=penColor?.let(::canonicalNoteColor)
        if(paperColor!=null&&paper==null||penColor!=null&&pen==null||!validNoteAppearance(draft?.artIndex,themeIndex,paper,pen)){
            error="Choose a valid note theme and six-digit colors.";return false
        }
        return editDraft{it.copy(themeIndex=themeIndex,paperColor=paper,penColor=pen)}
    }
    fun changeNoteTheme(index:Int?){changeNoteAppearance(index,null,null)}
    fun changePaperColor(color:String?){val current=draft?:return;changeNoteAppearance(current.themeIndex,color,current.penColor)}
    fun changePenColor(color:String?){val current=draft?:return;changeNoteAppearance(current.themeIndex,current.paperColor,color)}
    internal fun beginPaperTemplate(template:NoteTemplate,originPage:String,prepared:PaperPreparedTemplate?=null):Boolean{
        if(expandedDestination!=ExpandedDestination.Templates||visiblePageStateKey!=originPage||
            busy||!readable||draft!=null||!validNoteTemplate(template))return false
        if(offerRecovery())return false
        val folder=(expandedStack.lastOrNull{it is ExpandedDestination.Folder} as? ExpandedDestination.Folder)?.id?:activeFolder
        val base=newDraftAtCapturedFolder(folder,folders)?:run{error=missingNoteOriginFolderMessage;return false}
        val actual=if(prepared==null)applyNoteTemplate(base,template,false) else if(prepared.recipe==paperTemplateRecipes[template.id]&&prepared.recipe.original==template)prepared.apply(base,false) else null
        if(actual==null)return false
        beginDraft(actual);resetRichTyping();return true
    }
    internal fun applyTemplate(template:NoteTemplate,replaceConfirmed:Boolean=false,prepared:PaperPreparedTemplate?=null):Boolean{
        val current=draft?:return false
        if(busy||isRecordingVoice)return false
        val replacement=if(prepared==null)applyNoteTemplate(current,template,replaceConfirmed) else if(prepared.recipe==paperTemplateRecipes[template.id]&&prepared.recipe.original==template)prepared.apply(current,replaceConfirmed) else null
        if(replacement==null){
            error=if(current.hasWrittenContent&&!replaceConfirmed)"Confirm before replacing your written title and text." else "This template is unavailable."
            return false
        }
        if(!editDraft{replacement})return false
        resetRichTyping()
        return true
    }
    fun changeDraftTags(ids:List<String>){if(ids.all{id->tags.any{it.id==id}})editDraft{it.copy(tags=ids.distinct())}}
    // Resolve tag on the latest authoritative draft at the actual tap;
    // rapid toggles must not overwrite another selection via stale UI data.
    fun toggleDraftTag(id:String):Boolean=tags.any{it.id==id}&&editDraft{
        it.copy(tags=if(id in it.tags)it.tags-id else it.tags+id)
    }
    fun toggleDraftFavorite():Boolean=editDraft{it.copy(favorite=!it.favorite)}
    fun toggleDraftPinned():Boolean=editDraft{it.copy(pinned=!it.pinned)}
    fun reportOpeningLeadNeedsWord(){if(!busy)error=openingLeadNeedsWordMessage}
    internal fun reportChecklistActionChanged(){if(!busy)error="The checklist changed. Open task actions again."}
    internal fun clearChecklistActionChanged(){if(error=="The checklist changed. Open task actions again.")error=null}
    fun applyRichCommand(commandId:String,start:Int,end:Int,slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):IntRange?{
        val current=draft?:return null
        if(busy)return null
        val result=applyRichCommandCore(current.body,current.runs,pendingRichStyles,commandId,start,end,slashStart,slashEnd,expectedSlash,current.checklist)
        if(result==null){
            if(commandId=="lead-word")reportOpeningLeadNeedsWord()
            return null
        }
        if(!editDraft{it.copy(body=result.text,runs=result.runs,richVersion=1)})return null
        if(commandId=="lead-word"&&error==openingLeadNeedsWordMessage)error=null
        pendingRichStyles=result.pending
        richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result.selectionStart..result.selectionEnd
    }
    fun applyRichLink(url:String?,start:Int,end:Int,slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):IntRange?{
        val current=draft?:return null
        if(busy)return null
        val result=applyRichLinkCore(current.body,current.runs,pendingRichStyles,url,start,end,slashStart,slashEnd,expectedSlash)?:return null
        if(!editDraft{paperRowsEdit(it,it.copy(body=result.text,runs=result.runs,richVersion=1),"prose")})return null
        pendingRichStyles=result.pending
        richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result.selectionStart..result.selectionEnd
    }
    fun consumeRichSlash(start:Int,end:Int,expectedSlash:String?=null):IntRange?{
        val current=draft?:return null
        if(busy)return null
        val result=consumeRichSlashCore(current.body,current.runs,start,end,expectedSlash)?:return null
        if(!editDraft{it.copy(body=result.text,runs=result.runs,richVersion=1)})return null
        resetRichTyping()
        richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result.selectionStart..result.selectionEnd
    }
    fun formatSelection(start:Int,end:Int,kind:String):IntRange?{
        if(kind=="checklist"){convertDraftToChecklist();return null}
        val id=when(kind){"heading"->"heading-2";"strikethrough"->"strike";else->kind}
        return applyRichCommand(id,start,end)
    }
    private fun remapDraftBody(d:Draft,text:String,typing:Boolean=false):Draft{
        val remapped=replaceRichText(d.body,text,d.runs,if(typing)pendingRichStyles else emptyMap())
        return d.copy(body=remapped.text,runs=remapped.runs,richVersion=1)
    }
    /** A structural slash command and the resulting actual checklist are
     * one undo snapshot, never two partial mutations. */
    fun convertDraftToChecklist(slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):Boolean{
        val current=draft?:return false
        if(current.checklist||busy)return false
        val projected=convertRichWritingToChecklist(current.body,current.runs,slashStart,slashEnd,expectedSlash)?:return false
        if(!editDraft{paperRowsEdit(it,it.copy(body=projected.text,runs=projected.runs,checklist=true,richVersion=1),"convert")})return false
        resetRichTyping();return true
    }
    fun insertChecklistParagraphAfter(taskLine:Int,slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):Int?{
        val current=draft?:return null
        if(!current.checklist||busy)return null
        val changed=insertRichChecklistParagraphAfter(current.body,current.runs,taskLine,slashStart,slashEnd,expectedSlash)?:return null
        if(!editDraft{paperRowsEdit(it,it.copy(body=changed.text,runs=changed.runs,richVersion=1),"prose")})return null
        resetRichTyping();richSelectionStart=changed.selectionStart;richSelectionEnd=changed.selectionEnd
        return changed.selectionStart
    }
    fun enterChecklistTask(taskLine:Int,rawSelectionStart:Int,rawSelectionEnd:Int,expectedTaskText:String?=null):Int?{
        val current=draft?:return null
        if(!current.checklist||busy)return null
        val result=enterRichChecklistTask(current.body,current.runs,taskLine,rawSelectionStart,rawSelectionEnd,expectedTaskText)?:return null
        if(!editDraft{paperRowsEdit(it,it.copy(body=result.text,runs=result.runs,richVersion=1),"enter",taskLine)})return null
        resetRichTyping();richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result.selectionStart
    }
    /** Actual introduction or interleaved prose uses the normal writing
     * paragraph semantics, never the task-marker mutation path. */
    fun changeRichChecklistProseBody(text:String,editStart:Int?=null,editEnd:Int?=null,
        newSelectionStart:Int?=null,newSelectionEnd:Int?=null):RichWritingChange?{
        val current=draft?:return null
        if(!current.checklist||busy||current.body==text)return null
        val result=replaceRichChecklistProseText(current.body,text,current.runs,pendingRichStyles,
            editStart,editEnd,newSelectionStart,newSelectionEnd)?:return null
        if(!editDraft{paperRowsEdit(it,it.copy(body=result.text,runs=result.runs,richVersion=1),"prose")})return null
        pendingRichStyles=result.pending
        richSelectionStart=result.selectionStart;richSelectionEnd=result.selectionEnd
        return result
    }
    fun changeDraftChecklistIntro(text:String,editStart:Int?=null,editEnd:Int?=null,newSelectionStart:Int?=null,newSelectionEnd:Int?=null){
        val before=draft?:return
        if(!before.checklist)return
        val changed=changeRichChecklistIntro(before.body,before.runs,text,pendingRichStyles,editStart,editEnd)
        if(editDraft{paperRowsEdit(it,it.copy(body=changed.text,runs=changed.runs),"prose")}&&newSelectionStart!=null&&newSelectionEnd!=null){
            val selection=richSelectionBounds(text,newSelectionStart,newSelectionEnd)
            richSelectionStart=selection.first;richSelectionEnd=selection.second
        }
    }
    fun toggleDraftChecklist(lineIndex:Int){editDraft{d->paperRowsEdit(d,remapDraftBody(d,changeChecklistLine(d.body,lineIndex){task->task.copy(checked=!task.checked)}),"toggle",lineIndex)}}
    fun addDraftChecklist(text:String){
        val clean=text.replace("\n"," ").replace("\r"," ")
        if(clean.isBlank())return
        editDraft{d->
            val placeholder=draftChecklistLines(d.body).firstOrNull{!it.second.checked&&it.second.text.isBlank()}
            val body=if(placeholder!=null)changeChecklistLine(d.body,placeholder.first){it.copy(text=clean)}
                else listOf(d.body.trimEnd('\n'),"- [ ] "+clean).filter{it.isNotEmpty()}.joinToString("\n")
            paperRowsEdit(d,remapDraftBody(d,body),if(placeholder!=null)"edit"else "append",placeholder?.first?:-1)
        }
    }
    fun editDraftChecklist(lineIndex:Int,text:String){editDraft{d->paperRowsEdit(d,remapDraftBody(d,changeChecklistLine(d.body,lineIndex){task->task.copy(text=text)},typing=true),"edit",lineIndex)}}
    fun moveDraftChecklist(lineIndex:Int,direction:Int){editDraft{d->
        val lin=draftChecklistLines(d.body).map{it.first};val dst=lin.getOrNull(lin.indexOf(lineIndex)+(if(direction<0)-1 else 1))?:return@editDraft d
        val moved=moveRichChecklistLine(d.body,d.runs,lineIndex,direction);paperRowsEdit(d,d.copy(body=moved.text,runs=moved.runs),"move",lineIndex,dst)
    }}
    fun moveDraftChecklistTo(sourceLine:Int,targetLine:Int){editDraft{d->
        val moved=moveRichChecklistTo(d.body,d.runs,sourceLine,targetLine);paperRowsEdit(d,d.copy(body=moved.text,runs=moved.runs),"move",sourceLine,targetLine)
    }}
    internal fun setPaperChecklistDue(due:Long?):Boolean=editDraft{it.copy(checklistDueAt=due)}
    internal fun clearPaperCompletedChecklist():Boolean=editDraft{d->
        var result=d
        draftChecklistLines(d.body).filter{it.second.checked}.map{it.first}.sortedDescending().forEach{line->result=paperRowsEdit(result,remapDraftBody(result,changeChecklistLine(result.body,line){null}),"remove",line)};result
    }
    internal fun sortPaperChecklist(sort:Int):Boolean=editDraft{d->
        val all=draftChecklistLines(d.body);val rows=all.filter{it.second.text.isNotBlank()}
        val order=(when(sort){0->rows.sortedBy{it.second.checked};1->rows.sortedBy{it.second.text.lowercase(java.util.Locale.ROOT)};else->rows.sortedByDescending{it.second.text.lowercase(java.util.Locale.ROOT)}})+all.filter{it.second.text.isBlank()}
        val slots=all.map{it.first}.sorted();val live=all.map{it.first}.toMutableList()
        var result=d
        order.forEachIndexed{i,row->val current=live.indexOf(row.first);if(current!=i&&current>=0){val moved=moveRichChecklistTo(result.body,result.runs,slots[current],slots[i]);result=paperRowsEdit(result,result.copy(body=moved.text,runs=moved.runs),"move",slots[current],slots[i]);live.add(i,live.removeAt(current))}}
        result
    }
    fun removeDraftChecklist(lineIndex:Int){editDraft{d->paperRowsEdit(d,remapDraftBody(d,changeChecklistLine(d.body,lineIndex){null}),"remove",lineIndex)}}
    fun removeDraftAttachment(id:String){editDraft{it.copy(attachments=it.attachments.filterNot{a->a.id==id})}}
    internal fun paperScanHandoffToken(draftId:String):String?=pendingMediaTicket?.takeIf{
        it.draftId==draftId&&it.kind=="scan"&&pendingScanToken==null&&pendingScanPath==null&&handoffRecord?.ticket==it
    }?.token
    internal fun cancelPaperScanHandoff(draftId:String,token:String){
        if(paperScanHandoffToken(draftId)!=token)return
        // Retain the real recovery checkpoint, including earlier unsaved media.
        // Only the scanner's in-flight ticket is cleared on explicit close.
        setPendingMedia(null);flushPending()
    }
    internal suspend fun addPaperScanAttachments(draftId:String,token:String,attachments:List<NoteAttachment>):Boolean=withContext(kotlinx.coroutines.NonCancellable){
        val current=draft?:return@withContext false
        val record=handoffRecord?:return@withContext false
        if(current.draftId!=draftId||busy||saveRequested||!readable||paperScanHandoffToken(draftId)!=token||handoffCheckpointConflict||
            attachments.isEmpty()||attachments.any{a->a.sourceKind!=NoteAttachmentKind.SCAN||a.size<=0||a.mime!="application/pdf"||Uri.parse(a.uri).authority!=getApplication<Application>().packageName+".editorfiles"}||
            attachments.map{it.id}.distinct().size!=attachments.size||current.attachments.any{a->attachments.any{it.id==a.id}})return@withContext false
        busy=true
        try{withActiveRecoveryPaused{
            val updated=current.copy(attachments=current.attachments+attachments,modified=System.currentTimeMillis())
            val next=MediaHandoffRecord(updated,record.ticket)
            // Attach the whole captured page set before changing visible draft
            // or releasing scanner originals. Process death recovers every
            // committed new page together; no partial attachment history.
            guardActiveCheckpointMutation(setOf(record.draft.draftId,next.draft.draftId),true){handoffStore.writeHandoffExpected(record,next)}
            handoffRecord=next
            undoStack=(undoStack+current).takeLast(60);redoStack=emptyList()
            stagedGrantUris.addAll(updated.attachments.map{it.uri});draft=updated;refreshLiveAttachmentReferences()
            activeRecoveryAfterDurableMedia(updated,savedDraft,next)
            setPendingMedia(null);error=null;true
        }}catch(_:DraftCheckpointChanged){refreshCheckpointConflict();false}
        catch(_:Exception){error="Couldn't save the scanned pages. Your original draft and captures remain.";false}
        finally{busy=false;flushPending()}
    }
    fun addDraftAttachment(draftId:String,attachment:NoteAttachment){
        if(draft?.draftId!=draftId){releaseIfUnused(attachment.uri);return}
        if(draft?.attachments?.any{it.id==attachment.id}==true)return
        if(!editDraft{it.copy(attachments=it.attachments+attachment)})releaseIfUnused(attachment.uri)
    }
    private fun mutate(kind:String,target:String?=null,operation:(NotebookSnapshot)->NotebookSnapshot){
        if(!readable||busy)return
        val expected=snapshot()
        perform(kind,target) { publish(withContext(Dispatchers.IO){operation(expected)}) }
    }
    internal var lastCreatedFolderReceipt by mutableStateOf(savedState.get<ArrayList<String>>("paper.lastCreatedFolder")?.takeIf{it.size==2}?.let{fields->fields[0].toLongOrNull()?.let{PaperFolderCreateReceipt(it,fields[1])}});private set
    private fun recordCreatedFolder(value:PaperFolderCreateReceipt?){lastCreatedFolderReceipt=value;savedState["paper.lastCreatedFolder"]=value?.let{arrayListOf(it.sequence.toString(),it.id)}}
    fun createFolder(name:String,color:Int=0,icon:Int=0,description:String="",cover:Int=-1,paperIllustration:Int?=null,
        pinned:Boolean=false,parentId:String?=null,customCover:CustomNoteCover?=null,catalogArtworkID:String?=null,catalogArtworkSHA256:String?=null) {
        if(!readable||busy||name.trim().isEmpty()||name.trim().length>120||folders.any{it.name.equals(name.trim(),true)})return
        val expected=snapshot();val oldIds=expected.folders.map{it.id}.toSet()
        recordCreatedFolder(null)
        perform("create-folder",name.trim()){
            val sequence=lastMutation?.takeIf{it.operation=="create-folder"&&it.state==NotesMutationState.RUNNING}?.sequence
            val next=withContext(Dispatchers.IO){book.createFolder(expected,name,color,icon,description,cover,paperIllustration,pinned,parentId,customCover,catalogArtworkID,catalogArtworkSHA256)}
            val actual=next.folders.singleOrNull{it.id !in oldIds}
            publish(next)
            if(sequence!=null&&actual!=null)recordCreatedFolder(PaperFolderCreateReceipt(sequence,actual.id))
        }
    }
    internal fun setPaperFolderPinned(id:String,pinned:Boolean){
        val f=folders.firstOrNull{it.id==id}?:return
        if(!readable||busy)return
        mutate("update-folder",id){book.updateFolder(it,id,f.name,f.color,f.icon,f.description,f.cover,f.paperIllustration,pinned,f.parentId,f.customCover)}
    }
    private var paperFolderAppearanceSession by mutableStateOf<PaperFolderAppearanceRequest?>(null)
    internal var paperFolderAppearanceChoice by mutableStateOf<PaperFolderAppearanceChoice?>(null);private set
    private fun currentPaperFolderDetail(id:String)=when(val route=expandedDestination){
        is ExpandedDestination.Folder->route.id==id
        null->(destination as? NotesDestination.Folder)?.id==id
        else->false
    }
    internal fun openPaperFolderAppearance(original:NoteFolder,owner:Any){
        if(owner!==homeDeleteRouteOwner||!currentPaperFolderDetail(original.id)||!readable||busy||draft!=null||drawingSession!=null||drawingOpenPending||showRecoveryPrompt||activeRecoveryPrompt!=null||folders.none{it==original})return
        val expected=snapshot()
        showExpanded(ExpandedDestination.FolderAppearance(original.id))
        if(expandedDestination==ExpandedDestination.FolderAppearance(original.id))startPaperFolderAppearance(original,expected)
    }
    private fun startPaperFolderAppearance(original:NoteFolder,expected:NotebookSnapshot){
        clearPaperFolderAppearance()
        val session=PaperFolderAppearanceRequest(homeDeleteRouteOwner,original,expected)
        paperFolderAppearanceSession=session
        paperFolderAppearanceChoice=PaperFolderAppearanceChoice.from(original)
        beginPaperFolderForm(session.formId)
    }
    internal fun paperFolderAppearanceFor(id:String):PaperFolderAppearanceRequest? = paperFolderAppearanceSession?.takeIf{
        it.original.id==id&&it.owner===homeDeleteRouteOwner&&expandedDestination==ExpandedDestination.FolderAppearance(id)
    }
    // A process-restored route reads the current real record; an existing
    // session retains its exact original snapshot and is never silently rebased.
    internal fun restorePaperFolderAppearance(id:String,owner:Any){
        if(owner!==homeDeleteRouteOwner||expandedDestination!=ExpandedDestination.FolderAppearance(id)||!readable||busy||draft!=null||drawingSession!=null||showRecoveryPrompt||activeRecoveryPrompt!=null||paperFolderAppearanceFor(id)!=null)return
        val original=folders.firstOrNull{it.id==id}?:return
        startPaperFolderAppearance(original,snapshot())
    }
    private fun clearPaperFolderAppearance(){
        paperFolderAppearanceSession?.let{endPaperFolderForm(it.formId)}
        paperFolderAppearanceSession=null;paperFolderAppearanceChoice=null
    }
    internal fun canEditPaperFolderAppearance(request:PaperFolderAppearanceRequest):Boolean=request.canEdit(
        paperFolderAppearanceFor(request.original.id),homeDeleteRouteOwner,expandedDestination,snapshot(),readable&&!busy&&draft==null&&drawingSession==null&&!showRecoveryPrompt&&activeRecoveryPrompt==null)
    internal fun changePaperFolderAppearance(request:PaperFolderAppearanceRequest,shown:PaperFolderAppearanceChoice,next:PaperFolderAppearanceChoice):Boolean{
        if(!canEditPaperFolderAppearance(request)||paperFolderAppearanceChoice!=shown||!next.validFor(request.original))return false
        paperFolderAppearanceChoice=next
        return true
    }
    internal fun cancelPaperFolderAppearance(request:PaperFolderAppearanceRequest){
        if(paperFolderAppearanceFor(request.original.id)!==request||busy)return
        expandedBack()
    }
    internal fun applyPaperFolderAppearance(request:PaperFolderAppearanceRequest,shown:PaperFolderAppearanceChoice):Boolean{
        if(!canEditPaperFolderAppearance(request)||paperFolderAppearanceChoice!=shown||paperFolderPhotoBusy||!shown.validFor(request.original)||shown==PaperFolderAppearanceChoice.from(request.original))return false
        perform("folder-appearance",request.original.id){
            val updated=withContext(Dispatchers.IO){book.updateFolderAppearance(request.expected,request.original,shown.color,shown.icon,shown.cover,shown.illustration,shown.custom,shown.catalogID,shown.catalogSHA)}
            publish(updated)
            val saved=updated.folders.singleOrNull{it.id==request.original.id}
            if(saved==shown.applyTo(request.original)&&paperFolderAppearanceFor(request.original.id)===request)expandedBack()
        }
        return true
    }
    private var paperFolderFormId:String?=null
    private var paperFolderPhoto by mutableStateOf<CustomNoteCover?>(null)
    private var paperFolderCandidate by mutableStateOf<CustomNoteCover?>(null)
    private var paperFolderPhotoCatalog by mutableStateOf<Pair<String,String>?>(null)
    private var paperFolderCandidateCatalog by mutableStateOf<Pair<String,String>?>(null)
    private var folderPhotoGeneration=0L
    internal var paperFolderPhotoBusy by mutableStateOf(false);private set
    internal var paperFolderPhotoError by mutableStateOf<String?>(null);private set
    internal fun beginPaperFolderForm(id:String){if(paperFolderFormId!=id){folderPhotoGeneration++;paperFolderFormId=id;paperFolderPhoto=null;paperFolderCandidate=null;paperFolderPhotoCatalog=null;paperFolderCandidateCatalog=null;paperFolderPhotoBusy=false;paperFolderPhotoError=null}}
    internal fun endPaperFolderForm(id:String){if(paperFolderFormId==id){folderPhotoGeneration++;paperFolderFormId=null;paperFolderPhoto=null;paperFolderCandidate=null;paperFolderPhotoCatalog=null;paperFolderCandidateCatalog=null;paperFolderPhotoBusy=false;paperFolderPhotoError=null}}
    internal fun paperFolderCurrentPhoto(id:String)=paperFolderPhoto.takeIf{paperFolderFormId==id}
    internal fun paperFolderCandidatePhoto(id:String)=paperFolderCandidate.takeIf{paperFolderFormId==id}
    internal fun paperFolderCurrentCatalog(id:String)=paperFolderPhotoCatalog.takeIf{paperFolderFormId==id}
    internal fun paperFolderCandidateCatalog(id:String)=paperFolderCandidateCatalog.takeIf{paperFolderFormId==id}
    internal fun paperFolderFormGeneration(id:String)=folderPhotoGeneration.takeIf{paperFolderFormId==id}
    internal suspend fun stagePaperFolderCatalog(id:String,owner:Any,generation:Long,entry:PaperAssetEntry,cover:CustomNoteCover):Boolean{
        fun current()=paperFolderFormId==id&&folderPhotoGeneration==generation&&owner===homeDeleteRouteOwner&&expandedDestination==ExpandedDestination.CreateFolder&&readable&&!busy&&!paperFolderPhotoBusy
        if(!current()||"folder" !in entry.roles||cover.width!=entry.width||cover.height!=entry.height)return false
        val valid=withContext(Dispatchers.Default){cover.isValid&&paperAssetSha256(cover.bytes())==entry.sha256}
        if(!valid||!current())return false
        paperFolderCandidate=cover;paperFolderCandidateCatalog=entry.id to entry.sha256;folderPhotoGeneration++
        paperFolderPhotoError=null;return true
    }
    internal fun resetPaperFolderCandidate(id:String){if(paperFolderFormId==id){folderPhotoGeneration++;paperFolderCandidate=paperFolderPhoto;paperFolderCandidateCatalog=paperFolderPhotoCatalog;paperFolderPhotoBusy=false;paperFolderPhotoError=null}}
    internal fun applyPaperFolderCandidate(id:String){if(paperFolderFormId==id&&!paperFolderPhotoBusy){paperFolderPhoto=paperFolderCandidate;paperFolderPhotoCatalog=paperFolderCandidateCatalog}}
    internal fun paperFolderPhotoFailure(id:String){if(paperFolderFormId==id)paperFolderPhotoError="Photo picker unavailable."}
    internal fun pickPaperFolderPhoto(id:String,uri:Uri?){
        if(uri==null||paperFolderFormId!=id||paperFolderPhotoBusy)return
        val generation=++folderPhotoGeneration;paperFolderPhotoBusy=true;paperFolderPhotoError=null
        viewModelScope.launch{
            try{
                val image=withContext(Dispatchers.IO){normalizeCustomNoteCover(getApplication<Application>(),uri)}
                if(paperFolderFormId==id&&generation==folderPhotoGeneration){paperFolderCandidate=image;paperFolderCandidateCatalog=null}
            }catch(e:CancellationException){throw e}catch(_:Exception){if(paperFolderFormId==id&&generation==folderPhotoGeneration)paperFolderPhotoError="Couldn't read this photo. Your previous choice is kept."}
            finally{if(paperFolderFormId==id&&generation==folderPhotoGeneration)paperFolderPhotoBusy=false}
        }
    }
    fun setNoteMetadata(id:String,pinned:Boolean?=null,favorite:Boolean?=null,archived:Boolean?=null,tags:List<String>?=null,attachments:List<NoteAttachment>?=null) {
        if(notes.none{it.id==id})return
        mutate("update-note-metadata",id){book.updateNoteMetadata(it,id,pinned,favorite,archived,tags,attachments)}
    }
    internal var lastCreatedPaperCatalog by mutableStateOf(savedState.get<ArrayList<String>>("paper.lastCreatedCatalog")?.takeIf{it.size==3}?.let{f->f[1].toLongOrNull()?.let{PaperCatalogCreateReceipt(f[0],it,f[2])}});private set
    private fun recordPaperCatalog(value:PaperCatalogCreateReceipt?){lastCreatedPaperCatalog=value;savedState["paper.lastCreatedCatalog"]=value?.let{arrayListOf(it.kind,it.sequence.toString(),it.id)}}
    fun createTag(name:String,color:Int=0,pinned:Boolean=false,noteIds:List<String>?=null){
        if(!readable||busy||name.isBlank()||tags.any{it.name.equals(name.trim(),true)})return
        val expected=snapshot();val prior=expected.tags.map{it.id}.toSet();recordPaperCatalog(null)
        perform("create-tag",name.trim()){
            val sequence=lastMutation?.sequence
            val next=withContext(Dispatchers.IO){book.createTag(expected,name,color,pinned,noteIds)};val actual=next.tags.singleOrNull{it.id !in prior};publish(next)
            if(sequence!=null&&actual!=null)recordPaperCatalog(PaperCatalogCreateReceipt("tag",sequence,actual.id))
        }
    }
    fun saveCollection(id:String?=null,name:String,description:String="",tagIds:List<String> = emptyList(),requireAll:Boolean=false,hasAttachments:Boolean=false,rules:List<PaperCollectionRule>?=null){
        if(name.isBlank()||!readable||busy)return
        val expected=snapshot();val prior=expected.collections.map{it.id}.toSet();if(id==null)recordPaperCatalog(null)
        perform("save-collection",id?:name.trim()){
            val sequence=lastMutation?.sequence
            val next=withContext(Dispatchers.IO){book.saveCollection(expected,id,name,description,tagIds,requireAll,hasAttachments,rules)};val actual=if(id==null)next.collections.singleOrNull{it.id !in prior}else null;publish(next)
            if(sequence!=null&&actual!=null)recordPaperCatalog(PaperCatalogCreateReceipt("collection",sequence,actual.id))
        }
    }
    fun updateTag(id:String,name:String,color:Int,pinned:Boolean?=null,noteIds:List<String>?=null) {
        if(name.isBlank()||tags.none{it.id==id})return
        mutate("update-tag",id){book.updateTag(it,id,name,color,pinned,noteIds)}
    }
    internal fun movePaperNote(note:Note,folderId:String?){
        if(!readable||busy||notes.none{it.id==note.id}||(folderId!=null&&folders.none{it.id==folderId}))return
        mutate("move-note",note.id){book.moveNote(it,note.id,folderId,expectedNote=note)}
    }
    fun deleteTag(id:String) {
        if(tags.none{it.id==id})return
        mutate("delete-tag",id){book.deleteTag(it,id)}
    }
    fun deleteCollection(id:String) {
        if(collections.none{it.id==id})return
        mutate("delete-collection",id){book.deleteCollection(it,id)}
    }
    fun toggleChecklist(id:String,lineIndex:Int,expected:Note?=null) {
        if(notes.none{it.id==id&&(expected==null||expected==it)})return
        mutate("toggle-checklist",id+":"+lineIndex){if(expected!=null&&expected !in it.notes)throw NotebookChanged();book.toggleChecklist(it,id,lineIndex)}
    }
    internal fun removePaperAttachments(expected:NotebookSnapshot,selected:List<Pair<String,String>>):Boolean{
        if(!readable||busy||snapshot()!=expected||selected.isEmpty())return false
        perform("remove-attachments",null){publish(withContext(Dispatchers.IO){book.removeAttachments(expected,selected)})}
        return true
    }
    fun removeAttachment(noteId:String,attachmentId:String) {
        if(notes.none{n->n.id==noteId&&n.attachments.any{it.id==attachmentId}})return
        mutate("remove-attachment",attachmentId){book.removeAttachment(it,noteId,attachmentId)}
    }
    fun shareNote(id:String) {
        val note=notes.firstOrNull{it.id==id}?:return
        val context=getApplication<Application>()
        val shareBody=listOf(plainShareNoteBody(note),paperTemplateTypedText(note.templatePresentation),paperTemplateImageDisclosure(note),paperStickerTextDisclosure(note)).filter{it.isNotBlank()}.joinToString("\n\n")
        val send=Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_SUBJECT,note.displayTitle)
            .putExtra(Intent.EXTRA_TEXT,listOf(note.title,shareBody).filter{it.isNotBlank()}.joinToString("\n\n"))
        try {
            context.startActivity(Intent.createChooser(send,"Share note").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch(_:Exception){Toast.makeText(context,"No sharing app is available.",Toast.LENGTH_SHORT).show()}
    }
    fun recordSearch(query:String){
        if(!readable)return
        val clean=query.trim().takeCompleteGraphemes(200)
        if(clean.isEmpty())return
        if(!busy&&pendingHistory.isEmpty()&&recentSearches.firstOrNull().equals(clean,true))return
        pendingHistory=enqueueSearchHistory(pendingHistory,SearchHistoryWrite.Record(clean))
        flushPending()
    }
    fun clearSearches(){
        if(!readable)return
        if(!busy&&pendingHistory.isEmpty()&&recentSearches.isEmpty())return
        pendingHistory=enqueueSearchHistory(pendingHistory,SearchHistoryWrite.Clear)
        flushPending()
    }
    internal fun restorePaperArchived(expected:NotebookSnapshot,selected:List<Note>):Boolean{
        if(!readable||busy||snapshot()!=expected||selected.isEmpty())return false
        perform("restore-archive",null){publish(withContext(Dispatchers.IO){book.restoreArchived(expected,selected)})};return true
    }
    internal fun trashPaperNotes(expected:NotebookSnapshot,selected:List<Note>):Boolean{
        if(!readable||busy||snapshot()!=expected||selected.isEmpty())return false
        perform("trash-notes",null){publish(withContext(Dispatchers.IO){book.moveToTrashBatch(expected,selected)});selected.forEach{paperReminders.deleted(it.id)}};return true
    }
    internal fun restorePaperDeleted(expected:NotebookSnapshot,row:DeletedNote,remap:Boolean=false,folderId:String?=null,tagIds:List<String>?=null):Boolean{
        if(!readable||busy||snapshot()!=expected||row !in expected.deletedNotes)return false
        perform("restore-deleted",row.id){publish(withContext(Dispatchers.IO){book.restoreDeleted(expected,row.id,remap,folderId,tagIds)})};return true
    }
    internal fun restorePaperDeletedBatch(expected:NotebookSnapshot,selected:List<DeletedNote>):Boolean{
        if(!readable||busy||snapshot()!=expected||selected.isEmpty())return false
        perform("restore-deleted",null){publish(withContext(Dispatchers.IO){book.restoreDeletedBatch(expected,selected)})};return true
    }
    internal fun deletePaperTrash(expected:NotebookSnapshot,selected:List<DeletedNote>):Boolean{
        if(!readable||busy||snapshot()!=expected||selected.isEmpty())return false
        perform("permanent-delete",null){publish(withContext(Dispatchers.IO){book.permanentlyDeleteBatch(expected,selected)})};return true
    }
    internal fun restorePaperRevision(expected:NotebookSnapshot,note:Note,revision:NoteRevision):Boolean{
        if(!readable||busy||snapshot()!=expected||revision.noteId!=note.id)return false
        perform("restore-revision",note.id){publish(withContext(Dispatchers.IO){book.restoreRevision(expected,note.id,revision.id,note)})};return true
    }
    internal fun deletePaperRevision(expected:NotebookSnapshot,revision:NoteRevision):Boolean{
        if(!readable||busy||snapshot()!=expected||revision !in expected.revisions)return false
        perform("delete-revision",revision.id){publish(withContext(Dispatchers.IO){book.deleteRevision(expected,revision.noteId,revision.id)})};return true
    }
    // A Home menu may outlive the composition or Activity that showed it.
    // Rotate the actual route incarnation on navigation/editor/drawing entry,
    // and hold the single exact active destructive confirmation transiently.
    internal val homeDeleteRouteCurrent get()=destination==NotesDestination.Home&&expandedStack.isEmpty()&&
        draft==null&&drawingSession==null&&!drawingOpenPending&&!showRecoveryPrompt&&activeRecoveryPrompt==null
    private fun invalidateHomeDeleteRoute(){
        homeDeleteRouteOwner=Any();homeDeleteRequest=null;homeDeletePending=false
        pageNoteDeleteRequest=null;pageNoteDeletePending=false
        readerRemovalRequest=null;readerRemovalPending=false;readerRemovalError=null
    }
    internal fun requestHomeDelete(note:Note,owner:Any){
        if(owner!==homeDeleteRouteOwner||!homeDeleteRouteCurrent||!readable||busy||homeDeletePending||
            homeDeleteRequest!=null||pageNoteDeleteRequest!=null||readerRemovalRequest!=null||notes.none{it==note})return
        homeDeleteRequest=HomeNoteDeleteRequest(note,owner)
    }
    internal fun canConfirmHomeDelete(request:HomeNoteDeleteRequest)=request.canConfirm(homeDeleteRequest,
        homeDeleteRouteOwner,homeDeleteRouteCurrent,notes.firstOrNull{it.id==request.note.id},readable,busy,homeDeletePending)
    internal fun dismissHomeDelete(request:HomeNoteDeleteRequest){
        if(homeDeleteRequest===request&&!homeDeletePending)homeDeleteRequest=null
    }
    internal fun finishHomeDelete(request:HomeNoteDeleteRequest){
        if(homeDeleteRequest!==request||!homeDeletePending||busy)return
        if(notes.none{it.id==request.note.id})homeDeleteRequest=null
        homeDeletePending=false
    }
    internal fun confirmHomeDelete(request:HomeNoteDeleteRequest):Boolean{
        if(!canConfirmHomeDelete(request))return false
        homeDeletePending=true
        // removeNote captures the current complete notebook and commits its
        // real CAS. An unrelated changed note does not retarget this request.
        removeNote(request.note.id)
        return true
    }
    private fun pageDeleteSurfaceCurrent()=draft==null&&drawingSession==null&&!drawingOpenPending&&!showRecoveryPrompt&&activeRecoveryPrompt==null
    private fun pageDeleteRouteCurrent(note:Note):Boolean{
        if(!pageDeleteSurfaceCurrent())return false
        return when(val route=expandedDestination){
            is ExpandedDestination.Detail->route.id==note.id
            is ExpandedDestination.Folder->!note.archived&&note.folderId==route.id
            ExpandedDestination.Favorites->!note.archived&&(note.favorite||note.pinned)
            ExpandedDestination.AllNotes,ExpandedDestination.Search->!note.archived
            is ExpandedDestination.Collection->if(route.id.startsWith("tag:")){
                val id=route.id.removePrefix("tag:")
                !note.archived&&id in note.tags&&tags.any{it.id==id}
            }else collectionNotes(snapshot(),route.id).any{it.id==note.id}
            null->!note.archived&&(destination as? NotesDestination.Folder)?.id?.let{it==note.folderId}==true
            else->false
        }
    }
    internal fun requestPageNoteDelete(note:Note,owner:Any,searchContext:SearchPageDeleteContext?=null){
        if(owner!==homeDeleteRouteOwner||!pageDeleteRouteCurrent(note)||!readable||busy||
            pageNoteDeletePending||homeDeleteRequest!=null||pageNoteDeleteRequest!=null||readerRemovalRequest!=null||notes.none{it==note})return
        if(expandedDestination==ExpandedDestination.Search){
            if(searchContext==null||searchContext.query!=query||searchContext.snapshot!=snapshot())return
        }else if(searchContext!=null)return
        pageNoteDeleteRequest=PageNoteDeleteRequest(note,owner,searchContext)
    }
    // A changed result stays explicitly cancelable while its exact route
    // incarnation is current. Its destructive Confirm is independently disabled.
    internal fun pageNoteDeleteFor(owner:Any)=pageNoteDeleteRequest?.takeIf{
        it.routeOwner===owner&&owner===homeDeleteRouteOwner&&pageDeleteSurfaceCurrent()
    }
    internal fun canConfirmPageNoteDelete(request:PageNoteDeleteRequest,searchProjectionCurrent:Boolean=false)=readable&&!busy&&!pageNoteDeletePending&&
        request.matches(pageNoteDeleteRequest,homeDeleteRouteOwner,pageDeleteRouteCurrent(request.note),notes.firstOrNull{it.id==request.note.id})&&
        request.matchesSearch(query,snapshot())&&(request.searchContext==null||searchProjectionCurrent)
    internal fun dismissPageNoteDelete(request:PageNoteDeleteRequest){
        if(pageNoteDeleteRequest===request&&!pageNoteDeletePending)pageNoteDeleteRequest=null
    }
    internal fun finishPageNoteDelete(request:PageNoteDeleteRequest){
        if(pageNoteDeleteRequest!==request||!pageNoteDeletePending||busy)return
        if(notes.none{it.id==request.note.id})pageNoteDeleteRequest=null
        pageNoteDeletePending=false
    }
    internal fun confirmPageNoteDelete(request:PageNoteDeleteRequest,searchProjectionCurrent:Boolean=false):Boolean{
        if(!canConfirmPageNoteDelete(request,searchProjectionCurrent))return false
        pageNoteDeletePending=true;removeNote(request.note.id);return true
    }
    private fun readerRemovalRouteCurrent(noteId:String)=expandedDestination==ExpandedDestination.Detail(noteId)&&pageDeleteSurfaceCurrent()
    internal fun requestReaderRemoval(note:Note,attachment:NoteAttachment,owner:Any,paper:Boolean){
        if(owner!==homeDeleteRouteOwner||!readerRemovalRouteCurrent(note.id)||!readable||busy||
            homeDeleteRequest!=null||pageNoteDeleteRequest!=null||readerRemovalRequest!=null||readerRemovalPending||
            notes.none{it==note}||attachment !in note.attachments)return
        val current=snapshot();val target=PaperReaderAttachmentRemoval(current,note.id,attachment)
        if(!target.matches(current))return
        readerRemovalRequest=ReaderAttachmentRemovalRequest(target,owner,paper);readerRemovalError=null
    }
    internal fun readerRemovalFor(owner:Any,noteId:String)=readerRemovalRequest?.takeIf{
        it.routeOwner===owner&&owner===homeDeleteRouteOwner&&it.target.noteId==noteId&&readerRemovalRouteCurrent(noteId)
    }
    internal fun canConfirmReaderRemoval(request:ReaderAttachmentRemovalRequest)=readable&&!busy&&!readerRemovalPending&&
        readerRemovalError==null&&request.matches(readerRemovalRequest,homeDeleteRouteOwner,readerRemovalRouteCurrent(request.target.noteId),snapshot())
    internal fun dismissReaderRemoval(request:ReaderAttachmentRemovalRequest){
        if(readerRemovalRequest===request&&!readerRemovalPending){readerRemovalRequest=null;readerRemovalError=null}
    }
    internal fun finishReaderRemoval(request:ReaderAttachmentRemovalRequest){
        if(readerRemovalRequest!==request||!readerRemovalPending||busy)return
        if(notes.none{it.id==request.target.noteId&&request.target.attachment in it.attachments}){
            readerRemovalRequest=null;readerRemovalError=null
        }else readerRemovalError=error?:"The exact attachment could not be removed. Reopen its confirmation."
        readerRemovalPending=false
    }
    internal fun confirmReaderRemoval(request:ReaderAttachmentRemovalRequest):Boolean{
        if(!canConfirmReaderRemoval(request))return false
        val target=request.target
        if(request.paper){
            if(!removePaperAttachments(target.snapshot,listOf(target.noteId to target.attachment.id)))return false
        }else{
            // Preserve the Original reader's existing actual single-unlink
            // mutation, but use only the exact displayed durable snapshot.
            perform("remove-attachment",target.attachment.id){
                publish(withContext(Dispatchers.IO){book.removeAttachment(target.snapshot,target.noteId,target.attachment.id)})
            }
        }
        readerRemovalPending=true;return true
    }
    fun removeNote(id:String){
        if(!readable||busy||notes.none{it.id==id})return
        val expected=snapshot()
        perform("delete-note",id){
            publish(withContext(Dispatchers.IO){book.removeSnapshot(expected,id)})
            paperReminders.deleted(id)
            if(expandedDestination==ExpandedDestination.Detail(id))expandedBack()
        }
    }
    fun close(feedback:String?=null){
        if(busy||isRecordingVoice||saveRequested)return
        val d=draft?:return
        val hasRecoveryWork=d.changed||activeEditorRecoveryStatus!=ActiveEditorRecoveryStatus.Idle||
            savedDraft?.draftId==d.draftId||handoffRecord?.draft?.draftId==d.draftId||savedCheckpointConflict||handoffCheckpointConflict||
            paperReminders.items.any{it.draftId==d.draftId&&it.status==PaperReminderStatus.STAGED}
        if(!hasRecoveryWork){
            draft=null;conflict=false
            if(readable)error=null
            clearEditorHistory();setSaveFeedback(feedback);flushPending()
            viewModelScope.launch{cancelDiscardedPaperReminder(d.draftId)}
            return
        }
        performWithActiveRecoveryPaused("discard-draft",d.draftId){
            val checkpoint=savedDraft
            var retainedBase=false
            if(checkpoint?.draftId==d.draftId&&!savedCheckpointConflict){
                try{guardActiveCheckpointMutation(setOf(checkpoint.draftId),true){draftStore.removeExpected(checkpoint)};savedDraft=null}
                catch(_:ActiveDraftRecoveryChanged){retainedBase=true}
            }
            if(!handoffCheckpointConflict)try{clearMediaHandoffFor(d.draftId)}catch(_:ActiveDraftRecoveryChanged){retainedBase=true}
            val journalFinished=finishOwnedActiveRecovery()
            draft=null;conflict=false;clearEditorHistory()
            savedCheckpointConflict=false;handoffCheckpointConflict=false
            cancelDiscardedPaperReminder(d.draftId)
            if(recoverableDraft)showRecoveryPrompt=true
            refreshActiveRecoveryRead()
            setSaveFeedback(if(journalFinished&&!retainedBase)feedback else "Editor closed. Recovery copies remain for review.",requiresDismissal=!journalFinished||retainedBase)
        }
    }

    fun save(){
        val active=draft?:return
        if(busy)return
        if(isRecordingVoice){error="Stop voice recording before saving.";return}
        if(!readable){error="Reload the notebook before saving. Your draft is still here.";return}
        if(savedCheckpointConflict){error=checkpointConflictMessage;return}
        when(draftSaveDecision(active,conflict)){
            DraftSaveDecision.EMPTY->{error=noteSaveEmptyMessage;emptySavePrompt=true;return}
            DraftSaveDecision.UNCHANGED->{close("Already saved. No changes to publish.");return}
            DraftSaveDecision.COMMIT->Unit
        }
        val expected=snapshot();val copyAsNew=conflict
        val id=if(copyAsNew)null else active.original?.id
        val d=if(copyAsNew&&notes.any{it.id==active.draftId||it.committedDraftId==active.draftId})
            active.copy(draftId=UUID.randomUUID().toString())else active
        val expectedCheckpoint=savedDraft
        performWithActiveRecoveryPaused(if(id==null)"create-note" else "save-note",id?:d.draftId){
            // Exact checkpoint CAS before publishing a real note. A newer
            // draft from another Activity is never replaced or removed.
            guardActiveCheckpointMutation(setOfNotNull(expectedCheckpoint?.draftId,d.draftId,active.draftId),expectedCheckpoint!=null){draftStore.writeExpected(expectedCheckpoint,d)}
            savedDraft=d
            if(d.draftId!=active.draftId){
                draft=d
                clearMediaHandoffFor(active.draftId)
            }
            val next=withContext(Dispatchers.IO){book.commitDraft(expected,d,copyAsNew)}
            publish(next)
            val journalFinished=finishOwnedActiveRecovery()
            try{
                guardActiveCheckpointMutation(setOf(d.draftId,active.draftId),true){draftStore.removeExpected(d)}
                savedDraft=null
                clearMediaHandoffFor(d.draftId)
            }catch(_:DraftCheckpointChanged){
                // Notebook commit succeeded, but a newer recovery snapshot
                // must remain. Refresh it without misreporting note failure.
                draft=null;refreshCheckpointConflict()
            }catch(_:Exception){
                // Exact note is already durable; preserve an unreadable
                // checkpoint for explicit recovery instead of deleting it.
                draft=null;refreshCheckpointConflict()
            }
            draft=null;conflict=false;showRecoveryPrompt=recoverableDraft
            savedCheckpointConflict=false;handoffCheckpointConflict=false
            clearEditorHistory();refreshActiveRecoveryRead(next)
            // The actual note is already durably committed. Reminder IO,
            // denied permission or an elapsed time cannot undo that success.
            val savedNote=next.notes.singleOrNull{committedDraftMatches(it,d)}
            val reminderFeedback=if(d.draftId!=active.draftId)paperReminders.rekeyed(active.draftId)
                else savedNote?.let{paperReminders.saved(d.draftId,it.id)}
            // Combined actual reminder status must remain available for
            // explicit review in Paper, including a failed or pending alarm.
            setSaveFeedback(listOfNotNull(if(copyAsNew)"Note saved as a separate copy." else "Note saved.",reminderFeedback,
                if(!journalFinished)"A recovery copy remains for review." else null).joinToString(" "),
                requiresDismissal=reminderFeedback!=null||!journalFinished)
            if(id==null&&d.needsAttachment&&d.attachments.isEmpty()){
                next.notes.firstOrNull{it.committedDraftId==d.draftId}?.let{showExpanded(ExpandedDestination.Detail(it.id))}
            }
        }
    }

    fun delete() {
        val id = draft?.original?.id ?: return
        if (!readable || conflict) return
        val expected=snapshot()
        performWithActiveRecoveryPaused("delete-note",id) {
            publish(withContext(Dispatchers.IO){book.removeSnapshot(expected,id)})
            paperReminders.deleted(id)
            val oldDraft=draft
            val checkpoint=savedDraft
            if(oldDraft!=null&&checkpoint?.draftId==oldDraft.draftId&&!savedCheckpointConflict){
                try{guardActiveCheckpointMutation(setOf(checkpoint.draftId),true){draftStore.removeExpected(checkpoint)};savedDraft=null}
                catch(_:Exception){refreshCheckpointConflict()}
            }
            if(oldDraft!=null&&!handoffCheckpointConflict)try{clearMediaHandoffFor(oldDraft.draftId)}catch(_:Exception){refreshCheckpointConflict()}
            val journalFinished=finishOwnedActiveRecovery()
            draft = null;clearEditorHistory()
            savedCheckpointConflict=false;handoffCheckpointConflict=false
            oldDraft?.let{cancelDiscardedPaperReminder(it.draftId)}
            if(recoverableDraft)showRecoveryPrompt=true
            refreshActiveRecoveryRead()
            if(!journalFinished)setSaveFeedback("Note deleted. A recovery copy remains for review.",requiresDismissal=true)
            if(expandedDestination==ExpandedDestination.Detail(id))expandedBack()
        }
    }
}

@Composable
private fun Notice(text: String) {
    Text(text, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
internal fun NotesOverlayTitle(title:String,glyph:ExpandedGlyph,ink:Color,accent:Color,surface:Color,paper:Boolean=false){
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Box(Modifier.size(42.dp).clip(RoundedCornerShape(13.dp)).background(surface)
            .border(1.dp,accent.copy(alpha=.55f),RoundedCornerShape(13.dp)),contentAlignment=Alignment.Center){
            ExpandedIcon(glyph,accent,Modifier.size(24.dp))
        }
        if(paper) Text(title,Modifier.weight(1f),style=GrapseePaperTypography.style(21f,true),color=ink)
        else Text(title,Modifier.weight(1f),fontFamily=FontFamily.Serif,fontWeight=FontWeight.SemiBold,fontSize=21.sp,color=ink)
    }
}

@Composable
internal fun NotesOverlayAction(label:String,glyph:ExpandedGlyph,ink:Color,accent:Color,surface:Color,
    modifier:Modifier=Modifier,primary:Boolean=true,enabled:Boolean=true,destructive:Boolean=false,primaryFill:Color=accent,action:()->Unit){
    val warning=MaterialTheme.colorScheme.error
    val face=if(primary&&enabled&&!destructive)primaryFill else surface
    val fg=if(destructive)warning else if(primary&&enabled)MaterialTheme.colorScheme.onPrimary else ink
    Box(modifier.heightIn(min=48.dp).widthIn(min=if(primary)96.dp else 64.dp)
        .clickable(enabled=enabled,role=Role.Button,onClick=action),contentAlignment=Alignment.Center){
        Row(Modifier.heightIn(min=34.dp).clip(RoundedCornerShape(20.dp)).background(face)
            .border(1.dp,(if(destructive)warning else accent).copy(alpha=if(enabled).78f else .35f),RoundedCornerShape(20.dp))
            .padding(horizontal=11.dp,vertical=5.dp),verticalAlignment=Alignment.CenterVertically,
            horizontalArrangement=Arrangement.spacedBy(6.dp)){
            ExpandedIcon(glyph,fg.copy(alpha=if(enabled)1f else .48f),Modifier.size(17.dp))
            Text(label,color=fg.copy(alpha=if(enabled)1f else .48f),fontSize=14.sp,fontWeight=FontWeight.Medium)
        }
    }
}

@Composable
private fun NotesScreen(m: NotesModel,drawing:NotesDrawingSession?,onPickAttachment:(String)->Unit,onPickDraftAttachment:(Boolean)->Unit,onPickCover:()->Unit,onScan:()->Unit,onVoice:()->Unit,onOpenAttachment:(NoteAttachment)->Unit) {
    val homeDeleteOwner=m.homeDeleteRouteOwner
    val homeDelete=m.homeDeleteRequest
    val homeDeleteCurrent=m.homeDeleteRouteCurrent
    LaunchedEffect(homeDelete,m.homeDeletePending,m.busy,homeDeleteCurrent,m.notes){
        if(homeDelete!=null){
            if(!homeDeleteCurrent&&!m.homeDeletePending)m.dismissHomeDelete(homeDelete)
            else m.finishHomeDelete(homeDelete)
        }
    }
    val pageDelete=m.pageNoteDeleteRequest
    val readerRemove=m.readerRemovalRequest
    LaunchedEffect(pageDelete,m.pageNoteDeletePending,m.busy,m.notes){
        pageDelete?.let(m::finishPageNoteDelete)
    }
    LaunchedEffect(readerRemove,m.readerRemovalPending,m.busy,m.notes){
        readerRemove?.let(m::finishReaderRemoval)
    }
    val d = m.draft
    val pendingConfirmation=m.draftExitConfirmation
    val activeConfirmation=pendingConfirmation?.takeIf{it.matches(d)}
    LaunchedEffect(pendingConfirmation,d?.draftId,d?.original?.id){
        if(pendingConfirmation!=null&&activeConfirmation==null)m.dismissDraftExit(pendingConfirmation)
    }
    val dark=notesDarkTheme()
    val paper=LocalGrapseePaper.current
    var paperScanDraft by rememberSaveable{mutableStateOf<String?>(null)}
    var paperScanToken by rememberSaveable{mutableStateOf<String?>(null)}
    var scannerOpenedLive by remember{mutableStateOf(false)}
    val scanAction:()->Unit={val live=m.draft;if(live!=null&&!m.busy&&!m.saveRequested&&!m.isRecordingVoice){
        val existing=m.paperScanHandoffToken(live.draftId)
        // An exact durable scanner ticket belongs to the live draft, not
        // to an appearance preference. Resume those real pages even when
        // the Original theme is now selected. New Original scans retain
        // their existing native handoff; no automatic permission request.
        if(existing!=null){scannerOpenedLive=true;paperScanDraft=live.draftId;paperScanToken=existing}
        else if(paper)m.prepareMediaHandoff("scan",live.draftId){token->scannerOpenedLive=true;paperScanDraft=live.draftId;paperScanToken=token}
        else onScan()
    }else if(!paper)onScan()}
    LaunchedEffect(d?.draftId,m.readable,m.busy,paper){
        if(m.readable&&!m.busy){
            val draftId=d?.draftId;val restored=draftId?.let(m::paperScanHandoffToken)
            if(restored!=null){scannerOpenedLive=true;paperScanDraft=draftId;paperScanToken=restored}
            else if(paperScanDraft!=null&&(paperScanDraft!=draftId||!scannerOpenedLive)){paperScanDraft=null;paperScanToken=null}
        }
    }

    val paperRoute = LocalGrapseePaper.current
    val paperPalette = if(paperRoute) GrapseePaperPalette(dark) else null
    // App-owned confirmations and save feedback inherit the active design
    // within the approved slice. Other routes retain the previous appearance.
    val editorBackground=paperPalette?.background?:if(dark)Color(0xff101d2b)else Color(0xfff8eee3)
    val editorSurface=paperPalette?.surface?:if(dark)Color(0xff1b2936)else Color(0xfffff9f1)
    val editorInk=paperPalette?.text?:if(dark)Color(0xfff2e5ce)else Color(0xff413727)
    val editorAccent=paperPalette?.action?:if(dark)Color(0xffd7ad62)else Color(0xff777943)
    val editorOnAccent=paperPalette?.onPrimary?:if(dark)Color(0xff172131)else Color.White
    val editorFill=paperPalette?.primaryFill?:editorAccent
    val editorOutline=paperPalette?.divider?:if(dark)Color(0xff706044)else Color(0xffbcaa87)
    val editorScheme=if(dark)darkColorScheme(primary=editorFill,onPrimary=editorOnAccent,background=editorBackground,surface=editorSurface,onSurface=editorInk,onSurfaceVariant=editorInk,outline=editorOutline)else lightColorScheme(primary=editorFill,onPrimary=editorOnAccent,background=editorBackground,surface=editorSurface,onSurface=editorInk,onSurfaceVariant=editorInk,outline=editorOutline)
    val homeScroll = rememberScrollState()
    val resultScroll = rememberLazyListState()
    var homeRecentCompact by rememberSaveable(key="homeRecentCompactV2"){mutableStateOf(false)}
    val pageState=rememberSaveableStateHolder()
    val livePageKeys=m.livePageStateKeys
    var retainedPageKeys by rememberSaveable {mutableStateOf(arrayListOf<String>())}
    LaunchedEffect(livePageKeys){
        (retainedPageKeys-livePageKeys.toSet()).forEach(pageState::removeState)
        retainedPageKeys=ArrayList(livePageKeys)
    }
    // Explicit, mutually exclusive presentation branches. Keep the note's
    // actual destination and its saved scroll state above this conditional;
    // Closing the live canvas restores precisely that caller. A baseline
    // update during Save does not recreate the same document's UI state.
    if(drawing!=null){
        // Key by engine identity as well as document ID: a true close/reopen
        // of the same document starts a new UI session, while a Save update
        // on the same live engine retains its active workspace and viewport.
        key(drawing.engine,drawing.engine.document.id){
            val studio = @Composable { DrawingStudioScreen(engine=drawing.engine,dark=dark,onBack=m::closeDrawing,
                onSave=m::saveDrawing,saveStatus=if(drawing.original==null)"Draft"else "Saved",baseline=drawing.baseline) }
            if(paperPalette!=null) PaperPopupTheme(paperPalette,studio) else studio()
        }
    }else{
    // Read current model state at the actual Back/Cancel event. A just-edited
    // draft must never be discarded by a callback captured before recomposition.
    val editorOwner=d?.draftId
    fun requestConfirmation(action:DraftExitAction){m.requestDraftExit(action,editorOwner)}
    val close = {
        when(editorExitDecision(editorOwner,m.draft,m.busy,m.saveRequested,m.isRecordingVoice)){
            EditorExitDecision.Ignore->Unit
            EditorExitDecision.StopRecording->onVoice()
            EditorExitDecision.CloseClean->m.close()
            EditorExitDecision.ConfirmDiscard->requestConfirmation(DraftExitAction.Discard)
        }
    }
    BackHandler(enabled = d != null&&paperScanDraft==null) { close() }
    BackHandler(enabled=d==null&&m.expandedDestination!=null){m.expandedBack()}
    val inlineReceipt=if(paperRoute&&d==null)m.saveFeedback?.let{PaperSaveReceipt(it,m::dismissSaveFeedback)}else null
    Surface(Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalPaperSaveReceipt provides inlineReceipt){
        if (d == null) {
            val expanded=m.expandedDestination
            val key=m.visiblePageStateKey
            if(expanded is ExpandedDestination.Folder||expanded==ExpandedDestination.FolderLibrary) pageState.SaveableStateProvider(key){NotesFolders(m)}
            else if(expanded!=null) pageState.SaveableStateProvider(key){ExpandedNotesPage(m,expanded,
                {if(m.visiblePageStateKey==key&&m.expandedDestination==expanded)m.expandedBack()},
                {if(m.visiblePageStateKey==key&&m.expandedDestination==expanded)m.showExpanded(it)},
                {if(m.visiblePageStateKey==key&&m.expandedDestination==expanded)m.root(it)},
                {if(m.visiblePageStateKey==key&&m.expandedDestination==expanded)onPickAttachment(it)},
                {if(m.visiblePageStateKey==key&&m.expandedDestination==expanded)onOpenAttachment(it)},onScan=scanAction)}
            else if (m.foldersOpen) pageState.SaveableStateProvider(key){NotesFolders(m)} else NotesHome(m, homeScroll, resultScroll, recentExpanded=!homeRecentCompact,onRecentExpanded={homeRecentCompact=!it},onOpen = {
                if(it==null)m.open(null) else m.showExpanded(ExpandedDestination.Detail(it.id))
            }, onDelete = { note ->
                m.requestHomeDelete(note,homeDeleteOwner)
            }, onScan={
                // This explicit Home action alone authorizes starting the
                // existing scanner. Recovery/failed open never scans another draft.
                if(m.draft==null&&m.readable&&!m.busy){
                    m.open(null)
                    if(m.draft?.original==null&&m.draft!=null&&!m.busy)scanAction()
                }
            }, onDraw={m.openDrawing(dark)})
        } else {
            if(paperScanDraft==d.draftId&&paperScanToken!=null)PaperScannerPage(m,d.draftId,paperScanToken!!){m.cancelPaperScanHandoff(d.draftId,paperScanToken.orEmpty());scannerOpenedLive=false;paperScanDraft=null;paperScanToken=null}
            else ReferenceNotesEditor(m,d,close,{requestConfirmation(DraftExitAction.Delete)},onPickDraftAttachment,scanAction,onVoice,onOpenAttachment,onPickCover=onPickCover)
        }
        }
        // Preserve the established Original theme feedback presentation.
        // Paper owns a measured in-layout footer, never a touch-blocking overlay.
        if(!paperRoute&&d==null&&m.saveFeedback!=null){
            Box(Modifier.fillMaxSize().statusBarsPadding().padding(top=5.dp,start=20.dp,end=20.dp),contentAlignment=Alignment.TopCenter){
                Row(Modifier.widthIn(max=300.dp).clip(RoundedCornerShape(18.dp)).background(editorSurface)
                    .border(1.dp,editorAccent,RoundedCornerShape(18.dp)).padding(start=14.dp,end=3.dp,top=3.dp,bottom=3.dp)
                    .testTag("note-save-receipt").semantics{liveRegion=LiveRegionMode.Polite},
                    verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    ExpandedIcon(ExpandedGlyph.Tick,editorAccent,Modifier.size(23.dp))
                    Text(m.saveFeedback.orEmpty(),Modifier.weight(1f),color=editorInk,fontSize=15.sp,fontWeight=FontWeight.SemiBold)
                    Box(Modifier.size(48.dp).testTag("note-save-receipt-dismiss").clickable(role=Role.Button,onClick=m::dismissSaveFeedback)
                        .semantics{contentDescription="Dismiss save confirmation"},contentAlignment=Alignment.Center){
                        ExpandedIcon(ExpandedGlyph.Close,editorAccent,Modifier.size(20.dp))
                    }
                }
            }
        }
    }
    LaunchedEffect(m.saveFeedback,m.saveFeedbackRequiresDismissal,paperRoute){
        if(m.saveFeedback!=null&&(!paperRoute||!m.saveFeedbackRequiresDismissal)){
            kotlinx.coroutines.delay(4300);m.dismissSaveFeedback()
        }
    }
    val savedReviewToken=m.savedCheckpointReviewToken
    if(d==null&&savedReviewToken!=null&&m.showRecoveryPrompt&&m.recoverableDraft&&m.readable&&!m.busy){
        val shown=m.savedCheckpointSelection;val recoveryOwner=m.homeDeleteRouteOwner
        key(recoveryOwner,savedReviewToken){MaterialTheme(colorScheme=editorScheme){
            AlertDialog(onDismissRequest={m.dismissRecoveryPrompt(savedReviewToken,recoveryOwner)},shape=RoundedCornerShape(22.dp),containerColor=editorSurface,
                title={NotesOverlayTitle(if(shown.hasCommittedCopy)"Saved recovery copy" else if(m.canResumeSavedDraft)"Saved Draft" else "Saved draft needs attention",ExpandedGlyph.Note,editorInk,editorAccent,editorSurface,paper=paperRoute)},
                text={Text(when{
                    shown.hasCommittedCopy&&shown.resume!=null->"One recovery copy is already saved in your notebook. The separate unsaved draft can be resumed. Published notes are not changed."
                    shown.hasCommittedCopy&&(shown.explicitUnreadable||shown.mediaUnreadable)->"A recovery copy is already saved in your notebook. Another file needs attention. Existing copies are kept."
                    shown.hasCommittedCopy->"This exact work is already saved in your notebook. The recovery copy remains separate. Discarding the copy does not delete the published note."
                    m.canResumeSavedDraft->"Resume your saved editor work, or discard that draft. Published notes are not changed."
                    else->"The saved draft could not be read. Your notebook remains available."
                })},
                confirmButton={if(m.canResumeSavedDraft)NotesOverlayAction("Resume Draft",ExpandedGlyph.Pencil,editorInk,editorAccent,editorSurface,Modifier.testTag("editor-resume-draft"),primaryFill=editorFill){
                    if(m.savedCheckpointSelection==shown)m.resumeSavedDraft(savedReviewToken,recoveryOwner)
                }},
                dismissButton={Column(horizontalAlignment=Alignment.End){
                    NotesOverlayAction("Later",ExpandedGlyph.Clock,editorInk,editorAccent,editorSurface,Modifier.testTag("editor-recovery-later"),primary=false){m.dismissRecoveryPrompt(savedReviewToken,recoveryOwner)}
                    NotesOverlayAction(if(shown.discardTargetsCommitted)"Discard recovery copy" else "Discard Draft",ExpandedGlyph.Trash,editorInk,editorAccent,editorSurface,Modifier.testTag("editor-discard-draft"),primary=false,destructive=true){m.discardSavedDraft(shown,recoveryOwner,savedReviewToken)}
                }})
        }}
    }
    val activePrompt=m.activeRecoveryPrompt
    if(d==null&&activePrompt!=null&&m.readable&&!m.busy&&!m.showRecoveryPrompt&&homeDelete==null&&pageDelete==null&&readerRemove==null){
        val shown=activePrompt.shown;val actual=shown as? ActiveRecoveryRead.Available
        key(activePrompt){MaterialTheme(colorScheme=editorScheme){
            // The Material AlertDialog action FlowRow can crop a stacked
            // dismiss column when its long primary action occupies a separate
            // row. Keep all of this prompt's content in one genuinely bounded
            // scrolling dialog, including every real 48dp action. No action is
            // outside the scroll viewport on compact or large-text displays.
            androidx.compose.ui.window.Dialog(onDismissRequest={m.laterActiveRecovery(activePrompt)}){
                Surface(modifier=Modifier.fillMaxWidth().testTag("active-recovery-dialog"),shape=RoundedCornerShape(22.dp),color=editorSurface){
                    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).testTag("active-recovery-dialog-scroll")
                        .padding(24.dp),verticalArrangement=Arrangement.spacedBy(16.dp)){
                        NotesOverlayTitle("Interrupted editor recovery",ExpandedGlyph.Note,editorInk,editorAccent,editorSurface,paper=paperRoute)
                        Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
                            if(actual!=null){
                                Text(actual.record.draft.title.ifBlank{"Untitled draft"},Modifier.testTag("active-recovery-title"),fontWeight=FontWeight.SemiBold)
                                Text(when{
                                    actual.notebookStatus==ActiveDraftRecoveryBaseStatus.ALREADY_COMMITTED->"This exact work is already saved. The recovery copy remains separate."
                                    actual.notebookStatus==ActiveDraftRecoveryBaseStatus.CONFLICT->"The original note or its folder changed. This recovery copy is kept, but cannot safely replace it."
                                    !actual.exactCheckpointBase||!actual.sameEditorCheckpointOwners->"Another saved or media recovery copy changed. Both are kept. Review the existing copies before resuming."
                                    else->"Resume this exact interrupted draft without changing your published notebook."
                                })
                                Text("Recovery copy from "+java.text.DateFormat.getDateTimeInstance().format(java.util.Date(actual.record.draft.modified)),Modifier.testTag("active-recovery-updated"))
                            }else Text("This recovery file could not be read. It has not been removed; your notebook is kept.")
                        }
                        Column(Modifier.fillMaxWidth(),horizontalAlignment=Alignment.End,verticalArrangement=Arrangement.spacedBy(4.dp)){
                            if(actual?.canResume==true)NotesOverlayAction("Resume interrupted draft",ExpandedGlyph.Pencil,editorInk,editorAccent,editorSurface,Modifier.testTag("active-recovery-resume"),primaryFill=editorFill){m.resumeActiveRecovery(activePrompt)}
                            else NotesOverlayAction("Review again",ExpandedGlyph.Arrow,editorInk,editorAccent,editorSurface,Modifier.testTag("active-recovery-retry"),primaryFill=editorFill){m.reviewActiveRecovery(activePrompt)}
                            NotesOverlayAction("Later",ExpandedGlyph.Clock,editorInk,editorAccent,editorSurface,Modifier.testTag("active-recovery-later"),primary=false){m.laterActiveRecovery(activePrompt)}
                            if(actual!=null)NotesOverlayAction("Discard recovery copy",ExpandedGlyph.Trash,editorInk,editorAccent,editorSurface,Modifier.testTag("active-recovery-discard"),primary=false,destructive=true){m.discardActiveRecovery(activePrompt)}
                        }
                    }
                }
            }
        }}
    }
    if(d==null&&homeDelete==null&&pageDelete==null&&readerRemove==null&&!m.busy&&m.activeRecoveryPrompt==null&&m.error!=null&&(m.expandedDestination!=null||m.readable)) {
        val failure=m.error.orEmpty()
        MaterialTheme(colorScheme=editorScheme) {
            AlertDialog(onDismissRequest={if(m.readable)m.dismissMutationError()},shape=RoundedCornerShape(22.dp),containerColor=editorSurface,
                title={NotesOverlayTitle(if(m.saveFeedback!=null)"Recovery needs attention" else if(m.readable)"Change not saved" else "Notebook needs attention",ExpandedGlyph.Help,editorInk,editorAccent,editorSurface,paper=paperRoute)},
                text={Text(failure)},
                confirmButton={NotesOverlayAction(if(m.readable)"OK" else "Reload notebook",if(m.readable)ExpandedGlyph.Tick else ExpandedGlyph.Arrow,editorInk,editorAccent,editorSurface,primaryFill=editorFill){if(m.readable)m.dismissMutationError() else m.reload()}},
                dismissButton={if(!m.readable)NotesOverlayAction("Return to Notes",ExpandedGlyph.Home,editorInk,editorAccent,editorSurface,primary=false){m.root("notes")}})
        }
    }
    if(homeDelete!=null&&homeDeleteCurrent){
        MaterialTheme(colorScheme=editorScheme) {
            val request=homeDelete
            val same=m.notes.firstOrNull{it.id==request.note.id}==request.note
            AlertDialog(onDismissRequest={m.dismissHomeDelete(request)},shape=RoundedCornerShape(22.dp),containerColor=editorSurface,
                title={NotesOverlayTitle("Delete this note?",ExpandedGlyph.Trash,editorInk,editorAccent,editorSurface,paper=paperRoute)},text={Column{
                    Text("Move “"+request.note.displayTitle+"” to Recently deleted? You can restore it there.")
                    if(!same&&!m.homeDeletePending)Text("This note changed. Cancel and review it again.",color=MaterialTheme.colorScheme.error)
                    m.error?.let{Text(it,color=MaterialTheme.colorScheme.error)}
                }},
                confirmButton={NotesOverlayAction(if(m.homeDeletePending)"Deleting…" else "Delete",ExpandedGlyph.Trash,editorInk,editorAccent,editorSurface,modifier=Modifier.testTag("home-delete-confirm"),enabled=m.canConfirmHomeDelete(request),destructive=true){m.confirmHomeDelete(request)}},
                dismissButton={NotesOverlayAction("Cancel",ExpandedGlyph.Close,editorInk,editorAccent,editorSurface,modifier=Modifier.testTag("home-delete-cancel"),primary=false,enabled=!m.homeDeletePending){m.dismissHomeDelete(request)}})
        }
    }
    if (activeConfirmation != null) {
        MaterialTheme(colorScheme=editorScheme){
        val request=activeConfirmation
        val deleting=request.action==DraftExitAction.Delete
        fun dismissRequest(){m.dismissDraftExit(request)}
        AlertDialog(onDismissRequest = { dismissRequest() },containerColor=editorSurface,shape=RoundedCornerShape(22.dp),
            title = { NotesOverlayTitle(if(deleting)"Delete this note?" else "Discard changes?",if(deleting)ExpandedGlyph.Trash else ExpandedGlyph.Arrow,editorInk,editorAccent,editorSurface,paper=paperRoute) },
            text = { Text(if (deleting) "This moves the saved note to Recently deleted, preserving its original contents." else "Your edits haven't been saved.") },
            confirmButton = { NotesOverlayAction(if(deleting)"Delete" else "Discard",ExpandedGlyph.Trash,editorInk,editorAccent,editorSurface,
                modifier=Modifier.testTag("editor-exit-confirm"),enabled=request.canApply(m.draftExitConfirmation,m.draft,m.busy,m.saveRequested,m.isRecordingVoice),destructive=true){
                // Also reject an old handler after this exact confirmation was
                // dismissed, even if its original editor is still active.
                m.confirmDraftExit(request)
            } },
            dismissButton = { NotesOverlayAction("Keep editing",ExpandedGlyph.Pencil,editorInk,editorAccent,editorSurface,
                modifier=Modifier.testTag("editor-exit-keep"),primary=false){dismissRequest()} })
        }
    }
    } // Notes-only presentation; drawing owns its Back and Save controls.

}
