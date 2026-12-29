package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.UUID
import kotlin.math.*

/** Only actual supplied landscape pages; old portrait tools keep their routes. */
enum class AdvancedDrawingPage(val id:String,val title:String,val categoryIds:Set<String>,val modern:Boolean=false) {
    BrushLibrary("brush-library","Brush & Pencil Library",setOf("pencils","ink","painting","textured","erasing")),
    BrushEditor("brush-editor","Advanced Brush Editor",emptySet()),
    ColourStudio("colour-studio","Colour Studio",setOf("colour")),
    Layers("layers","Layers & Compositing",setOf("layers")),
    Selection("selection","Selection & Masking",setOf("selection")),
    Shapes("shapes","Shapes & Geometry",setOf("shapes")),
    VectorPaths("vector-paths","Vector Path Editor",setOf("vector")),
    Transform("transform","Transformation & Alignment",setOf("transform")),
    Guides("guides","Rulers, Grids & Perspective",setOf("guides")),
    CanvasPaper("canvas-paper","Canvas & Paper Settings",setOf("canvas")),
    Typography("typography","Text & Calligraphy Studio",setOf("text")),
    Materials("materials","Materials, Textures & Stamps",setOf("materials")),
    Effects("effects","Image Editing & Effects",setOf("effects")),
    Diagrams("diagrams","Diagrams & Mind Maps",setOf("diagrams")),
    Stylus("stylus","Stylus & Gesture Settings",setOf("stylus"),true),
    Animation("animation","Animation & Timeline",setOf("animation"),true),
    ImportExport("import-export","Import & Export Studio",setOf("import-export"),true),
    Presets("presets","Custom Tool Presets",setOf("presets"),true);

    companion object {
        fun fromId(id:String?):AdvancedDrawingPage?=entries.firstOrNull{it.id==id}
        fun forCategory(id:String?):AdvancedDrawingPage?=entries.firstOrNull{id!=null && id in it.categoryIds}
    }
}

data class AdvancedRgb(val red:Int,val green:Int,val blue:Int)
data class AdvancedHsb(val hue:Double,val saturation:Double,val brightness:Double)

