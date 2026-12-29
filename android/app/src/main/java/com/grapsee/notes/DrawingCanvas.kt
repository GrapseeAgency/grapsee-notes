package com.grapsee.notes

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas as NativeCanvas
import android.graphics.Color as NativeColor
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.view.MotionEvent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.onPreviewKeyEvent
import android.view.KeyEvent
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.input.pointer.pointerInteropFilter
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.IntSize
import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.LinkedHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext
import kotlin.math.*

/** Native artwork renderer. Paper, layer compositing and erasing use actual
 * pixels; viewport guides, selection and onion skin are never in export. */
object DrawingRaster {
    private fun color(hex:String)=NativeColor.parseColor(hex)
    private fun alpha(a:Double)= (a.coerceIn(0.0,1.0)*255).roundToInt()
    private fun filter(effect:String):ColorMatrixColorFilter? {
        val m=when(effect){
            "grayscale"->ColorMatrix().apply{setSaturation(0f)}
            "sepia"->ColorMatrix(floatArrayOf(.393f,.769f,.189f,0f,0f,.349f,.686f,.168f,0f,0f,.272f,.534f,.131f,0f,0f,0f,0f,0f,1f,0f))
            "brightness"->ColorMatrix(floatArrayOf(1f,0f,0f,0f,28f,0f,1f,0f,0f,28f,0f,0f,1f,0f,28f,0f,0f,0f,1f,0f))
            else->return null
        };return ColorMatrixColorFilter(m)
    }
    private fun brushPaint(o:DrawingObject,alphaMultiplier:Double=1.0)=Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
        color=color(o.color);alpha=alpha(o.opacity*alphaMultiplier)
        strokeCap=Paint.Cap.ROUND;strokeJoin=Paint.Join.ROUND;colorFilter=filter(o.effect)
    }
    private val grain:Bitmap by lazy {
        val b=Bitmap.createBitmap(64,64,Bitmap.Config.ARGB_8888)
        val random=java.util.Random(1337);val pixels=IntArray(64*64){val light=random.nextBoolean()
            NativeColor.argb(random.nextInt(10),if(light)255 else 0,if(light)255 else 0,if(light)255 else 0)}
        b.setPixels(pixels,0,64,0,0,64,64);b
    }
    // Exact blank-paper material cropped from the approved reference, the
    // same 256px asset as iOS (not a flattened screen). Use only on the
    // default dark canvas, never repaint a user's custom paper colour.
    @Volatile private var referencePaper:Bitmap?=null
    fun initialize(context:Context) {
        AdvancedTextRaster.initialize(context)
        if(referencePaper!=null)return
        synchronized(this) {
            if(referencePaper!=null)return
            val resources=context.applicationContext.resources
            val bitmap=try{BitmapFactory.decodeResource(resources,R.drawable.drawing_canvas_paper,BitmapFactory.Options().apply{inScaled=false})}
                catch(_:android.content.res.Resources.NotFoundException){null}
                catch(_:OutOfMemoryError){null}
            if(bitmap!=null && bitmap.width==256 && bitmap.height==256)referencePaper=bitmap
            else bitmap?.recycle()
        }
    }
    private val materialCache=object:android.util.LruCache<String,Bitmap>(1024*1024){
        override fun sizeOf(key:String,value:Bitmap)=value.allocationByteCount
    }
    @Synchronized fun advancedPaperTile(surfaceId:String,backgroundHex:String):Bitmap?{
        val key="$surfaceId|$backgroundHex";materialCache.get(key)?.let{return it}
        val pixels=AdvancedPaperTexture.tileArgb(surfaceId,backgroundHex)?:return null
        return Bitmap.createBitmap(pixels,128,128,Bitmap.Config.ARGB_8888).also{materialCache.put(key,it)}
    }
    private fun drawPaper(canvas:NativeCanvas,document:DrawingDocument,w:Int,h:Int){
        if(document.transparentPaper==true)return
        canvas.drawColor(color(document.background))
        if(document.paperTexture){
            val surface=document.advancedPaperSurface
            if(surface!=null){
                advancedPaperTile(surface,document.background)?.let{tile->
                    val shader=BitmapShader(tile,Shader.TileMode.REPEAT,Shader.TileMode.REPEAT)
                    shader.setLocalMatrix(android.graphics.Matrix().apply{setScale(w.toFloat()/document.width,h.toFloat()/document.height)})
                    canvas.drawRect(0f,0f,w.toFloat(),h.toFloat(),Paint(Paint.FILTER_BITMAP_FLAG).apply{this.shader=shader})
                };return
            }
            val tile=if(document.background.equals("#181B19",ignoreCase=true))referencePaper ?: grain else grain
            val paint=Paint().apply { shader=BitmapShader(tile,Shader.TileMode.REPEAT,Shader.TileMode.REPEAT) }
            canvas.drawRect(0f,0f,w.toFloat(),h.toFloat(),paint)
        }
    }
    private fun strokeWidth(o:DrawingObject,p:DrawingPoint,s:Float):Float {
        val family=when(o.toolId) {
            "pencil.mechanical"->.56;"pencil.charcoal"->1.7;"ink.fine"->.65;"ink.calligraphy"->.8
            "paint.watercolour"->1.35;"paint.oil"->1.2;"texture.chalk"->1.45;else->1.0
        }
        return (o.size*s*family*(.24+.76*p.pressure)*(1+p.tilt*.6)).toFloat().coerceAtLeast(.65f)
    }
    private fun point(p:DrawingPoint,w:Int,h:Int)=Pair((p.x*w).toFloat(),(p.y*h).toFloat())
    private fun walk(points:List<DrawingPoint>,w:Int,h:Int,step:Float,visit:(Float,Float,DrawingPoint)->Unit){
        if(points.isEmpty())return
        val first=point(points.first(),w,h);visit(first.first,first.second,points.first())
        for(i in 1 until points.size){
            val a=points[i-1];val b=points[i];val (ax,ay)=point(a,w,h);val (bx,by)=point(b,w,h)
            val n=ceil(hypot(bx-ax,by-ay)/step.coerceAtLeast(1f)).toInt().coerceIn(1,4096)
            for(j in 1..n){val t=j.toFloat()/n;visit(ax+(bx-ax)*t,ay+(by-ay)*t,
                DrawingPoint(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,a.pressure+(b.pressure-a.pressure)*t,a.tilt+(b.tilt-a.tilt)*t))}
        }
    }
    private fun softStroke(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float,erase:Boolean){
        val p=brushPaint(o);val stride=max(1f,(o.size*s*.18).toFloat())
        if(erase)p.xfermode=PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
        walk(o.points,w,h,stride){x,y,pt->
            val r=strokeWidth(o,pt,s)*.65f
            val tone=if(erase)NativeColor.BLACK else color(o.color)
            val a=alpha(o.opacity*when(o.toolId){"paint.watercolour"->.16;"blend.soften"->.13;"blend.smudge"->.28;else->.58})
            val center=(tone and 0xFFFFFF) or (a shl 24)
            p.shader=RadialGradient(x,y,r.coerceAtLeast(1f),intArrayOf(center,(tone and 0xFFFFFF) or ((a/3) shl 24),tone and 0xFFFFFF),
                floatArrayOf(0f,.45f,1f),Shader.TileMode.CLAMP)
            p.alpha=255;c.drawCircle(x,y,r,p)
        };p.shader=null;p.xfermode=null
    }
    private fun textured(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float){
        val rng=java.util.Random((o.sourceStrokeId?:o.id).hashCode().toLong());val p=brushPaint(o)
        val stride=(o.size*s*.17).toFloat().coerceIn(1f,14f)
        val count=when(o.toolId){"pencil.graphite"->14;"pencil.charcoal"->26;"texture.chalk"->24;"texture.fabric"->16;else->12}
        walk(o.points,w,h,stride){x,y,pt->
            val r=strokeWidth(o,pt,s)/2
            repeat(count){
                val angle=rng.nextDouble()*2*PI;val radius=sqrt(rng.nextDouble())*r
                val cx=x+(cos(angle)*radius).toFloat();val cy=y+(sin(angle)*radius).toFloat()
                p.alpha=alpha(o.opacity*(.18+.62*rng.nextDouble())*(.35+.65*pt.pressure))
                val dot=(r*(.035+rng.nextDouble()*.14)).toFloat().coerceAtLeast(.55f)
                if(o.toolId=="texture.fabric" || o.toolId=="texture.canvas"){
                    p.strokeWidth=dot;c.drawLine(cx-dot*1.5f,cy-dot,cx+dot*1.5f,cy+dot,p)
                }else c.drawCircle(cx,cy,dot,p)
            }
        }
    }
    private fun stroke(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float){
        if(o.kind=="path"&&(o.shape=="svg-fill"||o.shape.startsWith("svg-stroke"))){
            if(o.points.isEmpty())return
            val path=Path();val first=point(o.points.first(),w,h);path.moveTo(first.first,first.second)
            o.points.drop(1).forEach{val p=point(it,w,h);path.lineTo(p.first,p.second)}
            val fill=o.shape=="svg-fill"
            if(fill)path.close()
            val parts=o.shape.split('-')
            val p=brushPaint(o).apply{style=if(fill)Paint.Style.FILL else Paint.Style.STROKE
                strokeWidth=(o.size*s).toFloat()
                strokeCap=when(parts.getOrNull(2)){"butt"->Paint.Cap.BUTT;"square"->Paint.Cap.SQUARE;else->Paint.Cap.ROUND}
                strokeJoin=when(parts.getOrNull(3)){"miter"->Paint.Join.MITER;"bevel"->Paint.Join.BEVEL;else->Paint.Join.ROUND}
            }
            c.drawPath(path,p);return
        }
        if(o.points.isEmpty())return
        if(o.kind=="stroke"&&o.advancedBrush!=null){advancedStroke(c,o,w,h,s);return}
        if(o.kind=="stroke"&&o.shape=="brush-v2"){strokeV2(c,o,w,h,s);return}
        if(o.toolId in setOf("erase.soft","paint.watercolour","blend.smudge","blend.soften") || o.kind=="blend"){
            softStroke(c,o,w,h,s,o.kind=="erase");return
        }
        if(o.kind=="stroke" && (o.toolId.startsWith("texture.")||o.toolId in setOf("pencil.graphite","pencil.charcoal","pencil.sketch"))){
            textured(c,o,w,h,s);return
        }
        val p=brushPaint(o)
        if(o.kind=="erase")p.xfermode=PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
        if(o.points.size==1){val a=o.points[0];val (x,y)=point(a,w,h);c.drawCircle(x,y,strokeWidth(o,a,s)/2,p); return}
        if(o.kind=="path" && o.toolId=="path.curve" && o.points.size>2){
            val path=Path();val (x,y)=point(o.points[0],w,h);path.moveTo(x,y)
            for(i in 1 until o.points.lastIndex){val (ax,ay)=point(o.points[i],w,h);val (bx,by)=point(o.points[i+1],w,h)
                path.quadTo(ax,ay,(ax+bx)/2,(ay+by)/2)}
            val (lx,ly)=point(o.points.last(),w,h);path.lineTo(lx,ly)
            p.style=Paint.Style.STROKE;p.strokeWidth=strokeWidth(o,o.points.first(),s);c.drawPath(path,p);return
        }
        if(o.toolId=="ink.calligraphy")p.strokeCap=Paint.Cap.SQUARE
        for(i in 1 until o.points.size){
            val a=o.points[i-1];val b=o.points[i];val (ax,ay)=point(a,w,h);val (bx,by)=point(b,w,h)
            val pressure=b.copy(pressure=(a.pressure+b.pressure)/2)
            var width=strokeWidth(o,pressure,s)
            if(o.toolId=="ink.calligraphy")width*= (.48+abs(sin(atan2((by-ay).toDouble(),(bx-ax).toDouble())-.65))*.75).toFloat()
            p.strokeWidth=width;c.drawLine(ax,ay,bx,by,p)
        }
    }
    private data class AdvancedTipKey(val shape:String,val hardness:Double,val flipX:Boolean,val flipY:Boolean,
        val textureEnabled:Boolean,val textureKind:String,val textureScale:Double,val textureBlend:String,val grain:Double,val variant:Int,val rgb:Int,val tipSource:AdvancedBrushSource?,val textureSource:AdvancedBrushSource?)
    private val advancedTipCache=object:android.util.LruCache<AdvancedTipKey,Bitmap>(3*1024*1024){
        override fun sizeOf(key:AdvancedTipKey,value:Bitmap)=value.allocationByteCount
    }
    @Synchronized private fun advancedTip(settings:AdvancedBrushSettings,variant:Int,colour:Int):Bitmap?{
        val key=AdvancedTipKey(settings.shape,settings.hardness,settings.flipX,settings.flipY,settings.textureEnabled,settings.textureKind,
            settings.textureScale,settings.textureBlend,settings.grainStrength,variant,colour and 0xffffff,settings.tipSource,settings.textureSource)
        advancedTipCache.get(key)?.let{return it}
        val mask=AdvancedBrushRaster.tipMask(settings,variant);val side=AdvancedBrushRaster.tipSide
        if(mask.size!=side*side)return null
        val pixels=IntArray(mask.size){i->(mask[i] shl 24) or (colour and 0xffffff)}
        return Bitmap.createBitmap(pixels,side,side,Bitmap.Config.ARGB_8888).also{advancedTipCache.put(key,it)}
    }
    /** Native source-over dabs share the pure deterministic tip generator
     * with iOS. Flow accumulates inside one stroke; opacity is applied once
     * to the entire stroke, so translucent pens never become opaque simply
     * by changing spacing. */
    private fun advancedStroke(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float){
        val settings=o.advancedBrush?:return
        val scale=s.toDouble().coerceAtLeast(.0001)
        val dabs=AdvancedBrushRaster.dabs(o.points,w/scale,h/scale,o.size,settings,o.sourceStrokeId?:o.id)
        if(dabs.isEmpty()||o.opacity<=0)return
        val paint=brushPaint(o).apply{style=Paint.Style.FILL}
        val tone=color(o.color)
        val tips=arrayOfNulls<Bitmap>(AdvancedBrushRaster.variants)
        val left=dabs.minOf{(it.x-it.diameter*.75)*scale}.coerceAtLeast(0.0)
        val right=dabs.maxOf{(it.x+it.diameter*.75)*scale}.coerceAtMost(w.toDouble())
        val top=dabs.minOf{(it.y-it.diameter*.75)*scale}.coerceAtLeast(0.0)
        val bottom=dabs.maxOf{(it.y+it.diameter*.75)*scale}.coerceAtMost(h.toDouble())
        if(right<=left||bottom<=top)return
        val saved=if(o.opacity<.99999)c.saveLayerAlpha(RectF(left.toFloat(),top.toFloat(),right.toFloat(),bottom.toFloat()),alpha(o.opacity))else c.save()
        try{
            for(dab in dabs){
                if(dab.alpha<=0)continue
                val tip=tips[dab.variant]?:advancedTip(settings,dab.variant,tone)?.also{tips[dab.variant]=it}?:continue
                val x=(dab.x*scale).toFloat();val y=(dab.y*scale).toFloat()
                val rx=(dab.diameter*scale*.5).toFloat();val ry=(dab.diameter*scale*.5*dab.roundness).toFloat()
                if(rx<=0||ry<=0)continue
                paint.alpha=alpha(dab.alpha)
                c.save();c.rotate(dab.angle.toFloat(),x,y)
                c.drawBitmap(tip,null,RectF(x-rx,y-ry,x+rx,y+ry),paint);c.restore()
            }
        }finally{c.restoreToCount(saved)}
    }
    /** Educational swatches are true samples, never appended to artwork. */
    fun advancedBrushPreview(profile:AdvancedBrushProfile,width:Int,height:Int,mode:String="stroke",color:String="#E9DFC6"):Bitmap?{
        if(!profile.isValid()||width !in 24..1024||height !in 16..768||!color.matches(Regex("#[0-9A-Fa-f]{6}")))return null
        val bitmap=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);val canvas=NativeCanvas(bitmap)
        try{
            for((index,sample) in AdvancedBrushRaster.previewSamples(mode).withIndex()){
                // Fit educational samples without changing any saved settings.
                val cap=if(mode=="library")height*.19 else if(mode=="tip")min(width,height)*.72 else height*.62
                val factor=if(mode=="library")1.35 else 1.0
                val diameter=(min(profile.settings.size*factor,cap)*sample.sizeMultiplier).coerceIn(.5,512.0)
                val mark=DrawingObject(id=profile.id+"-sample-"+index,kind="stroke",toolId=profile.baseToolId,points=sample.points,
                    color=color,size=diameter,opacity=profile.settings.opacity,smoothing=profile.settings.smoothing,
                    shape="advanced-brush-v1",advancedBrush=profile.settings)
                advancedStroke(canvas,mark,width,height,1f)
            }
            return bitmap
        }catch(e:Throwable){bitmap.recycle();throw e}
    }
    /** Real, materially distinct marks. Older saved strokes keep their old
     * raster algorithm; this profile is applied only to new brush-v2 objects. */
    private fun strokeV2(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float){
        val profile=DrawingBrushProfiles.profile(o.toolId)
        val p=brushPaint(o,profile.alpha)
        val rng=java.util.Random((o.sourceStrokeId?:o.id).hashCode().toLong())
        fun width(pt:DrawingPoint)= (o.size*s*profile.width*(profile.minPressure+(1-profile.minPressure)*pt.pressure.pow(profile.pressureExponent))*
            (1+pt.tilt*profile.tiltWidth)).toFloat().coerceAtLeast(.65f)
        val stride=max(.75,o.size*s*.14).toFloat().coerceAtMost(16f)
        if(profile.style in setOf("grain","hatch","thread")){
            walk(o.points,w,h,stride){x,y,pt->
                val r=width(pt)/2
                repeat(profile.grainCount){
                    val angle=rng.nextDouble()*2*PI;val radius=sqrt(rng.nextDouble())*r
                    val cx=x+(cos(angle)*radius).toFloat();val cy=y+(sin(angle)*radius).toFloat()
                    val dot=(r*profile.grainSize*(.50+rng.nextDouble())).toFloat().coerceAtLeast(.48f)
                    p.alpha=alpha(o.opacity*profile.alpha*(.24+.68*rng.nextDouble())*(.4+.6*pt.pressure))
                    when(profile.style){
                        "hatch"->{p.strokeWidth=max(.55f,dot*.5f)
                            c.drawLine(cx-dot*2,cy-dot,cx+dot*2,cy+dot,p);c.drawLine(cx-dot,cy+dot*2,cx+dot,cy-dot*2,p)}
                        "thread"->{p.strokeWidth=max(.48f,dot*.37f);c.drawLine(cx-dot*3,cy-dot*.3f,cx+dot*3,cy+dot*.3f,p)}
                        else->c.drawCircle(cx,cy,dot,p)
                    }
                }
            };return
        }
        if(profile.style=="wash"||profile.style=="matte"){
            val tone=color(o.color)
            walk(o.points,w,h,max(1f,(o.size*s*.24).toFloat())){x,y,pt->
                val r=width(pt)*.58f;val a=alpha(o.opacity*profile.alpha)
                val inner=(tone and 0xFFFFFF) or (a shl 24)
                val mid=(tone and 0xFFFFFF) or ((a*(if(profile.style=="wash").25 else .92)).toInt() shl 24)
                p.alpha=255;p.shader=RadialGradient(x,y,r.coerceAtLeast(.75f),intArrayOf(inner,mid,tone and 0xFFFFFF),
                    floatArrayOf(0f,if(profile.style=="wash").46f else .80f,1f),Shader.TileMode.CLAMP)
                c.drawCircle(x,y,r,p)
            };p.shader=null;return
        }
        if(profile.style=="bristle"){
            var tx=0f;var ty=0f;var previous=false
            walk(o.points,w,h,max(1f,(o.size*s*.20).toFloat())){x,y,pt->
                val r=width(pt)/2;val dx=if(previous)x-tx else 1f;val dy=if(previous)y-ty else 0f
                val len=hypot(dx,dy).coerceAtLeast(.1f);val ux=dx/len;val uy=dy/len;val nx=-uy;val ny=ux
                repeat(profile.grainCount){i->
                    val offset=((i.toFloat()/max(1,profile.grainCount-1))*2-1)*r*.88f
                    val strand=max(.6f,r*profile.grainSize.toFloat()*(.50f+rng.nextFloat()))
                    p.strokeWidth=strand;p.alpha=alpha(o.opacity*profile.alpha*(.52+.43*rng.nextDouble()))
                    val cx=x+nx*offset;val cy=y+ny*offset;val span=r*(.27f+.33f*rng.nextFloat())
                    c.drawLine(cx-ux*span,cy-uy*span,cx+ux*span,cy+uy*span,p)
                }
                previous=true;tx=x;ty=y
            };return
        }
        if(profile.style=="nib"||profile.style=="acrylic")p.strokeCap=Paint.Cap.SQUARE
        if(o.points.size==1){val pt=o.points.first();val (x,y)=point(pt,w,h);c.drawCircle(x,y,width(pt)/2,p);return}
        for(i in 1 until o.points.size){
            val a=o.points[i-1];val b=o.points[i];val (ax,ay)=point(a,w,h);val (bx,by)=point(b,w,h)
            val pt=b.copy(pressure=(a.pressure+b.pressure)/2,tilt=(a.tilt+b.tilt)/2)
            var size=width(pt)
            if(profile.style=="nib")size*= (.40+abs(sin(atan2((by-ay).toDouble(),(bx-ax).toDouble())-.70))*.86).toFloat()
            if(profile.style=="taper"){
                val position=(i-.5)/max(1,o.points.size-1)
                size*= (.20+.80*sin(position.coerceIn(0.0,1.0)*PI).pow(.70)).toFloat()
            }
            p.strokeWidth=max(.55f,size);c.drawLine(ax,ay,bx,by,p)
        }
    }
    /** Tip swatch is an actual stroke produced by the document renderer.
     * A neutral cream shows the texture; current pen colour is a separate
     * swatch. Fit very large sizes to the compact preview, never mutate art. */
    fun brushPreview(brush:DrawingBrushPreset,width:Int=144,height:Int=56,sampleColor:String="#E9E2CB"):Bitmap? {
        brush.advancedBrush?.let{settings->return advancedBrushPreview(AdvancedBrushProfile("advanced.current",brush.name,"Custom","",
            brush.toolId,"custom",settings),width,height,"stroke",sampleColor)}
        if(DrawingCatalog.find(brush.toolId)?.kind!="stroke" || !brush.isValid() || !sampleColor.matches(Regex("#[0-9A-Fa-f]{6}")))return null
        require(width in 32..512 && height in 16..256)
        val bitmap=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888)
        val points=(0..26).map{i->
            val t=i/26.0
            val x=.10+.80*t
            val y=.64-.32*sin(t*PI)-.14*t
            val pressure=if(brush.pressure)(.20+.80*sin(t*PI).pow(.65)).coerceIn(0.0,1.0) else 1.0
            DrawingPoint(x,y,pressure,if(brush.tilt).23 else 0.0)
        }
        val scale=min(1.45,height*.65/brush.size).toFloat()
        val mark=DrawingObject(id="d10bd051-2fa1-4c89-accd-aab2b2abee1b",kind="stroke",
            toolId=brush.toolId,points=points,color=sampleColor,size=brush.size,opacity=brush.opacity,
            smoothing=brush.smoothing,shape="brush-v2")
        stroke(NativeCanvas(bitmap),mark,width,height,scale)
        return bitmap
    }
    private fun polygon(path:Path,cx:Float,cy:Float,rx:Float,ry:Float,sides:Int,star:Boolean=false){
        val n=if(star)sides*2 else sides
        for(i in 0 until n){val a=i*2*PI/n-PI/2;val k=if(star&&i%2==1).43f else 1f
            val x=cx+cos(a).toFloat()*rx*k;val y=cy+sin(a).toFloat()*ry*k
            if(i==0)path.moveTo(x,y)else path.lineTo(x,y)};path.close()
    }
    private fun shear(c:NativeCanvas,o:DrawingObject,x:Float,y:Float){
        if(o.skewX!=0.0 || o.skewY!=0.0){c.translate(x,y);c.skew(o.skewX.toFloat(),o.skewY.toFloat());c.translate(-x,-y)}
    }
    private fun shape(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float,fill:Boolean){
        if(o.shape=="canvas"){c.drawRect(0f,0f,w.toFloat(),h.toFloat(),brushPaint(o));return}
        if(o.points.size<2)return
        val (ax,ay)=point(o.points[0],w,h);val (bx,by)=point(o.points[1],w,h)
        val r=RectF(min(ax,bx),min(ay,by),max(ax,bx),max(ay,by));val p=brushPaint(o).apply{
            style=if(fill)Paint.Style.FILL else Paint.Style.STROKE;strokeWidth=(o.size*s).toFloat().coerceAtLeast(.6f)}
        c.save();c.rotate(o.rotation.toFloat(),r.centerX(),r.centerY());c.scale(o.scaleX.toFloat(),o.scaleY.toFloat(),r.centerX(),r.centerY());shear(c,o,r.centerX(),r.centerY())
        when(o.shape){
            "ellipse"->c.drawOval(r,p)
            "triangle","polygon"->{val path=Path();polygon(path,r.centerX(),r.centerY(),r.width()/2,r.height()/2,if(o.shape=="triangle")3 else 6);c.drawPath(path,p)}
            "line","arrow"->{
                c.drawLine(ax,ay,bx,by,p)
                if(o.shape=="arrow"){val a=atan2((by-ay).toDouble(),(bx-ax).toDouble());val len=max(10f,p.strokeWidth*3)
                    c.drawLine(bx,by,bx-(cos(a-.55)*len).toFloat(),by-(sin(a-.55)*len).toFloat(),p)
                    c.drawLine(bx,by,bx-(cos(a+.55)*len).toFloat(),by-(sin(a+.55)*len).toFloat(),p)}
            }
            else->c.drawRect(r,p)
        };c.restore()
    }
    private fun stamp(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,s:Float){
        val p=brushPaint(o);val radius=(o.size*s*1.5).toFloat().coerceAtLeast(2f)
        val stamps=if(o.points.size==1)o.points else o.points.fold(mutableListOf<DrawingPoint>()){ acc,next->
            if(acc.isEmpty() || hypot((next.x-acc.last().x)*w,(next.y-acc.last().y)*h)>radius*1.4)acc.add(next);acc}
        for(pt in stamps){
            val (x,y)=point(pt,w,h);c.save();c.rotate(o.rotation.toFloat(),x,y);c.scale(o.scaleX.toFloat(),o.scaleY.toFloat(),x,y);shear(c,o,x,y)
            when(o.shape){
                "leaf"->{val path=Path();path.moveTo(x-radius,y+radius*.2f)
                    path.quadTo(x-radius*.35f,y-radius*1.2f,x+radius,y-radius*.25f)
                    path.quadTo(x+radius*.4f,y+radius*.85f,x-radius,y+radius*.2f);path.close();c.drawPath(path,p)
                    val vein=Paint(p).apply{color=NativeColor.argb(alpha(o.opacity*.55),20,30,8);strokeWidth=max(1f,radius*.08f)}
                    c.drawLine(x-radius*.8f,y+radius*.12f,x+radius*.65f,y-radius*.12f,vein)}
                "flower"->{repeat(5){i->val a=i*2*PI/5-PI/2;val px=x+cos(a).toFloat()*radius*.58f;val py=y+sin(a).toFloat()*radius*.58f
                    c.drawCircle(px,py,radius*.43f,p)}
                    val center=Paint(p).apply{color=NativeColor.argb(alpha(o.opacity),228,180,73)}
                    c.drawCircle(x,y,radius*.32f,center)}
                "star"->{val path=Path();polygon(path,x,y,radius,radius,5,true);c.drawPath(path,p)}
                "sticker"->{
                    val path=Path();path.moveTo(x,y+radius*.86f)
                    path.cubicTo(x-radius*1.45f,y-radius*.2f,x-radius*.6f,y-radius*1.32f,x,y-radius*.4f)
                    path.cubicTo(x+radius*.6f,y-radius*1.32f,x+radius*1.45f,y-radius*.2f,x,y+radius*.86f);path.close()
                    c.drawPath(path,p);val border=Paint(p).apply{style=Paint.Style.STROKE;strokeWidth=max(1f,radius*.1f);color=color(o.secondaryColor);alpha=alpha(o.opacity)}
                    c.drawPath(path,border)
                }
                "pattern"->{for(i in -1..1)for(j in -1..1){val path=Path();val px=x+i*radius*.58f;val py=y+j*radius*.58f
                    polygon(path,px,py,radius*.18f,radius*.26f,4,false);c.drawPath(path,p)}}
                else->for(i in -1..1)for(j in -1..1)c.drawCircle(x+i*radius*.5f,y+j*radius*.5f,radius*.16f,p)
            };c.restore()
        }
    }
    internal class LayerCache(private val maxBytes:Long=36L*1024*1024){
        private data class Key(val id:String,val objects:List<DrawingObject>,val mask:List<DrawingPoint>,val rasterMask:String?,val effect:String?,val effectAmount:Double?,val graph:GeometryDiagramGraph?,val graphStyle:AdvancedDiagramStyle?,val material:AdvancedMaterialOverlay?,val stack:AdvancedEffectStack?,val width:Int,val height:Int,val sourceWidth:Int)
        private data class CompositeKey(val document:DrawingDocument,val frameId:String,val width:Int,val height:Int,val onion:Boolean)
        private val values=LinkedHashMap<Key,Bitmap>(16,.75f,true);private var bytes=0L
        private var lastCompositeKey:CompositeKey?=null;private var lastComposite:Bitmap?=null
        fun composite(document:DrawingDocument,frameId:String,w:Int,h:Int,onion:Boolean):Bitmap?=
            lastComposite?.takeIf{lastCompositeKey==CompositeKey(document,frameId,w,h,onion)}
        fun saveComposite(document:DrawingDocument,frameId:String,w:Int,h:Int,onion:Boolean,bitmap:Bitmap){
            lastCompositeKey=CompositeKey(document,frameId,w,h,onion);lastComposite=bitmap
        }
        fun get(layer:DrawingLayer,w:Int,h:Int,sourceWidth:Int):Bitmap{
            val key=Key(layer.id,layer.objects,layer.mask,layer.rasterMaskBase64,layer.effect,layer.effectAmount,layer.advancedDiagramGraph,layer.advancedDiagramStyle,layer.advancedMaterial,layer.advancedImageEffects,w,h,sourceWidth);values[key]?.let{return it}
            // Unmasked layers can append a mark to their exact prior pixels.
            // A mask needs the complete underlying artwork when edited or removed.
            val previous=if(layer.mask.isEmpty()&&layer.rasterMaskBase64==null&&layer.effect==null&&layer.advancedMaterial==null&&layer.advancedImageEffects==null&&layer.objects.isNotEmpty())
                values[Key(layer.id,layer.objects.dropLast(1),emptyList(),null,null,null,layer.advancedDiagramGraph,layer.advancedDiagramStyle,null,null,w,h,sourceWidth)] else null
            val b=if(previous!=null)previous.copy(Bitmap.Config.ARGB_8888,true).also{
                drawLayerMark(it,NativeCanvas(it),layer.objects.last(),sourceWidth)
            }else renderLayer(layer,w,h,sourceWidth)
            values[key]=b;bytes+=b.allocationByteCount
            // Do not recycle cached textures while Canvas display lists may reference them.
            val i=values.entries.iterator()
            while(bytes>maxBytes&&values.size>1&&i.hasNext()){val entry=i.next();bytes-=entry.value.allocationByteCount;i.remove()}
            return b
        }
        fun clear(){values.clear();bytes=0;lastCompositeKey=null;lastComposite=null}
    }
    internal fun advancedVectorPath(region:GeometryRegion,w:Int,h:Int,closedOnly:Boolean=false):Path=Path().apply{
        fillType=Path.FillType.EVEN_ODD
        for(contour in region.contours){if(closedOnly&&!contour.closed)continue
            val nodes=contour.nodes;val first=nodes.first().point;moveTo((first.x*w).toFloat(),(first.y*h).toFloat())
            val count=if(contour.closed)nodes.size else nodes.size-1
            for(i in 0 until count){val a=nodes[i];val b=nodes[(i+1)%nodes.size];val end=b.point
                if(a.outgoing==null&&b.incoming==null)lineTo((end.x*w).toFloat(),(end.y*h).toFloat())else{
                    val c1=a.outgoing?:a.point;val c2=b.incoming?:end;cubicTo((c1.x*w).toFloat(),(c1.y*h).toFloat(),(c2.x*w).toFloat(),(c2.y*h).toFloat(),(end.x*w).toFloat(),(end.y*h).toFloat())
                }
            };if(contour.closed)close()
        }
    }
    private fun advancedVectorMark(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,sourceWidth:Int){
        val region=o.vectorRegion?:return;val style=o.advancedVectorStyle?:return;val scale=w.toFloat()/sourceWidth
        style.fillColor?.let{color->if(style.fillOpacity>0&&region.contours.any{it.closed}){
            val p=brushPaint(o.copy(color=color,opacity=o.opacity*style.opacity*style.fillOpacity)).apply{this.style=Paint.Style.FILL}
            c.drawPath(advancedVectorPath(region,w,h,true).apply{if(style.fillRule=="nonzero")fillType=Path.FillType.WINDING},p)
        }}
        style.strokeColor?.let{color->if(style.strokeOpacity>0&&style.strokeWidth>0){
            val p=brushPaint(o.copy(color=color,opacity=o.opacity*style.opacity*style.strokeOpacity)).apply{
                this.style=Paint.Style.STROKE;strokeWidth=(style.strokeWidth*scale).toFloat();strokeCap=when(style.lineCap){"butt"->Paint.Cap.BUTT;"square"->Paint.Cap.SQUARE;else->Paint.Cap.ROUND}
                strokeJoin=when(style.lineJoin){"miter"->Paint.Join.MITER;"bevel"->Paint.Join.BEVEL;else->Paint.Join.ROUND}
                if(style.dash.isNotEmpty())pathEffect=android.graphics.DashPathEffect(style.dash.map{(it*scale).toFloat().coerceAtLeast(.1f)}.toFloatArray(),0f)
            };c.drawPath(advancedVectorPath(region,w,h),p)
        }}
    }
    fun advancedTypeface(family:String,weight:Int,italic:Boolean):Typeface?=AdvancedTextRaster.typeface(family,weight,italic)
    internal fun advancedTextColorFilter(effect:String)=filter(effect)
    internal fun drawObject(c:NativeCanvas,o:DrawingObject,w:Int,h:Int,sourceWidth:Int){
        if(o.objectVisible==false)return
        o.advancedAffine?.let{a->
            val m=android.graphics.Matrix().apply{setValues(floatArrayOf(a.a.toFloat(),(a.c*w/h).toFloat(),(a.tx*w).toFloat(),(a.b*h/w).toFloat(),a.d.toFloat(),(a.ty*h).toFloat(),0f,0f,1f))}
            c.save();try{c.concat(m);drawObject(c,o.copy(advancedAffine=null),w,h,sourceWidth)}finally{c.restore()};return
        }
        if(o.vectorRegion!=null){advancedVectorMark(c,o,w,h,sourceWidth);return}
        if(o.advancedText!=null){AdvancedTextRaster.draw(c,o,w,h,sourceWidth);return}

        val s=w.toFloat()/sourceWidth
        when(o.kind){
            "stroke","path","erase","blend"->stroke(c,o,w,h,s)
            "shape"->shape(c,o,w,h,s,false)
            "fill"->shape(c,o,w,h,s,true)
            "gradient"->{
                if(o.points.size<2)return
                val (ax,ay)=point(o.points.first(),w,h);val (bx,by)=point(o.points.last(),w,h)
                if(abs(ax-bx)+abs(ay-by)<1f)return
                val p=brushPaint(o).apply{shader=LinearGradient(ax,ay,bx,by,color(o.color),color(o.secondaryColor),Shader.TileMode.CLAMP)}
                c.drawRect(0f,0f,w.toFloat(),h.toFloat(),p)
            }
            "stamp"->stamp(c,o,w,h,s)
            "text"->{
                val (x,y)=point(o.points.first(),w,h);val p=brushPaint(o).apply {
                    textSize=(o.size*s).toFloat().coerceAtLeast(2f);typeface=when(o.fontStyle){
                        "sans"->Typeface.SANS_SERIF;"mono"->Typeface.MONOSPACE;"bold"->Typeface.create(Typeface.SERIF,Typeface.BOLD)
                        "italic"->Typeface.create(Typeface.SERIF,Typeface.ITALIC);else->Typeface.SERIF}
                }
                c.save();c.rotate(o.rotation.toFloat(),x,y);c.scale(o.scaleX.toFloat(),o.scaleY.toFloat(),x,y);shear(c,o,x,y)
                if(o.shape=="diagram-note"){
                    val pad=p.textSize*.38f;val width=o.text.lines().maxOf{p.measureText(it)}+pad*2
                    val bounds=RectF(x-pad,y+p.ascent()-pad,x-pad+width,y+(o.text.lines().size-1)*p.fontSpacing+p.descent()+pad)
                    val paper=Paint(p).apply{color=color(o.secondaryColor);alpha=alpha(o.opacity);style=Paint.Style.FILL}
                    c.drawRoundRect(bounds,pad,pad,paper)
                    val border=Paint(p).apply{style=Paint.Style.STROKE;strokeWidth=max(1f,pad*.12f)}
                    c.drawRoundRect(bounds,pad,pad,border)
                }
                o.text.lines().forEachIndexed { i,line->
                    val baseline=y+i*p.fontSpacing
                    if(o.fontStyle=="curve"){
                        val width=max(p.measureText(line),p.textSize*3)
                        val path=Path();path.moveTo(x,baseline);path.quadTo(x+width/2,baseline-p.textSize*2,x+width,baseline)
                        c.drawTextOnPath(line,path,0f,0f,p)
                    }else c.drawText(line,x,baseline,p)
                };c.restore()
            }
            "image"->{
                val base=o.imageBase64 ?:return
                if(o.points.size!=2)return
                val bytes=try{Base64.getDecoder().decode(base)}catch(_:IllegalArgumentException){return}
                val (ax,ay)=point(o.points[0],w,h);val (bx,by)=point(o.points[1],w,h)
                val r=RectF(ax,ay,bx,by)
                val options=BitmapFactory.Options().apply{inJustDecodeBounds=true};BitmapFactory.decodeByteArray(bytes,0,bytes.size,options)
                if(options.outWidth !in 1..4096 || options.outHeight !in 1..4096)return
                val sample=max(1,min(options.outWidth/max(1,r.width().toInt()),options.outHeight/max(1,r.height().toInt())))
                val image=BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=sample}) ?:return
                c.save();c.rotate(o.rotation.toFloat(),r.centerX(),r.centerY());c.scale(o.scaleX.toFloat(),o.scaleY.toFloat(),r.centerX(),r.centerY());shear(c,o,r.centerX(),r.centerY())
                val paint=brushPaint(o)
                if(o.shape=="region-cut"){paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.DST_OUT);paint.colorFilter=null;paint.alpha=255}
                else if(o.shape=="region-lift"&&o.liftOrigin==o.points&&o.rotation==0.0&&o.scaleX==1.0&&o.scaleY==1.0&&o.skewX==0.0&&o.skewY==0.0&&o.opacity==1.0&&o.effect=="none"){
                    // Exact complementary feather alpha at its initial position.
                    // Once moved/scaled, normal source-over blends the lifted ink.
                    paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.ADD)
                }
                c.drawBitmap(image,null,r,paint);c.restore();image.recycle()
            }
        }
    }
    private fun applyMask(c:NativeCanvas,mask:List<DrawingPoint>,w:Int,h:Int){
        if(mask.size<3)return
        val path=Path().apply {
            fillType=Path.FillType.EVEN_ODD
            addRect(0f,0f,w.toFloat(),h.toFloat(),Path.Direction.CW)
            val first=point(mask.first(),w,h);moveTo(first.first,first.second)
            mask.drop(1).forEach{val p=point(it,w,h);lineTo(p.first,p.second)};close()
        }
        c.drawPath(path,Paint(Paint.ANTI_ALIAS_FLAG).apply{xfermode=PorterDuffXfermode(PorterDuff.Mode.CLEAR)})
    }
    private fun drawLayerMark(bitmap:Bitmap,canvas:NativeCanvas,mark:DrawingObject,sourceWidth:Int){
        if(mark.objectVisible==false)return
        val locked=mark.alphaLocked==true
        if(locked&&(mark.kind=="erase"||mark.shape=="region-cut"))return
        if(mark.kind=="blend"&&mark.shape in setOf("pixel-smudge","pixel-blur","pixel-mix")){
            val w=bitmap.width;val h=bitmap.height;val pixels=IntArray(w*h)
            bitmap.getPixels(pixels,0,w,0,0,w,h)
            val original=if(locked)pixels.copyOf()else null
            if(DrawingPixelTools.applyBlend(pixels,w,h,sourceWidth,mark)){
                original?.let{old->for(i in pixels.indices){
                    val alpha=old[i] ushr 24
                    pixels[i]=if(alpha==0)0 else if(pixels[i] ushr 24==0)old[i] else (alpha shl 24) or (pixels[i] and 0xffffff)
                }}
                bitmap.setPixels(pixels,0,w,0,0,w,h)
            }
        }else if(locked){
            // Source-atop the preceding actual layer raster; new pigment may
            // change RGB but can never create or delete destination alpha.
            val count=canvas.saveLayer(null,Paint().apply{xfermode=PorterDuffXfermode(PorterDuff.Mode.SRC_ATOP)})
            try{drawObject(canvas,mark,bitmap.width,bitmap.height,sourceWidth)}finally{canvas.restoreToCount(count)}
        }else drawObject(canvas,mark,bitmap.width,bitmap.height,sourceWidth)
    }
    private fun renderLayer(layer:DrawingLayer,w:Int,h:Int,sourceWidth:Int):Bitmap{
        val b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val c=NativeCanvas(b)
        try{
            if(layer.advancedDiagramGraph!=null)AdvancedDiagramMedia.draw(c,layer,w,h,sourceWidth)
            layer.objects.forEach{drawLayerMark(b,c,it,sourceWidth)}
            val effect=layer.effect
            if(effect!=null&&effect!="none"){
                val pixels=IntArray(w*h);b.getPixels(pixels,0,w,0,0,w,h)
                val amount=layer.effectAmount?:1.0
                val changed=if(effect=="learned-denoise")DrawingLearnedDenoise.apply(pixels,w,h,amount)
                    else DrawingPixelTools.applyTone(pixels,effect,amount)
                if(changed)b.setPixels(pixels,0,w,0,0,w,h)
            }
            if(layer.advancedImageEffects!=null&&!layer.advancedImageEffects.isIdentity||layer.advancedMaterial!=null&&layer.advancedMaterial.strength>0){
                require(AdvancedEffectLimits.allows(w,h,layer.advancedImageEffects)){"Advanced material/effects exceed the raster budget."};val pixels=IntArray(w*h);b.getPixels(pixels,0,w,0,0,w,h)
                layer.advancedImageEffects?.let{stack->if(!stack.isIdentity)check(AdvancedMaterialEffects.applyEffects(pixels,w,h,stack,sourceWidth)){"Image effects could not render."}}
                layer.advancedMaterial?.let{overlay->if(overlay.strength>0){
                    val custom=overlay.customImage?.let{source->val bytes=Base64.getDecoder().decode(source.pngBase64);val image=BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:error("Custom material is invalid.");try{require(image.width==source.width&&image.height==source.height);IntArray(image.width*image.height).also{image.getPixels(it,0,image.width,0,0,image.width,image.height)}}finally{image.recycle()}}
                    check(AdvancedMaterialEffects.applyMaterial(pixels,w,h,overlay,custom)){"Material could not render."}
                }};b.setPixels(pixels,0,w,0,0,w,h)
            }
            applyMask(c,layer.mask,w,h)
            layer.rasterMaskBase64?.let{encoded->
                val data=Base64.getDecoder().decode(encoded);val mask=BitmapFactory.decodeByteArray(data,0,data.size)
                    ?:error("The saved raster mask could not be decoded.")
                try{c.drawBitmap(mask,null,RectF(0f,0f,w.toFloat(),h.toFloat()),Paint(Paint.FILTER_BITMAP_FLAG).apply{
                    xfermode=PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                })}finally{mask.recycle()}
            }
            return b
        }catch(e:Throwable){b.recycle();throw e}
    }
    /** Raw active-frame layer: real alpha, object erase/effect pixels, no
     * paper, masks, layer opacity, blend or visibility. */
    fun renderLayerForPsd(document:DrawingDocument,layerId:String):Bitmap{
        require(document.isValid()&&DrawingLayeredPsdCodec.validCanvas(document.width,document.height)){"Layered PSD supports at most six megapixels and 4096 pixels per side."}
        val layer=document.activeFrame.layers.firstOrNull{it.id==layerId}?:error("Layer not found")
        return renderLayer(layer.copy(mask=emptyList(),rasterMaskBase64=null),document.width,document.height,document.width)
    }
    /** Actual isolated layer preview; no full-paper thumbnail allocation. */
    fun layerThumbnailData(document:DrawingDocument,layerId:String,maximumSide:Int=96):ByteArray{
        require(document.isValid()&&maximumSide in 32..256)
        val layer=document.activeFrame.layers.firstOrNull{it.id==layerId}?:error("Layer not found")
        val scale=min(1.0,maximumSide.toDouble()/max(document.width,document.height))
        val image=renderLayer(layer,max(1,(document.width*scale).roundToInt()),max(1,(document.height*scale).roundToInt()),document.width)
        try{return ByteArrayOutputStream().use{out->check(image.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}}finally{image.recycle()}
    }
    fun prepareLayerMerge(document:DrawingDocument,operation:String):AdvancedLayerMergeResult{
        val plan=AdvancedLayerTree.mergePlan(document,operation)
        val actual=AdvancedLayerTree.mergeDocument(document,plan)
        val image=render(actual)
        try{
            val bytes=ByteArrayOutputStream().use{out->check(image.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}
            require(bytes.size<=2*1024*1024){"Merged artwork exceeds the editable 2 MiB PNG budget."}
            return AdvancedLayerMergeResult(operation,plan.layerIds,Base64.getEncoder().encodeToString(bytes))
        }finally{image.recycle()}
    }
    fun advancedSelection(document:DrawingDocument,settings:AdvancedSelectionSettings,points:List<DrawingPoint>):DrawingRasterSelection{
        require(document.isValid()&&settings.isValid()&&points.isNotEmpty())
        val w=document.width;val h=document.height;require(DrawingEditRaster.fits(w,h)){"Selection requires at most 4,194,304 full-resolution paper pixels."}
        if(settings.mode in setOf("rectangle","ellipse","freehand","polygon"))return AdvancedSelection.shape(w,h,settings.mode,points,settings.antiAlias)?:error("Draw a region with a visible area.")
        val source=if(settings.mode=="subject")document.copy(transparentPaper=true)else document
        val image=render(source)
        try{val pixels=IntArray(image.width*image.height);image.getPixels(pixels,0,image.width,0,0,image.width,image.height)
            if(settings.mode=="subject")return AdvancedSelection.foreground(pixels,image.width,image.height,points.last(),settings.tolerance)
            return AdvancedSelection.pixels(pixels,image.width,image.height,settings,points)?:error("No matching region was found.")
        }finally{image.recycle()}
    }
    fun advancedSelectionMaskPng(selection:DrawingRasterSelection,mode:String,existingBase64:String?=null,existingPolygon:List<DrawingPoint> = emptyList()):String{
        require(selection.isValid()&&mode in setOf("replace","add","subtract","intersect"))
        val w=selection.width;val h=selection.height
        val pixels=selectionMaskPixels(selection,mode,existingBase64,existingPolygon)
        val image=Bitmap.createBitmap(pixels,w,h,Bitmap.Config.ARGB_8888)
        try{val bytes=ByteArrayOutputStream().use{out->check(image.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()};require(bytes.size<=2*1024*1024){"Selection exceeds the editable mask limit."};return Base64.getEncoder().encodeToString(bytes)}finally{image.recycle()}
    }
    private fun selectionMaskPixels(selection:DrawingRasterSelection,mode:String,existingBase64:String?,polygon:List<DrawingPoint> = emptyList(),invert:Boolean=false):IntArray{
        if(existingBase64==null)return DrawingEditRaster.composeMask(selection,mode,polygon=polygon,invert=invert)?:error("Invalid selection mask.")
        val dims=DrawingEditRaster.dimensions(existingBase64)?:error("Saved mask is invalid.")
        require(DrawingEditRaster.fits(dims.first,dims.second)){"Saved mask exceeds the pixel edit budget."}
        val bytes=Base64.getDecoder().decode(existingBase64);val old=BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:error("Saved mask cannot be decoded.")
        try{require(old.width==dims.first&&old.height==dims.second);val prior=IntArray(old.width*old.height);old.getPixels(prior,0,old.width,0,0,old.width,old.height)
            return DrawingEditRaster.composeMask(selection,mode,prior,old.width,old.height,polygon,invert)?:error("Invalid selection mask.")
        }finally{old.recycle()}
    }
    fun magicSelection(document:DrawingDocument,point:DrawingPoint):DrawingRasterSelection{
        require(DrawingEditRaster.fits(document.width,document.height)){"Magic selection exceeds the full-resolution pixel budget."}
        val bitmap=render(document)
        try{
            val w=bitmap.width;val h=bitmap.height;val pixels=IntArray(w*h);bitmap.getPixels(pixels,0,w,0,0,w,h)
            return DrawingPixelTools.selectRegion(pixels,w,h,(point.x*(w-1)).roundToInt(),(point.y*(h-1)).roundToInt())
                ?:error("The tapped region could not be traced")
        }finally{bitmap.recycle()}
    }
    data class RasterLift(val cutBase64:String,val imageBase64:String,val topLeft:DrawingPoint,val bottomRight:DrawingPoint)
    fun prepareRasterLift(document:DrawingDocument,selection:DrawingRasterSelection):RasterLift{
        require(document.isValid()&&DrawingEditRaster.fits(document.width,document.height)){"Pixel lift requires at most 4,194,304 full-resolution paper pixels."}
        val w=document.width;val h=document.height;val layer=document.activeLayer
        require(AdvancedLayerTree.canLiftPixels(layer,document.activeFrame)){"Use a visible unlocked layer without clipping-mask or Alpha Lock dependencies."}
        fun pixels(l:DrawingLayer):IntArray{
            val bitmap=renderLayer(l,w,h,w);try{return IntArray(w*h).also{bitmap.getPixels(it,0,w,0,0,w,h)}}finally{bitmap.recycle()}
        }
        // Extract raw pre-effect pixels so the live layer effect is applied
        // exactly once. Exclude ink completely hidden by existing layer masks.
        val raw=pixels(layer.copy(mask=emptyList(),rasterMaskBase64=null,effect=null,effectAmount=null,advancedImageEffects=null,advancedMaterial=null))
        val visible=if(layer.mask.isNotEmpty()||layer.rasterMaskBase64!=null)pixels(layer.copy(effect=null,effectAmount=null,advancedImageEffects=null,advancedMaterial=null))else null
        val lift=DrawingPixelTools.liftRegion(raw,w,h,selection,visible)?:error("The selected area contains no visible active-layer artwork.")
        fun encode(pixels:IntArray):String{
            val bitmap=Bitmap.createBitmap(pixels,lift.width,lift.height,Bitmap.Config.ARGB_8888)
            try{val bytes=ByteArrayOutputStream().use{out->check(bitmap.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}
                require(bytes.size<=2*1024*1024){"Selected artwork exceeds the editable 2 MiB image limit."}
                return Base64.getEncoder().encodeToString(bytes)
            }finally{bitmap.recycle()}
        }
        return RasterLift(encode(lift.cut),encode(lift.image),DrawingPoint(lift.left.toDouble()/w,lift.top.toDouble()/h),
            DrawingPoint((lift.left+lift.width).toDouble()/w,(lift.top+lift.height).toDouble()/h))
    }
    /** Actual mask alpha (or inverse) intersected with existing mask. */
    fun selectionMaskPng(selection:DrawingRasterSelection,invert:Boolean=false,existingBase64:String?=null):String{
        require(selection.isValid())
        val w=selection.width;val h=selection.height
        val pixels=selectionMaskPixels(selection,"intersect",existingBase64,invert=invert)
        val mask=Bitmap.createBitmap(pixels,w,h,Bitmap.Config.ARGB_8888)
        try{val bytes=ByteArrayOutputStream().use{out->check(mask.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}
            require(bytes.size<=2*1024*1024){"Selection exceeds the editable mask limit."}
            return Base64.getEncoder().encodeToString(bytes)
        }finally{mask.recycle()}
    }
    internal fun composite(document:DrawingDocument,frameId:String,w:Int,h:Int,cache:LayerCache?,preview:DrawingObject?=null,
      showOnion:Boolean=false,layerAffines:Map<String,AdvancedAffine> = emptyMap()):Bitmap {
        if(preview==null&&layerAffines.isEmpty())cache?.composite(document,frameId,w,h,showOnion)?.let{return it}
        val b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val canvas=NativeCanvas(b)
        drawPaper(canvas,document,w,h)
        val frame=document.frames.find{it.id==frameId} ?: document.activeFrame
        fun compositeFrame(f:DrawingFrame,onion:Boolean){
            if(!f.layerFolders.isNullOrEmpty()||f.layers.any{it.clippingMask==true}||layerAffines.isNotEmpty()){
                val tree=AdvancedLayerTree.nodes(f)
                fun depth(nodes:List<AdvancedLayerNode>):Int=nodes.maxOfOrNull{if(it.folderId!=null)1+depth(it.children)else 0}?:0
                require(w.toLong()*h.toLong()*(depth(tree)+3)<=48_000_000L){"Nested layer compositing exceeds the raster work budget; reduce paper size or group depth."}
                val folders=f.layerFolders.orEmpty().associateBy{it.id};val layers=f.layers.associateBy{it.id}
                data class Held(val bitmap:Bitmap,val owned:Boolean,val opacity:Double)
                fun composeNodes(nodes:List<AdvancedLayerNode>,target:Bitmap){
                    val surface=NativeCanvas(target)
                    fun drawInto(bitmap:Bitmap,opacity:Double,mode:String)=DrawingLayerBlend.draw(target,surface,bitmap,alpha(opacity),mode)
                    var clipBase:Held?=null
                    fun release(){clipBase?.let{if(it.owned)it.bitmap.recycle()};clipBase=null}
                    try{
                        for(node in nodes){
                            val folder=node.folderId?.let{folders[it]}
                            if(folder!=null){
                                release()
                                if(!folder.visible||folder.opacity<=0)continue
                                val image=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
                                try{composeNodes(node.children,image);drawInto(image,folder.opacity,folder.blendMode)}
                                catch(e:Throwable){image.recycle();throw e}
                                clipBase=Held(image,true,folder.opacity);continue
                            }
                            val l=node.layerId?.let{layers[it]}?:continue
                            val clipped=l.clippingMask==true
                            if(!clipped)release()
                            if(!l.visible||l.opacity<=0)continue
                            if(clipped&&clipBase==null)continue
                            val base=cache?.get(l,w,h,document.width)?:renderLayer(l,w,h,document.width)
                            val live=if(!onion&&frameId==document.activeFrameId&&l.id==document.activeLayerId)preview else null
                            var image=if(live!=null){
                                try{
                                    if(l.mask.isNotEmpty()||l.rasterMaskBase64!=null||l.effect!=null||l.advancedMaterial!=null||l.advancedImageEffects!=null)renderLayer(l.copy(objects=l.objects+live),w,h,document.width)
                                    else base.copy(Bitmap.Config.ARGB_8888,true).also{drawLayerMark(it,NativeCanvas(it),live,document.width)}
                                }finally{if(cache==null)base.recycle()}
                            }else base
                            var owned=live!=null||cache==null
                            if(!onion)layerAffines[l.id]?.let{affine->
                                val transformed=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val tc=NativeCanvas(transformed)
                                val matrix=android.graphics.Matrix().apply{setValues(floatArrayOf(affine.a.toFloat(),(affine.c*w/h).toFloat(),(affine.tx*w).toFloat(),(affine.b*h/w).toFloat(),affine.d.toFloat(),(affine.ty*h).toFloat(),0f,0f,1f))}
                                tc.concat(matrix);tc.drawBitmap(image,0f,0f,Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG));if(owned)image.recycle();image=transformed;owned=true
                            }
                            if(clipped){
                                try{
                                    val clip=clipBase?:continue
                                    val content=image.copy(Bitmap.Config.ARGB_8888,true)
                                    try{
                                        NativeCanvas(content).drawBitmap(clip.bitmap,0f,0f,Paint(Paint.FILTER_BITMAP_FLAG).apply{
                                            alpha=alpha(clip.opacity);xfermode=PorterDuffXfermode(PorterDuff.Mode.DST_IN)
                                        })
                                        drawInto(content,l.opacity,l.blendMode)
                                    }finally{content.recycle()}
                                }finally{if(owned)image.recycle()}
                            }else{
                                try{drawInto(image,l.opacity,l.blendMode);clipBase=Held(image,owned,l.opacity)}
                                catch(e:Throwable){if(owned)image.recycle();throw e}
                            }
                        }
                    }finally{release()}
                }
                if(onion){
                    val temp=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
                    try{composeNodes(tree,temp);DrawingLayerBlend.draw(b,canvas,temp,alpha(.20),"normal")}finally{temp.recycle()}
                }else composeNodes(tree,b)
                return
            }
            for(l in f.layers) {
                if(!l.visible||l.opacity<=0)continue
                val base=cache?.get(l,w,h,document.width) ?:renderLayer(l,w,h,document.width)
                val bitmap=if(!onion && preview!=null && frameId==document.activeFrameId && l.id==document.activeLayerId) {
                    if(l.mask.isNotEmpty()||l.rasterMaskBase64!=null||l.effect!=null||l.advancedMaterial!=null||l.advancedImageEffects!=null)
                        renderLayer(l.copy(objects=l.objects+preview),w,h,document.width)
                    else base.copy(Bitmap.Config.ARGB_8888,true).also{drawLayerMark(it,NativeCanvas(it),preview,document.width)}
                }else base
                DrawingLayerBlend.draw(b,canvas,bitmap,alpha(l.opacity*(if(onion).20 else 1.0)),if(onion)"normal" else l.blendMode)
                // Uncached export buffers are consumed synchronously by a
                // software Canvas. Keep cache entries, release temporary layers.
                if(bitmap!==base)bitmap.recycle()
                if(cache==null)base.recycle()
            }
        }
        if(showOnion&&document.onionSkin){val index=document.frames.indexOfFirst{it.id==frameId};if(index>0)compositeFrame(document.frames[index-1],true)}
        compositeFrame(frame,false)
        if(preview==null&&layerAffines.isEmpty())cache?.saveComposite(document,frameId,w,h,showOnion,b)
        return b
    }
    /** Max dimension limits previews, default preserves the requested paper resolution. */
    fun render(document:DrawingDocument,frameId:String=document.activeFrameId,maxDimension:Int=4096):Bitmap {
        require(document.isValid());val scale=min(1.0,maxDimension.coerceIn(64,4096).toDouble()/max(document.width,document.height))
        return composite(document,frameId,(document.width*scale).roundToInt().coerceAtLeast(1),
            (document.height*scale).roundToInt().coerceAtLeast(1),null)
    }
    /** Actual immutable evaluated frame and real isolated layer-affine. Onion
     * is display-only; export calls default to false. */
    fun renderAdvancedAnimationPlan(plan:AdvancedAnimationRenderPlan,maximumSide:Int=1600):Bitmap{
        val doc=plan.document;val scale=min(1.0,maximumSide.coerceIn(64,4096).toDouble()/max(doc.width,doc.height))
        val w=max(1,(doc.width*scale).roundToInt());val h=max(1,(doc.height*scale).roundToInt())
        return composite(doc,doc.activeFrameId,w,h,null,layerAffines=plan.layerAffines)
    }
    fun renderAdvancedAnimation(document:DrawingDocument,state:AdvancedAnimationState,sceneId:String,timeMs:Int,maximumSide:Int=1600,onion:Boolean=false):Bitmap=
        renderAdvancedAnimation(AdvancedAnimationMedia.prepare(document,state),sceneId,timeMs,maximumSide,onion)
    fun renderAdvancedAnimation(projection:AdvancedAnimationProjection,sceneId:String,timeMs:Int,maximumSide:Int=1600,onion:Boolean=false):Bitmap{
        val plan=projection.project(sceneId,timeMs);val doc=plan.document
        if(!onion)return renderAdvancedAnimationPlan(plan,maximumSide)
        val scale=min(1.0,maximumSide.coerceIn(64,4096).toDouble()/max(doc.width,doc.height));val w=max(1,(doc.width*scale).roundToInt());val h=max(1,(doc.height*scale).roundToInt())
        val result=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);val c=NativeCanvas(result)
        try{drawPaper(c,doc,w,h)
            for(sample in projection.onionSamples(sceneId,timeMs)){val prior=projection.project(sample.sample.sceneId,sample.sample.timeMs);val bitmap=composite(prior.document.copy(transparentPaper=true),prior.document.activeFrameId,w,h,null,layerAffines=prior.layerAffines);try{c.drawBitmap(bitmap,0f,0f,Paint(Paint.FILTER_BITMAP_FLAG).apply{alpha=alpha(sample.opacity)})}finally{bitmap.recycle()}}
            val current=composite(doc.copy(transparentPaper=true),doc.activeFrameId,w,h,null,layerAffines=plan.layerAffines);try{c.drawBitmap(current,0f,0f,Paint(Paint.FILTER_BITMAP_FLAG))}finally{current.recycle()};return result
        }catch(t:Throwable){result.recycle();throw t}
    }
    data class ConnectedFill(val pngBase64:String,val topLeft:DrawingPoint,val bottomRight:DrawingPoint)
    fun connectedFill(document:DrawingDocument,point:DrawingPoint):ConnectedFill {
        require(DrawingEditRaster.fits(document.width,document.height)){"Connected fill exceeds the full-resolution pixel budget."}
        val bitmap=render(document)
        try {
            val w=bitmap.width;val h=bitmap.height;val pixels=IntArray(w*h)
            bitmap.getPixels(pixels,0,w,0,0,w,h)
            val x=(point.x*(w-1)).roundToInt().coerceIn(0,w-1);val y=(point.y*(h-1)).roundToInt().coerceIn(0,h-1)
            val region=DrawingPixelTools.floodRegion(pixels,w,h,x,y,color(document.brush.color)) ?:error("The tapped fill region could not be traced.")
            val result=Bitmap.createBitmap(region.pixels,region.width,region.height,Bitmap.Config.ARGB_8888)
            val bytes=try{ByteArrayOutputStream().use{out->check(result.compress(Bitmap.CompressFormat.PNG,100,out));out.toByteArray()}}
                finally{result.recycle()}
            require(bytes.size<=2*1024*1024){"Fill is too detailed for the editable 2 MiB region limit."}
            return ConnectedFill(Base64.getEncoder().encodeToString(bytes),DrawingPoint(region.left.toDouble()/w,region.top.toDouble()/h),
                DrawingPoint((region.left+region.width).toDouble()/w,(region.top+region.height).toDouble()/h))
        }finally{bitmap.recycle()}
    }
    fun png(document:DrawingDocument,frameId:String=document.activeFrameId):ByteArray =
        ByteArrayOutputStream().use { out->
            render(document,frameId).useBitmap{require(it.compress(Bitmap.CompressFormat.PNG,100,out))}
            withPrintResolution(out.toByteArray(),document.resolutionDpi?:300)
        }
    /** Actual physical pixel density in a PNG pHYs chunk. Preserve all image
     * bytes and other chunks; replace existing pHYs if present. */
    fun withPrintResolution(png:ByteArray,dpi:Int):ByteArray{
        require(dpi in 36..1200&&png.size>=33&&png.copyOfRange(0,8).contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))
        val ppm=(dpi/0.0254).roundToInt()
        val data=java.nio.ByteBuffer.allocate(13).put("pHYs".toByteArray(Charsets.US_ASCII)).putInt(ppm).putInt(ppm).put(1).array()
        val crc=java.util.zip.CRC32().apply{update(data)}.value.toInt()
        val out=ByteArrayOutputStream(png.size+21);out.write(png,0,8)
        var pos=8;var wrote=false;while(pos+12<=png.size){
            val len=java.nio.ByteBuffer.wrap(png,pos,4).int
            require(len>=0&&pos.toLong()+12+len<=png.size)
            val name=String(png,pos+4,4,Charsets.US_ASCII)
            if(name!="pHYs")out.write(png,pos,12+len)
            if(name=="IHDR"&&!wrote){out.write(java.nio.ByteBuffer.allocate(4).putInt(9).array());out.write(data);out.write(java.nio.ByteBuffer.allocate(4).putInt(crc).array());wrote=true}
            pos+=12+len
        }
        require(pos==png.size&&wrote)
        return out.toByteArray()
    }
    /** SVG containing the exact rendered artwork, including per-layer erasing,
     * texture and imported pixels. Editable objects stay in the .gdraw file. */
    fun svg(document:DrawingDocument):String {
        val bytes=Base64.getEncoder().encodeToString(png(document))
        return """<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${document.width}" height="${document.height}" viewBox="0 0 ${document.width} ${document.height}"><image width="${document.width}" height="${document.height}" xlink:href="data:image/png;base64,$bytes"/></svg>"""
    }
    private inline fun <T> Bitmap.useBitmap(block:(Bitmap)->T):T=try{block(this)}finally{recycle()}
}
/** Only artwork-affecting state is keyed. Switching brushes, swatches,
 * favourites or an active editing layer must not restart expensive inference. */
private data class LearnedRenderKey(
    val documentId:String,val frame:DrawingFrame,val onion:DrawingFrame?,val paperWidth:Int,val paperHeight:Int,
    val background:String,val textured:Boolean,val transparent:Boolean?,val advancedPaperSurface:String?,val renderWidth:Int,val renderHeight:Int
)
private data class LearnedRenderResult(val key:LearnedRenderKey,val image:Bitmap)
private class LastCommittedDrawing {
    var documentId:String?=null;var frameId:String?=null;var width:Int=0;var height:Int=0;var image:Bitmap?=null
    fun save(doc:DrawingDocument,bitmap:Bitmap){documentId=doc.id;frameId=doc.activeFrameId;width=doc.width;height=doc.height;image=bitmap}
    fun get(doc:DrawingDocument):Bitmap?=image?.takeIf{documentId==doc.id&&frameId==doc.activeFrameId&&width==doc.width&&height==doc.height}
}
private fun learnedRenderKey(doc:DrawingDocument,w:Int,h:Int):LearnedRenderKey?{
    val f=doc.activeFrame
    val prior=if(doc.onionSkin)doc.frames.getOrNull(doc.frames.indexOfFirst{it.id==f.id}-1)else null
    fun has(frame:DrawingFrame?)=frame?.layers?.any{it.visible&&it.opacity>0&&hasHeavyEffects(it)}==true
    if(!has(f)&&!has(prior))return null
    return LearnedRenderKey(doc.id,f,prior,doc.width,doc.height,doc.background,doc.paperTexture,doc.transparentPaper,doc.advancedPaperSurface,w,h)
}
private fun hasHeavyEffects(layer:DrawingLayer)=layer.effect=="learned-denoise"&&(layer.effectAmount?:1.0)>0||layer.advancedMaterial?.strength?.let{it>0}==true||layer.advancedImageEffects?.isIdentity==false
private fun withoutLearnedEffects(doc:DrawingDocument):DrawingDocument=doc.copy(frames=doc.frames.map{frame->
    frame.copy(layers=frame.layers.map{layer->if(hasHeavyEffects(layer))layer.copy(effect=layer.effect.takeUnless{it=="learned-denoise"},effectAmount=layer.effectAmount.takeUnless{layer.effect=="learned-denoise"},advancedMaterial=null,advancedImageEffects=null)else layer})
})
private data class DrawingViewport(val rect:RectF,val renderWidth:Int,val renderHeight:Int)
private fun viewport(doc:DrawingDocument,view:IntSize,zoom:Float,pan:Offset):DrawingViewport{
    if(view.width<=0||view.height<=0)return DrawingViewport(RectF(),1,1)
    val fit=min(view.width.toFloat()/doc.width,view.height.toFloat()/doc.height)
    val scale=fit*zoom.coerceIn(.25f,8f)
    val w=doc.width*scale;val h=doc.height*scale
    val cx=view.width/2f+pan.x;val cy=view.height/2f+pan.y
    // Full page remains visible at fit. Raster cap keeps interaction memory bounded.
    val raster=min(1.0,1536.0/max(doc.width,doc.height)).coerceAtMost(max(fit.toDouble(),.25))
    return DrawingViewport(RectF(cx-w/2,cy-h/2,cx+w/2,cy+h/2),
        (doc.width*raster).roundToInt().coerceAtLeast(1),(doc.height*raster).roundToInt().coerceAtLeast(1))
}
private fun canvasPoint(x:Float,y:Float,rect:RectF,pressure:Float=1f,tilt:Float=0f,elapsedMs:Double?=null):DrawingPoint?{
    if(rect.width()<=0 || rect.height()<=0)return null
    return DrawingPoint(((x-rect.left)/rect.width()).toDouble().coerceIn(0.0,1.0),((y-rect.top)/rect.height()).toDouble().coerceIn(0.0,1.0),
        pressure.toDouble().coerceIn(0.0,1.0),tilt.toDouble().coerceIn(0.0,1.0),elapsedMs)
}
private fun drawAdvancedGuides(c:NativeCanvas,r:RectF,doc:DrawingDocument,state:AdvancedGuideState,paths:List<GeometryPath>){
    if(state.opacity<=0||paths.isEmpty())return
    val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.parseColor(state.color);alpha=(state.opacity*255).roundToInt().coerceIn(0,255);style=Paint.Style.STROKE;strokeWidth=1f}
    fun x(p:GeometryPoint)=r.left+(p.x/doc.width*r.width()).toFloat()
    fun y(p:GeometryPoint)=r.top+(p.y/doc.height*r.height()).toFloat()
    c.save();c.clipRect(r)
    try{for(guide in paths){val nodes=guide.nodes;val first=nodes.firstOrNull()?:continue;val path=Path();path.moveTo(x(first.point),y(first.point));val count=if(guide.closed)nodes.size else nodes.size-1
        for(i in 0 until count){val a=nodes[i];val b=nodes[(i+1)%nodes.size];if(a.outgoing==null&&b.incoming==null)path.lineTo(x(b.point),y(b.point))else{val c1=a.outgoing?:a.point;val c2=b.incoming?:b.point;path.cubicTo(x(c1),y(c1),x(c2),y(c2),x(b.point),y(b.point))}}
        if(guide.closed)path.close();c.drawPath(path,paint)
    }}finally{c.restore()}
}
private fun drawGuideMeasurement(c:NativeCanvas,r:RectF,engine:DrawingEngine){
    val points=engine.advancedMeasurementPoints;if(points.size<2)return;val a=points.first();val b=points.last()
    val x=r.left+a.x.toFloat()*r.width();val y=r.top+a.y.toFloat()*r.height();val xx=r.left+b.x.toFloat()*r.width();val yy=r.top+b.y.toFloat()*r.height()
    val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.rgb(244,221,144);strokeWidth=2f;style=Paint.Style.STROKE}
    c.drawLine(x,y,xx,yy,paint);c.drawCircle(x,y,4f,paint);c.drawCircle(xx,yy,4f,paint)
    val result=engine.measureAdvancedGuide(GeometryPoint(a.x*engine.document.width,a.y*engine.document.height),GeometryPoint(b.x*engine.document.width,b.y*engine.document.height))?:return
    val label=String.format(java.util.Locale.US,"%.2f %s • %.1f°",result.length,engine.advancedGuideState.measurementUnit,result.angle)
    paint.style=Paint.Style.FILL;paint.textSize=14f;val tx=((x+xx)/2).coerceIn(r.left+3,r.right-3);val ty=((y+yy)/2-9).coerceIn(r.top+16,r.bottom-3)
    val w=paint.measureText(label);val bg=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=0xE9232924.toInt()};c.drawRoundRect(RectF(tx-5,ty-15,tx+w+5,ty+4),4f,4f,bg);c.drawText(label,tx,ty,paint)
}
private fun guides(c:NativeCanvas,r:RectF,guide:DrawingGuide){
    if(guide.kind=="none")return
    val p=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.argb(85,215,202,131);strokeWidth=1f}
    c.save();c.clipRect(r)
    val stepX=(r.width()*guide.spacing).toFloat().coerceAtLeast(7f);val stepY=(r.height()*guide.spacing).toFloat().coerceAtLeast(7f)
    when(guide.kind){
        "ruler"->{c.drawLine(r.centerX(),r.top,r.centerX(),r.bottom,p);c.drawLine(r.left,r.centerY(),r.right,r.centerY(),p)
            var x=r.left;while(x<=r.right){c.drawLine(x,r.centerY()-5,x,r.centerY()+5,p);x+=stepX}}
        "perspective"->{val cx=r.centerX();val cy=r.centerY()
            for(i in 0..12){val x=r.left+r.width()*i/12;c.drawLine(cx,cy,x,r.top,p);c.drawLine(cx,cy,x,r.bottom,p)}
            c.drawLine(r.left,cy,r.right,cy,p)}
        "isometric"->{var y=r.top-r.width();while(y<r.bottom+r.width()){c.drawLine(r.left,y,r.right,y+r.width()*.577f,p)
            c.drawLine(r.left,y,r.right,y-r.width()*.577f,p);y+=stepY}}
        else->{var x=r.left;while(x<=r.right){c.drawLine(x,r.top,x,r.bottom,p);x+=stepX}
            var y=r.top;while(y<=r.bottom){c.drawLine(r.left,y,r.right,y,p);y+=stepY}}
    }
    c.restore()
}
private fun gestureOverlay(c:NativeCanvas,rect:RectF,points:List<DrawingPoint>,lasso:Boolean,ellipse:Boolean=false){
    if(points.size<2)return
    val p=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.rgb(239,220,132);style=Paint.Style.STROKE;strokeWidth=1.5f
        pathEffect=android.graphics.DashPathEffect(floatArrayOf(7f,5f),0f)}
    fun x(pt:DrawingPoint)=rect.left+pt.x.toFloat()*rect.width()
    fun y(pt:DrawingPoint)=rect.top+pt.y.toFloat()*rect.height()
    if(lasso){val path=Path();path.moveTo(x(points.first()),y(points.first()));points.drop(1).forEach{path.lineTo(x(it),y(it))};c.drawPath(path,p)}
    else{val a=points.first();val b=points.last();val r=RectF(min(x(a),x(b)),min(y(a),y(b)),max(x(a),x(b)),max(y(a),y(b)));if(ellipse)c.drawOval(r,p)else c.drawRect(r,p)}
}
private fun selectionOverlay(c:NativeCanvas,rect:RectF,doc:DrawingDocument,selection:Set<String>){
    val selected=doc.activeLayer.objects.filter{it.id in selection};if(selected.isEmpty())return
    val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=NativeColor.rgb(239,220,132);style=Paint.Style.STROKE;strokeWidth=1.5f
        pathEffect=android.graphics.DashPathEffect(floatArrayOf(7f,5f),0f)}
    val points=selected.flatMap{o->
        if(o.advancedAffine!=null){val x=o.points.minOf{it.x};val y=o.points.minOf{it.y};val xx=o.points.maxOf{it.x};val yy=o.points.maxOf{it.y};listOf(DrawingPoint(x,y),DrawingPoint(xx,y),DrawingPoint(xx,yy),DrawingPoint(x,yy)).map(o.advancedAffine::map)}else o.points
    };if(points.isEmpty())return
    val pad=6f;val l=rect.left+points.minOf{it.x}.toFloat()*rect.width()-pad;val r=rect.left+points.maxOf{it.x}.toFloat()*rect.width()+pad
    val t=rect.top+points.minOf{it.y}.toFloat()*rect.height()-pad;val b=rect.top+points.maxOf{it.y}.toFloat()*rect.height()+pad
    c.drawRect(l,t,r,b,paint)
}

