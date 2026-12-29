package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp

@Composable internal fun PaperEditorHeader(p:GrapseePaperPalette,saving:Boolean,enabled:Boolean,canUndo:Boolean,canRedo:Boolean,
    onBack:()->Unit,onUndo:()->Unit,onRedo:()->Unit,onMore:()->Unit,onSave:()->Unit,title:String="New note"){
    // Targets are partitioned. The visual Save pill is 54×34 while its live
    // surrounding target is taller; no invisible overlay intercepts More.
    BoxWithConstraints(Modifier.fillMaxWidth()){
    val reference=maxWidth>=370.dp&&LocalDensity.current.fontScale<=1.2f
    val opticalY=if(reference)(-2).dp else 0.dp
    Row(Modifier.fillMaxWidth().padding(end=if(reference)9.dp else 0.dp).heightIn(min=48.dp),verticalAlignment=Alignment.CenterVertically){
        PaperIconButton("ChevronLeft","Back",p,Modifier.testTag("editor-back"),enabled=enabled,glyphOffsetY=opticalY,action=onBack)
        PaperText(title,p,16.6f,true,Modifier.weight(1f).offset(y=opticalY),maxLines=2)
        PaperIconButton("Undo2","Undo",p,Modifier.testTag("editor-undo"),size=20.dp,enabled=canUndo,glyphOffsetX=if(reference)14.dp else 0.dp,glyphOffsetY=opticalY,action=onUndo)
        PaperIconButton("Redo2","Redo",p,Modifier.testTag("editor-redo"),size=20.dp,enabled=canRedo,glyphOffsetX=if(reference)9.dp else 0.dp,glyphOffsetY=opticalY,action=onRedo)
        PaperIconButton("Ellipsis","More",p,Modifier.testTag("editor-more"),size=20.dp,enabled=enabled,glyphOffsetX=if(reference)1.dp else 0.dp,glyphOffsetY=opticalY,action=onMore)
        Box(Modifier.widthIn(min=54.dp).heightIn(min=48.dp).testTag("editor-save")
            .clickable(enabled=enabled,role=Role.Button,onClick=onSave),contentAlignment=Alignment.Center){
            Box(Modifier.offset(y=opticalY).widthIn(min=54.dp).heightIn(min=34.dp).clip(RoundedCornerShape(12.dp)).background(p.primaryFill)
                .padding(horizontal=8.dp,vertical=4.dp),contentAlignment=Alignment.Center){
                PaperText(if(saving)"Saving…"else"Save",p,14f,true,color=p.onPrimary)
            }
        }
    }
    }
}
@Composable internal fun PaperEditorFolderRow(p:GrapseePaperPalette,folder:String,hasCover:Boolean,enabled:Boolean,onFolder:()->Unit,onCover:()->Unit,trailingOverride:Pair<String,()->Unit>?=null,dueAt:Long?=null){
    BoxWithConstraints(Modifier.fillMaxWidth()){
    val reference=maxWidth>=370.dp&&LocalDensity.current.fontScale<=1.2f
    Row(Modifier.fillMaxWidth().padding(horizontal=16.dp).heightIn(min=58.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("editor-folder").clickable(enabled=enabled,role=Role.Button,onClick=onFolder),
            verticalAlignment=Alignment.CenterVertically){
            val opticalY=if(reference)(-1.3).dp else 0.dp
            GrapseePaperIcon("Folder",null,Modifier.offset(y=opticalY).size(16.dp),tint=p.secondary)
            Spacer(Modifier.width(if(reference)9.dp else 7.dp))
            PaperText(folder,p,13f,true,Modifier.offset(y=opticalY),color=p.secondary,maxLines=2)
            if(!reference)Spacer(Modifier.width(7.dp))
            GrapseePaperIcon("ChevronDown",null,Modifier.offset(y=opticalY).size(13.dp),tint=p.secondary)
        }
        if(trailingOverride!=null){
            val (label,action)=trailingOverride
            if(label=="Due date"){
                Row(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag("checklist-due-date").clickable(enabled=enabled,role=Role.Button,onClick=action),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    GrapseePaperIcon("CalendarDays",null,Modifier.size(18.dp),tint=if(enabled)p.action else p.muted)
                    PaperText(dueAt?.let{java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(java.util.Date(it))}?:label,p,13f,true,color=if(enabled)p.action else p.muted)
                }
            }else{
                // The 18dp mark is optical; the real button occupies 48dp.
                // Keep the mark aligned to the existing trailing inset.
                PaperIconButton("BellPlus","Reminder",p,Modifier.testTag("editor-reminder"),size=18.dp,tint=p.action,enabled=enabled,glyphOffsetX=15.dp,action=action)
            }
        }else Row(Modifier.heightIn(min=48.dp).testTag("editor-art").clickable(enabled=enabled,role=Role.Button,onClick=onCover),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(reference)28.dp else 8.dp)){
            val opticalY=if(reference)(-1.3).dp else 0.dp
            GrapseePaperIcon("ImagePlus",null,Modifier.offset(y=opticalY).size(16.dp),tint=p.action)
            PaperText(if(hasCover)"Change cover"else"Add cover",p,13f,true,Modifier.offset(y=opticalY),color=p.action)
        }
    }
    }
}
@Composable internal fun PaperEditorMeta(p:GrapseePaperPalette,tags:String,enabled:Boolean,onTags:()->Unit,onReminder:()->Unit,hasReminder:Boolean=false){
    val reference=LocalConfiguration.current.screenWidthDp>=380&&LocalDensity.current.fontScale<=1.2f
    val opticalY=if(reference)1.dp else 0.dp
    Row(Modifier.fillMaxWidth().padding(horizontal=16.dp),verticalAlignment=Alignment.CenterVertically){
        Row(Modifier.weight(1f).heightIn(min=48.dp).testTag("editor-tags").clickable(enabled=enabled,role=Role.Button,onClick=onTags),
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(reference)10.dp else 8.dp)){
            GrapseePaperIcon("Tags",null,Modifier.offset(y=opticalY).size(17.dp),tint=p.secondary)
            PaperText(tags,p,13f,modifier=Modifier.offset(y=opticalY),color=p.secondary,maxLines=2)
        }
        PaperIconButton("BellPlus",if(hasReminder)"Reminder set"else"Reminder",p,Modifier.testTag("editor-reminder"),size=18.dp,tint=if(hasReminder)p.action else p.secondary,enabled=enabled,glyphOffsetX=12.dp,action=onReminder)
    }
}
@Composable internal fun PaperEditorToolbar(p:GrapseePaperPalette,enabled:Boolean,recording:Boolean,
    onFormat:()->Unit,onChecklist:()->Unit,onAttach:()->Unit,onImage:()->Unit,onScan:()->Unit,onVoice:()->Unit){
    BoxWithConstraints(Modifier.fillMaxWidth()){
        val ruleWidth=maxWidth+14.dp
        val tools=listOf(
            Triple("Format","Type",onFormat),Triple("Checklist","ListChecks",onChecklist),
            Triple("Attach","Paperclip",onAttach),Triple("Image","Image",onImage),
            Triple("Scan","ScanLine",onScan),Triple(if(recording)"Stop"else"Voice",if(recording)"Square"else"Mic",onVoice)
        )
        val perRow=if(maxWidth<318.dp||LocalDensity.current.fontScale>1.35f)3 else 6
        Column(Modifier.fillMaxWidth()){
            HorizontalDivider(Modifier.align(Alignment.CenterHorizontally).requiredWidth(ruleWidth),thickness=.7.dp,color=p.divider)
            tools.withIndex().toList().chunked(perRow).forEach{row->
                Row(Modifier.fillMaxWidth().heightIn(min=if(perRow==3)52.dp else 72.dp),verticalAlignment=Alignment.CenterVertically){
                    row.forEach{(i,tool)->
                        val (label,icon,action)=tool
                        val tag=listOf("editor-insert","editor-checklist","editor-attach","editor-image","editor-scan","editor-voice")[i]
                        Column(Modifier.weight(1f).heightIn(min=48.dp).testTag(tag).clickable(enabled=enabled||(i==5&&recording),role=Role.Button,onClick=action),
                            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                            GrapseePaperIcon(icon,null,Modifier.offset(y=if(perRow==6)2.dp else 0.dp).size(20.dp),tint=p.text)
                            Spacer(Modifier.height(4.dp));PaperText(label,p,11.2f,modifier=Modifier.offset(y=if(perRow==6)2.dp else 0.dp),maxLines=2)
                        }
                    }
                }
            }
        }
    }
}