/** Real sRGB/HSB conversion. The painting engine's alpha remains separate. */
object AdvancedColourMath {
    private val hexPattern=Regex("#?[0-9a-fA-F]{6}")
    val harmonyModes=listOf("analogous","complementary","triadic","tetradic","split")
    val generatorStyles=listOf("warm-countryside","muted-botanical","cool-coast","night-bloom","neutral-ink","vivid-illustration")
    fun fromHex(hex:String):AdvancedRgb? {
        val s=hex.trim()
        if(!hexPattern.matches(s))return null
        val rgb=s.removePrefix("#").toIntOrNull(16)?:return null
        return AdvancedRgb((rgb ushr 16) and 255,(rgb ushr 8) and 255,rgb and 255)
    }
    fun fromRGB(red:Int,green:Int,blue:Int):String? {
        if(red !in 0..255||green !in 0..255||blue !in 0..255)return null
        return String.format(Locale.ROOT,"#%02X%02X%02X",red,green,blue)
    }
    fun canonical(hex:String):String?=fromHex(hex)?.let{fromRGB(it.red,it.green,it.blue)}
    private fun hueWrap(hue:Double):Double=((hue%360)+360)%360
    fun fromHSB(hue:Double,saturation:Double,brightness:Double):String? {
        if(!hue.isFinite()||hue !in 0.0..360.0||!saturation.isFinite()||saturation !in 0.0..1.0||
            !brightness.isFinite()||brightness !in 0.0..1.0)return null
        val h=hueWrap(hue)/60
        val chroma=brightness*saturation
        val x=chroma*(1-abs(h%2-1))
        val m=brightness-chroma
        val (r,g,b)=when(h.toInt()){
            0->Triple(chroma,x,0.0);1->Triple(x,chroma,0.0);2->Triple(0.0,chroma,x)
            3->Triple(0.0,x,chroma);4->Triple(x,0.0,chroma);else->Triple(chroma,0.0,x)
        }
        fun channel(c:Double)=((c+m)*255).roundToInt().coerceIn(0,255)
        return fromRGB(channel(r),channel(g),channel(b))
    }
    fun toHSB(hex:String):AdvancedHsb? {
        val rgb=fromHex(hex)?:return null
        val r=rgb.red/255.0;val g=rgb.green/255.0;val b=rgb.blue/255.0
        val hi=maxOf(r,g,b);val lo=minOf(r,g,b);val d=hi-lo
        val h=when{
            d==0.0->0.0
            hi==r->60*((g-b)/d)
            hi==g->60*((b-r)/d+2)
            else->60*((r-g)/d+4)
        }
        return AdvancedHsb(hueWrap(h),if(hi==0.0)0.0 else d/hi,hi)
    }
    private fun color(h:Double,s:Double,v:Double)=requireNotNull(fromHSB(hueWrap(h),s.coerceIn(0.0,1.0),v.coerceIn(0.0,1.0)))
    private fun variation(variant:Int):Double=(variant.coerceIn(0,4)-2)*.06
    fun harmony(hex:String,mode:String,variant:Int=0):List<String> {
        val base=toHSB(hex)?:return emptyList()
        val seed=canonical(hex)?:return emptyList()
        val modeId=mode.lowercase(Locale.ROOT)
        val offsets=when(modeId){
            "analogous"->listOf(-40.0,-20.0,0.0,20.0,40.0)
            "complementary"->listOf(0.0,0.0,180.0,180.0,180.0)
            "triadic"->listOf(0.0,120.0,240.0,120.0,240.0)
            "tetradic"->listOf(0.0,90.0,180.0,270.0,0.0)
            "split"->listOf(0.0,150.0,210.0,150.0,210.0)
            else->return emptyList()
        }
        val seedIndex=if(modeId=="analogous")2 else 0
        val sat=max(.24,base.saturation);val v=max(.35,base.brightness);val change=variation(variant)
        return offsets.mapIndexed{i,off->
            if(i==seedIndex)seed else color(base.hue+off,
                sat*listOf(.84,.60,1.0,.86,.68)[i]+change,
                v*listOf(.80,.98,.90,1.0,.70)[i]-change)
        }
    }
    /** Seeded style families are actual deterministic HSB transforms, not AI. */
    fun generatedPalette(seedHex:String,style:String,variant:Int=0):List<String> {
        val base=toHSB(seedHex)?:return emptyList()
        val h=base.hue;val shift=(variant.coerceIn(0,4)-2)*7.0
        val offsets:List<Double>;val sats:List<Double>;val values:List<Double>
        when(style){
            "warm-countryside"->{offsets=listOf(52.0,25.0,12.0,-3.0,-19.0);sats=listOf(.62,.26,.49,.69,.72);values=listOf(.44,.93,.85,.78,.60)}
            "muted-botanical"->{offsets=listOf(20.0,38.0,55.0,-9.0,-29.0);sats=listOf(.45,.39,.23,.30,.38);values=listOf(.40,.63,.82,.88,.55)}
            "cool-coast"->{offsets=listOf(135.0,155.0,180.0,199.0,225.0);sats=listOf(.48,.37,.22,.38,.48);values=listOf(.42,.68,.90,.78,.50)}
            "night-bloom"->{offsets=listOf(170.0,195.0,232.0,275.0,315.0);sats=listOf(.34,.48,.52,.42,.44);values=listOf(.25,.40,.54,.65,.77)}
            "neutral-ink"->{offsets=listOf(0.0,0.0,0.0,0.0,0.0);sats=listOf(.04,.06,.09,.12,.16);values=listOf(.12,.30,.52,.74,.92)}
            "vivid-illustration"->{offsets=listOf(0.0,72.0,144.0,216.0,288.0);sats=listOf(.80,.76,.87,.74,.83);values=listOf(.92,.84,.90,.76,.89)}
            else->return emptyList()
        }
        return offsets.indices.map{i->color(h+offsets[i]+shift,(sats[i]+(base.saturation-.5)*.14).coerceIn(0.0,1.0),
            (values[i]+(base.brightness-.65)*.12).coerceIn(0.0,1.0))}
    }
    val libraryPalettes=listOf(
        AdvancedPalette("builtin-lexora-classic","Lexora Classic",listOf("#657D5A","#9A9F69","#F3EBDD","#D9A251","#AC6042")),
        AdvancedPalette("builtin-countryside-dawn","Countryside Dawn",listOf("#6C8586","#E3CCA8","#D5AB72","#BF896C","#8A666B")),
        AdvancedPalette("builtin-night-bloom","Night Bloom",listOf("#85979B","#536A7A","#47425A","#684C58","#8C5556")),
        AdvancedPalette("builtin-quiet-ink","Quiet Ink",listOf("#171E21","#404A47","#7B827B","#C5C1AD","#F1E9D8")),
        AdvancedPalette("builtin-botanical-gold","Botanical Gold",listOf("#354B35","#6D8047","#A6A26B","#E7BC76","#C98357")),
        AdvancedPalette("builtin-paper-notebook","Notebook",listOf("#FC8A98","#EE9C60","#EDBD39","#6BC49A","#4CAABD","#6799E7","#7423D1","#A780F8","#CDADF1","#9F99D3","#555699","#353361","#164368","#285C81","#3FA9C8","#75C8DB","#7DDAB8","#388A79"))
    )
}
data class AdvancedPalette(val id:String=UUID.randomUUID().toString(),val name:String,val colors:List<String>) {
    fun isValid()=id.matches(Regex("[A-Za-z0-9._-]{1,80}"))&&name.isNotBlank()&&name.toByteArray(Charsets.UTF_8).size<=240&&
        colors.size in 2..18&&colors.distinct().size==colors.size&&colors.all{AdvancedColourMath.canonical(it)==it}
}
data class AdvancedColourState(val savedPalettes:List<AdvancedPalette> = emptyList(),val recentColors:List<String> = emptyList(),
    val activePaletteId:String?=null) {
    fun isValid()=savedPalettes.size<=64&&savedPalettes.map{it.id}.distinct().size==savedPalettes.size&&savedPalettes.all{it.isValid()}&&
        recentColors.size<=24&&recentColors.distinct().size==recentColors.size&&recentColors.all{AdvancedColourMath.canonical(it)==it}&&
        (activePaletteId==null||savedPalettes.any{it.id==activePaletteId})
    fun recording(hex:String):AdvancedColourState {
        val c=AdvancedColourMath.canonical(hex)?:return this
        return copy(recentColors=(listOf(c)+recentColors.filter{it!=c}).take(24))
    }
    fun adding(name:String,colors:List<String>,id:String=UUID.randomUUID().toString()):AdvancedColourState? {
        if(colors.size !in 2..18)return null
        val normalized=colors.map{AdvancedColourMath.canonical(it)?:return null}
        val p=AdvancedPalette(id,name.trim(),normalized)
        if(savedPalettes.size>=64||savedPalettes.any{it.id==id}||!p.isValid())return null
        return copy(savedPalettes=savedPalettes+p,activePaletteId=id)
    }
    fun removing(id:String):AdvancedColourState? {
        if(savedPalettes.none{it.id==id})return null
        return copy(savedPalettes=savedPalettes.filterNot{it.id==id},activePaletteId=activePaletteId?.takeUnless{it==id})
    }
    fun selecting(id:String):AdvancedColourState?=if(savedPalettes.any{it.id==id})copy(activePaletteId=id)else null
}
object AdvancedColourCodec {
    fun encode(state:AdvancedColourState):JSONObject {
        require(state.isValid())
        return JSONObject().put("savedPalettes",JSONArray(state.savedPalettes.map{p->
            JSONObject().put("id",p.id).put("name",p.name).put("colors",JSONArray(p.colors))
        })).put("recentColors",JSONArray(state.recentColors)).apply{state.activePaletteId?.let{put("activePaletteId",it)}}
    }
    fun decode(obj:JSONObject):AdvancedColourState {
        val palettes=obj.getJSONArray("savedPalettes");val recent=obj.getJSONArray("recentColors")
        require(palettes.length()<=64&&recent.length()<=24)
        val list=(0 until palettes.length()).map{i->
            val p=palettes.getJSONObject(i);val colors=p.getJSONArray("colors");require(colors.length() in 2..18)
            AdvancedPalette(p.getString("id"),p.getString("name"),(0 until colors.length()).map{colors.getString(it)})
        }
        val active=if(obj.isNull("activePaletteId"))null else obj.getString("activePaletteId")
        return AdvancedColourState(list,(0 until recent.length()).map{recent.getString(it)},active).also{require(it.isValid())}
    }
}

