package com.grapsee.notes

import android.animation.ValueAnimator
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import kotlinx.coroutines.delay

/** Offsets here and in Android IME/Compose are UTF-16 offsets. Content and
 * composition are never rebuilt from displayed strings or Markdown delimiters. */
internal data class WriterSelection(val id:String,val range:TextRange,val origin:Int,val composing:Boolean=false)
internal data class RestoreWriterSelection(val id:String,val range:TextRange,val generation:Int)
internal data class SlashQuery(val start:Int,val end:Int,val query:String)

internal fun writingSlash(text:String,selection:TextRange,composing:Boolean):SlashQuery? {
    // Suggest while an IME is composing; only an explicit selection ever consumes text.
    if(!selection.collapsed || selection.end !in 1..text.length)return null
    val end=selection.end
    val slash=text.lastIndexOf('/',end-1)
    if(slash<0 || end-slash>45 || (slash!=0 && !text[slash-1].isWhitespace())) return null
    val q=text.substring(slash+1,end)
    // Keep paths, URLs, mathematical fractions, or another literal slash intact.
    if(q.startsWith(' ')||q.any{!it.isLetterOrDigit() && it!='-' && it!=' '})return null
    return SlashQuery(slash,end,q)
}

private val writerHex=Regex("#[0-9a-fA-F]{6}")
internal fun writerSpanColor(value:String):Color? =
    if(value.matches(writerHex)) Color(0xff000000L or value.substring(1).toLong(16)) else null

private fun RichRun.project(origin:Int,end:Int) =
    copy(start=(start-origin).coerceIn(0,end-origin),end=(this.end-origin).coerceIn(0,end-origin))

private fun writerMarks(attrs:Map<String,String>,size:TextUnit,baseDec:TextDecoration?):SpanStyle {
    val decs=ArrayList<TextDecoration>(2)
    if(attrs["underline"]=="true"||baseDec?.contains(TextDecoration.Underline)==true)decs+=TextDecoration.Underline
    if(attrs["strike"]=="true"||baseDec?.contains(TextDecoration.LineThrough)==true)decs+=TextDecoration.LineThrough
    val code=attrs["code"]=="true"
    val font=when{
        code -> FontFamily.Monospace
        else -> when(attrs["font"]) {
            "serif" -> FontFamily.Serif; "sans" -> FontFamily.SansSerif; "cursive" -> FontFamily.Cursive
            "mono" -> FontFamily.Monospace; else -> null
        }
    }
    val head=attrs["heading"]?.toIntOrNull()?.coerceIn(1,6)
    val fs=attrs["size"]?.toFloatOrNull()?.takeIf{it in 8f..128f}?.sp ?: head?.let{(size.value*listOf(1.8f,1.58f,1.40f,1.28f,1.16f,1.08f)[it-1]).sp} ?: TextUnit.Unspecified
    return SpanStyle(color=attrs["color"]?.let(::writerSpanColor)?:Color.Unspecified,
        background=attrs["highlight"]?.let(::writerSpanColor)?:if(code)Color(0x3679837a)else Color.Unspecified,
        fontFamily=font, fontSize=fs,
        fontWeight=if(attrs["bold"]=="true"||head!=null) FontWeight.Bold else null,
        fontStyle=if(attrs["italic"]=="true")FontStyle.Italic else null,
        textDecoration=if(decs.isEmpty())null else TextDecoration.combine(decs))
}

internal data class WriterGutter(val start:Int,val kind:String,val ordinal:Int)
internal data class StyledWriting(val value:AnnotatedString,val gutters:List<WriterGutter>)
/** Compose can't overlap partial ParagraphStyle ranges. Merge per paragraph and
 * sweep inline intervals once, keeping text unchanged even for nested styles. */
