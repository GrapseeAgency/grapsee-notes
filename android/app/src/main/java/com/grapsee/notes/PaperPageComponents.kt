package com.grapsee.notes

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.constrainHeight

internal data class PaperSaveReceipt(val message:String,val dismiss:()->Unit)
internal val LocalPaperSaveReceipt=staticCompositionLocalOf<PaperSaveReceipt?>{null}

/** A real layout child: list/page content is remeasured rather than allowing
 * a transient confirmation to intercept the header or bottom navigation. */
@Composable internal fun PaperSaveReceiptFooter(p:GrapseePaperPalette,receipt:PaperSaveReceipt?=LocalPaperSaveReceipt.current){
    if(receipt==null)return
    Box(Modifier.fillMaxWidth().padding(horizontal=12.dp,vertical=4.dp),contentAlignment=Alignment.Center){
        val shape=RoundedCornerShape(18.dp)
        Row(Modifier.widthIn(max=300.dp).fillMaxWidth().clip(shape).background(p.surface)
            .border(1.dp,p.action,shape).padding(start=14.dp,end=3.dp,top=3.dp,bottom=3.dp)
            .testTag("note-save-receipt").semantics{liveRegion=LiveRegionMode.Polite},
            verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
            GrapseePaperIcon("Check",null,Modifier.size(23.dp),tint=p.action)
            // Full status remains readable/scrollable even at large text sizes.
            PaperText(receipt.message,p,15f,true,Modifier.weight(1f).heightIn(max=120.dp).verticalScroll(rememberScrollState()))
            Box(Modifier.size(48.dp).testTag("note-save-receipt-dismiss").clickable(role=Role.Button,onClick=receipt.dismiss)
                .semantics{contentDescription="Dismiss save confirmation"},contentAlignment=Alignment.Center){
                GrapseePaperIcon("X",null,Modifier.size(20.dp),tint=p.action)
            }
        }
    }
}

/** Shared live Paper page shell. The actual page content stays in a stable
 * composition and reserves a real receipt band when present. Tabbed pages
 * put it directly above their tab strip; if that strip is hidden (IME or
 * selection), use the actual standalone footer instead. */
@Composable internal fun PaperPortraitPage(p:GrapseePaperPalette,tag:String,content:@Composable ColumnScope.()->Unit)=
    PaperPortraitPage(p,tag,false,content)
@Composable internal fun PaperPortraitPage(p:GrapseePaperPalette,tag:String,receiptInTabs:Boolean,content:@Composable ColumnScope.()->Unit){
    val status=WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val gap=(39.dp-status).coerceIn(0.dp,13.dp)
    val receipt=LocalPaperSaveReceipt.current
    Box(Modifier.fillMaxSize().background(p.background),contentAlignment=Alignment.TopCenter){
        Column(Modifier.widthIn(max=570.dp).fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding().testTag(tag)){
            Spacer(Modifier.height(gap))
            Column(Modifier.weight(1f).fillMaxWidth()){
                CompositionLocalProvider(LocalPaperSaveReceipt provides if(receiptInTabs)receipt else null){content()}
            }
            if(!receiptInTabs)PaperSaveReceiptFooter(p,receipt)
        }
    }
}
/** The native header centres its title whenever the real measured start/end
 * controls permit it. Compact/large text must never overlap another target. */
