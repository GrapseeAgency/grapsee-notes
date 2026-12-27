package com.grapsee.notes
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*
data class AdvancedGuideState(val mode:String="square",val spacingX:Double=64.0,val spacingY:Double=64.0,val divisions:Int=1,val color:String="#D8BE84",val opacity:Double=.35,
    val gridSnap:Boolean=false,val guideSnap:Boolean=false,val smartSnap:Boolean=false,val perspectiveKind:String="one",val vanishingPoints:List<GeometryPoint> = listOf(GeometryPoint(.5,.5)),
    val perspectiveDivisions:Int=8,val horizon:Boolean=true,val horizonAngle:Double=0.0,val symmetry:String="none",val measurementUnit:String="px",val measurementScale:Double=1.0,val snapObjects:Boolean?=null,val dynamicPerspective:Boolean?=null){
    fun isValid():Boolean{
        val n=when(perspectiveKind){"one","curved"->1;"two"->2;"three"->3;else->return false}
        return mode in setOf("none","square","rectangular","isometric","custom","perspective")&&spacingX in 1.0..4096.0&&spacingY in 1.0..4096.0&&divisions in 1..32&&color.matches(Regex("#[0-9A-Fa-f]{6}"))&&opacity in 0.0..1.0&&vanishingPoints.size==n&&vanishingPoints.distinct().size==n&&vanishingPoints.all{it.valid()&&it.x in -2.0..3.0&&it.y in -2.0..3.0}&&perspectiveDivisions in 2..32&&horizonAngle in -360.0..360.0&&symmetry in setOf("none","horizontal","vertical","both")&&measurementUnit in setOf("px","mm","cm","m","in","pt")&&measurementScale in 1e-6..1e6
    }
    private fun paper(width:Int,height:Int):GeometryRect{require(isValid()&&width in 1..4096&&height in 1..4096){"Invalid guide setup or paper"};return GeometryRect(0.0,0.0,width.toDouble(),height.toDouble())}
    private fun line(a:GeometryPoint,b:GeometryPoint)=GeometryPath(listOf(GeometryNode(a),GeometryNode(b)),false)
    private fun gridPaths(r:GeometryRect)=if(mode in setOf("square","rectangular","isometric","custom"))DrawingTechnicalGuides.grid(r,mode,spacingX,spacingY,divisions)else emptyList()
    private fun constructionPaths(r:GeometryRect):List<GeometryPath>{
        val result=mutableListOf<GeometryPath>()
        if(mode=="perspective")result+=DrawingTechnicalGuides.perspective(r,perspectiveKind,vanishingPoints.map{GeometryPoint(it.x*r.width,it.y*r.height)},perspectiveDivisions,horizon,horizonAngle)
        if(symmetry=="horizontal"||symmetry=="both")result+=line(GeometryPoint(0.0,r.height/2),GeometryPoint(r.width,r.height/2))
        if(symmetry=="vertical"||symmetry=="both")result+=line(GeometryPoint(r.width/2,0.0),GeometryPoint(r.width/2,r.height))
        return result
    }
    fun paths(width:Int,height:Int):List<GeometryPath>{val r=paper(width,height);val p=gridPaths(r)+constructionPaths(r);require(p.size<=4096){"Guide path limit exceeded"};return p}
    fun snap(point:GeometryPoint,width:Int,height:Int,tolerance:Double):GeometryPoint{
        val r=paper(width,height);require(point.valid()&&tolerance.isFinite()&&tolerance>=0){"Invalid snap"};if(!gridSnap&&!guideSnap&&!smartSnap)return point
        fun localGrid():List<GeometryPath>{
            if(mode !in setOf("square","rectangular","custom"))return gridPaths(r)
            val sx=spacingX/divisions;val sy=(if(mode=="square")spacingX else spacingY)/divisions;val gx=round(point.x/sx)*sx;val gy=round(point.y/sy)*sy;val lines=mutableListOf<GeometryPath>()
            for(x in listOf(gx-sx,gx,gx+sx))if(x in 0.0..r.width&&abs(x-point.x)<=tolerance)lines+=line(GeometryPoint(x,0.0),GeometryPoint(x,r.height))
            for(y in listOf(gy-sy,gy,gy+sy))if(y in 0.0..r.height&&abs(y-point.y)<=tolerance)lines+=line(GeometryPoint(0.0,y),GeometryPoint(r.width,y));return lines
        }
        val grid=if(gridSnap||smartSnap)localGrid()else emptyList();val guides=if(guideSnap||smartSnap)constructionPaths(r)else emptyList()
        if(smartSnap)return DrawingTechnicalGuides.smartSnap(point,grid+guides,tolerance)
        if(gridSnap&&mode in setOf("square","rectangular","custom")){val q=DrawingTechnicalGuides.snapGrid(point,GeometryPoint(0.0,0.0),spacingX,if(mode=="square")spacingX else spacingY,divisions,tolerance);if(q!=point&&q.x in 0.0..r.width&&q.y in 0.0..r.height)return q}
        if(gridSnap&&mode=="isometric")return DrawingTechnicalGuides.smartSnap(point,grid+guides,tolerance)
        return DrawingTechnicalGuides.snap(point,grid+guides,tolerance)
    }
    fun measurement(a:GeometryPoint,b:GeometryPoint,dpi:Double):GeometryMeasurement{require(isValid()){"Invalid guide measurement"};return DrawingTechnicalGuides.measure(a,b,dpi,measurementUnit,measurementScale)}
    fun mirrors(point:GeometryPoint,width:Int,height:Int):List<GeometryPoint>{val r=paper(width,height);require(point.valid()){"Invalid symmetry point"};val result=mutableListOf(point)
        if(symmetry=="horizontal"||symmetry=="both")result+=GeometryPoint(point.x,r.height-point.y)
        if(symmetry=="vertical"||symmetry=="both")result+=GeometryPoint(r.width-point.x,point.y)
        if(symmetry=="both")result+=GeometryPoint(r.width-point.x,r.height-point.y);return result.distinct()}
}
object AdvancedGuideCodec{
    fun encode(s:AdvancedGuideState):JSONObject{require(s.isValid()){"Invalid guide setup"};return JSONObject().put("mode",s.mode).put("spacingX",s.spacingX).put("spacingY",s.spacingY).put("divisions",s.divisions).put("color",s.color).put("opacity",s.opacity).put("gridSnap",s.gridSnap).put("guideSnap",s.guideSnap).put("smartSnap",s.smartSnap).put("perspectiveKind",s.perspectiveKind).put("vanishingPoints",JSONArray().apply{s.vanishingPoints.forEach{put(JSONObject().put("x",it.x).put("y",it.y))}}).put("perspectiveDivisions",s.perspectiveDivisions).put("horizon",s.horizon).put("horizonAngle",s.horizonAngle).put("symmetry",s.symmetry).put("measurementUnit",s.measurementUnit).put("measurementScale",s.measurementScale).apply{s.snapObjects?.let{put("snapObjects",it)};s.dynamicPerspective?.let{put("dynamicPerspective",it)}}}
    fun decode(j:JSONObject):AdvancedGuideState{val a=j.getJSONArray("vanishingPoints");require(a.length() in 1..3){"Invalid vanishing point count"};val p=(0 until a.length()).map{val v=a.getJSONObject(it);GeometryPoint(v.getDouble("x"),v.getDouble("y"))}
        val r=AdvancedGuideState(j.getString("mode"),j.getDouble("spacingX"),j.getDouble("spacingY"),j.getInt("divisions"),j.getString("color"),j.getDouble("opacity"),j.getBoolean("gridSnap"),j.getBoolean("guideSnap"),j.getBoolean("smartSnap"),j.getString("perspectiveKind"),p,j.getInt("perspectiveDivisions"),j.getBoolean("horizon"),j.getDouble("horizonAngle"),j.getString("symmetry"),j.getString("measurementUnit"),j.getDouble("measurementScale"),if(j.has("snapObjects")&&!j.isNull("snapObjects"))j.getBoolean("snapObjects")else null,if(j.has("dynamicPerspective")&&!j.isNull("dynamicPerspective"))j.getBoolean("dynamicPerspective")else null);require(r.isValid()){"Invalid guide setup"};return r}
}
