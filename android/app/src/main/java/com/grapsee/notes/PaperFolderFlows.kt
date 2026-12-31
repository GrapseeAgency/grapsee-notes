package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import java.time.LocalDate
import java.util.UUID

internal val paperFolderIllustrations=listOf(R.drawable.paper_f0,R.drawable.paper_f1,R.drawable.paper_f2,R.drawable.paper_f3,R.drawable.paper_f4,R.drawable.paper_f5,R.drawable.paper_f6,R.drawable.paper_f7,R.drawable.paper_f8)
private val illustrationNames=listOf("Mountain river","Cherries","Daisy","Moonlit cabin","Books","Sailboat","Iris garden","Coffee and pastry","Sleeping kitten")
@Composable internal fun FolderIllustrationTile(p:GrapseePaperPalette,index:Int,chosen:Boolean,modifier:Modifier,tag:String,enabled:Boolean=true,onClick:()->Unit){
    Box(modifier.heightIn(min=76.dp).testTag(tag).semantics{selected=chosen;contentDescription=illustrationNames[index]}
        .clip(RoundedCornerShape(14.dp)).then(if(chosen)Modifier.background(p.tint).border(1.7.dp,p.action,RoundedCornerShape(14.dp))else Modifier)
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(6.dp),contentAlignment=Alignment.Center){
        Image(painterResource(paperFolderIllustrations[index]),null,Modifier.fillMaxSize(),contentScale=ContentScale.Fit,alpha=if(p.dark).93f else 1f)
        if(chosen)Box(Modifier.align(Alignment.BottomEnd).size(20.dp).clip(CircleShape).background(p.primaryFill),contentAlignment=Alignment.Center){GrapseePaperIcon("Check",null,Modifier.size(13.dp),tint=p.onPrimary)}
    }
}
@Composable internal fun PaperFolderPinSwitch(p:GrapseePaperPalette,checked:Boolean,enabled:Boolean,tag:String="paper-folder-pin",onToggle:(Boolean)->Unit){
    Box(Modifier.size(48.dp).testTag(tag).toggleable(checked,enabled=enabled,role=Role.Switch,onValueChange=onToggle),contentAlignment=Alignment.Center){
        Box(Modifier.size(40.dp,24.dp).clip(RoundedCornerShape(12.dp)).background(if(checked)p.primaryFill else p.divider).padding(3.dp)){
            Box(Modifier.align(if(checked)Alignment.CenterEnd else Alignment.CenterStart).size(18.dp).clip(CircleShape).background(Color.White))
        }
    }
}
@Composable private fun folderReferenceOptics()=LocalConfiguration.current.screenWidthDp>=380&&LocalDensity.current.fontScale<=1.2f
@Composable internal fun PaperCreateFolder(m:NotesModel,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val regular=folderReferenceOptics()
    val formId=rememberSaveable{UUID.randomUUID().toString()}
    var name by rememberSaveable{mutableStateOf("")};var description by rememberSaveable{mutableStateOf("")}
    var illustration by rememberSaveable{mutableStateOf<Int?>(0)};var color by rememberSaveable{mutableIntStateOf(0)}
    var icon by rememberSaveable{mutableIntStateOf(0)};var legacyCover by rememberSaveable{mutableIntStateOf(-1)}
    var parentId by rememberSaveable{mutableStateOf<String?>(m.folderParentForCreate)};var pinned by rememberSaveable{mutableStateOf(false)}
    var usePhoto by rememberSaveable{mutableStateOf(false)};var covers by rememberSaveable{mutableStateOf(false)}
    var segment by rememberSaveable{mutableIntStateOf(0)};var pendingArt by rememberSaveable{mutableStateOf<Int?>(0)}
    var pendingColor by rememberSaveable{mutableIntStateOf(0)};var pendingIcon by rememberSaveable{mutableIntStateOf(0)}
    var pendingLegacy by rememberSaveable{mutableIntStateOf(-1)};var pendingDescription by rememberSaveable{mutableStateOf("")};var pendingPhoto by rememberSaveable{mutableStateOf(false)}
    var location by rememberSaveable{mutableStateOf(false)};var pendingSave by rememberSaveable{mutableStateOf<Long?>(null)}
    var validation by rememberSaveable{mutableStateOf<String?>(null)}
    val catalogOwner=m.homeDeleteRouteOwner
    var catalogRequest by remember(formId){mutableStateOf<PaperCreateFolderCatalogRequest?>(null)}
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    fun blur(){focus.clearFocus(force=true);keyboard?.hide()}
    var folderNameFocused by remember{mutableStateOf(false)}
    var folderDescriptionFocused by remember{mutableStateOf(false)}
    val dismissFolderIme=folderFormImeBackAction({if(covers)folderDescriptionFocused else folderNameFocused},::blur)
    LaunchedEffect(formId){m.beginPaperFolderForm(formId)}
    val photo=m.paperFolderCurrentPhoto(formId);val candidate=m.paperFolderCandidatePhoto(formId)
    val photoCatalog=m.paperFolderCurrentCatalog(formId);val candidateCatalog=m.paperFolderCandidateCatalog(formId)
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->m.pickPaperFolderPhoto(formId,uri)}
    fun leave(){if(pendingSave==null&&!m.busy){m.endPaperFolderForm(formId);onBack()}}
    fun openCovers(){if(catalogRequest!=null)return;blur();pendingArt=illustration;pendingColor=color;pendingIcon=icon;pendingLegacy=legacyCover;pendingDescription=description;pendingPhoto=usePhoto;m.resetPaperFolderCandidate(formId);segment=if(usePhoto&&photoCatalog!=null)0 else if(usePhoto)2 else if(illustration==null)1 else 0;covers=true}
    fun closeCovers(){if(catalogRequest!=null)return;m.resetPaperFolderCandidate(formId);covers=false}
    fun applyCovers(){if(catalogRequest==null&&!m.paperFolderPhotoBusy){illustration=pendingArt;color=pendingColor;icon=pendingIcon;legacyCover=pendingLegacy;description=pendingDescription;usePhoto=pendingPhoto&&candidate!=null;m.applyPaperFolderCandidate(formId);covers=false}}
    BackHandler(enabled=true){if(!dismissFolderIme()){if(covers)closeCovers()else if(location)location=false else leave()}}
    LaunchedEffect(pendingSave,m.lastMutation,m.busy,m.readable,m.lastCreatedFolderReceipt,m.folders){
        val sequence=pendingSave?:return@LaunchedEffect
        if(!m.busy&&m.readable){
            val receipt=m.lastMutation
            val createdId=m.lastCreatedFolderReceipt?.takeIf{it.sequence==sequence}?.id
            val saved=createdId!=null&&m.folders.any{f->f.id==createdId&&f.name==name.trim()&&f.color==color&&f.icon==icon&&f.description==description.trim()&&f.cover==legacyCover&&f.paperIllustration==illustration&&f.pinned==pinned&&f.parentId==parentId&&f.customCover==(if(usePhoto)photo else null)&&f.catalogArtworkID==(if(usePhoto)photoCatalog?.first else null)&&f.catalogArtworkSHA256==(if(usePhoto)photoCatalog?.second else null)}
            // A later queued history write may supersede the global receipt.
            // Only the actual stable ID from this create, with exact saved
            // metadata, closes the form. Any other receipt is not success.
            if(saved){pendingSave=null;m.endPaperFolderForm(formId);onBack()}
            else if(receipt==null||receipt.sequence>=sequence){pendingSave=null;validation=m.error?:"Folder save could not be confirmed. Review your folders before retrying."}
        }else if(!m.busy&&m.lastMutation?.let{it.sequence>=sequence&&it.state==NotesMutationState.FAILED}==true){pendingSave=null;validation=m.error?:"Folder was not saved. Your choices are kept."}
    }
    val currentCatalog=catalogRequest
    if(currentCatalog!=null){
        PaperAssetCatalogPicker("folder",p,onBack={if(catalogRequest===currentCatalog)catalogRequest=null},ownerCurrent={catalogRequest===currentCatalog&&m.homeDeleteRouteOwner===currentCatalog.owner&&m.expandedDestination==ExpandedDestination.CreateFolder&&m.paperFolderFormGeneration(formId)==currentCatalog.generation},onSelected={entry,asset->
            val image=(asset as? PaperAssetSelection.Cover)?.cover
            if(image==null||catalogRequest!==currentCatalog||!m.stagePaperFolderCatalog(formId,currentCatalog.owner,currentCatalog.generation,entry,image))"The folder form changed or the artwork is not valid. Your previous choice is unchanged."
            else{pendingArt=null;pendingLegacy=-1;pendingPhoto=true;catalogRequest=null;segment=0;null}
        });return
    }
    val shownCatalog=if(covers&&pendingPhoto)candidateCatalog else if(!covers&&usePhoto)photoCatalog else null
    val preview=NoteFolder(formId,name.ifBlank{"New folder"},0,if(covers)pendingColor else color,if(covers)pendingIcon else icon,description,
        if(covers)pendingLegacy else legacyCover,paperIllustration=if(covers)pendingArt else illustration,pinned=pinned,parentId=parentId,
        customCover=if(covers&&pendingPhoto)candidate else if(!covers&&usePhoto)photo else null,catalogArtworkID=shownCatalog?.first,catalogArtworkSHA256=shownCatalog?.second)
    if(covers){
        PaperPortraitPage(p,"paper-folder-covers"){
            PaperPageHeader(p,"Folder covers",::closeCovers){PaperTextAction(p,"Apply","paper-folder-cover-apply",enabled=!m.paperFolderPhotoBusy){applyCovers()}}
            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
                Spacer(Modifier.height(if(regular)25.dp else 22.dp));PaperFolderArtwork(preview,p,Modifier.size(194.dp,158.dp))
                Spacer(Modifier.height(14.dp));PaperText(preview.name,p,19f,true,maxLines=2);Spacer(Modifier.height(if(regular)25.dp else 22.dp))
                PaperSegment(p,listOf("Illustrated","Colours","My photos"),segment,"paper-folder-cover-category"){segment=it}
                Spacer(Modifier.height(26.dp))
                when(segment){
                    0->{Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Notebook set",p,18f,true,Modifier.weight(1f));GrapseePaperIcon("Bookmark",null,Modifier.size(19.dp),tint=p.secondary)}
                        if(regular)Spacer(Modifier.height(7.dp))
                        paperFolderIllustrations.indices.chunked(3).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            row.forEach{i->FolderIllustrationTile(p,i,pendingArt==i&&!pendingPhoto,Modifier.weight(1f).aspectRatio(113f/102f),"paper-folder-illustration-$i"){pendingArt=i;pendingPhoto=false;pendingLegacy=-1}}
                        };Spacer(Modifier.height(if(regular)12.dp else 9.dp))}
                        PaperTextAction(p,"Browse more illustrated folders","paper-folder-catalog-browse",!m.paperFolderPhotoBusy&&!m.busy&&m.readable){
                            val generation=m.paperFolderFormGeneration(formId)
                            if(catalogRequest==null&&covers&&generation!=null&&m.homeDeleteRouteOwner===catalogOwner)catalogRequest=PaperCreateFolderCatalogRequest(catalogOwner,generation)
                        }
                    }
                    1->{PaperText("Folder colour",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(10.dp))
                        paperFolderChoiceColors.indices.chunked(4).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            row.forEach{i->Box(Modifier.weight(1f).heightIn(min=54.dp).clip(RoundedCornerShape(12.dp)).background(paperFolderChoiceColors[i]).testTag("folder-color-$i").semantics{selected=pendingArt==null&&!pendingPhoto&&i==pendingColor}.clickable{pendingColor=i;pendingArt=null;pendingPhoto=false},contentAlignment=Alignment.Center){if(pendingArt==null&&!pendingPhoto&&i==pendingColor)GrapseePaperIcon("Check",null,Modifier.size(22.dp),tint=Color.White)}};repeat(4-row.size){Spacer(Modifier.weight(1f))}
                        };Spacer(Modifier.height(8.dp))}
                        PaperText("Folder icon",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(8.dp))
                        (0..6).toList().chunked(4).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            row.forEach{i->Box(Modifier.weight(1f).heightIn(min=52.dp).clip(RoundedCornerShape(12.dp)).background(if(i==pendingIcon)p.tint else p.fill).testTag("folder-icon-$i").semantics{selected=i==pendingIcon}.clickable{pendingIcon=i;pendingArt=null;pendingPhoto=false},contentAlignment=Alignment.Center){ExpandedFolderChoiceIcon(i,if(i==pendingIcon)p.action else p.text,Modifier.size(23.dp))}};repeat(4-row.size){Spacer(Modifier.weight(1f))}
                        };Spacer(Modifier.height(8.dp))}
                        PaperText("Previous cover artworks",p,16f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(8.dp))
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                            (-1..3).forEach{i->Box(Modifier.weight(1f).heightIn(min=56.dp).clip(RoundedCornerShape(10.dp)).background(if(pendingLegacy==i&&pendingArt==null&&!pendingPhoto)p.tint else p.fill).testTag("folder-cover-$i").semantics{selected=pendingLegacy==i&&pendingArt==null&&!pendingPhoto}.clickable{pendingLegacy=i;pendingArt=null;pendingPhoto=false},contentAlignment=Alignment.Center){
                                if(i<0)PaperText("None",p,11f,maxLines=2)else Image(painterResource((if(p.dark)listOf(R.drawable.dark_expand_cover_0,R.drawable.dark_expand_cover_1,R.drawable.dark_expand_cover_2,R.drawable.dark_expand_cover_3)else listOf(R.drawable.light_expand_cover_0,R.drawable.light_expand_cover_1,R.drawable.light_expand_cover_2,R.drawable.light_expand_cover_3))[i]),"Cover ${i+1}",Modifier.fillMaxWidth().height(54.dp),contentScale=ContentScale.Crop)
                            }}
                        }
                        Spacer(Modifier.height(12.dp));PaperText("Description (optional)",p,14.5f,true,Modifier.fillMaxWidth())
                        PaperInputField(p,pendingDescription,{pendingDescription=it.takeCompleteGraphemes(160)},"Add a description","create-folder-description","FileText",onEditorFocusChanged={folderDescriptionFocused=it},onSubmit=::blur)
                    }
                    else->{PaperText("Your photos",p,18f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(10.dp))
                        candidate?.takeIf{candidateCatalog==null}?.let{CustomNoteCoverImage(it,p.dark,Modifier.fillMaxWidth().height(150.dp).clip(RoundedCornerShape(14.dp)),"Selected folder photo");Spacer(Modifier.height(10.dp));PaperPrimary(p,"Use this photo","paper-folder-use-photo",icon="Check"){pendingArt=null;pendingLegacy=-1;pendingPhoto=true}}
                        Spacer(Modifier.height(8.dp));PaperPrimary(p,if(m.paperFolderPhotoBusy)"Opening photo…"else"Choose a photo","paper-folder-pick-photo",enabled=!m.paperFolderPhotoBusy,icon="ImagePlus"){try{picker.launch(arrayOf("image/*"))}catch(_:Exception){m.paperFolderPhotoFailure(formId)}}
                        m.paperFolderPhotoError?.let{PaperText(it,p,13f,color=p.destructive,maxLines=5)}
                        PaperText("The selected photo is copied privately into this folder cover.",p,12.5f,color=p.secondary,maxLines=3)
                    }
                }
                Spacer(Modifier.height(20.dp))
            }
        }
    }else PaperPortraitPage(p,"expanded-create-folder"){
        PaperPageHeader(p,"Create folder",::leave,backEnabled=pendingSave==null&&!m.busy)
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(if(regular)19.dp else 16.dp));PaperFolderArtwork(preview,p,Modifier.size(180.dp,148.dp).testTag("create-folder-hero"))
            Spacer(Modifier.height(if(regular)12.dp else 7.dp));PaperText(preview.name,p,18f,true,maxLines=2);PaperText("0 notes",p,12.5f,color=p.secondary)
            Spacer(Modifier.height(if(regular)28.dp else 24.dp));PaperText("Folder name",p,14.5f,true,Modifier.fillMaxWidth());Spacer(Modifier.height(9.dp))
            PaperInputField(p,name,{name=it.takeCompleteGraphemes(120);validation=null},"Folder name","create-folder-name","Folder",enabled=pendingSave==null,onSubmit=::blur,onEditorFocusChanged={folderNameFocused=it}){
                if(name.isNotEmpty())PaperIconButton("CircleX","Clear folder name",p,enabled=pendingSave==null,tint=p.secondary,size=18.dp){name="";validation=null}
            }
            Spacer(Modifier.height(20.dp));Row(Modifier.fillMaxWidth().heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){PaperText("Folder cover",p,18f,true,Modifier.weight(1f));Row(Modifier.heightIn(min=48.dp).testTag("paper-folder-view-all").clickable(enabled=pendingSave==null,role=Role.Button,onClick=::openCovers),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)){PaperText("View all",p,15f,true,color=if(pendingSave==null)p.action else p.muted);GrapseePaperIcon("ChevronRight",null,Modifier.size(15.dp),tint=if(pendingSave==null)p.action else p.muted)}}
            val columns=if(LocalDensity.current.fontScale>1.3f)3 else 4
            (0..7).toList().chunked(columns).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(5.dp)){
                row.forEach{i->FolderIllustrationTile(p,i,illustration==i&&!usePhoto,Modifier.weight(1f).aspectRatio(83f/76f),"paper-folder-quick-cover-$i",enabled=pendingSave==null){if(pendingSave==null){illustration=i;usePhoto=false;legacyCover=-1;blur()}}};repeat(columns-row.size){Spacer(Modifier.weight(1f))}
            };Spacer(Modifier.height(7.dp))}
            Spacer(Modifier.height(10.dp));PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=63.dp).testTag("paper-folder-location").clickable(enabled=pendingSave==null){blur();location=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                GrapseePaperIcon("FolderTree",null,Modifier.size(20.dp),tint=p.text);PaperText("Location",p,14.8f,modifier=Modifier.weight(1f));PaperText(m.folders.firstOrNull{it.id==parentId}?.name?:"My folders",p,13f,color=p.secondary,maxLines=2);GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.muted)
            };PaperRule(p)
            Row(Modifier.fillMaxWidth().heightIn(min=62.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(13.dp)){
                GrapseePaperIcon("Pin",null,Modifier.size(20.dp),tint=p.text);PaperText("Pin to top",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,pinned,pendingSave==null&&!m.busy){if(pendingSave==null)pinned=it}
            }
            validation?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)};Spacer(Modifier.height(8.dp))
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){
            PaperPrimary(p,if(pendingSave!=null)"Creating…"else"Create folder","save-folder",enabled=pendingSave==null&&!m.busy,icon="Plus"){
                val clean=name.trim()
                when{clean.isEmpty()->validation="Enter a folder name.";m.folders.any{it.name.equals(clean,true)}->validation="Choose a unique folder name.";!m.readable->validation="Notebook unavailable. Reload and retry.";usePhoto&&photo==null->validation="Choose the photo again.";else->{blur();val prior=m.lastMutation?.sequence;m.createFolder(clean,color,icon,description.trim(),legacyCover,illustration,pinned,parentId,if(usePhoto)photo else null,if(usePhoto)photoCatalog?.first else null,if(usePhoto)photoCatalog?.second else null)
                    val receipt=m.lastMutation;if(receipt!=null&&receipt.sequence!=prior&&receipt.operation=="create-folder")pendingSave=receipt.sequence else validation=m.error?:"Folder could not be created. Retry."}}
            }
        }
    }
    if(location)PaperPopupTheme(p){AlertDialog(onDismissRequest={location=false},containerColor=p.surface,title={PaperText("Location",p,20f,true)},text={LazyColumn(Modifier.heightIn(max=420.dp)){
        item{TextButton(onClick={parentId=null;location=false},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-folder-location-root")){Text("My folders")}}
        items(m.folders,key={it.id}){folder->TextButton(onClick={parentId=folder.id;location=false},modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("paper-folder-location-${folder.id}")){Text(folder.name)}}
    }},confirmButton={TextButton(onClick={location=false}){Text("Cancel")}})}
}

@OptIn(ExperimentalFoundationApi::class)
@Composable internal fun PaperFolderDetail(m:NotesModel,folder:NoteFolder){
    val p=GrapseePaperPalette(notesDarkTheme());val today=LocalDate.now();val regular=folderReferenceOptics()
    var grid by rememberSaveable(folder.id){mutableStateOf(m.paperDefaultGrid)};var alphabetical by rememberSaveable(folder.id){mutableStateOf(false)}
    var searching by rememberSaveable(folder.id){mutableStateOf(false)};var query by rememberSaveable(folder.id){mutableStateOf("")}
    var options by rememberSaveable{mutableStateOf(false)};var sort by rememberSaveable{mutableStateOf(false)}
    val destructiveOwner=m.homeDeleteRouteOwner
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    val all=remember(m.notes,folder.id){m.notes.filter{it.folderId==folder.id&&!it.archived}}
    val entries=remember(all,query,alphabetical){searchNotes(all,query).let{if(alphabetical)it.sortedBy{n->n.displayTitle.lowercase()}else it}}
    val children=remember(m.folders,folder.id,alphabetical,query){orderedChildFolders(m.folders,folder.id,alphabetical).filter{it.name.contains(query.trim(),true)}}
    val listState=rememberLazyListState();val gridState=rememberLazyListState();val ime=WindowInsets.ime.getBottom(LocalDensity.current)>0
    val shelf=grid&&paperMeasuredShelfOptics();val shelfEnd=if(shelf)9.dp else 0.dp
    fun selectGrid(next:Boolean){
        if(next==grid)return
        val from=if(grid)gridState else listState;val to=if(next)gridState else listState
        val prefix=1+children.size;val index=from.firstVisibleItemIndex
        val mapped=if(index<prefix)index else if(next)prefix+(index-prefix)/2 else prefix+(index-prefix)*2
        val maxIndex=prefix+if(next)(entries.size+1)/2 else entries.size
        to.requestScrollToItem(mapped.coerceIn(0,maxIndex.coerceAtLeast(0)),from.firstVisibleItemScrollOffset);grid=next
    }
    fun back(){if(searching){searching=false;query="";focus.clearFocus();keyboard?.hide()}else m.backFromFolders()}
    BackHandler{back()}
    PaperPortraitPage(p,"paper-folder-detail",receiptInTabs=!ime){
        PaperPageHeader(p,"Folder",::back){
            PaperIconButton("Search","Search notes",p,Modifier.testTag("folder-search"),size=20.dp){searching=!searching;if(!searching)query=""}
            Box{PaperIconButton("Ellipsis","Folder options",p,Modifier.testTag("folder-options"),size=20.dp){options=true}
                PaperDropdownMenu(p,options,{options=false}){
                    DropdownMenuItem(text={Text("New note")},modifier=Modifier.testTag("folder-create-note"),onClick={options=false;m.open(null,folder.id)})
                    DropdownMenuItem(text={Text("New subfolder")},onClick={options=false;m.showExpanded(ExpandedDestination.CreateFolder)})
                    DropdownMenuItem(text={Text("Appearance")},modifier=Modifier.testTag("folder-appearance-open"),enabled=m.readable&&!m.busy,onClick={options=false;focus.clearFocus();keyboard?.hide();m.openPaperFolderAppearance(folder,destructiveOwner)})
                    DropdownMenuItem(text={Text(if(folder.pinned)"Unpin folder"else"Pin folder")},onClick={options=false;m.setPaperFolderPinned(folder.id,!folder.pinned)})
                }}
        }
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(start=22.dp,end=22.dp-shelfEnd),state=if(grid)gridState else listState){
            item("hero"){Column(Modifier.padding(end=shelfEnd)){
                Spacer(Modifier.height(if(regular)24.dp else 22.dp))
                Row(Modifier.fillMaxWidth().heightIn(min=79.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(19.dp)){
                    PaperFolderArtwork(folder,p,Modifier.size(91.dp,79.dp));Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(if(regular)3.dp else 6.dp)){
                        PaperText(folder.name,p,28f,true,Modifier.offset(y=if(regular)(-4).dp else 0.dp).testTag("folders-heading"),maxLines=3);PaperText("${all.size} ${if(all.size==1)"note"else"notes"}",p,13f,color=p.secondary)
                    }
                }
                if(searching){Spacer(Modifier.height(8.dp));PaperInputField(p,query,{query=it},"Search notes","folder-search-input","Search")}
                Spacer(Modifier.height(if(regular)24.dp else 20.dp));PaperRule(p)
                Row(Modifier.fillMaxWidth().heightIn(min=51.dp),verticalAlignment=Alignment.CenterVertically){
                    Box(Modifier.weight(1f)){Row(Modifier.heightIn(min=48.dp).testTag("folder-sort-notes").clickable{sort=true},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(7.dp)){
                        GrapseePaperIcon("ArrowDownWideNarrow",null,Modifier.size(18.dp),tint=p.secondary);PaperText(if(alphabetical)"Name"else"Last edited",p,13f,true,color=p.secondary);GrapseePaperIcon("ChevronDown",null,Modifier.size(13.dp),tint=p.secondary)
                    };PaperDropdownMenu(p,sort,{sort=false}){DropdownMenuItem(text={Text("Last edited")},onClick={alphabetical=false;sort=false});DropdownMenuItem(text={Text("Name")},onClick={alphabetical=true;sort=false})}}
                    PaperIconButton("LayoutGrid","Grid view",p,Modifier.testTag("folder-grid-view").semantics{selected=grid},size=18.dp,tint=if(grid)p.action else p.muted){selectGrid(true)}
                    PaperIconButton("List","List view",p,Modifier.testTag("folder-list-view").semantics{selected=!grid},size=21.dp,tint=if(!grid)p.action else p.muted){selectGrid(false)}
                }
            }}
            if(children.isNotEmpty())items(children,key={"child-${it.id}"}){child->Row(Modifier.fillMaxWidth().padding(end=shelfEnd).heightIn(min=74.dp).testTag("paper-child-folder-${child.id}").clickable{m.showFolder(child.id)},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)){
                PaperFolderArtwork(child,p,Modifier.size(66.dp,52.dp));PaperText(child.name,p,14.8f,true,Modifier.weight(1f),maxLines=2);GrapseePaperIcon("ChevronRight",null,Modifier.size(16.dp),tint=p.secondary)
            };PaperRule(p,Modifier.padding(end=shelfEnd))}
            if(entries.isEmpty()&&children.isEmpty())item("empty"){PaperText(if(query.isBlank())"No notes in this folder yet."else"No matching notes.",p,14f,modifier=Modifier.padding(vertical=20.dp),color=p.secondary)}
            // Keep the wider metadata lane and both real 48dp options hits.
            // At 396dp this gives book starts x26/x209 and bodies 160dp wide.
            if(grid)items(entries.chunked(2),key={"grid-${it.first().id}"}){row->Row(Modifier.fillMaxWidth().padding(start=4.dp,top=if(regular&&row.firstOrNull()?.id==entries.firstOrNull()?.id)5.dp else 0.dp,bottom=if(shelf)16.dp else if(regular)18.dp else 22.dp),horizontalArrangement=Arrangement.spacedBy(if(shelf)9.dp else 5.dp)){
                row.forEach{n->PaperBookCard(m,n,p,p.dark,today,Modifier.weight(1f),{it?.let{m.showExpanded(ExpandedDestination.Detail(it.id))}},{m.requestPageNoteDelete(it,destructiveOwner)},artInset=if(shelf)14.dp else 12.dp,tagPrefix="folder-note-",folderGrid=true)};if(row.size==1)Spacer(Modifier.weight(1f))
            }} else items(entries,key={"note-${it.id}"}){n->PaperFolderNoteRow(p,m,n,today,{m.showExpanded(ExpandedDestination.Detail(n.id))},{m.requestPageNoteDelete(n,destructiveOwner)},showDivider=n.id!=entries.lastOrNull()?.id)}
            item("tail"){Spacer(Modifier.height(18.dp))}
        }
        if(!ime)PaperTabs(m,p,"folders",{m.open(null,folder.id)},onDraw={m.openDrawing(p.dark)},homeMarks=false)
    }
    m.pageNoteDeleteFor(destructiveOwner)?.let{PaperDeleteNoteDialog(p,m,it)}
}
@Composable internal fun PaperFolderNoteRow(p:GrapseePaperPalette,m:NotesModel,n:Note,today:LocalDate,onOpen:()->Unit,onDelete:()->Unit,rowHeight:Dp=88.dp,showDivider:Boolean=true){
    val target=(rowHeight-18.dp).coerceAtLeast(48.dp)
    Column(Modifier.fillMaxWidth().heightIn(min=rowHeight)){
        Row(Modifier.fillMaxWidth().heightIn(min=target),verticalAlignment=Alignment.CenterVertically){
            Row(Modifier.weight(1f).heightIn(min=target).testTag("folder-note-${n.id}").clickable(role=Role.Button,onClick=onOpen),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
                PaperNoteArt(n,p.dark,p,Modifier.size(55.dp,44.dp),false);Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)){
                    PaperText(n.displayTitle,p,14.8f,true,maxLines=3);PaperText(paperDate(n.updated,today),p,12.3f,color=p.secondary,maxLines=2)
                }
            }
            PaperNoteMenu(m,n,p,{onDelete()})
        };if(showDivider)PaperRule(p,Modifier.padding(start=69.dp))
    }
}
@Composable internal fun PaperDeleteNoteDialog(p:GrapseePaperPalette,m:NotesModel,request:PageNoteDeleteRequest,searchProjectionCurrent:()->Boolean={false}){
    val note=request.note;val pending=m.pageNoteDeletePending
    val current=m.notes.firstOrNull{it.id==note.id}==note
    val projectionCurrent=request.searchContext==null||searchProjectionCurrent()&&request.matchesSearch(m.query,m.snapshot())
    PaperPopupTheme(p){AlertDialog(onDismissRequest={m.dismissPageNoteDelete(request)},containerColor=p.surface,title={PaperText("Delete this note?",p,20f,true)},text={Column{PaperText("Move ${note.displayTitle} to Recently deleted? You can restore the note and its attachments there.",p,14f,maxLines=5);if(!current&&!pending)PaperText("This note changed. Cancel and review it again.",p,13f,color=p.destructive,maxLines=4);if(!projectionCurrent&&!pending)PaperText("Search results changed. Cancel and review the current results.",p,13f,color=p.destructive,maxLines=4);m.error?.let{PaperText(it,p,13f,color=p.destructive,maxLines=4)}}},
        confirmButton={TextButton(onClick={m.confirmPageNoteDelete(request,searchProjectionCurrent())},enabled=m.canConfirmPageNoteDelete(request,searchProjectionCurrent()),modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("confirm-delete-note")){PaperText(if(pending)"Deleting…"else"Delete",p,14f,true,color=p.destructive)}},dismissButton={TextButton(onClick={m.dismissPageNoteDelete(request)},enabled=!pending,modifier=Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("cancel-delete-note")){Text("Cancel")}})}
}

private class PaperCreateFolderCatalogRequest(val owner:Any,val generation:Long)
