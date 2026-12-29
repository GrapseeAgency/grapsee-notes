package com.grapsee.notes

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** Genuine drawing viewport for the Paper geometry, type, guide and paper
 * workspaces. Its fit, pointer input and history remain native engine state. */
@Composable internal fun PaperAdvancedLiveDrawing(p:GrapseePaperPalette,regular:Boolean,s:AdvancedCanvasSession,
    modifier:Modifier=Modifier,vectorDirect:AdvancedDirectPath?=null,diagramEditing:Boolean=false,
    onDiagramNodeSelected:(String?)->Unit={},onDiagramEdgeSelected:(String)->Unit={},selectedDiagramEdgeId:String?=null){
    Box(modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp)
        .clip(RoundedCornerShape(5.dp)).background(p.surface).testTag("advanced-live-canvas")){
        DrawingCanvas(s.engine,Modifier.fillMaxSize(),s.zoom,
            onChanged={s.onMutation();s.engine.lastError?.let(s.report)},onZoomChanged=s.setZoom,modelRevision=s.revision,
            navigationOnly=s.panMode,showAdvancedGuides=LocalAdvancedWorkspaceLayout.current?.showGuides!=false,
            diagramEditing=diagramEditing,onDiagramNodeSelected=onDiagramNodeSelected,vectorDirect=vectorDirect,
            onDiagramEdgeSelected=onDiagramEdgeSelected,selectedDiagramEdgeId=selectedDiagramEdgeId)
    }
}
@Composable internal fun PaperAdvancedIconChoices(p:GrapseePaperPalette,items:List<Triple<String,String,String>>,selectedId:String,tag:String,onPick:(String)->Unit){
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).testTag(tag),horizontalArrangement=Arrangement.spacedBy(1.dp)){
        items.forEach{(id,icon,label)->
            val chosen=id==selectedId
            Box(Modifier.size(48.dp).testTag("$tag-$id").semantics{contentDescription=label;selected=chosen}
                .clickable(role=Role.Button){onPick(id)},contentAlignment=Alignment.Center){
                Box(Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)).background(if(chosen)p.tint else p.fill)
                    .then(if(chosen)Modifier.border(1.dp,p.action,RoundedCornerShape(9.dp))else Modifier),contentAlignment=Alignment.Center){
                    GrapseePaperIcon(icon,null,Modifier.size(19.dp),tint=if(chosen)p.action else p.text)
                }
            }
        }
    }
}
@Composable internal fun PaperAdvancedStepper(p:GrapseePaperPalette,label:String,value:Int,range:IntRange,tag:String,onChange:(Int)->Unit){
    Row(Modifier.fillMaxWidth().heightIn(min=48.dp).testTag(tag),verticalAlignment=Alignment.CenterVertically){
        PaperText(label,p,12.5f,modifier=Modifier.weight(1f))
        Row(Modifier.clip(RoundedCornerShape(9.dp)).background(p.fill),verticalAlignment=Alignment.CenterVertically){
            PaperIconButton("Minus","Decrease $label",p,Modifier.testTag("$tag-minus"),size=15.dp,enabled=value>range.first){onChange((value-1).coerceIn(range))}
            PaperText(value.toString(),p,13f,true)
            PaperIconButton("Plus","Increase $label",p,Modifier.testTag("$tag-plus"),size=15.dp,enabled=value<range.last){onChange((value+1).coerceIn(range))}
        }
    }
}
/** Live valid dimension draft: an IME Done or direct Resize tap uses
 * the latest accepted number, never an uncommitted visible text value. */
@Composable internal fun PaperAdvancedNumberField(p:GrapseePaperPalette,value:Double,tag:String,label:String,range:ClosedFloatingPointRange<Double>,
    modifier:Modifier=Modifier,format:(Double)->String={it.roundToInt().toString()},onValidityChanged:(Boolean)->Unit={},onChange:(Double)->Boolean){
    var draft by remember{mutableStateOf(format(value))}
    var focused by remember{mutableStateOf(false)}
    var valid by remember{mutableStateOf(true)}
    val focus=LocalFocusManager.current;val keyboard=LocalSoftwareKeyboardController.current
    fun restore(){draft=format(value);valid=true;onValidityChanged(true)}
    LaunchedEffect(value,focused){if(!focused)restore()}
    BasicTextField(draft,{next->
        draft=next.take(18)
        val parsed=draft.trim().removeSuffix("px").removeSuffix("dpi").removeSuffix("%").removeSuffix("°").trim().toDoubleOrNull()
        valid=parsed!=null&&parsed.isFinite()&&parsed in range&&onChange(parsed)
        onValidityChanged(valid)
    },modifier.heightIn(min=48.dp).testTag(tag).onFocusChanged{focused=it.isFocused}
        .semantics{contentDescription=label;stateDescription=if(valid)"Valid pending dimension"else"Invalid pending dimension"},
        textStyle=GrapseePaperTypography.style(12.5f,true).copy(color=p.text,textAlign=TextAlign.Center),singleLine=true,cursorBrush=SolidColor(p.action),
        keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Decimal,imeAction=ImeAction.Done),
        keyboardActions=KeyboardActions(onDone={focus.clearFocus();keyboard?.hide()}),
        decorationBox={inner->Box(Modifier.fillMaxWidth().heightIn(min=48.dp),contentAlignment=Alignment.Center){
            val shape=RoundedCornerShape(9.dp)
            Box(Modifier.fillMaxWidth().heightIn(min=34.dp).clip(shape).background(p.fill)
                .then(if(valid)Modifier else Modifier.border(1.dp,p.destructive,shape)).padding(horizontal=6.dp,vertical=8.dp),
                contentAlignment=Alignment.Center){inner()}
        }})
}
internal fun paperGeometryRegular(m:AdvancedStudioMeasure)=m.width>=760.dp&&m.height>=260.dp&&!m.largeText
