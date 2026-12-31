package com.grapsee.notes

import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.graphics.graphicsLayer
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable internal fun PaperCreatePage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit,onScan:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val folder=m.paperCreateParent
    val options=listOf(
        Triple("New note","new_note","Write or paste text"),
        Triple("Checklist","checklist","Keep track of tasks"),
        Triple("Scan","scan","Capture a document"),
        Triple("Draw","draw","Open a blank canvas")
    )
    PaperPortraitPage(p,"paper-create"){
        Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){PaperText("Create",p,17.2f,true);PaperIconButton("X","Close create",p,Modifier.align(Alignment.CenterStart).padding(start=6.dp).testTag("paper-create-close"),action=onBack)}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            PaperManagementHero(p,"Start a page","New in Grapsee Notes",R.drawable.paper_k6);Spacer(Modifier.height(20.dp));PaperRule(p);Spacer(Modifier.height(30.dp))
            BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal=2.dp)){
                val cols=if(maxWidth<270.dp||LocalDensity.current.fontScale>1.35f)1 else 2
                Column(verticalArrangement=Arrangement.spacedBy(17.dp)){
                    options.chunked(cols).forEachIndexed{rowIndex,row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(19.dp)){row.forEachIndexed{i,(label,asset,desc)->val index=rowIndex*cols+i
                        Column(Modifier.weight(1f).heightIn(min=148.dp).clip(RoundedCornerShape(16.dp)).background(p.background).border(.7.dp,p.divider,RoundedCornerShape(16.dp)).testTag("paper-create-${listOf("note","checklist","scan","draw")[index]}").clickable(enabled=m.readable&&!m.busy,role=Role.Button){
                            onBack();when(index){0->m.open(null,folder);1->m.openChecklist(folder);2->{m.open(null,folder);if(m.draft!=null)onScan()};3->m.openDrawing(p.dark,folder)}
                        }.padding(14.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                            val artWidth=listOf(73,51,48,74)[index].dp
                            PaperHomeArt(asset,p.dark,Modifier.size(artWidth,54.dp))
                            Spacer(Modifier.height(12.dp))
                            Text(label,Modifier.fillMaxWidth(),color=p.text,style=GrapseePaperTypography.style(16f,true),textAlign=TextAlign.Center,maxLines=3)
                            Spacer(Modifier.height(7.dp))
                            Text(desc,Modifier.fillMaxWidth(),color=p.secondary,style=GrapseePaperTypography.style(12.5f),textAlign=TextAlign.Center,maxLines=4)
                        }
                    };repeat(cols-row.size){Spacer(Modifier.weight(1f))}}}
                }
            }
            Spacer(Modifier.height(32.dp));PaperRule(p);Spacer(Modifier.height(14.dp));PaperLibrarySettingsRow(p,"Choose a template","LayoutTemplate",tag="paper-create-template"){onNavigate(ExpandedDestination.Templates)}
            Spacer(Modifier.height(13.dp));PaperLibrarySettingsRow(p,"Create a folder","FolderPlus",tag="paper-create-folder"){onNavigate(ExpandedDestination.CreateFolder)}
            Spacer(Modifier.height(13.dp));PaperLibrarySettingsRow(p,"Create a tag","Tags",tag="paper-create-tag"){onNavigate(ExpandedDestination.CreateTag())}
            Spacer(Modifier.height(16.dp))
        }
    }
}
@Composable internal fun PaperSettingsPage(m:NotesModel,onBack:()->Unit,onNavigate:(ExpandedDestination)->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val context=LocalContext.current;var sheet by rememberSaveable{mutableStateOf<String?>(null)};val permission=LocalPaperReminderSettings.current
    val export=m.paperNotebookExport;val exportState=export.state
    val regular=paperDMeasuredOptics()
    val exporting=exportState.phase==PaperNotebookExportPhase.WRITING
    fun closeSheet(){if(!exporting){if(sheet=="sync")export.cancelUnwritten();sheet=null}}
    BackHandler(enabled=exporting){}
    val storage by produceState<Long?>(null){value=withContext(Dispatchers.IO){runCatching{context.filesDir.walkTopDown().filter{it.isFile}.map{it.length()}.fold(0L){sum,b->if(Long.MAX_VALUE-sum<b)Long.MAX_VALUE else sum+b}}.getOrNull()}}
    PaperPortraitPage(p,"paper-settings"){
        PaperPageHeader(p,"Settings",onBack)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=108.dp).clickable{sheet="profile"}.testTag("paper-settings-profile"),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(16.dp)){
                if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k7),null,Modifier.padding(top=if(regular)6.dp else 0.dp).size(78.dp,63.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
                else Box(Modifier.size(78.dp,63.dp).background(p.tint,RoundedCornerShape(13.dp)),contentAlignment=Alignment.Center){GrapseePaperIcon("UserRound",null,Modifier.size(26.dp),tint=p.action)}
                Column(Modifier.weight(1f).padding(top=if(regular)4.dp else 0.dp)){PaperText(m.paperDisplayName.ifBlank{"My notebook"},p,19f,true,maxLines=3);if(regular)Spacer(Modifier.height(4.dp));PaperText("Local profile",p,13f,color=p.secondary)};GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
            }
            if(regular){Spacer(Modifier.height(4.dp));PaperRule(p)}
            Spacer(Modifier.height(if(regular)27.dp else 28.dp));PaperText("Preferences",p,18f,true,Modifier.padding(bottom=if(regular)11.dp else 8.dp))
            PaperMeasuredSettingsRow(p,"Appearance","Palette",m.appearanceMode.name,"paper-settings-appearance",showDivider=!regular){onNavigate(ExpandedDestination.Appearance)}
            PaperMeasuredSettingsRow(p,"Editor","PenLine","",tag="paper-settings-editor",showDivider=!regular){sheet="editor"}
            PaperMeasuredSettingsRow(p,"Notifications","Bell",if(m.paperReminders.allowed)"On"else"Off","paper-settings-notifications",showDivider=!regular){sheet="notifications"}
            PaperMeasuredSettingsRow(p,"Language","Languages",when(m.paperOcrLanguage){"eng"->"English OCR";"ben"->"Bengali OCR";else->"English + Bengali OCR"},"paper-settings-language",showDivider=!regular){sheet="language"}
            if(regular){Spacer(Modifier.height(14.dp));PaperRule(p)}
            Spacer(Modifier.height(if(regular)27.dp else 28.dp));PaperText("Your notes",p,18f,true,Modifier.padding(bottom=if(regular)12.dp else 8.dp))
            PaperMeasuredSettingsRow(p,"Privacy","LockKeyhole","On device",tag="paper-settings-privacy",rowHeight=if(regular)56.dp else 52.dp,showDivider=!regular){sheet="privacy"}
            PaperMeasuredSettingsRow(p,"Sync","Cloud","Offline only",tag="paper-settings-sync",rowHeight=if(regular)56.dp else 52.dp,showDivider=!regular){sheet="sync"}
            PaperMeasuredSettingsRow(p,"Storage","HardDrive",storage?.let{String.format(java.util.Locale.getDefault(),"%.1f MB",it/1048576.0)}?:"…",tag="paper-settings-storage",rowHeight=if(regular)56.dp else 52.dp,showDivider=!regular){sheet="storage"}
            if(regular){Spacer(Modifier.height(13.dp));PaperRule(p)}
            Spacer(Modifier.height(if(regular)23.dp else 28.dp));PaperMeasuredSettingsRow(p,"Help & about","CircleHelp","",tag="paper-settings-help",showDivider=!regular){sheet="help"}
            if(regular){Spacer(Modifier.height(16.dp));PaperText("Grapsee Notes",p,11.5f,true,Modifier.align(Alignment.CenterHorizontally),color=p.secondary);Spacer(Modifier.height(10.dp))}
            else Spacer(Modifier.height(16.dp))
        }
    }
    if(sheet!=null){val kind=sheet!!;var name by rememberSaveable(kind){mutableStateOf(m.paperDisplayName)}
        PaperPopupTheme(p){AlertDialog(onDismissRequest=::closeSheet,title={Text(when(kind){"profile"->"Local profile";"editor"->"Editor";"notifications"->"Notifications";"language"->"Recognition language";"privacy"->"Privacy";"sync"->"Offline notebook";"storage"->"Local storage";else->"About Grapsee Notes"})},text={Column(Modifier.verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(12.dp)){
            when(kind){
                "profile"->{OutlinedTextField(name,{name=it.takeCompleteGraphemes(120)},label={Text("Display name")},modifier=Modifier.fillMaxWidth().testTag("paper-profile-name"));PaperText("This name is saved only on this device.",p,13f,color=p.secondary)}
                "editor"->{Row(Modifier.fillMaxWidth().heightIn(min=52.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Show direct formatting when editing",p,14f,modifier=Modifier.weight(1f),maxLines=3);PaperFolderPinSwitch(p,m.paperEditorFormatting,true,tag="paper-settings-direct-formatting",onToggle=m::setPaperEditorFormatting)};PaperText("The full formatting palette remains available in every note.",p,13f,color=p.secondary)}
                "notifications"->{PaperText("Local reminders use private notifications. Their content never includes your note text.",p,14f);PaperTextAction(p,"Android notification settings","paper-settings-os-notifications",onClick=permission);PaperTextAction(p,"Reminder inbox","paper-settings-inbox"){sheet=null;onNavigate(ExpandedDestination.Notifications)}}
                "language"->{PaperText("Choose the bundled offline language for document text recognition. App text remains English.",p,13f,color=p.secondary);listOf("eng" to "English","ben" to "Bengali","eng+ben" to "English and Bengali").forEach{(id,label)->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).clickable{m.setPaperOcrLanguage(id)}.testTag("paper-ocr-language-$id"),verticalAlignment=Alignment.CenterVertically){RadioButton(m.paperOcrLanguage==id,onClick=null);Text(label)}}}
                "privacy"->PaperText("Notes, drafts, illustrations and local reminders are stored privately on this device. Camera, microphone and file access are requested only for the feature you choose. External sharing happens only when you select an app.",p,14f,maxLines=12)
                "sync"->{
                    PaperText("Cloud synchronization is not available. Export a copy of the saved notebook file: notes, folders, tags, collections, archive, Bin and saved versions.",p,14f,maxLines=9)
                    PaperText("The JSON contains private note content, attachment references and any embedded cover artwork. Separate attachment and drawing files, unsaved drafts, local reminders, templates and preferences are not included. This is not a full restorable backup.",p,13f,color=p.secondary,maxLines=12)
                    PaperText("You choose where the copy is saved through Android. Grapsee does not upload or synchronize it.",p,13f,color=p.secondary,maxLines=5)
                    PaperPrimary(p,when(exportState.phase){
                        PaperNotebookExportPhase.PREPARING->"Preparing copy…"
                        PaperNotebookExportPhase.READY,PaperNotebookExportPhase.PICKER_OPEN->"Choosing destination…"
                        PaperNotebookExportPhase.WRITING->"Saving and verifying…"
                        else->"Export notebook file"
                    },"paper-backup-export",m.paperNotebookExportCanStart,"Download"){m.preparePaperNotebookExport()}
                    if(m.paperNotebookExportAwaitingRestoredPicker)PaperText("An interrupted Android file picker is still returning. Close it before starting another export.",p,13f,color=p.secondary,maxLines=5)
                    if(exportState.phase in setOf(PaperNotebookExportPhase.PREPARING,PaperNotebookExportPhase.READY))
                        PaperTextAction(p,"Cancel export","paper-backup-cancel"){export.cancelUnwritten()}
                    exportState.message?.let{PaperText(it,p,13f,true,Modifier.testTag("paper-backup-result"),color=if(exportState.verifiedBytes!=null)p.action else p.secondary,maxLines=8)}
                    exportState.verifiedBytes?.let{n->PaperText("$n bytes verified",p,12f,modifier=Modifier.testTag("paper-backup-verified"),color=p.secondary)}
                }
                "storage"->{PaperText("App-private files: "+(storage?.let{String.format(java.util.Locale.getDefault(),"%.1f MB",it/1048576.0)}?:"Unavailable"),p,15f,true);PaperText("${m.notes.size} notes · ${m.deletedNotes.size} deleted · ${m.revisions.size} historical versions",p,13f);PaperText("Files from other apps remain in their original locations. Removing the app may remove its private notebook.",p,13f,color=p.secondary)}
                else->PaperText("Grapsee Notes is an offline notebook and creative studio. Core note editing, checklists, local drawings and sharing are available within the app.",p,14f,maxLines=8)
            }
        }},confirmButton={TextButton(enabled=!exporting,onClick={if(kind=="profile")m.setPaperDisplayName(name);closeSheet()}){Text(if(kind=="profile")"Save"else"Done")}},dismissButton={if(kind=="profile")TextButton(onClick=::closeSheet){Text("Cancel")}})}
    }
}
internal data class PaperMiniatureNotes(val pinned:List<Note>,val recent:List<Note>)
/** Exactly the real Home ranking and pinned exclusion, never example notes. */
internal fun paperMiniatureNotes(notes:List<Note>):PaperMiniatureNotes=PaperMiniatureNotes(
    notes.filter{it.pinned&&!it.archived}.sortedByDescending{it.updated}.take(2),
    recentHomeNotes(notes.filterNot{it.pinned}).take(2))