internal fun styledWriting(text:String,origin:Int,all:List<RichRun>,size:TextUnit,baseDecoration:TextDecoration?=null):StyledWriting {
    if(text.isEmpty()||all.isEmpty())return StyledWriting(AnnotatedString(text),emptyList())
    val end=origin+text.length
    val runs=all.filter{it.start<end && it.end>origin}.map{it.project(origin,end)}.filter{it.end>it.start}
    if(runs.isEmpty())return StyledWriting(AnnotatedString(text),emptyList())
    val gutters=ArrayList<WriterGutter>()
    val doc=buildAnnotatedString{
        append(text)
        val edges=(runs.flatMap{listOf(it.start,it.end)}).distinct().sorted()
        val openAt=runs.groupBy{it.start};val closeAt=runs.groupBy{it.end}
        val active=LinkedHashSet<RichRun>()
        for(i in 0 until edges.lastIndex){
            val pos=edges[i]
            closeAt[pos]?.let(active::removeAll);openAt[pos]?.let(active::addAll)
            if(active.isNotEmpty())addStyle(writerMarks(active.associate{it.key to it.value},size,baseDecoration),pos,edges[i+1])
        }
        val paragraphs=runs.filter{it.key in richParagraphKeys||it.key=="size"}.sortedBy{it.start}
        val applicable=ArrayList<RichRun>()
        var pp=0;var start=0;var number=0
        while(start<text.length) {
            val nl=text.indexOf('\n',start);val next=if(nl<0)text.length else nl+1
            applicable.removeAll{it.end<=start}
            while(pp<paragraphs.size&&paragraphs[pp].start<next)applicable.add(paragraphs[pp++])
            val attrs=applicable.associate{it.key to it.value}
            val list=attrs["list"];val quote=attrs["quote"]=="true";val gutter=when{quote->"quote";list=="bullet"->"bullet";list=="numbered"->"numbered";else->null}
            val alignment=when(attrs["align"]){"left"->TextAlign.Left;"center"->TextAlign.Center;"right"->TextAlign.Right;"justify"->TextAlign.Justify;else->TextAlign.Unspecified}
            val tallest=applicable.maxOfOrNull{r->when(r.key){"size"->r.value.toFloatOrNull()?:0f;"heading"->size.value*listOf(1.8f,1.58f,1.4f,1.28f,1.16f,1.08f)[((r.value.toIntOrNull()?:6)-1).coerceIn(0,5)];else->0f}}?:0f
            if(gutter!=null || alignment!=TextAlign.Unspecified || tallest>size.value){
                val indent=if(gutter!=null)TextIndent((size.value*1.75f).sp,(size.value*1.75f).sp) else null
                addStyle(ParagraphStyle(textAlign=alignment,textIndent=indent,lineHeight=if(tallest>size.value)(tallest*1.30f).sp else TextUnit.Unspecified),start,next)
            }
            number=if(gutter=="numbered")number+1 else 0
            if(gutter!=null)gutters+=WriterGutter(start,gutter,number)
            start=next
        }
    }
    return StyledWriting(doc,gutters)
}

