package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.os.Build

/** Source-over artistic blending. Legacy PorterDuff.MULTIPLY instead multiplies
 * the alpha channels and erases untouched backdrop pixels; it is NOT this mode. */
internal object DrawingLayerBlend {
    fun draw(target:Bitmap,canvas:Canvas,source:Bitmap,opacity:Int,mode:String) {
        if(opacity==0)return
        if(mode=="multiply" && Build.VERSION.SDK_INT<29){multiplyCompatibility(target,source,opacity);return}
        val p=Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply{alpha=opacity}
        if(mode=="multiply" && Build.VERSION.SDK_INT>=29)p.blendMode=BlendMode.MULTIPLY
        else p.xfermode=PorterDuffXfermode(when(mode){
            "screen"->PorterDuff.Mode.SCREEN;"overlay"->PorterDuff.Mode.OVERLAY
            "darken"->PorterDuff.Mode.DARKEN;"lighten"->PorterDuff.Mode.LIGHTEN;else->PorterDuff.Mode.SRC_OVER
        })
        canvas.drawBitmap(source,0f,0f,p)
    }
    /** API 26–28 bitmap path. Same-size premultiplied sRGB artwork; two small
     * scanline bands instead of a second full-canvas copy. No conversion for
     * completely transparent bands or unchanged pixels. */
    internal fun multiplyCompatibility(target:Bitmap,source:Bitmap,opacity:Int){
        require(target.width==source.width && target.height==source.height && opacity in 0..255)
        if(opacity==0)return
        val w=target.width;val band=minOf(target.height,maxOf(1,16384/w))
        val s=IntArray(w*band);val d=IntArray(s.size)
        var y=0
        while(y<target.height){
            val h=minOf(band,target.height-y);val end=w*h
            source.getPixels(s,0,w,0,y,w,h)
            var first=0;while(first<end && s[first] ushr 24==0)first++
            if(first<end){
                target.getPixels(d,0,w,0,y,w,h)
                for(i in first until end)if(s[i] ushr 24!=0)d[i]=multiplyPixel(d[i],s[i],opacity)
                target.setPixels(d,0,w,0,y,w,h)
            }
            y+=h
        }
    }
    /** Straight packed ARGB interface. For each premultiplied channel:
     * Cs*(1-Ad)+Cd*(1-As)+Cs*Cd; alpha=As+Ad-As*Ad. */
    internal fun multiplyPixel(dest:Int,source:Int,opacity:Int):Int{
        val sa=((source ushr 24)*opacity+127)/255;if(sa==0)return dest
        val da=dest ushr 24;if(da==0)return (sa shl 24) or (source and 0xffffff)
        val sw=sa*(255-da);val dw=da*(255-sa);val cross=sa*da
        val denominator=sa*255+dw
        fun channel(shift:Int):Int{
            val s=(source ushr shift) and 255;val d=(dest ushr shift) and 255
            val sum=(s*sw+d*dw).toLong()*255+s.toLong()*d*cross
            return ((sum+(denominator*255L)/2)/(denominator*255L)).toInt()
        }
        return (((denominator+127)/255) shl 24) or (channel(16) shl 16) or (channel(8) shl 8) or channel(0)
    }
}
