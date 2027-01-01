package com.grapsee.notes

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.core.graphics.PathParser
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.max

/** Native file codecs and user-initiated share handoff. All output is generated
 * from the actual immutable drawing snapshot, never a screenshot/mockup. */
internal object StudioMedia {
    fun toRgba(bitmap:Bitmap):DrawingRgbaRaster {
        val pixels=IntArray(bitmap.width*bitmap.height)
        bitmap.getPixels(pixels,0,bitmap.width,0,0,bitmap.width,bitmap.height)
        val rgba=ByteArray(pixels.size*4)
        pixels.forEachIndexed{i,v->
            rgba[i*4]=Color.red(v).toByte();rgba[i*4+1]=Color.green(v).toByte()
            rgba[i*4+2]=Color.blue(v).toByte();rgba[i*4+3]=Color.alpha(v).toByte()
        }
        return DrawingRgbaRaster(bitmap.width,bitmap.height,rgba)
    }
    fun fromRgba(raster:DrawingRgbaRaster):Bitmap {
        require(raster.width in 1..4096 && raster.height in 1..4096 && raster.rgba.size==raster.width*raster.height*4)
        val pixels=IntArray(raster.width*raster.height){i->
            val j=i*4
            Color.argb(raster.rgba[j+3].toInt() and 255,raster.rgba[j].toInt() and 255,raster.rgba[j+1].toInt() and 255,raster.rgba[j+2].toInt() and 255)
        }
        return Bitmap.createBitmap(pixels,raster.width,raster.height,Bitmap.Config.ARGB_8888)
    }
    fun export(document:DrawingDocument,format:String):ByteArray=when(format){
        "png"->DrawingRaster.render(document,maxDimension=4096).let{bitmap->try{pngWithResolution(png(bitmap),document.resolutionDpi?:300)}finally{bitmap.recycle()}}
        "svg"->DrawingEditableSvg.export(document)
        "gdraw"->DrawingDocumentCodec.encode(document).toByteArray(Charsets.UTF_8)
        "psd"->DrawingLayeredPsdMedia.encode(document)
        "gif"->{
            // Storyboard preview, distinct from timeline/keyframe export. Render
            // each real frame once rather than keeping the entire RGBA artwork.
            require(document.frames.size in 1..120){"Choose 1–120 frames to export."}
            val output=ByteArrayOutputStream()
            var writer:DrawingGifCodec.Writer?=null;var pixels=IntArray(0);var w=0;var h=0
            for(frame in document.frames){
                val bitmap=DrawingRaster.render(document,frame.id,512)
                try{
                    if(writer==null){
                        w=bitmap.width;h=bitmap.height
                        require(w.toLong()*h*document.frames.size<=24L*1024*1024){"Reduce GIF frame size or count."}
                        writer=DrawingGifCodec.Writer(output,w,h);pixels=IntArray(w*h)
                    }
                    require(bitmap.width==w&&bitmap.height==h){"Storyboard frame size changed."}
                    bitmap.getPixels(pixels,0,w,0,0,w,h)
                }finally{bitmap.recycle()}
                requireNotNull(writer).appendArgb(pixels,frame.durationMs)
            }
            requireNotNull(writer).finish();output.toByteArray()
        }
        else->error("Unsupported export format")
    }
    fun png(bitmap:Bitmap):ByteArray=ByteArrayOutputStream().use{output->
        check(bitmap.compress(Bitmap.CompressFormat.PNG,100,output)){"PNG encoding failed."};output.toByteArray()
    }
    fun pngWithResolution(bytes:ByteArray,dpi:Int):ByteArray=DrawingRaster.withPrintResolution(bytes,dpi)
    fun sharePng(context:Context,document:DrawingDocument):Uri {
        // A separate directory under the app's existing explicitly scoped file
        // provider. It never touches note attachments or grants broad storage.
        val directory=File(context.filesDir,"editor-media/studio-share").apply{mkdirs()}
        directory.listFiles()?.filter{it.isFile&&it.name.endsWith(".png")&&it.lastModified()<System.currentTimeMillis()-7L*24*60*60*1000}?.forEach{it.delete()}
        val file=File(directory,"drawing-${UUID.randomUUID()}.png")
        try{file.outputStream().use{it.write(export(document,"png"));it.flush()}
            return FileProvider.getUriForFile(context,context.packageName+".editorfiles",file)
        }catch(e:Exception){file.delete();throw e}
    }
    fun shareIntent(uri:Uri):Intent=Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
        type="image/png";putExtra(Intent.EXTRA_STREAM,uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        clipData=android.content.ClipData.newRawUri("Drawing PNG",uri)
    },"Share drawing")

    /** SVG import is deliberately a bounded subset of real local vector markup.
     * No WebView, external URL, script, DTD, CSS engine, remote images, or
     * untrusted executable content. Unsupported constructs fail visibly
     * instead of quietly dropping part of an illustration. */
    fun simpleSvg(bytes:ByteArray,onViewport:((Int,Int)->Unit)?=null):Bitmap {
        require(bytes.size in 1..2*1024*1024){"SVG file is too large."}
        val parser=android.util.Xml.newPullParser()
        parser.setFeature(org.xmlpull.v1.XmlPullParser.FEATURE_PROCESS_NAMESPACES,true)
        parser.setFeature(org.xmlpull.v1.XmlPullParser.FEATURE_PROCESS_DOCDECL,false)
        parser.setInput(bytes.inputStream(),"UTF-8")
        require(!bytes.toString(Charsets.UTF_8).contains("<!DOCTYPE",ignoreCase=true)){"SVG document declarations are not supported."}
        var bitmap:Bitmap?=null
        var canvas:Canvas?=null
        var elementCount=0
        val styles=ArrayDeque<SvgStyle>()
        val rootAttributes=setOf("width","height","viewBox","version","preserveAspectRatio","id","fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap","stroke-linejoin","transform")
        val commonAttributes=setOf("id","fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap","stroke-linejoin","transform")
        fun attribute(name:String):String?=parser.getAttributeValue(null,name)
        fun number(value:String?,default:Float?=null):Float {
            if(value==null)return default?:error("SVG is missing a required coordinate.")
            val text=value.trim().removeSuffix("px")
            val v=text.toFloatOrNull()?:error("Unsupported SVG numeric unit.")
            require(v.isFinite()&&kotlin.math.abs(v)<=1000000f){"SVG coordinate is outside supported bounds."};return v
        }
        fun values(value:String):List<Float> {
            val normalized=value.trim().replace(Regex("(?<=[0-9.])-(?=[0-9.])")," -")
            return normalized.split(Regex("[,\\s]+")).filter{it.isNotBlank()}.map{number(it)}
        }
        fun color(value:String):Int? {
            if(value.equals("none",true))return null
            if(value.startsWith("#")&&value.length==4)return Color.parseColor("#"+value.drop(1).map{"$it$it"}.joinToString(""))
            if(value.startsWith("rgb(")&&value.endsWith(")")){
                val rgb=values(value.substring(4,value.length-1));require(rgb.size==3&&rgb.all{it in 0f..255f}){"Unsupported SVG colour."}
                return Color.rgb(rgb[0].toInt(),rgb[1].toInt(),rgb[2].toInt())
            }
            return runCatching{Color.parseColor(value)}.getOrElse{error("Unsupported SVG colour, gradient or external reference.")}
        }
        fun style(parent:SvgStyle):SvgStyle {
            val opacity=number(attribute("opacity"),1f)
            val fillOpacity=number(attribute("fill-opacity"),parent.fillOpacity)
            val strokeOpacity=number(attribute("stroke-opacity"),parent.strokeOpacity)
            require(opacity in 0f..1f&&fillOpacity in 0f..1f&&strokeOpacity in 0f..1f){"Invalid SVG opacity."}
            val width=number(attribute("stroke-width"),parent.strokeWidth);require(width>=0f){"Invalid SVG stroke width."}
            val cap=when(attribute("stroke-linecap")?:parent.cap){"butt"->"butt";"round"->"round";"square"->"square";else->error("Unsupported SVG line cap.")}
            val join=when(attribute("stroke-linejoin")?:parent.join){"miter"->"miter";"round"->"round";"bevel"->"bevel";else->error("Unsupported SVG line join.")}
            return SvgStyle(attribute("fill")?.let(::color)?:if(attribute("fill").equals("none",true))null else parent.fill,
                attribute("stroke")?.let(::color)?:if(attribute("stroke").equals("none",true))null else parent.stroke,
                width,parent.opacity*opacity,fillOpacity,strokeOpacity,cap,join)
        }
        fun applyTransform(c:Canvas,value:String?) {
            if(value.isNullOrBlank())return
            var remaining=value.trim()
            val token=Regex("^(translate|scale|rotate|matrix)\\s*\\(([^)]*)\\)\\s*[, ]*")
            while(remaining.isNotBlank()){
                val item=token.find(remaining)?:error("Unsupported SVG transform.")
                val args=values(item.groupValues[2])
                when(item.groupValues[1]){
                    "translate"->{require(args.size in 1..2);c.translate(args[0],args.getOrElse(1){0f})}
                    "scale"->{require(args.size in 1..2);c.scale(args[0],args.getOrElse(1){args[0]})}
                    "rotate"->{require(args.size==1||args.size==3);if(args.size==3)c.rotate(args[0],args[1],args[2])else c.rotate(args[0])}
                    "matrix"->{require(args.size==6);c.concat(android.graphics.Matrix().apply{setValues(floatArrayOf(args[0],args[2],args[4],args[1],args[3],args[5],0f,0f,1f))})}
                }
                remaining=remaining.substring(item.value.length).trim()
            }
        }
        fun draw(path:Path,s:SvgStyle) {
            val c=canvas?:error("SVG root is missing.")
            fun applyPaint(col:Int,alpha:Float,stroke:Boolean){
                if(alpha<=0f)return
                val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{
                    this.color=col
                    this.alpha=(Color.alpha(col)*alpha*s.opacity).toInt().coerceIn(0,255)
                    this.style=if(stroke)Paint.Style.STROKE else Paint.Style.FILL
                    strokeWidth=s.strokeWidth
                    strokeCap=when(s.cap){"round"->Paint.Cap.ROUND;"square"->Paint.Cap.SQUARE;else->Paint.Cap.BUTT}
                    strokeJoin=when(s.join){"round"->Paint.Join.ROUND;"bevel"->Paint.Join.BEVEL;else->Paint.Join.MITER}
                }
                c.drawPath(path,paint)
            }
            s.fill?.let{applyPaint(it,s.fillOpacity,false)}
            s.stroke?.let{applyPaint(it,s.strokeOpacity,true)}
        }
        try{
            var event=parser.eventType
            while(event!=org.xmlpull.v1.XmlPullParser.END_DOCUMENT){
                when(event){
                    org.xmlpull.v1.XmlPullParser.DOCDECL,org.xmlpull.v1.XmlPullParser.ENTITY_REF->error("SVG declarations and entity references are not supported.")
                    org.xmlpull.v1.XmlPullParser.START_TAG->{
                        elementCount++;require(elementCount<=4000&&styles.size<64){"SVG is too complex for local import."}
                        val tag=parser.name
                        require(parser.namespace.isNullOrEmpty()||parser.namespace=="http://www.w3.org/2000/svg"){"Unsupported SVG namespace."}
                        val geometry=when(tag){
                            "svg"->rootAttributes;"g"->commonAttributes
                            "path"->commonAttributes+"d"
                            "rect"->commonAttributes+setOf("x","y","width","height","rx","ry")
                            "circle"->commonAttributes+setOf("cx","cy","r")
                            "ellipse"->commonAttributes+setOf("cx","cy","rx","ry")
                            "line"->commonAttributes+setOf("x1","y1","x2","y2")
                            "polyline","polygon"->commonAttributes+"points"
                            else->error("Unsupported SVG element: $tag. Basic paths, shapes and groups are supported.")
                        }
                        repeat(parser.attributeCount){i->
                            require(parser.getAttributeNamespace(i).isNullOrEmpty()&&parser.getAttributeName(i) in geometry){"Unsupported SVG property: ${parser.getAttributeName(i)}."}
                        }
                        if(tag=="svg"){
                            require(canvas==null){"Nested SVG documents are not supported."}
                            val viewBox=attribute("viewBox")?.let(::values)
                            if(viewBox!=null)require(viewBox.size==4&&viewBox[2]>0&&viewBox[3]>0){"Invalid SVG viewBox."}
                            val w=number(attribute("width"),viewBox?.get(2));val h=number(attribute("height"),viewBox?.get(3))
                            require(w>0f&&h>0f){"Invalid SVG size."}
                            onViewport?.invoke(ceil(w).toInt(),ceil(h).toInt())
                            val factor=(1536f/max(w,h)).coerceAtMost(1f)
                            val output=Bitmap.createBitmap(ceil(w*factor).toInt().coerceAtLeast(1),ceil(h*factor).toInt().coerceAtLeast(1),Bitmap.Config.ARGB_8888)
                            bitmap=output;canvas=Canvas(output).apply{
                                scale(factor,factor)
                                if(viewBox!=null){
                                    val sx=w/viewBox[2];val sy=h/viewBox[3]
                                    when(attribute("preserveAspectRatio")){
                                        "none"->{scale(sx,sy);translate(-viewBox[0],-viewBox[1])}
                                        null,"xMidYMid meet"->{val s=minOf(sx,sy);translate((w-viewBox[2]*s)/2,(h-viewBox[3]*s)/2);scale(s,s);translate(-viewBox[0],-viewBox[1])}
                                        else->error("Unsupported SVG aspect-ratio setting.")
                                    }
                                }
                            }
                        }
                        val c=canvas?:error("SVG root is missing.")
                        c.save();applyTransform(c,attribute("transform"))
                        val inherited=style(styles.lastOrNull()?:SvgStyle());styles.addLast(inherited)
                        val path=Path()
                        when(tag){
                            "svg","g"->Unit
                            "path"->{val d=attribute("d")?:error("SVG path has no data.");require(d.length<=200000){"SVG path is too long."}
                                draw(PathParser.createPathFromPathData(d)?:error("Invalid SVG path."),inherited)}
                            "rect"->{val x=number(attribute("x"),0f);val y=number(attribute("y"),0f);val width=number(attribute("width"));val height=number(attribute("height"))
                                require(width>=0&&height>=0);val rx=number(attribute("rx"),number(attribute("ry"),0f)).coerceIn(0f,width/2);val ry=number(attribute("ry"),rx).coerceIn(0f,height/2)
                                path.addRoundRect(RectF(x,y,x+width,y+height),rx,ry,Path.Direction.CW);draw(path,inherited)}
                            "circle"->{val r=number(attribute("r"));require(r>=0);path.addCircle(number(attribute("cx"),0f),number(attribute("cy"),0f),r,Path.Direction.CW);draw(path,inherited)}
                            "ellipse"->{val x=number(attribute("cx"),0f);val y=number(attribute("cy"),0f);val rx=number(attribute("rx"));val ry=number(attribute("ry"));require(rx>=0&&ry>=0)
                                path.addOval(RectF(x-rx,y-ry,x+rx,y+ry),Path.Direction.CW);draw(path,inherited)}
                            "line"->{path.moveTo(number(attribute("x1"),0f),number(attribute("y1"),0f));path.lineTo(number(attribute("x2"),0f),number(attribute("y2"),0f));draw(path,inherited.copy(fill=null))}
                            "polyline","polygon"->{val pts=values(attribute("points")?:error("SVG points missing."));require(pts.size in 4..20000&&pts.size%2==0);path.moveTo(pts[0],pts[1]);for(i in 2 until pts.size step 2)path.lineTo(pts[i],pts[i+1]);if(tag=="polygon")path.close();draw(path,inherited)}
                        }
                    }
                    org.xmlpull.v1.XmlPullParser.END_TAG->{require(styles.isNotEmpty());styles.removeLast();canvas?.restore()}
                    org.xmlpull.v1.XmlPullParser.TEXT->{require(parser.text.isNullOrBlank()){"SVG text requires conversion to paths before import."}}
                }
                event=parser.nextToken()
            }
            require(styles.isEmpty());return bitmap?:error("No SVG image found.")
        }catch(e:Exception){bitmap?.recycle();throw e}
    }
    private data class SvgStyle(val fill:Int?=Color.BLACK,val stroke:Int?=null,val strokeWidth:Float=1f,val opacity:Float=1f,
        val fillOpacity:Float=1f,val strokeOpacity:Float=1f,val cap:String="butt",val join:String="miter")
}
