package com.grapsee.notes
import java.text.Normalizer
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject
/** Immutable source hints; never expands the installed asset set or authorizes a byte read. */
class PaperSearchHints private constructor(internal val rows:Map<String,Row>,internal val aliases:Map<String,Set<String>>){
 data class Row(val sha:String,val category:String,val roles:Set<String>,val terms:List<String>)
 companion object{
  val empty=PaperSearchHints(emptyMap(),emptyMap())
  fun decode(bytes:ByteArray):PaperSearchHints{
   require(bytes.size in 1..(8*1024*1024));val root=strictLocalJsonObject(bytes)
   fun keys(o:JSONObject,vararg s:String){require(o.keys().asSequence().toSet()==s.toSet())}
   fun txt(v:Any,n:Int):String{val s=v as String;require(s.isNotBlank()&&s.length<=n&&s.none{it.isISOControl()});return s}
   fun texts(a:JSONArray,n:Int,len:Int):List<String>{require(a.length() in 1..n);return (0 until a.length()).map{txt(a.get(it),len)}.also{require(it.distinct().size==it.size)}}
   keys(root,"format","version","aliases","entries");require(root.get("format")=="grapsee-paper-search-metadata"&&root.get("version")==1)
   val aliases=HashMap<String,Set<String>>();val a=root.getJSONArray("aliases");require(a.length()<=512)
   for(i in 0 until a.length()){val o=a.getJSONObject(i);keys(o,"query","terms");val k=paperWords(txt(o.get("query"),64)).single();val v=texts(o.getJSONArray("terms"),16,64).map{paperWords(it).single()}.toSet();require(aliases.put(k,v)==null)}
   val rows=HashMap<String,Row>();val entries=root.getJSONArray("entries");require(entries.length()<=32768)
   for(i in 0 until entries.length()){val e=entries.getJSONObject(i);keys(e,"id","sourceSHA256","category","roles","terms")
    val id=txt(e.get("id"),128);val sha=txt(e.get("sourceSHA256"),64);val cat=txt(e.get("category"),64);val rs=texts(e.getJSONArray("roles"),3,8).toSet()
    require(id.matches(Regex("[a-z0-9][a-z0-9:_-]{0,127}"))&&sha.matches(Regex("[0-9a-f]{64}"))&&cat.matches(Regex("[a-z0-9][a-z0-9-]{0,63}"))&&rs.all{it in setOf("sticker","folder","cover","widget","surface")})
    require(rows.put(id,Row(sha,cat,rs,texts(e.getJSONArray("terms"),32,256)))==null)
   };return PaperSearchHints(rows,aliases)
  }
 }
}
internal fun paperWords(value:String):List<String>{
 val src=Normalizer.normalize(value.lowercase(Locale.ROOT),Normalizer.Form.NFD);val w=StringBuilder();val out=ArrayList<String>();var latin=false
 fun flush(){if(w.isNotEmpty()){out.add(Normalizer.normalize(w,Normalizer.Form.NFC));w.setLength(0)};latin=false}
 var i=0;while(i<src.length){val c=src.codePointAt(i);i+=Character.charCount(c);when(Character.getType(c)){
  Character.NON_SPACING_MARK.toInt(),Character.ENCLOSING_MARK.toInt(),Character.COMBINING_SPACING_MARK.toInt()->if(!latin&&w.isNotEmpty())w.appendCodePoint(c)
  else->if(Character.isLetterOrDigit(c)){w.appendCodePoint(c);latin=Character.UnicodeScript.of(c)==Character.UnicodeScript.LATIN}else flush()
 }};flush();return out
}
private fun flip(a:String,b:String):Boolean {
 if(a.length !in 5..32||kotlin.math.abs(a.length-b.length)>1||a.any{it !in 'a'..'z'}||b.any{it !in 'a'..'z'})return false
 if(a.length==b.length){val d=a.indices.filter{a[it]!=b[it]};return d.size==1||(d.size==2&&d[1]==d[0]+1&&a[d[0]]==b[d[1]]&&a[d[1]]==b[d[0]])}
 val s=if(a.length<b.length)a else b;val l=if(a.length<b.length)b else a
 val i=s.indices.firstOrNull{s[it]!=l[it]}?:s.length;return l.regionMatches(i+1,s,i,s.length-i)
}
internal class PaperSearchIndex(items:List<PaperAssetEntry>,private val hints:PaperSearchHints){
 private data class Doc(val e:PaperAssetEntry,val title:List<String>,val t:Set<String>,val m:Set<String>,val c:Set<String>,val p:Set<String>)
 private val docs=items.map{e->val title=paperWords(e.title);val row=hints.rows[e.id]?.takeIf{it.sha==e.sourceSHA256&&it.category==e.category&&it.roles==e.roles};Doc(e,title,title.toSet(),row?.terms?.flatMap(::paperWords)?.toSet().orEmpty(),(paperWords(e.category)+e.roles.flatMap(::paperWords)).toSet(),(paperWords(e.sourceName)+paperWords(e.id)).toSet())}
 fun find(query:String,role:String?,category:String?):List<PaperAssetEntry>{
  if(query.length>256)return emptyList();val words=paperWords(query);if(words.isEmpty()||words.size>32)return emptyList()
  val needle=words.joinToString(" ");val ranked=ArrayList<Pair<Int,Doc>>()
  loop@for(d in docs){if((role!=null&&role !in d.e.roles)||(category!=null&&category!=d.e.category))continue
   var score=if(words==d.title)10000 else if(d.title.joinToString(" ").contains(needle))600 else 0;var typo=false
   for(k in words){val a=hints.aliases[k].orEmpty()
    score+=when {k in d.t->120;k in d.m->90;k in d.c->65;k in d.p->40;a.any{it in d.t}->65;a.any{it in d.m}->55;a.any{it in d.c}->45
      k.codePointCount(0,k.length)>=3&&(d.t.any{it.startsWith(k)}||d.m.any{it.startsWith(k)})->25
      !typo&&(d.t.any{flip(k,it)}||d.m.any{flip(k,it)})->{typo=true;10}
      else->continue@loop}
   };ranked.add(score to d)
  };return ranked.sortedWith(compareByDescending<Pair<Int,Doc>>{it.first}.thenBy{it.second.title.size}.thenBy{it.second.e.id}).map{it.second.e}
 }
}
