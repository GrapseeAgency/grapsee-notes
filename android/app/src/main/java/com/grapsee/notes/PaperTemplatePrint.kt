package com.grapsee.notes

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.*
import java.time.YearMonth

// Paginated documents use the same stable field graph, actual source-row art and
// section taxonomy as the editor, not the seed body's flat preview text.
private const val printSpan=Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
private class PrintBand(val accent:Int,val ruled:Boolean,val tinted:Boolean,val rail:Boolean):LineBackgroundSpan{
    override fun drawBackground(c:Canvas,p:Paint,left:Int,right:Int,top:Int,baseline:Int,bottom:Int,text:CharSequence,start:Int,end:Int,number:Int){
        val old=p.color
        if(tinted){p.color=Color.argb(12,Color.red(accent),Color.green(accent),Color.blue(accent));c.drawRect(left.toFloat(),top.toFloat(),right.toFloat(),bottom.toFloat(),p)}
        if(rail){p.color=accent;c.drawRect(left.toFloat(),top.toFloat(),left+2.5f,bottom.toFloat(),p)}
        if(ruled){p.color=Color.argb(54,Color.red(accent),Color.green(accent),Color.blue(accent));c.drawRect(left.toFloat(),bottom-.8f,right.toFloat(),bottom.toFloat(),p)}
        p.color=old
    }
}
private class PrintColumns(val left:StaticLayout,val right:StaticLayout,val width:Int,val split:Int,val gap:Int,val pad:Int,val accent:Int):ReplacementSpan(){
    val height=maxOf(left.height,right.height)+2*pad
    override fun getSize(p:Paint,text:CharSequence,start:Int,end:Int,fm:Paint.FontMetricsInt?):Int{fm?.let{it.ascent=-height;it.top=-height;it.descent=0;it.bottom=0};return width}
    override fun draw(c:Canvas,text:CharSequence,start:Int,end:Int,x:Float,top:Int,y:Int,bottom:Int,p:Paint){
        val t=y-height;val old=p.color;p.color=Color.argb(16,Color.red(accent),Color.green(accent),Color.blue(accent));c.drawRoundRect(x,t.toFloat(),x+split-gap,y.toFloat(),5f,5f,p);c.drawRoundRect(x+split,t.toFloat(),x+width,y.toFloat(),5f,5f,p);p.color=old
        c.save();try{c.translate(x+pad,t+pad.toFloat());left.draw(c)}finally{c.restore()}
        c.save();try{c.translate(x+split+pad,t+pad.toFloat());right.draw(c)}finally{c.restore()}
    }
}
private fun printedField(f:PaperVisibleTemplateField,runs:List<RichRun>,style:PaperTemplateSectionStyle,accent:Int,pdf:Boolean):SpannableStringBuilder{
    val out=SpannableStringBuilder()
    val hasTask=f.task;val prefix=if(hasTask!=null){if(hasTask.checked)"☑ "else "☐ "}else if(style==PaperTemplateSectionStyle.Timeline&&f.field.kind!="heading")"●  "else ""
    out.append(prefix).append(f.visible)
    val n=out.length
    if(n>0){
        if(f.field.kind=="heading"){out.setSpan(StyleSpan(Typeface.BOLD),0,n,printSpan);out.setSpan(RelativeSizeSpan(1.21f),0,n,printSpan);out.setSpan(ForegroundColorSpan(accent),0,n,printSpan)}
        if(hasTask?.checked==true)out.setSpan(StrikethroughSpan(),prefix.length,n,printSpan)
    }
    val local=f.origin;val until=local+f.visible.length
    for(r in runs){val from=maxOf(local,r.start);val to=minOf(until,r.end);if(to<=from)continue
        val a=prefix.length+from-local;val b=prefix.length+to-local
        val span:Any?=when(r.key){"bold"->StyleSpan(Typeface.BOLD);"italic"->StyleSpan(Typeface.ITALIC);"strike"->StrikethroughSpan();"underline"->UnderlineSpan();"link"->if(validRichLink(r.value))URLSpan(r.value)else null
            "heading"->RelativeSizeSpan(1.45f-(r.value.toIntOrNull()?.coerceIn(1,6)?:1)*.06f);"size"->RelativeSizeSpan((r.value.toFloatOrNull()?:16f)/16f)
            "font"->TypefaceSpan(when(r.value){"mono"->"monospace";"serif"->"serif";"cursive"->"cursive";else->"sans-serif"})
            "code"->TypefaceSpan("monospace");"color"->runCatching{ForegroundColorSpan(Color.parseColor(r.value))}.getOrNull()
            "highlight"->runCatching{BackgroundColorSpan(Color.parseColor(r.value))}.getOrNull();else->null}
        if(span!=null)out.setSpan(span,a,b,printSpan)
    }
    out.append('\n')
    val pane=style in setOf(PaperTemplateSectionStyle.Evidence,PaperTemplateSectionStyle.Book,PaperTemplateSectionStyle.Ledger,PaperTemplateSectionStyle.Comparison,PaperTemplateSectionStyle.Cornell,PaperTemplateSectionStyle.Memory,PaperTemplateSectionStyle.ActionLedger,PaperTemplateSectionStyle.IdeaCards,PaperTemplateSectionStyle.QuestionBlocks)
    val rail=style in setOf(PaperTemplateSectionStyle.DayRail,PaperTemplateSectionStyle.Quote)
    val ruled=style in setOf(PaperTemplateSectionStyle.Metadata,PaperTemplateSectionStyle.Numbered,PaperTemplateSectionStyle.Ruled,PaperTemplateSectionStyle.Goal,PaperTemplateSectionStyle.ResourceLinks,PaperTemplateSectionStyle.Reflection,PaperTemplateSectionStyle.Ledger,PaperTemplateSectionStyle.Timeline,PaperTemplateSectionStyle.ActionLedger)
    if(pane||rail||ruled){out.setSpan(PrintBand(accent,ruled,pane,rail),0,out.length,printSpan);out.setSpan(LeadingMarginSpan.Standard(if(pdf)7 else 12),0,out.length,printSpan)}
    return out
}
internal fun appendPaperStructuredPrint(context:Context,out:SpannableStringBuilder,note:Note,dark:Boolean,pdf:Boolean,
    embedded:(PaperInlineVisual)->Unit,graphic:(PaperTemplateGraphic)->Unit):Boolean{
    val shape=note.templatePresentation?.takeIf{it.layoutAttached}?:return false
    val ranges=shape.fieldRanges(note.body)?:return false
    val catalog=context.assets.open("template-definitions-v1.json").use{strictLocalJsonObject(it.readBytes())}.getJSONArray("definitions")
    val definition=(0 until catalog.length()).asSequence().map{catalog.getJSONObject(it)}.first{it.getString("id")==shape.templateId&&it.getString("definitionSHA")==shape.definitionSHA}
    // The export page is a light paper sheet; use the corresponding accessible print accent.
    val accent=Color.parseColor(definition.getJSONArray("accent").getString(0))
    val ink=Color.rgb(28,25,35);val font=if(pdf)13f else 24f;val width=if(pdf)519 else 884
    if(definition.getString("titleTreatment")=="Caveat genuine editable title"&&note.title.isNotBlank()){
        val face=Typeface.createFromAsset(context.assets,"advanced_fonts/caveat/Caveat-Bold.ttf")
        out.setSpan(object:MetricAffectingSpan(){override fun updateDrawState(p:TextPaint){p.typeface=face};override fun updateMeasureState(p:TextPaint){p.typeface=face}},0,note.title.length,printSpan)
    }
    val by=note.documentVisuals.inline.groupBy{it.anchorKind to it.anchorId};val used=mutableSetOf<String>()
    fun media(k:String,id:String){by[k to id].orEmpty().forEach{used+=it.id;embedded(it)}}
    fun layout(s:CharSequence,w:Int)=StaticLayout.Builder.obtain(s,0,s.length,TextPaint(Paint.ANTI_ALIAS_FLAG).apply{textSize=font;color=ink;typeface=Typeface.create("sans-serif",Typeface.NORMAL)},w).setIncludePad(true).setLineSpacing(2f,1f).build()
    for(g in shape.groups){
        val style=paperTemplateSectionStyle(g.kind);val art=templateGraphic(shape,g,dark)?.takeIf{it.key !in shape.hiddenDefaultMedia}
        if(style==PaperTemplateSectionStyle.Book&&art!=null)graphic(art)
        val fields=g.fields.map{f->val (a,b)=ranges.getValue(f.id);PaperVisibleTemplateField(f,note.body.substring(a,b),a)}
        fun individual(f:PaperVisibleTemplateField){out.append(printedField(f,note.runs,style,accent,pdf));media("field",f.field.id)}
        val head=fields.firstOrNull()?.takeIf{it.field.kind=="heading"}
        head?.let(::individual)
        val body=if(head==null)fields else fields.drop(1)
        val twoCol=style in setOf(PaperTemplateSectionStyle.Comparison,PaperTemplateSectionStyle.Cornell)&&body.size>=2
        var drawn=false
        if(twoCol){
            val left=body.take(1);val right=if(style==PaperTemplateSectionStyle.Cornell)body.drop(1)else body.drop(1).take(1)
            // Text or media too large for one PDF row may reflow, never clip or drop it.
            if((left+right).all{by["field" to it.field.id].isNullOrEmpty()&&it.visible.length<=2500}){
                val split=(width*(if(style==PaperTemplateSectionStyle.Cornell).4f else .5f)).toInt()
                val pad=if(pdf)5 else 9;val gap=pad
                fun compose(items:List<PaperVisibleTemplateField>)=SpannableStringBuilder().apply{items.forEach{append(printedField(it,note.runs,style,accent,pdf))}}
                val row=PrintColumns(layout(compose(left),split-gap-2*pad),layout(compose(right),width-split-2*pad),width,split,gap,pad,accent)
                if(row.height<=(if(pdf)235 else 410)){val a=out.length;out.append("\uFFFC\n");out.setSpan(row,a,a+1,printSpan);drawn=true;body.drop(left.size+right.size).forEach(::individual)}
            }
        }
        if(!drawn)body.forEach(::individual)
        if(style==PaperTemplateSectionStyle.Month)shape.selectedMonth?.let{raw->
            val month=YearMonth.parse(raw);out.append(month.toString()).append('\n')
            val start=out.length;out.append("Mo Tu We Th Fr Sa Su\n")
            paperTemplateCalendarDates(month).chunked(7).forEach{week->week.forEachIndexed{i,date->
                if(i>0)out.append(' ');val a=out.length;out.append(date?.dayOfMonth?.toString()?.padStart(2,' ')?:"  ")
                if(date!=null&&date.toString() in shape.completedDates){out.setSpan(BackgroundColorSpan(accent),a,a+2,printSpan);out.setSpan(ForegroundColorSpan(Color.WHITE),a,a+2,printSpan)}
            };out.append('\n')};out.setSpan(TypefaceSpan("monospace"),start,out.length,printSpan)
            if(shape.completedDates.isNotEmpty())out.append("Completed dates: ").append(shape.completedDates.joinToString(", ")).append('\n')
        }
        if(style==PaperTemplateSectionStyle.Book)out.append(shape.ratings[g.id]?.let{"Rating: $it/5"}?:"Unrated").append('\n')
        if(style!=PaperTemplateSectionStyle.Book&&art!=null)graphic(art)
        media("group",g.id);out.append('\n')
    }
    note.documentVisuals.inline.filter{it.id !in used}.forEach(embedded)
    return true
}
