package com.grapsee.notes
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
class AdvancedAnimationTimelineTest{
    private fun timeline()=AdvancedAnimationState(listOf(AdvancedAnimationScene("scene-a","দৃশ্য",1000,listOf(AdvancedFrameClip("frame-a",0,500),AdvancedFrameClip("frame-b",500,500)))),"scene-a")
    private fun p(x:Double,y:Double=0.0)=AdvancedMotionPoint(x,y)
    @Test fun easingAndHold(){assertEquals(.3153568,AdvancedAnimationEasing.value("ease-in",.5)!!,1e-6);assertEquals(.6846432,AdvancedAnimationEasing.value("ease-out",.5)!!,1e-6);assertEquals(.5,AdvancedAnimationEasing.value("ease-in-out",.5)!!,1e-8);assertEquals(0.0,AdvancedAnimationEasing.value("hold",.999)!!,0.0);assertEquals(1.0,AdvancedAnimationEasing.value("hold",1.0)!!,0.0);assertNull(AdvancedAnimationEasing.value("bad",.2))}
    @Test fun tracksKeepIndependentDataAndFullTurns(){
        val original=timeline();var s=original
        for((c,v) in listOf("translation-x" to .5,"scale-x" to 2.0,"rotation" to 360.0,"opacity" to .5)){
            s=s.upsertingKeyframe("scene-a","art-1","object",c,0,AdvancedAnimationChannel.fromId(c)!!.neutral,"linear")!!
            s=s.upsertingKeyframe("scene-a","art-1","object",c,1000,v,"linear")!!}
        s=s.upsertingKeyframe("scene-a","layer-1","layer","opacity",250,.3,"hold")!!
        val a=s.evaluate("scene-a",500)!!;assertEquals("frame-b",a.frameId)
        val m=a.motions.single{it.targetKind=="object"}
        assertEquals(.25,m.translationX,1e-8);assertEquals(1.5,m.scaleX,1e-8);assertEquals(180.0,m.rotation,1e-8);assertEquals(.75,m.opacity,1e-8)
        assertEquals(.3,a.motions.single{it.targetKind=="layer"}.opacity,1e-8)
        assertTrue(original.activeScene.tracks.isEmpty());assertTrue(s.referencesExist(setOf("frame-a","frame-b"),setOf("art-1"),setOf("layer-1")))
        assertFalse(s.referencesExist(setOf("frame-a"),setOf("art-1"),setOf("layer-1")))
        val r=s.activeScene.tracks.single{it.channel=="rotation"};val u=s.upsertingKeyframe("scene-a","art-1","object","rotation",1000,720.0,"linear")!!
        assertEquals(r.id,u.activeScene.tracks.single{it.channel=="rotation"}.id);assertEquals(360.0,u.evaluate("scene-a",500)!!.motions.single{it.targetKind=="object"}.rotation,1e-8)
        assertEquals(1,u.removingKeyframe("scene-a",r.id,1000)!!.activeScene.tracks.single{it.id==r.id}.keyframes.size)
    }
    @Test fun actualCubicArcMotion(){
        val a=AdvancedMotionSegment(p(0.0),p(.02),p(.08),p(.1));val b=AdvancedMotionSegment(p(.1),p(.2),p(.5),p(.6))
        val path=AdvancedMotionPath("motion","art-1","object",0,1000,segments=listOf(a,b));assertTrue(path.isValid(1000));assertEquals(.3,path.pointAt(500).x,.001)
        val curve=AdvancedMotionSegment(p(0.0),p(0.0,.6),p(.6,.6),p(.6))
        val c=path.copy(segments=listOf(curve));assertEquals(.45,c.pointAt(500).y,1e-6);assertEquals(.3,c.pointAt(500).x,1e-6)
        val s=timeline().settingMotionPath("scene-a",path)!!.upsertingKeyframe("scene-a","art-1","object","translation-x",0,.2,"linear")!!
        assertEquals(.5,s.evaluate("scene-a",500)!!.motions.single().translationX,.001);assertNull(timeline().settingMotionPath("scene-a",path.copy(segments=listOf(a,curve))))
        assertTrue(s.removingMotionPath("scene-a","motion")!!.activeScene.motionPaths.isEmpty())
    }
    @Test fun sceneEditsOnion(){val a=timeline();val s=a.addingScene("frame-c","Scene 2",200)!!
        val m=s.reorderingScene(s.activeSceneId,0)!!.namingScene(s.activeSceneId,"Renamed")!!
        assertEquals("Renamed",m.scenes.first().name);assertEquals(a,m.removingScene(s.activeSceneId));assertNull(a.removingScene("scene-a"));assertNull(a.duration("scene-a",499))
        val o=a.settingFps(25)!!.seeking(500)!!.settingOnion(2,2,.6)!!.onionSamples()
        assertEquals(listOf(420,460,580,540),o.map{it.sample.timeMs});assertEquals(listOf("frame-a","frame-a","frame-b","frame-b"),o.map{it.sample.frameId});assertEquals(.2,o[0].opacity,1e-8);assertEquals(.3,o[1].opacity,1e-8)}
    @Test fun exportKeepsEveryShortSceneClipAndDuration(){
        val a=AdvancedAnimationScene("short","Short",40,listOf(AdvancedFrameClip("a",0,20),AdvancedFrameClip("b",20,20)))
        val b=AdvancedAnimationScene("next","Next",105,listOf(AdvancedFrameClip("c",0,105)));val s=AdvancedAnimationState(listOf(a,b),"short",12);val p=s.exportSamples()!!
        assertEquals(listOf("a","b","c","c"),p.map{it.frameId});assertEquals(listOf(0,20,40,123),p.map{it.globalTimeMs})
        assertEquals(listOf(20,20,83,22),p.map{it.durationMs});assertEquals(145,p.sumOf{it.durationMs});assertNull(s.exportSamples(3));assertNull(s.settingFps(13))
        val l=AdvancedAnimationState.fromFrame("long","Long",120000)!!.settingFps(60)!!;assertEquals(7200,l.exportSamples()!!.size);assertNull(l.addingScene("extra","Extra",1000)!!.exportSamples())
    }
    @Test fun strictRoundTripValidation(){val s=timeline().upsertingKeyframe("scene-a","art-1","object","rotation",0,0.0,"hold")!!
        val json=AdvancedAnimationCodec.encode(s);assertEquals(s,AdvancedAnimationCodec.decode(JSONObject(json.toString())));json.put("fps",24.5);assertTrue(runCatching{AdvancedAnimationCodec.decode(json)}.isFailure)
        assertNull(s.upsertingKeyframe("scene-a","art-1","object","scale-x",0,0.0,"linear"));assertNull(s.upsertingKeyframe("scene-a","art-1","object","opacity",0,2.0,"linear"))
        assertNull(s.seeking(-1));assertNull(s.settingOnion(9,0,.4));assertFalse(s.copy(scenes=s.scenes+s.scenes).isValid())}
}
