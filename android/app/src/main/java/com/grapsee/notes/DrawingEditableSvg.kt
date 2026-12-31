package com.grapsee.notes

import android.graphics.Color
import android.graphics.Matrix
import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.util.Base64
import java.util.Locale
import kotlin.math.*

/** Offline, bounded editable SVG interchange. Real supported vectors become
 * independent native path/text/image objects; never fetch external resources.
 * Unsupported exact features fail before the document is altered. */
internal object DrawingEditableSvg {
    private const val maxInput=8*1024*1024
    private const val maxPoints=100000
    private const val maxObjects=1500
    private data class Style(val fill:String?="#000000",val stroke:String?=null,val strokeWidth:Float=1f,
        val opacity:Float=1f,val fillOpacity:Float=1f,val strokeOpacity:Float=1f,
        val family:String="serif",val fontSize:Float=16f,val weight:String="normal",val italic:Boolean=false,
        val cap:String="butt",val join:String="miter",val fillRule:String="nonzero",val dash:List<Double> = emptyList())
    private data class State(val tag:String,val matrix:Matrix,val style:Style,val label:String?)
    private data class TextRun(val state:State,val x:Float,val y:Float,val text:StringBuilder=StringBuilder())
    private val allowedStyle=setOf("fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap",
        "stroke-linejoin","fill-rule","stroke-dasharray","font-family","font-size","font-weight","font-style","text-anchor")
    private val numberToken=Regex("[-+]?(?:[0-9]*\\.[0-9]+|[0-9]+\\.?[0-9]*)(?:[eE][-+]?[0-9]+)?")
    private fun numeric(value:String?,default:Float?=null):Float{
        if(value==null)return default?:error("SVG coordinate is missing.")
        val n=value.trim().removeSuffix("px").toFloatOrNull()?:error("Only SVG pixel units are supported.")
        require(n.isFinite()&&abs(n)<=1_000_000f){"SVG coordinate exceeds the editable limit."};return n
    }
    private fun numbers(value:String):List<Float>{
        require(value.length<=220000){"SVG coordinate list is too long."}
        var end=0
        val result=numberToken.findAll(value).map{match->
            require(value.substring(end,match.range.first).all{it.isWhitespace()||it==','}){"Invalid SVG coordinate list."}
            end=match.range.last+1;numeric(match.value)
        }.toList()
        require(value.substring(end).all{it.isWhitespace()||it==','})
        return result
    }
    private val svgSolidNames=mapOf("black" to "#000000","white" to "#FFFFFF","red" to "#FF0000","green" to "#008000","blue" to "#0000FF","gray" to "#808080","grey" to "#808080","yellow" to "#FFFF00","cyan" to "#00FFFF","magenta" to "#FF00FF","orange" to "#FFA500","purple" to "#800080","brown" to "#A52A2A","navy" to "#000080","olive" to "#808000","teal" to "#008080","pink" to "#FFC0CB","gold" to "#FFD700","lime" to "#00FF00","aqua" to "#00FFFF","maroon" to "#800000","silver" to "#C0C0C0")
    private fun colour(value:String):String?{
        val v=value.trim()
        if(v.equals("none",true)||v.equals("transparent",true))return null
        require(!v.contains("url(",true)){"External fills and SVG gradients cannot be edited by this importer."}
        val rgb=when{
            v.startsWith("#")&&v.length==4->Color.parseColor("#"+v.drop(1).map{"$it$it"}.joinToString(""))
            v.startsWith("#")&&v.length==7->Color.parseColor(v)
            v.startsWith("rgb(")&&v.endsWith(")")->numbers(v.substring(4,v.length-1)).let{parts->
                require(parts.size==3&&parts.all{it in 0f..255f});Color.rgb(parts[0].roundToInt(),parts[1].roundToInt(),parts[2].roundToInt())}
            v.lowercase() in svgSolidNames->Color.parseColor(svgSolidNames.getValue(v.lowercase()))
            else->error("Unsupported SVG paint colour. Use a local solid RGB fill or stroke.")
        }
        require(Color.alpha(rgb)==255){"Use SVG opacity attributes for transparent solid colours."}
        return String.format(Locale.ROOT,"#%06X",rgb and 0xffffff)
    }
    private fun transform(value:String?):Matrix{
        val result=Matrix()
        var rest=value?.trim().orEmpty()
        val token=Regex("^(translate|scale|rotate|matrix|skewX|skewY)\\s*\\(([^)]*)\\)\\s*[, ]*")
        var count=0
        while(rest.isNotEmpty()){
            require(count++<32){"Too many SVG transforms."}
            val m=token.find(rest)?:error("Unsupported SVG transform.")
            val args=numbers(m.groupValues[2]);val part=Matrix()
            when(m.groupValues[1]){
                "translate"->{require(args.size in 1..2);part.setTranslate(args[0],args.getOrElse(1){0f})}
                "scale"->{require(args.size in 1..2);part.setScale(args[0],args.getOrElse(1){args[0]})}
                "rotate"->{require(args.size==1||args.size==3);if(args.size==3)part.setRotate(args[0],args[1],args[2])else part.setRotate(args[0])}
                "matrix"->{require(args.size==6);part.setValues(floatArrayOf(args[0],args[2],args[4],args[1],args[3],args[5],0f,0f,1f))}
                "skewX"->{require(args.size==1);part.setSkew(tan(Math.toRadians(args[0].toDouble())).toFloat(),0f)}
                "skewY"->{require(args.size==1);part.setSkew(0f,tan(Math.toRadians(args[0].toDouble())).toFloat())}
            }
            result.preConcat(part);rest=rest.substring(m.value.length).trim()
        }
        return result
    }
    private fun matrixScale(matrix:Matrix,uniform:Boolean):Float{
        val v=FloatArray(9);matrix.getValues(v)
        val sx=hypot(v[0],v[3]);val sy=hypot(v[1],v[4]);val dot=v[0]*v[1]+v[3]*v[4]
        require(sx.isFinite()&&sy.isFinite()&&min(sx,sy)>.00001f){"Degenerate SVG transform."}
        if(uniform)require(abs(sx-sy)<=max(sx,sy)*.015f&&abs(dot)<=sx*sy*.015f){"Nonuniform or sheared SVG strokes/text need raster import."}
        return sqrt(sx*sy)
    }
    private fun mapped(matrix:Matrix,x:Float,y:Float,w:Int,h:Int):DrawingPoint{
        val p=floatArrayOf(x,y);matrix.mapPoints(p)
        require(p.all{it.isFinite()}&&p[0] in -.01f..(w+.01f)&&p[1] in -.01f..(h+.01f)){"SVG content outside the canvas requires raster import."}
        return DrawingPoint((p[0]/w).toDouble().coerceIn(0.0,1.0),(p[1]/h).toDouble().coerceIn(0.0,1.0))
    }
    fun decode(bytes:ByteArray,width:Int,height:Int):List<DrawingObject>{
        require(width in 64..4096&&height in 64..4096&&bytes.size in 1..maxInput){"SVG or canvas is outside the editable import limit."}
        val raw=bytes.toString(Charsets.UTF_8)
        require(!raw.contains("<!DOCTYPE",true)&&!raw.contains("<!ENTITY",true)){"SVG declarations and external entities are forbidden."}
        val parser=Xml.newPullParser();parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES,true)
        parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL,false);parser.setInput(bytes.inputStream(),"UTF-8")
        val stack=ArrayDeque<State>();val result=mutableListOf<DrawingObject>();var frameScale=1.0;var frameX=0.0;var frameY=0.0
        var text:TextRun?=null;var pointsCount=0;var elements=0;var rootSeen=false
        fun add(o:DrawingObject){
            require(o.isValid()){ "SVG geometry cannot be represented as editable Grapsee artwork." }
            pointsCount+=o.vectorRegion?.contours?.sumOf{it.nodes.size}?:o.points.size
            require(result.size<maxObjects&&pointsCount<=maxPoints){"SVG has too much editable geometry."};result+=o
        }
        fun attributes(tag:String):Map<String,String>{
            val valid=allowedStyle+setOf("id","style","transform","aria-label")+when(tag){
                "svg"->setOf("width","height","viewBox","version","preserveAspectRatio")
                "g","title","defs"->emptySet()
                "rect"->setOf("x","y","width","height","rx","ry")
                "circle"->setOf("cx","cy","r")
                "ellipse"->setOf("cx","cy","rx","ry")
                "line"->setOf("x1","y1","x2","y2")
                "path"->setOf("d")
                "polygon","polyline"->setOf("points")
                "text"->setOf("x","y")
                "image"->setOf("x","y","width","height","href","preserveAspectRatio")
                else->error("Unsupported SVG element $tag. Import as raster artwork instead.")
            }
            val map=linkedMapOf<String,String>()
            repeat(parser.attributeCount){i->
                val name=parser.getAttributeName(i);val ns=parser.getAttributeNamespace(i)
                require(name in valid && (ns.isNullOrEmpty() || (name=="href"&&ns=="http://www.w3.org/1999/xlink"))){"Unsupported SVG property $name."}
                require(name !in map){"Duplicate SVG property."}
                map[name]=parser.getAttributeValue(i)
            }
            val inline=map.remove("style")
            if(!inline.isNullOrBlank())inline.split(';').filter{it.isNotBlank()}.forEach{entry->
                val pair=entry.split(':',limit=2);if(tag=="g"&&pair.size==2&&pair[0].trim()=="mix-blend-mode"&&pair[1].trim()=="normal")return@forEach;require(pair.size==2&&pair[0].trim() in allowedStyle){"Unsupported inline SVG style."}
                map[pair[0].trim()]=pair[1].trim()
            }
            return map
        }
        fun style(parent:Style,a:Map<String,String>,tag:String):Style{
            fun unit(name:String,default:Float)=numeric(a[name],default).also{require(it in 0f..1f){"Invalid SVG opacity."}}
            val opacity=unit("opacity",1f)
            // A group opacity must composite children before alpha is applied;
            // reject rather than silently changing overlapping artwork.
            require(tag !in setOf("svg","g")||opacity==1f){"Group opacity requires raster SVG import."}
            val sw=numeric(a["stroke-width"],parent.strokeWidth);require(sw>=0)
            val cap=a["stroke-linecap"]?:parent.cap;val join=a["stroke-linejoin"]?:parent.join
            require(cap in setOf("butt","round","square")&&join in setOf("miter","round","bevel")){"Unsupported SVG stroke cap/join."}
            require(a["text-anchor"] in setOf(null,"start")){"Only start-aligned editable SVG text is supported."}
            val family=a["font-family"]?.trim()?.removeSurrounding("'")?.removeSurrounding("\"")?:parent.family
            val fs=numeric(a["font-size"],parent.fontSize);require(fs>0)
            val weight=a["font-weight"]?:parent.weight;require(weight in setOf("normal","400","bold","700"))
            val italic=a["font-style"]?.let{require(it in setOf("normal","italic"));it=="italic"}?:parent.italic
            val fillRule=a["fill-rule"]?:parent.fillRule;require(fillRule in setOf("nonzero","evenodd")){"Unsupported SVG fill rule."}
            val dash=a["stroke-dasharray"]?.let{raw->
                if(raw=="none")emptyList()else numbers(raw).map{it.toDouble()}.let{if(it.size%2==0)it else it+it}.also{
                    require(it.isNotEmpty()&&it.size<=16&&it.all{length->length in .1..2048.0}){"SVG dash pattern exceeds the editable limit."}
                }
            }?:parent.dash
            return Style(if(a.containsKey("fill"))colour(a.getValue("fill"))else parent.fill,
                if(a.containsKey("stroke"))colour(a.getValue("stroke"))else parent.stroke,sw,parent.opacity*opacity,
                unit("fill-opacity",parent.fillOpacity),unit("stroke-opacity",parent.strokeOpacity),family,fs,weight,italic,cap,join,fillRule,dash)
        }
        fun editablePath(input:GeometryRegion,s:State){
            val m=FloatArray(9);s.matrix.getValues(m)
            val sx=hypot(m[0],m[3]).toDouble();val sy=hypot(m[1],m[4]).toDouble()
            val anisotropic=s.style.stroke!=null && s.style.strokeWidth>0 && (abs(sx-sy)>1e-6*max(sx,sy)||abs(m[0]*m[1]+m[3]*m[4])>1e-6*sx*sy)
            // Preserve a nonuniform/sheared stroke as a true object affine.
            // Baking just the anchors and averaging its width changes its ink.
            val residual=if(anisotropic)AdvancedAffine(
                m[0]/frameScale,m[3]*width/(frameScale*height),m[1]*height/(frameScale*width),m[4]/frameScale,
                (m[2]-(m[0]*frameX+m[1]*frameY)/frameScale)/width,(m[5]-(m[3]*frameX+m[4]*frameY)/frameScale)/height
            ).also{require(it.isValid()){"SVG transform exceeds editable bounds"}}else null
            fun point(p:GeometryPoint)=if(anisotropic)GeometryPoint((p.x*frameScale+frameX)/width,(p.y*frameScale+frameY)/height)
                else GeometryPoint((m[0]*p.x+m[1]*p.y+m[2])/width,(m[3]*p.x+m[4]*p.y+m[5])/height)
            val r=GeometryRegion(input.contours.map{c->c.copy(nodes=c.nodes.map{it.copy(point=point(it.point),incoming=it.incoming?.let(::point),outgoing=it.outgoing?.let(::point))})})
            require(r.isValid(true)){"SVG path exceeds editable bounds"}
            val st=s.style;val f=st.fill.takeIf{st.fillOpacity*st.opacity>0};val line=st.stroke.takeIf{st.strokeWidth>0f&&st.strokeOpacity*st.opacity>0f}
            if(f==null&&line==null)return
            val scale=if(anisotropic)frameScale else if(line!=null)matrixScale(s.matrix,true).toDouble()else 1.0
            val sw=if(line!=null)st.strokeWidth*scale else 1.0
            val dash=if(line!=null)st.dash.map{it*scale}else emptyList()
            require(sw in 0.0..512.0 && dash.all{it in .1..2048.0}){"SVG stroke exceeds editable limits"}
            val style=AdvancedVectorStyle(fillColor=f,strokeColor=line,strokeWidth=sw,opacity=st.opacity.toDouble(),lineCap=st.cap,lineJoin=st.join,dash=dash,fillOpacity=st.fillOpacity.toDouble(),strokeOpacity=st.strokeOpacity.toDouble(),fillRule=st.fillRule,shapeLabel=s.label?:"Path")
            require(f==null || line==null || st.opacity==1f){"Combined translucent fill and stroke need raster compositing"}
            fun addVector(region:GeometryRegion,paint:AdvancedVectorStyle){add(AdvancedVector.mark(region,paint).copy(advancedAffine=residual))}
            if(f!=null && r.contours.any{!it.closed}){
                // SVG implicitly closes open contours only for fill, never for stroke.
                val fillGeometry=r.contours.map{path->val c=if(path.nodes.size==2)DrawingGeometry.insertNode(path,0,.5)else path;c.copy(closed=true)}
                addVector(GeometryRegion(fillGeometry),style.copy(strokeColor=null))
                if(line!=null)addVector(r,style.copy(fillColor=null))
            }else addVector(r,style)
        }
        var event=parser.eventType
        while(event!=XmlPullParser.END_DOCUMENT){
            when(event){
                XmlPullParser.DOCDECL->error("SVG document declarations are not allowed.")
                XmlPullParser.ENTITY_REF->{
                    val name=parser.name.orEmpty()
                    require(name in setOf("amp","lt","gt","quot","apos")||name.matches(Regex("#(?:[0-9]+|x[0-9A-Fa-f]+)"))){"SVG external entities are not allowed."}
                    val value=parser.text?:error("Invalid SVG text entity.")
                    if(text!=null){text!!.text.append(value);require(text!!.text.length<=10000)}
                    else require(stack.lastOrNull()?.tag=="title"||value.isBlank()){"Unexpected SVG text outside a text object."}
                }
                XmlPullParser.START_TAG->{
                    require(text==null){"Nested text/tspan is not editable; import as raster if required."}
                    require(++elements<=4000&&stack.size<64){"SVG structure is too complex."}
                    val tag=parser.name;require(parser.namespace.isNullOrEmpty()||parser.namespace=="http://www.w3.org/2000/svg")
                    val a=attributes(tag)
                    val parent=stack.lastOrNull()
                    require(parent==null || parent.tag in setOf("svg","g")){"Only group elements may contain SVG graphics."}
                    val matrix=if(tag=="svg"){
                        require(!rootSeen&&parent==null){"Nested SVG documents are unsupported."};rootSeen=true
                        val box=a["viewBox"]?.let(::numbers)
                        if(box!=null)require(box.size==4&&box[2]>0&&box[3]>0){"Invalid SVG viewBox."}
                        val vw=box?.get(2)?:numeric(a["width"]);val vh=box?.get(3)?:numeric(a["height"])
                        require(vw>0&&vh>0)
                        val ox=box?.get(0)?:0f;val oy=box?.get(1)?:0f
                        require(a["preserveAspectRatio"] in setOf(null,"xMidYMid meet","none")){"Unsupported SVG viewport alignment."}
                        val requestedW=numeric(a["width"],vw);val requestedH=numeric(a["height"],vh);require(requestedW>0&&requestedH>0)
                        val outer=min(width/requestedW,height/requestedH)
                        val xs=requestedW*outer/vw;val ys=requestedH*outer/vh;val fit=min(xs,ys)
                        frameScale=fit.toDouble();frameX=(width-frameScale*vw)/2-ox*frameScale;frameY=(height-frameScale*vh)/2-oy*frameScale
                        val sx=if(a["preserveAspectRatio"]=="none")xs else fit
                        val sy=if(a["preserveAspectRatio"]=="none")ys else fit
                        Matrix().apply{setValues(floatArrayOf(sx,0f,(width-sx*vw)/2-ox*sx,0f,sy,(height-sy*vh)/2-oy*sy,0f,0f,1f))}
                    }else Matrix(parent?.matrix?:error("SVG root is missing."))
                    matrix.preConcat(transform(a["transform"]))
                    val label=(a["aria-label"]?:a["id"]?:parent?.label)?.trim()?.takeCompleteGraphemes(120)?.takeIf{it.isNotBlank()}
                    val state=State(tag,matrix,style(parent?.style?:Style(),a,tag),label);stack.addLast(state)
                    fun n(name:String,default:Float?=null)=numeric(a[name],default)
                    when(tag){
                        "svg","g","title","defs"->Unit
                        "rect"->{val x=n("x",0f);val y=n("y",0f);val w=n("width");val h=n("height")
                            val rx=n("rx",n("ry",0f));val ry=n("ry",rx);require(w>=0&&h>=0&&rx>=0&&ry>=0)
                            if(w>0&&h>0)editablePath(EditableSvgCurves.rectangle(x.toDouble(),y.toDouble(),w.toDouble(),h.toDouble(),rx.toDouble(),ry.toDouble()),state)}
                        "circle","ellipse"->{val x=n("cx",0f);val y=n("cy",0f);val rx=if(tag=="circle")n("r")else n("rx");val ry=if(tag=="circle")rx else n("ry")
                            require(rx>=0&&ry>=0);if(rx>0&&ry>0)editablePath(EditableSvgCurves.ellipse(x.toDouble(),y.toDouble(),rx.toDouble(),ry.toDouble()),state)}
                        "line"->{val line=EditableSvgCurves.parse("M ${n("x1",0f)} ${n("y1",0f)} L ${n("x2",0f)} ${n("y2",0f)}")
                            editablePath(line,state.copy(style=state.style.copy(fill=null)))}
                        "path"->editablePath(EditableSvgCurves.parse(a["d"]?:error("SVG path is missing")),state)
                        "polyline","polygon"->{val pts=numbers(a["points"]?:error("SVG points missing."));require(pts.size in 4..4096&&pts.size%2==0)
                            editablePath(EditableSvgCurves.parse("M "+pts.joinToString(" ")+(if(tag=="polygon")" Z"else "")),state)}
                        "text"->{require(state.style.stroke==null){"Outlined SVG text requires raster import."};text=TextRun(state,n("x",0f),n("y",0f))}
                        "image"->{
                            val href=a["href"]?:error("SVG image data missing.")
                            val match=Regex("^data:image/(png|jpeg);base64,([A-Za-z0-9+/=]+)$").matchEntire(href)?:error("External SVG image URLs are forbidden.")
                            val encoded=match.groupValues[2];require(encoded.length<=3*1024*1024)
                            val v=FloatArray(9);matrix.getValues(v);require(abs(v[1])<.001f&&abs(v[3])<.001f&&v[0]>0&&v[4]>0){"Rotated/sheared SVG images need raster import."}
                            var x=n("x",0f);var y=n("y",0f);var w=n("width");var h=n("height");require(w>0&&h>0)
                            require(a["preserveAspectRatio"] in setOf(null,"none","xMidYMid meet"))
                            if(a["preserveAspectRatio"]!="none"){
                                val imageBytes=Base64.getDecoder().decode(encoded)
                                val bounds=android.graphics.BitmapFactory.Options().apply{inJustDecodeBounds=true}
                                android.graphics.BitmapFactory.decodeByteArray(imageBytes,0,imageBytes.size,bounds)
                                require(bounds.outWidth>0&&bounds.outHeight>0){"Invalid embedded SVG image."}
                                val fit=min(w/bounds.outWidth,h/bounds.outHeight);val nw=bounds.outWidth*fit;val nh=bounds.outHeight*fit
                                x+=(w-nw)/2;y+=(h-nh)/2;w=nw;h=nh
                            }
                            add(DrawingObject(kind="image",toolId="import.image",points=listOf(mapped(matrix,x,y,width,height),mapped(matrix,x+w,y+h,width,height)),
                                imageBase64=encoded,opacity=state.style.opacity.toDouble()))
                        }
                    }
                }
                XmlPullParser.TEXT,XmlPullParser.CDSECT->{
                    if(text!=null){text!!.text.append(parser.text.orEmpty());require(text!!.text.length<=10000)}
                    else require(stack.lastOrNull()?.tag=="title"||parser.text.isNullOrBlank()){"Unexpected SVG text outside a text object."}
                }
                XmlPullParser.END_TAG->{
                    val state=stack.removeLastOrNull()?:error("Invalid SVG nesting.")
                    require(state.tag==parser.name)
                    if(state.tag=="text"){
                        val run=text?:error("SVG text is missing.");text=null
                        val rawText=run.text.toString().trim()
                        if(rawText.isNotEmpty()&&state.style.fill!=null&&state.style.opacity*state.style.fillOpacity>0){
                            val st=state.style;val fam=st.family.lowercase();val bold=st.weight in setOf("bold","700")
                            require(!(bold&&st.italic)){"Combined bold/italic SVG text is not editable in this version."}
                            val family=when(fam){"serif","times","times new roman","georgia"->"serif";"sans","sans-serif","arial","helvetica","roboto"->"sans";"monospace","courier","courier new"->"mono";else->error("Unsupported SVG font family.")}
                            require(family=="serif"||(!bold&&!st.italic)){"Styled non-serif SVG text requires raster import."}
                            val scale=matrixScale(state.matrix,true);val size=st.fontSize*scale
                            require(size in .5f..512f)
                            val v=FloatArray(9);state.matrix.getValues(v)
                            add(DrawingObject(kind="text",toolId="text.insert",points=listOf(mapped(state.matrix,run.x,run.y,width,height)),
                                text=rawText,fontStyle=if(bold)"bold" else if(st.italic)"italic" else family,size=size.toDouble(),
                                color=requireNotNull(st.fill),opacity=(st.opacity*st.fillOpacity).toDouble(),rotation=Math.toDegrees(atan2(v[3].toDouble(),v[0].toDouble()))))
                        }
                    }
                }
            }
            event=parser.nextToken()
        }
        require(rootSeen&&stack.isEmpty()&&text==null&&result.isNotEmpty()){"No supported editable SVG artwork found."}
        return result
    }

    private fun esc(s:String)=s.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;").replace("\"","&quot;").replace("'","&apos;")
    private fun f(v:Double)=String.format(Locale.ROOT,"%.4f",v).trimEnd('0').trimEnd('.').ifEmpty{"0"}
    private fun xy(p:DrawingPoint,w:Int,h:Int)="${f(p.x*w)},${f(p.y*h)}"
    private fun vector(o:DrawingObject):Boolean = o.objectVisible==false || (o.effect=="none"&&o.advancedBrush==null&&o.alphaLocked!=true&&when(o.kind){
        "path"->o.vectorRegion!=null||o.shape=="svg-fill"||o.shape.startsWith("svg-stroke")||(o.toolId in setOf("path.pen","path.polyline")&&o.points.all{it.pressure==1.0&&it.tilt==0.0})
        "shape","fill"->o.shape in setOf("line","rectangle","ellipse","triangle","polygon","arrow","canvas")
        "text"->o.advancedText==null&&o.fontStyle!="curve"&&o.shape!="diagram-note"
        else->false
    })
    private fun complex(document:DrawingDocument):Boolean {
        val frame=document.activeFrame
        if(frame.layerFolders.orEmpty().any{it.visible&&it.opacity>0&&it.blendMode!="normal"})return true
        return frame.layers.any{AdvancedLayerTree.visible(it,frame)&&it.opacity>0&&
            (it.blendMode!="normal"||it.clippingMask==true||it.alphaLock==true||it.mask.isNotEmpty()||!it.rasterMaskBase64.isNullOrBlank()||
                (it.effect!=null&&it.effect!="none")||it.advancedMaterial!=null||it.advancedImageEffects!=null||it.advancedDiagramGraph!=null||(max(document.width,document.height)>2048&&it.objects.any{obj->!vector(obj)}))}
    }
    fun description(document:DrawingDocument):String{
        if(complex(document))return "Rendered SVG (complex compositing kept intact)"
        val visible=document.activeFrame.layers.filter{AdvancedLayerTree.visible(it,document.activeFrame)&&it.opacity>0}
        val v=visible.filter{l->l.objects.all(::vector)}.sumOf{layer->layer.objects.count{it.objectVisible!=false}}
        val r=visible.count{l->l.objects.any{!vector(it)}}+(if((document.paperTexture||document.advancedPaperSurface!=null)&&document.transparentPaper!=true)1 else 0)
        return "SVG: $v editable vector object(s), $r raster layer(s)"
    }
    fun export(document:DrawingDocument):ByteArray{
        require(document.isValid())
        if(complex(document))return DrawingRaster.svg(document).toByteArray(Charsets.UTF_8)
        val w=document.width;val h=document.height
        val sb=StringBuilder("""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="$w" height="$h" viewBox="0 0 $w $h">""")
        fun image(bytes:ByteArray){
            require(sb.length.toLong()+((bytes.size.toLong()+2)/3)*4+200<=64L*1024*1024){"SVG export exceeds the 64 MiB file limit."}
            sb.append("""<image x="0" y="0" width="$w" height="$h" preserveAspectRatio="none" xlink:href="data:image/png;base64,${Base64.getEncoder().encodeToString(bytes)}"/>""")
        }
        if(document.transparentPaper==true)Unit
        else if(document.paperTexture||document.advancedPaperSurface!=null)image(DrawingRaster.png(DrawingDocument(width=w,height=h,background=document.background,paperTexture=document.paperTexture,advancedPaperSurface=document.advancedPaperSurface)))
        else sb.append("""<rect x="0" y="0" width="$w" height="$h" fill="${document.background}"/>""")
        fun path(d:String,o:DrawingObject,fill:Boolean){
            val marker=o.shape.removePrefix("svg-stroke-").split('-')
            val cap=marker.getOrNull(0)?.takeIf{it in setOf("butt","round","square")}?: "round"
            val join=marker.getOrNull(1)?.takeIf{it in setOf("miter","round","bevel")}?: "round"
            sb.append("""<path d="$d" fill="${if(fill)o.color else "none"}" stroke="${if(fill)"none" else o.color}" stroke-width="${f(o.size)}" stroke-linecap="$cap" stroke-linejoin="$join" opacity="${f(o.opacity)}"/>""")
        }
        fun geometryPath(paths:List<GeometryPath>)=EditableSvgCurves.encode(paths,w.toDouble(),h.toDouble())
        fun element(o:DrawingObject){
            if(o.objectVisible==false)return
            o.advancedAffine?.let{matrix->
                val transform="matrix(${f(matrix.a)} ${f(matrix.b*h/w)} ${f(matrix.c*w/h)} ${f(matrix.d)} ${f(matrix.tx*w)} ${f(matrix.ty*h)})"
                sb.append("""<g transform="$transform">""");element(o.copy(advancedAffine=null));sb.append("</g>");return
            }
            val editable=o.vectorRegion;val style=o.advancedVectorStyle
            if(editable!=null&&style!=null){
                val fill=style.fillColor
                val closed=editable.contours.filter{it.closed}
                // A filled/stroked closed path stays ONE editable object on reimport.
                // Per-paint alpha (not element opacity) matches the native two-paint renderer.
                val stroke=style.strokeColor
                if(fill!=null && stroke!=null && style.fillOpacity>0 && style.strokeOpacity>0 && style.strokeWidth>0 && closed.size==editable.contours.size){
                    val dash=if(style.dash.isEmpty())""else """ stroke-dasharray="${style.dash.joinToString(" ",transform=::f)}" """
                    sb.append("""<path aria-label="${esc(style.shapeLabel)}" d="${geometryPath(closed)}" fill="$fill" fill-rule="${style.fillRule}" fill-opacity="${f(o.opacity*style.opacity*style.fillOpacity)}" stroke="$stroke" stroke-opacity="${f(o.opacity*style.opacity*style.strokeOpacity)}" stroke-width="${f(style.strokeWidth)}" stroke-linecap="${style.lineCap}" stroke-linejoin="${style.lineJoin}" $dash/>""")
                    return
                }
                if(fill!=null&&style.fillOpacity>0&&closed.isNotEmpty()){
                    sb.append("""<path aria-label="${esc(style.shapeLabel)}" d="${geometryPath(closed)}" fill="$fill" fill-rule="${style.fillRule}" stroke="none" opacity="${f(o.opacity*style.opacity*style.fillOpacity)}"/>""")
                }
                if(stroke!=null&&style.strokeOpacity>0&&style.strokeWidth>0){
                    val dash=if(style.dash.isEmpty())""else """ stroke-dasharray="${style.dash.joinToString(" ",transform=::f)}" """
                    sb.append("""<path aria-label="${esc(style.shapeLabel)}" d="${geometryPath(editable.contours)}" fill="none" stroke="$stroke" stroke-width="${f(style.strokeWidth)}" stroke-linecap="${style.lineCap}" stroke-linejoin="${style.lineJoin}" opacity="${f(o.opacity*style.opacity*style.strokeOpacity)}"$dash/>""")
                }
                return
            }
            if(o.kind=="path"){
                val p=o.points;val d=p.joinToString(" "){xy(it,w,h)}
                path("M $d${if(o.shape=="svg-fill")" Z" else ""}",o,o.shape=="svg-fill");return
            }
            val first=o.points.first();val last=o.points.last();val ax=first.x*w;val ay=first.y*h;val bx=last.x*w;val by=last.y*h
            val cx=if(o.kind=="text")ax else (ax+bx)/2;val cy=if(o.kind=="text")ay else (ay+by)/2
            val transform="translate(${f(cx)} ${f(cy)}) rotate(${f(o.rotation)}) scale(${f(o.scaleX)} ${f(o.scaleY)}) matrix(1 ${f(o.skewY)} ${f(o.skewX)} 1 0 0) translate(${f(-cx)} ${f(-cy)})"
            sb.append("""<g transform="$transform">""")
            if(o.kind=="text"){
                val family=when(o.fontStyle){"sans"->"sans-serif";"mono"->"monospace";else->"serif"}
                val weight=if(o.fontStyle=="bold")"bold" else "normal"
                val italic=if(o.fontStyle=="italic")"italic" else "normal"
                val typeface=when(o.fontStyle){
                    "sans"->android.graphics.Typeface.SANS_SERIF;"mono"->android.graphics.Typeface.MONOSPACE
                    "bold"->android.graphics.Typeface.create(android.graphics.Typeface.SERIF,android.graphics.Typeface.BOLD)
                    "italic"->android.graphics.Typeface.create(android.graphics.Typeface.SERIF,android.graphics.Typeface.ITALIC)
                    else->android.graphics.Typeface.SERIF
                }
                val lineSpacing=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{this.typeface=typeface;textSize=o.size.toFloat()}.fontSpacing
                o.text.lines().forEachIndexed{index,s->
                    sb.append("""<text x="${f(ax)}" y="${f(ay+index*lineSpacing)}" fill="${o.color}" opacity="${f(o.opacity)}" font-family="$family" font-size="${f(o.size)}" font-weight="$weight" font-style="$italic">${esc(s)}</text>""")
                }
            }else{
                val left=min(ax,bx);val top=min(ay,by);val rw=abs(bx-ax);val rh=abs(by-ay)
                val fill=o.kind=="fill";val style="""fill="${if(fill)o.color else "none"}" stroke="${if(fill)"none" else o.color}" stroke-width="${f(o.size)}" stroke-linecap="round" stroke-linejoin="round" opacity="${f(o.opacity)}""""
                when(o.shape){
                    "canvas"->sb.append("""<rect x="0" y="0" width="$w" height="$h" $style/>""")
                    "rectangle"->sb.append("""<rect x="${f(left)}" y="${f(top)}" width="${f(rw)}" height="${f(rh)}" $style/>""")
                    "ellipse"->sb.append("""<ellipse cx="${f(cx)}" cy="${f(cy)}" rx="${f(rw/2)}" ry="${f(rh/2)}" $style/>""")
                    "line","arrow"->{
                        sb.append("""<line x1="${f(ax)}" y1="${f(ay)}" x2="${f(bx)}" y2="${f(by)}" $style/>""")
                        if(o.shape=="arrow"){
                            val angle=atan2(by-ay,bx-ax);val len=max(10.0,o.size*3)
                            for(a in listOf(angle-.55,angle+.55))sb.append("""<line x1="${f(bx)}" y1="${f(by)}" x2="${f(bx-cos(a)*len)}" y2="${f(by-sin(a)*len)}" $style/>""")
                        }
                    }
                    "triangle","polygon"->{val n=if(o.shape=="triangle")3 else 6;val d=(0 until n).joinToString(" "){i->
                        val a=i*2*PI/n-PI/2;"${f(cx+cos(a)*rw/2)},${f(cy+sin(a)*rh/2)}"}
                        sb.append("""<polygon points="$d" $style/>""")}
                }
            };sb.append("</g>")
        }
        val frame=document.activeFrame
        fun emitLayer(layer:DrawingLayer){
            if(!AdvancedLayerTree.visible(layer,frame)||layer.opacity<=0)return
            sb.append("""<g id="layer-${esc(layer.id)}" opacity="${f(layer.opacity)}">""")
            if(layer.objects.all(::vector))layer.objects.forEach(::element)
            else{
                val bitmap=DrawingRaster.renderLayerForPsd(document,layer.id)
                try{image(StudioMedia.png(bitmap))}finally{bitmap.recycle()}
            };sb.append("</g>")
        }
        fun emitNodes(nodes:List<AdvancedLayerNode>){
            nodes.forEach{node->
                node.folderId?.let{id->
                    val folder=frame.layerFolders.orEmpty().firstOrNull{it.id==id}
                    if(folder!=null&&folder.visible&&folder.opacity>0){
                        sb.append("""<g id="folder-${esc(id)}" opacity="${f(folder.opacity)}">""")
                        emitNodes(node.children);sb.append("</g>")
                    }
                }
                node.layerId?.let{id->frame.layers.firstOrNull{it.id==id}?.let(::emitLayer)}
            }
        }
        emitNodes(AdvancedLayerTree.nodes(frame))
        sb.append("</svg>")
        require(sb.length<=64*1024*1024){"SVG export exceeds the 64 MiB file limit."}
        return sb.toString().toByteArray(Charsets.UTF_8)
    }
}