/** Real reference paper types. nil in legacy documents preserves old renderer. */
enum class AdvancedPaperSurface(val id:String,val title:String,val defaultHex:String) {
    Smooth("smooth","Smooth","#F5EBD5"), Textured("textured","Textured","#F1E2C9"),
    Watercolour("watercolour","Watercolour","#E9D6B3"), Toned("toned","Toned","#CFA772"),
    Kraft("kraft","Kraft","#BC9057"), Parchment("parchment","Parchment","#E2C48D"),
    Canvas("canvas","Canvas","#F0E0C0"), Linen("linen","Linen","#E9D8B5");
    companion object {fun fromId(id:String?):AdvancedPaperSurface?=entries.firstOrNull{it.id==id}}
}
data class AdvancedPaperDimensions(val width:Int,val height:Int)
object AdvancedPaperPresets {
    val ids=listOf("custom","a4","a3","square","16:9","4:3")
    fun valid(width:Int,height:Int)=width in 64..4096&&height in 64..4096&&width.toLong()*height<=16777216
    fun fromMillimetres(width:Double,height:Double,dpi:Int):AdvancedPaperDimensions? {
        if(!width.isFinite()||!height.isFinite()||width<=0||height<=0||dpi !in 36..1200)return null
        val w=width*dpi/25.4;val h=height*dpi/25.4
        if(!w.isFinite()||!h.isFinite()||w>4096.49||h>4096.49)return null
        val wi=w.roundToInt();val hi=h.roundToInt()
        return if(valid(wi,hi))AdvancedPaperDimensions(wi,hi)else null
    }
    fun fromId(id:String,dpi:Int):AdvancedPaperDimensions? = when(id){
        "a4"->fromMillimetres(297.0,210.0,dpi);"a3"->fromMillimetres(420.0,297.0,dpi)
        "square"->AdvancedPaperDimensions(1080,1080);"16:9"->AdvancedPaperDimensions(1920,1080)
        "4:3"->AdvancedPaperDimensions(1600,1200);else->null
    }
}
object AdvancedPaperTexture {
    private fun noise(x:Int,y:Int,salt:Int):Int {
        var n=x*374761393+y*668265263+salt*1442695041
        n=(n xor (n ushr 13))*1274126177
        return ((n xor (n ushr 16)) ushr 24)-128
    }
    private fun coarse(x:Int,y:Int,step:Int,side:Int,salt:Int):Int {
        // Seamless deterministic tile with bilinear integer interpolation.
        val cells=side/step
        val gx=x/step;val gy=y/step;val rx=x%step;val ry=y%step
        val a=noise(gx%cells,gy%cells,salt);val b=noise((gx+1)%cells,gy%cells,salt)
        val c=noise(gx%cells,(gy+1)%cells,salt);val d=noise((gx+1)%cells,(gy+1)%cells,salt)
        return (a*(step-rx)*(step-ry)+b*rx*(step-ry)+c*(step-rx)*ry+d*rx*ry)/(step*step)
    }
    /** Deterministic actual material tile; renderer repeats at native paper px. */
    fun tileArgb(surfaceId:String,backgroundHex:String,side:Int=128):IntArray? {
        val surface=AdvancedPaperSurface.fromId(surfaceId)?:return null
        val rgb=AdvancedColourMath.fromHex(backgroundHex)?:return null
        if(side !in setOf(64,128,256))return null
        return IntArray(side*side){i->
            val x=i%side;val y=i/side
            val n=noise(x,y,1);val c=coarse(x,y,16,side,3);val m=coarse(x,y,8,side,5)
            val z=when(surface){
                AdvancedPaperSurface.Smooth->0
                AdvancedPaperSurface.Textured->n/10+m/20
                AdvancedPaperSurface.Watercolour->c/12+m/9+n/12
                AdvancedPaperSurface.Toned->c/10+n/24
                AdvancedPaperSurface.Kraft->c/9+n/11+(if((x+y*3)%7==0)-9 else 2)
                AdvancedPaperSurface.Parchment->c/7+m/14+n/20
                AdvancedPaperSurface.Canvas->n/18+(if((x%4<2)==(y%4<2))8 else -8)
                AdvancedPaperSurface.Linen->n/18+(if(x%4==0)-11 else 2)+(if(y%8==0)-5 else 1)
            }
            val r=(rgb.red+z).coerceIn(0,255);val g=(rgb.green+z).coerceIn(0,255);val b=(rgb.blue+z).coerceIn(0,255)
            (255 shl 24) or (r shl 16) or (g shl 8) or b
        }
    }
}

