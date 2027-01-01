package com.grapsee.notes

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import java.time.YearMonth
import java.time.LocalDate

internal data class PaperVisibleTemplateField(val field:PaperTemplateField,val raw:String,val start:Int){
    private val first get()=raw.substringBefore('\n')
    val task get()=if(field.kind=="task")checklistTask(first)else null
    val hidden get()=if(task!=null)checklistTaskTextOffset(first)?:0 else 0
    val visible get()=raw.drop(hidden)
    val origin get()=start+hidden
    val key get()="template-field-"+field.id
}
internal fun paperVisibleTemplateField(p:PaperTemplatePresentation,body:String,id:String):PaperVisibleTemplateField?{
    val f=p.groups.asSequence().flatMap{it.fields.asSequence()}.firstOrNull{it.id==id}?:return null
    val pair=p.fieldRanges(body)?.get(id)?:return null
    return PaperVisibleTemplateField(f,body.substring(pair.first,pair.second),pair.first)
}

internal data class PaperTemplateGraphic(val key:String,val drawable:Int,val label:String)
internal fun templateGraphic(shape:PaperTemplatePresentation,group:PaperTemplateGroup,dark:Boolean):PaperTemplateGraphic?=
    when(shape.templateId to group.key){
        "paper-daily-journal" to "today"->PaperTemplateGraphic("k8",R.drawable.paper_k8,"Journal kitten")
        "paper-habit-tracker" to "habit"->PaperTemplateGraphic("p3",R.drawable.paper_p3,"Habit illustration")
        "paper-reading-log" to "reading-entry-one"->PaperTemplateGraphic("crop0L",if(dark)R.drawable.paper_crop0d else R.drawable.paper_crop0l,"First book illustration")
        "paper-reading-log" to "reading-entry-two"->PaperTemplateGraphic("p4",R.drawable.paper_p4_document,"Kingfisher book illustration")
        "paper-reading-log" to "reading-entry-three"->PaperTemplateGraphic("p5",R.drawable.paper_p5_document,"Sailing boat book illustration")
        "gratitude-journal" to "section-3"->PaperTemplateGraphic("p8",R.drawable.paper_p8,"Sleeping kitten illustration")
        "recipe" to "section-1"->PaperTemplateGraphic("p11",R.drawable.paper_p11,"Recipe illustration")
        else->null
    }
@Composable private fun PaperTemplateInlineGraphic(p:GrapseePaperPalette,shape:PaperTemplatePresentation,art:PaperTemplateGraphic,
    onState:((PaperTemplatePresentation)->Unit)?){
    val hidden=art.key in shape.hiddenDefaultMedia
    if(hidden){if(onState!=null)PaperTextAction(p,"Restore "+art.label,"paper-template-restore-"+art.key){
        onState(shape.copy(hiddenDefaultMedia=shape.hiddenDefaultMedia-art.key))};return}
    var menu by remember(shape.templateId,art.key){mutableStateOf(false)}
    Box{
        Image(painterResource(art.drawable),art.label,Modifier.size(60.dp).then(if(onState==null)Modifier else
            Modifier.clickable(role=Role.Button,onClickLabel="Edit illustration"){menu=true}),contentScale=ContentScale.Fit)
        if(onState!=null)PaperDropdownMenu(p,menu,{menu=false}){
            androidx.compose.material3.DropdownMenuItem(text={Text("Remove illustration")},onClick={
                menu=false;onState(shape.copy(hiddenDefaultMedia=(shape.hiddenDefaultMedia+art.key).distinct().sorted()))
            })
        }
    }
}

/** All three native surfaces render the same actual field graph. An editable
 * host supplies caret/actions instead of static text; no alternate mockup. */
