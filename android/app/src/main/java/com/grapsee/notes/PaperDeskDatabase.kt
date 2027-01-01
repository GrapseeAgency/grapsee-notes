package com.grapsee.notes

import android.content.Context
import android.database.Cursor
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteCursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.database.sqlite.SQLiteProgram
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

internal data class PaperDeskWrite(val command:String,val args:Map<String,Any?>)
internal data class PaperDeskFrame(val revision:Long,val heading:String,val metric:String,val detail:String,val action:String,val owner:String?,val series:List<Double>)
internal data class PaperDeskRecordRow(val id:String,val values:Map<String,String?>)
internal class PaperDeskStale:Exception("This desk record changed. Refresh before saving.")
/** Local SQLite only. Statements and identifiers come exclusively from the pinned
 * app resource or this closed list; every user's value is individually bound.
 * No native files, tokens, SQL, or local database paths come from an art pack. */
internal class PaperDeskDatabase private constructor(private val app:Context,name:String="grapsee-offline-desk-v1.db"):SQLiteOpenHelper(app,name,null,1){
    companion object{
        const val engineSHA="ae59d4ed3ddfbd08b60629487344243d2b372480c4183d91e998234ac9faf6b4"
        private val fallbackBoot="process-"+UUID.randomUUID().toString()
        @Volatile private var same:PaperDeskDatabase?=null
        internal fun isolated(c:Context,name:String):PaperDeskDatabase{require(name.matches(Regex("desk-proof-[a-z0-9-]{1,66}\\.db")));return PaperDeskDatabase(c.applicationContext,name)}
        fun get(c:Context)=same?:synchronized(this){same?:PaperDeskDatabase(c.applicationContext).also{same=it}}
        private val named=Regex(":[a-zA-Z][a-zA-Z0-9_]*")
        private val dateKeys=setOf("day","due","created","createdDay","doneDay")
    }
    private val engine:JSONObject by lazy{
        val bytes=app.assets.open("desk-records/engine-v1.json").use{it.readBytes()};require(bytes.size<256*1024&&paperAssetSha256(bytes)==engineSHA)
        strictLocalJsonObject(bytes).also{require(it.getString("format")=="grapsee-desk-records"&&it.getInt("version")==1&&it.getJSONObject("faces").length()==40)}
    }
    private val input by lazy{
        val b=app.assets.open("desk-records/input-v1.json").use{it.readBytes()};require(b.size<256*1024&&paperAssetSha256(b)=="ed4e79089a543177c45a7a67cc16365b17117954f39c587d0a938c23c23be08b");strictLocalJsonObject(b)
    }
    init{setWriteAheadLoggingEnabled(true)}
    override fun onConfigure(db:SQLiteDatabase){
        db.setForeignKeyConstraintsEnabled(true)
        db.rawQuery("PRAGMA busy_timeout=4000",null).use{it.moveToFirst()}
        val appId=DatabaseUtils.longForQuery(db,"PRAGMA application_id",null)
        val existing=DatabaseUtils.longForQuery(db,"SELECT count(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name!='android_metadata'",null)
        require(appId==0x47534431L||appId==0L&&existing==0L){"Unrecognized desk file; no changes were made"}
    }
    override fun onCreate(db:SQLiteDatabase){db.execSQL("PRAGMA application_id=1196639281");val ddl=engine.getJSONArray("tables");for(i in 0 until ddl.length())db.execSQL(ddl.getString(i))}
    override fun onUpgrade(db:SQLiteDatabase,oldVersion:Int,newVersion:Int){throw IllegalStateException("Unsupported local desk migration. Existing data was not replaced.")}
    private fun io(){check(Looper.myLooper()!=Looper.getMainLooper()){"Desk storage must not block the editor"}}
    private data class Bound(val sql:String,val vals:List<Any?>)
    private fun bind(sql:String,values:Map<String,Any?>):Bound{
        val list=mutableListOf<Any?>();val q=named.replace(sql){m->val k=m.value.drop(1);require(k in values){"Missing desk parameter: $k"};list+=values[k];"?"}
        return Bound(q,list)
    }
    private fun bound(p:SQLiteProgram,vals:List<Any?>){for((i,v) in vals.withIndex())when(v){
        null->p.bindNull(i+1);is String->p.bindString(i+1,v);is Int->p.bindLong(i+1,v.toLong());is Long->p.bindLong(i+1,v);else->throw IllegalArgumentException("Unsupported local desk value")
    }}
    private fun cursor(db:SQLiteDatabase,q:Bound):Cursor=db.rawQueryWithFactory({_,driver,table,query->bound(query,q.vals);SQLiteCursor(driver,table,query)},q.sql,emptyArray(),"")
    private fun revision(db:SQLiteDatabase)=DatabaseUtils.longForQuery(db,"SELECT revision FROM desk_meta WHERE singleton=1",null)
    fun currentRevision():Long{io();return revision(readableDatabase)}
    private fun nowArgs(at:Instant,zone:ZoneId,allow:Boolean,note:String?):Map<String,Any?>{
        val boot=runCatching{Settings.Global.getInt(app.contentResolver,Settings.Global.BOOT_COUNT)}.getOrNull()
        return mapOf("allow" to if(allow)1 else 0,"day" to at.atZone(zone).toLocalDate().toString(),"at" to at.toEpochMilli(),"mono" to SystemClock.elapsedRealtime(),
            "boot" to (boot?.let{"boot-$it"}?:fallbackBoot),"note" to note)
    }
    fun timerArgs(at:Instant=Instant.now()):Map<String,Any?>{val b=nowArgs(at,ZoneId.systemDefault(),false,null);return b.filterKeys{it in setOf("at","mono","boot")}}
    fun face(id:String,note:String?,allow:Boolean,at:Instant=Instant.now(),zone:ZoneId=ZoneId.systemDefault()):PaperDeskFrame{
        io();val sql=engine.getJSONObject("faces").getString(id);val db=readableDatabase
        db.beginTransactionNonExclusive();try{val rev=revision(db)
            val frame=cursor(db,bind(sql,nowArgs(at,zone,allow,note))).use{c->
                require(c.moveToFirst());fun v(k:String):String?{val i=c.getColumnIndexOrThrow(k);return if(c.isNull(i))null else c.getString(i)}
                val series=v("series")?.split(',')?.filter{it.isNotBlank()}?.map{it.toDouble().also{n->require(n.isFinite())}}?:emptyList()
                val r=PaperDeskFrame(rev,v("heading").orEmpty(),v("metric").orEmpty(),v("detail").orEmpty(),v("action").orEmpty(),v("owner"),series)
                require(!c.moveToNext());r};db.setTransactionSuccessful();return frame
        }finally{db.endTransaction()}
    }
    data class Read(val revision:Long,val rows:List<Map<String,String?>>)
    /** Named reports only; read fields declared by the pinned engine. */
    fun read(id:String,args:Map<String,Any?>):Read{
        io();val reads=engine.getJSONObject("reads");val sql=reads.getString(id)
        val keys=named.findAll(sql).map{it.value.drop(1)}.toSet();require(args.keys==keys)
        if("offset" in keys)require((args["offset"] as? Int)?.let{it in 0..1000000}==true)
        val db=readableDatabase;db.beginTransactionNonExclusive()
        try{val rev=revision(db);val rows=cursor(db,bind(sql,args)).use{c->buildList{
            while(c.moveToNext()){require(size<256);add(c.columnNames.mapIndexed{i,k->k to if(c.isNull(i))null else c.getString(i)}.toMap())}
        }};db.setTransactionSuccessful();return Read(rev,rows)}finally{db.endTransaction()}
    }
    fun readCurrent(id:String,note:String?=null,offset:Int=0,owner:String?=null,tag:String?=null,allow:Boolean=false):Read{
        io();val sql=engine.getJSONObject("reads").getString(id);val values=nowArgs(Instant.now(),ZoneId.systemDefault(),allow,note)+mapOf("offset" to offset,"id" to owner,"tag" to tag)
        val keys=named.findAll(sql).map{it.value.drop(1)}.toSet();return read(id,values.filterKeys{it in keys})
    }
    fun knownNotes():Map<String,String>{io();val all=linkedMapOf<String,String>();readableDatabase.rawQuery("SELECT id,rev FROM note_facts",null).use{c->while(c.moveToNext())all[c.getString(0)]=c.getString(1)};return all}
    fun tasksForNote(id:String):List<Map<String,String?>>{io();return readableDatabase.rawQuery("SELECT id,label,stage,due,created,doneDay,doneAt FROM tasks WHERE note=? ORDER BY id",arrayOf(id)).use{c->buildList{while(c.moveToNext()){add(c.columnNames.mapIndexed{i,k->k to if(c.isNull(i))null else c.getString(i)}.toMap())}}}}
    private fun validate(name:String,args:Map<String,Any?>){
        val fields=input.getJSONObject(name);require(fields.keys().asSequence().toSet()==args.keys)
        for((key,value)in args){val rule=fields.getJSONObject(key)
            if(value==null){require(rule.getBoolean("nullable"));continue}
            if(rule.has("enum")){val a=rule.getJSONArray("enum");require((0 until a.length()).any{a.get(it)==value});continue}
            if(rule.getString("type")=="integer"){require(value is Long||value is Int);val n=(value as Number).toLong();require(n in rule.getLong("min")..rule.getLong("max"));continue}
            require(value is String&&value.length<=8192&&!value.contains('\u0000'))
            require(value.indices.none{i->val c=value[i];c.isHighSurrogate()&&(i+1==value.length||!value[i+1].isLowSurrogate())||c.isLowSurrogate()&&(i==0||!value[i-1].isHighSurrogate())})
            when(rule.getString("type")){
                "text"->require(value.codePointCount(0,value.length) in rule.getInt("minCodepoints")..rule.getInt("maxCodepoints"))
                "identifier"->require(value.none{it.isISOControl()}&&value.toByteArray().size in rule.getInt("minBytes")..rule.getInt("maxBytes"))
                "civilDay"->require(value.length==10&&value.take(4)!="0000"&&LocalDate.parse(value).toString()==value)
                "ianaTimeZone"->require(value.toByteArray().size<=rule.getInt("maxBytes")&&(value=="UTC"||value in ZoneId.getAvailableZoneIds()))
                else->throw IllegalArgumentException("Unsupported desk field")
            }
        }
        if(name=="edit.record"||name=="note.observe")require(args["old"]!=args["rev"])
    }
    fun transact(expected:Long,steps:List<PaperDeskWrite>):Long{
        io();require(steps.isNotEmpty()&&steps.size<=256);require(steps.sumOf{s->s.args.values.sumOf{(it as? String)?.toByteArray()?.size?.toLong()?:8L}}<=1024*1024L);val cmds=engine.getJSONObject("commands");val db=writableDatabase
        db.beginTransactionNonExclusive();try{
            if(revision(db)!=expected)throw PaperDeskStale()
            for(step in steps){val def=cmds.getJSONObject(step.command);val sqlParts=listOfNotNull("sql","probe","onExists").mapNotNull{if(def.has(it))def.getString(it)else null}
                val expectedArgs=sqlParts.flatMap{q->named.findAll(q).map{it.value.drop(1)}.toList()}.toSet();require(step.args.keys==expectedArgs)
                validate(step.command,step.args)
                val existing=def.has("probe")&&cursor(db,bind(def.getString("probe"),step.args)).use{it.moveToFirst()}
                val q=bind(def.getString(if(existing)"onExists"else "sql"),step.args)
                db.execSQL(q.sql,q.vals.toTypedArray())
                val changed=DatabaseUtils.longForQuery(db,"SELECT changes()",null);val wanted=def.getInt("expectedChanges")
                if(wanted>=0&&changed!=wanted.toLong())throw PaperDeskStale()
            }
            db.execSQL("UPDATE desk_meta SET revision=revision+1 WHERE singleton=1 AND revision=?",arrayOf(expected))
            if(DatabaseUtils.longForQuery(db,"SELECT changes()",null)!=1L)throw PaperDeskStale()
            db.setTransactionSuccessful();return expected+1
        }finally{db.endTransaction()}
    }
}
