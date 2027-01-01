package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.net.URI
import java.util.regex.Pattern

/** Ranges are UTF-16, half-open, relative to the stored plain body. */
data class RichRun(val start:Int,val end:Int,val key:String,val value:String)
data class RichCommand(val id:String,val label:String,val category:String,val key:String,val value:String)
data class RichText(val text:String,val runs:List<RichRun>)
data class RichCommandResult(val text:String,val runs:List<RichRun>,val pending:Map<String,String>,val selectionStart:Int,val selectionEnd:Int)
data class RichWritingChange(val text:String,val runs:List<RichRun>,val pending:Map<String,String>,val selectionStart:Int,val selectionEnd:Int,val intercepted:Boolean=false)

private val inlineToggles=setOf("bold","italic","underline","strike","code")
val richParagraphKeys=setOf("heading","align","list","quote","indent","code-block","callout")
private val allKeys=inlineToggles+richParagraphKeys+setOf("font","size","color","highlight","link","lead-word")
private val colorPattern=Regex("^#[0-9A-Fa-f]{6}$")
/** User-entered HTTP(S) links only. Validation is purely local: no DNS,
 * fetch, preview, credentials, or automatic URL opening. */
fun validRichLink(url:String):Boolean{
    if(url.length !in 1..2048||url.any{Character.isISOControl(it)||it.isWhitespace()||Character.isSpaceChar(it)})return false
    return runCatching{
        val uri=URI(url)
        (uri.scheme.equals("http",true)||uri.scheme.equals("https",true))&&!uri.isOpaque&&
            !uri.host.isNullOrBlank()&&uri.rawUserInfo==null&&uri.port in -1..65535
    }.getOrDefault(false)
}
private fun validStyle(key:String,value:String):Boolean=when(key){
    in inlineToggles,"quote","code-block","callout","lead-word"->value=="true"
    "font"->value in setOf("sans","serif","mono","cursive")
    "size"->value.toIntOrNull()?.let{it in 12..40&&it.toString()==value}==true
    "heading"->value.toIntOrNull()?.let{it in 1..6&&it.toString()==value}==true
    "indent"->value.toIntOrNull()?.let{it in 1..4&&it.toString()==value}==true
    "link"->validRichLink(value)
    "align"->value in setOf("left","center","right","justify")
    "list"->value in setOf("bullet","numbered")
    "color","highlight"->colorPattern.matches(value)
    else->false
}

/** 13 named hues with eight distinct real shades. Foreground and highlighting
 * are separate supported operations, not duplicate placeholder command labels. */
private val shades=linkedMapOf(
    "Slate" to "e2e8f0 cbd5e1 94a3b8 64748b 475569 334155 1e293b 0f172a",
    "Red" to "fecaca fca5a5 f87171 ef4444 dc2626 b91c1c 991b1b 7f1d1d",
    "Orange" to "fed7aa fdba74 fb923c f97316 ea580c c2410c 9a3412 7c2d12",
    "Amber" to "fde68a fcd34d fbbf24 f59e0b d97706 b45309 92400e 78350f",
    "Yellow" to "fef08a fde047 facc15 eab308 ca8a04 a16207 854d0e 713f12",
    "Lime" to "d9f99d bef264 a3e635 84cc16 65a30d 4d7c0f 3f6212 365314",
    "Green" to "bbf7d0 86efac 4ade80 22c55e 16a34a 15803d 166534 14532d",
    "Teal" to "99f6e4 5eead4 2dd4bf 14b8a6 0d9488 0f766e 115e59 134e4a",
    "Cyan" to "a5f3fc 67e8f9 22d3ee 06b6d4 0891b2 0e7490 155e75 164e63",
    "Blue" to "bfdbfe 93c5fd 60a5fa 3b82f6 2563eb 1d4ed8 1e40af 1e3a8a",
    "Indigo" to "c7d2fe a5b4fc 818cf8 6366f1 4f46e5 4338ca 3730a3 312e81",
    "Violet" to "ddd6fe c4b5fd a78bfa 8b5cf6 7c3aed 6d28d9 5b21b6 4c1d95",
    "Pink" to "fbcfe8 f9a8d4 f472b6 ec4899 db2777 be185d 9d174d 831843"
)
val richCommands:List<RichCommand> = buildList {
    listOf("bold" to "Bold","italic" to "Italic","underline" to "Underline","strike" to "Strikethrough","code" to "Monospace code")
        .forEach{(id,label)->add(RichCommand(id,label,"Text style",id,"true"))}
    listOf("sans" to "Sans-serif","serif" to "Serif","mono" to "Monospace","cursive" to "Cursive").forEach{(id,label)->add(RichCommand("font-"+id,label,"Font","font",id))}
    (12..40).forEach{add(RichCommand("size-"+it,it.toString()+" pt","Size","size",it.toString()))}
    (1..6).forEach{add(RichCommand("heading-"+it,"Heading "+it,"Paragraph","heading",it.toString()))}
    listOf("left","center","right","justify").forEach{add(RichCommand("align-"+it,"Align "+it,"Paragraph","align",it))}
    add(RichCommand("bullet","Bullet list","Paragraph","list","bullet"))
    add(RichCommand("numbered","Numbered list","Paragraph","list","numbered"))
    add(RichCommand("quote","Quote","Paragraph","quote","true"))
    (1..4).forEach{add(RichCommand("indent-"+it,"Indent level "+it,"Paragraph","indent",it.toString()))}
    add(RichCommand("indent-reset","Reset indentation","Paragraph","indent",""))
    add(RichCommand("code-block","Code block","Paragraph","code-block","true"))
    add(RichCommand("callout","Callout","Paragraph","callout","true"))
    add(RichCommand("lead-word","Opening lead","Text style","lead-word","true"))
    add(RichCommand("clear-formatting","Clear formatting","Text style","clear",""))
    shades.forEach{(hue,values)->values.split(' ').forEachIndexed{i,hex->
        val value="#"+hex.uppercase(Locale.ROOT)
        val name=hue+" "+((i+2)*100)
        add(RichCommand("color-"+hex,name,"Text color","color",value))
        add(RichCommand("highlight-"+hex,name+" highlight","Highlight","highlight",value))
    }}
}
private val commandsById=richCommands.associateBy{it.id}
/** Java 17 and Android's ICU-backed regex both implement extended graphemes
 * with \X. Older Unicode tables predate Indic conjunct GB9c; join the common
 * virama + same-script letter boundary conservatively, without changing text. */
