package com.grapsee.notes
import org.json.JSONObject

data class AdvancedDiagramStyle(val fillColor:String="#E8E1C9",val strokeColor:String="#6B794D",val textColor:String="#263324",
    val strokeWidth:Double=2.0,val fontSize:Double=24.0,val opacity:Double=1.0,val cornerRadius:Double=12.0,
    val fontFamily:String="serif",val bold:Boolean=false,val italic:Boolean=false,val underline:Boolean=false,
    val textAlign:String="center",val connectorWidth:Double=2.5,val shadow:Boolean=false){
    fun isValid()=listOf(fillColor,strokeColor,textColor).all{it.matches(Regex("#[0-9A-Fa-f]{6}"))}&&strokeWidth in .5..128.0&&fontSize in 6.0..256.0&&opacity in 0.0..1.0&&cornerRadius in 0.0..512.0&&fontFamily in setOf("serif","sans","mono","system","Fraunces","fraunces","cormorant-garamond","system-serif","system-sans","system-mono")&&textAlign in setOf("left","center","right")&&connectorWidth in .5..128.0
}

/** Nil means live inheritance; explicit false and zero remain meaningful overrides. */
data class AdvancedDiagramNodePaint(
    val fillColor:String?=null,
    val strokeColor:String?=null,
    val textColor:String?=null,
    val strokeWidth:Double?=null,
    val fontSize:Double?=null,
    val opacity:Double?=null,
    val cornerRadius:Double?=null,
    val fontFamily:String?=null,
    val bold:Boolean?=null,
    val italic:Boolean?=null,
    val underline:Boolean?=null,
    val shadow:Boolean?=null,
    val textAlign:String?=null
){
    val isEmpty:Boolean get()=this==AdvancedDiagramNodePaint()
    fun resolve(base:AdvancedDiagramStyle)=base.copy(
        fillColor=fillColor?:base.fillColor,
        strokeColor=strokeColor?:base.strokeColor,
        textColor=textColor?:base.textColor,
        strokeWidth=strokeWidth?:base.strokeWidth,
        fontSize=fontSize?:base.fontSize,
        opacity=opacity?:base.opacity,
        cornerRadius=cornerRadius?:base.cornerRadius,
        fontFamily=fontFamily?:base.fontFamily,
        bold=bold?:base.bold,
        italic=italic?:base.italic,
        underline=underline?:base.underline,
        shadow=shadow?:base.shadow,
        textAlign=textAlign?:base.textAlign
    )
    fun isValid()=resolve(AdvancedDiagramStyle()).isValid()
    internal fun json()=JSONObject().apply{
        fillColor?.let{put("fillColor",it)}
        strokeColor?.let{put("strokeColor",it)}
        textColor?.let{put("textColor",it)}
        strokeWidth?.let{put("strokeWidth",it)}
        fontSize?.let{put("fontSize",it)}
        opacity?.let{put("opacity",it)}
        cornerRadius?.let{put("cornerRadius",it)}
        fontFamily?.let{put("fontFamily",it)}
        bold?.let{put("bold",it)}
        italic?.let{put("italic",it)}
        underline?.let{put("underline",it)}
        shadow?.let{put("shadow",it)}
        textAlign?.let{put("textAlign",it)}
    }
    internal companion object{
        fun decode(j:JSONObject)=AdvancedDiagramNodePaint(
            fillColor=j.paintValue<String>("fillColor"),
            strokeColor=j.paintValue<String>("strokeColor"),
            textColor=j.paintValue<String>("textColor"),
            strokeWidth=j.paintValue<Number>("strokeWidth")?.toDouble(),
            fontSize=j.paintValue<Number>("fontSize")?.toDouble(),
            opacity=j.paintValue<Number>("opacity")?.toDouble(),
            cornerRadius=j.paintValue<Number>("cornerRadius")?.toDouble(),
            fontFamily=j.paintValue<String>("fontFamily"),
            bold=j.paintValue<Boolean>("bold"),
            italic=j.paintValue<Boolean>("italic"),
            underline=j.paintValue<Boolean>("underline"),
            shadow=j.paintValue<Boolean>("shadow"),
            textAlign=j.paintValue<String>("textAlign")
        )
    }
}
private inline fun <reified T> JSONObject.paintValue(key:String):T?{
    if(isNull(key))return null
    return get(key) as? T ?: throw IllegalArgumentException("Invalid diagram paint value: $key")
}

