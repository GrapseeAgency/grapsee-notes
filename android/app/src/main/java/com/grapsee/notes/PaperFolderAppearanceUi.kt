package com.grapsee.notes

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** Existing-folder appearance: only explicit Apply writes the exact folder.
 * The name, parent, pin, children, notes and other metadata remain untouched. */
@Composable internal fun PaperFolderAppearance(m:NotesModel,id:String,onBack:()->Unit){
    val p=GrapseePaperPalette(notesDarkTheme());val owner=m.homeDeleteRouteOwner
    LaunchedEffect(id,owner,m.readable,m.busy){m.restorePaperFolderAppearance(id,owner)}
    val request=m.paperFolderAppearanceFor(id)
    val choice=m.paperFolderAppearanceChoice
    if(request==null||choice==null){
        BackHandler{if(!m.busy&&m.homeDeleteRouteOwner===owner)onBack()}
        PaperPortraitPage(p,"paper-folder-appearance-unavailable"){
            PaperPageHeader(p,"Folder appearance",{if(!m.busy&&m.homeDeleteRouteOwner===owner)onBack()},backEnabled=!m.busy)
            PaperText(if(m.busy)"Opening folder…"else if(!m.readable)"Notebook unavailable. Reload before changing appearance."else"This folder is no longer available.",p,14f,modifier=Modifier.padding(22.dp),maxLines=4)
        };return
    }
    key(request){PaperFolderAppearanceContent(m,request,choice,p)}
}