private val extendedGrapheme=Pattern.compile("\\X")
private class GraphemeBoundaries(private val text:String){
    // ASCII is overwhelmingly common and every code unit is a grapheme,
    // except CRLF. Avoid a regex match and array entry per ordinary letter.
    private val points:BooleanArray?=if(text.all{it.code<128}){
        if(!text.contains("\r\n"))null else BooleanArray(text.length+1){true}.apply{
            for(i in 1 until text.length)if(text[i-1]=='\r'&&text[i]=='\n')this[i]=false
        }
    }else BooleanArray(text.length+1).apply{
        this[0]=true;this[text.length]=true
        val matcher=extendedGrapheme.matcher(text)
        while(matcher.find()){
            val edge=matcher.end()
            if(edge==text.length||!indicConjunctBoundary(text,edge))this[edge]=true
        }
    }
    fun contains(index:Int)=index in 0..text.length&&(points==null||points[index])
    fun start(index:Int):Int{
        var x=index.coerceIn(0,text.length);val p=points?:return x;while(!p[x])x--;return x
    }
    fun end(index:Int):Int{
        var x=index.coerceIn(0,text.length);val p=points?:return x;while(!p[x])x++;return x
    }
    fun selection(start:Int,end:Int):Pair<Int,Int>{
        val a=minOf(start,end).coerceIn(0,text.length);val b=maxOf(start,end).coerceIn(0,text.length)
        return if(a==b)this.end(a).let{it to it}else this.start(a) to this.end(b)
    }
}
private val indicViramas=setOf(0x094D,0x09CD,0x0A4D,0x0ACD,0x0B4D,0x0BCD,0x0C4D,0x0CCD,0x0D3B,0x0D3C,0x0D4D,0x0DCA)

private fun indicConjunctBoundary(text:String,edge:Int):Boolean{
    if(edge<=0||edge>=text.length)return false
    val next=Character.codePointAt(text,edge)
    if(!Character.isLetter(next))return false
    var at=edge
    var prior=Character.codePointBefore(text,at)
    if(prior==0x200D){ // joiner after virama; ZWNJ is intentionally not joined
        at-=Character.charCount(prior)
        if(at==0)return false
        prior=Character.codePointBefore(text,at)
    }
    if(prior !in indicViramas)return false
    val before=at-Character.charCount(prior)
    if(before<=0)return false
    val base=Character.codePointBefore(text,before)
    return Character.isLetter(base)&&Character.UnicodeBlock.of(base)==Character.UnicodeBlock.of(next)&&
        Character.UnicodeBlock.of(prior)==Character.UnicodeBlock.of(next)
}

// One keystroke repeatedly queries the same old/new Strings for remapping,
// validation and caret. Two identity-keyed entries avoid re-segmenting the
// whole document, bounded to avoid retaining very large documents.
private class BoundaryCache{
    var firstText:String?=null;var first:GraphemeBoundaries?=null
    var secondText:String?=null;var second:GraphemeBoundaries?=null
}
private val boundaryCache=ThreadLocal.withInitial{BoundaryCache()}
private fun boundaries(text:String):GraphemeBoundaries{
    if(text.length>262144)return GraphemeBoundaries(text)
    val cache=boundaryCache.get()?:BoundaryCache().also{boundaryCache.set(it)}
    if(cache.firstText===text)return cache.first!!
    if(cache.secondText===text){
        val value=cache.second!!
        cache.secondText=cache.firstText;cache.second=cache.first
        cache.firstText=text;cache.first=value
        return value
    }
    val value=GraphemeBoundaries(text)
    cache.secondText=cache.firstText;cache.second=cache.first
    cache.firstText=text;cache.first=value
    return value
}
/** Return a legal native selection without expanding a collapsed caret. */
fun richSelectionBounds(text:String,start:Int,end:Int):Pair<Int,Int> = boundaries(text).selection(start,end)

/** Exact same grapheme rules as the editor, but stream only through the
 * requested display boundary. An ordinary ASCII pair provides a safe local
 * starting boundary (except CR/LF); otherwise start earlier, including all
 * regional-indicator/ZWJ/Indic context. No whole-body boundary array. */
internal fun richExcerptWindowBounds(text:String,start:Int,end:Int):Pair<Int,Int>{
    require(start>=0&&start<end&&end<=text.length)
    var anchor=start
    while(anchor>0){
        val left=text[anchor-1];val right=text[anchor]
        if(left.code<128&&right.code<128&&!(left=='\r'&&right=='\n'))break
        anchor--
    }
    var safeStart=anchor
    val matcher=extendedGrapheme.matcher(text).region(anchor,text.length)
    while(matcher.find()){
        val edge=matcher.end()
        if(edge!=text.length&&indicConjunctBoundary(text,edge))continue
        if(edge<=start)safeStart=edge
        if(edge>=end)return safeStart to edge
    }
    return safeStart to text.length
}

/** Keep an existing durable field's UTF-16 limit without breaking the last
 * grapheme. No ellipsis, normalization or new cap on written notes: the
 * caller supplies its pre-existing field budget. Reuse the editor's actual
 * streaming boundary rules, including complete Indic/ZWJ/RI context. */
internal fun String.takeCompleteGraphemes(maximumUtf16:Int):String {
    require(maximumUtf16>=0)
    if(length<=maximumUtf16)return this
    if(maximumUtf16==0)return ""
    val (clusterStart,clusterEnd)=richExcerptWindowBounds(this,maximumUtf16-1,maximumUtf16)
    return substring(0,if(clusterEnd<=maximumUtf16)maximumUtf16 else clusterStart)
}

/** Stream genuine editor graphemes for the in-app draft desk. No giant
 * boundary array or partial user-visible prefix is needed for a count. */
internal fun String.paperFirstGraphemes(limit:Int):String {
    require(limit>=0);if(limit==0||isEmpty())return ""
    var count=0;val m=extendedGrapheme.matcher(this)
    while(m.find()){
        val end=m.end();if(end!=length&&indicConjunctBoundary(this,end))continue
        if(++count==limit)return if(end==length)this else substring(0,end)
    }
    return this
}
internal fun richGraphemeDeskSummary(text:String,previewLimit:Int):Pair<Int,Int>{
    require(previewLimit>=0)
    var count=0;var previewEnd=0
    val matcher=extendedGrapheme.matcher(text)
    while(matcher.find()){
        val edge=matcher.end()
        if(edge!=text.length&&indicConjunctBoundary(text,edge))continue
        count++
        if(edge<=previewLimit)previewEnd=edge
    }
    return count to previewEnd
}