/** Scale the real shared cover component itself so its native corner radius
 * and chosen cover/hidden-cover behavior remain the same visual proportion. */
@Composable private fun PaperMiniatureArt(n:Note,dark:Boolean,p:GrapseePaperPalette,modifier:Modifier,book:Boolean){
    BoxWithConstraints(modifier.clipToBounds(),contentAlignment=Alignment.Center){
        val fullWidth=if(book)160f else 55f
        val ratio=(maxWidth.value/fullWidth).coerceIn(.01f,1f)
        PaperNoteArt(n,dark,p,Modifier.requiredSize((maxWidth.value/ratio).dp,(maxHeight.value/ratio).dp)
            .graphicsLayer{scaleX=ratio;scaleY=ratio},book)
    }
}
/** A genuine decorative miniature, not an image of the full reference UI.
 * The actual theme card is the one accessible native control. Use the same
 * current display name, artwork identities, date, unread status and note
 * ranking as Home; illustrations/cover switches still apply to their assets. */
@Composable private fun PaperModeMiniature(m:NotesModel,dark:Boolean,modifier:Modifier){
    val p=GrapseePaperPalette(dark);val density=LocalDensity.current
    val entries=remember(m.notes){paperMiniatureNotes(m.notes)};val today=LocalDate.now();val name=m.paperDisplayName.trim()
    val greeting=if(name.isBlank())"Hello"else"Hello, $name"
    // Decorative thumbnail text uses proportional units and leaves actual
    // theme-choice labels/controls at normal accessible system font scale.
    BoxWithConstraints(modifier.clearAndSetSemantics{}.clip(RoundedCornerShape(13.dp)).background(p.background).border(.7.dp,p.divider,RoundedCornerShape(13.dp)).padding(7.dp)){
        val scale=(maxWidth.value/122f).coerceIn(.5f,1.2f)
        fun d(value:Float):Dp=(value*scale).dp
        fun f(value:Float):Float=value*scale
        CompositionLocalProvider(LocalDensity provides Density(density.density,1f)){
            Column(Modifier.fillMaxSize()){
                // A real thumbnail needs no counterfeit operating-system time
                // or connectivity glyphs. The actual app status bar is outside.
                Spacer(Modifier.height(d(8f)))
                Row(Modifier.fillMaxWidth().heightIn(min=d(14f)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(d(2f))){
                    PaperHomeArt("feather",dark,Modifier.size(d(12f),d(11f)));PaperText("Grapsee Notes",p,f(6.2f),true,Modifier.weight(1f),maxLines=1)
                    PaperHomeArt("search",dark,Modifier.size(d(9.5f)))
                    if(m.paperReminders.unreadCount>0)PaperHomeArt("bell_with_unread",dark,Modifier.size(d(10f)))else GrapseePaperIcon("Bell",null,Modifier.size(d(8.5f)),tint=p.text)
                }
                Row(Modifier.fillMaxWidth().heightIn(min=d(33f)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(d(1f))){
                    Column(Modifier.weight(1f)){
                        PaperText(today.format(DateTimeFormatter.ofPattern("EEEE, d MMMM",Locale.getDefault())),p,f(4.4f),color=p.secondary,maxLines=1)
                        PaperText(greeting,p,f(10.4f),true,maxLines=2)
                        PaperHomeArt("greeting_stroke",dark,Modifier.align(Alignment.End).size(d(32f),d(3.5f)))
                    }
                    if(LocalPaperIllustrations.current)PaperHomeArt("sleeping_kitten",dark,Modifier.size(d(45f),d(29f)))
                }
                Row(Modifier.fillMaxWidth().heightIn(min=d(26f)),verticalAlignment=Alignment.CenterVertically){
                    listOf("New Note" to "new_note","Checklist" to "checklist","Scan" to "scan","Draw" to "draw").forEach{(label,id)->
                        Column(Modifier.weight(1f),horizontalAlignment=Alignment.CenterHorizontally){PaperHomeArt(id,dark,Modifier.size(d(23f),d(17f)));PaperText(label,p,f(4.1f),true,maxLines=1)}
                    }
                }
                PaperRule(p)
                // The same Home layout keeps shortcut/tab bands at the base.
                // Clip only decorative miniature overflow (never live notes).
                Column(Modifier.weight(1f).fillMaxWidth().clipToBounds()){
                    Row(Modifier.fillMaxWidth().heightIn(min=d(17f)),verticalAlignment=Alignment.CenterVertically){
                        PaperHomeArt("pin",dark,Modifier.size(d(9f),d(10f)));PaperText("Pinned",p,f(6.2f),true,Modifier.weight(1f));PaperText("View all",p,f(4.7f),true,color=p.action);GrapseePaperIcon("ChevronRight",null,Modifier.size(d(5.5f)),tint=p.action)
                    }
                    if(entries.pinned.isEmpty())PaperText("Pin a note to keep it here.",p,f(4.7f),color=p.secondary)
                    else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(d(5f))){
                        entries.pinned.forEach{note->Column(Modifier.weight(1f)){
                            PaperMiniatureArt(note,dark,p,Modifier.fillMaxWidth().aspectRatio(360f/399f),true)
                            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){PaperText(note.displayTitle,p,f(4.9f),true,Modifier.weight(1f),maxLines=2);GrapseePaperIcon("Ellipsis",null,Modifier.size(d(6f)),tint=p.text)}
                            PaperText(paperDate(note.updated,today),p,f(4.1f),color=p.secondary,maxLines=1)
                        }};repeat(2-entries.pinned.size){Spacer(Modifier.weight(1f))}
                    }
                    PaperRule(p)
                    Row(Modifier.fillMaxWidth().heightIn(min=d(15f)),verticalAlignment=Alignment.CenterVertically){PaperText("Recent Notes",p,f(6.2f),true,Modifier.weight(1f));PaperHomeArt("view_filter",dark,Modifier.size(d(8f),d(7f)))}
                    if(entries.recent.isEmpty())PaperText("Create your first note",p,f(4.7f),color=p.secondary)
                    entries.recent.forEachIndexed{i,n->Row(Modifier.fillMaxWidth().heightIn(min=d(21f)),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(d(4f))){
                        PaperMiniatureArt(n,dark,p,Modifier.size(d(19f),d(15f)),false);Column(Modifier.weight(1f)){PaperText(n.displayTitle,p,f(4.9f),true,maxLines=1);PaperText(paperDate(n.updated,today),p,f(4.1f),color=p.secondary,maxLines=1)};GrapseePaperIcon("Ellipsis",null,Modifier.size(d(6f)),tint=p.text)
                    };if(i<entries.recent.lastIndex)PaperRule(p,Modifier.padding(start=d(23f)))}
                }
                PaperRule(p)
                Row(Modifier.fillMaxWidth().heightIn(min=d(23f)),verticalAlignment=Alignment.CenterVertically){
                    listOf("Folders" to "folders","Tags" to "tags","Collections" to "collections","Archive" to "archive").forEach{(label,id)->Column(Modifier.weight(1f),horizontalAlignment=Alignment.CenterHorizontally){PaperHomeArt(id,dark,Modifier.size(d(12f),d(10f)));PaperText(label,p,f(4f),maxLines=1)}}
                }
                PaperRule(p)
                Row(Modifier.fillMaxWidth().heightIn(min=d(19f)),verticalAlignment=Alignment.CenterVertically){
                    listOf("Notes" to "notes_current","Folders" to "folder_tab","" to "create","Tags" to "tag_tab","More" to "more_tab").forEach{(label,id)->Column(Modifier.weight(1f),horizontalAlignment=Alignment.CenterHorizontally){
                        PaperHomeArt(id,dark,Modifier.size(d(if(id=="create")16f else 11f),d(if(id=="create")16f else 9f)))
                        if(label.isNotBlank())PaperText(label,p,f(4f),bold=id=="notes_current",color=if(id=="notes_current")p.action else p.secondary,maxLines=1)
                    }}
                }
            }
        }
    }
}
@Composable internal fun PaperAppearancePage(m:NotesModel,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());var typographyMenu by rememberSaveable{mutableStateOf<String?>(null)};val regular=paperDMeasuredOptics()
    PaperPortraitPage(p,"paper-appearance"){
        PaperPageHeader(p,"Appearance",onBack)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Spacer(Modifier.height(27.dp));PaperText("Theme",p,18f,true)
            Row(Modifier.fillMaxWidth().padding(horizontal=if(regular)10.dp else 0.dp).padding(top=if(regular)19.dp else 15.dp,bottom=if(regular)13.dp else 10.dp),horizontalArrangement=Arrangement.spacedBy(16.dp)){
                listOf(GrapseeAppearanceMode.Light,GrapseeAppearanceMode.Dark).forEach{mode->
                    val label=mode.name;val chosen=m.appearanceMode==mode
                    Column(Modifier.weight(1f).testTag("paper-appearance-${label.lowercase()}").semantics{selected=chosen;contentDescription="$label appearance preview"}.clickable(role=Role.RadioButton){m.setAppearanceMode(mode)},horizontalAlignment=Alignment.CenterHorizontally){
                        PaperModeMiniature(m,mode==GrapseeAppearanceMode.Dark,Modifier.widthIn(max=136.dp).fillMaxWidth().aspectRatio(136f/302))
                        Row(Modifier.heightIn(min=48.dp).padding(top=if(regular)5.dp else 0.dp),verticalAlignment=Alignment.CenterVertically){
                            if(!regular)RadioButton(chosen,onClick=null,colors=RadioButtonDefaults.colors(selectedColor=p.action,unselectedColor=p.muted))
                            PaperText(label,p,13f,bold=regular,color=if(regular&&chosen)p.action else p.text)
                        }
                    }
                }
            }
            val modes=listOf(GrapseeAppearanceMode.Light,GrapseeAppearanceMode.Dark,GrapseeAppearanceMode.System)
            PaperSegment(p,listOf("Light","Dark","System"),modes.indexOf(m.appearanceMode),"paper-appearance-mode"){m.setAppearanceMode(modes[it])}
            Spacer(Modifier.height(25.dp));if(regular){PaperRule(p);Spacer(Modifier.height(12.dp))}else PaperText("Typography & layout",p,18f,true,Modifier.padding(bottom=6.dp))
            PaperMeasuredSettingsRow(p,"Text size","Type",listOf("Small","Default","Large")[m.paperTextSize],"paper-appearance-size",showDivider=!regular){typographyMenu="size"}
            PaperMeasuredSettingsRow(p,"Default view","LayoutGrid",if(m.paperDefaultGrid)"Grid"else"List","paper-appearance-view",showDivider=!regular){typographyMenu="view"}
            Row(Modifier.fillMaxWidth().heightIn(min=if(regular)52.dp else 54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){GrapseePaperIcon("BookImage",null,Modifier.size(20.dp),tint=p.text);PaperText("Show note covers",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,m.paperShowCovers,true,tag="paper-appearance-show-covers",onToggle=m::setPaperCovers)};if(!regular)PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=if(regular)52.dp else 54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){GrapseePaperIcon("Sparkles",null,Modifier.size(20.dp),tint=p.text);PaperText("Show illustrations",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,m.paperShowIllustrations,true,tag="paper-appearance-show-illustrations",onToggle=m::setPaperIllustrations)};if(!regular)PaperRule(p)
            // The original appearance remains a real reachable preference
            // below the initial reference viewport.
            Spacer(Modifier.height(if(regular)32.dp else 20.dp));PaperText("Design style",p,18f,true);PaperSegment(p,listOf("Grapsee Paper","Original"),if(m.appearanceStyle==GrapseeAppearanceStyle.Paper)0 else 1,"paper-appearance-style"){m.setAppearanceStyle(if(it==0)GrapseeAppearanceStyle.Paper else GrapseeAppearanceStyle.Legacy)}
            PaperText("The original Grapsee theme is retained. Changing appearance never changes note contents, saved covers or custom note colours.",p,12.5f,color=p.secondary,maxLines=5);Spacer(Modifier.height(16.dp))
        }
    }
    typographyMenu?.let{menu->
        val sizeMenu=menu=="size";val labels=if(sizeMenu)listOf("Small","Default","Large")else listOf("List","Grid");val chosen=if(sizeMenu)m.paperTextSize else if(m.paperDefaultGrid)1 else 0
        PaperPopupTheme(p){AlertDialog(onDismissRequest={typographyMenu=null},title={Text(if(sizeMenu)"Text size"else"Default view")},text={Column{
            labels.forEachIndexed{i,label->Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-appearance-$menu-$i").semantics{selected=i==chosen}.clickable(role=Role.RadioButton){if(sizeMenu)m.setPaperTextSize(i)else m.setPaperGrid(i==1);typographyMenu=null},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){RadioButton(chosen==i,onClick=null,colors=RadioButtonDefaults.colors(selectedColor=p.action,unselectedColor=p.muted));Text(label)}}
        }},confirmButton={TextButton(onClick={typographyMenu=null}){Text("Cancel")}})}
    }
}
