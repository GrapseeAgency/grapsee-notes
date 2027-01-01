package com.grapsee.notes
import java.time.*
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.util.Locale

internal data class PaperDeskManual(val label:String="",val value:String="",val detail:String=""){
 fun valid()=listOf(label to 64,value to 200,detail to 120).all{(s,n)->s.length<=n&&s.none{it.isISOControl()}&&s.indices.none{i->val c=s[i];c.isHighSurrogate()&&(i+1==s.length||!s[i+1].isLowSurrogate())||c.isLowSurrogate()&&(i==0||!s[i-1].isHighSurrogate())}}
}
internal fun paperCompanionDesk(row:PaperStyleRow,book:NotebookSnapshot?,cfg:PaperDeskConfig,now:Instant,zone:ZoneId,actualDraftWords:Int?=null,allowExcerpt:Boolean=false,manual:PaperDeskManual?=null):PaperDeskCard?{
 if(PaperAuthoredGeometry.slots(row.id).isEmpty())return null
 val p=row.purpose?.removePrefix("authored-")?:return null
 fun card(h:String,v:String,d:String,a:String,o:String?=null)=PaperDeskCard(h,v,d,PaperDeskAction(a,o))
 val day=now.atZone(zone).toLocalDate()
 if(p=="manual-source"){
   val m=manual?.takeIf{it.valid()};return card(m?.label?.trim()?.ifBlank{row.category}?:row.category,m?.value?.trim()?.ifBlank{"Not set"}?:"Not set",m?.detail?.trim().orEmpty(),"configure-manual")}
 if(p=="civil-today")return card(day.dayOfWeek.getDisplayName(TextStyle.SHORT,Locale.ENGLISH),day.dayOfMonth.toString(),day.month.getDisplayName(TextStyle.FULL,Locale.ENGLISH),"recent-notes")
 if(p=="actual-draft-count")return card("Draft",actualDraftWords?.takeIf{it>=0}?.toString()?:"—","words","draft-desk")
 if(p=="selected-countdown"){val target=cfg.targetDay?:return card("Countdown","Set date","No deadline","configure-countdown");val n=ChronoUnit.DAYS.between(day,target);val u=if(kotlin.math.abs(n)==1L)"day" else "days";return card("Countdown",if(n==0L)"Today" else if(n>0L)"$n $u" else "${-n} $u ago",manual?.takeIf{it.valid()}?.label?.takeIf{it.isNotBlank()}?:target.toString(),"configure-countdown")}
 if(book==null)return card(row.category,"Unavailable","Notebook could not be read","retry")
 val active=book.notes.filter{!it.archived}.sortedWith(compareByDescending<Note>{it.updated}.thenBy{it.id})
 fun safeExcerpt(n:Note?):String=if(n!=null&&allowExcerpt)visibleNoteBody(n).trim().replace(Regex("\\s+")," ").paperFirstGraphemes(200)else if(n!=null)"Content hidden" else "—"
 val pin=if(cfg.noteId!=null)active.firstOrNull{it.id==cfg.noteId} else active.firstOrNull{it.pinned}
 if(p=="pinned-excerpt"||p=="latest-excerpt"||p=="pinned-note"){
   val a=if(p=="latest-excerpt")active.firstOrNull()else pin;val ex=safeExcerpt(a);val words=ex.split(" ");val v=if(p=="pinned-note")ex else words.take(2).joinToString(" ");val d=if(p=="pinned-note")a?.let{Instant.ofEpochMilli(it.updated).atZone(zone).toLocalDate().toString()}?:"Empty" else words.drop(2).joinToString(" ");return card(row.category,v,d,if(a==null && p!="latest-excerpt")"choose-pinned" else if(a==null)"choose-note" else "note",a?.id)}
 if(p=="active-archived-notes")return card("Notebook",active.size.toString(),"${book.notes.size-active.size} archived","all-active-notes")
 if(p=="starred-notes"){val n=active.filter{it.favorite};return card("Starred notes",n.size.toString(),if(n.isEmpty())"Star a note" else safeExcerpt(n.first()),"favorites")}
 if(p=="task-inbox"||p=="task-pinboard"){
   val open=active.filter{it.checklist}.flatMap{n->n.body.split('\n').mapNotNull(::checklistTask).filter{!it.checked}.map{n.id to it.text}}
   if(p=="task-inbox")return card("Inbox",open.size.toString(),"","choose-checklist")
   val lines=open.take(2).map{if(allowExcerpt)it.second else "Content hidden"};return card("Tasks",lines.getOrNull(0)?:"—",lines.getOrNull(1).orEmpty(),if(open.isEmpty())"choose-checklist" else "note",open.firstOrNull()?.first)}
 if(p=="visible-questions"||p=="visible-links"||p=="mean-length"){
   val u=Regex("https?://[^\\s]+",RegexOption.IGNORE_CASE);val q=Regex("[?？]+");val vals=active.map(::visibleNoteBody)
   return when(p){"visible-questions"->card("Questions",vals.sumOf{q.findAll(u.replace(it,"")).count()}.toString(),"in your notes","all-active-notes");"visible-links"->card("Web links",vals.sumOf{u.findAll(it).count()}.toString(),"collected","all-active-notes");else->card("Mean length",if(vals.isEmpty())"0" else kotlin.math.floor(vals.sumOf{val v=it.trim();v.codePointCount(0,v.length).toLong()}.toDouble()/vals.size+0.5).toLong().toString(),"characters","all-active-notes")}
 };return null
}
