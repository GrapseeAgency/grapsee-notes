package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.Paint
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

@Composable internal fun PaperDimensionRulers(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedCanvasSession,
    modifier:Modifier=Modifier){
    val doc=s.document
    Column(modifier.advPanel(p,m.radius).padding(m.d(8,4f))){
        Row(Modifier.fillMaxWidth()){
            Spacer(Modifier.width(m.d(49,30f)))
            Canvas(Modifier.weight(1f).height(m.d(40,26f)).testTag("advanced-paper-width-ruler")){
                val lineY=size.height*.92f;drawLine(p.edge,Offset(0f,lineY),Offset(size.width,lineY),1.dp.toPx())
                val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=p.ink.toArgb();textSize=m.f(15,9f).toPx();textAlign=Paint.Align.CENTER}
                for(i in 0..40){val x=i/40f*size.width;val major=i%5==0
                    drawLine(p.gold,Offset(x,if(major)lineY*.55f else lineY*.75f),Offset(x,lineY),1.dp.toPx())
                    if(major)drawContext.canvas.nativeCanvas.drawText((doc.width*i/40.0).roundToInt().toString(),x.coerceIn(16f,(size.width-16f).coerceAtLeast(16f)),lineY*.42f,paint)
                }
            }
        }
        Row(Modifier.weight(1f).fillMaxWidth()){
            Canvas(Modifier.width(m.d(49,30f)).fillMaxHeight().testTag("advanced-paper-height-ruler")){
                val lineX=size.width*.91f;drawLine(p.edge,Offset(lineX,0f),Offset(lineX,size.height),1.dp.toPx())
                val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=p.ink.toArgb();textSize=m.f(13,8f).toPx();textAlign=Paint.Align.RIGHT}
                for(i in 0..40){val y=i/40f*size.height;val major=i%5==0
                    drawLine(p.gold,Offset(if(major)lineX*.65f else lineX*.8f,y),Offset(lineX,y),1.dp.toPx())
                    if(major)drawContext.canvas.nativeCanvas.drawText((doc.height*i/40.0).roundToInt().toString(),lineX*.59f,(y+paint.textSize*.35f).coerceIn(paint.textSize,size.height.coerceAtLeast(paint.textSize)),paint)
                }
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(1f).fillMaxHeight())
        }
    }
}
@Composable internal fun AdvancedPaperSurfaceSwatch(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,surface:AdvancedPaperSurface,
    selected:Boolean,onPick:()->Unit,modifier:Modifier=Modifier){
    val bitmap by produceState<Bitmap?>(null,surface){value=withContext(Dispatchers.Default){DrawingRaster.advancedPaperTile(surface.id,surface.defaultHex)}}
    Column(modifier.testTag("advanced-paper-surface-${surface.id}").semantics{this.selected=selected}.clickable(onClick=onPick),
        horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(m.d(4,2f))){
        Box(Modifier.fillMaxWidth().aspectRatio(1f).advPanel(p,m.d(12,6f),selected).padding(m.d(5,3f))){
            bitmap?.let{Image(it.asImageBitmap(),surface.title,Modifier.fillMaxSize().clip(RoundedCornerShape(m.d(8,4f))),contentScale=ContentScale.Crop)}
                ?:Box(Modifier.fillMaxSize().clip(RoundedCornerShape(m.d(8,4f))).background(Color(android.graphics.Color.parseColor(surface.defaultHex))))
        }
        AdvText(surface.title,p,m,15,chosen=selected,center=true,maxLines=2)
    }
}
@Composable internal fun AdvancedPaperWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier){
    var tab by rememberSaveable{mutableStateOf("canvas")}
    var presetPicker by rememberSaveable{mutableStateOf(false)}
    var dpiPicker by rememberSaveable{mutableStateOf(false)}
    var pendingPreset by rememberSaveable{mutableStateOf<String?>(null)}
    var linked by rememberSaveable{mutableStateOf(false)}
    val doc=engine.document;val dpi=doc.resolutionDpi?:300
    var width by remember(doc.width,doc.height){mutableDoubleStateOf(doc.width.toDouble())}
    var height by remember(doc.width,doc.height){mutableDoubleStateOf(doc.height.toDouble())}
    var resolution by remember(dpi){mutableDoubleStateOf(dpi.toDouble())}
    var colour by remember(doc.background){mutableStateOf(doc.background)}
    val preset=AdvancedPaperPresets.ids.firstOrNull{it!="custom"&&AdvancedPaperPresets.fromId(it,dpi)?.let{d->d.width==doc.width&&d.height==doc.height}==true}?:"custom"
    val labels=linkedMapOf("custom" to "Custom","a4" to "A4 (297 × 210 mm)","a3" to "A3 (420 × 297 mm)","square" to "Square (1:1)","16:9" to "16:9 (1920×1080)","4:3" to "4:3 (1600×1200)")
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.CanvasPaper,revision,onMutation,onPageChange,onClose,onPortraitTool,onSave,modifier,
        footer={p,m,s->AdvArtworkFooter(p,m,s,listOf(AdvTab("presets","Presets",StudioGlyph.Paper),AdvTab("brushes","Brushes",StudioGlyph.Brush),
            AdvTab("materials","Materials",StudioGlyph.Layers),AdvTab("textures","Textures",StudioGlyph.Texture),
            AdvTab("colour-studio","Colours",StudioGlyph.Colour),AdvTab("patterns","Patterns",StudioGlyph.Grid),AdvTab("stamps","Stamps",StudioGlyph.Stamp),
            AdvTab("favorites","Favourites",StudioGlyph.Star),AdvTab("recent","Recent",StudioGlyph.Clock),AdvTab("library","My Library",StudioGlyph.Layers)),
            selected="presets",includeArtwork=false,onPick={id->when(id){"presets"->presetPicker=true;"textures"->s.openSection(AdvancedDrawingPage.Materials,"textures")
                "patterns"->s.openSection(AdvancedDrawingPage.Materials,"patterns");"stamps"->s.openSection(AdvancedDrawingPage.Materials,"stamps")
                "favorites","recent","library"->s.onPageChange(AdvancedDrawingPage.BrushLibrary);else->s.navigate(id)}})}
    ){p,m,s->
        fun selectPreset(id:String){
            if(id=="custom"){tab="canvas";presetPicker=false;return}
            val d=AdvancedPaperPresets.fromId(id,dpi)
            if(d==null){pendingPreset=id;presetPicker=false;return}
            if(s.perform{engine.setAdvancedPaperPreset(id,dpi)})presetPicker=false
        }
        fun commitDimensions(){
            if(s.perform{engine.setAdvancedPaperDimensions(width.roundToInt(),height.roundToInt(),resolution.roundToInt())})s.report("Canvas dimensions applied to the actual drawing.")
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("pen","Ink",StudioGlyph.Ink),
            AdvTab("pencil","Pencil",StudioGlyph.Pencil),AdvTab("eraser","Eraser",StudioGlyph.Eraser),AdvTab("blend","Blend",StudioGlyph.Blend),
            AdvTab("fill","Fill",StudioGlyph.Fill),AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),
            AdvTab("import-export","Import",StudioGlyph.Import),AdvTab("materials","Materials",StudioGlyph.Layers))
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"brush",s::navigate,Modifier.weight(.057f),tag="advanced-paper-rail")
            Column(Modifier.weight(.527f).fillMaxHeight().advPanel(p,m.radius).padding(m.gap),verticalArrangement=Arrangement.spacedBy(m.gap)){
                PaperDimensionRulers(p,m,s,Modifier.weight(1f).fillMaxWidth())
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvButton(p,m,"Canvas Presets","advanced-paper-presets",{presetPicker=true},glyph=StudioGlyph.Up)
                    labels.forEach{(id,label)->AdvButton(p,m,label,"advanced-paper-preset-$id",{selectPreset(id)},glyph=StudioGlyph.Paper,chosen=id==preset,px=72,compact=true)}
                }
            }
            AdvPane(p,m,Modifier.weight(.25f),tag="advanced-paper-inspector"){
                AdvTabs(p,m,listOf(AdvTab("canvas","Canvas",StudioGlyph.Paper),AdvTab("paper","Paper",StudioGlyph.Texture),
                    AdvTab("background","Background",StudioGlyph.Colour),AdvTab("advanced","Advanced",StudioGlyph.Settings)),
                    tab,"advanced-paper-tab",{tab=it},Modifier.fillMaxWidth(),scrollable=true)
                if(tab=="canvas"||tab=="advanced"){
                    AdvSectionTitle(p,m,"Canvas Settings")
                    AdvLabelRow(p,m,"Size"){AdvButton(p,m,labels[preset]?:preset,"advanced-paper-size",{presetPicker=true},Modifier.weight(1f),StudioGlyph.Chevron)}
                    AdvToggle(p,m,"Link dimensions","advanced-paper-link",linked){linked=it}
                    Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        AdvNumber(p,m,width,64.0..4096.0,"W","advanced-paper-width",{v->if(linked&&width>0)height=(height*v/width).coerceIn(64.0,4096.0);width=v},Modifier.weight(1f),formatter={"${it.roundToInt()} px"})
                        AdvNumber(p,m,height,64.0..4096.0,"H","advanced-paper-height",{v->if(linked&&height>0)width=(width*v/height).coerceIn(64.0,4096.0);height=v},Modifier.weight(1f),formatter={"${it.roundToInt()} px"})
                    }
                    AdvLabelRow(p,m,"Resolution"){AdvButton(p,m,"${resolution.roundToInt()} DPI","advanced-paper-resolution",{dpiPicker=true},Modifier.weight(1f),StudioGlyph.Chevron)}
                    AdvLabelRow(p,m,"Colour Mode"){AdvText("RGB (sRGB)",p,m,16,Modifier.weight(1f))}
                    AdvToggle(p,m,"Transparent Background","advanced-paper-transparent",doc.transparentPaper==true){v->s.perform{engine.setTransparentPaper(v)}}
                    AdvButton(p,m,"Apply canvas size & resolution","advanced-paper-apply",::commitDimensions,Modifier.fillMaxWidth(),StudioGlyph.Check,true,
                        enabled=AdvancedPaperPresets.valid(width.roundToInt(),height.roundToInt())&&resolution.roundToInt() in 36..1200)
                    AdvText("Actual extent: ${doc.width} × ${doc.height} px · $dpi DPI",p,m,15,muted=true,maxLines=2)
                }
                if(tab=="paper"||tab=="canvas"){
                    AdvSectionTitle(p,m,"Paper & Surface")
                    AdvancedPaperSurface.entries.chunked(4).forEach{row->Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.d(8,4f))){
                        row.forEach{surface->AdvancedPaperSurfaceSwatch(p,m,surface,doc.advancedPaperSurface==surface.id,
                            {s.perform{engine.setAdvancedPaperSurface(surface.id,true)}},Modifier.weight(1f))}
                    }}
                    AdvButton(p,m,"Use original paper texture","advanced-paper-original-surface",{s.perform{engine.setAdvancedPaperSurface(null,false)}},Modifier.fillMaxWidth(),StudioGlyph.Paper)
                }
                if(tab=="background"||tab=="advanced"){
                    AdvSectionTitle(p,m,"Background")
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        Box(Modifier.size(m.d(42,28f)).advPanel(p,m.radius).padding(2.dp).background(Color(android.graphics.Color.parseColor(doc.background))))
                        AdvField(p,m,colour,{colour=it.take(7)},"advanced-paper-background-hex",Modifier.weight(1f),"#RRGGBB",onCommit={AdvancedColourMath.canonical(colour)?.let{v->s.perform{engine.setBackground(v)}}})
                        AdvIcon(p,m,StudioGlyph.Check,"Apply background colour","advanced-paper-background-apply",{
                            val canonical=AdvancedColourMath.canonical(colour);if(canonical!=null)s.perform{engine.setBackground(canonical)}else s.report("Enter a valid #RRGGBB colour.")
                        })
                    }
                    AdvToggle(p,m,"Transparent background","advanced-paper-background-transparent",doc.transparentPaper==true){s.perform{engine.setTransparentPaper(it)}}
                    AdvButton(p,m,"Open Colour Studio","advanced-paper-colour-studio",{s.onPageChange(AdvancedDrawingPage.ColourStudio)},Modifier.fillMaxWidth(),StudioGlyph.Colour)
                }
                if(tab=="advanced")AdvText("Paper is stored in RGB with actual print-resolution metadata. Size is bounded to 4,096 pixels per side. Custom dimensions preserve your document content.",p,m,17,muted=true,maxLines=6)
            }
            AdvPane(p,m,Modifier.weight(.16f),scroll=false,tag="advanced-paper-layers"){
                Row(verticalAlignment=Alignment.CenterVertically){
                    AdvText("Layers (${doc.activeFrame.layers.size})",p,m,24,Modifier.weight(1f),strong=true)
                    AdvIcon(p,m,StudioGlyph.Plus,"Add Layer","advanced-paper-layer-add",{s.perform{engine.addLayer()}})
                }
                AdvLayerRows(p,m,s,Modifier.weight(1f).fillMaxWidth(),tag="advanced-paper-real-layers",onFolderSelect={s.onPageChange(AdvancedDrawingPage.Layers)})
                AdvButton(p,m,"All Layers","advanced-paper-all-layers",{s.onPageChange(AdvancedDrawingPage.Layers)},Modifier.fillMaxWidth(),StudioGlyph.Layers)
            }
        }
        if(presetPicker)AdvDialog(p,m,"Canvas Presets","advanced-paper-preset-picker",{presetPicker=false}){
            labels.forEach{(id,label)->AdvButton(p,m,label,"advanced-paper-pick-$id",{selectPreset(id)},Modifier.fillMaxWidth(),StudioGlyph.Paper,chosen=preset==id)}
        }
        if(dpiPicker)AdvDialog(p,m,"Resolution","advanced-paper-resolution-picker",{dpiPicker=false}){
            listOf(72,96,150,200,240,300,600,1200).forEach{value->AdvButton(p,m,"$value DPI","advanced-paper-dpi-$value",{
                resolution=value.toDouble();dpiPicker=false
            },Modifier.fillMaxWidth(),StudioGlyph.Paper,chosen=resolution.roundToInt()==value)}
            AdvNumber(p,m,resolution,36.0..1200.0,"Custom DPI","advanced-paper-dpi-custom",{resolution=it},Modifier.fillMaxWidth())
            AdvButton(p,m,"Use resolution","advanced-paper-dpi-use",{dpiPicker=false},Modifier.fillMaxWidth(),StudioGlyph.Check,true)
        }
        pendingPreset?.let{id->AdvDialog(p,m,"Canvas preset needs a lower print density","advanced-paper-density-limit",{pendingPreset=null}){
            AdvText("${labels[id]} at $dpi DPI exceeds the supported 4096-pixel limit. Choose an actual supported print density below.",p,m,18,maxLines=4)
            listOf(72,96,150,200,240,300).filter{AdvancedPaperPresets.fromId(id,it)!=null}.forEach{value->
                val d=AdvancedPaperPresets.fromId(id,value)!!
                AdvButton(p,m,"$value DPI · ${d.width} × ${d.height} px","advanced-paper-preset-dpi-$value",{
                    if(s.perform{engine.setAdvancedPaperPreset(id,value)})pendingPreset=null
                },Modifier.fillMaxWidth(),StudioGlyph.Check)
            }
        }}
    }
}