fun validRichRuns(text:String,runs:List<RichRun>):Boolean {
    if(runs.isEmpty())return true
    if(runs.size>100000)return false
    val bounds=boundaries(text)
    val styles=hashSetOf<Pair<String,String>>()
    val previousEnd=hashMapOf<String,Int>()
    var ordered=true
    for(r in runs){
        if(r.start>=r.end||!bounds.contains(r.start)||!bounds.contains(r.end))return false
        if(styles.add(r.key to r.value)&&!validStyle(r.key,r.value))return false
        if(r.key=="lead-word"&&firstLeadWord(text,r.start,r.end)!=(r.start to r.end))return false
        if((previousEnd[r.key]?:-1)>r.start)ordered=false
        previousEnd[r.key]=r.end
    }
    // Normal editor runs are already sorted. Retain strict support for
    // unsorted legacy/corrupt input by checking grouped order only if needed.
    return ordered||runs.groupBy{it.key}.values.all{values->values.sortedBy{it.start}.zipWithNext().all{(a,b)->a.end<=b.start}}
}
private fun normalize(runs:List<RichRun>):List<RichRun> {
    val result=mutableListOf<RichRun>()
    runs.filter{it.start<it.end}.groupBy{it.key}.toSortedMap().values.forEach{group->
        group.sortedWith(compareBy<RichRun>{it.start}.thenBy{it.end}).forEach{r->
            val last=result.lastOrNull()
            if(last!=null&&last.key==r.key&&last.value==r.value&&last.end==r.start)
                result[result.lastIndex]=last.copy(end=r.end)
            else result.add(r)
        }
    }
    return result.sortedWith(compareBy<RichRun>{it.start}.thenBy{it.end}.thenBy{it.key})
}
private fun normalizeForText(text:String,runs:List<RichRun>):List<RichRun>{
    val boundaries=boundaries(text)
    var result=emptyList<RichRun>()
    runs.forEach{r->result=overlay(result,boundaries.start(r.start),boundaries.end(r.end),r.key,r.value)}
    return result
}
private fun overlay(runs:List<RichRun>,start:Int,end:Int,key:String,value:String?):List<RichRun>{
    if(start>=end)return runs
    val next=mutableListOf<RichRun>()
    runs.forEach{r->
        if(r.key!=key||r.end<=start||r.start>=end)next.add(r)
        else {
            if(r.start<start)next.add(r.copy(end=start))
            if(r.end>end)next.add(r.copy(start=end))
        }
    }
    if(value!=null&&value.isNotEmpty())next.add(RichRun(start,end,key,value))
    return normalize(next)
}
fun richStylesAt(text:String,runs:List<RichRun>,caret:Int):Map<String,String>{
    if(text.isEmpty())return emptyMap()
    val index=if(caret.coerceIn(0,text.length)>0)caret.coerceIn(0,text.length)-1 else 0
    return runs.filter{index>=it.start&&index<it.end}.associate{it.key to it.value}
}
private fun paragraphBounds(text:String,start:Int,end:Int):Pair<Int,Int>{
    val first=text.lastIndexOf('\n',start-1)+1
    // A selection that ends at the next line's beginning excludes that line.
    val last=if(end>start&&end>0&&text[end-1]=='\n')end-1 else end
    val stop=text.indexOf('\n',last).let{if(it<0)text.length else it+1}
    return first to stop
}
private fun paragraphStylesAt(text:String,runs:List<RichRun>,caret:Int):Map<String,String>{
    val (left,right)=paragraphBounds(text,caret,caret)
    return if(left==right)richStylesAt(text,runs,caret).filterKeys{it in richParagraphKeys}
        else runs.filter{it.key in richParagraphKeys&&it.start<right&&it.end>left}.associate{it.key to it.value}
}
/** Locate a real Unicode word, not punctuation, emoji, a raw checklist
 * marker, or a whole paragraph. The selected range chooses its first word. */
private val leadWordPattern=Regex("""[\p{L}\p{N}][\p{L}\p{M}\p{N}\u200C\u200D]*(?:['’][\p{L}\p{M}\p{N}]+)*""")
private fun firstLeadWord(text:String,start:Int,end:Int,checklist:Boolean=false):Pair<Int,Int>?{
    if(text.isEmpty())return null
    val (left,right)=paragraphBounds(text,start,end)
    val searchStart=if(start==end)left else start
    val searchEnd=if(start==end)right else end
    if(searchStart>=searchEnd)return null
    var rowStart=left
    // Checklist structural markers themselves are never eligible; visible
    // prose remains literal and visible task text can have its own lead.
    while(rowStart<right){
        val rowEnd=text.indexOf('\n',rowStart).let{if(it<0)text.length else it}
        val contentOffset=if(checklist){
            val row=text.substring(rowStart,rowEnd)
            checklistTaskTextOffset(row)?:checklistProseOffset(row)
        }else 0
        val contentStart=rowStart+contentOffset
        val lo=maxOf(searchStart,contentStart);val hi=minOf(searchEnd,rowEnd)
        if(lo<hi){
            val match=leadWordPattern.findAll(text,contentStart).takeWhile{it.range.first<rowEnd}.firstOrNull{m->
                m.range.last+1>lo&&m.range.first<hi
            }
            if(match!=null){
                val (a,b)=richSelectionBounds(text,match.range.first,minOf(rowEnd,match.range.last+1))
                if(a<b)return a to b
            }
        }
        if(rowEnd>=right||rowEnd>=text.length)break
        rowStart=rowEnd+1
    }
    return null
}
internal fun hasOpeningLeadWord(text:String,checklist:Boolean):Boolean =
    firstLeadWord(text,0,text.length,checklist)!=null
/** A lead stays on one word after editing; insertion of a space and later
 * ordinary writing must never turn an entire note into a heading. */