@Composable internal fun PaperStructuredBody(p:GrapseePaperPalette,shape:PaperTemplatePresentation,body:String,runs:List<RichRun>,
    definition:PaperTemplateDefinition?,modifier:Modifier=Modifier,interactiveLinks:Boolean=true,documentVisuals:PaperDocumentVisuals=PaperDocumentVisuals(),
    onState:((PaperTemplatePresentation)->Unit)?=null,
    onTask:((PaperVisibleTemplateField)->Unit)?=null,onRemoveBook:((String)->Unit)?=null,
    writer:(@Composable (PaperVisibleTemplateField,PaperTemplateFieldVisual,Color)->Unit)?=null){
    val fields=remember(shape,body){shape.fieldRanges(body).orEmpty()}
    val rawColor=definition?.accent?.getOrNull(if(p.dark)1 else 0)
    val accent=remember(rawColor,p.action){rawColor?.let{runCatching{Color(android.graphics.Color.parseColor(it))}.getOrNull()}?:p.action}
    val uri=LocalUriHandler.current
    Column(modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(14.dp)){
        shape.groups.forEach{group->key(group.id){
            val ids=remember(group){group.fields.associateBy{it.id}}
            val graphic=templateGraphic(shape,group,p.dark)
            PaperTemplateSection(p,group.id,group.kind,group.fields.map{PaperTemplateFieldSlot(it.id,it.kind=="heading")},accent,
                leadingMedia=graphic?.let{art->{PaperTemplateInlineGraphic(p,shape,art,onState)}},
                extra=when(group.kind){
                    "real-month-grid"->{{
                        val month=shape.selectedMonth?.let{YearMonth.parse(it)}
                        if(month!=null)PaperTemplateMonthGrid(p,group.id,month,shape.completedDates.map{LocalDate.parse(it)}.toSet(),onState!=null,
                            onState?.let{action->{chosen->action(shape.copy(selectedMonth=chosen.toString()))}},
                            onState?.let{action->{date->val key=date.toString();val previous=shape.completedDates
                                action(shape.copy(completedDates=if(key in previous)previous-key else (previous+key).sorted()))}})
                    }}
                    "editable-book-card"->{{PaperTemplateRating(p,group.id,shape.ratings[group.id],onState!=null,
                        onState?.let{action->{v->action(shape.copy(ratings=if(v==null)shape.ratings-group.id else shape.ratings+(group.id to v)))}})}}
                    else->null
                }
            ){slot,visual->
                val span=fields[slot.id];val actual=ids[slot.id]
                if(span!=null&&actual!=null){
                    val value=PaperVisibleTemplateField(actual,body.substring(span.first,span.second),span.first)
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top){
                        value.task?.let{t->Checkbox(t.checked,onCheckedChange=onTask?.let{action->{_->action(value)}},modifier=Modifier.size(48.dp))}
                        Column(Modifier.weight(1f)){
                            if(writer!=null)writer(value,visual,accent)else{
                                val style=PaperTemplateFieldTypography(visual,p.text,accent)
                                val content=remember(value.visible,value.origin,runs,style,interactiveLinks){
                                    styledWriting(value.visible,value.origin,runs,style.fontSize,
                                        linkColor=accent,interactiveLinks=interactiveLinks,
                                        openLink={url->if(validRichLink(url))runCatching{uri.openUri(url)}},paperHeadings=true)
                                }
                                SelectionContainer{Text(content.value,Modifier.fillMaxWidth().testTag("paper-template-read-"+value.field.id),style=style)}
                            }
                        }
                    }
                    documentVisuals.inline.filter{it.anchorKind=="field"&&it.anchorId==slot.id}.forEach{r->key(r.id){PaperVisualImage(r.visual,p,Modifier.fillMaxWidth())}}
                }
            }
            documentVisuals.inline.filter{it.anchorKind=="group"&&it.anchorId==group.id}.forEach{r->key(r.id){PaperVisualImage(r.visual,p,Modifier.fillMaxWidth())}}
            if(group.kind=="editable-book-card"&&onRemoveBook!=null&&shape.groups.size>1)
                PaperTextAction(p,"Remove book","template-remove-book-"+group.id){onRemoveBook(group.id)}
        }}
    }
}

@Composable internal fun PaperStructuredWriter(m:NotesModel,d:Draft,p:GrapseePaperPalette,
    restore:RestoreWriterSelection?,reveal:Boolean,active:(WriterSelection)->Unit,
    typed:(String,TextFieldValue,TextFieldValue,Int)->Unit){
    val shape=d.templatePresentation?:return
    val def=m.paperTemplateRecipes[shape.templateId]?.definition?.takeIf{it.definitionSHA==shape.definitionSHA}
    var remove by remember(d.draftId){mutableStateOf<Pair<Draft,String>?>(null)}
    remove?.let{(expected,id)->PaperPopupTheme(p){androidx.compose.material3.AlertDialog(onDismissRequest={remove=null},
        title={Text("Remove this book?")},text={Text("This removes its writing and rating. You can undo this edit.")},
        confirmButton={androidx.compose.material3.TextButton(onClick={remove=null;m.changePaperBookRows(expected,id)}){Text("Remove")}},
        dismissButton={androidx.compose.material3.TextButton(onClick={remove=null}){Text("Cancel")}})}}
    PaperStructuredBody(p,shape,d.body,d.runs,def,documentVisuals=d.documentVisuals,
        onState=if(m.busy)null else {v->m.changePaperTemplateState(d,v)},
        onTask=if(m.busy)null else {v->m.togglePaperTemplateTask(d,v)},onRemoveBook=if(m.busy)null else {id->remove=d to id},
        writer={value,visual,accent->
            val style=PaperTemplateFieldTypography(visual,p.text,accent)
            WriterField(value.key,value.visible,value.origin,d.runs,style,
                hint=value.field.key.takeUnless{it.startsWith("line-")}?.replace('-',' ')?:"Write…",
                ink=p.muted,accent=accent,enabled=!m.busy,modifier=Modifier.fillMaxWidth().heightIn(min=48.dp),
                active=active,onEdit={old,next->
                    val request=nativeWriterEdit(old,next)
                    val result=m.changePaperTemplateField(d,value,old.text,next.text,request?.start,request?.end,next.selection.start,next.selection.end)
                    when{result==null->old;result.intercepted->TextFieldValue(result.fieldText,TextRange(result.selectionStart,result.selectionEnd));else->null}
                },onTypedSelection={old,next->typed(value.key,old,next,value.origin)},restore=restore,
                accessibility=value.field.key.takeUnless{it.startsWith("line-")}?.replace('-',' ')?:"Template writing field",
                hintItalic=false,revealCaret=reveal)
        })
    if(shape.templateId=="paper-reading-log")PaperTextAction(p,"Add book","template-add-book",!m.busy&&shape.groups.size<128){m.changePaperBookRows(d)}
}
