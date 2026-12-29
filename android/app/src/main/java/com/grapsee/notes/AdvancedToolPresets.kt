package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.UUID

private fun presetId()=UUID.randomUUID().toString()
private fun validPresetId(id:String)=runCatching{UUID.fromString(id).toString()==id}.getOrDefault(false)
private fun validPresetName(name:String)=name.isNotBlank()&&name.length in 1..120

data class AdvancedVectorPreset(val id:String=presetId(),val name:String,val region:GeometryRegion,val style:AdvancedVectorStyle){
    fun isValid()=validPresetId(id)&&validPresetName(name)&&region.isValid(true)&&style.isValid()
}
data class AdvancedEffectPreset(val id:String=presetId(),val name:String,val stack:AdvancedEffectStack){
    fun isValid()=validPresetId(id)&&validPresetName(name)&&stack.isValid()
}
data class AdvancedToolSet(val id:String=presetId(),val name:String,val toolIds:List<String>){
    fun isValid()=validPresetId(id)&&validPresetName(name)&&toolIds.size in 1..64&&toolIds.distinct().size==toolIds.size&&toolIds.all{DrawingCatalog.find(it)!=null}
}
data class AdvancedWorkspaceLayout(val routeId:String,val showLeftPanel:Boolean=true,val showRightPanel:Boolean=true,val showBottomBar:Boolean=true,val showGuides:Boolean=true){
    fun isValid()=AdvancedDrawingPage.fromId(routeId)!=null
}
data class AdvancedLayoutPreset(val id:String=presetId(),val name:String,val layout:AdvancedWorkspaceLayout){
    fun isValid()=validPresetId(id)&&validPresetName(name)&&layout.isValid()
}
/** Real bounded portable tag labels, never synthesized sample metadata. */
object AdvancedPresetTags {
    const val MAX_LABELS=12
    const val MAX_TARGETS=256
    fun validLabel(label:String)=label==label.trim()&&label.isNotBlank()&&label.toByteArray(Charsets.UTF_8).size in 1..48&&label.none{it.code<32||it.code in 127..159}
    fun canonical(labels:List<String>):List<String>?{
        if(labels.size>MAX_LABELS)return null
        val values=labels.map{it.trim()}
        if(values.any{!validLabel(it)}||values.map{it.lowercase(java.util.Locale.ROOT)}.distinct().size!=values.size)return null
        return values
    }
    fun valid(map:Map<String,List<String>>)=map.size<=MAX_TARGETS&&map.all{(id,list)->id.matches(Regex("[A-Za-z0-9._-]{1,120}"))&&list.isNotEmpty()&&canonical(list)==list}
    fun matching(map:Map<String,List<String>>,query:String):Set<String>{
        val q=query.trim().lowercase(java.util.Locale.ROOT)
        return if(q.isEmpty())map.keys else map.filterValues{labels->labels.any{it.lowercase(java.util.Locale.ROOT).contains(q)}}.keys
    }
}
data class AdvancedToolPresetState(
    val vectorPresets:List<AdvancedVectorPreset> = emptyList(),val effectPresets:List<AdvancedEffectPreset> = emptyList(),
    val toolSets:List<AdvancedToolSet> = emptyList(),val layoutPresets:List<AdvancedLayoutPreset> = emptyList(),
    val activeLayoutId:String?=null,val activeToolSetId:String?=null,val shortcuts:Map<String,String>?=null,val tags:Map<String,List<String>>?=null,val favorites:List<String>?=null
){
    val hasPaperProfileReferences get()=(shortcuts.orEmpty().values+tags.orEmpty().keys+favorites.orEmpty()).any{it in AdvancedBrushCatalog.paperProfileIds}
    fun isValid():Boolean{
        if(listOf(vectorPresets.size,effectPresets.size,toolSets.size,layoutPresets.size).any{it>32})return false
        if(!vectorPresets.all{it.isValid()}||!effectPresets.all{it.isValid()}||!toolSets.all{it.isValid()}||!layoutPresets.all{it.isValid()})return false
        val ids=vectorPresets.map{it.id}+effectPresets.map{it.id}+toolSets.map{it.id}+layoutPresets.map{it.id}
        return ids.distinct().size==ids.size&&vectorPresets.sumOf{it.region.contours.sumOf{p->p.nodes.size}}<=8192&&
            (activeLayoutId==null||layoutPresets.any{it.id==activeLayoutId})&&(activeToolSetId==null||toolSets.any{it.id==activeToolSetId})&&
            (shortcuts==null||(shortcuts.size<=36&&shortcuts.all{(key,target)->key.matches(Regex("[a-z0-9]"))&&target.matches(Regex("[A-Za-z0-9._-]{1,120}"))}))&&(tags==null||AdvancedPresetTags.valid(tags))&&(favorites==null||favorites.size<=128&&favorites.distinct().size==favorites.size&&favorites.all{it in ids})
    }
}
/** Validate standard JSON before the permissive Android parser sees an imported pack. */
internal class PortablePresetJson(private val text:String){
    private var i=0
    private fun invalid():Nothing=throw IllegalArgumentException("Malformed or excessively nested tool pack JSON")
    private fun need(ok:Boolean){if(!ok)invalid()}
    private fun ws(){while(i<text.length&&text[i] in " \t\r\n")i++}
    private fun take(c:Char):Boolean{ws();if(i<text.length&&text[i]==c){i++;return true};return false}
    private fun expect(c:Char){need(take(c))}
    private fun hex():Int{need(i+4<=text.length);var value=0;repeat(4){val c=text[i++];val n=when(c){in '0'..'9'->c-'0';in 'a'..'f'->c-'a'+10;in 'A'..'F'->c-'A'+10;else->invalid()};value=value*16+n};return value}
    private fun string(key:Boolean=false):String{
        ws();val start=i;need(i<text.length&&text[i++]=='"')
        while(i<text.length){val c=text[i++];when{
            c=='"'->return if(key)JSONTokener(text.substring(start,i)).nextValue() as? String?:invalid() else ""
            c=='\\'->{need(i<text.length);val e=text[i++];if(e=='u'){val n=hex();if(n in 0xd800..0xdbff){need(i+2<=text.length&&text[i++]=='\\'&&text[i++]=='u');need(hex() in 0xdc00..0xdfff)}else need(n !in 0xdc00..0xdfff)}else need(e in "\"\\/bfnrt")}
            c<' '->invalid()
            c.isHighSurrogate()->{need(i<text.length&&text[i++].isLowSurrogate())}
            c.isLowSurrogate()->invalid()
        }};invalid()
    }
    private fun digits():Boolean{val start=i;while(i<text.length&&text[i] in '0'..'9')i++;return i>start}
    private fun number(){val begin=i;if(i<text.length&&text[i]=='-')i++;need(i<text.length)
        if(text[i]=='0')i++ else{need(text[i] in '1'..'9');need(digits())}
        if(i<text.length&&text[i]=='.'){i++;need(digits())}
        if(i<text.length&&text[i] in "eE"){i++;if(i<text.length&&text[i] in "+-")i++;need(digits())}
        need(i-begin<=128&&text.substring(begin,i).toDoubleOrNull()?.isFinite()==true)
    }
    private fun literal(s:String){need(text.startsWith(s,i));i+=s.length}
    private fun value(depth:Int){ws();need(depth<=40&&i<text.length);when(text[i]){
        '{'->{i++;val keys=HashSet<String>();if(take('}'))return;do{need(keys.add(string(true)));expect(':');value(depth+1)}while(take(','));expect('}')}
        '['->{i++;if(take(']'))return;do{value(depth+1)}while(take(','));expect(']')}
        '"'->{string()};'t'->literal("true");'f'->literal("false");'n'->literal("null");'-',in '0'..'9'->number();else->invalid()
    }}
    fun check(){value(0);ws();need(i==text.length)}
}
/** Portable local tool pack, no account, network, execution of arbitrary actions, or hidden sample records. */
object AdvancedToolPresetCodec{
    const val MAX_BYTES=512*1024
    const val FORMAT="grapsee.gtoolpack"
    private fun record(id:String,name:String)=JSONObject().put("id",id).put("name",name)
    fun encode(state:AdvancedToolPresetState):JSONObject{
        require(state.isValid()){"Invalid custom tool preset state"}
        return JSONObject().put("vectorPresets",JSONArray().apply{state.vectorPresets.forEach{r->put(record(r.id,r.name).put("region",DrawingGeometryCodec.region(r.region)).put("style",AdvancedVectorCodec.encode(r.style)))}})
            .put("effectPresets",JSONArray().apply{state.effectPresets.forEach{r->put(record(r.id,r.name).put("stack",AdvancedMaterialEffectCodec.encodeEffects(r.stack)))}})
            .put("toolSets",JSONArray().apply{state.toolSets.forEach{r->put(record(r.id,r.name).put("toolIds",JSONArray(r.toolIds)))}})
            .put("layoutPresets",JSONArray().apply{state.layoutPresets.forEach{r->put(record(r.id,r.name).put("layout",JSONObject().put("routeId",r.layout.routeId)
                .put("showLeftPanel",r.layout.showLeftPanel).put("showRightPanel",r.layout.showRightPanel).put("showBottomBar",r.layout.showBottomBar).put("showGuides",r.layout.showGuides)))}})
            .apply{state.activeLayoutId?.let{put("activeLayoutId",it)};state.activeToolSetId?.let{put("activeToolSetId",it)};state.shortcuts?.let{entries->put("shortcuts",JSONObject().apply{entries.forEach{(k,v)->put(k,v)}})};state.tags?.let{entries->put("tags",JSONObject().apply{entries.forEach{(k,v)->put(k,JSONArray(v))}})};state.favorites?.let{put("favorites",JSONArray(it))}}
    }
    fun decode(o:JSONObject):AdvancedToolPresetState{
        fun records(key:String):List<JSONObject>{val a=o.getJSONArray(key);require(a.length()<=32){"Tool pack record limit exceeded"};return (0 until a.length()).map{a.getJSONObject(it)}}
        fun optional(key:String)=if(o.has(key)&&!o.isNull(key))o.getString(key)else null
        val result=AdvancedToolPresetState(
            records("vectorPresets").map{r->AdvancedVectorPreset(r.getString("id"),r.getString("name"),DrawingGeometryCodec.region(r.getJSONObject("region")),AdvancedVectorCodec.decode(r.getJSONObject("style")))},
            records("effectPresets").map{r->AdvancedEffectPreset(r.getString("id"),r.getString("name"),AdvancedMaterialEffectCodec.decodeEffects(r.getJSONObject("stack")))},
            records("toolSets").map{r->val ids=r.getJSONArray("toolIds");require(ids.length() in 1..64){"Tool set limit exceeded"};AdvancedToolSet(r.getString("id"),r.getString("name"),(0 until ids.length()).map{ids.getString(it)})},
            records("layoutPresets").map{r->val l=r.getJSONObject("layout");AdvancedLayoutPreset(r.getString("id"),r.getString("name"),AdvancedWorkspaceLayout(l.getString("routeId"),l.getBoolean("showLeftPanel"),l.getBoolean("showRightPanel"),l.getBoolean("showBottomBar"),l.getBoolean("showGuides")))},
            optional("activeLayoutId"),optional("activeToolSetId"),if(o.has("shortcuts")&&!o.isNull("shortcuts"))o.getJSONObject("shortcuts").let{keys->require(keys.length()<=36){"Shortcut limit exceeded"};keys.keys().asSequence().associateWith{keys.getString(it)}}else null,
            if(o.has("tags")&&!o.isNull("tags"))o.getJSONObject("tags").let{map->require(map.length()<=AdvancedPresetTags.MAX_TARGETS);map.keys().asSequence().associateWith{id->val a=map.getJSONArray(id);require(a.length() in 1..AdvancedPresetTags.MAX_LABELS);(0 until a.length()).map{a.get(it) as? String?:error("Tag label must be text")}}}else null,
            if(o.has("favorites")&&!o.isNull("favorites"))o.getJSONArray("favorites").let{a->require(a.length()<=128);(0 until a.length()).map{a.get(it) as? String?:error("Favorite preset ID must be text")}}else null)
        require(result.isValid()){"Invalid custom tool preset state, duplicate IDs or unknown tools"};return result
    }
    private val optionalFields=setOf("incoming","outgoing","activeLayoutId","activeToolSetId","shortcuts","tags","favorites","fillColor","strokeColor")
    private fun exactWireTypes(actual:Any?,canonical:Any?){
        require(when(canonical){
            null,JSONObject.NULL->actual==null||actual==JSONObject.NULL
            is JSONObject->actual is JSONObject
            is JSONArray->actual is JSONArray
            is String->actual is String
            is Boolean->actual is Boolean
            is Number->actual is Number
            else->false
        }){"Tool pack contains an invalid field type"}
        if(canonical is JSONObject&&actual is JSONObject){
            for(key in canonical.keys()){
                val v=canonical.get(key)
                if(!actual.has(key)){require(key in optionalFields&&v==JSONObject.NULL){"Missing tool pack field $key"};continue}
                exactWireTypes(actual.get(key),v)
            }
            for(key in actual.keys())if(key in optionalFields&&!canonical.has(key))require(actual.isNull(key)){"Invalid optional tool pack field $key"}
        }else if(canonical is JSONArray&&actual is JSONArray){require(canonical.length()==actual.length());for(i in 0 until canonical.length())exactWireTypes(actual.get(i),canonical.get(i))}
    }
    fun export(state:AdvancedToolPresetState):ByteArray{
        val bytes=JSONObject().put("format",FORMAT).put("schemaVersion",if(state.hasPaperProfileReferences)2 else 1).put("state",encode(state)).toString().toByteArray(Charsets.UTF_8)
        require(bytes.size<=MAX_BYTES){"Tool pack exceeds 512 KiB; export fewer presets"};return bytes
    }
    fun importPack(bytes:ByteArray):AdvancedToolPresetState{
        require(bytes.size in 1..MAX_BYTES){"Tool pack exceeds 512 KiB or is empty"}
        val text=Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString()
        PortablePresetJson(text).check();val tokener=JSONTokener(text);val root=tokener.nextValue() as? JSONObject?:throw IllegalArgumentException("Tool pack is not a JSON object")
        require(tokener.nextClean()=='\u0000'&&root.get("format")==FORMAT&&root.get("schemaVersion").let{it is Number&&it.toDouble() in setOf(1.0,2.0)}){"Unsupported tool pack format/version or trailing data"}
        val wire=root.getJSONObject("state");val state=decode(wire);exactWireTypes(wire,encode(state));require(root.getInt("schemaVersion")==if(state.hasPaperProfileReferences)2 else 1);return state
    }
}

