package com.grapsee.notes
import org.json.JSONObject
import java.util.Locale

data class AdvancedTextStyle(val family:String="cormorant-garamond",val fontSize:Double=48.0,val weight:Int=400,val italic:Boolean=false,val underline:Boolean=false,val strike:Boolean=false,val alignment:String="left",val lineHeight:Double=1.2,val tracking:Double=0.0,val letterCase:String="original",val fillColor:String="#E2C48D",val fillOpacity:Double=1.0,val strokeColor:String?=null,val strokeWidth:Double=0.0,val effect:String="none",val effectColor:String="#221B16",val effectAmount:Double=0.0,val warp:String="none",val warpAmount:Double=0.0){
    fun isValid()=family in setOf("cormorant-garamond","fraunces","noto-serif-bengali","system-serif","system-sans","system-mono","caveat")&&fontSize.isFinite()&&fontSize in .5..512.0&&(if(family=="caveat")weight==400||weight==700 else weight in (if(family=="cormorant-garamond")300..700 else 100..900))&&alignment in setOf("left","center","right")&&lineHeight in .5..3.0&&tracking in -20.0..100.0&&letterCase in setOf("original","upper","lower","title")&&fillColor.matches(Regex("#[0-9a-fA-F]{6}"))&&fillOpacity in 0.0..1.0&&(strokeColor==null||strokeColor.matches(Regex("#[0-9a-fA-F]{6}")))&&strokeWidth in 0.0..100.0&&effect in setOf("none","shadow","glow","outline","emboss","texture")&&effectColor.matches(Regex("#[0-9a-fA-F]{6}"))&&effectAmount in 0.0..1.0&&warp in setOf("none","arc","wave")&&warpAmount in -1.0..1.0
    fun rendered(text:String):String=when(letterCase){"upper"->text.uppercase(Locale.ROOT);"lower"->text.lowercase(Locale.ROOT);"title"->Regex("\\p{L}[\\p{L}\\p{M}]*").replace(text){m->m.value.lowercase(Locale.ROOT).replaceFirstChar{it.titlecase(Locale.ROOT)}};else->text}
}
object AdvancedTextCodec{
    fun encode(s:AdvancedTextStyle)=JSONObject().put("family",s.family).put("fontSize",s.fontSize).put("weight",s.weight).put("italic",s.italic).put("underline",s.underline).put("strike",s.strike).put("alignment",s.alignment).put("lineHeight",s.lineHeight).put("tracking",s.tracking).put("letterCase",s.letterCase).put("fillColor",s.fillColor).put("fillOpacity",s.fillOpacity).put("strokeColor",s.strokeColor?:JSONObject.NULL).put("strokeWidth",s.strokeWidth).put("effect",s.effect).put("effectColor",s.effectColor).put("effectAmount",s.effectAmount).put("warp",s.warp).put("warpAmount",s.warpAmount)
    fun decode(o:JSONObject)=AdvancedTextStyle(o.getString("family"),o.getDouble("fontSize"),o.getInt("weight"),o.getBoolean("italic"),o.getBoolean("underline"),o.getBoolean("strike"),o.getString("alignment"),o.getDouble("lineHeight"),o.getDouble("tracking"),o.getString("letterCase"),o.getString("fillColor"),o.getDouble("fillOpacity"),if(o.isNull("strokeColor"))null else o.getString("strokeColor"),o.getDouble("strokeWidth"),o.getString("effect"),o.getString("effectColor"),o.getDouble("effectAmount"),o.getString("warp"),o.getDouble("warpAmount")).also{require(it.isValid())}
}

/** Portable baseline geometry in the *renderer coordinate unit*. A caller
 * passes its actual font size after viewport scale, so a 48 source-pixel
 * font at amount .5 has exactly 48 source-pixels of peak displacement.
 * Both native text renderers use these identical points and arc length,
 * rather than mistaking a Bezier control-point offset for the visible peak.
 * Text remains stored as editable Unicode, not converted to raster paths. */
object AdvancedTypographyBaseline {
    const val segmentCount = 192
    fun points(warp:String,amount:Double,fontSize:Double,left:Double,baseline:Double,width:Double):List<GeometryPoint>? {
        if(warp !in setOf("arc","wave")||!amount.isFinite()||amount !in -1.0..1.0||kotlin.math.abs(amount)<=1e-5||!fontSize.isFinite()||fontSize<=0||!left.isFinite()||!baseline.isFinite()||!width.isFinite()||width<=0)return null
        val amplitude=fontSize*2.0*amount
        return (0..segmentCount).map{i->val t=i.toDouble()/segmentCount
            val offset=if(i==0||i==segmentCount)0.0 else if(warp=="arc")4*t*(1-t) else kotlin.math.sin(2*kotlin.math.PI*t)
            GeometryPoint(left+t*width,baseline-amplitude*offset)
        }.takeIf{it.all(GeometryPoint::valid)}
    }
    data class Placement(val point:GeometryPoint,val angleRadians:Double)
    /** Cumulative physical distance on the same baseline used for native drawing. */
    fun distances(points:List<GeometryPoint>):List<Double>?{
        if(points.size !in 2..100_000||points.any{!it.valid()})return null
        val result=ArrayList<Double>(points.size);result.add(0.0)
        for(i in 1 until points.size){val a=points[i-1];val b=points[i];result.add(result.last()+kotlin.math.hypot(b.x-a.x,b.y-a.y))}
        return result.takeIf{it.last()>1e-9&&it.last().isFinite()}
    }
    fun placement(points:List<GeometryPoint>,distances:List<Double>,distance:Double):Placement?{
        if(points.size!=distances.size||points.size<2||!distance.isFinite()||distances.first()!=0.0||!distances.last().isFinite()||distances.last()<=0)return null
        val q=distance.coerceIn(0.0,distances.last());var i=distances.binarySearch(q).let{if(it>=0)it else -it-1}.coerceIn(1,points.lastIndex)
        while(i<points.lastIndex&&distances[i]-distances[i-1]<=1e-9)i++
        while(i>1&&distances[i]-distances[i-1]<=1e-9)i--
        val a=points[i-1];val b=points[i];val delta=distances[i]-distances[i-1];if(delta<=1e-9)return null
        val t=((q-distances[i-1])/delta).coerceIn(0.0,1.0)
        return Placement(GeometryPoint(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t),kotlin.math.atan2(b.y-a.y,b.x-a.x))
    }
}
