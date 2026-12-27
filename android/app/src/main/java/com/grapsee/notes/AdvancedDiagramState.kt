package com.grapsee.notes
import org.json.JSONObject

data class AdvancedDiagramStyle(val fillColor:String="#E8E1C9",val strokeColor:String="#6B794D",val textColor:String="#263324",
    val strokeWidth:Double=2.0,val fontSize:Double=24.0,val opacity:Double=1.0,val cornerRadius:Double=12.0,
    val fontFamily:String="serif",val bold:Boolean=false,val italic:Boolean=false,val underline:Boolean=false,
    val textAlign:String="center",val connectorWidth:Double=2.5,val shadow:Boolean=false){
    fun isValid()=listOf(fillColor,strokeColor,textColor).all{it.matches(Regex("#[0-9A-Fa-f]{6}"))}&&strokeWidth in .5..128.0&&fontSize in 6.0..256.0&&opacity in 0.0..1.0&&cornerRadius in 0.0..512.0&&fontFamily in setOf("serif","sans","mono","system","Fraunces","fraunces","cormorant-garamond","system-serif","system-sans","system-mono")&&textAlign in setOf("left","center","right")&&connectorWidth in .5..128.0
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