/** Nil means live inheritance; explicit false and zero remain meaningful overrides. */
data class AdvancedDiagramEdgePaint(
    val color:String?=null,
    val width:Double?=null,
    val opacity:Double?=null
){
    val isEmpty:Boolean get()=this==AdvancedDiagramEdgePaint()
    fun resolve(base:AdvancedDiagramStyle)=base.copy(
        strokeColor=color?:base.strokeColor,
        connectorWidth=width?:base.connectorWidth,
        opacity=opacity?:base.opacity
    )
    fun isValid()=resolve(AdvancedDiagramStyle()).isValid()
    internal fun json()=JSONObject().apply{
        color?.let{put("color",it)}
        width?.let{put("width",it)}
        opacity?.let{put("opacity",it)}
    }
    internal companion object{
        fun decode(j:JSONObject)=AdvancedDiagramEdgePaint(
            color=j.paintValue<String>("color"),
            width=j.paintValue<Number>("width")?.toDouble(),
            opacity=j.paintValue<Number>("opacity")?.toDouble()
        )
    }
}
object AdvancedDiagramCodec{
    fun encode(s:AdvancedDiagramStyle):JSONObject{require(s.isValid()){"Invalid diagram style"};return JSONObject().put("fillColor",s.fillColor).put("strokeColor",s.strokeColor).put("textColor",s.textColor).put("strokeWidth",s.strokeWidth).put("fontSize",s.fontSize).put("opacity",s.opacity).put("cornerRadius",s.cornerRadius).put("fontFamily",s.fontFamily).put("bold",s.bold).put("italic",s.italic).put("underline",s.underline).put("textAlign",s.textAlign).put("connectorWidth",s.connectorWidth).put("shadow",s.shadow)}
    fun decode(j:JSONObject):AdvancedDiagramStyle{val s=AdvancedDiagramStyle(j.getString("fillColor"),j.getString("strokeColor"),j.getString("textColor"),j.getDouble("strokeWidth"),j.getDouble("fontSize"),j.getDouble("opacity"),j.getDouble("cornerRadius"),j.optString("fontFamily","serif"),j.optBoolean("bold",false),j.optBoolean("italic",false),j.optBoolean("underline",false),j.optString("textAlign","center"),j.optDouble("connectorWidth",2.5),j.optBoolean("shadow",false));require(s.isValid()){"Invalid diagram style"};return s}
}
object AdvancedDiagramState{
    fun normalized(graph:GeometryDiagramGraph,width:Int,height:Int):GeometryDiagramGraph{
        require(graph.isValid()&&width in 1..4096&&height in 1..4096){"Invalid diagram or paper"}
        val g=graph.copy(nodes=graph.nodes.map{n->val r=n.rect;n.copy(rect=GeometryRect(r.x/width,r.y/height,r.width/width,r.height/height))})
        require(g.isValid(true)){"Diagram exceeds normalized geometry bounds"};return g
    }
    fun physical(graph:GeometryDiagramGraph,width:Int,height:Int):GeometryDiagramGraph{
        require(graph.isValid(true)&&width in 1..4096&&height in 1..4096){"Invalid normalized diagram or paper"}
        return graph.copy(nodes=graph.nodes.map{n->val r=n.rect;n.copy(rect=GeometryRect(r.x*width,r.y*height,r.width*width,r.height*height))})
    }
}
