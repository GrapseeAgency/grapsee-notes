package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp

/** Shared live Paper page shell. Genuine platform bars and IME own their
 * insets; never paint the reference status/gesture pixels. */
@Composable internal fun PaperPortraitPage(p:GrapseePaperPalette,tag:String,content:@Composable ColumnScope.()->Unit){
    val status=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val gap=(39.dp-status).coerceIn(0.dp,13.dp)
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding().testTag(tag)){
            Spacer(Modifier.height(gap));content()
        }
    }
}
@Composable internal fun PaperPageHeader(p:GrapseePaperPalette,title:String,onBack:()->Unit,backEnabled:Boolean=true,
    actions:@Composable RowScope.()->Unit={}){
    Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
        PaperText(title,p,17.2f,true,Modifier.padding(horizontal=100.dp),maxLines=2)
        PaperIconButton("ChevronLeft","Back",p,Modifier.align(Alignment.CenterStart).padding(start=6.dp).testTag("paper-page-back"),size=23.dp,enabled=backEnabled,action=onBack)
        Row(Modifier.align(Alignment.CenterEnd).padding(end=9.dp),verticalAlignment=Alignment.CenterVertically,content=actions)
    }
}
@Composable internal fun PaperTextAction(p:GrapseePaperPalette,label:String,tag:String,enabled:Boolean=true,onClick:()->Unit){
    Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(horizontal=8.dp),contentAlignment=Alignment.Center){
        PaperText(label,p,15f,true,color=if(enabled)p.action else p.muted,maxLines=2)
    }
}
@Composable internal fun PaperInputField(p:GrapseePaperPalette,value:String,onValue:(String)->Unit,hint:String,tag:String,icon:String,
    modifier:Modifier=Modifier,enabled:Boolean=true,imeAction:ImeAction=ImeAction.Done,onSubmit:()->Unit={},trailing:@Composable RowScope.()->Unit={}){
    Row(modifier.fillMaxWidth().heightIn(min=48.dp).clip(RoundedCornerShape(14.dp)).background(p.fill).padding(start=12.dp),verticalAlignment=Alignment.CenterVertically){
        GrapseePaperIcon(icon,null,Modifier.size(18.dp),tint=p.secondary)
        Spacer(Modifier.width(10.dp))
        BasicTextField(value,onValue,Modifier.weight(1f).heightIn(min=48.dp).testTag(tag),enabled=enabled,singleLine=true,
            textStyle=GrapseePaperTypography.style(14f).copy(color=p.text),cursorBrush=SolidColor(p.action),keyboardOptions=KeyboardOptions(imeAction=imeAction),
            keyboardActions=KeyboardActions(onDone={onSubmit()},onSearch={onSubmit()}),decorationBox={inner->Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.CenterStart){if(value.isEmpty())PaperText(hint,p,14f,color=p.secondary,maxLines=1);inner()}})
        trailing()
    }
}
@Composable internal fun PaperPrimary(p:GrapseePaperPalette,label:String,tag:String,enabled:Boolean=true,icon:String?=null,onClick:()->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=49.dp).testTag(tag).clip(RoundedCornerShape(15.dp)).background(if(enabled)p.primaryFill else p.fill)
        .clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(horizontal=12.dp,vertical=8.dp),contentAlignment=Alignment.Center){
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
            icon?.let{GrapseePaperIcon(it,null,Modifier.size(19.dp),tint=if(enabled)p.onPrimary else p.muted)}
            PaperText(label,p,15f,true,color=if(enabled)p.onPrimary else p.muted,maxLines=2)
        }
    }
}
@Composable internal fun PaperSegment(p:GrapseePaperPalette,labels:List<String>,selectedIndex:Int,tag:String,enabled:Boolean=true,onSelect:(Int)->Unit){
    Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
        Box(Modifier.fillMaxWidth().height(40.dp).clip(RoundedCornerShape(13.dp)).background(p.fill))
        Row(Modifier.fillMaxWidth().padding(horizontal=3.dp),verticalAlignment=Alignment.CenterVertically){
            labels.forEachIndexed{i,label->
                Box(Modifier.weight(1f).heightIn(min=48.dp).testTag("$tag-$i").semantics{selected=i==selectedIndex}
                    .clickable(enabled=enabled,role=Role.Tab){onSelect(i)},contentAlignment=Alignment.Center){
                    Box(Modifier.fillMaxWidth().heightIn(min=34.dp).clip(RoundedCornerShape(10.dp))
                        .then(if(i==selectedIndex)Modifier.background(p.selectedSegment)else Modifier).padding(horizontal=4.dp,vertical=4.dp),contentAlignment=Alignment.Center){
                        PaperText(label,p,13.5f,i==selectedIndex,color=if(i==selectedIndex)p.action else p.secondary,maxLines=2)
                    }
                }
            }
        }
    }
}
@Composable internal fun PaperRule(p:GrapseePaperPalette,modifier:Modifier=Modifier){HorizontalDivider(modifier,thickness=.7.dp,color=p.divider)}
