package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

private fun advancedId(prefix:String)=prefix+"."+UUID.randomUUID().toString()
private fun validAdvancedId(id:String)=id.matches(Regex("[A-Za-z0-9._-]{1,100}"))
private fun finite(value:Double,min:Double,max:Double)=value.isFinite()&&value in min..max


// A shape/texture source is a bounded raster coverage map, not a photo URI or an encoded screenshot.
data class AdvancedBrushSource(val width:Int,val height:Int,val alpha:String) {
    private val samples:ByteArray? by lazy {
        if(width !in 1..96 || height !in 1..96 || alpha.length!=4*((width*height+2)/3)) null else
            runCatching{java.util.Base64.getDecoder().decode(alpha)}.getOrNull()?.takeIf{it.size==width*height && it.any{v->v.toInt()!=0} && java.util.Base64.getEncoder().encodeToString(it)==alpha}
    }
    fun isValid()=samples!=null
    internal fun sample(u:Double,v:Double,repeat:Boolean):Double{
        val bytes=samples?:return 0.0;val dx:Double;val dy:Double
        if(repeat){dx=u*width-.5;dy=v*height-.5}
        else{val side=maxOf(width,height);dx=(u-.5)*side+width*.5-.5;dy=(v-.5)*side+height*.5-.5}
        val ix=kotlin.math.floor(dx).toInt();val iy=kotlin.math.floor(dy).toInt();val fx=dx-ix;val fy=dy-iy
        fun value(x:Int,y:Int):Double{val xx:Int;val yy:Int
            if(repeat){xx=Math.floorMod(x,width);yy=Math.floorMod(y,height)}
            else{if(x !in 0 until width||y !in 0 until height)return 0.0;xx=x;yy=y}
            return (bytes[yy*width+xx].toInt() and 255)/255.0}
        return (value(ix,iy)*(1-fx)+value(ix+1,iy)*fx)*(1-fy)+(value(ix,iy+1)*(1-fx)+value(ix+1,iy+1)*fx)*fy
    }
    companion object{
        /** True reads alpha directly. False maps black to full ink, white to clear and retains input alpha. */
        fun fromPixels(pixels:IntArray,width:Int,height:Int,useAlpha:Boolean=false):AdvancedBrushSource{
            require(AdvancedEffectLimits.raster(width,height)&&pixels.size==width*height){"Image must be at most 4 megapixels and 4096 pixels on either side."}
            val ratio=minOf(1.0,96.0/maxOf(width,height));val w=maxOf(1,kotlin.math.floor(width*ratio+.5).toInt());val h=maxOf(1,kotlin.math.floor(height*ratio+.5).toInt())
            val out=ByteArray(w*h)
            for(y in 0 until h)for(x in 0 until w){
                val x0=x.toDouble()*width/w;val x1=(x+1.0)*width/w;val y0=y.toDouble()*height/h;val y1=(y+1.0)*height/h;var sum=0.0
                for(j in y0.toInt() until minOf(height,kotlin.math.ceil(y1).toInt()))for(i in x0.toInt() until minOf(width,kotlin.math.ceil(x1).toInt())){
                    val p=pixels[j*width+i];val a=p ushr 24
                    val lum=(54*((p ushr 16) and 255)+183*((p ushr 8) and 255)+19*(p and 255))/256.0
                    val coverage=if(useAlpha)a.toDouble() else a*(1-lum/255.0)
                    sum+=coverage*(minOf(i+1.0,x1)-maxOf(i.toDouble(),x0))*(minOf(j+1.0,y1)-maxOf(j.toDouble(),y0))
                }
                out[y*w+x]=kotlin.math.floor(sum/((x1-x0)*(y1-y0))+.5).toInt().coerceIn(0,255).toByte()
            }
            val item=AdvancedBrushSource(w,h,java.util.Base64.getEncoder().encodeToString(out));require(item.isValid()){"Source has no ink. Choose darker art or a nonempty alpha silhouette."};return item
        }
    }
}

/** Immutable, document-portable advanced brush configuration. Legacy marks
 * have no advanced snapshot and retain their original renderer. */
