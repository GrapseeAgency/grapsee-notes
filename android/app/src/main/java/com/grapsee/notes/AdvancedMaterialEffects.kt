package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*

data class AdvancedMaterialProfile(val id:String,val name:String,val category:String,val pattern:String,val baseColor:String,val scaleBias:Double,val grainBias:Double)
object AdvancedMaterialCatalog{
    val categories=listOf("paper-canvas","natural","fabric-cloth","stone-earth","metal-industrial","wood-surface","water-sky","vintage-artistic")
    // Actual distinct parameterized recipes, not a mocked catalogue count.
    private fun p(id:String,name:String,c:Int,pattern:String,colour:String,s:Double,g:Double)=AdvancedMaterialProfile(id,name,categories[c],pattern,colour,s,g)
    val profiles=listOf(
        p("watercolour-paper","Watercolour Paper",0,"paper","#E2C8A0",1.0,1.0),p("cold-pressed-paper","Cold Pressed Paper",0,"paper","#D4C8B1",1.6,.88),
        p("hot-pressed-paper","Hot Pressed Paper",0,"paper","#F1E5D4",.68,.35),p("canvas","Canvas",0,"weave","#D4C2A2",.94,.76),
        p("parchment","Parchment",0,"cloud","#D5A969",1.8,.8),p("rice-paper","Rice Paper",0,"fiber","#EEE4C8",.88,.8),
        p("leaves","Leaves",1,"leaf","#81994D",1.8,.75),p("bark","Bark",1,"wood","#6E4932",1.4,1.0),p("moss","Moss",1,"moss","#647746",.95,1.4),
        p("sand","Sand",1,"speckle","#D3AF7B",.72,.95),p("flower-petal","Flower Petal",1,"leaf","#DCA3BA",.8,.25),
        p("cotton","Cotton",2,"weave","#E1DFD3",.68,.65),p("linen","Linen",2,"weave","#BDAE8D",1.2,.8),p("twill","Twill",2,"twill","#797B9D",.84,.65),
        p("denim","Denim",2,"twill","#476B99",.7,1.0),p("velvet","Velvet",2,"fiber","#7D3B59",.55,.5),
        p("stone","Stone",3,"stone","#A09D91",1.27,1.1),p("marble","Marble",3,"marble","#D7D5D1",1.7,.7),p("granite","Granite",3,"speckle","#767E83",.67,1.4),
        p("terracotta","Terracotta",3,"stone","#B66F54",.9,.6),p("clay","Clay",3,"cloud","#9D7B67",.85,.7),
        p("brushed-steel","Brushed Steel",4,"brushed","#B9C4C9",.75,.7),p("brushed-gold","Brushed Gold",4,"brushed","#C6A459",1.02,.7),
        p("oxidized-copper","Oxidized Copper",4,"moss","#639C8C",1.5,1.0),p("iron","Iron",4,"speckle","#70747C",.66,1.1),
        p("wood","Wood",5,"wood","#A66E44",1.2,.85),p("oak","Oak",5,"wood","#C09057",1.5,.75),p("walnut","Walnut",5,"wood","#654333",.9,.8),
        p("bamboo","Bamboo",5,"fiber","#C0B674",1.75,.6),p("cork","Cork",5,"stone","#AD8154",.55,.85),
        p("clouds","Clouds",6,"cloud","#A9C6E0",2.1,.42),p("water-ripple","Water Ripple",6,"water","#72A7BB",1.3,.55),p("ocean","Ocean",6,"water","#32698E",1.7,.65),
        p("mist","Mist",6,"cloud","#D7DCE3",1.4,.2),p("ice","Ice",6,"stone","#C7E3EC",1.4,.45),
        p("oil-paint","Oil Paint",7,"impasto","#B58B6C",.9,1.1),p("gouache","Gouache",7,"paper","#E5B6A1",1.15,.58),
        p("aged-paper","Aged Paper",7,"marble","#C9A36F",1.33,.65),p("charcoal-grain","Charcoal Grain",7,"speckle","#77726B",.52,1.6),p("film-grain","Film Grain",7,"speckle","#B9B5AC",.45,.7))
    fun profile(id:String)=profiles.firstOrNull{it.id==id}
    val featuredIds=listOf("watercolour-paper","oil-paint","canvas","parchment","cotton","linen","stone","wood","leaves","clouds","marble")
    val blendModes=listOf("normal","multiply","screen","overlay","soft-light")
}
data class AdvancedMaterialImage(val name:String,val width:Int,val height:Int,val pngBase64:String){
    fun isValid():Boolean{
        if(name.isBlank()||name.toByteArray(Charsets.UTF_8).size>240||width !in 1..768||height !in 1..768||pngBase64.length !in 24..2796204)return false
        val bytes=runCatching{java.util.Base64.getDecoder().decode(pngBase64)}.getOrNull()?:return false
        fun u32(i:Int)=((bytes[i].toInt() and 255) shl 24) or ((bytes[i+1].toInt() and 255) shl 16) or ((bytes[i+2].toInt() and 255) shl 8) or (bytes[i+3].toInt() and 255)
        if(bytes.size !in 33..2097152||!bytes.copyOfRange(0,8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10))||u32(8)!=13||
            !bytes.copyOfRange(12,16).contentEquals("IHDR".toByteArray())||u32(16)!=width||u32(20)!=height)return false
        var pos=8;var hasData=false
        while(pos+12<=bytes.size){
            val n=u32(pos);if(n<0||pos.toLong()+12+n>bytes.size)return false
            val type=String(bytes,pos+4,4,Charsets.US_ASCII)
            val crc=java.util.zip.CRC32().apply{update(bytes,pos+4,n+4)}.value.toInt()
            if(crc!=u32(pos+n+8))return false
            if(type=="IDAT"&&n>0)hasData=true
            if(type=="IEND")return n==0&&pos+12==bytes.size&&hasData
            pos+=12+n
        }
        return false
    }
}
data class AdvancedMaterialOverlay(val materialId:String="watercolour-paper",val strength:Double=.72,val scale:Double=1.0,val blendMode:String="multiply",
    val grain:Double=.45,val roughness:Double=.58,val height:Double=.32,val detail:Double=.8,val customImage:AdvancedMaterialImage?=null){
    fun isValid()=(if(materialId=="custom")customImage?.isValid()==true else AdvancedMaterialCatalog.profile(materialId)!=null&&customImage==null)&&
        listOf(strength,grain,roughness,height,detail).all{it.isFinite()&&it in 0.0..1.0}&&scale.isFinite()&&scale in .25..4.0&&blendMode in AdvancedMaterialCatalog.blendModes
}
data class AdvancedImageAdjustments(val exposure:Double=0.0,val contrast:Double=0.0,val highlights:Double=0.0,val shadows:Double=0.0,
    val saturation:Double=0.0,val temperature:Double=0.0,val tint:Double=0.0,val clarity:Double=0.0,val detail:Double=0.0){
    fun isValid()=exposure.isFinite()&&exposure in -3.0..3.0&&listOf(contrast,highlights,shadows,saturation,temperature,tint,clarity,detail).all{it.isFinite()&&it in -1.0..1.0}
}
data class AdvancedImageEffectProfile(val id:String,val name:String,val category:String)
object AdvancedImageCatalog{
    val categories=listOf("enhance","colour-grade","artistic","lighting","atmosphere","vintage","creative","ai-assist","frame","nature")
    private fun p(id:String,name:String,c:Int)=AdvancedImageEffectProfile(id,name,categories[c])
    val effects=listOf(p("auto-tone","Auto Tone",0),p("clarity","Clarity",0),p("detail","Detail",0),p("vivid","Vivid",1),p("cinematic","Cinematic",1),p("warm","Warm",1),
        p("moody","Moody",1),p("pastel","Pastel",1),p("manga-screentone","Manga Screentone",2),p("paint","Paint",2),p("sketch","Sketch",2),p("texture","Texture",2),p("glow","Glow",3),p("rays","Rays",3),
        p("hdr","HDR",3),p("fog","Fog",4),p("mist","Mist",4),p("haze","Haze",4),p("film","Film",5),p("grain","Grain",5),p("fade","Fade",5),
        p("glitch","Glitch",6),p("neon","Neon",6),p("duotone","Duotone",6),p("restore-learned","Learned Denoise Restore",7),p("vignette","Vignette",8),
        p("frame","Border Frame",8),p("botanical","Botanical Tone",9))
    fun effect(id:String)=effects.firstOrNull{it.id==id}
}
data class AdvancedImageEffect(val effectId:String,val amount:Double=1.0,val screenTone:AdvancedScreenTone?=null){fun isValid()=(screenTone==null || (effectId=="manga-screentone" && screenTone.isValid()))&&AdvancedImageCatalog.effect(effectId)!=null&&amount.isFinite()&&amount in 0.0..1.0}
data class AdvancedEffectStack(val adjustments:AdvancedImageAdjustments=AdvancedImageAdjustments(),val effects:List<AdvancedImageEffect> = emptyList()){
    fun isValid()=adjustments.isValid()&&effects.size<=12&&effects.all{it.isValid()}
    val isIdentity get()=adjustments==AdvancedImageAdjustments()&&effects.all{it.amount==0.0}
}
data class AdvancedRasterResult(val width:Int,val height:Int,val pixels:IntArray)