internal fun paperAdaptiveHeaderTitleStart(total:Int,start:Int,end:Int,title:Int):Int{
    require(total>=0&&start>=0&&end>=0&&title>=0&&start+end<=total&&title<=total-start-end)
    return ((total-title)/2).coerceIn(start,total-end-title)
}
@Composable internal fun PaperPageHeader(p:GrapseePaperPalette,title:String,onBack:()->Unit,backEnabled:Boolean=true,
    actions:@Composable RowScope.()->Unit={}){
    val adaptive=LocalConfiguration.current.screenWidthDp<380||LocalDensity.current.fontScale>1.2f
    if(!adaptive){
        // Keep approved regular-size reference geometry exactly unchanged.
        Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
            PaperText(title,p,17.2f,true,Modifier.padding(horizontal=100.dp),maxLines=2)
            PaperIconButton("ChevronLeft","Back",p,Modifier.align(Alignment.CenterStart).padding(start=6.dp).testTag("paper-page-back"),size=23.dp,enabled=backEnabled,action=onBack)
            Row(Modifier.align(Alignment.CenterEnd).padding(end=9.dp),verticalAlignment=Alignment.CenterVertically,content=actions)
        }
    }else Layout(modifier=Modifier.fillMaxWidth(),content={
        PaperIconButton("ChevronLeft","Back",p,Modifier.padding(start=6.dp).testTag("paper-page-back"),size=23.dp,enabled=backEnabled,action=onBack)
        Row(Modifier.padding(end=9.dp).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,content=actions)
        PaperText(title,p,17.2f,true,maxLines=2)
    }){measurables,constraints->
        val width=constraints.maxWidth
        val loose=constraints.copy(minWidth=0,minHeight=0)
        val start=measurables[0].measure(loose)
        // A trailing toolbar can scroll on extremely narrow split windows;
        // every native control keeps its own 48dp size. Reserve a real
        // title lane rather than painting text over touch regions.
        val titleReserve=minOf(64.dp.roundToPx(),(width-start.width).coerceAtLeast(0))
        val trailing=measurables[1].measure(loose.copy(maxWidth=(width-start.width-titleReserve).coerceAtLeast(0)))
        val text=measurables[2].measure(loose.copy(maxWidth=(width-start.width-trailing.width).coerceAtLeast(0)))
        val height=constraints.constrainHeight(maxOf(48.dp.roundToPx(),start.height,trailing.height,text.height))
        layout(width,height){
            start.placeRelative(0,(height-start.height)/2)
            trailing.placeRelative(width-trailing.width,(height-trailing.height)/2)
            text.placeRelative(paperAdaptiveHeaderTitleStart(width,start.width,trailing.width,text.width),(height-text.height)/2)
        }
    }
}
@Composable internal fun PaperTextAction(p:GrapseePaperPalette,label:String,tag:String,enabled:Boolean=true,onClick:()->Unit){
    Box(Modifier.heightIn(min=48.dp).widthIn(min=48.dp).testTag(tag).clickable(enabled=enabled,role=Role.Button,onClick=onClick).padding(horizontal=8.dp),contentAlignment=Alignment.Center){
        PaperText(label,p,15f,true,color=if(enabled)p.action else p.muted,maxLines=2)
    }
}
@Composable internal fun PaperInputField(p:GrapseePaperPalette,value:String,onValue:(String)->Unit,hint:String,tag:String,icon:String,
    modifier:Modifier=Modifier,enabled:Boolean=true,imeAction:ImeAction=ImeAction.Done,onSubmit:()->Unit={},focusRequester:FocusRequester?=null,onEditorFocusChanged:((Boolean)->Unit)?=null,trailing:@Composable RowScope.()->Unit={}){
    Row(modifier.fillMaxWidth().heightIn(min=48.dp).clip(RoundedCornerShape(14.dp)).background(p.fill).padding(start=12.dp),verticalAlignment=Alignment.CenterVertically){
        GrapseePaperIcon(icon,null,Modifier.size(18.dp),tint=p.secondary)
        Spacer(Modifier.width(10.dp))
        BasicTextField(value,onValue,Modifier.weight(1f).heightIn(min=48.dp).testTag(tag).then(focusRequester?.let{Modifier.focusRequester(it)}?:Modifier)
            .then(onEditorFocusChanged?.let{changed->Modifier.onFocusChanged{changed(it.isFocused)}}?:Modifier),enabled=enabled,singleLine=true,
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