/** Deterministic alpha-weighted, OKLab clustered colours chosen from actual artwork pixels.
 * A bounded 512px preview of the composition is intentional; this never changes document pixels. */
object AdvancedArtworkPalette{
    private data class Lab(val l:Double,val a:Double,val b:Double){
        fun distance(o:Lab)=(l-o.l)*(l-o.l)+(a-o.a)*(a-o.a)+(b-o.b)*(b-o.b)
    }
    private fun linear(v:Double)=if(v<=.04045)v/12.92 else Math.pow((v+.055)/1.055,2.4)
    private fun lab(r:Double,g:Double,b:Double):Lab{
        val x=linear(r/255);val y=linear(g/255);val z=linear(b/255)
        val l=Math.cbrt(.4122214708*x+.5363325363*y+.0514459929*z)
        val m=Math.cbrt(.2119034982*x+.6806995451*y+.1073969566*z)
        val s=Math.cbrt(.0883024619*x+.2817188376*y+.6299787005*z)
        return Lab(.2104542553*l+.7936177850*m-.0040720468*s,1.9779984951*l-2.4285922050*m+.4505937099*s,.0259040371*l+.7827717662*m-.8086757660*s)
    }
    private fun index(rgb:Int)=((rgb ushr 19)and 31)*1024+((rgb ushr 11)and 31)*32+((rgb ushr 3)and 31)
    private data class Bin(val key:Int,val weight:Long,val r:Double,val g:Double,val b:Double,val lab:Lab)
    fun extract(pixels:IntArray,width:Int,height:Int,count:Int=5):List<String>{
        require(width in 1..512&&height in 1..512&&pixels.size==width*height&&count in 2..12){"Palette extraction needs a bounded 512-pixel artwork preview and 2–12 colors."}
        val weights=LongArray(32768);val rs=LongArray(32768);val gs=LongArray(32768);val bs=LongArray(32768)
        for(p in pixels){val alpha=p ushr 24;if(alpha<32)continue;val k=index(p);weights[k]+=alpha.toLong();rs[k]+=alpha.toLong()*((p ushr 16)and 255);gs[k]+=alpha.toLong()*((p ushr 8)and 255);bs[k]+=alpha.toLong()*(p and 255)}
        val bins=weights.indices.filter{weights[it]>0}.map{k->val w=weights[k];val r=rs[k].toDouble()/w;val g=gs[k].toDouble()/w;val b=bs[k].toDouble()/w;Bin(k,w,r,g,b,lab(r,g,b))}
        if(bins.isEmpty())return emptyList()
        val clusters=minOf(count,bins.size)
        val centers=mutableListOf(bins.maxBy{it.weight}.lab)
        while(centers.size<clusters){val seed=bins.maxBy{bin->centers.minOf{it.distance(bin.lab)}*kotlin.math.sqrt(bin.weight.toDouble())};centers.add(seed.lab)}
        val assignment=IntArray(bins.size)
        fun assign(){for(i in bins.indices){val p=bins[i].lab;assignment[i]=centers.indices.minBy{centers[it].distance(p)}}}
        repeat(10){assign();val l=DoubleArray(clusters);val a=DoubleArray(clusters);val b=DoubleArray(clusters);val w=LongArray(clusters)
            for(i in bins.indices){val c=assignment[i];val v=bins[i];w[c]+=v.weight;l[c]+=v.lab.l*v.weight;a[c]+=v.lab.a*v.weight;b[c]+=v.lab.b*v.weight}
            for(c in centers.indices)if(w[c]>0)centers[c]=Lab(l[c]/w[c],a[c]/w[c],b[c]/w[c])
        };assign()
        val binByKey=bins.associateBy{it.key};val bestRgb=IntArray(32768){-1};val bestDist=DoubleArray(32768){Double.POSITIVE_INFINITY}
        // Choose a real source color in every bin, not an invented centroid color.
        for(p in pixels){if(p ushr 24<32)continue;val rgb=p and 0xffffff;val k=index(rgb);val b=binByKey.getValue(k)
            val dr=((rgb ushr 16)and 255)-b.r;val dg=((rgb ushr 8)and 255)-b.g;val db=(rgb and 255)-b.b;val d=dr*dr+dg*dg+db*db
            if(d<bestDist[k]||(d==bestDist[k]&&(bestRgb[k]==-1||rgb<bestRgb[k]))){bestRgb[k]=rgb;bestDist[k]=d}
        }
        val coverage=LongArray(clusters);val chosen=IntArray(clusters){-1};val score=DoubleArray(clusters){Double.POSITIVE_INFINITY}
        for(i in bins.indices){val bin=bins[i];val c=assignment[i];coverage[c]+=bin.weight;val rgb=bestRgb[bin.key];val d=lab(((rgb ushr 16)and 255).toDouble(),((rgb ushr 8)and 255).toDouble(),(rgb and 255).toDouble()).distance(centers[c])
            if(d<score[c]||(d==score[c]&&(chosen[c]==-1||rgb<chosen[c]))){score[c]=d;chosen[c]=rgb}}
        return centers.indices.filter{chosen[it]>=0}.sortedWith(compareByDescending<Int>{coverage[it]}.thenBy{chosen[it]}).map{"#%06X".format(java.util.Locale.ROOT,chosen[it])}.distinct()
    }
}
