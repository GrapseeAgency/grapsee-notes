package com.grapsee.notes

import android.animation.ValueAnimator
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Canvas
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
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
internal data class RestoreWriterSelection(val id:String,val range:TextRange,val generation:Int,val showIme:Boolean=false,val restoreFocus:Boolean=true)
internal data class SlashQuery(val start:Int,val end:Int,val query:String)

/** Recover the *actual* edit from Android's before/after selection and marked
 * range. Only return a range when both unchanged sides prove it. Repeated
 * characters make a raw longest-prefix diff ambiguous, even in simple words. */
/** A structural Return/paste transfers ownership to a different actual
 * native field. Android may repeat onValueChange against the old input
 * connection before the new field focuses. Accept at most one mutation from
 * that turn; a real refocus or an explicitly restored selection starts a
 * new turn so a deliberate later Enter still works. */
internal class NativeStructuralInputGate{
    var awaitingTransfer:Boolean=false; private set
    fun claim(focused:Boolean):Boolean{
        if(!focused||awaitingTransfer)return false
        awaitingTransfer=true;return true
    }
    fun rejected(){awaitingTransfer=false}
    fun newFocus(){awaitingTransfer=false}
}

internal data class NativeWriterEdit(val start:Int,val end:Int)
internal fun nativeWriterEdit(before:TextFieldValue,after:TextFieldValue):NativeWriterEdit?{
    val old=before.text;val new=after.text
    if(old==new)return null
    fun exact(start:Int,end:Int):NativeWriterEdit?{
        if(start !in 0..end||end>old.length)return null
        val newEnd=new.length-(old.length-end)
        if(newEnd<start||newEnd>new.length)return null
        if(!new.regionMatches(0,old,0,start)||!new.regionMatches(newEnd,old,end,old.length-end))return null
        return NativeWriterEdit(start,end)
    }
    val selection=before.selection
    val a=selection.min;val b=selection.max
    before.composition?.let{r->exact(r.min,r.max)?.let{return it}}
    if(!selection.collapsed)exact(a,b)?.let{return it}
    val delta=new.length-old.length
    // For normal typing the new caret is the end of the explicit insertion.
    if(delta>=0&&after.selection.collapsed&&after.selection.end==a+delta)exact(a,b)?.let{return it}
    if(delta<0&&after.selection.collapsed){
        val start=after.selection.end
        // Backspace including a surrogate pair, grapheme or selected word.
        if(start<=a&&a-start==-delta)exact(start,a)?.let{return it}
        // Forward-delete keeps the caret fixed.
        if(start==a)exact(a,a-delta)?.let{return it}
    }
    // IME autocorrection can replace a range ending at the previous caret.
    if(after.selection.collapsed&&after.selection.end-a==delta){
        var left=a.coerceAtMost(new.length)
        while(left>0&&old[left-1]!=new[left-1])left--
        if(left<a)exact(left,b)?.let{return it}
    }
    // The model's safe grapheme-aware diff handles unexposed IME operations.
    return null
}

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