private fun constrainLeadWords(text:String,runs:List<RichRun>):List<RichRun>{
    if(runs.none{it.key=="lead-word"})return runs
    val regular=runs.filterNot{it.key=="lead-word"}
    val adjusted=runs.filter{it.key=="lead-word"}.mapNotNull{r->
        firstLeadWord(text,r.start,r.end)?.let{(a,b)->RichRun(a,b,"lead-word","true")}
    }.sortedBy{it.start}
    val leads=mutableListOf<RichRun>()
    adjusted.forEach{run->
        val previous=leads.lastOrNull()
        if(previous!=null&&previous.end>=run.start)leads[leads.lastIndex]=previous.copy(end=maxOf(previous.end,run.end))
        else leads.add(run)
    }
    return normalize(regular+leads)
}
private fun whollyStyled(runs:List<RichRun>,a:Int,b:Int,key:String,value:String):Boolean{
    var cursor=a
    runs.filter{it.key==key&&it.value==value&&it.end>a&&it.start<b}.sortedBy{it.start}.forEach{r->
        if(r.start<=cursor)cursor=maxOf(cursor,r.end)
    }
    return cursor>=b
}

/** Exact native replacement range where it can be proven from both old
 * and new text, otherwise a safe common-prefix/suffix fallback. */
internal data class RichReplacement(val oldStart:Int,val oldEnd:Int,val newEnd:Int)
internal fun resolveRichReplacement(old:String,new:String,editStart:Int?=null,editEnd:Int?=null):RichReplacement{
    if(editStart!=null&&editEnd!=null&&editStart in 0..old.length&&editEnd in editStart..old.length){
        val newEnd=new.length-(old.length-editEnd)
        if(newEnd>=editStart&&new.regionMatches(0,old,0,editStart)&&
            new.regionMatches(newEnd,old,editEnd,old.length-editEnd))
            return RichReplacement(editStart,editEnd,newEnd)
    }
    var start=0;val bound=minOf(old.length,new.length)
    while(start<bound&&old[start]==new[start])start++
    var suffix=0
    while(suffix<old.length-start&&suffix<new.length-start&&old[old.length-1-suffix]==new[new.length-1-suffix])suffix++
    return RichReplacement(start,old.length-suffix,new.length-suffix)
}

/** Remap a real text replacement. Actual native offsets disambiguate edits
 * within repeated text; common prefix/suffix is used only if unprovable. */
fun replaceRichText(old:String,new:String,runs:List<RichRun>,pending:Map<String,String> = emptyMap(),
    editStart:Int?=null,editEnd:Int?=null):RichText{
    if(old==new)return RichText(old,runs)
    if(runs.isEmpty()&&pending.values.none{it.isNotEmpty()})return RichText(new,emptyList())
    return replaceRichTextResolved(old,new,runs,pending,resolveRichReplacement(old,new,editStart,editEnd))
}
private fun replaceRichTextResolved(old:String,new:String,runs:List<RichRun>,pending:Map<String,String>,edit:RichReplacement):RichText{
    if(old==new)return RichText(old,runs)
    if(runs.isEmpty()&&(edit.newEnd==edit.oldStart||pending.values.none{it.isNotEmpty()}))return RichText(new,emptyList())
    val oldBoundaries=boundaries(old);val newBoundaries=boundaries(new)
    var prefix=edit.oldStart
    val rawPrefix=prefix
    while(prefix>0&&(!oldBoundaries.contains(prefix)||!newBoundaries.contains(prefix)))prefix--
    var suffix=old.length-edit.oldEnd
    while(suffix>0&&(!oldBoundaries.contains(old.length-suffix)||!newBoundaries.contains(new.length-suffix)))suffix--
    val oldEnd=old.length-suffix;val newEnd=new.length-suffix;val delta=newEnd-oldEnd
    val remapped=ArrayList<RichRun>(runs.size+pending.size)
    runs.forEach{r->
        if(r.start<prefix)remapped.add(r.copy(end=minOf(r.end,prefix)))
        if(r.end>oldEnd)remapped.add(r.copy(start=maxOf(r.start,oldEnd)+delta,end=r.end+delta))
    }
    if(newEnd>prefix){
        val anchor=if(edit.oldEnd>rawPrefix&&rawPrefix==prefix)(rawPrefix+1).coerceAtMost(old.length)else rawPrefix
        val inherited=richStylesAt(old,runs,anchor).filterKeys{it !in richParagraphKeys}+
            paragraphStylesAt(old,runs,rawPrefix)+pending
        // Prefix and suffix end outside the inserted interval by construction.
        // Add every inherited style once and normalize once, not once per key.
        inherited.forEach{(key,value)->if(value.isNotEmpty()&&validStyle(key,value))remapped.add(RichRun(prefix,newEnd,key,value))}
    }
    val normalized=normalize(remapped)
    return RichText(new,constrainLeadWords(new,normalized))
}

/** Ordinary rich writer block behavior, only for an exact native single-LF
 * insertion or backspace. Never apply to checklist storage, paste or an
 * unproven replacement. Empty list/quote exits preserve the existing text. */
fun replaceRichWritingText(old:String,new:String,runs:List<RichRun>,pending:Map<String,String>,
    editStart:Int?=null,editEnd:Int?=null,newSelectionStart:Int?=null,newSelectionEnd:Int?=null):RichWritingChange{
    val edit=resolveRichReplacement(old,new,editStart,editEnd)
    val proven=editStart!=null&&editEnd!=null&&edit.oldStart==editStart&&edit.oldEnd==editEnd
    val enter=proven&&edit.oldStart==edit.oldEnd&&edit.newEnd==edit.oldStart+1&&new[edit.oldStart]=='\n'
    val backspace=proven&&edit.oldEnd==edit.oldStart+1&&edit.newEnd==edit.oldStart&&old[edit.oldStart]=='\n'
    val keys=listOf("list","quote","callout","indent")
    if(enter||backspace){
        val caret=if(enter)edit.oldStart else edit.oldEnd
        val (left,right)=paragraphBounds(old,caret,caret)
        val block=old.substring(left,right).trimEnd('\n','\r')
        val paragraph=paragraphStylesAt(old,runs,caret)
        val inline=richStylesAt(old,runs,caret)
        val heading=(pending["heading"]?:paragraph["heading"]).orEmpty().isNotEmpty()
        val bold=(pending["bold"]?:inline["bold"])=="true"
        val atEnd=caret==left+block.length
        if(enter&&atEnd&&(heading||bold)){
            val typing=pending+allKeys.associateWith{""}
            val changed=replaceRichTextResolved(old,new,runs,typing,edit)
            var styles=changed.runs
            // If the caret precedes an existing paragraph separator, that
            // shifted separator now belongs to the new plain empty block.
            // Leave all real following paragraph text and styles unchanged.
            val separatorLength=right-caret
            if(separatorLength>0){
                val (a,b)=richSelectionBounds(new,caret+1,caret+1+separatorLength)
                allKeys.forEach{key->styles=overlay(styles,a,b,key,null)}
            }
            val (a,b)=richSelectionBounds(new,newSelectionStart?:edit.newEnd,newSelectionEnd?:edit.newEnd)
            return RichWritingChange(changed.text,styles,typing,a,b)
        }
        val active=keys.mapNotNull{key->
            val explicit=pending[key]
            val stored=paragraphStylesAt(old,runs,caret)[key]
            val v=explicit?:stored
            if(v.isNullOrEmpty())null else key to v
        }.toMap()
        if(active.isNotEmpty()&&block.isEmpty()&&(enter||backspace&&caret==left)){
            var styles=runs
            active.keys.forEach{key->
                styles=overlay(styles,left,right,key,null)
                // A final empty paragraph has no character to hold a run.
                // Clear only the preceding newline's block style so exit
                // remains plain after save/reopen, not just during typing.
                if(left==right&&left>0&&old[left-1]=='\n'){
                    val (a,b)=richSelectionBounds(old,left-1,left)
                    styles=overlay(styles,a,b,key,null)
                }
            }
            val typing=pending+keys.associateWith{""}
            val safe=richSelectionBounds(old,caret,caret).first
            return RichWritingChange(old,styles,typing,safe,safe,true)
        }
        if(enter&&active.isNotEmpty()){
            val typing=pending+active
            val changed=replaceRichTextResolved(old,new,runs,typing,edit)
            val (a,b)=richSelectionBounds(new,newSelectionStart?:edit.newEnd,newSelectionEnd?:edit.newEnd)
            return RichWritingChange(changed.text,changed.runs,typing,a,b)
        }
    }
    val changed=replaceRichTextResolved(old,new,runs,pending,edit)
    val (a,b)=richSelectionBounds(new,newSelectionStart?:edit.newEnd,newSelectionEnd?:edit.newEnd)
    return RichWritingChange(changed.text,changed.runs,pending,a,b)
}

