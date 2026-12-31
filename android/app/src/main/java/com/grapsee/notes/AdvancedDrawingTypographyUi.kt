package com.grapsee.notes

import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

private val advancedTextFamilies get()=linkedMapOf("cormorant-garamond" to "Cormorant Garamond","fraunces" to "Fraunces","noto-serif-bengali" to "Noto Serif Bengali",
    "system-serif" to "Serif","system-sans" to "Sans","system-mono" to "Monospace").apply{
        if(AdvancedTextStyle(family="caveat").isValid())put("caveat","Caveat")
    }
private fun textWeightRange(family:String)=when(family){"cormorant-garamond"->300..700;"caveat"->400..700;else->100..900}
private fun actualTextWeight(family:String,weight:Int)=if(family=="caveat")if(weight>=550)700 else 400 else weight.coerceIn(textWeightRange(family))
private fun supportsTextItalic(family:String)=family!="caveat"||AdvancedTextStyle(family="caveat",weight=400,italic=true).isValid()
private fun withTextFamily(style:AdvancedTextStyle,id:String)=style.copy(family=id,weight=actualTextWeight(id,style.weight),
    italic=style.italic&&supportsTextItalic(id))
@Composable private fun NativeTypefaceSample(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,style:AdvancedTextStyle,modifier:Modifier=Modifier,value:String="Aa"){
    val context=LocalContext.current
    val face=remember(context.applicationContext,style.family,style.weight,style.italic){
        DrawingRaster.initialize(context.applicationContext)
        DrawingRaster.advancedTypeface(style.family,style.weight,style.italic)
    }
    if(face==null)AdvText("Font unavailable",p,m,14,modifier,muted=true,center=true)
    else Canvas(modifier.testTag("advanced-text-font-sample")){
        val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{typeface=face;color=p.gold.toArgb();textSize=size.height*.56f;if((style.family=="noto-serif-bengali"||style.family=="caveat")&&style.italic)textSkewX=-.22f;textAlign=Paint.Align.CENTER}
        val shown=style.rendered(value.replace('\n',' ').take(42));val measured=paint.measureText(shown)
        if(measured>size.width*.92f)paint.textSize*=size.width*.92f/measured
        drawContext.canvas.nativeCanvas.drawText(shown,size.width/2,size.height/2-(paint.ascent()+paint.descent())/2,paint)
    }
}
/** Paper Text must pick the real object under a tap, never move the old
 * selection or paint with the inherited brush. Calligraphy remains ink. */