internal val writerCodeBlockColor=Color(0x2979837a)
internal val writerCalloutColor=Color(0x1fB5985C)
private val writerHeadingScales=floatArrayOf(1.8f,1.58f,1.40f,1.28f,1.16f,1.08f)
// Paper stationery uses six closely graduated title levels. This is only
// the default visual scale: explicit per-run sizes and legacy styling remain.
private val paperWriterHeadingScales=floatArrayOf(19f/15.3f,18f/15.3f,17f/15.3f,16.5f/15.3f,16f/15.3f,15.5f/15.3f)
private fun writerHeadingScale(level:Int,paper:Boolean)=(if(paper)paperWriterHeadingScales else writerHeadingScales)[(level-1).coerceIn(0,5)]
private fun writerMarks(attrs:Map<String,String>,size:TextUnit,baseDec:TextDecoration?,linkColor:Color,paperHeadings:Boolean):SpanStyle {
    val linked=attrs["link"]?.let(::validRichLink)==true
    val decs=ArrayList<TextDecoration>(2)
    if(attrs["underline"]=="true"||linked||baseDec?.contains(TextDecoration.Underline)==true)decs+=TextDecoration.Underline
    if(attrs["strike"]=="true"||baseDec?.contains(TextDecoration.LineThrough)==true)decs+=TextDecoration.LineThrough
    val code=attrs["code"]=="true";val codeBlock=attrs["code-block"]=="true"
    val font=when{
        code||codeBlock -> FontFamily.Monospace
        else -> when(attrs["font"]) {
            "serif" -> FontFamily.Serif; "sans" -> FontFamily.SansSerif; "cursive" -> FontFamily.Cursive
            "mono" -> FontFamily.Monospace; else -> null
        }
    }
    val head=attrs["heading"]?.toIntOrNull()?.coerceIn(1,6);val lead=attrs["lead-word"]=="true"
    val headingSize=head?.let{size.value*writerHeadingScale(it,paperHeadings)}
    val fs=attrs["size"]?.toFloatOrNull()?.takeIf{it in 8f..128f}?.sp
        ?:if(lead)maxOf(size.value*1.55f,headingSize?:0f).sp else headingSize?.sp?:TextUnit.Unspecified
    return SpanStyle(color=attrs["color"]?.let(::writerSpanColor)?:if(linked)linkColor else Color.Unspecified,
        background=attrs["highlight"]?.let(::writerSpanColor)?:if(code)Color(0x3679837a)else Color.Unspecified,
        fontFamily=font, fontSize=fs,
        fontWeight=if(attrs["bold"]=="true"||head!=null||lead) FontWeight.Bold else null,
        fontStyle=if(attrs["italic"]=="true")FontStyle.Italic else null,
        textDecoration=if(decs.isEmpty())null else TextDecoration.combine(decs))
}

/** Contiguous numbering resumes its parent's counter after nested levels,
 * while plain paragraphs or another list kind break the sequence. */
internal class WriterListCounter{
    private val levels=IntArray(5)
    fun next(kind:String?,rawLevel:Int):Int{
        if(kind!="numbered"){levels.fill(0);return 0}
        val level=rawLevel.coerceIn(0,4)
        for(i in level+1..levels.lastIndex)levels[i]=0
        levels[level]++
        return levels[level]
    }
}
internal data class WriterGutter(val start:Int,val kind:String,val ordinal:Int,val indentLevel:Int=0,val slot:Int=0,val scale:Float=1f)
internal data class WriterBlock(val start:Int,val end:Int,val indentLevel:Int,val indentSp:Float=18f*indentLevel,val kind:String="code")
internal data class StyledWriting(val value:AnnotatedString,val gutters:List<WriterGutter>,val blocks:List<WriterBlock> = emptyList())
/** Compose can't overlap partial ParagraphStyle ranges. Merge per paragraph and
 * sweep inline intervals once, keeping text unchanged even for nested styles. */