private data class RichCommandTarget(val text:String,val runs:List<RichRun>,val start:Int,val end:Int)
private fun richCommandTarget(text:String,runs:List<RichRun>,start:Int,end:Int,
    slashStart:Int?,slashEnd:Int?,expectedSlash:String?):RichCommandTarget?{
    var body=text;var styles=runs
    val initial=richSelectionBounds(body,start,end)
    var a=initial.first;var b=initial.second
    if(slashStart!=null||slashEnd!=null||expectedSlash!=null){
        if(slashStart==null||slashEnd==null||expectedSlash==null)return null
        val (x,y)=richSelectionBounds(body,slashStart,slashEnd)
        if(x!=slashStart||y!=slashEnd||x==y||body[x]!='/'||body.substring(x,y)!=expectedSlash)return null
        val updated=replaceRichText(body,body.removeRange(x,y),styles,editStart=x,editEnd=y)
        fun map(index:Int)=when{index<=x->index;index>=y->index-(y-x);else->x}
        val normalized=richSelectionBounds(updated.text,map(a),map(b))
        a=normalized.first;b=normalized.second;body=updated.text;styles=updated.runs
    }
    return RichCommandTarget(body,styles,a,b)
}

/** Apply true style changes without ever inserting visible markup. An optional
 * slash token is removed as part of this same transaction. */
fun applyRichCommandCore(text:String,runs:List<RichRun>,pending:Map<String,String>,id:String,start:Int,end:Int,
    slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null,checklist:Boolean=false):RichCommandResult?{
    val command=commandsById[id]?:return null
    val target=richCommandTarget(text,runs,start,end,slashStart,slashEnd,expectedSlash)?:return null
    val body=target.text;var styles=target.runs
    val a=target.start;val b=target.end
    val commandKey=command.key
    var typing=pending.toMutableMap()
    if(commandKey=="lead-word"){
        val range=firstLeadWord(body,a,b,checklist)?:return null
        val (l,r)=range
        val value=if(whollyStyled(styles,l,r,"lead-word","true"))null else "true"
        styles=overlay(styles,l,r,"lead-word",value)
        typing.remove("lead-word")
        return RichCommandResult(body,styles,typing,a,b)
    }
    if(commandKey=="clear"){
        if(a==b){allKeys.forEach{typing[it]=""}}
        else{
            allKeys.forEach{key->
                if(key=="lead-word")styles=styles.filterNot{it.key==key&&it.start<b&&it.end>a}
                else {
                    val (l,r)=if(key in richParagraphKeys)paragraphBounds(body,a,b)else a to b
                    styles=overlay(styles,l,r,key,null)
                }
            }
            typing.clear()
        }
        return RichCommandResult(body,styles,typing,a,b)
    }
    val paragraph=commandKey in richParagraphKeys
    val (l,r)=if(paragraph)paragraphBounds(body,a,b)else a to b
    val toggle=commandKey in inlineToggles||commandKey in setOf("quote","heading","list","code-block","callout")
    if(l==r){
        val current=typing[commandKey]?:richStylesAt(body,styles,a)[commandKey]
        typing[commandKey]=if(toggle&&current==command.value)"" else command.value
    }else{
        val value=if(toggle&&whollyStyled(styles,l,r,commandKey,command.value))null else command.value
        styles=overlay(styles,l,r,commandKey,value)
        typing.remove(commandKey)
    }
    return RichCommandResult(body,styles,typing,a,b)
}
/** A real parameterized link. Selected content stays literal; at a caret
 * insert the validated URL as visible linked text in the same transaction.
 * Removal never deletes text. Slash execution is exact-token atomic. */