internal fun preparePaperTypographyEntry(engine:DrawingEngine,calligraphy:Boolean=false):Boolean{
    val tool=if(calligraphy)"ink.calligraphy"else"select.rect"
    return engine.toolId==tool||engine.selectTool(tool)
}
@Composable internal fun AdvancedTypographyWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    var tab by rememberSaveable{mutableStateOf("text")};var action by rememberSaveable{mutableStateOf("add")}
    var selectedId by rememberSaveable{mutableStateOf<String?>(null)}
    var entry by rememberSaveable{mutableStateOf(false)};var fonts by rememberSaveable{mutableStateOf(false)}
    var pathMenu by rememberSaveable{mutableStateOf(false)};var gallery by rememberSaveable{mutableStateOf<String?>(null)}
    val doc=engine.document
    val selected=doc.activeLayer.objects.find{it.id==selectedId&&it.kind=="text"}
    var draft by remember{mutableStateOf(selected?.advancedText?:AdvancedTextStyle(fillColor=engine.brush.color))}
    var text by rememberSaveable{mutableStateOf(selected?.text.orEmpty())}
    var x by rememberSaveable{mutableDoubleStateOf((selected?.points?.firstOrNull()?.x?:.16)*doc.width)}
    var y by rememberSaveable{mutableDoubleStateOf((selected?.points?.firstOrNull()?.y?:.35)*doc.height)}
    LaunchedEffect(selectedId,selected?.advancedText,selected?.text){
        if(selected!=null){draft=selected.advancedText?:AdvancedTextStyle(fontSize=selected.size,fillColor=selected.color)
            text=selected.text;x=selected.points.first().x*doc.width;y=selected.points.first().y*doc.height}
        else if(selectedId!=null)selectedId=null
    }
    val paperLanding=paperNative&&LocalGrapseePaper.current
    var textReady by remember(engine,paperLanding){mutableStateOf(!paperLanding||engine.toolId==(if(tab=="calligraphy")"ink.calligraphy"else"select.rect"))}
    var textUnavailable by remember(engine,paperLanding){mutableStateOf(false)}
    LaunchedEffect(engine,paperLanding){
        if(paperLanding&&!textReady){
            val ready=preparePaperTypographyEntry(engine,tab=="calligraphy")
            textReady=ready;textUnavailable=!ready
            if(ready)onMutation()
        }
    }
    LaunchedEffect(engine.selection,doc.activeLayerId,paperLanding){
        if(paperLanding){
            val active=engine.selection.singleOrNull()
            val next=doc.activeLayer.objects.firstOrNull{it.id==active&&it.kind=="text"}?.id
            if(next==null&&selectedId!=null){text="";entry=false}
            selectedId=next
        }
    }
    val recentStyles=doc.activeFrame.layers.flatMap{l->l.objects.mapNotNull{it.advancedText}}.distinct().takeLast(3).reversed()
    val focus=LocalFocusManager.current;val ime=LocalSoftwareKeyboardController.current
    fun newText(value:String="",style:AdvancedTextStyle=draft){
        if(paperLanding){engine.clearSelection();onMutation()}
        selectedId=null;draft=style;text=value;x=doc.width*.16;y=doc.height*.35;entry=true
    }
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Typography,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        paperNative=paperNative,onFullControls=onFullControls,footer={p,m,s->AdvArtworkFooter(p,m,s,listOf(AdvTab("font","Font Library",StudioGlyph.Text),AdvTab("calligraphy","Calligraphy Set",StudioGlyph.Ink),
            AdvTab("effects","Text Effects",StudioGlyph.Effects),AdvTab("decorative","Decorative",StudioGlyph.Text),AdvTab("ornaments","Ornaments",StudioGlyph.Leaf),
            AdvTab("swashes","Letters & Swashes",StudioGlyph.Text),AdvTab("templates","Templates",StudioGlyph.Paper),AdvTab("typography","Typography",StudioGlyph.Text),
            AdvTab("presets","Presets",StudioGlyph.Settings)),onPick={id->when(id){"font"->fonts=true;"effects"->tab="effects";"typography"->tab="text"
                "calligraphy"->s.onPageChange(AdvancedDrawingPage.BrushLibrary);"presets"->s.onPageChange(AdvancedDrawingPage.Presets);else->gallery=id}})}
    ){p,m,s->
        fun update(style:AdvancedTextStyle){
            if(selected==null){draft=style;return}
            if(s.perform{engine.updateAdvancedText(selected.id,selected.text,GeometryPoint(selected.points.first().x*doc.width,selected.points.first().y*doc.height),style)})draft=style
        }
        fun place(){
            if(text.isBlank())return
            if(paperLanding&&selected!=null&&(engine.selection!=setOf(selected.id)||
                    engine.document.activeLayer.objects.none{it==selected})){
                s.report("The selected text changed. Select it again.")
                return
            }
            if(s.perform{if(selected==null)engine.insertAdvancedText(text,GeometryPoint(x,y),draft)
                else engine.updateAdvancedText(selected.id,text,GeometryPoint(x,y),draft)}){
                selectedId=engine.selection.singleOrNull()?:selected?.id;focus.clearFocus();ime?.hide();entry=false
            }
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("pencil","Pencil",StudioGlyph.Pencil),
            AdvTab("eraser","Eraser",StudioGlyph.Eraser),AdvTab("typography","Text",StudioGlyph.Text),AdvTab("calligraphy","Calligraphy",StudioGlyph.Ink),
            AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("fill","Fill",StudioGlyph.Fill),AdvTab("colour-studio","Colour",StudioGlyph.Colour),AdvTab("layers","Layer",StudioGlyph.Layers))
        if(paperNative&&LocalGrapseePaper.current){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            // The supplied Caveat label is shown only when the actual native
            // engine/model recognises it; never substitute a fake system font.
            val choices=buildList{
                if(AdvancedTextStyle(family="caveat").isValid())add("caveat" to "Caveat")
                addAll(advancedTextFamilies.toList())
            }.distinctBy{it.first}
            CompositionLocalProvider(LocalPaperTypographyInspector provides (tab!="calligraphy")){
            PaperAdvancedSplit(pp,regular,"typography",{id->when(id){
                "typography"->{if(s.chooseTool("select.rect"))tab="text"}
                "workspaces"->onFullControls()
                else->s.navigate(id)
            }},main={
                if(!textReady){
                    Box(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){
                        PaperText(if(textUnavailable)"Text tool unavailable"else"Selecting text tool…",pp,13f,color=pp.secondary)
                    }
                }else{
                val preview=remember(doc,selected?.id,draft,text,x,y,tab){
                    if(tab=="text"&&selected!=null&&text.isNotBlank()&&(draft!=selected.advancedText||text!=selected.text)){
                        runCatching{
                            DrawingEngine(doc).let{copy->if(copy.updateAdvancedText(selected.id,text,GeometryPoint(x,y),draft)){
                                copy.selectAdvancedObject(selected.id);copy
                            }else null}
                        }.getOrNull()
                    }else null
                }
                if(preview==null)PaperAdvancedLiveDrawing(pp,regular,s)
                else androidx.compose.foundation.layout.Box(Modifier.fillMaxSize().padding(horizontal=if(regular)25.dp else 9.dp,vertical=if(regular)18.dp else 9.dp).testTag("paper-typography-draft-preview")){
                    DrawingCanvas(preview,Modifier.fillMaxSize(),s.zoom,onChanged={},onZoomChanged=s.setZoom,navigationOnly=true,modelRevision=revision)
                }
                }
            },inspector={
                PaperAdvancedSegment(pp,listOf("text" to "Text","calligraphy" to "Calligraphy"),if(tab=="calligraphy")"calligraphy"else"text","advanced-text-tab"){
                    if(s.chooseTool(if(it=="calligraphy")"ink.calligraphy"else"select.rect"))tab=it
                }
                if(tab=="calligraphy"){
                    Spacer(Modifier.height(8.dp))
                    PaperAdvancedRange(pp,"Pen size",engine.brush.size,.5..512.0,"paper-calligraphy-size",display={"${it.roundToInt()} px"},logarithmic=true){s.perform{engine.setBrush(size=it)}}
                    PaperAdvancedRange(pp,"Ink opacity",engine.brush.opacity,0.0..1.0,"paper-calligraphy-opacity"){s.perform{engine.setBrush(opacity=it)}}
                    PaperAdvancedPrimary(pp,"Brush library","paper-calligraphy-brushes"){s.onPageChange(AdvancedDrawingPage.BrushLibrary)}
                }else{
                    BoxWithConstraints(Modifier.fillMaxWidth()){
                        val inline=regular&&maxWidth>=240.dp
                        Column(Modifier.fillMaxWidth()){
                            Spacer(Modifier.height(if(inline)2.dp else 8.dp))
                            PaperAdvancedChoice(pp,"Typeface",draft.family,choices,"advanced-text-family"){id->draft=withTextFamily(draft,id)}
                            val styleId=if(draft.weight>=600&&draft.italic)"bold-italic"else if(draft.weight>=600)"bold"else if(draft.italic)"italic"else"regular"
                            PaperAdvancedChoice(pp,"Style",styleId,(listOf("regular" to "Regular","bold" to "Bold")+if(supportsTextItalic(draft.family))listOf("italic" to "Italic","bold-italic" to "Bold italic")else emptyList()),"paper-text-style"){
                                draft=draft.copy(weight=if(it.startsWith("bold"))700 else 400,italic=it.contains("italic"))
                            }
                            PaperAdvancedRange(pp,"Size",draft.fontSize,.5..512.0,"advanced-text-font-size",display={"${it.roundToInt()} px"},logarithmic=true){draft=draft.copy(fontSize=it)}
                            val alignments=listOf(Triple("left","AlignLeft","Align left"),Triple("center","AlignCenter","Align center"),Triple("right","AlignRight","Align right"))
                            val editText={if(selected==null)newText()else{text=selected.text;entry=true}}
                            if(inline){
                                Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically){
                                    Row(Modifier.testTag("advanced-text-alignment")){
                                        alignments.forEach{(id,icon,label)->
                                            val active=draft.alignment==id
                                            Box(Modifier.size(48.dp).testTag("advanced-text-alignment-$id")
                                                .semantics{contentDescription=label;this.selected=active}.clickable(role=Role.Button){draft=draft.copy(alignment=id)},contentAlignment=Alignment.Center){
                                                Box(Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)).background(if(active)pp.tint else pp.fill)
                                                    .then(if(active)Modifier.border(1.dp,pp.action,RoundedCornerShape(9.dp))else Modifier),contentAlignment=Alignment.Center){
                                                    GrapseePaperIcon(icon,null,Modifier.size(19.dp),tint=if(active)pp.action else pp.text)
                                                }
                                            }
                                        }
                                    }
                                    PaperIconButton("Bold","Bold text",pp,Modifier.testTag("advanced-text-bold").semantics{this.selected=draft.weight>=600},
                                        tint=if(draft.weight>=600)pp.action else pp.text){draft=draft.copy(weight=if(draft.weight>=600)400 else 700)}
                                    PaperIconButton("Italic","Italic text",pp,Modifier.testTag("advanced-text-italic").semantics{this.selected=draft.italic},
                                        tint=if(draft.italic)pp.action else pp.text,enabled=supportsTextItalic(draft.family)){draft=draft.copy(italic=!draft.italic)}
                                }
                            }else{
                                PaperAdvancedIconChoices(pp,alignments,draft.alignment,"advanced-text-alignment"){draft=draft.copy(alignment=it)}
                                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                                    PaperIconButton("Bold","Bold text",pp,Modifier.testTag("advanced-text-bold"),tint=if(draft.weight>=600)pp.action else pp.text){
                                        draft=draft.copy(weight=if(draft.weight>=600)400 else 700)
                                    }
                                    PaperIconButton("Italic","Italic text",pp,Modifier.testTag("advanced-text-italic"),tint=if(draft.italic)pp.action else pp.text,enabled=supportsTextItalic(draft.family)){draft=draft.copy(italic=!draft.italic)}
                                    androidx.compose.material3.TextButton(onClick=editText,modifier=Modifier.weight(1f).heightIn(min=48.dp).testTag("advanced-text-edit")){
                                        PaperText(if(selected==null)"Add text"else"Edit text",pp,12.5f,color=pp.action,maxLines=2)
                                    }
                                }
                            }
                            PaperAdvancedPrimary(pp,"Apply text","paper-text-apply",!doc.activeLayer.locked){
                                if(text.isBlank()||selected==null){entry=true}else place()
                            }
                            if(inline)androidx.compose.material3.TextButton(onClick=editText,
                                modifier=Modifier.fillMaxWidth().heightIn(min=48.dp).testTag("advanced-text-edit")){
                                PaperText(if(selected==null)"Add text"else"Edit text",pp,12.5f,color=pp.action,maxLines=2)
                            }
                        }
                    }
                }
            })
            }
        }else Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"typography",{id->when(id){"calligraphy"->s.chooseTool("ink.calligraphy");"typography"->tab="text";else->s.navigate(id)}},
                Modifier.weight(.057f),tag="advanced-typography-rail")
            AdvPane(p,m,Modifier.weight(.165f),tag="advanced-typography-tools"){
                AdvSectionTitle(p,m,"Text & Calligraphy")
                listOf(Triple("add","Add Text",StudioGlyph.Text),Triple("calligraphy","Calligraphy Pen",StudioGlyph.Ink),
                    Triple("path","Text on Path",StudioGlyph.Vector),Triple("warp","Warp Text",StudioGlyph.Transform),Triple("effects","Text Effects",StudioGlyph.Effects),
                    Triple("typography","Typography",StudioGlyph.Text),Triple("guide","Lettering Guide",StudioGlyph.Guides)).forEach{(id,label,glyph)->
                    AdvCategoryRow(p,m,label,"advanced-text-action-$id",{action=id;when(id){"add"->newText();"calligraphy"->s.chooseTool("ink.calligraphy")
                        "path"->pathMenu=true;"warp"->tab="style";"effects"->tab="effects";"typography"->tab="text";"guide"->s.openSection(AdvancedDrawingPage.Guides,"grid")}},glyph,action==id)
                }
                AdvSectionTitle(p,m,"Recent Text Styles")
                if(recentStyles.isEmpty())AdvText("Your applied text styles appear here",p,m,15,muted=true,maxLines=3)
                else Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){recentStyles.forEachIndexed{index,style->
                    Box(Modifier.weight(1f).height(m.d(62,36f)).advPanel(p,m.radius).testTag("advanced-text-recent-$index").clickable{update(style)},contentAlignment=Alignment.Center){
                        NativeTypefaceSample(p,m,style,Modifier.fillMaxSize())
                    }
                }}
                AdvSectionTitle(p,m,"Current font")
                NativeTypefaceSample(p,m,draft,Modifier.fillMaxWidth().height(m.d(105,60f)))
                AdvButton(p,m,advancedTextFamilies[draft.family].orEmpty(),"advanced-text-font-library",{fonts=true},Modifier.fillMaxWidth(),StudioGlyph.Text)
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(.49f).fillMaxHeight())
            AdvPane(p,m,Modifier.weight(.288f),tag="advanced-text-inspector"){
                AdvTabs(p,m,listOf(AdvTab("text","Text",StudioGlyph.Text),AdvTab("style","Style",StudioGlyph.Ink),AdvTab("effects","Effects",StudioGlyph.Effects),
                    AdvTab("arrange","Arrange",StudioGlyph.Layers)),tab,"advanced-text-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                if(tab=="text"||tab=="style"){
                    AdvSectionTitle(p,m,"Text Properties")
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
                        AdvButton(p,m,advancedTextFamilies[draft.family].orEmpty(),"advanced-text-family",{fonts=true},Modifier.weight(1f),StudioGlyph.Chevron)
                        val pointsPerPixel=72.0/(doc.resolutionDpi?:300)
                        AdvNumber(p,m,draft.fontSize*pointsPerPixel,(.5*pointsPerPixel)..(512*pointsPerPixel),"Size","advanced-text-font-size",{update(draft.copy(fontSize=it/pointsPerPixel))},Modifier.weight(.42f),formatter={"%.1f pt".format(java.util.Locale.ROOT,it)})
                    }
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvButton(p,m,"B","advanced-text-bold",{update(draft.copy(weight=if(draft.weight>=600)400 else 700))},Modifier.weight(1f),chosen=draft.weight>=600,compact=true)
                        AdvButton(p,m,"I","advanced-text-italic",{update(draft.copy(italic=!draft.italic))},Modifier.weight(1f),chosen=draft.italic,enabled=supportsTextItalic(draft.family),compact=true)
                        AdvButton(p,m,"U","advanced-text-underline",{update(draft.copy(underline=!draft.underline))},Modifier.weight(1f),chosen=draft.underline,compact=true)
                        AdvButton(p,m,"S","advanced-text-strike",{update(draft.copy(strike=!draft.strike))},Modifier.weight(1f),chosen=draft.strike,compact=true)
                    }
                    AdvTabs(p,m,listOf("left","center","right").map{AdvTab(it,geometryLabel(it))},draft.alignment,"advanced-text-alignment",{update(draft.copy(alignment=it))},Modifier.fillMaxWidth())
                    if(draft.family=="caveat"){
                        AdvTabs(p,m,listOf(AdvTab("400","Regular"),AdvTab("700","Bold")),draft.weight.toString(),
                            "advanced-text-weight",{update(draft.copy(weight=it.toInt()))},Modifier.fillMaxWidth())
                    }else if(Build.VERSION.SDK_INT>=28||!draft.family.startsWith("system-")){
                        val weights=textWeightRange(draft.family)
                        AdvSlider(p,m,"Weight","advanced-text-weight",draft.weight.toDouble(),weights.first.toDouble()..weights.last.toDouble(),
                            {update(draft.copy(weight=(it/10).roundToInt()*10))},format={it.roundToInt().toString()})
                    }
                    AdvSlider(p,m,"Line Height","advanced-text-line-height",draft.lineHeight,.5..3.0,{update(draft.copy(lineHeight=it))},format={"%.2f".format(java.util.Locale.ROOT,it)})
                    AdvSlider(p,m,"Tracking","advanced-text-tracking",draft.tracking,-20.0..100.0,{update(draft.copy(tracking=it))},format={"%.1f px".format(java.util.Locale.ROOT,it)})
                    AdvTabs(p,m,listOf("original","upper","lower","title").map{AdvTab(it,geometryLabel(it))},draft.letterCase,"advanced-text-letter-case",
                        {update(draft.copy(letterCase=it))},Modifier.fillMaxWidth(),scrollable=true)
                    AdvSectionTitle(p,m,"Fill & Stroke")
                    VectorColourField(p,m,"Fill","advanced-text-fill-colour",draft.fillColor){update(draft.copy(fillColor=it))}
                    AdvSlider(p,m,"Fill opacity","advanced-text-fill-opacity",draft.fillOpacity,0.0..1.0,{update(draft.copy(fillOpacity=it))})
                    AdvToggle(p,m,"Stroke","advanced-text-stroke-enabled",draft.strokeColor!=null){update(draft.copy(strokeColor=if(it)draft.fillColor else null,strokeWidth=if(it)draft.strokeWidth.coerceAtLeast(1.0)else 0.0))}
                    draft.strokeColor?.let{value->VectorColourField(p,m,"Stroke","advanced-text-stroke-colour",value){update(draft.copy(strokeColor=it))}
                        AdvSlider(p,m,"Stroke Width","advanced-text-stroke-width",draft.strokeWidth,0.0..100.0,{update(draft.copy(strokeWidth=it))},format={"%.1f px".format(java.util.Locale.ROOT,it)})}
                    if(tab=="style"){
                        AdvSectionTitle(p,m,"Warp Text")
                        AdvTabs(p,m,listOf("none","arc","wave").map{AdvTab(it,geometryLabel(it))},draft.warp,"advanced-text-warp",{update(draft.copy(warp=it))},Modifier.fillMaxWidth())
                        if(draft.warp!="none")AdvSlider(p,m,"Warp amount","advanced-text-warp-amount",draft.warpAmount,-1.0..1.0,{update(draft.copy(warpAmount=it))})
                        AdvButton(p,m,"Text on Path","advanced-text-path",{pathMenu=true},Modifier.fillMaxWidth(),StudioGlyph.Vector,enabled=selected!=null)
                    }
                }
                if(tab=="text"||tab=="effects"){
                    AdvSectionTitle(p,m,"Text Effects")
                    AdvTabs(p,m,listOf("none","shadow","glow","outline","emboss","texture").map{AdvTab(it,geometryLabel(it),StudioGlyph.Effects)},draft.effect,
                        "advanced-text-effect",{update(draft.copy(effect=it,effectAmount=if(it=="none")0.0 else draft.effectAmount.coerceAtLeast(.3)))},Modifier.fillMaxWidth(),scrollable=true)
                    if(draft.effect!="none"){
                        VectorColourField(p,m,"Effect colour","advanced-text-effect-colour",draft.effectColor){update(draft.copy(effectColor=it))}
                        AdvSlider(p,m,"Effect Amount","advanced-text-effect-amount",draft.effectAmount,0.0..1.0,{update(draft.copy(effectAmount=it))})
                    }
                }
                if(tab=="arrange"){
                    AdvSectionTitle(p,m,"Position & Arrangement")
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,x,0.0..doc.width.toDouble(),"X","advanced-text-position-x",{x=it},Modifier.weight(1f))
                        AdvNumber(p,m,y,0.0..doc.height.toDouble(),"Y","advanced-text-position-y",{y=it},Modifier.weight(1f))
                    }
                    AdvButton(p,m,"Apply position","advanced-text-position-apply",{selected?.let{o->s.perform{engine.updateAdvancedText(o.id,o.text,GeometryPoint(x,y),draft)}}},
                        Modifier.fillMaxWidth(),StudioGlyph.Check,enabled=selected!=null)
                    AdvButton(p,m,"Transform text","advanced-text-transform",{selected?.let{if(s.perform{engine.selectAdvancedObject(it.id)})s.onPageChange(AdvancedDrawingPage.Transform)}},
                        Modifier.fillMaxWidth(),StudioGlyph.Transform,enabled=selected!=null)
                }
                AdvSectionTitle(p,m,"Layers")
                val texts=doc.activeFrame.layers.flatMap{l->l.objects.filter{it.kind=="text"}.map{l to it}}
                if(texts.isEmpty())AdvText("No text on this drawing yet.",p,m,15,muted=true)
                texts.forEach{(layer,obj)->Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvIcon(p,m,if(obj.objectVisible==false)StudioGlyph.EyeOff else StudioGlyph.Eye,"Toggle text visibility","advanced-text-visible-${obj.id}",{
                        if(s.perform{engine.selectLayer(layer.id)})s.perform{engine.setAdvancedObjectVisibility(obj.id,obj.objectVisible==false)}
                    },enabled=!layer.locked,px=31)
                    AdvButton(p,m,obj.text.take(60),"advanced-text-object-${obj.id}",{
                        if(s.perform{engine.selectLayer(layer.id)}&&s.perform{engine.selectAdvancedObject(obj.id)})selectedId=obj.id
                    },Modifier.weight(1f),StudioGlyph.Text,obj.id==selectedId)
                }}
                AdvButton(p,m,if(selected==null)"Add Text"else"Edit text","advanced-text-edit",{if(selected==null)newText()else{text=selected.text;entry=true}},
                    Modifier.fillMaxWidth(),StudioGlyph.Edit,true)
            }
        }
        if(entry)AdvDialog(p,m,if(selected==null)"Add text to your drawing"else"Edit drawing text","advanced-text-entry",{entry=false}){
            BasicTextField(text,{text=it.takeCompleteGraphemes(2000)},Modifier.fillMaxWidth().heightIn(min=m.d(132,85f)).advPanel(p,m.radius).padding(m.gap).testTag("advanced-text-input"),
                textStyle=TextStyle(color=p.ink,fontFamily=FontFamily.Serif,fontSize=m.f(26)),cursorBrush=SolidColor(p.gold),minLines=3,maxLines=10)
            NativeTypefaceSample(p,m,draft,Modifier.fillMaxWidth().height(m.d(75,44f)),text.take(32).ifBlank{"Aa"})
            AdvButton(p,m,"Place text","advanced-text-place",::place,Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=text.isNotBlank())
        }
        if(fonts)AdvDialog(p,m,"Font Library","advanced-text-font-picker",{fonts=false}){
            advancedTextFamilies.forEach{(id,label)->Row(Modifier.fillMaxWidth().advPanel(p,m.radius,id==draft.family).padding(m.gap).testTag("advanced-text-font-$id")
                .clickable{update(withTextFamily(draft,id));fonts=false},verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.spacedBy(m.gap)){
                NativeTypefaceSample(p,m,withTextFamily(draft,id),Modifier.width(m.d(106,56f)).height(m.d(65,37f)))
                AdvText(label,p,m,21,Modifier.weight(1f))
            }}
        }
        if(pathMenu)AdvDialog(p,m,"Text on Path","advanced-text-path-picker",{pathMenu=false}){
            val o=selected
            if(o==null||o.advancedText==null){AdvText("Place advanced text first, then select a real editable vector path.",p,m,17,muted=true,maxLines=3)}
            else{
                val paths=doc.activeLayer.objects.filter{it.id!=o.id&&engine.advancedVectorRegion(it.id)!=null}
                paths.forEachIndexed{index,path->AdvButton(p,m,path.advancedVectorStyle?.shapeLabel?:"Path ${index+1}","advanced-text-path-${path.id}",{
                    if(s.perform{engine.setAdvancedTextPath(o.id,path.id)})pathMenu=false
                },Modifier.fillMaxWidth(),StudioGlyph.Vector)}
                AdvButton(p,m,"Remove path","advanced-text-path-clear",{if(s.perform{engine.setAdvancedTextPath(o.id,null)})pathMenu=false},Modifier.fillMaxWidth(),StudioGlyph.Close)
                if(paths.isEmpty())AdvButton(p,m,"Draw an editable path","advanced-text-draw-path",{pathMenu=false;s.onPageChange(AdvancedDrawingPage.VectorPaths)},Modifier.fillMaxWidth(),StudioGlyph.Vector)
            }
        }
        gallery?.let{kind->AdvDialog(p,m,geometryLabel(kind),"advanced-text-gallery-$kind",{gallery=null}){
            val choices=when(kind){"ornaments"->listOf("✦","❧","❦","✿");"swashes"->listOf("A","G","S","T");"templates"->listOf("Title","Subtitle","Chapter One","Journal");else->listOf("Aa","Chapter","✦ Title ✦")}
            choices.forEachIndexed{index,value->AdvButton(p,m,value,"advanced-text-gallery-item-$index",{
                gallery=null;newText(value,draft.copy(family="cormorant-garamond",italic=kind!="templates",fontSize=if(kind=="templates")72.0 else draft.fontSize))
            },Modifier.fillMaxWidth(),StudioGlyph.Text)}
        }}
    }
}
