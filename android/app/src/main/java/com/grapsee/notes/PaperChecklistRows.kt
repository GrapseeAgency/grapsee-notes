package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** Optional ownership of ordinary checkbox rows. The editor, not a hash of
 * the label or the mutable ordinal, carries each UUID through structural edits. */
data class PaperChecklistRow(val id:String,val createdAt:Long?=null,val createdDay:String?=null,val completedAt:Long?=null,val completedDay:String?=null)
data class PaperChecklistRows(val rows:List<PaperChecklistRow>){
    fun valid(body:String,checklist:Boolean,attached:Boolean=false):Boolean{
        if(!checklist||attached||rows.size !in 1..4096||rows.map{it.id}.toSet().size!=rows.size)return false
        val source=paperCanonicalTasks(body)?:return false
        return source.size==rows.size&&rows.indices.all{i->val r=rows[i]
            runCatching{UUID.fromString(r.id).toString()==r.id}.getOrDefault(false)&&pair(r.createdAt,r.createdDay)&&pair(r.completedAt,r.completedDay)&&
                (source[i].second.checked||r.completedAt==null)}
    }
    fun canonicalSHA():String=paperAssetSha256(buildString{
        append("ordinary-rows-v1\n");for(r in rows)append(listOf(r.id,r.createdAt?.toString()?:"-",r.createdDay?:"-",r.completedAt?.toString()?:"-",r.completedDay?:"-").joinToString("|")).append('\n')
    }.toByteArray(Charsets.UTF_8))
    fun copied(owner:String):PaperChecklistRows=PaperChecklistRows(rows.map{r->
        val bytes=java.security.MessageDigest.getInstance("SHA-256").digest(("ordinary-copy-v1\n"+owner+"\n"+r.id).toByteArray(Charsets.UTF_8))
        bytes[6]=((bytes[6].toInt() and 15) or 128).toByte();bytes[8]=((bytes[8].toInt() and 63) or 128).toByte()
        val b=java.nio.ByteBuffer.wrap(bytes);PaperChecklistRow(UUID(b.long,b.long).toString())
    })
    fun json():JSONObject=JSONObject().put("version",1).put("rows",JSONArray().apply{rows.forEach{r->put(JSONObject().put("id",r.id).apply{
        r.createdAt?.let{put("createdAt",it);put("createdDay",r.createdDay)};r.completedAt?.let{put("completedAt",it);put("completedDay",r.completedDay)}
    })}})
    companion object{
        private fun pair(time:Long?,day:String?)=if(time==null)day==null else time in 0..253402300799999L&&day!=null&&day.length==10&&day.take(4)!="0000"&&runCatching{LocalDate.parse(day).toString()==day}.getOrDefault(false)
        fun read(o:JSONObject,allowed:Boolean,body:String,isList:Boolean,attached:Boolean=false):PaperChecklistRows?{
            if(!o.has("checklistRows"))return null
            require(allowed);val j=o.get("checklistRows") as JSONObject;require(j.get("version")==1&&j.keys().asSequence().toSet()==setOf("version","rows"))
            val a=j.getJSONArray("rows");require(a.length() in 1..4096)
            val x=PaperChecklistRows(List(a.length()){i->val r=a.getJSONObject(i);val keys=r.keys().asSequence().toSet()
                require(keys.all{it in setOf("id","createdAt","createdDay","completedAt","completedDay")}&&r.has("createdAt")==r.has("createdDay")&&r.has("completedAt")==r.has("completedDay"))
                fun text(k:String)=if(r.has(k))r.get(k) as String else null
                fun number(k:String):Long?=if(!r.has(k))null else when(val n=r.get(k)){is Long->n;is Int->n.toLong();else->throw InvalidNotebook()}
                PaperChecklistRow(r.get("id") as String,number("createdAt"),text("createdDay"),number("completedAt"),text("completedDay"))})
            require(x.valid(body,isList,attached));return x
        }
        fun migrate(n:Note):PaperChecklistRows?=if(!n.checklist||n.templatePresentation?.layoutAttached==true)null else fresh(n.body,false)
        fun fresh(body:String,created:Boolean,now:Long=System.currentTimeMillis()):PaperChecklistRows?{
            val tasks=paperCanonicalTasks(body)?.takeIf{it.size in 1..4096}?:return null
            val day=Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).toLocalDate().toString()
            return PaperChecklistRows(tasks.map{PaperChecklistRow(UUID.randomUUID().toString(),now.takeIf{created},day.takeIf{created})})
        }
    }
}
private val common=Regex("""^[ \t]*[-*+] \[([ xX])\][ \t]?(.*)$""")
internal fun paperCanonicalTasks(body:String):List<Pair<Int,DraftTask>>?{
    if('\r' in body)return null
    val result=mutableListOf<Pair<Int,DraftTask>>()
    for((i,line)in body.split('\n').withIndex()){val match=common.matchEntire(line);val actual=checklistTask(line);if((match!=null)!=(actual!=null))return null
        if(match!=null){if(actual==null||actual.checked!=(match.groupValues[1]!=" ")||actual.text!=match.groupValues[2])return null;result+=i to actual}}
    return result
}
/** kind refers to the actual editor operation, target is the physical row in
 * the already-guarded old draft. Arbitrary replacements have no authority. */
