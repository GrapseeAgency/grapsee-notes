package com.grapsee.notes

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.runtime.saveable.rememberSaveable

@Composable internal fun TimelineEditControls(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,state:AdvancedAnimationState,scene:AdvancedAnimationScene,
    track:AdvancedAnimationTrack?,keys:Set<AdvancedTimelineKeyRef>,time:Int,multi:Boolean,onMulti:(Boolean)->Unit,snap:Boolean,onSnap:(Boolean)->Unit,
    replace:Boolean,onReplace:(Boolean)->Unit,select:(Set<AdvancedTimelineKeyRef>)->Unit,onError:(String)->Unit,edit:(()->AdvancedTimelineEdit)->Boolean,
    canRetarget:Boolean,pasteToTarget:()->Unit,chooseKey:(AdvancedTimelineKeyRef)->Unit){
    var start by remember(scene.id){mutableStateOf("0")};var end by remember(scene.id){mutableStateOf(scene.durationMs.toString())}
    var all by remember(scene.id){mutableStateOf(false)}
    var shift by remember(scene.id){mutableStateOf("0")};var anchor by remember(scene.id){mutableStateOf(time.toString())};var factor by remember(scene.id){mutableStateOf("1.0")}
    val selected=keys.size;val full=Modifier.fillMaxWidth()
    AdvText("$selected selected · tap diamonds to select; drag a selected diamond to move the group.",p,m,18,full,strong=true,maxLines=3)
    AdvToggle(p,m,"Select multiple diamonds","advanced-animation-key-multi",multi,onMulti)
    AdvToggle(p,m,"Snap drags to frame time","advanced-animation-key-snap",snap,onSnap)
    AdvToggle(p,m,"Replace occupied destination keys","advanced-animation-key-replace",replace,onReplace)
    if(track!=null&&track.keyframes.isNotEmpty()){
        val pageSize=6;val count=track.keyframes.size;val last=(count-1)/pageSize
        var requestedPage by rememberSaveable(track.id){mutableIntStateOf(0)};val page=requestedPage.coerceIn(0,last)
        AdvSectionTitle(p,m,geometryLabel(track.channel)+" keys")
        AdvText("Exact keys ${page*pageSize+1}–${minOf(count,(page+1)*pageSize)} of $count",p,m,16,muted=true)
        track.keyframes.drop(page*pageSize).take(pageSize).forEach{key->
            val ref=AdvancedTimelineKeyRef(track.id,key.timeMs)
            val number=java.lang.String.format(java.util.Locale.ROOT,"%.3f",key.value)
            AdvButton(p,m,"${key.timeMs} ms · $number · ${geometryLabel(key.easing)}","advanced-animation-exact-key-${track.id}-${key.timeMs}",
                {chooseKey(ref)},full,StudioGlyph.Animation,chosen=ref in keys,compact=true)
        }
        if(last>0)Row(full,horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvButton(p,m,"Previous","advanced-animation-key-page-prev",{requestedPage=page-1},Modifier.weight(1f),StudioGlyph.Back,enabled=page>0)
            AdvButton(p,m,"Next","advanced-animation-key-page-next",{requestedPage=page+1},Modifier.weight(1f),StudioGlyph.Chevron,enabled=page<last)
        }
    }
    AdvSectionTitle(p,m,"Select a time range")
    AdvToggle(p,m,"Include all tracks","advanced-animation-key-all-tracks",all,{all=it})
    AdvText("Inclusive range in milliseconds",p,m,16,muted=true)
    Row(full,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvField(p,m,start,{start=it.take(7)},"advanced-animation-key-range-start",Modifier.weight(1f),"Start ms")
        AdvField(p,m,end,{end=it.take(7)},"advanced-animation-key-range-end",Modifier.weight(1f),"End ms")
    }
    AdvButton(p,m,"Select range","advanced-animation-key-range",{
        val a=start.trim().toIntOrNull();val b=end.trim().toIntOrNull()
        if(a==null||b==null)onError("Enter whole start and end times in milliseconds.")else try{
            val ids=if(all)scene.tracks.map{it.id}.toSet()else setOfNotNull(track?.id);select(AdvancedTimelineEditing.range(state,scene.id,ids,a,b))
        }catch(e:IllegalArgumentException){onError(e.message?:"Invalid range.")}
    },full,StudioGlyph.Select,enabled=scene.tracks.isNotEmpty()&&(all||track!=null))
    AdvButton(p,m,"Clear selection","advanced-animation-key-clear",{select(emptySet())},full,StudioGlyph.Eraser,enabled=selected>0)
    AdvSectionTitle(p,m,"Shift and retime")
    AdvText("Shift in milliseconds (negative moves earlier)",p,m,16,muted=true)
    AdvField(p,m,shift,{shift=it.take(8)},"advanced-animation-key-shift-ms",full,"Shift ms")
    AdvButton(p,m,"Apply shift","advanced-animation-key-shift",{
        val amount=shift.trim().toIntOrNull();if(amount==null||amount==0)onError("Enter a non-zero whole millisecond shift.")
        else edit{AdvancedTimelineEditing.move(state,scene.id,keys,amount,replace)}
    },full,StudioGlyph.Transform,enabled=selected>0)
    AdvText("Anchor in milliseconds • rate multiplier (0.1–10)",p,m,16,muted=true)
    Row(full,horizontalArrangement=Arrangement.spacedBy(m.gap)){
        AdvField(p,m,anchor,{anchor=it.take(7)},"advanced-animation-key-anchor",Modifier.weight(1f),"Anchor ms")
        AdvField(p,m,factor,{factor=it.take(12)},"advanced-animation-key-factor",Modifier.weight(1f),"Factor")
    }
    AdvButton(p,m,"Apply retime","advanced-animation-key-retime",{
        val a=anchor.trim().toIntOrNull();val f=factor.trim().toDoubleOrNull()
        if(a==null||f==null||f==1.0)onError("Enter an anchor and a rate other than 1.")
        else edit{AdvancedTimelineEditing.scale(state,scene.id,keys,a,f,replace)}
    },full,StudioGlyph.Animation,enabled=selected>0)
    AdvButton(p,m,"Paste onto selected artwork","advanced-animation-key-retarget",pasteToTarget,full,StudioGlyph.Duplicate,enabled=canRetarget)
}