internal fun styledWriting(text:String,origin:Int,all:List<RichRun>,size:TextUnit,baseDecoration:TextDecoration?=null,
    linkColor:Color=Color(0xff8c6d36),interactiveLinks:Boolean=false,openLink:((String)->Unit)?=null,availableWidthSp:Float?=null,paperHeadings:Boolean=false):StyledWriting {
    if(text.isEmpty()||all.isEmpty())return StyledWriting(AnnotatedString(text),emptyList())
    val end=origin+text.length
    val runs=all.filter{it.start<end && it.end>origin}.map{it.project(origin,end)}.filter{it.end>it.start}
    if(runs.isEmpty())return StyledWriting(AnnotatedString(text),emptyList())
    // Keep all four indent levels distinct at small widths and large fonts,
    // while reserving nearly half of the measured line for actual writing.
    val maxIndent=(runs.filter{it.key=="indent"}.maxOfOrNull{it.value.toIntOrNull()?:0}?:0)*18f+
        (if(runs.any{it.key=="quote"&&it.value=="true"})size.value*1.75f else 0f)+
        (if(runs.any{it.key=="callout"&&it.value=="true"})size.value*1.75f else 0f)+
        (if(runs.any{it.key=="list"})size.value*1.75f else 0f)+
        (if(runs.any{it.key=="code-block"&&it.value=="true"})10f else 0f)
    val indentScale=if(availableWidthSp!=null&&maxIndent>0f)(availableWidthSp*.52f/maxIndent).coerceIn(.12f,1f)else 1f
    val gutters=ArrayList<WriterGutter>();val blocks=ArrayList<WriterBlock>()
    val doc=buildAnnotatedString{
        append(text)
        val edges=(runs.flatMap{listOf(it.start,it.end)}).distinct().sorted()
        val openAt=runs.groupBy{it.start};val closeAt=runs.groupBy{it.end}
        val active=LinkedHashSet<RichRun>()
        for(i in 0 until edges.lastIndex){
            val pos=edges[i]
            closeAt[pos]?.let(active::removeAll);openAt[pos]?.let(active::addAll)
            if(active.isNotEmpty())addStyle(writerMarks(active.associate{it.key to it.value},size,baseDecoration,linkColor,paperHeadings),pos,edges[i+1])
        }
        val paragraphs=runs.filter{it.key in richParagraphKeys||it.key=="size"||it.key=="lead-word"}.sortedBy{it.start}
        val applicable=ArrayList<RichRun>()
        var pp=0;var start=0;val counter=WriterListCounter()
        var lastCallout=-1;var lastCode=-1
        // Most long notes have sparse styles. A tail of plain paragraphs
        // needs no maps, block geometry or numbering recalculation at all.
        while(start<text.length&&(pp<paragraphs.size||applicable.isNotEmpty())) {
            applicable.removeAll{it.end<=start}
            if(applicable.isEmpty()&&pp>=paragraphs.size)break
            val nl=text.indexOf('\n',start);val next=if(nl<0)text.length else nl+1
            while(pp<paragraphs.size&&paragraphs[pp].start<next)applicable.add(paragraphs[pp++])
            if(applicable.isEmpty()){
                // A plain gap breaks real numbered-list continuity. Jump to
                // the paragraph containing the next style; no invisible
                // metadata is emitted for the intervening plain text.
                counter.next(null,0)
                if(pp>=paragraphs.size)break
                start=maxOf(next,text.lastIndexOf('\n',paragraphs[pp].start-1)+1)
                continue
            }
            val attrs=applicable.associate{it.key to it.value}
            val list=attrs["list"]?.takeIf{it=="bullet"||it=="numbered"};val quote=attrs["quote"]=="true";val callout=attrs["callout"]=="true"
            val slots=(if(callout)1 else 0)+(if(quote)1 else 0)+(if(list!=null)1 else 0)
            val alignment=when(attrs["align"]){"left"->TextAlign.Left;"center"->TextAlign.Center;"right"->TextAlign.Right;"justify"->TextAlign.Justify;else->TextAlign.Unspecified}
            val tallest=applicable.maxOfOrNull{r->when(r.key){"size"->r.value.toFloatOrNull()?:0f;"lead-word"->size.value*1.55f;"heading"->size.value*writerHeadingScale(r.value.toIntOrNull()?:6,paperHeadings);else->0f}}?:0f
            val level=attrs["indent"]?.toIntOrNull()?.coerceIn(1,4)?:0
            val codeBlock=attrs["code-block"]=="true"
            fun block(kind:String,margin:Float){
                val previousIndex=if(kind=="callout")lastCallout else lastCode
                val previous=blocks.getOrNull(previousIndex)
                if(previous!=null&&previous.end==start&&previous.indentLevel==level&&previous.indentSp==margin)
                    blocks[previousIndex]=previous.copy(end=next)
                else{
                    blocks+=WriterBlock(start,next,level,margin,kind)
                    if(kind=="callout")lastCallout=blocks.lastIndex else lastCode=blocks.lastIndex
                }
            }
            if(callout)block("callout",18f*level*indentScale)
            if(codeBlock)block("code",(18f*level+(if(callout)size.value*1.75f else 0f))*indentScale)
            if(slots>0||level>0||codeBlock||alignment!=TextAlign.Unspecified||tallest>size.value){
                val offset=(18f*level+size.value*1.75f*slots+(if(codeBlock)10f else 0f))*indentScale
                val indent=if(offset>0f)TextIndent(offset.sp,offset.sp)else null
                val lineHeight=if(codeBlock||callout)(maxOf(size.value,tallest)*1.35f).sp else if(tallest>size.value)(tallest*1.30f).sp else TextUnit.Unspecified
                addStyle(ParagraphStyle(textAlign=alignment,textIndent=indent,lineHeight=lineHeight),start,next)
            }
            val number=counter.next(list,level)
            if(callout)gutters+=WriterGutter(start,"callout",0,level,0,indentScale)
            if(quote)gutters+=WriterGutter(start,"quote",0,level,if(callout)1 else 0,indentScale)
            if(list!=null)gutters+=WriterGutter(start,list,number,level,(if(callout)1 else 0)+(if(quote)1 else 0),indentScale)
            start=next
        }
        for(link in runs.filter{it.key=="link"&&validRichLink(it.value)}){
            // Editor annotations are informative metadata only. Detail can
            // opt into the real native explicit-tap URL interaction.
            addStringAnnotation("rich-link",link.value,link.start,link.end)
            if(interactiveLinks){
                val listener=openLink?.let{launch->LinkInteractionListener{target->
                    val url=(target as? LinkAnnotation.Url)?.url
                    if(url!=null&&validRichLink(url))launch(url)
                }}
                addLink(LinkAnnotation.Url(link.value,TextLinkStyles(style=SpanStyle(textDecoration=TextDecoration.Underline)),listener),link.start,link.end)
            }
        }
    }
    return StyledWriting(doc,gutters,blocks)
}

