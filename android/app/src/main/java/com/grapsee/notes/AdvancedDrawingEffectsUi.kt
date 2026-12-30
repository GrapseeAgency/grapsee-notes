package com.grapsee.notes

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** The regular 317dp reference body can fit its true 48dp segment,
 * four 52dp bands, 48dp Apply and original 11dp top inset. Short/large
 * layouts remain scrollable with their normal spacing. */
internal fun paperEffectInspectorFits(regular:Boolean,bodyHeight:Float,fontScale:Float,adjusting:Boolean):Boolean=
    regular&&adjusting&&fontScale<=1.05f&&bodyHeight in 315f..<333f

/** Each actual Paper slider changes only its own field on the latest
 * accepted uncommitted preview. A delayed callback for another document,
 * frame, or selected layer cannot redirect an edit to the new owner. */
internal fun paperUpdatePendingEffectAdjustment(live:DrawingDocument,expected:DrawingDocument,
    pending:AdvancedEffectStack,change:(AdvancedImageAdjustments)->AdvancedImageAdjustments):AdvancedEffectStack?{
    if(live!==expected||live.activeFrameId!=expected.activeFrameId||live.activeLayerId!=expected.activeLayerId)return null
    return pending.copy(adjustments=change(pending.adjustments)).takeIf{it.isValid()}
}

private val advancedEffectGroups=listOf("enhance","colour-grade","artistic","lighting","atmosphere","vintage","creative","ai-assist","nature","frame")
private fun effectGroupGlyph(id:String)=when(id){"enhance"->StudioGlyph.Leaf;"colour-grade"->StudioGlyph.Colour;"artistic"->StudioGlyph.Brush;"lighting"->StudioGlyph.Effects
    "atmosphere"->StudioGlyph.Texture;"vintage"->StudioGlyph.Paper;"creative","ai-assist"->StudioGlyph.Effects;"frame"->StudioGlyph.Shapes;else->StudioGlyph.Leaf}
