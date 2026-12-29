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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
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
    val exporting=exportState.phase==PaperNotebookExportPhase.WRITING
    fun closeSheet(){if(!exporting){if(sheet=="sync")export.cancelUnwritten();sheet=null}}
    BackHandler(enabled=exporting){}
    val storage by produceState<Long?>(null){value=withContext(Dispatchers.IO){runCatching{context.filesDir.walkTopDown().filter{it.isFile}.map{it.length()}.fold(0L){sum,b->if(Long.MAX_VALUE-sum<b)Long.MAX_VALUE else sum+b}}.getOrNull()}}
    PaperPortraitPage(p,"paper-settings"){
        PaperPageHeader(p,"Settings",onBack)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Row(Modifier.fillMaxWidth().heightIn(min=108.dp).clickable{sheet="profile"}.testTag("paper-settings-profile"),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(16.dp)){
                if(LocalPaperIllustrations.current)Image(painterResource(R.drawable.paper_k7),null,Modifier.size(78.dp,63.dp),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
                else Box(Modifier.size(78.dp,63.dp).background(p.tint,RoundedCornerShape(13.dp)),contentAlignment=Alignment.Center){GrapseePaperIcon("UserRound",null,Modifier.size(26.dp),tint=p.action)}
                Column(Modifier.weight(1f)){PaperText(m.paperDisplayName.ifBlank{"My notebook"},p,19f,true,maxLines=3);PaperText("Local profile",p,13f,color=p.secondary)};GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
            }
            Spacer(Modifier.height(28.dp));PaperText("Preferences",p,18f,true,Modifier.padding(bottom=8.dp))
            PaperLibrarySettingsRow(p,"Appearance","Palette",m.appearanceMode.name,"paper-settings-appearance"){onNavigate(ExpandedDestination.Appearance)}
            PaperLibrarySettingsRow(p,"Editor","PenLine","",tag="paper-settings-editor"){sheet="editor"}
            PaperLibrarySettingsRow(p,"Notifications","Bell",if(m.paperReminders.allowed)"On"else"Off","paper-settings-notifications"){sheet="notifications"}
            PaperLibrarySettingsRow(p,"Language","Languages",when(m.paperOcrLanguage){"eng"->"English OCR";"ben"->"Bengali OCR";else->"English + Bengali OCR"},"paper-settings-language"){sheet="language"}
            Spacer(Modifier.height(28.dp));PaperText("Your notes",p,18f,true,Modifier.padding(bottom=8.dp))
            PaperLibrarySettingsRow(p,"Privacy","LockKeyhole","On device",tag="paper-settings-privacy"){sheet="privacy"}
            PaperLibrarySettingsRow(p,"Sync","Cloud","Offline only",tag="paper-settings-sync"){sheet="sync"}
            PaperLibrarySettingsRow(p,"Storage","HardDrive",storage?.let{String.format(java.util.Locale.getDefault(),"%.1f MB",it/1048576.0)}?:"…",tag="paper-settings-storage"){sheet="storage"}
            Spacer(Modifier.height(28.dp));PaperLibrarySettingsRow(p,"Help & about","CircleHelp","",tag="paper-settings-help"){sheet="help"}
            Spacer(Modifier.height(16.dp))
        }
    }
    if(sheet!=null){val kind=sheet!!;var name by rememberSaveable(kind){mutableStateOf(m.paperDisplayName)}
        PaperPopupTheme(p){AlertDialog(onDismissRequest=::closeSheet,title={Text(when(kind){"profile"->"Local profile";"editor"->"Editor";"notifications"->"Notifications";"language"->"Recognition language";"privacy"->"Privacy";"sync"->"Offline notebook";"storage"->"Local storage";else->"About Grapsee Notes"})},text={Column(Modifier.verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(12.dp)){
            when(kind){
                "profile"->{OutlinedTextField(name,{name=it.take(120)},label={Text("Display name")},modifier=Modifier.fillMaxWidth().testTag("paper-profile-name"));PaperText("This name is saved only on this device.",p,13f,color=p.secondary)}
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
@Composable private fun PaperModeMiniature(m:NotesModel,dark:Boolean,modifier:Modifier){
    val p=GrapseePaperPalette(dark)
    Column(modifier.clip(RoundedCornerShape(13.dp)).background(p.background).border(.7.dp,p.divider,RoundedCornerShape(13.dp)).padding(7.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){PaperHomeArt("feather",dark,Modifier.size(12.dp));PaperText("Grapsee Notes",p,8.5f,true,maxLines=1)}
        Spacer(Modifier.height(7.dp));PaperText(if(m.paperDisplayName.isBlank())"My notebook"else"Hi, "+m.paperDisplayName,p,10f,true,maxLines=2)
        if(LocalPaperIllustrations.current)PaperHomeArt("sleeping_kitten",dark,Modifier.align(Alignment.End).size(48.dp,30.dp))
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){listOf("FilePlus","ListChecks","ScanLine","Brush").forEach{icon->GrapseePaperIcon(icon,null,Modifier.size(15.dp),tint=p.action)}}
        Spacer(Modifier.height(10.dp));PaperRule(p);Spacer(Modifier.height(6.dp));PaperText("Pinned",p,8.5f,true)
        val notes=m.notes.filter{it.pinned&&!it.archived}.take(2)
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){notes.forEach{note->Column(Modifier.weight(1f)){PaperNoteArt(note,dark,p,Modifier.fillMaxWidth().height(53.dp),true);PaperText(note.displayTitle,p,7.5f,maxLines=2)}};repeat(2-notes.size){Box(Modifier.weight(1f).height(53.dp).clip(RoundedCornerShape(5.dp)).background(p.fill))}}
        Spacer(Modifier.height(8.dp));PaperRule(p);PaperText("Recent notes",p,8.5f,true)
        m.notes.filterNot{it.archived}.sortedByDescending{it.updated}.take(2).forEach{note->Row(Modifier.fillMaxWidth().heightIn(min=20.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)){PaperNoteArt(note,dark,p,Modifier.size(18.dp,16.dp),false);PaperText(note.displayTitle,p,7.5f,maxLines=1)}}
        Spacer(Modifier.weight(1f));PaperRule(p);Row(Modifier.fillMaxWidth().padding(top=6.dp),horizontalArrangement=Arrangement.SpaceBetween){listOf("FileText","Folder","Plus","Tag","LayoutGrid").forEach{icon->GrapseePaperIcon(icon,null,Modifier.size(13.dp),tint=p.action)}}
    }
}
@Composable internal fun PaperAppearancePage(m:NotesModel,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());var typographyMenu by rememberSaveable{mutableStateOf<String?>(null)}
    PaperPortraitPage(p,"paper-appearance"){
        PaperPageHeader(p,"Appearance",onBack)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp)){
            Spacer(Modifier.height(27.dp));PaperText("Theme",p,18f,true)
            Row(Modifier.fillMaxWidth().padding(top=15.dp,bottom=10.dp),horizontalArrangement=Arrangement.spacedBy(16.dp)){
                Column(Modifier.weight(1f).clickable{m.setAppearanceMode(GrapseeAppearanceMode.Light)}.testTag("paper-appearance-light"),horizontalAlignment=Alignment.CenterHorizontally){PaperModeMiniature(m,false,Modifier.widthIn(max=136.dp).fillMaxWidth().aspectRatio(136f/302));Row(Modifier.heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){RadioButton(m.appearanceMode==GrapseeAppearanceMode.Light,onClick=null,colors=RadioButtonDefaults.colors(selectedColor=p.action,unselectedColor=p.muted));PaperText("Light",p,13f)}}
                Column(Modifier.weight(1f).clickable{m.setAppearanceMode(GrapseeAppearanceMode.Dark)}.testTag("paper-appearance-dark"),horizontalAlignment=Alignment.CenterHorizontally){PaperModeMiniature(m,true,Modifier.widthIn(max=136.dp).fillMaxWidth().aspectRatio(136f/302));Row(Modifier.heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){RadioButton(m.appearanceMode==GrapseeAppearanceMode.Dark,onClick=null,colors=RadioButtonDefaults.colors(selectedColor=p.action,unselectedColor=p.muted));PaperText("Dark",p,13f)}}
            }
            val modes=listOf(GrapseeAppearanceMode.Light,GrapseeAppearanceMode.Dark,GrapseeAppearanceMode.System)
            PaperSegment(p,listOf("Light","Dark","System"),modes.indexOf(m.appearanceMode),"paper-appearance-mode"){m.setAppearanceMode(modes[it])}
            Spacer(Modifier.height(25.dp));PaperText("Typography & layout",p,18f,true,Modifier.padding(bottom=6.dp))
            PaperLibrarySettingsRow(p,"Text size","Type",listOf("Small","Default","Large")[m.paperTextSize],"paper-appearance-size"){typographyMenu="size"}
            PaperLibrarySettingsRow(p,"Default view","LayoutGrid",if(m.paperDefaultGrid)"Grid"else"List","paper-appearance-view"){typographyMenu="view"}
            Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){GrapseePaperIcon("BookImage",null,Modifier.size(20.dp),tint=p.text);PaperText("Show note covers",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,m.paperShowCovers,true,tag="paper-appearance-show-covers",onToggle=m::setPaperCovers)};PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=54.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){GrapseePaperIcon("Sparkles",null,Modifier.size(20.dp),tint=p.text);PaperText("Show illustrations",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,m.paperShowIllustrations,true,tag="paper-appearance-show-illustrations",onToggle=m::setPaperIllustrations)};PaperRule(p)
            Spacer(Modifier.height(20.dp));PaperText("Design style",p,18f,true);PaperSegment(p,listOf("Grapsee Paper","Original"),if(m.appearanceStyle==GrapseeAppearanceStyle.Paper)0 else 1,"paper-appearance-style"){m.setAppearanceStyle(if(it==0)GrapseeAppearanceStyle.Paper else GrapseeAppearanceStyle.Legacy)}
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