@Composable private fun PaperFolderAppearanceContent(m:NotesModel,request:PaperFolderAppearanceRequest,choice:PaperFolderAppearanceChoice,p:GrapseePaperPalette){
    val selected=choice.applyTo(request.original)
    var segment by remember(request){mutableIntStateOf(if(choice.catalogID!=null)0 else if(choice.custom!=null)2 else if(choice.illustration==null||choice.illustration==-1)1 else 0)}
    var catalogRequest by remember(request){mutableStateOf<FolderAppearanceCatalogChoice?>(null)}
    val editable=m.canEditPaperFolderAppearance(request)
    val width=LocalConfiguration.current.screenWidthDp
    val columns=if(width<176)1 else if(width<248||LocalDensity.current.fontScale>1.5f)2 else 3
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(m.canEditPaperFolderAppearance(request))m.pickPaperFolderPhoto(request.formId,uri)
    }
    val photo=m.paperFolderCandidatePhoto(request.formId)
    fun choose(next:PaperFolderAppearanceChoice){m.changePaperFolderAppearance(request,choice,next)}
    fun back(){m.cancelPaperFolderAppearance(request)}
    val currentCatalog=catalogRequest
    if(currentCatalog!=null){
        PaperAssetCatalogPicker("folder",p,onBack={if(catalogRequest===currentCatalog)catalogRequest=null},ownerCurrent={catalogRequest===currentCatalog&&m.paperFolderAppearanceFor(request.original.id)===request},onSelected={entry,asset->
            val image=(asset as? PaperAssetSelection.Cover)?.cover
            if(image==null||"folder" !in entry.roles||catalogRequest!==currentCatalog)"Choose folder artwork."
            else{
                val exact=kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default){image.isValid&&paperAssetSha256(image.bytes())==entry.sha256}
                if(!exact||catalogRequest!==currentCatalog||!m.changePaperFolderAppearance(request,currentCatalog.shown,currentCatalog.shown.withCatalog(entry,image)))"The folder changed or this artwork could not be verified. Your original folder is unchanged."
                else{catalogRequest=null;segment=0;null}
            }
        });return
    }
    BackHandler{back()}
    PaperPortraitPage(p,"paper-folder-appearance"){
        PaperPageHeader(p,"Folder appearance",::back,backEnabled=!m.busy){
            PaperTextAction(p,if(m.busy)"Saving…"else"Apply","paper-folder-appearance-apply",editable&&choice!=PaperFolderAppearanceChoice.from(request.original)&&!m.paperFolderPhotoBusy){m.applyPaperFolderAppearance(request,choice)}
        }
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(22.dp))
            PaperFolderArtwork(selected,p,Modifier.size(194.dp,158.dp).testTag("paper-folder-appearance-preview"))
            Spacer(Modifier.height(12.dp));PaperText(request.original.name,p,19f,true,maxLines=3)
            PaperText("Change artwork, colour or icon. Your notes and folders stay where they are.",p,13f,color=p.secondary,maxLines=4,modifier=Modifier.padding(vertical=8.dp))
            PaperTextAction(p,"Remove artwork","paper-folder-appearance-remove-art",editable&&choice!=choice.withoutArtwork(request.original)){choose(choice.withoutArtwork(request.original))}
            PaperSegment(p,listOf("Illustrated","Colours","My photos"),segment,"paper-folder-appearance-category",enabled=editable){segment=it}
            Spacer(Modifier.height(18.dp))
            when(segment){
                0->{
                    PaperTextAction(p,"Browse more illustrated folders","paper-folder-appearance-catalog",editable){if(catalogRequest==null&&m.canEditPaperFolderAppearance(request))catalogRequest=FolderAppearanceCatalogChoice(choice)}
                    paperFolderIllustrations.indices.chunked(columns).forEach{row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(6.dp)){
                            row.forEach{i->FolderIllustrationTile(p,i,choice.illustration==i,Modifier.weight(1f).aspectRatio(113f/102f),"paper-folder-appearance-illustration-$i",enabled=editable){choose(choice.withIllustration(i))}}
                            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                        };Spacer(Modifier.height(12.dp))
                    }
                }
                1->{
                    PaperText("Folder colour",p,18f,true,modifier=Modifier.fillMaxWidth());Spacer(Modifier.height(8.dp))
                    PaperText("Colour and icon stay saved while a full illustration is shown. Remove the illustration to show them; photos keep the coloured folder shape.",p,12.5f,color=p.secondary,maxLines=4)
                    Spacer(Modifier.height(8.dp))
                    paperFolderChoiceColors.indices.chunked(columns).forEach{row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            row.forEach{i->Box(Modifier.weight(1f).heightIn(min=54.dp).clip(RoundedCornerShape(12.dp)).background(paperFolderChoiceColors[i]).testTag("paper-folder-appearance-color-$i")
                                .semantics{this.selected=choice.color==i;contentDescription=listOf("Olive","Sage","Blue","Rose","Gold","Lavender","Pink")[i]}.clickable(enabled=editable,role=Role.Button){choose(choice.copy(color=i))},contentAlignment=Alignment.Center){if(choice.color==i)GrapseePaperIcon("Check",null,Modifier.size(22.dp),tint=Color.White)}}
                            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                        };Spacer(Modifier.height(8.dp))
                    }
                    PaperText("Folder icon",p,18f,true,modifier=Modifier.fillMaxWidth());Spacer(Modifier.height(8.dp))
                    (0..13).toList().chunked(columns).forEach{row->
                        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                            row.forEach{i->Box(Modifier.weight(1f).heightIn(min=54.dp).clip(RoundedCornerShape(12.dp)).background(if(choice.icon==i)p.tint else p.fill).testTag("paper-folder-appearance-icon-$i")
                                .semantics{this.selected=choice.icon==i;contentDescription=listOf("Folder","Book","Feather","Computer","Collection","Flower","Location","Star","Mountain","Image","Graduation cap","Briefcase","Heart","More")[i]}.clickable(enabled=editable,role=Role.Button){choose(choice.copy(icon=i))},contentAlignment=Alignment.Center){ExpandedFolderChoiceIcon(i,if(choice.icon==i)p.action else p.text,Modifier.size(24.dp))}}
                            repeat(columns-row.size){Spacer(Modifier.weight(1f))}
                        };Spacer(Modifier.height(8.dp))
                    }
                    PaperText("Previous cover artworks",p,16f,true,modifier=Modifier.fillMaxWidth());Spacer(Modifier.height(8.dp))
                    val covers=if(p.dark)listOf(R.drawable.dark_expand_cover_0,R.drawable.dark_expand_cover_1,R.drawable.dark_expand_cover_2,R.drawable.dark_expand_cover_3)else listOf(R.drawable.light_expand_cover_0,R.drawable.light_expand_cover_1,R.drawable.light_expand_cover_2,R.drawable.light_expand_cover_3)
                    covers.indices.chunked(columns.coerceAtMost(2)).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                        row.forEach{i->Box(Modifier.weight(1f).heightIn(min=56.dp).clip(RoundedCornerShape(10.dp)).background(if(choice.cover==i&&choice.illustration==null&&choice.custom==null)p.tint else p.fill).testTag("paper-folder-appearance-legacy-$i")
                            .semantics{this.selected=choice.cover==i&&choice.illustration==null&&choice.custom==null}.clickable(enabled=editable,role=Role.Button){choose(choice.withLegacyCover(i,request.original))}){Image(painterResource(covers[i]),"Cover ${i+1}",Modifier.fillMaxWidth().height(62.dp),contentScale=ContentScale.Crop)}}
                    };Spacer(Modifier.height(8.dp))}
                }
                else->{
                    val preview=photo?:choice.custom.takeIf{choice.catalogID==null}
                    preview?.let{CustomNoteCoverImage(it,p.dark,Modifier.fillMaxWidth().height(160.dp).clip(RoundedCornerShape(14.dp)),"Selected folder photo")}
                    if(photo!=null){Spacer(Modifier.height(8.dp));PaperPrimary(p,"Use this photo","paper-folder-appearance-use-photo",editable&&!m.paperFolderPhotoBusy,icon="Check"){choose(choice.withPhoto(photo))}}
                    Spacer(Modifier.height(8.dp));PaperPrimary(p,if(m.paperFolderPhotoBusy)"Opening photo…"else"Choose a photo","paper-folder-appearance-pick-photo",editable&&!m.paperFolderPhotoBusy,icon="ImagePlus"){
                        try{picker.launch(arrayOf("image/*"))}catch(_:Exception){m.paperFolderPhotoFailure(request.formId)}
                    }
                    m.paperFolderPhotoError?.let{PaperText(it,p,13f,color=p.destructive,maxLines=5)}
                    PaperText("The picture is copied into your local folder cover. Cancel keeps the original.",p,12.5f,color=p.secondary,maxLines=4)
                }
            }
            if(!editable&&!m.busy)PaperText(m.error?:"The folder or notebook changed. Close and reopen this page before editing.",p,13f,color=p.destructive,maxLines=5)
            Spacer(Modifier.height(18.dp))
        }
    }
}

private class FolderAppearanceCatalogChoice(val shown:PaperFolderAppearanceChoice)