internal fun paperRowsEdit(prior:Draft,next:Draft,kind:String,source:Int=-1,target:Int=-1,at:Long=System.currentTimeMillis()):Draft{
    if(!next.checklist||next.templatePresentation?.layoutAttached==true)return next.copy(checklistRows=null)
    val old=paperCanonicalTasks(prior.body)?:return next.copy(checklistRows=null)
    val new=paperCanonicalTasks(next.body)?:return next.copy(checklistRows=null)
    if(new.isEmpty()||new.size>4096)return next.copy(checklistRows=null)
    val oldRows=prior.checklistRows
    if(oldRows==null&&prior.original!=null&&kind=="prose")return next.copy(checklistRows=null)
    val rows=(oldRows?.rows?:old.map{PaperChecklistRow(UUID.randomUUID().toString())}).toMutableList()
    if(oldRows!=null&&!oldRows.valid(prior.body,prior.checklist,prior.templatePresentation?.layoutAttached==true))return next.copy(checklistRows=null)
    val day=Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate().toString()
    fun fresh()=PaperChecklistRow(UUID.randomUUID().toString(),at,day)
    val ix=old.indexOfFirst{it.first==source};val iy=old.indexOfFirst{it.first==target}
    when(kind){
        "convert"->return next.copy(checklistRows=PaperChecklistRows.fresh(next.body,true,at))
        "prose"->{if(old.map{it.second}!=new.map{it.second})return next.copy(checklistRows=null)
            if(prior.body!=next.body){val op=resolveRichReplacement(prior.body,next.body)
                fun touches(text:String,from:Int,to:Int,tasks:List<Pair<Int,DraftTask>>):Boolean{
                    val affected=tasks.map{it.first}.toSet();var pos=0
                    for((ln,raw) in text.split('\n').withIndex()){val end=pos+raw.length
                        if(ln in affected&&(if(from==to)from>pos&&from<end else from<end&&to>pos))return true
                        pos=end+1}
                    return false
                }
                if(touches(prior.body,op.oldStart,op.oldEnd,old)||touches(next.body,op.oldStart,op.newEnd,new))return next.copy(checklistRows=null)
            }}
        "edit"->{if(ix<0||old.size!=new.size||old[ix].second.checked!=new[ix].second.checked||old.indices.any{it!=ix&&old[it].second!=new[it].second})return next.copy(checklistRows=null)
            if(prior.original==null&&oldRows==null&&old[ix].second.text.isBlank()&&new[ix].second.text.isNotBlank())rows[ix]=fresh()}
        "toggle"->{if(ix<0||old.size!=new.size||old[ix].second.copy(checked=!old[ix].second.checked)!=new[ix].second||old.indices.any{it!=ix&&old[it].second!=new[it].second})return next.copy(checklistRows=null)
            rows[ix]=rows[ix].copy(completedAt=if(new[ix].second.checked)at else null,completedDay=if(new[ix].second.checked)day else null)}
        "append"->{if(new.size!=old.size+1||old.map{it.second}!=new.dropLast(1).map{it.second})return next.copy(checklistRows=null);rows+=fresh()}
        "remove"->{if(ix<0||new.size+1!=old.size||old.filterIndexed{i,_->i!=ix}.map{it.second}!=new.map{it.second})return next.copy(checklistRows=null);rows.removeAt(ix)}
        "move"->{if(ix<0||iy<0||new.size!=old.size)return next.copy(checklistRows=null)
            val expected=old.map{it.second}.toMutableList().apply{add(iy,removeAt(ix))}
            if(expected!=new.map{it.second})return next.copy(checklistRows=null);rows.add(iy,rows.removeAt(ix))}
        "enter"->{val i=if(ix<0&&source==-1)old.lastIndex else ix
            if(new.size==old.size+1&&i>=0)rows.add(i+1,fresh())
            else if(new.size==old.size-1&&i>=0)rows.removeAt(i)
            else if(new.size!=old.size)return next.copy(checklistRows=null)}
        else->return next.copy(checklistRows=null)
    }
    return next.copy(checklistRows=PaperChecklistRows(rows.toList()).takeIf{it.valid(next.body,true)})
}
internal fun JSONObject.writeRows(r:PaperChecklistRows?,body:String,checklist:Boolean,attached:Boolean){if(r!=null){require(r.valid(body,checklist,attached));put("checklistRows",r.json())}}