fun applyRichLinkCore(text:String,runs:List<RichRun>,pending:Map<String,String>,url:String?,start:Int,end:Int,
    slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):RichCommandResult?{
    if(url!=null&&!validRichLink(url))return null
    val target=richCommandTarget(text,runs,start,end,slashStart,slashEnd,expectedSlash)?:return null
    val a=target.start;val b=target.end
    var styles=target.runs
    val typing=pending.toMutableMap()
    if(url==null){
        if(a!=b)styles=overlay(styles,a,b,"link",null)
        else {
            val active=styles.firstOrNull{it.key=="link"&&a>=it.start&&a<it.end}
                ?:styles.firstOrNull{it.key=="link"&&a==it.end}
            if(active!=null)styles=overlay(styles,active.start,active.end,"link",null)
        }
        typing["link"]=""
        return RichCommandResult(target.text,styles,typing,a,b)
    }
    if(a!=b){
        styles=overlay(styles,a,b,"link",url)
        typing.remove("link")
        return RichCommandResult(target.text,styles,typing,a,b)
    }
    val inserted=target.text.substring(0,a)+url+target.text.substring(a)
    val changed=replaceRichText(target.text,inserted,styles,typing,editStart=a,editEnd=a)
    val (left,right)=richSelectionBounds(inserted,a,a+url.length)
    styles=overlay(changed.runs,left,right,"link",url)
    typing["link"]="" // Further typing does not silently extend the URL.
    val caret=richSelectionBounds(inserted,a+url.length,a+url.length).first
    return RichCommandResult(inserted,styles,typing,caret,caret)
}
fun consumeRichSlashCore(text:String,runs:List<RichRun>,start:Int,end:Int,expectedSlash:String?=null):RichCommandResult?{
    val (a,b)=richSelectionBounds(text,start,end)
    if(expectedSlash==null||a!=start||b!=end||a==b||text[a]!='/'||text.substring(a,b)!=expectedSlash)return null
    val update=replaceRichText(text,text.removeRange(a,b),runs,editStart=a,editEnd=b)
    val caret=richSelectionBounds(update.text,a,a).first
    return RichCommandResult(update.text,update.runs,emptyMap(),caret,caret)
}

internal fun convertRichWritingToChecklist(text:String,runs:List<RichRun>,slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):RichText?{
    val target=richCommandTarget(text,runs,0,0,slashStart,slashEnd,expectedSlash)?:return null
    if(expectedSlash?.contains('\n')==true)return null
    val prose=encodeRichChecklistProse(target.text,target.runs)
    val body=listOf(prose.text,"- [ ] ").filter{it.isNotEmpty()}.joinToString("\n")
    return RichText(body,normalizeForText(body,prose.runs))
}
internal fun insertRichChecklistParagraphAfter(body:String,runs:List<RichRun>,taskLine:Int,
    slashStart:Int?=null,slashEnd:Int?=null,expectedSlash:String?=null):RichCommandResult?{
    if(expectedSlash?.contains('\n')==true)return null
    val beforeRows=body.split('\n')
    if(taskLine !in beforeRows.indices||checklistTask(beforeRows[taskLine])==null)return null
    if(slashStart!=null||slashEnd!=null){
        val rowStart=beforeRows.take(taskLine).sumOf{it.length+1}
        val rowEnd=rowStart+beforeRows[taskLine].length
        if(slashStart==null||slashEnd==null||slashStart !in rowStart until rowEnd||slashEnd !in slashStart+1..rowEnd)return null
    }
    val target=richCommandTarget(body,runs,0,0,slashStart,slashEnd,expectedSlash)?:return null
    val rows=target.text.split('\n')
    if(taskLine !in rows.indices||checklistTask(rows[taskLine])==null)return null
    val start=rows.take(taskLine).sumOf{it.length+1}
    val end=start+rows[taskLine].length
    val task=checklistTask(rows[taskLine])!!
    if(expectedSlash!=null&&!task.checked&&task.text.isBlank()){
        // A slash typed into a freshly materialized empty task is the user's
        // paragraph action, not a reason to retain a phantom task marker.
        val prose=target.text.removeRange(start,end)
        val changed=replaceRichText(target.text,prose,target.runs,allKeys.associateWith{""},editStart=start,editEnd=end)
        return RichCommandResult(changed.text,changed.runs,emptyMap(),start,start)
    }
    val at=if(end<target.text.length)end+1 else end
    val inserted=target.text.substring(0,at)+"\n"+target.text.substring(at)
    val changed=replaceRichText(target.text,inserted,target.runs,allKeys.associateWith{""},editStart=at,editEnd=at)
    val caret=if(end<target.text.length)at else at+1
    return RichCommandResult(changed.text,changed.runs,emptyMap(),caret,caret)
}

/** The checklist introduction/interleaved paragraph is genuine prose.
 * Permit the ordinary writer's Enter semantics on its encoded source, but
 * prove the touched actual task rows are identical before accepting. Only
 * touched paragraphs need parsing; do not scan the entire checklist per key. */
internal fun replaceRichChecklistProseText(old:String,new:String,runs:List<RichRun>,pending:Map<String,String>,
    editStart:Int?=null,editEnd:Int?=null,newSelectionStart:Int?=null,newSelectionEnd:Int?=null):RichWritingChange?{
    val edit=resolveRichReplacement(old,new,editStart,editEnd)
    fun taskRows(text:String,start:Int,end:Int):List<String>{
        val left=text.lastIndexOf('\n',start-1)+1
        val right=text.indexOf('\n',end).let{if(it<0)text.length else it}
        return text.substring(left,right).split('\n').filter{checklistTask(it)!=null}
    }
    // Unchanged prefix/suffix are proven by the existing replacement resolver.
    // Comparing full touched raw task lines rejects marker/content changes,
    // including a missing literal escape that would create a phantom task.
    if(taskRows(old,edit.oldStart,edit.oldEnd)!=taskRows(new,edit.oldStart,edit.newEnd))return null
    val result=replaceRichWritingText(old,new,runs,pending,editStart,editEnd,newSelectionStart,newSelectionEnd)
    // Intercepted exits only modify paragraph style while retaining old text.
    return result
}

/** An actual native task Enter, not insertion of visible Markdown. The
 * raw selection must belong to that task's visible content. Existing suffix
 * text and styles move to the new unchecked task in one transaction. */
