package com.grapsee.notes

import kotlin.math.*
import org.json.JSONObject

/** Non-destructive amplitude-modulated ink screen. Period is measured in original paper pixels;
 * previews and exports sample the same rotated lattice. Input/output are straight ARGB. */
data class AdvancedScreenTone(val pattern:String="dots",val period:Double=10.0,val angle:Double=45.0,
    val ink:String="#151515",val paper:String="#FFFFFF",val preserveInk:Boolean=true) {
    fun isValid()=pattern in setOf("dots","lines","cross") && period.isFinite() && period in 2.0..96.0 &&
        angle.isFinite() && angle in -180.0..180.0 && listOf(ink,paper).all{it.matches(Regex("#[A-Fa-f0-9]{6}"))}
    fun encode()=JSONObject().put("pattern",pattern).put("period",period).put("angle",angle).put("ink",ink).put("paper",paper).put("preserveInk",preserveInk)
    companion object {
        fun decode(o:JSONObject)=AdvancedScreenTone(o.getString("pattern"),o.getDouble("period"),o.getDouble("angle"),o.getString("ink"),o.getString("paper"),o.getBoolean("preserveInk")).also{require(it.isValid())}
        // CDF of squared distance from the centre of a unit square: calibrated dot area, including touching shadows.
        private val dotRanks=DoubleArray(2049){ index->
            val rr=index/4096.0
            if(rr<=.25)PI*rr else (PI*rr-4*(rr*acos(.5/sqrt(rr))-.5*sqrt(rr-.25))).coerceIn(0.0,1.0)
        }
        private fun triangle(x:Double)=abs(x-floor(x+.5))
        private fun rank(x:Double,y:Double,style:Int):Double {
            val dx=triangle(x);val dy=triangle(y)
            return when(style){1->2*dy;2->{val v=1-2*min(dx,dy);1-v*v};else->dotRanks[((dx*dx+dy*dy)*4096).roundToInt().coerceIn(0,2048)]}
        }
    }
    fun apply(pixels:IntArray,width:Int,height:Int,sourceWidth:Int=width,amount:Double=1.0):Boolean {
        if(!isValid()||!AdvancedEffectLimits.raster(width,height)||pixels.size!=width*height||sourceWidth !in 1..4096||!amount.isFinite()||amount !in 0.0..1.0)return false
        if(amount==0.0)return true
        val inkRGB=ink.drop(1).toInt(16);val paperRGB=paper.drop(1).toInt(16)
        val ir=inkRGB ushr 16;val ig=inkRGB ushr 8 and 255;val ib=inkRGB and 255
        val pr=paperRGB ushr 16;val pg=paperRGB ushr 8 and 255;val pb=paperRGB and 255
        val step=sourceWidth.toDouble()/width/period;val theta=angle*PI/180;val co=cos(theta)*step;val si=sin(theta)*step
        val style=when(pattern){"lines"->1;"cross"->2;else->0}
        // Four stratified sub-pixel samples and a Nyquist fade to average coverage for tiny previews.
        val visibility=(1.0/step-1).coerceIn(0.0,1.0)
        val du=doubleArrayOf((-.25*co-.25*si),(.25*co-.25*si),(-.25*co+.25*si),(.25*co+.25*si))
        val dv=doubleArrayOf((.25*si-.25*co),(-.25*si-.25*co),(.25*si+.25*co),(-.25*si+.25*co))
        for(y in 0 until height) for(x in 0 until width){
            val i=y*width+x;val v=pixels[i];if((v ushr 24)==0)continue
            val r=v ushr 16 and 255;val g=v ushr 8 and 255;val b=v and 255
            val light=(.2126*r+.7152*g+.0722*b)/255
            val t=amount*(if(preserveInk)((light-.10)/.12).coerceIn(0.0,1.0)else 1.0);if(t==0.0)continue
            val density=(1-light).coerceIn(0.0,1.0)
            val u=(x+.5)*co+(y+.5)*si;val w=-(x+.5)*si+(y+.5)*co
            var covered=0.0
            if(density>=1)covered=1.0 else if(density>0 && visibility>0)for(s in du.indices)if(rank(u+du[s],w+dv[s],style)<density)covered+=.25
            val k=density+(covered-density)*visibility
            fun channel(old:Int,p:Int,ink:Int)=(old+(p+(ink-p)*k-old)*t).roundToInt().coerceIn(0,255)
            pixels[i]=(v and 0xff000000.toInt()) or (channel(r,pr,ir) shl 16) or (channel(g,pg,ig) shl 8) or channel(b,pb,ib)
        }
        return true
    }
}

object AdvancedEffectLimits {
    // Same bounded working memory as 2048² while permitting reference-sized landscape paper.
    fun raster(w:Int,h:Int)=w in 1..4096 && h in 1..4096 && w.toLong()*h<=4194304L
    fun allows(w:Int,h:Int,stack:AdvancedEffectStack?)=raster(w,h)&&(max(w,h)<=2048||stack?.effects?.any{it.effectId=="restore-learned" && it.amount>0}!=true)
    fun layer(w:Int,h:Int,l:DrawingLayer)=
        (l.effect!="learned-denoise"||max(w,h)<=2048)&&((l.advancedMaterial==null&&l.advancedImageEffects==null)||allows(w,h,l.advancedImageEffects))
}