/** Actual stylus/finger input uses MotionEvent pressure, tilt and history.
 * Two-finger navigation cancels the pending mark; no accidental strokes. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun DrawingCanvas(engine:DrawingEngine,modifier:Modifier=Modifier,zoom:Float=1f,onChanged:()->Unit,
  onZoomChanged:(Float)->Unit={},modelRevision:Int=0,navigationOnly:Boolean=false,
  showAdvancedGuides:Boolean=true,diagramEditing:Boolean=false,onDiagramNodeSelected:(String?)->Unit={},vectorDirect:AdvancedDirectPath?=null,onDiagramEdgeSelected:(String)->Unit={},selectedDiagramEdgeId:String?=null) {
    val context=LocalContext.current
    DisposableEffect(vectorDirect){onDispose{vectorDirect?.cancelPointer()}}
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    var measured by remember{mutableStateOf(IntSize.Zero)}
    var pan by remember{mutableStateOf(Offset.Zero)}
    var viewportRotation by remember(engine){mutableFloatStateOf(0f)}
    var rotateStart by remember{mutableFloatStateOf(0f)}
    var initialAngle by remember{mutableFloatStateOf(0f)}
    var stylusId by remember{mutableIntStateOf(-1)}
    val canvasFocus=remember{FocusRequester()}
    var localZoom by remember{mutableFloatStateOf(zoom.coerceIn(.25f,8f))}
    LaunchedEffect(zoom){val next=zoom.coerceIn(.25f,8f);if(abs(localZoom-next)>.0001f){localZoom=next;if(abs(next-1f)<.001f)pan=Offset.Zero}}
    var revision by remember{mutableIntStateOf(0)}
    var pointerActive by remember{mutableStateOf(false)}
    var onePanLast by remember{mutableStateOf<Offset?>(null)}
    var navigating by remember{mutableStateOf(false)}
    var distance by remember{mutableFloatStateOf(0f)}
    var center by remember{mutableStateOf(Offset.Zero)}
    var multiStart by remember{mutableStateOf(Offset.Zero)}
    var multiDistance by remember{mutableFloatStateOf(0f)}
    var multiMoved by remember{mutableStateOf(false)}
    var multiStartedAt by remember{mutableLongStateOf(0L)}
    var maxFingers by remember{mutableIntStateOf(0)}
    val cache=remember(engine){DrawingRaster.LayerCache()}
    val scope=rememberCoroutineScope()
    var processing by remember(engine){mutableStateOf<String?>(null)}
    var tapStart by remember{mutableStateOf<Offset?>(null)}
    var previewJob:Job? by remember(engine){mutableStateOf<Job?>(null)}
    var asyncPreview:Bitmap? by remember(engine){mutableStateOf<Bitmap?>(null)}
    var pendingBlend:DrawingObject? by remember(engine){mutableStateOf<DrawingObject?>(null)}
    var failedPreviewId:String? by remember(engine){mutableStateOf<String?>(null)}
    // Jobs belong to this canvas; never apply a completed worker result to
    // another document, layer or cancelled gesture.
    DisposableEffect(engine,cache){onDispose{previewJob?.cancel();cache.clear();pendingBlend=null;asyncPreview=null}}
    val changed by rememberUpdatedState(onChanged)
    val zoomChanged by rememberUpdatedState(onZoomChanged)
    val actual=engine.document
    val lastCommitted=remember(engine){LastCommittedDrawing()}
    var learnedResult by remember(engine){mutableStateOf<LearnedRenderResult?>(null)}
    var learnedFailed by remember(engine){mutableStateOf<LearnedRenderKey?>(null)}
    var retryNonce by remember(engine){mutableIntStateOf(0)}
    val currentViewport=viewport(actual,measured,localZoom,pan)
    val diagramProjection=rememberDiagramProjection(diagramEditing,actual,currentViewport.renderWidth,currentViewport.renderHeight)
    val diagramInput=remember(engine,diagramEditing){DiagramPointerState()}
    val pickNode by rememberUpdatedState(onDiagramNodeSelected);val pickEdge by rememberUpdatedState(onDiagramEdgeSelected)
    DisposableEffect(diagramInput){onDispose{diagramInput.interrupt()}}
    val learnedKey=if(measured.width>0&&measured.height>0)learnedRenderKey(actual,currentViewport.renderWidth,currentViewport.renderHeight)else null
    val latestLearnedRequest by rememberUpdatedState(learnedKey to retryNonce)
    val latestDocument by rememberUpdatedState(actual)
    val learningPending=learnedKey!=null&&learnedResult?.key!=learnedKey&&learnedFailed!=learnedKey
    val learningBlocked=learnedKey!=null&&learnedResult?.key!=learnedKey
    LaunchedEffect(engine){
        // collectLatest cancels and joins the previous worker before starting
        // the latest request. Inference itself is bounded CPU work; no queue
        // of outdated full-paper requests can accumulate.
        snapshotFlow{latestLearnedRequest}.collectLatest{request->
            val key=request.first ?:return@collectLatest
            if(learnedResult?.key==key)return@collectLatest
            if(latestLearnedRequest!=request)return@collectLatest
            val snapshot=latestDocument
            try{
                val bitmap=withContext(Dispatchers.Default){
                    DrawingRaster.composite(snapshot,key.frame.id,key.renderWidth,key.renderHeight,null,showOnion=true)
                }
                if(latestLearnedRequest==request){
                    learnedResult=LearnedRenderResult(key,bitmap);learnedFailed=null;revision++
                }else bitmap.recycle() // never published to a display list
            }catch(e:CancellationException){throw e}
            catch(e:Exception){
                if(latestLearnedRequest==request){learnedFailed=key;engine.reportError("Enhancement preview could not render. Your drawing is intact.");changed()}
            }catch(_:OutOfMemoryError){
                if(latestLearnedRequest==request){learnedFailed=key;engine.reportError("Not enough memory for the enhancement preview. Try a smaller canvas.");changed()}
            }
        }
    }
    @Suppress("UNUSED_VARIABLE") val refreshCommitted=modelRevision
    val advancedGuide=actual.advancedGuideState
    val advancedGuidePaths=remember(advancedGuide,actual.width,actual.height){advancedGuide?.let{runCatching{it.paths(actual.width,actual.height)}.getOrDefault(emptyList())}.orEmpty()}
    val rasterSelection=engine.rasterSelection
    // Display-only max-pooled tint retains isolated selected pixels without a second full-size mask bitmap.
    val selectionTint=remember(rasterSelection){rasterSelection?.let{v->
        val factor=min(1.0,768.0/max(v.width,v.height));val w=max(1,(v.width*factor).roundToInt());val h=max(1,(v.height*factor).roundToInt())
        val tint=IntArray(w*h)
        for(y in 0 until v.height)for(x in 0 until v.width){val a=v.pixels[y*v.width+x] ushr 24;if(a==0)continue;val target=(y*h/v.height)*w+x*w/v.width
            val alpha=max(tint[target] ushr 24,(a*72+127)/255);tint[target]=(alpha shl 24) or 0x00EEDC84}
        Bitmap.createBitmap(tint,w,h,Bitmap.Config.ARGB_8888)
    }}
    DisposableEffect(selectionTint){onDispose{selectionTint?.recycle()}}
    val selectedPixelCount=remember(rasterSelection){rasterSelection?.pixels?.count{it!=0}?:0}
    val summary="Objects ${actual.activeFrame.layers.sumOf{it.objects.size}}; Layers ${actual.activeFrame.layers.size}; Visible layers ${actual.activeFrame.layers.count{it.visible}}; Frames ${actual.frames.size}; Selected objects ${engine.selection.size}; Raster selection ${if(rasterSelection==null)"none" else "active"}; Selected pixels $selectedPixelCount"
    fun finishAdvancedRegion(points:List<DrawingPoint>){
        if(points.isEmpty()||processing!=null)return
        val snapshot=engine.document;val options=engine.advancedSelectionSettings;val prior=engine.rasterSelection
        processing="Selecting region…"
        scope.launch{
            try{val prepared=withContext(Dispatchers.Default){AdvancedSelection.prepare(prior,DrawingRaster.advancedSelection(snapshot,options,points),options)}
                if(engine.document==snapshot&&engine.advancedSelectionActive&&engine.advancedSelectionSettings==options)engine.installAdvancedSelection(prior,options,prepared)
                else engine.reportError("Selection settings changed before tracing finished. Try again.")
            }catch(e:CancellationException){throw e}catch(e:Exception){engine.reportError(e.message?.take(180)?:"Could not trace the selected region.")}
            catch(_:OutOfMemoryError){engine.reportError("Not enough memory for this selection. Try smaller paper.")}
            finally{processing=null;revision++;changed()}
        }
    }
    fun startPixelTap(point:DrawingPoint,tool:String){
        if(processing!=null||tool !in setOf("fill.solid","color.pick","select.magic"))return
        val snapshot=engine.document
        if(tool=="fill.solid"&&(!snapshot.activeLayer.visible||snapshot.activeLayer.locked)){
            engine.reportError(if(snapshot.activeLayer.locked)"Unlock the active layer before filling" else "Show the active layer before filling")
            changed();return
        }
        processing=when(tool){"fill.solid"->"Filling…";"select.magic"->"Selecting region…";else->"Sampling colour…"}
        scope.launch {
            try{
                if(tool=="fill.solid"){
                    val fill=withContext(Dispatchers.Default){DrawingRaster.connectedFill(snapshot,point)}
                    if(engine.document==snapshot&&engine.toolId==tool){
                        engine.insertFillRegion(fill.pngBase64,fill.topLeft,fill.bottomRight)
                    }else engine.reportError("Drawing changed before the fill finished. Tap again.")
                }else if(tool=="select.magic"){
                    val selected=withContext(Dispatchers.Default){DrawingRaster.magicSelection(snapshot,point)}
                    if(engine.document==snapshot&&engine.toolId==tool)engine.setRasterSelection(selected)
                    else engine.reportError("Drawing changed before selection finished. Tap again.")
                }else{
                    val sample=withContext(Dispatchers.Default){
                        val image=DrawingRaster.render(snapshot,maxDimension=1024)
                        try{image.getPixel((point.x*(image.width-1)).toInt(),(point.y*(image.height-1)).toInt())}finally{image.recycle()}
                    }
                    if(engine.document==snapshot&&engine.toolId==tool)engine.setBrush(color=String.format(java.util.Locale.US,"#%06X",sample and 0xFFFFFF))
                    else engine.reportError("Drawing changed before the colour was sampled. Tap again.")
                }
            }catch(e:CancellationException){throw e}
            catch(e:Exception){engine.reportError(e.message?.take(180) ?: "The pixel operation could not be completed.")}
            catch(_:OutOfMemoryError){engine.reportError("Not enough memory for this pixel operation. Try a smaller canvas.")}
            finally{processing=null;revision++;changed()}
        }
    }
    fun scheduleBlendPreview(){
        val current=engine.preview ?:return
        if((current.shape !in setOf("pixel-smudge","pixel-blur","pixel-mix")&&engine.document.activeLayer.effect==null&&!hasHeavyEffects(engine.document.activeLayer))||current.id==failedPreviewId)return
        pendingBlend=current.copy(points=current.points.toList())
        if(previewJob?.isActive==true)return
        val snapshot=engine.document
        previewJob=scope.launch{
            fun failed(message:String){
                // Ignore obsolete gesture results. Preserve the actual
                // pending mark; only its disposable live preview failed.
                if(engine.document==snapshot&&engine.preview?.id==current.id&&pointerActive){
                    failedPreviewId=current.id;pendingBlend=null;asyncPreview=null
                    engine.reportError(message);revision++;changed()
                }
            }
            try{
                while(pendingBlend!=null){
                    val mark=pendingBlend ?:break;pendingBlend=null
                    // Live raster preview is coalesced and deliberately scaled to
                    // at most 768 px. Actual render/export replays at paper pixels.
                    val rendered=withContext(Dispatchers.Default){
                        val scale=min(1.0,768.0/max(snapshot.width,snapshot.height))
                        DrawingRaster.composite(snapshot,snapshot.activeFrameId,(snapshot.width*scale).roundToInt().coerceAtLeast(1),
                            (snapshot.height*scale).roundToInt().coerceAtLeast(1),null,mark,true)
                    }
                    if(engine.document==snapshot&&engine.preview?.id==mark.id&&pointerActive){
                        asyncPreview=rendered;revision++
                    }else rendered.recycle()
                }
            }catch(e:CancellationException){throw e}
            catch(_:OutOfMemoryError){failed("Not enough memory for the live effect preview. Your drawing is intact.")}
            catch(e:Exception){failed("Drawing preview could not render. Your drawing is intact.")}
        }
    }
    fun cancelBlendPreview(){pendingBlend=null;previewJob?.cancel();previewJob=null;asyncPreview=null;failedPreviewId=null}
    fun gestureAction(action:String):Boolean=when(action){
        "undo"->if(vectorDirect?.pending==true)vectorDirect.undoAnchor() else engine.undo();"redo"->vectorDirect?.pending!=true&&engine.redo();"switch-tool"->engine.switchAdvancedTool()
        "fit"->{pan=Offset.Zero;viewportRotation=0f;localZoom=1f;zoomChanged(1f);true}
        else->false
    }
    Box(modifier.focusRequester(canvasFocus).onPreviewKeyEvent{event->
        val native=event.nativeKeyEvent
        if(native.action!=KeyEvent.ACTION_DOWN||native.isCtrlPressed||native.isAltPressed||native.isMetaPressed||native.repeatCount>0)return@onPreviewKeyEvent false
        val code=native.unicodeChar
        if(code<=0||code>127)return@onPreviewKeyEvent false
        val key=code.toChar().lowercase()
        if(engine.advancedToolPresetState.shortcuts?.containsKey(key)!=true)return@onPreviewKeyEvent false
        val applied=engine.applyAdvancedShortcut(key);if(applied){changed();revision++};applied
    }.focusable().onSizeChanged{measured=it}.semantics{contentDescription="Drawing canvas";stateDescription=summary}){
        Canvas(Modifier.matchParentSize().pointerInteropFilter{event->
            val vp=viewport(engine.document,measured,localZoom,pan)
            val settings=engine.document.advancedInputSettings
            fun isPen(index:Int)=event.getToolType(index) in setOf(MotionEvent.TOOL_TYPE_STYLUS,MotionEvent.TOOL_TYPE_ERASER)
            fun angle()=atan2(event.getY(1)-event.getY(0),event.getX(1)-event.getX(0))*180f/PI.toFloat()
            fun localPoint(x:Float,y:Float,pressure:Float=1f,tilt:Float=0f,time:Double?=null,pen:Boolean=false,insideRequired:Boolean=false):DrawingPoint?{
                val theta=-viewportRotation*PI/180.0;val dx=x-vp.rect.centerX();val dy=y-vp.rect.centerY()
                val xx=vp.rect.centerX()+(dx*cos(theta)-dy*sin(theta)).toFloat()
                val yy=vp.rect.centerY()+(dx*sin(theta)+dy*cos(theta)).toFloat()
                if(insideRequired&&!vp.rect.contains(xx,yy)&&vectorDirect?.mode!=AdvancedDirectPath.Mode.NODE)return null
                val raw=canvasPoint(xx,yy,vp.rect,pressure,tilt,time)?:return null
                val adjusted=settings?.calibrated(raw,engine.document.width,engine.document.height,pen)?:raw
                if(vectorDirect==null)return adjusted
                // Bézier controls may legally be outside the paper; raster ink remains clamped.
                val ex=(xx-vp.rect.left)/vp.rect.width()-raw.x;val ey=(yy-vp.rect.top)/vp.rect.height()-raw.y
                return adjusted.copy(x=(adjusted.x+ex).coerceIn(-2.0,3.0),y=(adjusted.y+ey).coerceIn(-2.0,3.0))
            }
            fun point(index:Int,history:Int?=null,insideRequired:Boolean=false):DrawingPoint?{
                if(index<0||index>=event.pointerCount)return null
                val pen=isPen(index);val p=if(!pen)1f else if(history==null)event.getPressure(index)else event.getHistoricalPressure(index,history)
                val t=if(!pen)0f else abs(if(history==null)event.getAxisValue(MotionEvent.AXIS_TILT,index)else event.getHistoricalAxisValue(MotionEvent.AXIS_TILT,index,history))/(PI.toFloat()/2)
                val x=if(history==null)event.getX(index)else event.getHistoricalX(index,history)
                val y=if(history==null)event.getY(index)else event.getHistoricalY(index,history)
                val time=(if(history==null)event.eventTime else event.getHistoricalEventTime(history))-event.downTime
                return localPoint(x,y,p,t,time.toDouble().coerceAtLeast(0.0),pen,insideRequired)
            }
            fun finishPointer(index:Int){
                if(pointerActive&&!navigating){
                    val tap=tapStart
                    if(vectorDirect!=null){point(index)?.let{vectorDirect.end(engine,it)};changed()}
                    else if(diagramEditing){
                        val press=diagramInput.pending;diagramInput.pending=null
                        if(press==null){point(index)?.let(engine::appendAdvancedDiagramGesture);engine.endAdvancedDiagramGesture();changed()}
                        else{
                            press.sample(event.getX(index),event.getY(index));val end=point(index)?:press.start
                            val tolerance=8.0*context.resources.displayMetrics.density*press.projection.w/vp.rect.width().coerceAtLeast(1f)
                            scope.launch{
                                val hit=press.projection.complete.await()?:return@launch
                                if(diagramInput.serial!=press.serial||engine.document!==press.doc)return@launch
                                val start=press.projection.xy(press.start);val node=hit.nodeAt(start)
                                if(node!=null){
                                    pickNode(node)
                                    if(press.moved&&engine.beginAdvancedDiagramGesture(press.start,node)!=null){engine.appendAdvancedDiagramGesture(end);engine.endAdvancedDiagramGesture();changed()}
                                }else if(!press.moved){val edge=hit.connectorAt(start,tolerance);if(edge!=null)pickEdge(edge)else pickNode(null)}
                            }
                        }
                    }
                    else if(tap!=null&&hypot(event.getX(index)-tap.x,event.getY(index)-tap.y)<=max(16f,min(vp.rect.width(),vp.rect.height())*.035f)){
                        point(index)?.let{startPixelTap(it,engine.toolId)}
                    }else if(tap==null){
                        point(index)?.let(engine::append)
                        if(engine.advancedSelectionActive){val points=engine.finishAdvancedSelectionGesture();if(points.isEmpty())changed()else finishAdvancedRegion(points)}else{engine.end();changed()}
                    }
                }
                cancelBlendPreview();tapStart=null;onePanLast=null;pointerActive=false;stylusId=-1
            }
            fun startPointer(index:Int){
                diagramInput.interrupt()
                val stylus=isPen(index);stylusId=if(stylus)event.getPointerId(index)else -1
                val p=point(index,insideRequired=true)
                pointerActive=!navigationOnly&&processing==null&&!learningBlocked&&p!=null&&(stylus||(settings?.fingerDrawing?: (engine.document.fingerDrawing!=false)));tapStart=null
                cancelBlendPreview()
                if(pointerActive&&p!=null){
                    if(vectorDirect!=null){pointerActive=vectorDirect.begin(engine,p,14.0*context.resources.displayMetrics.density*engine.document.width/vp.rect.width().coerceAtLeast(1f));if(!pointerActive)changed()}
                    else if(diagramEditing){
                        val projection=diagramProjection
                        if(projection==null){pickNode(null);pointerActive=false}
                        else{
                            val id=projection.ready?.nodeAt(projection.xy(p))
                            if(id!=null){val actualId=engine.beginAdvancedDiagramGesture(p,id);pickNode(actualId);pointerActive=actualId!=null}
                            else diagramInput.pending=DiagramDeferredPress(projection,engine.document,p,diagramInput.serial,event.getX(index),event.getY(index),android.view.ViewConfiguration.get(context).scaledTouchSlop.toFloat())
                        }
                    }
                    else if(!engine.advancedSelectionActive&&engine.toolId in setOf("color.pick","fill.solid","select.magic"))tapStart=Offset(event.getX(index),event.getY(index))
                    else if(!engine.begin(p)){pointerActive=false;changed()}
                    else if(engine.toolId.startsWith("blend.")||(engine.document.activeLayer.effect!=null||hasHeavyEffects(engine.document.activeLayer)))scheduleBlendPreview()
                    revision++
                }
            }
            when(event.actionMasked){
                MotionEvent.ACTION_DOWN->{
                    navigating=false;maxFingers=1;multiMoved=false;canvasFocus.requestFocus()
                    onePanLast=if(navigationOnly)Offset(event.x,event.y)else null
                    startPointer(0)
                }
                MotionEvent.ACTION_POINTER_DOWN->{
                    // A tracked active pen keeps ownership. Palm/finger contacts
                    // do not cancel, draw, or trigger multi-touch gestures.
                    if(settings?.palmRejection==true&&stylusId<0&&isPen(event.actionIndex)&&!navigationOnly){
                        // A real pen arriving after a resting finger supersedes
                        // that uncommitted finger mark, rather than starting zoom.
                        vectorDirect?.cancelPointer();engine.cancel();navigating=false;maxFingers=1;multiMoved=false;onePanLast=null
                        startPointer(event.actionIndex)
                    }else if(stylusId<0||settings?.palmRejection!=true){
                        diagramInput.interrupt();vectorDirect?.cancelPointer();engine.cancel();cancelBlendPreview();tapStart=null;onePanLast=null;pointerActive=false;stylusId=-1;navigating=true
                        if(event.pointerCount>=2){distance=hypot(event.getX(1)-event.getX(0),event.getY(1)-event.getY(0));rotateStart=angle();initialAngle=rotateStart
                            center=Offset((event.getX(0)+event.getX(1))/2,(event.getY(0)+event.getY(1))/2)
                            if(event.pointerCount==2||event.pointerCount==3&&settings?.threeFingerSwipe in setOf("undo","redo","switch-tool")){multiStartedAt=event.eventTime;multiStart=center;multiDistance=distance}
                            maxFingers=max(maxFingers,event.pointerCount)}
                        revision++
                    }
                }
                MotionEvent.ACTION_MOVE->{
                    if(navigating&&event.pointerCount>=2){
                        val nextDistance=hypot(event.getX(1)-event.getX(0),event.getY(1)-event.getY(0))
                        val nextCenter=Offset((event.getX(0)+event.getX(1))/2,(event.getY(0)+event.getY(1))/2)
                        val nextAngle=angle();val rotationDelta=((nextAngle-rotateStart+540)%360)-180
                        if(hypot(nextCenter.x-multiStart.x,nextCenter.y-multiStart.y)>12f||abs(nextDistance-multiDistance)>12f||settings?.twoFingerRotate==true&&abs(((nextAngle-initialAngle+540)%360)-180)>4f)multiMoved=true
                        val swipe=maxFingers>=3&&settings?.threeFingerSwipe in setOf("undo","redo","switch-tool")
                        if(!swipe&&distance>1&&nextDistance>1&&multiMoved){
                            val oldZoom=localZoom;val newZoom=if(settings?.pinchZoom!=false)(oldZoom*nextDistance/distance).coerceIn(.25f,8f)else oldZoom
                            val origin=Offset(measured.width/2f,measured.height/2f);val target=if(settings?.twoFingerPan!=false)nextCenter else center
                            val off=(origin+pan-center)*(newZoom/oldZoom);val turn=if(settings?.twoFingerRotate==true)rotationDelta*PI/180.0 else 0.0
                            pan=Offset((off.x*cos(turn)-off.y*sin(turn)).toFloat(),(off.x*sin(turn)+off.y*cos(turn)).toFloat())+target-origin
                            val limitX=vp.rect.width()+measured.width;val limitY=vp.rect.height()+measured.height
                            pan=Offset(pan.x.coerceIn(-limitX,limitX),pan.y.coerceIn(-limitY,limitY))
                            localZoom=newZoom;if(newZoom!=oldZoom)zoomChanged(newZoom)
                            if(settings?.twoFingerRotate==true)viewportRotation=(viewportRotation+rotationDelta)%360
                            revision++
                        }
                        distance=nextDistance;center=nextCenter;rotateStart=nextAngle
                    }else if(navigationOnly&&!navigating&&event.pointerCount==1){
                        val current=Offset(event.x,event.y);val previous=onePanLast
                        if(previous!=null){val value=pan+current-previous;val limitX=vp.rect.width()+measured.width;val limitY=vp.rect.height()+measured.height
                            pan=Offset(value.x.coerceIn(-limitX,limitX),value.y.coerceIn(-limitY,limitY))}
                        onePanLast=current;revision++
                    }else if(pointerActive&&!navigating&&tapStart==null){
                        val index=if(stylusId>=0)event.findPointerIndex(stylusId)else 0
                        if(index>=0){
                            if(vectorDirect!=null)point(index)?.let{vectorDirect.move(engine,it)}
                            else if(diagramEditing){val press=diagramInput.pending
                                if(press==null)point(index)?.let(engine::appendAdvancedDiagramGesture)
                                else{for(h in 0 until event.historySize)press.sample(event.getHistoricalX(index,h),event.getHistoricalY(index,h));press.sample(event.getX(index),event.getY(index))}}
                            else{
                                for(i in 0 until event.historySize){point(index,i)?.let(engine::append)}
                                point(index)?.let(engine::append)
                                if(engine.toolId.startsWith("blend.")||(engine.document.activeLayer.effect!=null||hasHeavyEffects(engine.document.activeLayer)))scheduleBlendPreview()
                            };revision++
                        }
                    }
                }
                MotionEvent.ACTION_POINTER_UP->{
                    if(stylusId>=0&&settings?.palmRejection==true){
                        if(event.getPointerId(event.actionIndex)==stylusId){finishPointer(event.actionIndex);revision++}
                    }else{pointerActive=false;navigating=true}
                }
                MotionEvent.ACTION_UP->{
                    if(pointerActive&&!navigating)finishPointer(0)
                    else if(navigating){
                        engine.cancel()
                        if(settings==null){if(engine.document.twoFingerUndo==true&&maxFingers==2&&!multiMoved&&event.eventTime-multiStartedAt<=320){if(vectorDirect?.pending==true)vectorDirect.undoAnchor() else engine.undo();changed()}}
                        else if(event.eventTime-multiStartedAt<=600){
                            val action=when{
                                maxFingers==3&&multiMoved&&hypot(center.x-multiStart.x,center.y-multiStart.y)>40f->settings.threeFingerSwipe?:"none"
                                maxFingers==3&&!multiMoved->settings.threeFingerTap
                                maxFingers==2&&!multiMoved->settings.twoFingerTap
                                else->"none"}
                            if(gestureAction(action))changed()
                        }
                    }
                    cancelBlendPreview();tapStart=null;onePanLast=null;pointerActive=false;navigating=false;stylusId=-1;revision++
                }
                MotionEvent.ACTION_CANCEL->{diagramInput.interrupt();vectorDirect?.cancelPointer();engine.cancel();cancelBlendPreview();tapStart=null;onePanLast=null;pointerActive=false;navigating=false;stylusId=-1;revision++}
            }
            true
        }){
            revision // drawing-phase invalidation during an active mark
            // The engine is intentionally a mutable object; a stable identity
            // must not allow Compose to skip Undo/Redo or layer/frame changes.
            @Suppress("UNUSED_VARIABLE") val committedRevision=modelRevision
            val display=engine.displayDocument;val doc=vectorDirect?.preview(display)?:display
            val vp=viewport(doc,measured,localZoom,pan)
            if(vp.rect.isEmpty)return@Canvas
            val mark=engine.preview
            val pixelBlend=mark!=null&&(mark.shape in setOf("pixel-smudge","pixel-blur","pixel-mix")||(doc.activeLayer.effect!=null||hasHeavyEffects(doc.activeLayer)))
            val bitmap=when{
                pixelBlend&&asyncPreview!=null->asyncPreview!!
                learnedKey!=null->{
                    // Never execute learned full-paper inference on Canvas/UI.
                    // During a real gesture, show the actual unfiltered mark or
                    // moved geometry until the coalesced effect preview arrives.
                    val truePixelBlend=mark?.shape in setOf("pixel-smudge","pixel-blur","pixel-mix")
                    val transient=doc!=actual || (mark!=null&&!truePixelBlend)
                    if(transient&&learnedResult?.key==learnedKey){
                        DrawingRaster.composite(withoutLearnedEffects(doc),doc.activeFrameId,vp.renderWidth,vp.renderHeight,cache,mark,true)
                    }else learnedResult?.takeIf{it.key==learnedKey}?.image?.also{lastCommitted.save(actual,it)}
                        ?:lastCommitted.get(actual)
                        ?:DrawingRaster.composite(withoutLearnedEffects(actual),actual.activeFrameId,vp.renderWidth,vp.renderHeight,cache,showOnion=true)
                }
                else->DrawingRaster.composite(doc,doc.activeFrameId,vp.renderWidth,vp.renderHeight,cache,if(pixelBlend)null else mark,true)
                    .also{if(mark==null&&doc==actual)lastCommitted.save(actual,it)}
            }
            drawIntoCanvas { cc->
                val c=cc.nativeCanvas;c.save();c.clipRect(0f,0f,size.width,size.height);c.rotate(viewportRotation,vp.rect.centerX(),vp.rect.centerY())
                if(doc.transparentPaper==true){
                    // Checkerboard is viewport-only; transparent export remains transparent.
                    val tile=12f;val paint=Paint();c.save();c.clipRect(vp.rect)
                    val cols=ceil(vp.rect.width()/tile).toInt().coerceAtMost(600);val rows=ceil(vp.rect.height()/tile).toInt().coerceAtMost(600)
                    for(y in 0 until rows)for(x in 0 until cols){paint.color=if((x+y)%2==0)0xFF555A54.toInt() else 0xFF363B36.toInt()
                        c.drawRect(vp.rect.left+x*tile,vp.rect.top+y*tile,vp.rect.left+(x+1)*tile,vp.rect.top+(y+1)*tile,paint)}
                    c.restore()
                }
                c.drawBitmap(bitmap,null,vp.rect,Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
                selectionTint?.let{c.drawBitmap(it,null,vp.rect,Paint())}
                if(showAdvancedGuides){if(advancedGuide!=null)drawAdvancedGuides(c,vp.rect,doc,advancedGuide,advancedGuidePaths)else guides(c,vp.rect,doc.guide)}
                selectionOverlay(c,vp.rect,doc,engine.selection);if(engine.advancedMeasurementActive||engine.advancedMeasurement!=null)drawGuideMeasurement(c,vp.rect,engine)
                else gestureOverlay(c,vp.rect,engine.selectionGesture,engine.toolId=="select.lasso"&&!engine.advancedSelectionActive||engine.advancedSelectionActive&&engine.advancedSelectionSettings.mode in setOf("freehand","polygon","quick"),ellipse=engine.advancedSelectionActive&&engine.advancedSelectionSettings.mode=="ellipse")
                if(diagramEditing&&selectedDiagramEdgeId!=null&&diagramProjection!=null)drawDiagramConnectorHalo(c,vp.rect,diagramProjection,selectedDiagramEdgeId,context.resources.displayMetrics.density)
                vectorDirect?.let{drawDirectPathOverlay(c,vp.rect,engine,it,context.resources.displayMetrics.density)};c.restore()
                // Android hardware display lists can retain the bitmap beyond this call;
                // permit GC, never recycle the buffer while referenced.
            }
        }
        val feedback=processing ?: when{
            learningPending->"Rendering effects…"
            learnedKey!=null&&learnedFailed==learnedKey->"Effect preview failed • Tap to retry"
            learnedKey!=null&&pointerActive->"Live artwork • Effects update on release"
            else->null
        }
        feedback?.let{label->
            val retry=learnedKey!=null&&learnedFailed==learnedKey
            BasicText(label,Modifier.align(Alignment.TopCenter).padding(top=8.dp)
                .background(Color(0xED171C18)).then(if(retry)Modifier.clickable{learnedFailed=null;retryNonce++}else Modifier)
                .padding(horizontal=12.dp,vertical=6.dp),
                style=TextStyle(color=Color(0xFFEAE2C9),fontSize=12.sp))
        }
    }
}