@OptIn(ExperimentalFoundationApi::class)
@Composable internal fun WriterField(
    id:String,text:String,origin:Int=0,runs:List<RichRun> = emptyList(),style:TextStyle,
    hint:String,ink:Color,accent:Color,enabled:Boolean=true,modifier:Modifier=Modifier,
    active:(WriterSelection)->Unit={},onEdit:(TextFieldValue,TextFieldValue)->TextFieldValue?,onTypedSelection:(TextFieldValue,TextFieldValue)->Unit={_,_->},
    restore:RestoreWriterSelection?=null,requester:FocusRequester?=null,
    next:(()->Unit)?=null,accessibility:String=hint,allowBreaks:Boolean=true,
    onMultiline:((TextFieldValue,TextFieldValue)->Boolean)?=null,revealCaret:Boolean=false,onLayoutMeasured:((TextLayoutResult)->Unit)?=null,styleOrigin:Int=origin,hintItalic:Boolean=true,cursorHeightScale:Float=1f,
) {
    var stored by remember(id){mutableStateOf(TextFieldValue(text))}
    var measuredWidth by remember(id){mutableIntStateOf(0)}
    val density=LocalDensity.current
    val widthSp=if(measuredWidth>0)with(density){measuredWidth.toSp().value}else null
    val value=if(stored.text==text)stored else TextFieldValue(text,TextRange(stored.selection.start.coerceIn(0,text.length),stored.selection.end.coerceIn(0,text.length)))
    val paperHeadings=LocalGrapseePaper.current
    val styled=remember(text,styleOrigin,runs,style.fontSize,style.textDecoration,accent,widthSp,paperHeadings){
        styledWriting(text,styleOrigin,runs,style.fontSize,style.textDecoration,linkColor=accent,availableWidthSp=widthSp,paperHeadings=paperHeadings)
    }
    val orderedBlocks=remember(styled.blocks){styled.blocks.sortedBy{if(it.kind=="callout")0 else 1}}
    val calloutBorders=remember(orderedBlocks){orderedBlocks.filter{it.kind=="callout"}}
    val numbered=remember(styled.gutters){styled.gutters.any{it.kind=="numbered"}}
    val numberPaint=if(numbered)remember(accent){
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{
            color=android.graphics.Color.argb((accent.alpha*255).toInt(),(accent.red*255).toInt(),(accent.green*255).toInt(),(accent.blue*255).toInt())
        }
    }else null
    val visual=remember(styled){VisualTransformation{ source->
        // Decoration is identity mapped, so Gboard composition and Android
        // selection/copy use exactly the characters written by the user.
        TransformedText(if(source.text==styled.value.text)styled.value else source,OffsetMapping.Identity)
    }}
    var result by remember(id){mutableStateOf<TextLayoutResult?>(null)}
    var focused by remember(id){mutableStateOf(false)}
    val structuralTurn=remember(id){NativeStructuralInputGate()}
    val focus=requester?:remember{FocusRequester()}
    val keyboard=LocalSoftwareKeyboardController.current
    val windowFocus=LocalWindowInfo.current.isWindowFocused
    val latestActive by rememberUpdatedState(active)
    var appliedGeneration by remember(id){mutableIntStateOf(-1)}
    var inputGeneration by remember(id){mutableIntStateOf(0)}
    SideEffect {
        if(stored.text!=value.text){
            stored=value
            // Reconcile a live caret after undo/redo or external field
            // mutation, but do not clear an explicit pending style mid-restore.
            if(focused&&(restore?.id!=id||restore.generation==appliedGeneration))
                latestActive(WriterSelection(id,value.selection,origin,value.composition!=null))
        }
    }
    val latestRestore by rememberUpdatedState(restore)
    val latestEnabled by rememberUpdatedState(enabled)
    LaunchedEffect(restore?.generation,enabled) {
        val target=restore?:return@LaunchedEffect
        if(target.id!=id||!enabled||appliedGeneration==target.generation)return@LaunchedEffect
        // Let a contextual dialog/focus transfer finish before restoring the
        // exact real text selection. Cancellation/Save invalidates this request.
        withFrameNanos{}
        if(latestRestore?.generation!=target.generation||!latestEnabled)return@LaunchedEffect
        val a=target.range.start.coerceIn(0,text.length);val b=target.range.end.coerceIn(0,text.length)
        val re=TextFieldValue(text,TextRange(a,b));stored=re;appliedGeneration=target.generation
        if(target.restoreFocus){
            structuralTurn.newFocus()
            focus.requestFocus()
        }
        latestActive(WriterSelection(id,re.selection,origin))
        if(target.restoreFocus&&target.showIme){
            withFrameNanos{}
            if(latestRestore?.generation==target.generation&&latestEnabled&&focused)keyboard?.show()
        }
    }
    // Rest at full height while typing and when reduced motion is requested;
    // restart the smooth vertical expansion only after the insertion point settles.
    val cursor=focused&&windowFocus&&enabled&&value.selection.collapsed&&value.composition==null
    val animate=ValueAnimator.areAnimatorsEnabled()
    // Reset synchronously with the same edit/selection recomposition. Even
    // rapid new typing never gets one stale frame from the old small pulse.
    var settled by remember(id,cursor,value.selection,value.text,value.composition,animate,inputGeneration,appliedGeneration){mutableStateOf(false)}
    LaunchedEffect(cursor,value.selection,value.text,value.composition,animate,inputGeneration,appliedGeneration) {
        if(cursor&&animate&&value.composition==null){delay(450);settled=true}
    }
    // Use the framework's infinite-animation policy (important for idle-aware
    // instrumentation) and read animated state in draw only, not composition.
    val pulse=if(cursor&&settled&&animate)rememberInfiniteTransition(label="Writing caret")
        .animateFloat(1f,.22f,infiniteRepeatable(tween(675,easing=CubicBezierEasing(.42f,0f,.58f,1f)),RepeatMode.Reverse),label="Caret height")
        else remember { mutableFloatStateOf(1f) }
    val reveal=remember{BringIntoViewRequester()}
    LaunchedEffect(revealCaret,focused,value.selection,reveal){
        if(revealCaret&&focused){
            // The command menu is now measured outside the scrolling writing
            // viewport. Ask its parent to reveal the real cursor, not an
            // estimated document row, after the smaller layout is settled.
            delay(60)
            result?.let{layout->
                if(layout.layoutInput.text.text==value.text)
                    reveal.bringIntoView(layout.getCursorRect(value.selection.end.coerceIn(0,value.text.length)))
            }
        }
    }
    // Native IME/Compose selection stays real. Use the effective Paper note
    // accent for its handle/highlight; legacy inherits its original theme.
    val inheritedSelectionColors=LocalTextSelectionColors.current
    val selectionColors=remember(paperHeadings,accent,inheritedSelectionColors){
        if(paperHeadings)TextSelectionColors(accent,accent.copy(alpha=.30f))else inheritedSelectionColors
    }
    CompositionLocalProvider(LocalTextSelectionColors provides selectionColors){
    BasicTextField(value=value,onValueChange={proposed->
        if(!enabled)return@BasicTextField
        val hasBreaks=!allowBreaks&&('\n' in proposed.text||'\r' in proposed.text)
        if(onMultiline!=null){
            if(structuralTurn.awaitingTransfer)return@BasicTextField
            if(hasBreaks){
                if(!structuralTurn.claim(focused))return@BasicTextField
                // A rejected/stale model transaction must not lock the real
                // active field. Accepted structural edits own the new target.
                if(!onMultiline(stored,proposed))structuralTurn.rejected()
                return@BasicTextField
            }
        }
        val v=if(!hasBreaks)proposed else proposed.copy(text=proposed.text.replace('\n',' ').replace('\r',' '))
        val prior=stored
        val textChanged=v.text!=prior.text
        val realInput=textChanged||v.selection!=prior.selection||v.composition!=prior.composition
        // A semantic native Enter/Backspace may exit an empty block without
        // inserting/deleting a visible LF. Respect the returned authoritative
        // TextFieldValue immediately, before the IME receives another edit.
        val accepted=if(textChanged)onEdit(prior,v)?:v else v
        // Normal text/selection/composition changes already reset the pulse
        // via its value keys. Only an absorbed semantic edit needs a separate
        // generation, avoiding redundant state writes on each keystroke.
        if(realInput&&accepted!==v&&accepted==prior)inputGeneration++
        stored=accepted
        active(WriterSelection(id,accepted.selection,origin,accepted.composition!=null));onTypedSelection(prior,accepted)
    },enabled=enabled,modifier=modifier.onSizeChanged{if(measuredWidth!=it.width)measuredWidth=it.width}.focusRequester(focus).onFocusChanged{
        if(it.isFocused&&!focused)structuralTurn.newFocus()
        focused=it.isFocused
        if(it.isFocused)active(WriterSelection(id,value.selection,origin,value.composition!=null))
    }.testTag(id).semantics{
        contentDescription=accessibility
        val caret=value.selection.end.coerceIn(0,value.text.length)
        if(styled.blocks.isNotEmpty()){
            val kinds=styled.blocks.asSequence().filter{caret>=it.start&&(caret<it.end||caret==value.text.length&&caret==it.end)}.map{it.kind}.distinct().toList()
            if(kinds.isNotEmpty())stateDescription=kinds.joinToString(", "){if(it=="callout")"Callout" else "Code block"}
        }
    },textStyle=style,
    keyboardOptions=KeyboardOptions(imeAction=if(next!=null)ImeAction.Next else ImeAction.Default),
    keyboardActions=KeyboardActions(onNext={next?.invoke()}),
    // Native IME owns marked/composing text; never draw a second caret there.
    cursorBrush=SolidColor(if(value.composition!=null)accent else Color.Unspecified),visualTransformation=visual,onTextLayout={result=it;onLayoutMeasured?.invoke(it)},
    decorationBox={inner->
        Box(contentAlignment=Alignment.TopStart){
            if(value.text.isEmpty())Text(hint,style=style.copy(color=ink,fontStyle=if(id=="editor-title"||!hintItalic)style.fontStyle else FontStyle.Italic))
            Box(Modifier.fillMaxWidth().bringIntoViewRequester(reveal)){
              Box(Modifier.fillMaxWidth().drawBehind {
                val layout=result
                if(layout!=null&&layout.layoutInput.text.text==value.text){
                    // Outer callout material and its hairline remain distinct
                    // even if the same block also contains a real code region.
                    fun material(block:WriterBlock,border:Boolean=false){
                        val first=layout.getLineForOffset(block.start)
                        val last=layout.getLineForOffset((block.end-1).coerceAtLeast(block.start))
                        val top=layout.getLineTop(first);val bottom=layout.getLineBottom(last)
                        val rtl=layout.getParagraphDirection(block.start)==androidx.compose.ui.text.style.ResolvedTextDirection.Rtl
                        val margin=block.indentSp.sp.toPx().coerceAtMost(size.width*.65f)
                        val region=Size((size.width-margin).coerceAtLeast(0f),(bottom-top).coerceAtLeast(0f))
                        val offset=Offset(if(rtl)0f else margin,top)
                        val radius=androidx.compose.ui.geometry.CornerRadius(6.dp.toPx())
                        if(border)drawRoundRect(accent.copy(alpha=.52f),offset,region,radius,style=Stroke(1.dp.toPx()))
                        else drawRoundRect(if(block.kind=="callout")writerCalloutColor else writerCodeBlockColor,offset,region,radius)
                    }
                    orderedBlocks.forEach{material(it)}
                    calloutBorders.forEach{material(it,true)}
                    for(g in styled.gutters){
                    val l=layout.getLineForOffset(g.start);val top=layout.getLineTop(l);val bottom=layout.getLineBottom(l)
                    val indent=(18.sp.toPx()*g.indentLevel+style.fontSize.toPx()*1.75f*g.slot)*g.scale
                    val inset=style.fontSize.toPx()*.5f*g.scale
                    val rtl=layout.getParagraphDirection(g.start)==androidx.compose.ui.text.style.ResolvedTextDirection.Rtl
                    val x=if(rtl)size.width-indent-inset else indent+inset
                    when(g.kind){
                        "callout" -> {
                            // A small real vector lightbulb, purely decorative:
                            // never insert a glyph or marker in the user's text.
                            val cy=(top+bottom)/2
                            val r=(style.fontSize.toPx()*.37f*g.scale).coerceAtLeast(3.dp.toPx())
                            val bulb=Path().apply{
                                moveTo(x-r*.44f,cy+r*.38f)
                                quadraticTo(x-r*.45f,cy+r*.08f,x-r*.78f,cy-r*.18f)
                                cubicTo(x-r*1.22f,cy-r*1.12f,x+r*1.22f,cy-r*1.12f,x+r*.78f,cy-r*.18f)
                                quadraticTo(x+r*.45f,cy+r*.08f,x+r*.44f,cy+r*.38f)
                                close()
                            }
                            drawPath(bulb,accent,style=Stroke(1.25.dp.toPx()))
                            drawLine(accent,Offset(x-r*.35f,cy+r*.57f),Offset(x+r*.35f,cy+r*.57f),1.25.dp.toPx())
                            drawLine(accent,Offset(x-r*.22f,cy+r*.78f),Offset(x+r*.22f,cy+r*.78f),1.1.dp.toPx())
                        }
                        "quote" -> {
                            val end=value.text.indexOf('\n',g.start).let{if(it<0)value.text.length else it}
                            val endLine=layout.getLineForOffset((end-1).coerceAtLeast(g.start))
                            drawLine(accent,Offset(x,top+1.dp.toPx()),Offset(x,layout.getLineBottom(endLine)-1.dp.toPx()),2.dp.toPx())
                        }
                        "bullet" -> drawCircle(accent,2.dp.toPx(),Offset(x,(top+bottom)/2))
                        "numbered" -> drawIntoCanvas { c ->
                            val paint=numberPaint?:return@drawIntoCanvas
                            paint.textSize=style.fontSize.toPx()*.88f*g.scale.coerceAtLeast(.60f)
                            paint.textAlign=if(rtl)android.graphics.Paint.Align.RIGHT else android.graphics.Paint.Align.LEFT
                            c.nativeCanvas.drawText(g.ordinal.toString()+".",if(rtl)size.width-indent else indent,layout.getLineBaseline(l),paint)
                        }
                    }
                    }
                }
              }){inner()}
              // Its own graphics layer means each animation frame repaints the
              // small stem only, not long text, paragraph material, list marks
              // or their selection layout. No pointer input is intercepted.
              if(cursor)Canvas(Modifier.matchParentSize().graphicsLayer()){
                  val layout=result
                  if(layout!=null&&layout.layoutInput.text.text==value.text){
                      val rect=layout.getCursorRect(value.selection.end.coerceIn(0,value.text.length))
                      val height=(maxOf(rect.height*1.20f,style.fontSize.toPx()*1.25f)*cursorHeightScale)
                          .coerceAtLeast(style.fontSize.toPx()*1.20f)
                      val h=height*pulse.value;val mid=(rect.top+rect.bottom)/2
                      val stroke=2.dp.toPx();val x=rect.left.coerceIn(stroke/2,maxOf(stroke/2,size.width-stroke/2))
                      drawRoundRect(accent,Offset(x-stroke/2,mid-h/2),Size(stroke,h),androidx.compose.ui.geometry.CornerRadius(stroke/2))
                  }
              }
            }
        }
    })
    }
}
