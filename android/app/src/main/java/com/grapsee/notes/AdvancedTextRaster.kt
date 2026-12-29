package com.grapsee.notes
import android.content.Context
import android.content.res.AssetManager
import android.graphics.*
import kotlin.math.*
/** Native font shaping and true text path rendering. Named families use the
 * bundled OFL variable Roman/Italic bytes, not a generic substituted label. */
object AdvancedTextRaster{
    @Volatile private var assets:AssetManager?=null
    private val fonts=LinkedHashMap<String,Typeface>()
    fun initialize(context:Context){assets=context.applicationContext.assets}
    @Synchronized fun typeface(family:String,weight:Int,italic:Boolean):Typeface?{
        val key="$family/$weight/$italic";fonts[key]?.let{return it}
        val result=when(family){
            "serif","system-serif","sans","system-sans","mono","system-mono"->{val base=when(family){"sans","system-sans"->Typeface.SANS_SERIF;"mono","system-mono"->Typeface.MONOSPACE;else->Typeface.SERIF};if(android.os.Build.VERSION.SDK_INT>=28)Typeface.create(base,weight.coerceIn(100,900),italic)else Typeface.create(base,(if(weight>=600)Typeface.BOLD else Typeface.NORMAL) or (if(italic)Typeface.ITALIC else Typeface.NORMAL))}
            "caveat"->{
                // The approved bundle has two genuine static faces, not a
                // variable font. Use exact weights and a real synthetic shear
                // at draw time, matching the existing Bengali slant behavior.
                if(weight!=400&&weight!=700)return null
                val manager=assets?:return null
                val file="advanced_fonts/caveat/Caveat-"+(if(weight==700)"Bold" else "Regular")+".ttf"
                val bengali="advanced_fonts/noto-serif-bengali/NotoSerifBengali.ttf"
                val custom=if(android.os.Build.VERSION.SDK_INT>=29)runCatching{
                    val primary=android.graphics.fonts.Font.Builder(manager,file).setWeight(weight)
                        .setSlant(android.graphics.fonts.FontStyle.FONT_SLANT_UPRIGHT).build()
                    val fallback=android.graphics.fonts.Font.Builder(manager,bengali).setWeight(weight)
                        .setFontVariationSettings("'wght' $weight").build()
                    Typeface.CustomFallbackBuilder(android.graphics.fonts.FontFamily.Builder(primary).build())
                        .addCustomFallback(android.graphics.fonts.FontFamily.Builder(fallback).build())
                        .setSystemFallback("serif").setStyle(android.graphics.fonts.FontStyle(weight,android.graphics.fonts.FontStyle.FONT_SLANT_UPRIGHT)).build()
                }.getOrNull()else null
                custom?:runCatching{Typeface.Builder(manager,file).setWeight(weight).setItalic(false).setFallback("serif").build()}.getOrNull()
            }
            "cormorant-garamond","fraunces","noto-serif-bengali"->{
                val manager=assets?:return null;val bengali="advanced_fonts/noto-serif-bengali/NotoSerifBengali.ttf"
                val stem=if(family=="cormorant-garamond")"CormorantGaramond" else "Fraunces"
                val file=if(family=="noto-serif-bengali")bengali else "advanced_fonts/$family/$stem-${if(italic)"Italic" else "Roman"}.ttf"
                val actualWeight=weight.coerceIn(if(family=="cormorant-garamond")300..700 else 100..900)
                val nativeItalic=italic&&family!="noto-serif-bengali"
                // Android 29+ uses the actual bundled Indic fallback before the system cascade. Older
                // devices use the native system fallback; explicit Noto still selects the bundled face.
                val custom=if(android.os.Build.VERSION.SDK_INT>=29&&family!="noto-serif-bengali")runCatching{
                    val slant=if(nativeItalic)android.graphics.fonts.FontStyle.FONT_SLANT_ITALIC else android.graphics.fonts.FontStyle.FONT_SLANT_UPRIGHT
                    val primary=android.graphics.fonts.Font.Builder(manager,file).setWeight(actualWeight).setSlant(slant).setFontVariationSettings("'wght' $actualWeight").build()
                    val fallback=android.graphics.fonts.Font.Builder(manager,bengali).setWeight(actualWeight).setFontVariationSettings("'wght' $actualWeight").build()
                    Typeface.CustomFallbackBuilder(android.graphics.fonts.FontFamily.Builder(primary).build())
                        .addCustomFallback(android.graphics.fonts.FontFamily.Builder(fallback).build())
                        .setSystemFallback("serif").setStyle(android.graphics.fonts.FontStyle(actualWeight,slant)).build()
                }.getOrNull()else null
                custom?:runCatching{Typeface.Builder(manager,file).setWeight(actualWeight).setItalic(nativeItalic).setFontVariationSettings("'wght' $actualWeight").setFallback("serif").build()}.getOrNull()
            }
            else->null
        }?:return null
        fonts[key]=result;while(fonts.size>48)fonts.remove(fonts.keys.first());return result
    }
    fun draw(c:Canvas,objectValue:DrawingObject,w:Int,h:Int,sourceWidth:Int){
        val style=objectValue.advancedText?:return;val anchor=objectValue.points.firstOrNull()?:return
        val scale=w.toFloat()/sourceWidth;val x=(anchor.x*w).toFloat();val y=(anchor.y*h).toFloat();val fs=(style.fontSize*scale).toFloat().coerceAtLeast(.5f)
        val font=typeface(style.family,style.weight,style.italic)?:Typeface.create(Typeface.SERIF,if(style.italic)Typeface.ITALIC else Typeface.NORMAL)
        val paint=Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.FILTER_BITMAP_FLAG).apply{typeface=font;textSize=fs;if((style.family=="noto-serif-bengali"||style.family=="caveat")&&style.italic)textSkewX=-.22f;letterSpacing=(style.tracking/style.fontSize).toFloat().coerceIn(-1f,4f);isUnderlineText=style.underline;isStrikeThruText=style.strike;textAlign=when(style.alignment){"center"->Paint.Align.CENTER;"right"->Paint.Align.RIGHT;else->Paint.Align.LEFT};strokeJoin=Paint.Join.ROUND;strokeCap=Paint.Cap.ROUND}
        fun opacity(a:Double)= (255*objectValue.opacity*a).roundToInt().coerceIn(0,255)
        c.save();c.rotate(objectValue.rotation.toFloat(),x,y);c.scale(objectValue.scaleX.toFloat(),objectValue.scaleY.toFloat(),x,y);c.translate(x,y);c.skew(objectValue.skewX.toFloat(),objectValue.skewY.toFloat());c.translate(-x,-y)
        try{style.rendered(objectValue.text).lines().forEachIndexed{index,line->
            if(line.isEmpty())return@forEachIndexed
            val baseline=y+index*fs*style.lineHeight.toFloat();val width=max(.5f,paint.measureText(line));val left=when(style.alignment){"center"->x-width/2;"right"->x-width;else->x}
            val curve=objectValue.advancedTextPath?.let{region->DrawingRaster.advancedVectorPath(region,w,h)} ?: AdvancedTypographyBaseline.points(style.warp,style.warpAmount,fs.toDouble(),left.toDouble(),baseline.toDouble(),width.toDouble())?.let{points->Path().apply{moveTo(points.first().x.toFloat(),points.first().y.toFloat());points.drop(1).forEach{lineTo(it.x.toFloat(),it.y.toFloat())}}}
            val length=curve?.let{PathMeasure(it,false).length} ?:0f;val alignment=paint.textAlign
            fun run(p:Paint){if(curve!=null&&length>0){p.textScaleX=min(1f,length/max(.5f,width));val offset=when(alignment){Paint.Align.CENTER->length/2;Paint.Align.RIGHT->length;else->0f};c.drawTextOnPath(line,curve,offset,if(objectValue.advancedTextPath!=null)index*fs*style.lineHeight.toFloat()else 0f,p)}else c.drawText(line,x,baseline,p)}
            val fill=Paint(paint).apply{color=Color.parseColor(style.fillColor);alpha=opacity(style.fillOpacity);this.style=Paint.Style.FILL;colorFilter=DrawingRaster.advancedTextColorFilter(objectValue.effect)}
            val effect=Color.parseColor(style.effectColor);val amount=style.effectAmount.toFloat()
            if(amount>0f&&style.effect=="shadow")fill.setShadowLayer(max(.5f,fs*amount*.22f),fs*amount*.14f,fs*amount*.16f,effect)
            if(amount>0f&&style.effect=="glow")fill.setShadowLayer(max(.5f,fs*amount*.35f),0f,0f,effect)
            if(amount>0f&&style.effect=="outline")run(Paint(paint).apply{color=effect;alpha=opacity(amount.toDouble());this.style=Paint.Style.STROKE;strokeWidth=max(.5f,fs*amount*.17f)})
            if(amount>0f&&style.effect=="emboss"){
                c.save();c.translate(-fs*amount*.045f,-fs*amount*.045f);run(Paint(paint).apply{color=Color.WHITE;alpha=opacity(amount*.55)});c.restore()
                c.save();c.translate(fs*amount*.045f,fs*amount*.045f);run(Paint(paint).apply{color=effect;alpha=opacity(amount.toDouble())});c.restore()
            }
            style.strokeColor?.let{rgb->if(style.strokeWidth>0)run(Paint(paint).apply{color=Color.parseColor(rgb);alpha=opacity(1.0);this.style=Paint.Style.STROKE;strokeWidth=(style.strokeWidth*scale).toFloat();colorFilter=DrawingRaster.advancedTextColorFilter(objectValue.effect)})}
            run(fill)
            if(amount>0f&&style.effect=="texture")DrawingRaster.advancedPaperTile("canvas",style.fillColor)?.let{tile->run(Paint(fill).apply{clearShadowLayer();shader=BitmapShader(tile,Shader.TileMode.REPEAT,Shader.TileMode.REPEAT);alpha=opacity(style.fillOpacity*amount)})}
        }}finally{c.restore()}
    }
}