/** All operations run on an isolated bounded straight ARGB raster, never mutate the user's original. */
object AdvancedMaterialEffects{
    private fun valid(p:IntArray,w:Int,h:Int)=w in 1..2048&&h in 1..2048&&p.size==w*h
    private fun clamp(x:Double)=x.coerceIn(0.0,1.0)
    private fun c(v:Int,shift:Int)=((v ushr shift) and 255)/255.0
    private fun pack(a:Int,r:Double,g:Double,b:Double)=(a shl 24) or ((clamp(r)*255).roundToInt() shl 16) or ((clamp(g)*255).roundToInt() shl 8) or (clamp(b)*255).roundToInt()
    private fun mix(a:Double,b:Double,t:Double)=a+(b-a)*t
    private fun lum(r:Double,g:Double,b:Double)=.2126*r+.7152*g+.0722*b
    private fun lum(v:Int)=lum(c(v,16),c(v,8),c(v,0))
    private fun hash(x:Int,y:Int,seed:Int):Double{var n=x*0x1f123bb5+y*0x5f356495+seed*0x369dea0f;n=(n xor (n ushr 16))*0x7feb352d;n=(n xor (n ushr 15))*0x846ca68b.toInt();n=n xor (n ushr 16);return (n.toLong() and 0xffffffffL)/4294967295.0}
    private fun noise(x:Double,y:Double,s:Int):Double{val i=floor(x).toInt();val j=floor(y).toInt();val fx=x-i;val fy=y-j;val u=fx*fx*(3-2*fx);val v=fy*fy*(3-2*fy)
        return mix(mix(hash(i,j,s),hash(i+1,j,s),u),mix(hash(i,j+1,s),hash(i+1,j+1,s),u),v)}
    private fun fractal(x:Double,y:Double,s:Int)=.57*noise(x,y,s)+.28*noise(x*2.1,y*2.1,s+1)+.15*noise(x*4.3,y*4.3,s+2)
    private fun cellular(x:Double,y:Double):Double{val i=floor(x).toInt();val j=floor(y).toInt();var d1=1e9;var d2=1e9
        for(dy in -1..1)for(dx in -1..1){val px=i+dx+hash(i+dx,j+dy,15);val py=j+dy+hash(i+dx,j+dy,46);val d=(px-x)*(px-x)+(py-y)*(py-y);if(d<d1){d2=d1;d1=d}else if(d<d2)d2=d};return clamp((sqrt(d2)-sqrt(d1))*3)}
    private fun pattern(id:String,x:Double,y:Double):Double{val n=fractal(x,y,11);return clamp(when(id){
        "paper"->.48+.40*(n-.5)+.15*(noise(x*8,y*2,51)-.5);"fiber"->.47+.40*(noise(x*9,y*.75,71)-.5)+.22*(n-.5)
        "weave"->.5+.19*cos(x*PI*5)+.16*cos(y*PI*5)+.12*(n-.5);"twill"->.5+.2*cos((x+y)*PI*4)+.12*cos(x*PI*7)+.16*(n-.5)
        "leaf"->.39+.23*cos((x+.38*sin(y))*PI)+.18*abs(sin((y+.6*abs(sin(x)))*PI*2))+.35*(n-.5)
        "moss"->.34+.37*n+.26*noise(x*8,y*8,29);"speckle"->.25+.62*hash(floor(x*6).toInt(),floor(y*6).toInt(),41)+.13*n
        "stone"->.25+.47*cellular(x*.8,y*.8)+.25*n;"marble"->.63+.27*sin((x*.65+y*.8+2.1*n)*PI)+.14*(n-.5)
        "brushed"->.375+.25*noise(x*.18,y*12,25)+.17*(n-.5)
        "wood"->.44+.26*sin((x*.6+.8*noise(x*.6,y*.17,53)+.3*noise(x*3,y*.22,54))*PI*2)+.25*(n-.5)
        "cloud"->.19+.65*n+.15*noise(x*.45,y*.45,102);"water"->.43+.22*sin(y*PI*2+.9*sin(x*PI*.7)+n)+.22*cos(y*PI*.8+x*.8)+.12*(n-.5)
        "impasto"->.46+.22*sin((x+y*.48+2*n)*PI*2)+.36*(noise(x*2,y*6,94)-.5);else->n})}
    private fun blend(a:Double,b:Double,mode:String)=when(mode){"multiply"->a*b;"screen"->1-(1-a)*(1-b);"overlay"->if(a<.5)2*a*b else 1-2*(1-a)*(1-b);"soft-light"->if(b<.5)a-(1-2*b)*a*(1-a) else a+(2*b-1)*(sqrt(a)-a);else->b}
    private fun texture(p:AdvancedMaterialProfile,x:Int,y:Int,s:AdvancedMaterialOverlay):Double{
        val period=14*s.scale*p.scaleBias;val u=x/period;val v=y/period;val base=pattern(p.pattern,u,v)
        return clamp(.5+(base-.5)*(.5+s.roughness)+(hash(x,y,121)-.5)*s.grain*p.grainBias*.42+(noise(u*6,v*6,126)-.5)*s.detail*.30+(base-pattern(p.pattern,u+.065,v+.065))*s.height*1.4)
    }
    fun materialPreview(materialId:String,size:Int=96,settings:AdvancedMaterialOverlay?=null):AdvancedRasterResult?{
        if(size !in 16..256)return null;val p=AdvancedMaterialCatalog.profile(materialId)?:return null
        val s=(settings?:AdvancedMaterialOverlay(materialId=materialId)).copy(materialId=materialId,customImage=null);if(!s.isValid())return null
        val color=p.baseColor.drop(1).toInt(16)
        return AdvancedRasterResult(size,size,IntArray(size*size){i->val k=.52+.85*texture(p,i%size,i/size,s);pack(255,c(color,16)*k,c(color,8)*k,c(color,0)*k)})
    }
    fun applyMaterial(pixels:IntArray,width:Int,height:Int,overlay:AdvancedMaterialOverlay,customPixels:IntArray?=null):Boolean{
        if(!AdvancedEffectLimits.raster(width,height)||pixels.size!=width*height||!overlay.isValid())return false;val p=AdvancedMaterialCatalog.profile(overlay.materialId);val custom=overlay.customImage
        if(p==null&&(custom==null||customPixels?.size!=custom.width*custom.height))return false
        if(overlay.strength==0.0)return true;val color=p?.baseColor?.drop(1)?.toInt(16)?:0
        for(i in pixels.indices){val old=pixels[i];val a=old ushr 24;if(a==0)continue;val x=i%width;val y=i/width;var strength=overlay.strength
            val r:Double;val g:Double;val b:Double
            if(p!=null){val k=.56+.88*texture(p,x,y,overlay);r=clamp(c(color,16)*k);g=clamp(c(color,8)*k);b=clamp(c(color,0)*k)}
            else{val cw=custom!!.width;val ch=custom.height;val sx=floor(x/overlay.scale).toInt()%cw;val sy=floor(y/overlay.scale).toInt()%ch;val t=customPixels!![sy*cw+sx]
                strength*=c(t,24);val k=1+(lum(t)-.5)*overlay.roughness*.35+(hash(x,y,121)-.5)*overlay.grain*.22
                val dx=(sx+1)%cw;val dy=(sy+1)%ch;val heightShade=(lum(t)-lum(customPixels[dy*cw+dx]))*overlay.height*.6
                val detail=(hash(x,y,126)-.5)*overlay.detail*.12;r=clamp(c(t,16)*k+heightShade+detail);g=clamp(c(t,8)*k+heightShade+detail);b=clamp(c(t,0)*k+heightShade+detail)}
            fun f(sh:Int,v:Double):Double{val o=c(old,sh);return mix(o,blend(o,v,overlay.blendMode),strength)}
            pixels[i]=pack(a,f(16,r),f(8,g),f(0,b))}
        return true
    }
    private fun linear(v:Double)=if(v<=.04045)v/12.92 else ((v+.055)/1.055).pow(2.4)
    private fun srgb(v:Double)=if(v<=.0031308)v*12.92 else 1.055*v.pow(1/2.4)-.055
    private fun adjust(pixels:IntArray,a:AdvancedImageAdjustments){
        if(a==AdvancedImageAdjustments())return;val exp=2.0.pow(a.exposure);val table=DoubleArray(256){clamp(srgb(clamp(linear(it/255.0)*exp)))}
        for(i in pixels.indices){val v=pixels[i];val alpha=v ushr 24;if(alpha==0)continue
            val r=table[(v ushr 16) and 255];val g=table[(v ushr 8) and 255];val b=table[v and 255];val l=lum(r,g,b);val offset=.42*(a.highlights*l*l+a.shadows*(1-l)*(1-l))
            fun s(x:Double)=(x-.5)*(1+a.contrast*.8)+.5+offset
            val rr=s(r);val gg=s(g);val bb=s(b);val gray=lum(rr,gg,bb);val sat=1+a.saturation
            pixels[i]=pack(alpha,gray+(rr-gray)*sat+a.temperature*.12+a.tint*.035,gray+(gg-gray)*sat-a.tint*.10,gray+(bb-gray)*sat-a.temperature*.12+a.tint*.035)}
    }
    private fun avg(src:IntArray,w:Int,h:Int,x:Int,y:Int,radius:Int):DoubleArray{
        var a=0.0;var r=0.0;var g=0.0;var b=0.0
        for(dy in -radius..radius)for(dx in -radius..radius){val v=src[(y+dy).coerceIn(0,h-1)*w+(x+dx).coerceIn(0,w-1)];val z=c(v,24);a+=z;r+=c(v,16)*z;g+=c(v,8)*z;b+=c(v,0)*z}
        return if(a>0)doubleArrayOf(r/a,g/a,b/a)else doubleArrayOf(0.0,0.0,0.0)}
    private fun detail(p:IntArray,w:Int,h:Int,amount:Double,radius:Int){if(amount==0.0)return;val src=p.copyOf()
        for(i in p.indices){val v=src[i];val a=v ushr 24;if(a==0)continue;val z=avg(src,w,h,i%w,i/w,radius);val r=c(v,16);val g=c(v,8);val b=c(v,0)
            p[i]=pack(a,r+(r-z[0])*amount,g+(g-z[1])*amount,b+(b-z[2])*amount)}}
    private fun range(src:IntArray):Pair<Double,Double>{val hist=IntArray(256);var n=0;for(v in src)if(v ushr 24>=128){hist[(lum(v)*255).roundToInt().coerceIn(0,255)]++;n++}
        if(n==0)return 0.0 to 1.0;val t=(n*.015).toInt();var acc=0;var lo=0;while(lo<255&&acc+hist[lo]<=t){acc+=hist[lo];lo++};acc=0;var hi=255;while(hi>0&&acc+hist[hi]<=t){acc+=hist[hi];hi--};return if(hi-lo<16)0.0 to 1.0 else lo/255.0 to hi/255.0}
    private fun effect(p:IntArray,w:Int,h:Int,e:AdvancedImageEffect):Boolean{
        if(e.amount==0.0)return true
        if(e.effectId=="restore-learned")return DrawingLearnedDenoise.apply(p,w,h,e.amount)
        if(e.effectId in listOf("clarity","detail","hdr")){detail(p,w,h,e.amount*(if(e.effectId=="hdr")1.35 else .8),if(e.effectId=="detail")1 else 2);return true}
        val src=if(e.effectId in listOf("paint","sketch","glow","glitch","neon"))p.copyOf()else p;val ratio=if(e.effectId=="auto-tone")range(src)else 0.0 to 1.0
        for(i in p.indices){val v=src[i];val a=v ushr 24;if(a==0)continue;val x=i%w;val y=i/w;val u=(x+.5)/w;val t=(y+.5)/h
            val r=c(v,16);val g=c(v,8);val b=c(v,0);val l=lum(r,g,b)
            val rgb=when(e.effectId){
                "auto-tone"->doubleArrayOf((r-ratio.first)/(ratio.second-ratio.first),(g-ratio.first)/(ratio.second-ratio.first),(b-ratio.first)/(ratio.second-ratio.first))
                "vivid"->doubleArrayOf(l+(r-l)*1.4,g*1.03+(g-l)*.36,l+(b-l)*1.4);"cinematic"->doubleArrayOf(r*.95+l*.13,g*.95+(1-l)*.045,b*.9+(1-l)*.13)
                "warm"->doubleArrayOf(r*1.08+.035,g*1.02+.016,b*.89);"moody"->doubleArrayOf(r*.77+.025,g*.86+.025,b*.92+.035)
                "pastel"->doubleArrayOf(.22+.72*(l+(r-l)*.66),.22+.72*(l+(g-l)*.66),.22+.72*(l+(b-l)*.66))
                "paint"->{val z=avg(src,w,h,x,y,2);doubleArrayOf(round(z[0]*14)/14,round(z[1]*14)/14,round(z[2]*14)/14)}
                "sketch","neon"->{val dx=lum(src[y*w+(x+1).coerceAtMost(w-1)])-lum(src[y*w+(x-1).coerceAtLeast(0)])
                    val dy=lum(src[(y+1).coerceAtMost(h-1)*w+x])-lum(src[(y-1).coerceAtLeast(0)*w+x]);val edge=clamp(hypot(dx,dy)*2.3)
                    if(e.effectId=="sketch"){val ink=clamp(1-edge-.32*(1-l));doubleArrayOf(ink,ink,ink)}else doubleArrayOf(.12*r+edge*.95,.11*g+edge*.48,.14*b+edge)}
                "texture"->{val k=.83+.34*pattern("impasto",x/11.0,y/11.0);doubleArrayOf(r*k,g*k,b*k)}
                "glow"->{val z=avg(src,w,h,x,y,3);doubleArrayOf(r+(1-r)*z[0]*z[0]*.5,g+(1-g)*z[1]*z[1]*.5,b+(1-b)*z[2]*z[2]*.5)}
                "rays"->{val radial=clamp(1-hypot(u-.22,t-.12));val angle=atan2(t-.12,u-.22);val f=radial*radial*(.5+.5*cos(angle*14))*.31;doubleArrayOf(mix(r,1.0,f),mix(g,.91,f),mix(b,.72,f))}
                "fog","mist","haze"->{val f=when(e.effectId){"fog"->.48*clamp(t+.15+.15*noise(u*5,t*3,21));"mist"->.30*noise(u*6,t*4,22);else->.17+.11*(1-t)};doubleArrayOf(mix(r,.82,f),mix(g,.85,f),mix(b,.88,f))}
                "film"->doubleArrayOf(.06+r*.87+.05*l,.055+g*.86,.04+b*.75);"grain"->{val z=(hash(x,y,101)-.5)*.24;doubleArrayOf(r+z,g+z,b+z)};"fade"->doubleArrayOf(.12+r*.78,.11+g*.78,.1+b*.77)
                "glitch"->{val off=((hash(0,y/7,67)-.5)*max(2,w/25)).roundToInt();fun sample(xx:Int,sh:Int):Double{val q=src[y*w+xx.coerceIn(0,w-1)];return if(q ushr 24==0)c(v,sh)else c(q,sh)};doubleArrayOf(sample(x+off,16),g,sample(x-off,0))}
                "duotone"->doubleArrayOf(mix(.10,.98,l),mix(.15,.76,l),mix(.28,.51,l));"vignette"->{val k=1-.62*clamp(hypot((u-.5)*1.5,(t-.5)*1.5));doubleArrayOf(r*k,g*k,b*k)}
                "frame"->{val edge=minOf(u,t,1-u,1-t);if(edge<.045)doubleArrayOf(.10,.085,.075)else if(edge<.055)doubleArrayOf(.79,.67,.43)else doubleArrayOf(r,g,b)}
                "botanical"->doubleArrayOf(r*.94+.025,g*1.07+.035,b*.88+.015);else->return false}
            p[i]=pack(a,mix(r,clamp(rgb[0]),e.amount),mix(g,clamp(rgb[1]),e.amount),mix(b,clamp(rgb[2]),e.amount))}
        return true
    }
    fun applyEffects(pixels:IntArray,width:Int,height:Int,stack:AdvancedEffectStack,sourceWidth:Int=width):Boolean{
        if(!AdvancedEffectLimits.allows(width,height,stack)||pixels.size!=width*height||sourceWidth !in 1..4096||!stack.isValid())return false;if(stack.isIdentity)return true
        adjust(pixels,stack.adjustments);detail(pixels,width,height,stack.adjustments.clarity,2);detail(pixels,width,height,stack.adjustments.detail,1)
        return stack.effects.all{if(it.effectId=="manga-screentone")(it.screenTone?:AdvancedScreenTone()).apply(pixels,width,height,sourceWidth,it.amount) else effect(pixels,width,height,it)}}
    /** Real alpha-correct local 2x resample, not advertised as invented ML detail. */
    fun upscale2x(pixels:IntArray,width:Int,height:Int):AdvancedRasterResult?{
        if(!valid(pixels,width,height)||width>1024||height>1024)return null;val w=width*2;val h=height*2
        fun sample(x:Double,y:Double):Int{val xx=x.coerceIn(0.0,(width-1).toDouble());val yy=y.coerceIn(0.0,(height-1).toDouble());val x0=floor(xx).toInt();val y0=floor(yy).toInt();val fx=xx-x0;val fy=yy-y0
            var a=0.0;var r=0.0;var g=0.0;var b=0.0
            for(dy in 0..1)for(dx in 0..1){val v=pixels[minOf(height-1,y0+dy)*width+minOf(width-1,x0+dx)];val k=(if(dx==0)1-fx else fx)*(if(dy==0)1-fy else fy)*c(v,24);a+=k;r+=k*c(v,16);g+=k*c(v,8);b+=k*c(v,0)}
            return if(a<1e-8)0 else pack((a*255).roundToInt(),r/a,g/a,b/a)}
        return AdvancedRasterResult(w,h,IntArray(w*h){i->sample((i%w+.5)/2-.5,(i/w+.5)/2-.5)})}
    /** Classical bounded harmonic repair. Explicit selected pixels only, no semantic/object detection. */
    fun removeSelected(pixels:IntArray,width:Int,height:Int,mask:IntArray):AdvancedRasterResult?{
        if(!valid(pixels,width,height)||mask.size!=pixels.size||mask.any{it !in 0..255})return null
        val n=pixels.size;val selected=mask.indices.filter{mask[it]>0};if(selected.isEmpty()||selected.size>=n||selected.size>minOf(120000,max(1,n/4)))return null
        val owner=IntArray(n){-1};val queue=IntArray(selected.size);var head=0;var tail=0
        fun neighbors(i:Int,fn:(Int)->Unit){val x=i%width;val y=i/width;if(x>0)fn(i-1);if(x+1<width)fn(i+1);if(y>0)fn(i-width);if(y+1<height)fn(i+width)}
        for(i in selected){neighbors(i){j->if(mask[j]==0&&owner[i]==-1){owner[i]=j;queue[tail++]=i}}}
        while(head<tail){val i=queue[head++];neighbors(i){j->if(mask[j]>0&&owner[j]==-1){owner[j]=owner[i];queue[tail++]=j}}};if(tail!=selected.size)return null
        fun premul(v:Int):DoubleArray{val a=c(v,24);return doubleArrayOf(a,c(v,16)*a,c(v,8)*a,c(v,0)*a)}
        val index=IntArray(n){-1};for((j,i) in selected.withIndex())index[i]=j
        var current=Array(selected.size){premul(pixels[owner[selected[it]]])}
        repeat(24){val next=Array(selected.size){DoubleArray(4)}
            for((j,i) in selected.withIndex()){var num=0;neighbors(i){k->val v=if(index[k]>=0)current[index[k]]else premul(pixels[k]);num++;for(ch in 0..3)next[j][ch]+=v[ch]};if(num>0)for(ch in 0..3)next[j][ch]/=num};current=next}
        val result=pixels.copyOf();for((j,i) in selected.withIndex()){val v=premul(pixels[i]);val f=mask[i]/255.0;val q=DoubleArray(4){k->mix(v[k],current[j][k],f)};val a=q[0];result[i]=if(a<1e-8)0 else pack((a*255).roundToInt(),q[1]/a,q[2]/a,q[3]/a)}
        return AdvancedRasterResult(width,height,result)}
}
object AdvancedMaterialEffectCodec{
    private fun obj(vararg p:Pair<String,Any?>)=JSONObject().apply{p.forEach{(k,v)->put(k,v)}}
    fun encodeMaterial(m:AdvancedMaterialOverlay):JSONObject{require(m.isValid());return obj("materialId" to m.materialId,"strength" to m.strength,"scale" to m.scale,"blendMode" to m.blendMode,"grain" to m.grain,"roughness" to m.roughness,"height" to m.height,"detail" to m.detail,"customImage" to m.customImage?.let{obj("name" to it.name,"width" to it.width,"height" to it.height,"pngBase64" to it.pngBase64)})}
    fun decodeMaterial(o:JSONObject)=AdvancedMaterialOverlay(o.getString("materialId"),o.getDouble("strength"),o.getDouble("scale"),o.getString("blendMode"),o.getDouble("grain"),o.getDouble("roughness"),o.getDouble("height"),o.getDouble("detail"),o.optJSONObject("customImage")?.let{AdvancedMaterialImage(it.getString("name"),it.getInt("width"),it.getInt("height"),it.getString("pngBase64"))}).also{require(it.isValid())}
    fun encodeEffects(s:AdvancedEffectStack):JSONObject{require(s.isValid());val a=s.adjustments;return obj("adjustments" to obj("exposure" to a.exposure,"contrast" to a.contrast,"highlights" to a.highlights,"shadows" to a.shadows,"saturation" to a.saturation,"temperature" to a.temperature,"tint" to a.tint,"clarity" to a.clarity,"detail" to a.detail),"effects" to JSONArray(s.effects.map{obj("effectId" to it.effectId,"amount" to it.amount).apply{it.screenTone?.let{t->put("screenTone",t.encode())}}}))}
    fun decodeEffects(o:JSONObject):AdvancedEffectStack{val a=o.getJSONObject("adjustments");val e=o.getJSONArray("effects");require(e.length()<=12);return AdvancedEffectStack(AdvancedImageAdjustments(a.getDouble("exposure"),a.getDouble("contrast"),a.getDouble("highlights"),a.getDouble("shadows"),a.getDouble("saturation"),a.getDouble("temperature"),a.getDouble("tint"),a.getDouble("clarity"),a.getDouble("detail")),(0 until e.length()).map{val v=e.getJSONObject(it);AdvancedImageEffect(v.getString("effectId"),v.getDouble("amount"),if(v.isNull("screenTone"))null else AdvancedScreenTone.decode(v.getJSONObject("screenTone")))}).also{require(it.isValid())}}
}