data class AdvancedBrushSettings(
    val size:Double=24.0,
    val opacity:Double=1.0,
    val flow:Double=0.92,
    val smoothing:Double=0.75,
    val spacing:Double=0.12,
    val hardness:Double=0.62,
    val roundness:Double=1.0,
    val angle:Double=0.0,
    val shape:String="round-soft",
    val rotateWithStroke:Boolean=false,
    val flipX:Boolean=false,
    val flipY:Boolean=false,
    val scatter:Double=0.0,
    val jitter:Double=0.0,
    val pressureSize:Double=0.75,
    val pressureOpacity:Double=0.35,
    val pressureCurve:List<Double> = listOf(0.0,0.3333333333333333,0.6666666666666666,1.0),
    val tiltSize:Double=0.35,
    val tiltOpacity:Double=0.0,
    val tiltAngle:Double=0.0,
    val speedSize:Double=0.0,
    val speedOpacity:Double=0.0,
    val speedCurve:Double=1.0,
    val textureEnabled:Boolean=false,
    val textureKind:String="paper",
    val textureScale:Double=1.0,
    val textureBlend:String="multiply",
    val grainStrength:Double=0.0,val stabilization:Double?=null, val tipSource:AdvancedBrushSource?=null,val textureSource:AdvancedBrushSource?=null,
    val taper:Double?=null,val pressureEnabled:Boolean?=null
) {
    val hasPaperGeometry get()=taper!=null||pressureEnabled!=null
    fun isValid():Boolean = finite(size,.5,512.0)&&finite(angle,-180.0,180.0)&&finite(tiltAngle,0.0,180.0)&&
        finite(speedCurve,.25,4.0)&&finite(textureScale,.2,4.0)&&spacing>=.04&&roundness>=.05&&
        listOf(opacity,flow,smoothing,spacing,hardness,roundness,scatter,jitter,pressureSize,pressureOpacity,tiltSize,tiltOpacity,speedSize,speedOpacity,grainStrength).all{finite(it,0.0,1.0)}&&
        shape in AdvancedBrushCatalog.shapes&&textureKind in AdvancedBrushCatalog.textures&&textureBlend in AdvancedBrushCatalog.textureBlends&&
        (tipSource?.isValid()!=false && textureSource?.isValid()!=false) && (stabilization==null||finite(stabilization,0.0,1.0))&&(taper==null||finite(taper,0.0,1.0))&&pressureCurve.size==4&&pressureCurve.all{finite(it,0.0,1.0)}&&pressureCurve.zipWithNext().all{it.first<=it.second}
}
data class AdvancedBrushProfile(
    val id:String,val name:String,val category:String,val subtitle:String,val baseToolId:String,
    val origin:String="built-in",val settings:AdvancedBrushSettings=AdvancedBrushSettings(),
    val presetColor:String?=null,val sourceBrushId:String?=null
){
    val hasPaperPresetMetadata get()=presetColor!=null||sourceBrushId!=null
    fun isValid()=validAdvancedId(id)&&name.length in 1..120&&category in AdvancedBrushCatalog.categories&&subtitle.length<=160&&
        DrawingCatalog.find(baseToolId)?.kind=="stroke"&&origin in setOf("built-in","custom","imported")&&settings.isValid()&&
        (presetColor==null||AdvancedColourMath.canonical(presetColor)==presetColor)&&(sourceBrushId==null||validAdvancedId(sourceBrushId))
}
data class AdvancedBrushCollection(val id:String=advancedId("set"),val name:String,val brushIds:List<String>){
    fun isValid()=validAdvancedId(id)&&name.length in 1..120&&brushIds.size in 1..128&&brushIds.distinct().size==brushIds.size&&brushIds.all(::validAdvancedId)
}
object AdvancedBrushCatalog{
    val paperProfileIds=setOf("advanced.paper-studio-pen","advanced.paper-fine-liner","advanced.paper-sumi-ink","advanced.paper-dry-ink","advanced.paper-felt-pen")
    val categories=listOf("Pencils & Graphite","Pens & Ink","Calligraphy","Painting","Watercolour","Oils & Acrylic","Charcoal & Chalk","Pastel","Textured","Effects","Spray & Particles","Nature","Pattern & Stamp","Custom")
    val shapes=listOf("round-soft","round-hard","square","diamond","star","grain","bristle","cloud","speckle","ring","leaf","flower","cross")
    val textures=listOf("paper","canvas","grain","fabric","chalk")
    val textureBlends=listOf("multiply","screen","overlay")
    private fun p(id:String,name:String,category:String,subtitle:String,tool:String,settings:AdvancedBrushSettings)=
        AdvancedBrushProfile("advanced."+id,name,category,subtitle,tool,"built-in",settings)
    val builtIns=listOf(
        p("studio-pencil","Studio Pencil","Pencils & Graphite","Graphite · Versatile","pencil.graphite",AdvancedBrushSettings(size=24.0,flow=0.9,spacing=0.12,hardness=0.62,shape="grain",grainStrength=0.66,pressureSize=0.78,tiltSize=0.65,textureEnabled=true,textureKind="paper")),
        p("soft-sketch","Soft Sketch","Pencils & Graphite","Pencil · Smooth","pencil.sketch",AdvancedBrushSettings(size=32.0,flow=0.49,spacing=0.1,hardness=0.32,shape="round-soft",grainStrength=0.57,pressureSize=0.72,tiltSize=0.55)),
        p("mechanical-pencil","Mechanical Pencil","Pencils & Graphite","Precise · Clean","pencil.mechanical",AdvancedBrushSettings(size=5.0,flow=1.0,spacing=0.08,hardness=0.94,shape="round-hard",pressureSize=0.22,pressureOpacity=0.08,grainStrength=0.0,textureEnabled=false)),
        p("textured-pencil","Textured Pencil","Pencils & Graphite","Rough · Natural","pencil.graphite",AdvancedBrushSettings(size=27.0,flow=0.69,spacing=0.16,hardness=0.47,shape="grain",grainStrength=0.82,textureEnabled=true,textureKind="canvas",roundness=0.72)),
        p("conte-pencil","Conte Pencil","Pencils & Graphite","Grainy · Artistic","pencil.charcoal",AdvancedBrushSettings(size=21.0,flow=0.74,spacing=0.17,hardness=0.68,shape="square",roundness=0.64,grainStrength=0.61,angle=22.0,textureEnabled=true,textureKind="paper")),
        p("graphite-wash","Graphite Wash","Pencils & Graphite","Soft · Shaded","pencil.sketch",AdvancedBrushSettings(size=58.0,flow=0.21,spacing=0.14,hardness=0.1,shape="round-soft",roundness=0.71,grainStrength=0.38,tiltSize=0.91,pressureOpacity=0.83)),
        p("graphite-2h","Graphite 2H","Pencils & Graphite","Fine · Firm","pencil.mechanical",AdvancedBrushSettings(size=9.0,flow=0.82,spacing=0.1,hardness=0.83,shape="grain",grainStrength=0.25,pressureSize=0.31)),
        p("graphite-6b","Graphite 6B","Pencils & Graphite","Dark · Broad","pencil.graphite",AdvancedBrushSettings(size=36.0,flow=0.95,spacing=0.09,hardness=0.55,shape="grain",grainStrength=0.46,tiltSize=0.81,roundness=0.75)),
        p("inking-pen","Inking Pen","Pens & Ink","Clean · Controlled","ink.fine",AdvancedBrushSettings(size=14.0,flow=1.0,spacing=0.08,hardness=0.96,shape="round-hard",pressureSize=0.65,pressureOpacity=0.02,grainStrength=0.0)),
        p("technical-pen","Technical Pen","Pens & Ink","Uniform · Fine","ink.fine",AdvancedBrushSettings(size=6.0,flow=1.0,spacing=0.05,hardness=1.0,shape="round-hard",pressureSize=0.0,pressureOpacity=0.0,tiltSize=0.0)),
        p("dip-nib","Dip Nib","Pens & Ink","Elastic · Tapered","ink.dip",AdvancedBrushSettings(size=19.0,flow=0.98,spacing=0.09,hardness=0.92,shape="diamond",roundness=0.49,rotateWithStroke=true,pressureSize=0.95,speedSize=0.26)),
        p("ink-brush","Ink Brush","Pens & Ink","Sweeping · Bold","ink.brush",AdvancedBrushSettings(size=44.0,flow=0.93,spacing=0.08,hardness=0.8,shape="bristle",roundness=0.54,rotateWithStroke=true,pressureSize=0.96,grainStrength=0.25)),
        p("broad-nib","Broad Nib","Calligraphy","Angular · Formal","ink.calligraphy",AdvancedBrushSettings(size=28.0,flow=0.99,shape="square",roundness=0.19,angle=36.0,rotateWithStroke=false,hardness=0.94,spacing=0.09,pressureSize=0.35)),
        p("italic-nib","Italic Nib","Calligraphy","Slanted · Expressive","ink.calligraphy",AdvancedBrushSettings(size=33.0,flow=0.97,shape="diamond",roundness=0.28,angle=-36.0,hardness=0.91,spacing=0.11,pressureSize=0.5)),
        p("brush-lettering","Brush Lettering","Calligraphy","Taper · Responsive","ink.brush",AdvancedBrushSettings(size=42.0,flow=0.96,shape="round-hard",roundness=0.47,rotateWithStroke=true,pressureSize=1.0,speedSize=0.47,hardness=0.86,spacing=0.07)),
        p("soft-round","Soft Round","Painting","Feathered · Airy","paint.gouache",AdvancedBrushSettings(size=72.0,flow=0.92,smoothing=0.76,spacing=0.12,hardness=0.42,shape="round-soft",jitter=0.08,rotateWithStroke=true,textureEnabled=true,textureKind="paper",grainStrength=0.38)),
        p("opaque-round","Opaque Round","Painting","Even · Matte","paint.gouache",AdvancedBrushSettings(size=49.0,flow=0.95,spacing=0.12,hardness=0.65,shape="round-hard",pressureSize=0.6,grainStrength=0.12)),
        p("flat-paint","Flat Paint","Painting","Flat · Sculptural","paint.acrylic",AdvancedBrushSettings(size=48.0,flow=0.91,spacing=0.13,hardness=0.83,shape="square",roundness=0.45,rotateWithStroke=true,grainStrength=0.17)),
        p("dry-gouache","Dry Gouache","Painting","Dry · Flecked","paint.gouache",AdvancedBrushSettings(size=46.0,flow=0.54,spacing=0.19,hardness=0.57,shape="bristle",grainStrength=0.8,textureEnabled=true,textureKind="canvas",scatter=0.08)),
        p("watercolour-wash","Watercolour Wash","Watercolour","Translucent · Diffuse","paint.watercolour",AdvancedBrushSettings(size=84.0,flow=0.13,spacing=0.18,hardness=0.14,shape="round-soft",grainStrength=0.28,textureEnabled=true,textureKind="paper",pressureOpacity=0.9)),
        p("wet-on-wet","Wet-on-Wet","Watercolour","Soft · Blooming","paint.watercolour",AdvancedBrushSettings(size=92.0,flow=0.12,spacing=0.25,hardness=0.08,shape="cloud",grainStrength=0.34,scatter=0.12,textureEnabled=true,textureKind="grain")),
        p("dry-watercolour","Dry Watercolour","Watercolour","Broken · Granulating","paint.watercolour",AdvancedBrushSettings(size=57.0,flow=0.34,spacing=0.22,hardness=0.46,shape="grain",grainStrength=0.75,textureEnabled=true,textureKind="paper")),
        p("oil-paint","Oil Paint","Oils & Acrylic","Rich · Bristled","paint.oil",AdvancedBrushSettings(size=53.0,flow=0.88,spacing=0.13,hardness=0.69,shape="bristle",roundness=0.69,rotateWithStroke=true,grainStrength=0.32)),
        p("flat-oil","Flat Oil","Oils & Acrylic","Heavy · Flat","paint.oil",AdvancedBrushSettings(size=64.0,flow=0.94,spacing=0.14,hardness=0.77,shape="bristle",roundness=0.37,rotateWithStroke=true,grainStrength=0.25)),
        p("acrylic-edge","Acrylic Edge","Oils & Acrylic","Crisp · Opaque","paint.acrylic",AdvancedBrushSettings(size=42.0,flow=1.0,spacing=0.07,hardness=0.96,shape="square",roundness=0.56,rotateWithStroke=true,grainStrength=0.05)),
        p("charcoal-stick","Charcoal Stick","Charcoal & Chalk","Rich · Expressive","pencil.charcoal",AdvancedBrushSettings(size=48.0,flow=0.75,spacing=0.15,hardness=0.54,shape="grain",roundness=0.72,grainStrength=0.77,tiltSize=0.72)),
        p("compressed-charcoal","Compressed Charcoal","Charcoal & Chalk","Deep · Bold","pencil.charcoal",AdvancedBrushSettings(size=38.0,flow=0.94,spacing=0.11,hardness=0.73,shape="square",roundness=0.63,grainStrength=0.57,textureEnabled=true,textureKind="paper")),
        p("charcoal-grain","Charcoal Grain","Charcoal & Chalk","Dust · Rough","pencil.charcoal",AdvancedBrushSettings(size=62.0,flow=0.43,spacing=0.24,hardness=0.35,shape="grain",grainStrength=0.93,scatter=0.11,textureEnabled=true,textureKind="chalk")),
        p("white-chalk","Chalk Block","Charcoal & Chalk","Dusty · Broken","texture.chalk",AdvancedBrushSettings(size=55.0,flow=0.73,spacing=0.17,hardness=0.67,shape="square",roundness=0.7,grainStrength=0.81,textureEnabled=true,textureKind="chalk")),
        p("soft-pastel","Soft Pastel","Pastel","Velvety · Powdered","texture.chalk",AdvancedBrushSettings(size=64.0,flow=0.56,spacing=0.13,hardness=0.31,shape="grain",grainStrength=0.59,textureEnabled=true,textureKind="paper")),
        p("oil-pastel","Oil Pastel","Pastel","Dense · Waxy","paint.oil",AdvancedBrushSettings(size=43.0,flow=0.87,spacing=0.17,hardness=0.63,shape="round-hard",grainStrength=0.35,textureEnabled=true,textureKind="canvas")),
        p("canvas-grain","Canvas Grain","Textured","Woven · Tactile","texture.canvas",AdvancedBrushSettings(size=49.0,flow=0.69,spacing=0.15,hardness=0.55,shape="round-hard",textureEnabled=true,textureKind="canvas",textureScale=1.2,grainStrength=0.71)),
        p("paper-grain","Paper Grain","Textured","Fine · Organic","texture.paper",AdvancedBrushSettings(size=37.0,flow=0.6,spacing=0.11,hardness=0.42,shape="grain",textureEnabled=true,textureKind="paper",textureScale=0.8,grainStrength=0.6)),
        p("fabric-thread","Fabric Thread","Textured","Crosswoven · Fine","texture.fabric",AdvancedBrushSettings(size=46.0,flow=0.76,spacing=0.18,hardness=0.6,shape="bristle",textureEnabled=true,textureKind="fabric",textureScale=1.7,grainStrength=0.47)),
        p("cloud-texture","Cloud Texture","Textured","Clouded · Soft","texture.grain",AdvancedBrushSettings(size=80.0,flow=0.26,spacing=0.22,hardness=0.2,shape="cloud",grainStrength=0.73,scatter=0.09,textureEnabled=true,textureKind="grain")),
        p("soft-airbrush","Soft Airbrush","Spray & Particles","Mist · Smooth","paint.watercolour",AdvancedBrushSettings(size=90.0,flow=0.11,spacing=0.11,hardness=0.02,shape="round-soft",grainStrength=0.04,pressureOpacity=0.9)),
        p("speckle-spray","Speckle Spray","Spray & Particles","Particles · Random","texture.grain",AdvancedBrushSettings(size=66.0,flow=0.62,spacing=0.36,hardness=0.82,shape="speckle",scatter=0.32,jitter=0.48,grainStrength=0.88)),
        p("fine-dust","Fine Dust","Spray & Particles","Fine · Sparse","texture.chalk",AdvancedBrushSettings(size=63.0,flow=0.41,spacing=0.32,hardness=0.38,shape="speckle",scatter=0.54,jitter=0.24,grainStrength=0.93)),
        p("luminous-dots","Luminous Dots","Effects","Halo · Beaded","paint.watercolour",AdvancedBrushSettings(size=55.0,flow=0.65,spacing=0.62,hardness=0.15,shape="ring",scatter=0.15,jitter=0.26)),
        p("shimmer","Shimmer","Effects","Faceted · Sparkling","texture.grain",AdvancedBrushSettings(size=36.0,flow=0.89,spacing=0.52,hardness=0.91,shape="star",scatter=0.2,jitter=0.63)),
        p("soft-glow","Soft Glow","Effects","Haze · Feathered","paint.watercolour",AdvancedBrushSettings(size=114.0,flow=0.09,spacing=0.21,hardness=0.04,shape="round-soft",grainStrength=0.14,textureEnabled=true,textureKind="grain",textureBlend="screen")),
        p("leaf-brush","Leaf Brush","Nature","Botanical · Sprig","paint.gouache",AdvancedBrushSettings(size=46.0,flow=0.82,spacing=0.78,hardness=0.87,shape="leaf",roundness=0.65,rotateWithStroke=true,jitter=0.18)),
        p("petal-brush","Petal Brush","Nature","Floral · Soft","paint.gouache",AdvancedBrushSettings(size=43.0,flow=0.7,spacing=0.76,hardness=0.51,shape="flower",roundness=0.94,rotateWithStroke=true,jitter=0.33)),
        p("foliage-mist","Foliage Mist","Nature","Clustered · Organic","texture.grain",AdvancedBrushSettings(size=63.0,flow=0.42,spacing=0.41,hardness=0.49,shape="leaf",scatter=0.42,jitter=0.79,grainStrength=0.45)),
        p("diamond-stamp","Diamond Stamp","Pattern & Stamp","Geometric · Repeat","ink.fine",AdvancedBrushSettings(size=34.0,flow=1.0,spacing=1.0,hardness=0.96,shape="diamond",pressureSize=0.1)),
        p("star-stamp","Star Stamp","Pattern & Stamp","Decorative · Repeat","paint.acrylic",AdvancedBrushSettings(size=40.0,flow=0.97,spacing=0.95,hardness=0.96,shape="star",rotateWithStroke=true)),
        p("cross-stamp","Cross Stamp","Pattern & Stamp","Hatched · Repeat","ink.fine",AdvancedBrushSettings(size=33.0,flow=0.91,spacing=0.91,hardness=0.92,shape="cross",angle=13.0,pressureSize=0.1)),
        p("dotted-border","Dotted Border","Pattern & Stamp","Even · Spaced","ink.fine",AdvancedBrushSettings(size=20.0,flow=1.0,spacing=1.0,hardness=1.0,shape="round-hard",pressureSize=0.0,pressureOpacity=0.0)),
        p("felt-marker","Felt Marker","Painting","Smooth · Firm","paint.acrylic",AdvancedBrushSettings(size=32.0,flow=0.74,spacing=0.11,hardness=0.83,shape="round-hard",roundness=0.48,angle=15.0,grainStrength=0.04)),
        p("paper-studio-pen","Studio pen","Pens & Ink","Clean · Tapered","ink.fine",AdvancedBrushSettings(size=6.0,flow=1.0,smoothing=0.65,spacing=0.12,hardness=0.97,shape="round-hard",pressureSize=0.75,pressureOpacity=0.02,taper=0.47)),
        p("paper-fine-liner","Fine liner","Pens & Ink","Precise · Uniform","ink.fine",AdvancedBrushSettings(size=3.0,flow=1.0,smoothing=0.56,spacing=0.06,hardness=1.0,shape="round-hard",pressureSize=0.0,pressureOpacity=0.0,tiltSize=0.0)),
        p("paper-sumi-ink","Sumi ink","Pens & Ink","Expressive · Wet","ink.brush",AdvancedBrushSettings(size=32.0,flow=0.82,smoothing=0.70,spacing=0.10,hardness=0.64,shape="bristle",roundness=0.58,rotateWithStroke=true,pressureSize=0.92,pressureOpacity=0.27,tiltSize=0.48,grainStrength=0.23,taper=0.81)),
        p("paper-dry-ink","Dry ink","Pens & Ink","Broken · Textured","ink.dip",AdvancedBrushSettings(size=18.0,flow=0.68,smoothing=0.56,spacing=0.17,hardness=0.82,shape="grain",roundness=0.74,scatter=0.04,jitter=0.12,pressureSize=0.62,pressureOpacity=0.2,textureEnabled=true,textureKind="paper",grainStrength=0.86,taper=0.30)),
        p("paper-felt-pen","Felt pen","Pens & Ink","Soft · Opaque","ink.fine",AdvancedBrushSettings(size=13.0,flow=0.94,smoothing=0.62,spacing=0.10,hardness=0.76,shape="round-hard",roundness=0.95,pressureSize=0.16,pressureOpacity=0.08,tiltSize=0.10,taper=0.14))
    )
}
data class AdvancedBrushState(
    val selectedId:String="advanced.studio-pencil",
    val draftSettings:AdvancedBrushSettings?=null,
    val custom:List<AdvancedBrushProfile> = emptyList(),
    val imported:List<AdvancedBrushProfile> = emptyList(),
    val favorites:List<String> = emptyList(),
    val recent:List<String> = emptyList(),
    val collections:List<AdvancedBrushCollection> = emptyList(),
    val draftSourceBrushId:String?=null
) {
    val hasPaperPresetMetadata get()=draftSourceBrushId!=null||(custom+imported).any{it.hasPaperPresetMetadata}
    val hasPaperGeometry get()=draftSettings?.hasPaperGeometry==true||(custom+imported).any{it.settings.hasPaperGeometry}||
        (listOf(selectedId)+listOfNotNull(draftSourceBrushId)+favorites+recent+collections.flatMap{it.brushIds}).any{it in AdvancedBrushCatalog.paperProfileIds}
    val allProfiles get()=AdvancedBrushCatalog.builtIns+custom+imported
    val savedSelectedProfile get()=allProfiles.find{it.id==selectedId}?:AdvancedBrushCatalog.builtIns.first()
    val selectedProfile get()=savedSelectedProfile.let{saved->
        val source=draftSourceBrushId?.let{id->allProfiles.firstOrNull{it.id==id}}
        saved.copy(baseToolId=source?.baseToolId?:saved.baseToolId,settings=draftSettings?:saved.settings,
            sourceBrushId=source?.id?:saved.sourceBrushId)
    }
    val editableCount get()=custom.size+imported.size
    fun isValid():Boolean{
        if(editableCount>128||custom.any{it.origin!="custom"||!it.isValid()}||imported.any{it.origin!="imported"||!it.isValid()}||
            draftSettings?.isValid()==false||favorites.size>256||recent.size>32||collections.size>32)return false
        val ids=allProfiles.map{it.id};val set=ids.toSet()
        return ids.size==set.size&&selectedId in set&&(draftSourceBrushId==null||draftSourceBrushId in set&&draftSettings!=null)&&favorites.distinct().size==favorites.size&&recent.distinct().size==recent.size&&
            (favorites+recent).all{it in set}&&collections.map{it.id}.distinct().size==collections.size&&collections.all{it.isValid()&&it.brushIds.all{b->b in set}}
    }
    fun selecting(id:String):AdvancedBrushState? {
        if(allProfiles.none{it.id==id})return null
        val chosen=if(id==selectedId)draftSettings else null
        return copy(selectedId=id,draftSettings=chosen,draftSourceBrushId=draftSourceBrushId.takeIf{id==selectedId},recent=(listOf(id)+recent.filter{it!=id}).take(32))
    }
    fun saved(name:String,asNew:Boolean,includeColor:Boolean?=null,selectedColor:String?=null):AdvancedBrushState?{
        val title=name.trim();if(title.isEmpty()||title.length>120)return null
        val current=selectedProfile
        val color=when(includeColor){
            true->selectedColor?.let(AdvancedColourMath::canonical)?:return null
            false->null
            null->current.presetColor
        }
        val source=draftSourceBrushId?:current.sourceBrushId?:current.id.takeIf{includeColor!=null&&current.origin!="custom"}
        val snapshot=current.copy(presetColor=color,sourceBrushId=source)
        val editable=custom.find{it.id==selectedId}
        val value=if(!asNew&&editable!=null)snapshot.copy(name=title)else
            snapshot.copy(id=advancedId("custom"),name=title,category="Custom",origin="custom")
        val next=if(editable?.id==value.id)custom.map{if(it.id==value.id)value else it}else custom+value
        return copy(custom=next,selectedId=value.id,draftSettings=null,draftSourceBrushId=null,recent=(listOf(value.id)+recent.filter{it!=value.id}).take(32)).takeIf{it.isValid()}
    }
    fun removing(id:String):AdvancedBrushState?{
        if((custom+imported).none{it.id==id}||draftSourceBrushId==id&&selectedId!=id)return null
        val next=copy(custom=custom.filterNot{it.id==id},imported=imported.filterNot{it.id==id},
            favorites=favorites-id,recent=recent-id,collections=collections.map{it.copy(brushIds=it.brushIds-id)}.filter{it.brushIds.isNotEmpty()})
        return if(selectedId==id)next.copy(selectedId=AdvancedBrushCatalog.builtIns.first().id,draftSettings=null,draftSourceBrushId=null)else next
    }
    fun addingCollection(name:String,brushIds:List<String>):AdvancedBrushState?{
        val set=AdvancedBrushCollection(name=name.trim(),brushIds=brushIds.distinct())
        return copy(collections=collections+set).takeIf{it.isValid()}
    }
    fun importing(pack:AdvancedBrushPack):AdvancedBrushState?{
        if(!pack.isValid()||editableCount+pack.profiles.size>128)return null
        val entries=pack.profiles.map{it.copy(id=advancedId("imported"),origin="imported")}
        val ids=pack.profiles.zip(entries).associate{it.first.id to it.second.id}
        val newSets=pack.collections.mapNotNull{set->val members=set.brushIds.mapNotNull{ids[it]}
            if(members.isEmpty())null else AdvancedBrushCollection(name=set.name,brushIds=members)}
        return copy(imported=imported+entries,collections=collections+newSets).takeIf{it.isValid()}
    }
}
data class AdvancedBrushPack(val schemaVersion:Int=1,val kind:String="grapsee-brush-pack",val profiles:List<AdvancedBrushProfile>,val collections:List<AdvancedBrushCollection> = emptyList()){
    val requiredSchemaVersion get()=if(profiles.any{it.settings.hasPaperGeometry||it.hasPaperPresetMetadata||it.id in AdvancedBrushCatalog.paperProfileIds})2 else 1
    fun normalizedSchema()=copy(schemaVersion=requiredSchemaVersion)
    fun isValid():Boolean{
        val ids=profiles.map{it.id}.toSet()
        return schemaVersion==requiredSchemaVersion&&kind=="grapsee-brush-pack"&&profiles.size in 1..128&&ids.size==profiles.size&&profiles.all{it.isValid()}&&
          collections.size<=32&&collections.map{it.id}.distinct().size==collections.size&&collections.all{it.isValid()&&it.brushIds.all{b->b in ids}}
    }
}
object AdvancedBrushCodec{
    const val maximumPackBytes=512*1024
    private fun obj(vararg values:Pair<String,Any?>)=JSONObject().apply{values.forEach{(key,value)->put(key,value?:JSONObject.NULL)}}
    private fun arr(values:Iterable<Any?>)=JSONArray().apply{values.forEach{put(it)}}
    private fun strings(a:JSONArray,max:Int):List<String>{require(a.length()<=max);return (0 until a.length()).map{a.getString(it)}}
    private fun <T> list(a:JSONArray,max:Int,read:(JSONObject)->T):List<T>{require(a.length()<=max);return (0 until a.length()).map{read(a.getJSONObject(it))}}
    fun settings(s:AdvancedBrushSettings):JSONObject=obj(
        "size" to s.size,
        "opacity" to s.opacity,
        "flow" to s.flow,
        "smoothing" to s.smoothing,
        "spacing" to s.spacing,
        "hardness" to s.hardness,
        "roundness" to s.roundness,
        "angle" to s.angle,
        "shape" to s.shape,
        "rotateWithStroke" to s.rotateWithStroke,
        "flipX" to s.flipX,
        "flipY" to s.flipY,
        "scatter" to s.scatter,
        "jitter" to s.jitter,
        "pressureSize" to s.pressureSize,
        "pressureOpacity" to s.pressureOpacity,
        "pressureCurve" to arr(s.pressureCurve),
        "tiltSize" to s.tiltSize,
        "tiltOpacity" to s.tiltOpacity,
        "tiltAngle" to s.tiltAngle,
        "speedSize" to s.speedSize,
        "speedOpacity" to s.speedOpacity,
        "speedCurve" to s.speedCurve,
        "textureEnabled" to s.textureEnabled,
        "textureKind" to s.textureKind,
        "textureScale" to s.textureScale,
        "textureBlend" to s.textureBlend,
        "grainStrength" to s.grainStrength
     ).apply{
        s.stabilization?.let{put("stabilization",it)}
        s.taper?.let{put("taper",it)};s.pressureEnabled?.let{put("pressureEnabled",it)}
        fun source(v:AdvancedBrushSource)=obj("width" to v.width,"height" to v.height,"alpha" to v.alpha)
        s.tipSource?.let{put("tipSource",source(it))};s.textureSource?.let{put("textureSource",source(it))}
    }
    private fun source(o:JSONObject,k:String):AdvancedBrushSource?{
        if(o.isNull(k))return null
        val v=o.getJSONObject(k);require(v.keys().asSequence().toSet()==setOf("width","height","alpha") && v.get("width") is Int && v.get("height") is Int && v.get("alpha") is String)
        return AdvancedBrushSource(v.getInt("width"),v.getInt("height"),v.getString("alpha")).also{require(it.isValid())}
    }
    fun settings(o:JSONObject):AdvancedBrushSettings=AdvancedBrushSettings(
        size=o.getDouble("size"),
        opacity=o.getDouble("opacity"),
        flow=o.getDouble("flow"),
        smoothing=o.getDouble("smoothing"),
        spacing=o.getDouble("spacing"),
        hardness=o.getDouble("hardness"),
        roundness=o.getDouble("roundness"),
        angle=o.getDouble("angle"),
        shape=o.getString("shape"),
        rotateWithStroke=o.getBoolean("rotateWithStroke"),
        flipX=o.getBoolean("flipX"),
        flipY=o.getBoolean("flipY"),
        scatter=o.getDouble("scatter"),
        jitter=o.getDouble("jitter"),
        pressureSize=o.getDouble("pressureSize"),
        pressureOpacity=o.getDouble("pressureOpacity"),
        pressureCurve=o.getJSONArray("pressureCurve").let{a->require(a.length()==4);(0 until 4).map{a.getDouble(it)}},
        tiltSize=o.getDouble("tiltSize"),
        tiltOpacity=o.getDouble("tiltOpacity"),
        tiltAngle=o.getDouble("tiltAngle"),
        speedSize=o.getDouble("speedSize"),
        speedOpacity=o.getDouble("speedOpacity"),
        speedCurve=o.getDouble("speedCurve"),
        textureEnabled=o.getBoolean("textureEnabled"),
        textureKind=o.getString("textureKind"),
        textureScale=o.getDouble("textureScale"),
        textureBlend=o.getString("textureBlend"),
        grainStrength=o.getDouble("grainStrength"),stabilization=if(o.isNull("stabilization"))null else o.getDouble("stabilization"),tipSource=source(o,"tipSource"),textureSource=source(o,"textureSource"),
        taper=if(o.isNull("taper"))null else (o.get("taper") as? Number?:error("Invalid taper")).toDouble(),
        pressureEnabled=if(o.isNull("pressureEnabled"))null else o.get("pressureEnabled") as? Boolean?:error("Invalid pressure setting")
    ).also{require(it.isValid())}
    fun profile(p:AdvancedBrushProfile)=obj("id" to p.id,"name" to p.name,"category" to p.category,"subtitle" to p.subtitle,
        "baseToolId" to p.baseToolId,"origin" to p.origin,"settings" to settings(p.settings)).apply{
        p.presetColor?.let{put("presetColor",it)};p.sourceBrushId?.let{put("sourceBrushId",it)}
    }
    fun profile(o:JSONObject)=AdvancedBrushProfile(o.getString("id"),o.getString("name"),o.getString("category"),o.getString("subtitle"),
        o.getString("baseToolId"),o.getString("origin"),settings(o.getJSONObject("settings")),
        if(o.isNull("presetColor"))null else (o.get("presetColor") as? String?:error("Invalid preset color")),
        if(o.isNull("sourceBrushId"))null else (o.get("sourceBrushId") as? String?:error("Invalid source brush"))).also{require(it.isValid())}
    private fun collection(c:AdvancedBrushCollection)=obj("id" to c.id,"name" to c.name,"brushIds" to arr(c.brushIds))
    private fun collection(o:JSONObject)=AdvancedBrushCollection(o.getString("id"),o.getString("name"),strings(o.getJSONArray("brushIds"),128))
    fun state(s:AdvancedBrushState)=obj("selectedId" to s.selectedId,"draftSettings" to s.draftSettings?.let(::settings),
        "custom" to arr(s.custom.map(::profile)),"imported" to arr(s.imported.map(::profile)),"favorites" to arr(s.favorites),
        "recent" to arr(s.recent),"collections" to arr(s.collections.map(::collection))).apply{s.draftSourceBrushId?.let{put("draftSourceBrushId",it)}}
    fun state(o:JSONObject)=AdvancedBrushState(o.getString("selectedId"),o.optJSONObject("draftSettings")?.let(::settings),
        list(o.getJSONArray("custom"),128,::profile),list(o.getJSONArray("imported"),128,::profile),
        strings(o.getJSONArray("favorites"),256),strings(o.getJSONArray("recent"),32),list(o.getJSONArray("collections"),32,::collection),
        if(o.isNull("draftSourceBrushId"))null else (o.get("draftSourceBrushId") as? String?:error("Invalid source brush"))).also{require(it.isValid())}
    fun encodePack(input:AdvancedBrushPack):String{
        require(input.schemaVersion in 1..2)
        val pack=input.normalizedSchema()
        require(pack.isValid());val json=obj("schemaVersion" to pack.schemaVersion,"kind" to pack.kind,"profiles" to arr(pack.profiles.map(::profile)),
            "collections" to arr(pack.collections.map(::collection))).toString()
        require(json.toByteArray(Charsets.UTF_8).size<=maximumPackBytes);return json
    }
    fun decodePack(json:String):AdvancedBrushPack{
        require(json.toByteArray(Charsets.UTF_8).size<=maximumPackBytes)
        val o=JSONObject(json);return AdvancedBrushPack(o.getInt("schemaVersion"),o.getString("kind"),
            list(o.getJSONArray("profiles"),128,::profile),list(o.getJSONArray("collections"),32,::collection)).also{require(it.isValid())}
    }
}