@Composable internal fun WriterField(
    id:String,text:String,origin:Int=0,runs:List<RichRun> = emptyList(),style:TextStyle,
    hint:String,ink:Color,accent:Color,enabled:Boolean=true,modifier:Modifier=Modifier,
    active:(WriterSelection)->Unit={},onEdit:(String)->Unit,onTypedSelection:(TextFieldValue)->Unit={},
    restore:RestoreWriterSelection?=null,requester:FocusRequester?=null,
    next:(()->Unit)?=null,accessibility:String=hint,allowBreaks:Boolean=true,
    onMultiline:((TextFieldValue)->Unit)?=null,
) {
    var stored by remember(id){mutableStateOf(TextFieldValue(text))}
    val value=if(stored.text==text)stored else TextFieldValue(text,TextRange(stored.selection.start.coerceIn(0,text.length),stored.selection.end.coerceIn(0,text.length)))
    SideEffect { if(stored.text!=value.text)stored=value }
    val styled=remember(text,origin,runs,style.fontSize,style.textDecoration){styledWriting(text,origin,runs,style.fontSize,style.textDecoration)}
    val visual=remember(styled){VisualTransformation{ source->
        // Decoration is identity mapped, so Gboard composition and Android
        // selection/copy use exactly the characters written by the user.
        TransformedText(if(source.text==styled.value.text)styled.value else source,OffsetMapping.Identity)
    }}
    var result by remember(id){mutableStateOf<TextLayoutResult?>(null)}
    var focused by remember(id){mutableStateOf(false)}
    val focus=requester?:remember{FocusRequester()}
    val windowFocus=LocalWindowInfo.current.isWindowFocused
    val latestActive by rememberUpdatedState(active)
    LaunchedEffect(restore?.generation) {
        val target=restore?:return@LaunchedEffect
        if(target.id==id){
            val a=target.range.start.coerceIn(0,text.length);val b=target.range.end.coerceIn(0,text.length)
            val re=TextFieldValue(text,TextRange(a,b));stored=re
            focus.requestFocus();latestActive(WriterSelection(id,re.selection,origin))
        }
    }
    // Rest at full height while typing and when reduced motion is requested;
    // restart the smooth vertical expansion only after the insertion point settles.
    val cursor=focused&&windowFocus&&enabled&&value.selection.collapsed&&value.composition==null
    val animate=ValueAnimator.areAnimatorsEnabled()
    var settled by remember(id){mutableStateOf(false)}
    LaunchedEffect(cursor,value.selection,value.text,value.composition,animate) {
        settled=false
        if(cursor&&animate&&value.composition==null){delay(420);settled=true}
    }
    // Use the framework's infinite-animation policy (important for idle-aware
    // instrumentation) and read animated state in draw only, not composition.
    val pulse=if(cursor&&settled&&animate)rememberInfiniteTransition(label="Writing caret")
        .animateFloat(1f,.21f,infiniteRepeatable(tween(475,easing=FastOutSlowInEasing),RepeatMode.Reverse),label="Caret height")
        else remember { mutableFloatStateOf(1f) }
    BasicTextField(value=value,onValueChange={proposed->
        if(!enabled)return@BasicTextField
        if(!allowBreaks&&onMultiline!=null&&('\n' in proposed.text||'\r' in proposed.text)){
            onMultiline(proposed);return@BasicTextField
        }
        val v=if(allowBreaks)proposed else proposed.copy(text=proposed.text.replace('\n',' ').replace('\r',' '))
        val changed=v.text!=stored.text
        stored=v
        if(changed)onEdit(v.text)
        active(WriterSelection(id,v.selection,origin,v.composition!=null));onTypedSelection(v)
    },enabled=enabled,modifier=modifier.focusRequester(focus).onFocusChanged{
        focused=it.isFocused
        if(it.isFocused)active(WriterSelection(id,value.selection,origin,value.composition!=null))
    }.testTag(id).semantics{contentDescription=accessibility},textStyle=style,
    keyboardOptions=KeyboardOptions(imeAction=if(next!=null)ImeAction.Next else ImeAction.Default),
    keyboardActions=KeyboardActions(onNext={next?.invoke()}),
    // Native IME owns marked/composing text; never draw a second caret there.
    cursorBrush=SolidColor(if(value.composition!=null)accent else Color.Unspecified),visualTransformation=visual,onTextLayout={result=it},
    decorationBox={inner->
        Box(contentAlignment=Alignment.TopStart){
            if(value.text.isEmpty())Text(hint,style=style.copy(color=ink,fontStyle=if(id=="editor-title")style.fontStyle else FontStyle.Italic))
            Box(Modifier.fillMaxWidth().drawWithContent {
                val layout=result
                if(layout!=null&&layout.layoutInput.text.text==value.text)for(g in styled.gutters){
                    val l=layout.getLineForOffset(g.start);val top=layout.getLineTop(l);val bottom=layout.getLineBottom(l)
                    val inset=style.fontSize.toPx()*.5f
                    val rtl=layout.getParagraphDirection(g.start)==androidx.compose.ui.text.style.ResolvedTextDirection.Rtl
                    val x=if(rtl)size.width-inset else inset
                    when(g.kind){
                        "quote" -> drawLine(accent,Offset(x,top+1.dp.toPx()),Offset(x,bottom-1.dp.toPx()),2.dp.toPx())
                        "bullet" -> drawCircle(accent,2.dp.toPx(),Offset(x,(top+bottom)/2))
                        "numbered" -> drawIntoCanvas { c ->
                            val p=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{color=android.graphics.Color.argb((accent.alpha*255).toInt(),(accent.red*255).toInt(),(accent.green*255).toInt(),(accent.blue*255).toInt());textSize=style.fontSize.toPx()*.88f;textAlign=if(rtl)android.graphics.Paint.Align.RIGHT else android.graphics.Paint.Align.LEFT}
                            c.nativeCanvas.drawText(g.ordinal.toString()+".",if(rtl)size.width else 0f,layout.getLineBaseline(l),p)
                        }
                    }
                }
                drawContent()
                if(cursor&&layout!=null&&layout.layoutInput.text.text==value.text){
                    val rect=layout.getCursorRect(value.selection.end.coerceIn(0,value.text.length))
                    val height=maxOf(rect.height*1.14f,style.fontSize.toPx()*1.25f)
                    val h=height*pulse.value;val mid=(rect.top+rect.bottom)/2
                    val stroke=2.dp.toPx();val x=rect.left.coerceIn(stroke/2,maxOf(stroke/2,size.width-stroke/2))
                    drawRoundRect(accent,Offset(x-stroke/2,mid-h/2),Size(stroke,h),androidx.compose.ui.geometry.CornerRadius(stroke/2))
                }
            }){inner()}
        }
    })
}
