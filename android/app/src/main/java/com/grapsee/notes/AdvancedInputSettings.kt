package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.*

/** App-local stylus/gesture calibration. No claims about hardware driver state. */
data class AdvancedInputSettings(
    val pressureSensitivity:Double=1.0,val minimumPressure:Double=0.0,
    val tiltSensitivity:Double=1.0,val tiltRange:Double=1.0,
    val palmRejection:Boolean=true,val fingerDrawing:Boolean=true,
    val twoFingerPan:Boolean=true,val pinchZoom:Boolean=true,val twoFingerRotate:Boolean=false,
    val twoFingerTap:String="undo",val threeFingerTap:String="redo",
    val pressureCurve:List<Double> = listOf(0.0,0.33,0.67,1.0),
    val offsetX:Double=0.0,val offsetY:Double=0.0,
    val threeFingerSwipe:String?=null,val tiltEnabled:Boolean?=null,
    val pressureEnabled:Boolean?=null,val pencilDoubleTap:String?=null,val drawingHand:String?=null
){
    val hasPaperInput get()=pressureEnabled!=null||pencilDoubleTap!=null||drawingHand!=null
    fun isValid()=pressureSensitivity in .25..2.0&&minimumPressure in 0.0..1.0&&tiltSensitivity in .25..2.0&&tiltRange in .1..1.0&&
        pressureCurve.size==4&&pressureCurve.all{it in 0.0..1.0}&&pressureCurve.zipWithNext().all{it.first<=it.second}&&
        offsetX in -64.0..64.0&&offsetY in -64.0..64.0&&twoFingerTap in taps&&threeFingerTap in taps&&(threeFingerSwipe==null||threeFingerSwipe in swipes)&&
        (pencilDoubleTap==null||pencilDoubleTap in pencilTaps)&&(drawingHand==null||drawingHand in hands)
    fun calibrated(point:DrawingPoint,width:Int,height:Int,stylus:Boolean):DrawingPoint{
        if(!stylus||!isValid()||width<1||height<1)return point
        val p=(point.pressure*pressureSensitivity).coerceIn(0.0,1.0)
        val pos=p*3;val i=floor(pos).toInt().coerceIn(0,2);val mapped=pressureCurve[i]+(pressureCurve[i+1]-pressureCurve[i])*(pos-i)
        return point.copy(x=(point.x+offsetX/width).coerceIn(0.0,1.0),y=(point.y+offsetY/height).coerceIn(0.0,1.0),
            pressure=if(pressureEnabled==false)1.0 else minimumPressure+(1-minimumPressure)*mapped,tilt=if(tiltEnabled==false)0.0 else (point.tilt*tiltSensitivity/tiltRange).coerceIn(0.0,1.0))
    }
    companion object{val taps=setOf("none","undo","redo","fit");val swipes=setOf("none","undo","redo","switch-tool");val pencilTaps=setOf("none","eraser","undo","redo");val hands=setOf("left","right")}
}
object AdvancedInputCodec{
    fun encode(s:AdvancedInputSettings)=JSONObject().apply{
        require(s.isValid());put("pressureSensitivity",s.pressureSensitivity);put("minimumPressure",s.minimumPressure)
        put("tiltSensitivity",s.tiltSensitivity);put("tiltRange",s.tiltRange);put("palmRejection",s.palmRejection)
        put("fingerDrawing",s.fingerDrawing);put("twoFingerPan",s.twoFingerPan);put("pinchZoom",s.pinchZoom);put("twoFingerRotate",s.twoFingerRotate)
        put("twoFingerTap",s.twoFingerTap);put("threeFingerTap",s.threeFingerTap);put("pressureCurve",JSONArray(s.pressureCurve));put("offsetX",s.offsetX);put("offsetY",s.offsetY)
        s.threeFingerSwipe?.let{put("threeFingerSwipe",it)};s.tiltEnabled?.let{put("tiltEnabled",it)}
        s.pressureEnabled?.let{put("pressureEnabled",it)};s.pencilDoubleTap?.let{put("pencilDoubleTap",it)};s.drawingHand?.let{put("drawingHand",it)}
    }
    fun decode(o:JSONObject):AdvancedInputSettings{
        val curve=o.getJSONArray("pressureCurve");require(curve.length()==4)
        return AdvancedInputSettings(o.getDouble("pressureSensitivity"),o.getDouble("minimumPressure"),o.getDouble("tiltSensitivity"),o.getDouble("tiltRange"),
            o.getBoolean("palmRejection"),o.getBoolean("fingerDrawing"),o.getBoolean("twoFingerPan"),o.getBoolean("pinchZoom"),o.getBoolean("twoFingerRotate"),o.getString("twoFingerTap"),o.getString("threeFingerTap"),
            (0..3).map{curve.getDouble(it)},o.getDouble("offsetX"),o.getDouble("offsetY"),if(o.isNull("threeFingerSwipe"))null else o.getString("threeFingerSwipe"),if(o.isNull("tiltEnabled"))null else o.getBoolean("tiltEnabled"),
            if(o.isNull("pressureEnabled"))null else (o.get("pressureEnabled") as? Boolean?:error("Invalid pressure flag")),
            if(o.isNull("pencilDoubleTap"))null else (o.get("pencilDoubleTap") as? String?:error("Invalid pencil gesture")),
            if(o.isNull("drawingHand"))null else (o.get("drawingHand") as? String?:error("Invalid drawing hand"))).also{require(it.isValid())}
    }
}
