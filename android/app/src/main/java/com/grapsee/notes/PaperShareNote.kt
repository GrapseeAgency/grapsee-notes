package com.grapsee.notes

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Color as AndroidColor
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.*
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID
import kotlin.math.ceil

internal enum class PaperShareFormat(val label:String,val detail:String,val icon:String,val extension:String,val mime:String){
    PDF("PDF document","Keep the page layout and images","FileText","pdf","application/pdf"),
    Text("Plain text","Simple readable text","FileType","txt","text/plain"),
    Image("PNG image","Image of the note and photos","Image","png","image/png"),
    Markdown("Markdown","Editable markup text","FileCode","md","text/markdown")
}
private fun paperMarkdown(note:Note):String=buildString{
    fun literal(s:String)=s.replace("\\","\\\\").replace("*","\\*").replace("_","\\_").replace("[","\\[").replace("]","\\]").replace("`","\\`")
    if(note.title.isNotBlank())append("# ").append(literal(note.title)).append("\n\n")
    projectReadOnlyRichLines(note.body,note.runs).forEach{line->
        val task=if(note.checklist)checklistTask(line.text)else null
        val visible=task?.text?:if(note.checklist)checklistProseText(line.text)else line.text
        val prefix=if(task!=null)line.text.length-visible.length else if(note.checklist)checklistProseOffset(line.text)else 0
        val from=line.start+prefix;val to=from+visible.length
        val marks=line.runs
        val heading=marks.firstOrNull{it.key=="heading"}?.value?.toIntOrNull()?.coerceIn(1,6)
        val block=marks.firstOrNull{it.key=="list"}?.value
        when{task!=null->append(if(task.checked)"- [x] "else"- [ ] ");heading!=null->append("#".repeat(heading)).append(' ');block=="bullet"->append("- ");block=="numbered"->append("1. ");marks.any{it.key=="quote"}->append("> ")}
        val offsets=(listOf(from,to)+marks.flatMap{listOf(it.start.coerceIn(from,to),it.end.coerceIn(from,to))}).distinct().sorted()
        offsets.zipWithNext().forEach{(a,b)->
            if(a>=b)return@forEach
            val active=marks.filter{it.start<=a&&it.end>=b};val text=literal(visible.substring(a-from,b-from));var value=text
            if(active.any{it.key=="code"})value="`"+text.replace("`","\\`")+"`"
            if(active.any{it.key=="bold"})value="**"+value+"**"
            if(active.any{it.key=="italic"})value="_"+value+"_"
            if(active.any{it.key=="strike"})value="~~"+value+"~~"
            if(active.any{it.key=="underline"})value="<u>"+value+"</u>"
            active.firstOrNull{it.key=="link"&&validRichLink(it.value)}?.let{value="["+value+"]("+it.value.replace(")","%29")+")"}
            append(value)
        };append('\n')
    }
    paperTemplateTypedText(note.templatePresentation).takeIf{it.isNotEmpty()}?.let{append("\n").append(literal(it)).append("\n")}
    paperEmbeddedDisclosure(note).takeIf{it.isNotEmpty()}?.let{append("\n").append(literal(it)).append("\n")}
    paperTemplateImageDisclosure(note).takeIf{it.isNotEmpty()}?.let{append("\n").append(literal(it)).append("\n")}
    if(note.stickers.isNotEmpty()){
        append("\nStickers (artwork not embedded in Markdown; choose PDF or PNG for images):\n")
        note.stickers.forEach{append("- ").append(literal(it.art.title)).append('\n')}
    }
    if(note.attachments.isNotEmpty()){append("\nAttachments (file names only):\n");note.attachments.forEach{append("- ").append(literal(it.name)).append('\n')}}
}
private fun shareCover(context:Context,note:Note,dark:Boolean):Bitmap?{
    if(note.hideCover==true)return null
    // The full original selected source also powers the document banner.
    // A standalone artwork copy remains the complete source, not the crop.
    val chosen=note.paperDocumentCoverChoice()
    if(chosen is PaperDocumentCoverChoice.Embedded){val b=chosen.art.display.bytes();return BitmapFactory.decodeByteArray(b,0,b.size)}
    if(chosen is PaperDocumentCoverChoice.Custom){
        val cover=chosen.cover;val bytes=cover.bytes()
        val bitmap=BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:return null
        if(bitmap.width!=cover.width||bitmap.height!=cover.height){bitmap.recycle();return null}
        return bitmap
    }
    if(chosen!=null)return paperDocumentCoverResource(context,chosen,dark)?.let{decodePaperDocumentResource(context,it)}
    // The previous automatic export cover remains unchanged.
    val resource=when(Math.floorMod(note.id.hashCode(),4)){0->R.drawable.paper_p2;1->R.drawable.paper_p3;2->if(dark)R.drawable.paper_book0d else R.drawable.paper_book0l;else->if(dark)R.drawable.paper_book1d else R.drawable.paper_book1l}
    return BitmapFactory.decodeResource(context.resources,resource,BitmapFactory.Options().apply{inSampleSize=1;inScaled=false})
}
private fun screenExportBody(context:Context,note:Note,dark:Boolean,pdf:Boolean,includeAttachmentList:Boolean=true):SpannableStringBuilder=SpannableStringBuilder().apply{
    if(note.title.isNotBlank()){val a=length;append(note.title+"\n\n");setSpan(StyleSpan(Typeface.BOLD),a,length,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);setSpan(RelativeSizeSpan(1.6f),a,length,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)}
    val shapeForMedia=note.templatePresentation?.takeIf{it.layoutAttached};val ranges=shapeForMedia?.fieldRanges(note.body).orEmpty()
    val slots=note.documentVisuals.inline.groupBy{r->when(r.anchorKind){
        "field"->ranges[r.anchorId]?.second
        "group"->shapeForMedia?.groups?.firstOrNull{it.id==r.anchorId}?.fields?.lastOrNull()?.id?.let{ranges[it]?.second}
        else->null}}
    fun addVisual(r:PaperInlineVisual){val ref=r.visual;val src=ref.display.bytes()
        val options=BitmapFactory.Options().apply{var sample=1;while(maxOf(ref.displayWidth,ref.displayHeight)/sample>800)sample*=2;inSampleSize=sample}
        val bm=BitmapFactory.decodeByteArray(src,0,src.size,options)?:throw IOException("Inline artwork is unavailable.")
        val draw=android.graphics.drawable.BitmapDrawable(context.resources,bm);val w=minOf(if(pdf)285 else 500,ref.displayWidth);val h=(ref.displayHeight.toLong()*w/ref.displayWidth).toInt().coerceAtLeast(1)
        draw.setBounds(0,0,w,h);val i=length;append("\uFFFC");setSpan(ImageSpan(draw),i,length,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);append('\n')
    }
    fun addGraphic(art:PaperTemplateGraphic){
            val drawable=context.getDrawable(art.drawable)?.mutate()?:throw IOException("A template illustration is unavailable.")
            val w=drawable.intrinsicWidth;val h=drawable.intrinsicHeight
            require(w>0&&h>0)
            val max=if(pdf)54 else 100
            drawable.setBounds(0,0,(w.toLong()*max/maxOf(w,h)).toInt().coerceAtLeast(1),(h.toLong()*max/maxOf(w,h)).toInt().coerceAtLeast(1))
            val index=length;append("\uFFFC");setSpan(ImageSpan(drawable),index,length,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);append('\n')
    }
    if(!appendPaperStructuredPrint(context,this,note,dark,pdf,::addVisual,::addGraphic)){
    projectReadOnlyRichLines(note.body,note.runs).forEach{line->
        val task=if(note.checklist)checklistTask(line.text)else null;val visible=task?.text?:if(note.checklist)checklistProseText(line.text)else line.text
        val offset=if(task!=null)line.text.length-visible.length else if(note.checklist)checklistProseOffset(line.text)else 0;val origin=line.start+offset
        if(task!=null)append(if(task.checked)"☑ "else"☐ ")
        else when(line.runs.firstOrNull{it.key=="list"}?.value){"bullet"->append("• "); "numbered"->append("1. ")}
        val start=length;append(visible);val end=length
        if(task?.checked==true&&end>start)setSpan(StrikethroughSpan(),start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        line.runs.forEach{run->
            val a=start+(run.start-origin).coerceIn(0,visible.length);val b=start+(run.end-origin).coerceIn(0,visible.length);if(a>=b)return@forEach
            val span:Any?=when(run.key){"bold"->StyleSpan(Typeface.BOLD);"italic"->StyleSpan(Typeface.ITALIC);"strike"->StrikethroughSpan();"underline","link"->UnderlineSpan();"heading"->RelativeSizeSpan(1.45f-(run.value.toIntOrNull()?.coerceIn(1,6)?:1)*.06f);"size"->RelativeSizeSpan((run.value.toFloatOrNull()?:16f)/16f);"font"->TypefaceSpan(when(run.value){"mono"->"monospace";"serif"->"serif";"cursive"->"cursive";else->"sans-serif"});"color"->runCatching{ForegroundColorSpan(AndroidColor.parseColor(run.value))}.getOrNull();"highlight"->runCatching{BackgroundColorSpan(AndroidColor.parseColor(run.value))}.getOrNull();else->null}
            if(span!=null)setSpan(span,a,b,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        };append('\n');slots[line.start+line.text.length]?.forEach(::addVisual)
    }
    slots[null]?.forEach(::addVisual)
    val shape=note.templatePresentation
    if(shape!=null){
        val typed=paperTemplateTypedText(shape);if(typed.isNotEmpty())append("\n").append(typed).append("\n")
        shape.groups.mapNotNull{templateGraphic(shape,it,dark)}.filter{it.key !in shape.hiddenDefaultMedia}.forEach(::addGraphic)
    }
    }
    if(includeAttachmentList&&note.attachments.isNotEmpty()){append("\nAttachment list (supported images are included below):\n");note.attachments.forEach{append("• ").append(it.name).append('\n')}}
}
/** Same immutable normalized body-width geometry and z order as the native
 * reader/editor. A PDF page clips only its portion of this real sticker space;
 * a PNG renders the full region, without reflowing or flattening note text. */
internal fun drawPaperStickerRegion(c:AndroidCanvas,items:List<NoteStickerPlacement>,bodyWidth:Float,left:Float,top:Float,visibleFrom:Float,visibleTo:Float){
    if(bodyWidth<=0||visibleTo<=visibleFrom)return
    val paint=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG or android.graphics.Paint.FILTER_BITMAP_FLAG)
    items.forEach{placement->
        if(placement.bottom*bodyWidth<=visibleFrom||(placement.centerY-placement.halfExtentY)*bodyWidth>=visibleTo)return@forEach
        val bitmap=try{
            val art=placement.art;val bytes=art.bytes();BitmapFactory.decodeByteArray(bytes,0,bytes.size)?.also{actual->
                if(actual.width!=art.pixelWidth||actual.height!=art.pixelHeight){actual.recycle();throw IOException("Sticker dimensions changed.")}
            }?:throw IOException("Sticker image could not be decoded.")
        }catch(e:Exception){throw IOException("A sticker cannot be rendered. The original note is unchanged.",e)}
        try{
            val w=(placement.width*bodyWidth).toFloat();val h=(placement.height*bodyWidth).toFloat()
            c.save();try{c.translate(left+(placement.centerX*bodyWidth).toFloat(),top+(placement.centerY*bodyWidth).toFloat());c.rotate(placement.rotationDegrees.toFloat());c.drawBitmap(bitmap,null,RectF(-w/2,-h/2,w/2,h/2),paint)}finally{c.restore()}
        }finally{bitmap.recycle()}
    }
}
private fun paperEmbeddedDisclosure(note:Note):String=buildString{
    val v=note.documentVisuals
    v.cover?.let{append("Selected cover: ").append(it.alt).append('\n')};v.paper?.let{append("Writing paper: ").append(it.alt).append('\n')}
    v.inline.forEach{append(if(it.visual.frameCount>1)"Animated GIF: "else"Inline artwork: ").append(it.visual.alt).append('\n')}
}.trimEnd()
internal fun exportPaperNote(context:Context,note:Note,format:PaperShareFormat,includeCover:Boolean,dark:Boolean):File{
    val dir=File(context.filesDir,"editor-media/paper-exports").apply{mkdirs()}
    // Only our explicitly tagged expired export copies, never the real note/media originals.
    val now=System.currentTimeMillis();dir.listFiles()?.filter{it.name.startsWith("paper-export-")&&it.isFile&&now-it.lastModified()>24L*60*60*1000}?.forEach{runCatching{it.delete()}}
    val file=File(dir,"paper-export-"+UUID.randomUUID()+"."+format.extension)
    try{
        if(format==PaperShareFormat.Text||format==PaperShareFormat.Markdown){
            val body=if(format==PaperShareFormat.Markdown)paperMarkdown(note)else listOf(note.title,plainShareNoteBody(note),paperTemplateTypedText(note.templatePresentation),paperTemplateImageDisclosure(note),paperEmbeddedDisclosure(note),paperStickerTextDisclosure(note),note.attachments.takeIf{it.isNotEmpty()}?.joinToString("\n",prefix="Attachments (file names only):\n"){it.name}.orEmpty()).filter{it.isNotBlank()}.joinToString("\n\n")
            FileOutputStream(file).use{out->out.write(body.toByteArray(Charsets.UTF_8));out.fd.sync()};return file
        }
        val width=if(format==PaperShareFormat.PDF)595 else 1000;val margin=if(format==PaperShareFormat.PDF)38 else 58
        val cover=if(includeCover&&note.hideCover!=true)shareCover(context,note,dark)?:throw IOException("The chosen cover is unavailable.")else null
        try{
        val surface=note.documentVisuals.paper?.let{val b=it.display.bytes();BitmapFactory.decodeByteArray(b,0,b.size)?:throw IOException("Writing paper unavailable.")}
        val hasStickers=note.stickers.isNotEmpty();val text=screenExportBody(context,note,dark,format==PaperShareFormat.PDF,includeAttachmentList=!hasStickers);val paint=TextPaint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{color=AndroidColor.rgb(28,25,35);textSize=if(format==PaperShareFormat.PDF)13f else 24f;typeface=Typeface.create("sans-serif",Typeface.NORMAL)}
        val layout=StaticLayout.Builder.obtain(text,0,text.length,paint,width-margin*2).setAlignment(Layout.Alignment.ALIGN_NORMAL).setLineSpacing(4f,1f).setIncludePad(true).build()
        val bodyWidth=width-margin*2
        val stickerHeight=if(hasStickers)ceil(paperStickerRegionHeight(note.stickers)*bodyWidth).toInt()else 0
        val stickerGap=if(hasStickers)if(format==PaperShareFormat.PDF)10 else 18 else 0
        val attachmentList=if(hasStickers&&note.attachments.isNotEmpty())("Attachment list (supported images are included below):\n"+note.attachments.joinToString("\n"){"• "+it.name})else null
        val attachmentLayout=attachmentList?.let{StaticLayout.Builder.obtain(it,0,it.length,paint,bodyWidth).setAlignment(Layout.Alignment.ALIGN_NORMAL).setLineSpacing(4f,1f).setIncludePad(true).build()}
        val attachmentGap=if(attachmentLayout!=null)stickerGap else 0
        val fullTextAndStickers=layout.height+stickerGap+stickerHeight+attachmentGap+(attachmentLayout?.height?:0)
        val selectedBannerHeight=if(cover!=null&&note.paperDocumentCoverChoice()!=null)paperDocumentBannerHeight(bodyWidth)else 0
        val coverHeight=if(cover==null)0 else if(selectedBannerHeight>0)selectedBannerHeight+(if(format==PaperShareFormat.PDF)8 else 16)
            else if(format==PaperShareFormat.PDF)108 else 180
        val images=note.attachments.filter{it.mime.startsWith("image/")}
        fun imageFor(a:NoteAttachment):Bitmap=try{decodePaperLocalImage(context,Uri.parse(a.uri),if(format==PaperShareFormat.PDF)1800 else 1000,3_240_000)}catch(e:Exception){throw IOException("Could not read attached image "+a.name.take(80)+". Restore access or choose a text format.",e)}
        fun imageBounds(bitmap:Bitmap,availableWidth:Int,availableHeight:Int):Pair<Float,Float>{val scale=minOf(availableWidth.toFloat()/bitmap.width,availableHeight.toFloat()/bitmap.height,1f);return bitmap.width*scale to bitmap.height*scale}

        fun drawPaper(c:AndroidCanvas){c.drawColor(AndroidColor.WHITE);surface?.let{im->
            val clip=c.clipBounds;val cbox=paperDocumentCoverCrop(im.width,im.height,clip.width(),clip.height())
            c.drawBitmap(im,null,RectF(clip.left+cbox.left,clip.top+cbox.top,clip.left+cbox.right,clip.top+cbox.bottom),android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG).apply{alpha=46})
        }}
        fun drawCover(c:AndroidCanvas){cover?.let{b->
            val coverPaint=android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)
            if(selectedBannerHeight>0){
                val crop=paperDocumentCoverCrop(b.width,b.height,bodyWidth,selectedBannerHeight)
                c.save()
                try{
                    c.clipRect(margin.toFloat(),margin.toFloat(),(width-margin).toFloat(),(margin+selectedBannerHeight).toFloat())
                    c.drawBitmap(b,null,RectF(margin+crop.left,margin+crop.top,margin+crop.right,margin+crop.bottom),coverPaint)
                }finally{c.restore()}
            }else{
                val factor=minOf((width-margin*2).toFloat()/b.width,(coverHeight-8f)/b.height)
                val w=b.width*factor;val h=b.height*factor;val y=margin+(coverHeight-8f-h)/2
                c.drawBitmap(b,null,RectF((width-w)/2,y,(width+w)/2,y+h),coverPaint)
            }
        }}
        if(format==PaperShareFormat.PDF){
            val height=842;val document=PdfDocument()
            try{
                var line=0;var pageNumber=1
                if(!hasStickers){while(line<layout.lineCount){
                    val start=layout.getLineTop(line);val firstExtra=if(pageNumber==1)coverHeight else 0;val available=height-margin*2-firstExtra
                    var until=line+1;while(until<layout.lineCount&&layout.getLineBottom(until)-start<=available)until++
                    val end=layout.getLineBottom(until-1);val page=document.startPage(PdfDocument.PageInfo.Builder(width,height,pageNumber).create())
                    val c=page.canvas;drawPaper(c);if(pageNumber==1)drawCover(c)
                    c.save();c.clipRect(margin,margin+firstExtra,width-margin,margin+firstExtra+(end-start));c.translate(margin.toFloat(),(margin+firstExtra-start).toFloat());layout.draw(c);c.restore()
                    document.finishPage(page);line=until;pageNumber++
                    if(pageNumber>500)throw IOException("This note is too long for a single PDF export.")
                }}else{
                    var active:PdfDocument.Page?=null;var y=margin
                    fun openPage(){
                        if(pageNumber>500)throw IOException("This note is too long for a single PDF export.")
                        val page=document.startPage(PdfDocument.PageInfo.Builder(width,height,pageNumber).create());active=page
                        drawPaper(page.canvas);y=margin
                        if(pageNumber==1){drawCover(page.canvas);y+=coverHeight}
                        pageNumber++
                    }
                    fun finishPage(){active?.let(document::finishPage);active=null}
                    fun ensurePage(){if(active==null)openPage()}
                    fun nextPage(){finishPage();openPage()}
                    fun writeLayout(segment:StaticLayout){
                        var from=0
                        while(from<segment.lineCount){
                            ensurePage();val start=segment.getLineTop(from)
                            if(y>=height-margin||segment.getLineBottom(from)-start>height-margin-y&&y>margin){nextPage()}
                            var until=from+1
                            while(until<segment.lineCount&&segment.getLineBottom(until)-start<=height-margin-y)until++
                            val bottom=segment.getLineBottom(until-1);val used=(bottom-start).coerceAtMost(height-margin-y)
                            val c=active!!.canvas;c.save();c.clipRect(margin,y,width-margin,y+used);c.translate(margin.toFloat(),(y-start).toFloat());segment.draw(c);c.restore();y+=used;from=until
                            if(from<segment.lineCount)nextPage()
                        }
                    }
                    try{
                    writeLayout(layout);y+=stickerGap
                    var offset=0
                    while(offset<stickerHeight){
                        ensurePage();if(y>=height-margin)nextPage()
                        val amount=minOf(stickerHeight-offset,height-margin-y)
                        val c=active!!.canvas;c.save();c.clipRect(margin,y,width-margin,y+amount)
                        try{drawPaperStickerRegion(c,note.stickers,bodyWidth.toFloat(),margin.toFloat(),(y-offset).toFloat(),offset.toFloat(),(offset+amount).toFloat())}finally{c.restore()}
                        y+=amount;offset+=amount
                        if(offset<stickerHeight)nextPage()
                    }
                    attachmentLayout?.let{y+=attachmentGap;writeLayout(it)}
                    }finally{finishPage()}
                }
                images.forEach{attachment->
                    if(pageNumber>500)throw IOException("This note has too many pages for one PDF.")
                    val image=imageFor(attachment)
                    try{
                        val page=document.startPage(PdfDocument.PageInfo.Builder(width,height,pageNumber++).create())
                        val c=page.canvas;drawPaper(c)
                        val (w,h)=imageBounds(image,width-margin*2,height-margin*2-50)
                        val caption=StaticLayout.Builder.obtain(attachment.name,0,attachment.name.length,paint,width-margin*2).setMaxLines(2).build()
                        c.save();c.translate(margin.toFloat(),margin.toFloat());caption.draw(c);c.restore()
                        c.drawBitmap(image,null,RectF((width-w)/2,margin+46f,(width+w)/2,margin+46f+h),android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
                        document.finishPage(page)
                    }finally{image.recycle()}
                }
                FileOutputStream(file).use{out->document.writeTo(out);out.fd.sync()}
            }finally{document.close()}
        }else{
            // Use actual decoded bounds and exact aspect, cap a single PNG
            // before allocating. Larger notes belong in the paginated PDF.
            val loaded=mutableListOf<Pair<NoteAttachment,Bitmap>>()
            try{
                var height=fullTextAndStickers+margin*2+coverHeight
                images.forEach{attachment->if(height>4096)throw IOException("This note is too tall for one PNG. Choose PDF instead.")
                    val image=imageFor(attachment);loaded+=attachment to image
                    val (_,h)=imageBounds(image,width-margin*2,1400);height+=h.toInt()+72
                }
                require(height in 1..4096&&width.toLong()*height<=4_194_304){"This note is too tall for one PNG. Choose PDF instead."}
                val bm=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888)
                try{
                    val c=AndroidCanvas(bm);drawPaper(c);drawCover(c);c.save();c.translate(margin.toFloat(),(margin+coverHeight).toFloat());layout.draw(c);c.restore()
                    if(hasStickers){
                        val top=(margin+coverHeight+layout.height+stickerGap).toFloat()
                        c.save();c.clipRect(margin.toFloat(),top,(width-margin).toFloat(),top+stickerHeight)
                        try{drawPaperStickerRegion(c,note.stickers,bodyWidth.toFloat(),margin.toFloat(),top,0f,stickerHeight.toFloat())}finally{c.restore()}
                        attachmentLayout?.let{c.save();c.translate(margin.toFloat(),top+stickerHeight+attachmentGap);it.draw(c);c.restore()}
                    }
                    var y=(margin+coverHeight+fullTextAndStickers+18).toFloat()
                    loaded.forEach{(attachment,image)->val caption=StaticLayout.Builder.obtain(attachment.name,0,attachment.name.length,paint,width-margin*2).setMaxLines(2).build();c.save();c.translate(margin.toFloat(),y);caption.draw(c);c.restore();y+=56
                        val (w,h)=imageBounds(image,width-margin*2,1400);c.drawBitmap(image,null,RectF((width-w)/2,y,(width+w)/2,y+h),android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG));y+=h+16
                    }
                    FileOutputStream(file).use{out->if(!bm.compress(Bitmap.CompressFormat.PNG,100,out))throw IOException("PNG export failed.");out.fd.sync()}
                }finally{bm.recycle()}
            }finally{loaded.forEach{it.second.recycle()}}
        }
        return file
        }finally{cover?.recycle()}
    }catch(e:Exception){file.delete();throw e}
}
private fun exportPaperCoverCopy(context:Context,note:Note,dark:Boolean):File{
    val bitmap=shareCover(context,note,dark)?:throw IOException("The chosen cover is unavailable.")
    val dir=File(context.filesDir,"editor-media/paper-exports").apply{mkdirs()};val file=File(dir,"paper-export-cover-"+UUID.randomUUID()+".png")
    try{FileOutputStream(file).use{out->if(!bitmap.compress(Bitmap.CompressFormat.PNG,100,out))throw IOException("The cover could not be shared.");out.fd.sync()};return file}
    catch(e:Exception){file.delete();throw e}finally{bitmap.recycle()}
}
@Composable internal fun PaperShareNotePage(m:NotesModel,id:String,onBack:()->Unit){
    val note=m.notes.firstOrNull{it.id==id};val p=GrapseePaperPalette(notesDarkTheme());val context=LocalContext.current;val scope=rememberCoroutineScope()
    var format by rememberSaveable{mutableIntStateOf(0)};var cover by rememberSaveable{mutableStateOf(true)};var busy by remember{mutableStateOf(false)};var message by remember{mutableStateOf<String?>(null)}
    BackHandler(enabled=busy){}
    val selected=PaperShareFormat.entries[format];val graphical=selected==PaperShareFormat.PDF||selected==PaperShareFormat.Image
    PaperPortraitPage(p,"paper-share-note"){PaperPageHeader(p,"Share note",onBack,backEnabled=!busy)
        if(note==null){PaperText("This note no longer exists.",p,15f,modifier=Modifier.padding(22.dp));return@PaperPortraitPage}
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=22.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Spacer(Modifier.height(22.dp));PaperNoteArt(note,p.dark,p,Modifier.size(116.dp,129.dp),true,respectPreference=false);Spacer(Modifier.height(24.dp));PaperText(note.displayTitle,p,20f,true,maxLines=3);PaperText("Updated "+java.text.DateFormat.getDateInstance().format(java.util.Date(note.updated)),p,13f,color=p.secondary);Spacer(Modifier.height(44.dp))
            PaperText("Share as",p,18f,true,Modifier.fillMaxWidth())
            PaperShareFormat.entries.forEachIndexed{i,f->Row(Modifier.fillMaxWidth().heightIn(min=70.dp).testTag("paper-share-format-$i").semantics{this.selected=format==i}.clickable(enabled=!busy,role=Role.RadioButton){format=i},verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(14.dp)){
                val active=format==i
                Box(Modifier.size(44.dp).clip(RoundedCornerShape(13.dp)).background((if(active)p.action else p.secondary).copy(alpha=34f/255f)),contentAlignment=Alignment.Center){GrapseePaperIcon(f.icon,null,Modifier.size(21.dp),tint=if(active)p.action else p.secondary)}
                Column(Modifier.weight(1f)){PaperText(f.label,p,14.8f,true);PaperText(f.detail,p,12.1f,color=p.secondary)}
                RadioButton(active,onClick=null,enabled=!busy,colors=RadioButtonDefaults.colors(selectedColor=p.action,unselectedColor=p.muted,disabledSelectedColor=p.action.copy(alpha=.45f),disabledUnselectedColor=p.muted.copy(alpha=.45f)))
            };PaperRule(p,Modifier.padding(start=58.dp))}
            Row(Modifier.fillMaxWidth().heightIn(min=62.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){GrapseePaperIcon("BookImage",null,Modifier.size(21.dp),tint=p.text);PaperText("Include cover",p,14.8f,modifier=Modifier.weight(1f));PaperFolderPinSwitch(p,cover&&note.hideCover!=true,!busy&&note.hideCover!=true,tag="paper-share-include-cover"){cover=it}}
            PaperText(if(note.hideCover==true)"This note has no cover. No automatic illustration will be exported."else if(graphical)"Cover artwork, supported text styles and attached images are rendered. Other file types are listed by name; unsupported media is not embedded."else"Text formats share the cover as a separate PNG when selected. Original attachments are listed by name.",p,12f,color=p.secondary)
            if(note.stickers.isNotEmpty())PaperText(if(graphical)"Sticker artwork is rendered in its saved body-width position, size and rotation."else"Sticker names are listed, but their images are not embedded in this text format. Choose PDF or PNG for the artwork.",p,12f,color=p.secondary,maxLines=5)
            message?.let{PaperText(it,p,13f,color=p.destructive,maxLines=5)}
        }
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp).padding(bottom=12.dp)){PaperPrimary(p,if(busy)"Preparing…"else"Share ${selected.label}","paper-share-apply",!busy,"Share"){
            val live=m.notes.firstOrNull{it.id==id};if(live!=note){message="The note changed. Reopen sharing.";return@PaperPrimary};val actualFormat=selected;val include=cover&&note.hideCover!=true
            scope.launch{busy=true;message=null;val files=mutableListOf<File>();try{
                withContext(Dispatchers.IO){files+=exportPaperNote(context,note,actualFormat,include&&graphical,p.dark);if(include&&!graphical)files+=exportPaperCoverCopy(context,note,p.dark)}
                val uris=ArrayList(files.map{FileProvider.getUriForFile(context,context.packageName+".editorfiles",it)})
                val intent=if(uris.size==1)Intent(Intent.ACTION_SEND).setType(actualFormat.mime).putExtra(Intent.EXTRA_STREAM,uris.single())else Intent(Intent.ACTION_SEND_MULTIPLE).setType("*/*").putParcelableArrayListExtra(Intent.EXTRA_STREAM,uris)
                context.startActivity(Intent.createChooser(intent.putExtra(Intent.EXTRA_SUBJECT,note.displayTitle).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),"Share note"))
            }catch(e:Exception){files.forEach{it.delete()};message=e.message?.take(200)?:"Could not prepare this export."}finally{busy=false}}
        }}
    }
}
