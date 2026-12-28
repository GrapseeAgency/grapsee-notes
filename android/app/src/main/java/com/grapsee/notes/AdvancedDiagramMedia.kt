package com.grapsee.notes

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import kotlin.math.*

/** Render the persisted editable graph underneath the layer's ordered marks. */
internal object AdvancedDiagramMedia{
    private val routeCache=DiagramRouteCache()
    private fun color(hex:String,opacity:Double):Int{val rgb=Color.parseColor(hex);return Color.argb((opacity*255).roundToInt().coerceIn(0,255),Color.red(rgb),Color.green(rgb),Color.blue(rgb))}
    private fun path(value:GeometryPath):Path=Path().apply{
        val n=value.nodes;moveTo(n[0].point.x.toFloat(),n[0].point.y.toFloat())
        for(i in 0 until n.size-(if(value.closed)0 else 1)){
            val a=n[i];val b=n[(i+1)%n.size];val out=a.outgoing;val inc=b.incoming
            if(out==null&&inc==null)lineTo(b.point.x.toFloat(),b.point.y.toFloat())
            else{val c=out?:a.point;val d=inc?:b.point;cubicTo(c.x.toFloat(),c.y.toFloat(),d.x.toFloat(),d.y.toFloat(),b.point.x.toFloat(),b.point.y.toFloat())}
        }
        if(value.closed)close()
    }
    private fun family(value:String)=when(value){"Fraunces"->"fraunces";"system-serif"->"serif";"system-sans","system"->"sans";"system-mono"->"mono";else->value}
    private fun font(style:AdvancedDiagramStyle):Typeface?{
        val family=family(style.fontFamily);val weight=if(style.bold)700 else 400
        return DrawingRaster.advancedTypeface(family,weight,style.italic) ?: when(family){
            "serif","sans","mono"->Typeface.create(if(family=="serif")Typeface.SERIF else if(family=="mono")Typeface.MONOSPACE else Typeface.SANS_SERIF,if(style.bold&&style.italic)Typeface.BOLD_ITALIC else if(style.bold)Typeface.BOLD else if(style.italic)Typeface.ITALIC else Typeface.NORMAL)
            else->null
        }
    }
    fun isFontAvailable(style:AdvancedDiagramStyle)=font(style)!=null
    fun draw(canvas:Canvas,layer:DrawingLayer,width:Int,height:Int,sourceWidth:Int):Boolean=draw(canvas,layer,width.toFloat(),height.toFloat(),sourceWidth)
    /** False means a requested named font could not load (content retained with visible native fallback).
     * Coincident or touching nodes have no drawable connector segment; their labels/nodes remain real. */
    fun draw(canvas:Canvas,layer:DrawingLayer,width:Float,height:Float,sourceWidth:Int):Boolean{
        val graph=layer.advancedDiagramGraph?:return true
        val base=layer.advancedDiagramStyle?:AdvancedDiagramStyle()
        if(!graph.isValid(true)||!base.isValid()||width<=0||height<=0||sourceWidth<=0)return false
        val w=width.roundToInt().coerceIn(1,4096);val h=height.roundToInt().coerceIn(1,4096)
        val physical=AdvancedDiagramState.physical(graph,w,h);val scale=width/sourceWidth
        val radius=base.cornerRadius*scale
        val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply{this.style=Paint.Style.STROKE;strokeCap=Paint.Cap.ROUND;strokeJoin=Paint.Join.ROUND}
        val routed=routeCache.resolve(physical,w,h,radius,scale.toDouble())
        for((i,edge) in physical.edges.withIndex()){
            val connector=routed.paths[i]?:continue
            val style=edge.paint?.resolve(base)?:base
            pen.color=color(style.strokeColor,style.opacity)
            pen.strokeWidth=max(.5f,(style.connectorWidth*scale).toFloat())
            pen.pathEffect=if(edge.style=="dashed")DashPathEffect(floatArrayOf(max(2f,6f*scale),max(2f,4f*scale)),0f)else null
            canvas.drawPath(path(connector),pen);pen.pathEffect=null
            runCatching{DrawingDiagramLayout.arrowheads(connector,edge,max(6.0,12.0*scale))}.getOrNull()?.forEach{canvas.drawPath(path(it),pen)}
        }
        var fontsAvailable=true
        val typefaces=mutableMapOf<Triple<String,Boolean,Boolean>,Typeface?>()
        for(node in physical.nodes){
            val style=node.paint?.resolve(base)?:base
            val stroke=color(style.strokeColor,style.opacity);val fill=color(style.fillColor,style.opacity);val text=color(style.textColor,style.opacity)
            val key=Triple(style.fontFamily,style.bold,style.italic)
            if(!typefaces.containsKey(key))typefaces[key]=font(style)
            val chosenFont=typefaces[key];if(chosenFont==null)fontsAvailable=false
            val textPaint=TextPaint(Paint.ANTI_ALIAS_FLAG).apply{color=text;textSize=max(1f,(style.fontSize*scale).toFloat());typeface=chosenFont?:Typeface.SERIF;isUnderlineText=style.underline}
            val shape=runCatching{path(DrawingDiagramLayout.nodePath(node,radius,scale.toDouble()))}.getOrNull()?:continue
            val ink=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=fill;this.style=Paint.Style.FILL}
            if(style.shadow)ink.setShadowLayer(max(1f,3f*scale),2f*scale,3f*scale,Color.argb((style.opacity*95).roundToInt(),0,0,0))
            canvas.drawPath(shape,ink);ink.clearShadowLayer()
            val outline=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=stroke;this.style=Paint.Style.STROKE;strokeWidth=max(.5f,(style.strokeWidth*scale).toFloat());strokeJoin=Paint.Join.ROUND}
            canvas.drawPath(shape,outline)
            val r=node.rect;val inset=max(2f,(style.strokeWidth*scale+4*scale).toFloat());val availableW=(r.width.toFloat()-2*inset).toInt();val availableH=r.height.toFloat()-2*inset
            if(node.title.isNotEmpty()&&availableW>0&&availableH>0){
                val align=when(style.textAlign){"left"->Layout.Alignment.ALIGN_NORMAL;"right"->Layout.Alignment.ALIGN_OPPOSITE;else->Layout.Alignment.ALIGN_CENTER}
                val maxLines=max(1,floor(availableH/max(1f,textPaint.fontSpacing)).toInt())
                val layout=StaticLayout.Builder.obtain(node.title,0,node.title.length,textPaint,availableW).setAlignment(align).setIncludePad(false).setMaxLines(maxLines).setEllipsize(TextUtils.TruncateAt.END).build()
                val saved=canvas.save();canvas.clipPath(shape);canvas.translate(r.x.toFloat()+inset,r.y.toFloat()+max(inset,(r.height.toFloat()-layout.height)/2));layout.draw(canvas);canvas.restoreToCount(saved)
            }
        }
        return fontsAvailable
    }
}