internal fun enterRichChecklistTask(body:String,runs:List<RichRun>,taskLine:Int,rawSelectionStart:Int,rawSelectionEnd:Int,
    expectedTaskText:String?=null):RichCommandResult?{
    val plain=allKeys.associateWith{""}
    if(taskLine==-1){
        val trailing=body.substringAfterLast('\n')
        val placeholder=checklistTask(trailing)
        if(placeholder!=null&&!placeholder.checked&&placeholder.text.isBlank()){
            // The native virtual adder can be backed by an existing hidden
            // initial/trailing placeholder. Exit that actual row, not append
            // another blank line while leaving a phantom checkbox.
            val line=body.count{it=='\n'}
            val end=body.length-trailing.length+(checklistTaskTextOffset(trailing)?:return null)+placeholder.text.length
            return enterRichChecklistTask(body,runs,line,end,end,placeholder.text)
        }
        // Virtual adder: an already-existing blank prose row is the proper
        // target, not a duplicate task or duplicate empty line.
        if(body.isEmpty()||checklistTask(trailing)==null&&trailing.isBlank())
            return RichCommandResult(body,runs,emptyMap(),body.length,body.length)
        val next=body+"\n"
        val changed=replaceRichText(body,next,runs,plain,editStart=body.length,editEnd=body.length)
        return RichCommandResult(changed.text,changed.runs,emptyMap(),next.length,next.length)
    }
    val rows=body.split('\n')
    val row=rows.getOrNull(taskLine)?:return null
    val task=checklistTask(row)?:return null
    if(expectedTaskText!=null&&task.text!=expectedTaskText)return null
    val rowStart=rows.take(taskLine).sumOf{it.length+1}
    val contentStart=rowStart+(checklistTaskTextOffset(row)?:return null)
    val contentEnd=contentStart+task.text.length
    val a=minOf(rawSelectionStart,rawSelectionEnd);val b=maxOf(rawSelectionStart,rawSelectionEnd)
    if(a !in contentStart..contentEnd||b !in a..contentEnd)return null
    val (left,right)=richSelectionBounds(body,a,b)
    if(left !in contentStart..contentEnd||right !in left..contentEnd)return null
    if(!task.checked&&task.text.isBlank()){
        // A deliberate empty Enter exits the actual checkbox row to prose.
        // Any literal whitespace survives, but the checkbox marker does not.
        val next=body.replaceRange(rowStart,contentEnd,task.text)
        val changed=replaceRichText(body,next,runs,plain,editStart=rowStart,editEnd=contentEnd)
        val caret=rowStart+task.text.length
        return RichCommandResult(changed.text,changed.runs,emptyMap(),caret,caret)
    }
    val separator="\n- [ ] "
    val next=body.replaceRange(left,right,separator)
    val changed=replaceRichText(body,next,runs,plain,editStart=left,editEnd=right)
    val caret=left+separator.length
    return RichCommandResult(changed.text,changed.runs,emptyMap(),caret,caret)
}

/** Legacy import occurs only inside an actual edit session. New rich text is
 * never parsed as Markdown, even if it literally contains these characters. */
fun importLegacyRich(source:String,checklist:Boolean=false):RichText{
    val output=StringBuilder();val runs=mutableListOf<RichRun>()
    data class Mark(val left:String,val right:String,val key:String)
    val marks=listOf(Mark("**","**","bold"),Mark("<u>","</u>","underline"),Mark("~~","~~","strike"),
        Mark(96.toChar().toString(),96.toChar().toString(),"code"),Mark("*","*","italic"))
    fun inline(value:String,depth:Int=0){
        if(depth>12){output.append(value);return}
        var i=0
        while(i<value.length){
            val mark=marks.firstOrNull{m->value.startsWith(m.left,i)&&value.indexOf(m.right,i+m.left.length)>i+m.left.length}
            if(mark==null){output.append(value[i]);i++;continue}
            val end=value.indexOf(mark.right,i+mark.left.length)
            val start=output.length
            val inner=value.substring(i+mark.left.length,end)
            if(mark.key=="code")output.append(inner)else inline(inner,depth+1)
            if(output.length>start)runs.add(RichRun(start,output.length,mark.key,"true"))
            i=end+mark.right.length
        }
    }
    val rows=source.split('\n')
    rows.forEachIndexed{i,raw->
        val begin=output.length
        val task=checklist&&checklistTask(raw)!=null
        var remaining=raw
        var block:Pair<String,String>?=null
        if(!task){
            val heading=Regex("^(#{1,6}) +").find(raw)
            val quote=Regex("^> +").find(raw)
            val bullet=Regex("^[-*+] +(?!\\[[ xX]\\])").find(raw)
            val number=Regex("^\\d+[.)] +").find(raw)
            when{
                heading!=null->{block="heading" to heading.groupValues[1].length.toString();remaining=raw.substring(heading.range.last+1)}
                quote!=null->{block="quote" to "true";remaining=raw.substring(quote.range.last+1)}
                bullet!=null->{block="list" to "bullet";remaining=raw.substring(bullet.range.last+1)}
                number!=null->{block="list" to "numbered";remaining=raw.substring(number.range.last+1)}
            }
        }
        if(task){
            val prefix=checklistTaskTextOffset(remaining)
            if(prefix!=null){output.append(remaining.substring(0,prefix));inline(remaining.substring(prefix))}
            else inline(remaining)
        }else {
            if(checklist&&checklistLiteralNeedsEscape(remaining))output.append('\\')
            inline(remaining)
        }
        if(i<rows.lastIndex)output.append('\n')
        block?.let{(key,value)->if(output.length>begin)runs.add(RichRun(begin,output.length,key,value))}
    }
    // Nested same-key markup can yield overlapping identical styles; union
    // through overlay instead of storing ambiguous overlapping input ranges.
    var normalized=emptyList<RichRun>()
    val projected=output.toString()
    val boundaries=boundaries(projected)
    runs.forEach{normalized=overlay(normalized,boundaries.start(it.start),boundaries.end(it.end),it.key,it.value)}
    return RichText(projected,normalized)
}

internal fun richRunsJson(runs:List<RichRun>):JSONArray=JSONArray().apply{
    runs.forEach{r->put(JSONObject().put("start",r.start).put("end",r.end).put("key",r.key).put("value",r.value))}
}
internal fun richRunsFromJson(row:JSONObject,key:String="runs"):List<RichRun>{
    if(!row.has(key))return emptyList()
    val array=row.get(key) as? JSONArray?:throw InvalidNotebook()
    return List(array.length()){i->
        val o=array.get(i) as? JSONObject?:throw InvalidNotebook()
        RichRun(o.get("start") as? Int?:throw InvalidNotebook(),o.get("end") as? Int?:throw InvalidNotebook(),
            o.get("key") as? String?:throw InvalidNotebook(),o.get("value") as? String?:throw InvalidNotebook())
    }
}

/** Reorder actual checklist task rows while moving their style runs, not
 * their surrounding prose. Newline positions remain explicit. */