/** Device-local portable saved definitions, never the artwork, draft or active tool of a drawing. */
data class AdvancedStudioPresetLibrary(val brushes:AdvancedBrushState,val tools:AdvancedToolPresetState){
    val requiredSchemaVersion get()=if(brushes.hasPaperGeometry||brushes.hasPaperPresetMetadata||tools.hasPaperProfileReferences)2 else 1
    companion object{
        const val MAX_BYTES=2*1024*1024
        private const val FORMAT="grapsee.gstudio-library"
        val empty=AdvancedStudioPresetLibrary(AdvancedBrushState(),AdvancedToolPresetState())
        fun capture(brushes:AdvancedBrushState,tools:AdvancedToolPresetState)=AdvancedStudioPresetLibrary(
            brushes.copy(selectedId=empty.brushes.selectedId,draftSettings=null,draftSourceBrushId=null,recent=emptyList()),
            tools.copy(activeLayoutId=null,activeToolSetId=null))
        fun decode(bytes:ByteArray):AdvancedStudioPresetLibrary{
            require(bytes.size in 1..MAX_BYTES){"Library exceeds 2 MiB or is empty."}
            val text=Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString()
            PortablePresetJson(text).check()
            val root=JSONObject(text)
            require(root.keys().asSequence().toSet()==setOf("format","schemaVersion","brushes","tools")&&root.get("format")==FORMAT&&root.get("schemaVersion").let{it is Number&&it.toDouble() in setOf(1.0,2.0)}){"Unsupported preset library."}
            val brushWire=root.getJSONObject("brushes")
            val brushes=AdvancedBrushCodec.state(brushWire)
            val toolsWire=root.getJSONObject("tools")
            val tools=AdvancedToolPresetCodec.decode(toolsWire)
            exact(brushWire,AdvancedBrushCodec.state(brushes))
            exact(toolsWire,AdvancedToolPresetCodec.encode(tools))
            return AdvancedStudioPresetLibrary(brushes,tools).also{require(root.getInt("schemaVersion")==it.requiredSchemaVersion){"Unsupported preset library schema"};require(it.isValid()){"Invalid saved preset library or missing referenced brush."};it.encoded()}
        }
        private val optional=setOf("draftSettings","stabilization","tipSource","textureSource","taper","pressureEnabled","presetColor","sourceBrushId","draftSourceBrushId","activeLayoutId","activeToolSetId","shortcuts","tags","favorites","incoming","outgoing","fillColor","strokeColor","fillRule")
        /** Do not accept JSONObject's silent string/boolean/number conversions. */
        private fun exact(raw:Any?,canonical:Any?){
            require(when(canonical){null,JSONObject.NULL->raw==null||raw==JSONObject.NULL;is JSONObject->raw is JSONObject;is JSONArray->raw is JSONArray;is Number->raw is Number;is String->raw is String;is Boolean->raw is Boolean;else->false}){"Invalid preset library field type."}
            if(raw is JSONObject&&canonical is JSONObject){
                for(k in canonical.keys()){
                    if(!raw.has(k)){require(k in optional&&canonical.isNull(k)){"Missing library field $k"};continue}
                    exact(raw.get(k),canonical.get(k))
                }
                for(k in raw.keys())if(!canonical.has(k))require(k in optional&&(raw.isNull(k)||(k=="fillRule"&&raw.opt(k)=="evenodd"))){"Unknown library field $k"}
            }else if(raw is JSONArray&&canonical is JSONArray){require(raw.length()==canonical.length());for(i in 0 until raw.length())exact(raw.get(i),canonical.get(i))}
        }
        private fun <T> records(a:List<T>,b:List<T>,id:(T)->String):List<T>{
            val list=a.toMutableList();val index=a.associateBy(id).toMutableMap()
            for(v in b){val key=id(v);if(index.containsKey(key)){require(index[key]==v){"Saved record $key differs; resolve the conflict or explicitly replace the device library."}}else{list.add(v);index[key]=v}}
            return list
        }
    }
    fun isValid():Boolean{
        if(brushes.selectedId!=empty.brushes.selectedId||brushes.draftSettings!=null||brushes.draftSourceBrushId!=null||brushes.recent.isNotEmpty()||tools.activeLayoutId!=null||tools.activeToolSetId!=null||!brushes.isValid()||!tools.isValid())return false
        val ids=brushes.allProfiles.map{it.id}+tools.vectorPresets.map{it.id}+tools.effectPresets.map{it.id}+tools.toolSets.map{it.id}+tools.layoutPresets.map{it.id}
        return ids.distinct().size==ids.size&&tools.tags.orEmpty().keys.all{it in ids}&&tools.shortcuts.orEmpty().values.all{it in ids}
    }
    fun encoded():ByteArray{
        require(isValid()){"Invalid saved preset library or missing referenced brush."}
        AdvancedToolPresetCodec.export(tools)
        val bytes=JSONObject().put("format",FORMAT).put("schemaVersion",requiredSchemaVersion).put("brushes",AdvancedBrushCodec.state(brushes)).put("tools",AdvancedToolPresetCodec.encode(tools)).toString().toByteArray(Charsets.UTF_8)
        require(bytes.size<=MAX_BYTES){"Preset library exceeds 2 MiB; save fewer definitions."};return bytes
    }
    fun merging(other:AdvancedStudioPresetLibrary):AdvancedStudioPresetLibrary{
        require(isValid()&&other.isValid()){"Invalid preset library."}
        val b=brushes.copy(custom=records(brushes.custom,other.brushes.custom){it.id},imported=records(brushes.imported,other.brushes.imported){it.id},
            favorites=(brushes.favorites+other.brushes.favorites).distinct(),collections=records(brushes.collections,other.brushes.collections){it.id})
        val map=tools.shortcuts.orEmpty().toMutableMap()
        other.tools.shortcuts.orEmpty().forEach{(k,v)->require(map[k]==null||map[k]==v){"Shortcut $k already refers to another preset."};map[k]=v}
        val tags=tools.tags.orEmpty().toMutableMap()
        other.tools.tags.orEmpty().forEach{(k,v)->tags[k]=(tags[k].orEmpty()+v).distinctBy{it.lowercase(java.util.Locale.ROOT)}}
        val t=AdvancedToolPresetState(records(tools.vectorPresets,other.tools.vectorPresets){it.id},records(tools.effectPresets,other.tools.effectPresets){it.id},
            records(tools.toolSets,other.tools.toolSets){it.id},records(tools.layoutPresets,other.tools.layoutPresets){it.id},
            shortcuts=map.takeIf{it.isNotEmpty()},tags=tags.takeIf{it.isNotEmpty()},favorites=(tools.favorites.orEmpty()+other.tools.favorites.orEmpty()).distinct().takeIf{it.isNotEmpty()})
        return AdvancedStudioPresetLibrary(b,t).also{it.encoded()}
    }
}

