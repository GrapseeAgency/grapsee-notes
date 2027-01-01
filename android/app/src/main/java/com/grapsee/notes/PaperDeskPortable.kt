package com.grapsee.notes

import android.content.Context
import android.database.Cursor
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

/** A backup is strictly typed user data, never an executable SQLite file, SQL
 * script or foreign schema. Validation first fills an isolated fresh database.
 * Replacing the user's selected desk is an explicit CAS after preview. */
internal class PaperDeskPortable(context:Context){
    private val app=context.applicationContext
    private val spec:JSONObject by lazy{
        val bytes=app.assets.open("desk-records/portable-v1.json").use{it.readBytes()};require(paperAssetSha256(bytes)=="5986b611a9d34c643e0492186200d4c2f563e75339cc2bd4d1e37b4d73ae9f3c");strictLocalJsonObject(bytes)
    }
    private val tables get()=spec.getJSONObject("tables")
    private val order get()=spec.getJSONArray("order").let{a->List(a.length()){a.getString(it)}}
    private fun long(db:SQLiteDatabase,sql:String)=DatabaseUtils.longForQuery(db,sql,null)
    private fun stable(db:SQLiteDatabase)=long(db,"SELECT revision FROM desk_meta WHERE singleton=1")
    fun export(store:PaperDeskDatabase,notes:Map<String,Note>?=null):ByteArray{
        val db=store.readableDatabase;val data=JSONObject();var approx=0L
        db.beginTransactionNonExclusive();try{
            for(t in order){val def=tables.getJSONObject(t);val array=JSONArray()
                db.rawQuery(def.getString("select"),null).use{c->while(c.moveToNext()){
                    require(array.length()<def.getInt("maxRows"));val r=JSONArray()
                    for(i in 0 until c.columnCount)r.put(when(c.getType(i)){
                        Cursor.FIELD_TYPE_NULL->JSONObject.NULL;Cursor.FIELD_TYPE_INTEGER->c.getLong(i);Cursor.FIELD_TYPE_STRING->c.getString(i);else->error("Unsupported local record")})
                    approx+=r.toString().toByteArray().size+1;require(approx<=spec.getLong("maxBytes"));array.put(r)
                }};data.put(t,array)
            }
            val records=JSONObject().put("format","grapsee-desk-portable").put("version",1).put("data",data)
            if(notes!=null)PaperDeskLinks.verify(db,notes)
            val bytes=strictLocalJsonBytes(records)
            require(bytes.size<=spec.getInt("maxBytes"));db.setTransactionSuccessful();return bytes
        }finally{db.endTransaction()}
    }
    private fun cell(v:Any,col:JSONObject):Any?{
        if(v===JSONObject.NULL){require(col.getBoolean("nullable"));return null}
        if(col.getString("type")=="integer"){require(v is Int||v is Long);val n=(v as Number).toLong();require(n in col.getLong("min")..col.getLong("max"));return n}
        require(v is String&&!v.contains('\u0000')&&v.codePointCount(0,v.length)<=col.getInt("max"))
        when(col.optString("format")){
            "id"->require(v.isNotBlank()&&v.toByteArray().size<=200&&v.none{it.isISOControl()})
            "day"->require(v.length==10&&!v.startsWith("0000")&&LocalDate.parse(v).toString()==v)
            "zone"->require(v=="UTC"||v in ZoneId.getAvailableZoneIds())
        };return v
    }
    private fun importInto(db:SQLiteDatabase,root:JSONObject,owners:Map<String,String>){
        require(root.keys().asSequence().toSet()==setOf("format","version","data")&&root.get("format")=="grapsee-desk-portable"&&root.get("version")==1)
        val data=root.getJSONObject("data");require(data.keys().asSequence().toSet()==order.toSet())
        for(t in order.asReversed())db.delete(t,null,null)
        for(t in order){val def=tables.getJSONObject(t);val cols=def.getJSONArray("columns");val fields=def.getJSONObject("fields");val rows=data.getJSONArray(t)
            require(rows.length()<=def.getInt("maxRows"));for(i in 0 until rows.length()){val row=rows.getJSONArray(i);require(row.length()==cols.length())
                val v=List<Any?>(row.length()){j->cell(row.get(j),fields.getJSONObject(cols.getString(j)))}
                fun vcol(name:String):Any?{val index=(0 until cols.length()).first{cols.getString(it)==name};return v[index]}
                if(t=="note_facts")require(owners[vcol("id") as String]==vcol("rev")){"This desk belongs to a different notebook revision"}
                if(t=="daily")require(vcol("habit")==0L)
                if(t=="settings")require(vcol("habit")=="")
                if(t=="timers")require(vcol("id")=="watch"||(vcol("duration") as Long)in 60000..10800000)
                db.execSQL(def.getString("insert"),v.toTypedArray())
            }}
        require(long(db,"SELECT count(*) FROM settings WHERE singleton=1")==1L&&long(db,"SELECT count(*) FROM timers WHERE id='watch'")==1L)
        db.rawQuery("PRAGMA foreign_key_check",null).use{require(!it.moveToFirst())}
        db.rawQuery("PRAGMA integrity_check",null).use{require(it.moveToFirst()&&it.getString(0)=="ok"&&!it.moveToNext())}
    }
    private fun importFile(db:SQLiteDatabase,root:JSONObject,owners:Map<String,String>,notes:Map<String,Note>?){
        importInto(db,root,owners)
        if(notes!=null)PaperDeskLinks.verify(db,notes)
    }
    data class Proposal(val bytes:ByteArray,val sha:String,val size:Int,val rows:Int,val expectedRevision:Long)
    fun prepare(store:PaperDeskDatabase,bytes:ByteArray,owners:Map<String,String>,expected:Long,notes:Map<String,Note>?=null):Proposal{
        require(bytes.size in 1..spec.getInt("maxBytes")&&store.currentRevision()==expected);val root=strictLocalJsonObject(bytes)
        val temp=File(app.cacheDir,"desk-restore-"+UUID.randomUUID()+".sqlite")
        try{SQLiteDatabase.openOrCreateDatabase(temp,null).use{stage->stage.setForeignKeyConstraintsEnabled(true);stage.beginTransaction()
            try{store.onCreate(stage);importFile(stage,root,owners,notes);stage.setTransactionSuccessful()}finally{stage.endTransaction()}}}
        finally{SQLiteDatabase.deleteDatabase(temp)}
        val data=root.getJSONObject("data");val total=order.sumOf{data.getJSONArray(it).length()};return Proposal(bytes.copyOf(),paperAssetSha256(bytes),bytes.size,total,expected)
    }
    fun apply(store:PaperDeskDatabase,p:Proposal,owners:Map<String,String>,notes:Map<String,Note>?=null):Boolean{
        require(paperAssetSha256(p.bytes)==p.sha);val root=strictLocalJsonObject(p.bytes);val db=store.writableDatabase
        db.beginTransactionNonExclusive();try{if(stable(db)!=p.expectedRevision)throw PaperDeskStale()
            importFile(db,root,owners,notes);db.execSQL("UPDATE desk_meta SET revision=revision+1 WHERE singleton=1");db.setTransactionSuccessful();return true
        }finally{db.endTransaction()}
    }
}