internal fun moveRichChecklistLine(body:String,runs:List<RichRun>,index:Int,direction:Int):RichText{
    val lines=body.split('\n')
    val tasks=lines.indices.filter{checklistTask(lines[it])!=null}
    val p=tasks.indexOf(index)
    val target=if(p<0)null else tasks.getOrNull(p+if(direction<0)-1 else 1)
    return if(target==null)RichText(body,runs)else moveRichChecklistTo(body,runs,index,target)
}
internal fun moveRichChecklistTo(body:String,runs:List<RichRun>,source:Int,target:Int):RichText{
    val lines=body.split('\n')
    val tasks=lines.indices.filter{checklistTask(lines[it])!=null}
    val from=tasks.indexOf(source);val to=tasks.indexOf(target)
    if(from<0||to<0||from==to)return RichText(body,runs)
    val taskOrder=tasks.toMutableList()
    val movedTask=taskOrder.removeAt(from);taskOrder.add(to,movedTask)
    val order=lines.indices.toMutableList()
    tasks.forEachIndexed{i,line->order[line]=taskOrder[i]}
    val oldStarts=mutableListOf<Int>();var at=0
    lines.forEachIndexed{i,line->oldStarts.add(at);at+=line.length+if(i<lines.lastIndex)1 else 0}
    val text=StringBuilder();val moved=mutableListOf<RichRun>()
    order.forEachIndexed{newIndex,oldIndex->
        val l=oldStarts[oldIndex];val r=l+lines[oldIndex].length
        val offset=text.length-l
        text.append(lines[oldIndex])
        if(newIndex<order.lastIndex)text.append('\n')
        runs.forEach{run->
            val a=maxOf(l,run.start);val b=minOf(r,run.end)
            if(a<b)moved.add(run.copy(start=a+offset,end=b+offset))
        }
    }
    return text.toString().let{RichText(it,normalizeForText(it,moved))}
}

/** Encode literal prose inside checklist storage without turning it into
 * an unintended task. Every visible UTF-16 run follows its own line. */
internal fun encodeRichChecklistProse(text:String,runs:List<RichRun>):RichText{
    val lines=text.split('\n');val encoded=StringBuilder();val styles=mutableListOf<RichRun>();var source=0
    lines.forEachIndexed{i,line->
        val end=source+line.length+if(i<lines.lastIndex)1 else 0
        val raw=encodeChecklistProse(line)
        val delta=encoded.length+(raw.length-line.length)-source
        encoded.append(raw)
        if(i<lines.lastIndex)encoded.append('\n')
        runs.forEach{r->val a=maxOf(source,r.start);val b=minOf(end,r.end)
            if(a<b)styles.add(r.copy(start=a+delta,end=b+delta))}
        source=end
    }
    return encoded.toString().let{RichText(it,normalizeForText(it,styles))}
}

/** The editor exposes a combined introduction field. Preserve both its
 * unchanged style spans and all independent task spans when it is replaced. */
internal fun changeRichChecklistIntro(body:String,runs:List<RichRun>,intro:String,pending:Map<String,String>,
    editStart:Int?=null,editEnd:Int?=null):RichText{
    val lines=body.split('\n')
    val prose=StringBuilder();val proseRuns=mutableListOf<RichRun>()
    val tasks=mutableMapOf<Int,Pair<String,List<RichRun>>>()
    val slots=mutableListOf<Int>();val oldProse=mutableListOf<String>()
    var source=0
    lines.forEachIndexed{i,line->
        val end=source+line.length
        val task=checklistTask(line)!=null
        val offset=if(task)0 else checklistProseOffset(line)
        val local=runs.mapNotNull{r->val a=maxOf(source+offset,r.start);val b=minOf(end,r.end)
            if(a<b)r.copy(start=a-source-offset,end=b-source-offset)else null}
        if(task)tasks[i]=line to local
        else {
            val visible=checklistProseText(line)
            if(slots.isNotEmpty())prose.append('\n')
            slots.add(i);oldProse.add(visible)
            val base=prose.length;prose.append(visible)
            local.forEach{proseRuns.add(it.copy(start=it.start+base,end=it.end+base))}
        }
        source=end+if(i<lines.lastIndex)1 else 0
    }
    if(prose.toString()==intro)return RichText(body,runs)
    val changed=replaceRichText(prose.toString(),intro,normalizeForText(prose.toString(),proseRuns),pending,editStart,editEnd)
    val newLines=if(changed.text.isEmpty())emptyList()else changed.text.split('\n')
    val newRows=mutableListOf<Pair<String,List<RichRun>>>()
    var p=0
    newLines.forEachIndexed{i,line->
        val end=p+line.length
        val escaped=encodeRichChecklistProse(line,changed.runs.mapNotNull{r->
            val a=maxOf(p,r.start);val b=minOf(end,r.end)
            if(a<b)r.copy(start=a-p,end=b-p)else null})
        newRows.add(escaped.text to escaped.runs)
        p=end+if(i<newLines.lastIndex)1 else 0
    }
    // Preserve existing mixed task/prose positions. Match unchanged outer
    // prose rows, retain their original slots, and distribute changed rows
    // across the affected slots. Extra rows stay beside the edited prose.
    val assigned=mutableMapOf<Int,MutableList<Pair<String,List<RichRun>>>>()
    fun add(slot:Int,row:Pair<String,List<RichRun>>){assigned.getOrPut(slot){mutableListOf()}.add(row)}
    var prefix=0
    while(prefix<minOf(oldProse.size,newLines.size)&&oldProse[prefix]==newLines[prefix])prefix++
    var suffix=0
    while(suffix<oldProse.size-prefix&&suffix<newLines.size-prefix&&
        oldProse[oldProse.lastIndex-suffix]==newLines[newLines.lastIndex-suffix])suffix++
    for(i in 0 until prefix)add(slots[i],newRows[i])
    val oldMiddle=oldProse.size-prefix-suffix
    val newMiddle=newRows.size-prefix-suffix
    for(i in 0 until newMiddle){
        val slot=if(oldMiddle>0)slots[prefix+minOf(i,oldMiddle-1)]
            else if(prefix<slots.size)slots[prefix]else slots.lastOrNull()?:-1
        add(slot,newRows[prefix+i])
    }
    for(i in 0 until suffix)add(slots[oldProse.size-suffix+i],newRows[newRows.size-suffix+i])
    val ordered=mutableListOf<Pair<String,List<RichRun>>>()
    ordered.addAll(assigned[-1].orEmpty())
    lines.indices.forEach{i->tasks[i]?.let{ordered.add(it)};ordered.addAll(assigned[i].orEmpty())}
    val out=StringBuilder();val result=mutableListOf<RichRun>()
    ordered.forEachIndexed{i,(line,local)->
        if(i>0)out.append('\n')
        val base=out.length;out.append(line)
        local.forEach{result.add(it.copy(start=it.start+base,end=it.end+base))}
    }
    return out.toString().let{RichText(it,normalizeForText(it,result))}
}