/** Off-main, immutable validation receipt; only the exact captured document may consume it. */
class AdvancedStudioPresetInstall private constructor(internal val source:DrawingDocument,internal val candidate:DrawingDocument){
    companion object{
        fun prepare(document:DrawingDocument,library:AdvancedStudioPresetLibrary):AdvancedStudioPresetInstall{
            require(document.isValid()){"The current drawing is invalid."}
            val oldBrush=document.advancedBrushState?:AdvancedBrushState();val oldTool=document.advancedToolPresetState?:AdvancedToolPresetState()
            val merged=AdvancedStudioPresetLibrary.capture(oldBrush,oldTool).merging(library)
            val brush=merged.brushes.copy(selectedId=oldBrush.selectedId,draftSettings=oldBrush.draftSettings,draftSourceBrushId=oldBrush.draftSourceBrushId,recent=oldBrush.recent)
            val tool=merged.tools.copy(activeLayoutId=oldTool.activeLayoutId,activeToolSetId=oldTool.activeToolSetId)
            val candidate=document.copy(advancedBrushState=brush,advancedToolPresetState=tool).normalizedPaperSchema()
            require(candidate.isValid()){"Combined preset library exceeds this drawing's limits."}
            return AdvancedStudioPresetInstall(document,candidate)
        }
    }
}
