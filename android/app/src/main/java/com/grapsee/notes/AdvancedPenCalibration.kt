package com.grapsee.notes
import kotlin.math.*

/** The receiver displays the real paper aspect-ratio, not a stretched screen.
 * Convert taps to paper coordinates before computing the app-local pixel offset. */
internal data class PenPadViewport(val viewWidth:Double,val viewHeight:Double,val paperWidth:Int,val paperHeight:Int){
    val scale get()=if(paperWidth>0&&paperHeight>0)min(viewWidth/paperWidth,viewHeight/paperHeight)else 0.0
    val left get()=(viewWidth-scale*paperWidth)/2
    val top get()=(viewHeight-scale*paperHeight)/2
    fun onPad(q:GeometryPoint)=GeometryPoint(left+q.x*scale*paperWidth,top+q.y*scale*paperHeight)
    fun onPaper(x:Double,y:Double):GeometryPoint?{
        if(!scale.isFinite()||scale<=0||!x.isFinite()||!y.isFinite())return null
        val nx=(x-left)/(scale*paperWidth);val ny=(y-top)/(scale*paperHeight)
        return if(nx in 0.0..1.0&&ny in 0.0..1.0)GeometryPoint(nx,ny)else null
    }
}
internal data class AdvancedPenCalibration(val accepted:List<GeometryPoint> = emptyList()){
    val target get()=targets[accepted.size.coerceIn(0,2)]
    fun sample(contact:GeometryPoint?,stylus:Boolean,width:Int,height:Int):PenCalibrationResult{
        if(!stylus)return PenCalibrationResult(this,null,"Use a stylus. A finger does not change your offset.")
        if(contact==null||width<1||height<1)return PenCalibrationResult(this,null,"Tap the highlighted target on the paper.")
        val dx=(target.x-contact.x)*width;val dy=(target.y-contact.y)*height
        if(!dx.isFinite()||!dy.isFinite()||abs(dx)>64||abs(dy)>64)return PenCalibrationResult(this,null,"Tap nearer the target; this sample was not kept.")
        val next=accepted+GeometryPoint(dx,dy)
        if(next.size<3)return PenCalibrationResult(AdvancedPenCalibration(next),null,"Target ${next.size} captured.")
        val xs=next.map{it.x}.sorted();val ys=next.map{it.y}.sorted()
        if(xs.last()-xs.first()>40||ys.last()-ys.first()>40)return PenCalibrationResult(AdvancedPenCalibration(),null,"Samples varied too much. Try all three again; the old offset is unchanged.")
        return PenCalibrationResult(AdvancedPenCalibration(),GeometryPoint(xs[1],ys[1]),"Three-point application offset saved. Hardware calibration was not changed.")
    }
    companion object{val targets=listOf(GeometryPoint(.30,.34),GeometryPoint(.68,.35),GeometryPoint(.50,.68))}
}
internal data class PenCalibrationResult(val next:AdvancedPenCalibration,val offset:GeometryPoint?,val message:String)