private fun effectPreviewDocument(doc:DrawingDocument,id:String):DrawingDocument{
    val layer=doc.activeLayer;val stack=layer.advancedImageEffects?:AdvancedEffectStack()
    val updated=layer.copy(advancedImageEffects=if(id=="original")null else stack.copy(effects=listOf(AdvancedImageEffect(id))))
    val frame=doc.activeFrame.copy(layers=doc.activeFrame.layers.map{if(it.id==layer.id)updated else it})
    return doc.copy(frames=doc.frames.map{if(it.id==frame.id)frame else it})
}
@Composable internal fun AdvancedEffectsWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf(AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Effects)?:"adjust")}
    var group by rememberSaveable{mutableStateOf("enhance")}
    var search by rememberSaveable{mutableStateOf("")}
    var browsing by rememberSaveable{mutableStateOf(false)}
    var operation by rememberSaveable{mutableStateOf<String?>(null)}
    val doc=engine.document;val layer=doc.activeLayer;val stack=layer.advancedImageEffects?:AdvancedEffectStack()
    val paperStatic=paperNative&&LocalGrapseePaper.current
    // Legacy preview state retains its previous keys; Paper's pending state
    // also belongs to the actual frame (layer IDs can be frame-scoped).
    var paperDraft by remember(doc.id,if(paperStatic)doc.activeFrameId else null,layer.id,layer.advancedImageEffects){mutableStateOf(stack)}
    val cards=listOf("original","vivid","cinematic","warm","moody","pastel")
    fun applyPendingEffects():Boolean{
        if(engine.document!==doc||!paperDraft.isValid()||layer.locked&&paperDraft!=stack)return false
        return try{
            engine.clearReportedError();val ok=paperDraft==stack||engine.setAdvancedImageEffects(paperDraft)
            onMutation();ok
        }catch(e:Exception){engine.reportError(e.message?.take(200)?:"Could not apply image effects.");onMutation();false}
    }
    fun synchronizeEffects(live:DrawingDocument){
        if(live.id==doc.id)paperDraft=live.activeLayer.advancedImageEffects?:AdvancedEffectStack()
    }
    val guarded:((()->Unit)->Unit)=if(paperStatic)rememberPaperStaticPreviewGuard(
        GrapseePaperPalette(dark),doc,{engine.document},{paperDraft!=stack},!layer.locked&&paperDraft.isValid(),
        ::applyPendingEffects,{paperDraft=stack},::synchronizeEffects)else {action->action()}
    androidx.activity.compose.BackHandler(enabled=paperStatic){guarded(onClose)}
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Effects,revision,onMutation,
        {next->guarded{onPageChange(next)}},{guarded(onClose)},{tool->guarded{onPortraitTool(tool)}},onSave,modifier,
        paperNative=paperNative,onFullControls={guarded(onFullControls)},onPendingPreviewAction=if(paperStatic)guarded else null,
        onFinish=if(paperNative){{val ok=if(paperStatic)applyPendingEffects()else (paperDraft==stack||engine.setAdvancedImageEffects(paperDraft)).also{onMutation()};if(ok)onSave()}}else null,
        footer={p,m,s->
            Row(Modifier.fillMaxWidth().advPanel(p,m.d(34,17f)).padding(m.gap).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvancedArtworkThumb(p,m,doc,Modifier.width(m.d(91,53f)).height(m.d(72,43f)),"advanced-effect-source-preview")
                AdvIcon(p,m,StudioGlyph.Plus,"Import image","advanced-effect-import",{s.onPageChange(AdvancedDrawingPage.ImportExport)},px=57)
                listOf("all" to "All","lighting" to "Light","colour-grade" to "Colour","vintage" to "Film","artistic" to "Texture","creative" to "Artistic","nature" to "Nature","frame" to "Frame").forEach{(id,label)->
                    AdvButton(p,m,label,"advanced-effect-footer-$id",{group=id;tab="filters";browsing=true},glyph=effectGroupGlyph(id),chosen=group==id,compact=true)
                }
                cards.forEach{id->
                    val sample=remember(doc,id){effectPreviewDocument(doc,id)}
                    Column(Modifier.width(m.d(94,57f)).advPanel(p,m.radius,if(id=="original")stack.isIdentity else stack.effects.size==1&&stack.effects.first().effectId==id)
                        .padding(m.d(3,2f)).testTag("advanced-effect-filter-$id").clickable{
                            s.perform{engine.setAdvancedImageEffects(if(id=="original")null else stack.copy(effects=listOf(AdvancedImageEffect(id))))}
                        },horizontalAlignment=Alignment.CenterHorizontally){
                        AdvancedArtworkThumb(p,m,sample,Modifier.fillMaxWidth().height(m.d(65,39f)),"advanced-effect-preview-$id",maxDimension=96)
                        AdvText(if(id=="original")"Original"else AdvancedImageCatalog.effect(id)?.name.orEmpty(),p,m,15,center=true,maxLines=2)
                    }
                }
            }
        }
    ){p,m,s->
        fun update(next:AdvancedEffectStack){s.perform{engine.setAdvancedImageEffects(next)}}
        fun adjust(value:AdvancedImageAdjustments){update(stack.copy(adjustments=value))}
        fun addEffect(id:String){
            if(stack.effects.size>=12){s.report("An effect stack can contain up to12 real effects.");return}
            update(stack.copy(effects=stack.effects+AdvancedImageEffect(id)))
        }
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m);val a=paperDraft.adjustments
            fun changePaperAdjustment(change:(AdvancedImageAdjustments)->AdvancedImageAdjustments){
                // The displayed a is for this frame only. A native slider
                // callback reads the live pending stack, never a stale
                // whole-adjustments copy captured by a previous composition.
                paperUpdatePendingEffectAdjustment(engine.document,doc,paperDraft,change)?.let{paperDraft=it}
            }
            val fitReference=paperEffectInspectorFits(regular,m.height.value,LocalDensity.current.fontScale,tab=="adjust")
            fun apply(){if(applyPendingEffects())s.report("Changes applied to the actual selected layer.")else s.report(engine.lastError?:"The selected layer or pending changes are unavailable.")}
            CompositionLocalProvider(LocalPaperInspectorBottomInset provides if(fitReference)0.dp else null){
            PaperAdvancedStaticSplit(pp,regular,"pan",{id->when(id){
                "workspaces"->guarded(onFullControls)
                "pan"->s.onClose()
                "brush"->s.onPageChange(AdvancedDrawingPage.BrushLibrary)
                "eraser"->s.onPortraitTool("erase.hard")
                else->s.navigate(id)
            }},main={
                PaperEffectComparison(pp,regular,doc,paperDraft,s.zoom)
            },inspector={
                PaperAdvancedSegment(pp,listOf("adjust" to "Adjust","effects" to "Effects"),if(tab=="effects"||tab=="filters")"effects"else"adjust","advanced-effect-tab"){tab=it}
                if(!fitReference)Spacer(Modifier.height(7.dp))
                if(tab=="adjust"){
                    PaperAdvancedRange(pp,"Exposure",a.exposure,-3.0..3.0,"advanced-effect-exposure",display={"%+.1f".format(java.util.Locale.ROOT,it)}){value->changePaperAdjustment{it.copy(exposure=value)}}
                    PaperAdvancedRange(pp,"Contrast",a.contrast,-1.0..1.0,"advanced-effect-contrast",display={"%+d".format((it*100).roundToInt())}){value->changePaperAdjustment{it.copy(contrast=value)}}
                    PaperAdvancedRange(pp,"Saturation",a.saturation,-1.0..1.0,"advanced-effect-saturation",display={"%+d".format((it*100).roundToInt())}){value->changePaperAdjustment{it.copy(saturation=value)}}
                    PaperAdvancedRange(pp,"Warmth",a.temperature,-1.0..1.0,"advanced-effect-temperature",display={"%+d".format((it*100).roundToInt())}){value->changePaperAdjustment{it.copy(temperature=value)}}
                }else{
                    PaperAdvancedChoice(pp,"Effect",paperDraft.effects.lastOrNull()?.effectId?:"original",
                        listOf("original" to "Original")+AdvancedImageCatalog.effects.filter{it.id!="restore-learned"}.map{it.id to it.name},"paper-effect-choice"){
                        paperDraft=if(it=="original")paperDraft.copy(effects=emptyList())else paperDraft.copy(effects=listOf(AdvancedImageEffect(it)))
                    }
                    PaperAdvancedPrimary(pp,"Reset adjustments","paper-effect-reset-adjustments"){paperDraft=paperDraft.copy(adjustments=AdvancedImageAdjustments())}
                    PaperText("Full effects, local restoration, crop and masks are available in all advanced controls.",pp,11.7f,color=pp.secondary,maxLines=4)
                }
                PaperAdvancedPrimary(pp,"Apply changes","paper-effect-apply",!layer.locked&&paperDraft.isValid(),::apply)
            })
            }
            return@AdvancedCanvasFrame
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
            AdvTab("smudge","Smudge",StudioGlyph.Blend),AdvTab("blur","Blur",StudioGlyph.Blend),AdvTab("dodge","Dodge",StudioGlyph.Brush),AdvTab("burn","Burn",StudioGlyph.Fill),
            AdvTab("effects","Effects",StudioGlyph.Effects),AdvTab("tune","Tune",StudioGlyph.Sliders),AdvTab("crop","Crop",StudioGlyph.Fit),AdvTab("typography","Text",StudioGlyph.Text))
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"effects",{id->when(id){"smudge"->s.chooseTool("blend.smudge");"blur"->s.chooseTool("blend.blur");"dodge","burn","crop"->operation=id;
                "effects"->tab="effects";"tune"->tab="adjust";else->s.navigate(id)}},Modifier.weight(.055f),tag="advanced-effects-rail")
            AdvPane(p,m,Modifier.weight(.187f),tag="advanced-effects-library"){
                Row(verticalAlignment=Alignment.CenterVertically){AdvText("Effects Library",p,m,24,Modifier.weight(1f),strong=true)
                    AdvIcon(p,m,StudioGlyph.Search,"Search effects","advanced-effect-open-search",{browsing=true;group="all"})}
                advancedEffectGroups.forEach{id->
                    val ids=AdvancedImageCatalog.effects.filter{it.category==id}
                    AdvCategoryRow(p,m,if(id=="ai-assist")"AI Assist"else geometryLabel(id),"advanced-effect-category-$id",{
                        group=id;tab=if(id=="ai-assist")"ai"else"effects";browsing=id!="ai-assist"
                    },effectGroupGlyph(id),id==group,count=ids.size)
                    if(id==group)AdvText(if(id=="ai-assist")"On-device restore · Resize · Selected repair"else ids.take(3).joinToString(" · "){it.name},p,m,14,muted=true,maxLines=2)
                }
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(.468f).fillMaxHeight())
            AdvPane(p,m,Modifier.weight(.28f),tag="advanced-effect-inspector"){
                AdvTabs(p,m,listOf(AdvTab("adjust","Adjust"),AdvTab("effects","Effects"),AdvTab("filters","Filters"),AdvTab("ai","AI Tools")),
                    tab,"advanced-effect-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                if(tab=="adjust"){
                    AdvSectionTitle(p,m,"Image Adjustments")
                    val a=stack.adjustments
                    AdvSlider(p,m,"Exposure","advanced-effect-exposure",a.exposure,-3.0..3.0,{adjust(a.copy(exposure=it))},format={"%+.2f".format(java.util.Locale.ROOT,it)})
                    AdvSlider(p,m,"Contrast","advanced-effect-contrast",a.contrast,-1.0..1.0,{adjust(a.copy(contrast=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Highlights","advanced-effect-highlights",a.highlights,-1.0..1.0,{adjust(a.copy(highlights=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Shadows","advanced-effect-shadows",a.shadows,-1.0..1.0,{adjust(a.copy(shadows=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Saturation","advanced-effect-saturation",a.saturation,-1.0..1.0,{adjust(a.copy(saturation=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Temperature","advanced-effect-temperature",a.temperature,-1.0..1.0,{adjust(a.copy(temperature=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Tint","advanced-effect-tint",a.tint,-1.0..1.0,{adjust(a.copy(tint=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Clarity","advanced-effect-clarity",a.clarity,-1.0..1.0,{adjust(a.copy(clarity=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvSlider(p,m,"Detail","advanced-effect-detail",a.detail,-1.0..1.0,{adjust(a.copy(detail=it))},format={"%+d".format((it*100).roundToInt())})
                    AdvButton(p,m,"Reset Adjustments","advanced-effect-reset-adjustments",{adjust(AdvancedImageAdjustments())},Modifier.fillMaxWidth(),StudioGlyph.Undo)
                }else if(tab=="ai"){
                    AdvSectionTitle(p,m,"Image tools · Offline")
                    AdvButton(p,m,"Restore (Learned Denoise)","advanced-effect-learned-restore",{operation="restore"},Modifier.fillMaxWidth(),StudioGlyph.Effects)
                    AdvText("Actual on-device learned denoising trained for illustration noise. No external AI service.",p,m,15,muted=true,maxLines=3)
                    AdvButton(p,m,"Upscale 2×","advanced-effect-upscale",{operation="upscale"},Modifier.fillMaxWidth(),StudioGlyph.Fit)
                    AdvText("Alpha-correct image resampling; this is not a generative detail model.",p,m,15,muted=true,maxLines=3)
                    AdvButton(p,m,"Remove selected pixels","advanced-effect-remove",{operation="remove"},Modifier.fillMaxWidth(),StudioGlyph.Eraser)
                    AdvText("Bounded local repair using actual selected pixels, not generative fill.",p,m,15,muted=true,maxLines=3)
                    AdvButton(p,m,"Crop source image","advanced-effect-crop",{operation="crop"},Modifier.fillMaxWidth(),StudioGlyph.Fit)
                }else{
                    AdvSectionTitle(p,m,if(tab=="filters")"Filters & Ordered Effects"else"Ordered Effects")
                    if(stack.effects.isEmpty())AdvText("No effects applied to this layer.",p,m,15,muted=true)
                    stack.effects.forEachIndexed{index,effect->
                        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                            AdvText(AdvancedImageCatalog.effect(effect.effectId)?.name.orEmpty(),p,m,18,Modifier.weight(1f),strong=true)
                            AdvIcon(p,m,StudioGlyph.Up,"Move effect earlier","advanced-effect-up-$index",{
                                val next=stack.effects.toMutableList();val item=next.removeAt(index);next.add(index-1,item);update(stack.copy(effects=next))
                            },enabled=index>0,px=33)
                            AdvIcon(p,m,StudioGlyph.Down,"Move effect later","advanced-effect-down-$index",{
                                val next=stack.effects.toMutableList();val item=next.removeAt(index);next.add(index+1,item);update(stack.copy(effects=next))
                            },enabled=index<stack.effects.lastIndex,px=33)
                            AdvIcon(p,m,StudioGlyph.Trash,"Remove effect","advanced-effect-remove-$index",{update(stack.copy(effects=stack.effects.filterIndexed{i,_->i!=index}))},px=33)
                        }
                        if(effect.effectId=="manga-screentone"){
                            val saved=effect.screenTone?:AdvancedScreenTone()
                            var tone by remember(doc.id,layer.id,index,effect){mutableStateOf(saved)}
                            var amount by remember(doc.id,layer.id,index,effect){mutableDoubleStateOf(effect.amount)}
                            val draft=effect.copy(amount=amount,screenTone=tone)
                            val changed=tone!=saved||amount!=effect.amount
                            fun withDraft():AdvancedEffectStack=stack.copy(effects=stack.effects.mapIndexed{i,e->if(i==index)draft else e})
                            // Preview the user's real layer stack; do not enqueue an undo or render a
                            // new document for each pixel of a slider drag.
                            var preview by remember(doc,index){mutableStateOf(doc)}
                            LaunchedEffect(doc,index,draft){kotlinx.coroutines.delay(110)
                                val replacement=layer.copy(advancedImageEffects=withDraft())
                                val frame=doc.activeFrame.copy(layers=doc.activeFrame.layers.map{if(it.id==layer.id)replacement else it})
                                preview=doc.copy(frames=doc.frames.map{if(it.id==frame.id)frame else it})
                            }
                            AdvSectionTitle(p,m,"Tone preview")
                            AdvancedArtworkThumb(p,m,preview,Modifier.fillMaxWidth().height(m.d(112,55f)),"advanced-tone-preview-$index",maxDimension=192)
                            AdvTabs(p,m,listOf("dots","lines","cross").map{AdvTab(it,geometryLabel(it))},tone.pattern,"advanced-tone-pattern-$index",{tone=tone.copy(pattern=it)},Modifier.fillMaxWidth())
                            AdvSlider(p,m,"Paper period","advanced-tone-period-$index",tone.period,2.0..96.0,{tone=tone.copy(period=it)},format={"%.1f px".format(java.util.Locale.ROOT,it)})
                            AdvSlider(p,m,"Angle","advanced-tone-angle-$index",tone.angle,-180.0..180.0,{tone=tone.copy(angle=it)},format={"%.1f°".format(java.util.Locale.ROOT,it)})
                            VectorColourField(p,m,"Ink","advanced-tone-ink-$index",tone.ink){tone=tone.copy(ink=it)}
                            VectorColourField(p,m,"Paper","advanced-tone-paper-$index",tone.paper){tone=tone.copy(paper=it)}
                            AdvToggle(p,m,"Preserve ink lines","advanced-tone-preserve-$index",tone.preserveInk){tone=tone.copy(preserveInk=it)}
                            AdvSlider(p,m,"Intensity","advanced-effect-strength-$index",amount,0.0..1.0,{amount=it})
                            Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvButton(p,m,"Apply tone","advanced-tone-apply-$index",{update(withDraft())},Modifier.weight(1f),StudioGlyph.Check,enabled=changed)
                                AdvButton(p,m,"Discard changes","advanced-tone-cancel-$index",{tone=saved;amount=effect.amount},Modifier.weight(1f),StudioGlyph.Undo,enabled=changed)
                            }
                        }else AdvSlider(p,m,"Intensity","advanced-effect-strength-$index",effect.amount,0.0..1.0,{value->update(stack.copy(effects=stack.effects.mapIndexed{i,e->if(i==index)e.copy(amount=value)else e}))})
                    }
                    AdvButton(p,m,"Add Effect","advanced-effect-add",{browsing=true},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                    AdvButton(p,m,"Remove All Effects","advanced-effect-clear",{s.perform{engine.setAdvancedImageEffects(null)}},Modifier.fillMaxWidth(),StudioGlyph.Trash,enabled=!stack.isIdentity)
                }
                AdvSectionTitle(p,m,"Layers")
                Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvIcon(p,m,StudioGlyph.Plus,"Add Layer","advanced-effect-layer-add",{s.perform{engine.addLayer()}})
                    AdvIcon(p,m,StudioGlyph.Duplicate,"Duplicate layer","advanced-effect-layer-duplicate",{s.perform{engine.duplicateLayer()}})
                    AdvIcon(p,m,StudioGlyph.Layers,"Manage layers","advanced-effect-layer-manage",{s.onPageChange(AdvancedDrawingPage.Layers)})
                }
                doc.activeFrame.layers.reversed().forEach{candidate->
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        AdvIcon(p,m,if(candidate.visible)StudioGlyph.Eye else StudioGlyph.EyeOff,"Toggle layer visibility","advanced-effect-layer-visibility-${candidate.id}",
                            {s.perform{engine.setLayer(candidate.id,visible=!candidate.visible)}},px=32)
                        AdvancedArtworkThumb(p,m,doc,Modifier.width(m.d(56,34f)).height(m.d(42,29f)),"advanced-effect-layer-thumb-${candidate.id}",layerId=candidate.id)
                        AdvButton(p,m,candidate.name,"advanced-effect-layer-${candidate.id}",{s.perform{engine.selectLayer(candidate.id)}},Modifier.weight(1f),chosen=candidate.id==doc.activeLayerId,compact=true)
                        AdvText("${(candidate.opacity*100).roundToInt()}%",p,m,14)
                    }
                }
                AdvLayerProperties(p,m,s)
            }
        }
        if(browsing)AdvDialog(p,m,"Effects Library","advanced-effect-picker",{browsing=false}){
            AdvField(p,m,search,{search=it.take(80)},"advanced-effect-search",Modifier.fillMaxWidth(),"Search effects")
            val results=AdvancedImageCatalog.effects.filter{(group=="all"||it.category==group)&&it.name.contains(search,ignoreCase=true)}
            if(results.isEmpty())AdvText("No matching real effects.",p,m,17,muted=true)
            results.forEach{effect->
                AdvButton(p,m,effect.name,"advanced-effect-choice-${effect.id}",{
                    addEffect(effect.id);browsing=false;search="";tab="effects"
                },Modifier.fillMaxWidth(),effectGroupGlyph(effect.category))
            }
        }
        operation?.let{id->AdvancedImageOperationDialog(p,m,s,id,{operation=null})}
    }
}
