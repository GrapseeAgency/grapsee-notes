package com.grapsee.notes

import org.json.JSONArray
import org.json.JSONObject
import java.util.Base64
import java.util.UUID
import java.nio.CharBuffer
import java.nio.charset.StandardCharsets
import kotlin.math.*

private fun drawingId(): String = UUID.randomUUID().toString()
private fun validDrawingId(id: String): Boolean = try { UUID.fromString(id).toString() == id } catch (_: IllegalArgumentException) { false }
private val drawingColorPattern=Regex("#[0-9A-Fa-f]{6}")
private fun validDrawingColor(c: String) = c.matches(drawingColorPattern)
internal val drawingLayerEffects=setOf("none","grayscale","sepia","brightness","contrast","autoTone","learned-denoise")
private fun validRasterMask(value:String):Boolean = value.startsWith("iVBORw0KGgo") && DrawingObject.validImage(value)
private fun validNumber(v: Double, lo: Double, hi: Double) = v.isFinite() && v in lo..hi

data class DrawingPoint(val x: Double, val y: Double, val pressure: Double = 1.0, val tilt: Double = 0.0,val elapsedMs:Double?=null) {
    fun isValid() = validNumber(x, 0.0, 1.0) && validNumber(y, 0.0, 1.0) &&
        validNumber(pressure, 0.0, 1.0) && validNumber(tilt, 0.0, 1.0) && (elapsedMs==null||validNumber(elapsedMs,0.0,3600000.0))
}
data class DrawingGuide(val kind: String = "none", val spacing: Double = .08, val snap: Boolean = false) {
    fun isValid() = kind in listOf("none","grid","ruler","perspective","isometric") &&
        validNumber(spacing, .01, .5)
}
data class DrawingBrushPreset(
    val id: String = drawingId(), val name: String = "Graphite", val toolId: String = "pencil.graphite",
    val color: String = "#748530", val size: Double = 12.0, val opacity: Double = 1.0,
    val smoothing: Double = .75, val pressure: Boolean = true, val tilt: Boolean = true,
    val advancedBrush:AdvancedBrushSettings?=null
) {
    fun isValid() = validDrawingId(id) && name.length in 1..120 && (toolId=="diagram.note"||DrawingCatalog.find(toolId)?.kind in
        setOf("stroke","erase","blend","shape","path","stamp","fill","gradient")) &&
        validDrawingColor(color) && validNumber(size,.5,512.0) && validNumber(opacity,0.0,1.0) &&
        validNumber(smoothing,0.0,1.0) && (advancedBrush==null||(DrawingCatalog.find(toolId)?.kind=="stroke"&&advancedBrush.isValid()))
}
data class DrawingObject(
    val id: String = drawingId(), val kind: String = "stroke", val toolId: String = "pencil.graphite",
    val points: List<DrawingPoint> = emptyList(), val color: String = "#D8D4B5",
    val size: Double = 12.0, val opacity: Double = 1.0, val smoothing: Double = .75,
    val shape: String = "", val text: String = "", val fontStyle: String = "serif",
    val imageBase64: String? = null, val rotation: Double = 0.0, val scaleX: Double = 1.0, val scaleY: Double = 1.0,
    val secondaryColor: String = "#FFFFFF", val effect: String = "none",
    val skewX:Double=0.0, val skewY:Double=0.0,val advancedBrush:AdvancedBrushSettings?=null,
    val alphaLocked:Boolean?=null,val liftOrigin:List<DrawingPoint>?=null,
    val vectorRegion:GeometryRegion?=null,val advancedVectorStyle:AdvancedVectorStyle?=null,val objectVisible:Boolean?=null,val advancedAffine:AdvancedAffine?=null,
    val advancedText:AdvancedTextStyle?=null,val advancedTextPath:GeometryRegion?=null,val advancedAssetName:String?=null,val advancedAssetKind:String?=null,val advancedTextPathObjectId:String?=null,val sourceStrokeId:String?=null
) {
    private val imageIntegrity: Boolean by lazy { imageBase64?.let(::validImage) ?: false }
    fun isValid(): Boolean {
        if (!validDrawingId(id) || kind !in setOf("stroke","erase","blend","shape","path","text","image","stamp","fill","gradient") ||
            DrawingCatalog.find(toolId) == null || points.isEmpty() || points.size > 20000 || points.any { !it.isValid() } ||
            !validDrawingColor(color) || !validDrawingColor(secondaryColor) ||
            !validNumber(size,.5,512.0) || !validNumber(opacity,0.0,1.0) || !validNumber(smoothing,0.0,1.0) ||
            !validNumber(rotation,-3600.0,3600.0) || !validNumber(scaleX,-16.0,16.0) || !validNumber(scaleY,-16.0,16.0) ||
            abs(scaleX) < .01 || abs(scaleY) < .01 || fontStyle !in setOf("serif","sans","bold","italic","curve","mono") ||
            !validNumber(skewX,-1.0,1.0) || !validNumber(skewY,-1.0,1.0) || abs(1-skewX*skewY)<.02 || effect !in setOf("none","grayscale","sepia","brightness") || text.length > 10000) return false
        if(sourceStrokeId!=null&&(kind!="stroke"||!validDrawingId(sourceStrokeId)))return false
        if(advancedBrush!=null&&(kind!="stroke"||!advancedBrush.isValid()))return false
        if((vectorRegion==null)!=(advancedVectorStyle==null)||vectorRegion!=null&&(kind!="path"||shape!="advanced-vector"||!vectorRegion.isValid(true)||advancedVectorStyle?.isValid()!=true)||advancedAffine?.isValid()==false)return false
        if(advancedText!=null&&(kind!="text"||!advancedText.isValid()||text.length>2000)||advancedTextPath!=null&&(advancedText==null||!advancedTextPath.isValid(true)||advancedTextPath.contours.size!=1))return false
        if(advancedTextPathObjectId!=null&&(!validDrawingId(advancedTextPathObjectId)||advancedTextPath==null))return false
        if(advancedAssetName!=null&&(advancedAssetName.isBlank()||advancedAssetName.length>180)||advancedAssetKind!=null&&advancedAssetKind !in setOf("png","jpeg","webp","heic","svg","psd","pdf","camera","scan","clipboard","project","3d-render"))return false
        if(liftOrigin!=null&&(kind!="image"||shape!="region-lift"||liftOrigin.size!=2||liftOrigin.any{!it.isValid()}))return false
        if (kind == "image") {
            if (points.size != 2 || points[0].x >= points[1].x || points[0].y >= points[1].y ||
                imageBase64 == null || !imageIntegrity) return false
        } else if (imageBase64 != null) return false
        val geometry = setOf("line","rectangle","ellipse","triangle","polygon","arrow")
        if (kind == "shape" && (points.size != 2 || shape !in geometry)) return false
        if (kind == "fill" && shape != "canvas" && (points.size != 2 || shape !in geometry)) return false
        if (kind == "gradient" && points.size != 2) return false
        if (kind == "path" && shape=="svg-fill" && points.size<3) return false
        if (kind == "stamp" && shape !in setOf("leaf","flower","star","dots","sticker","pattern")) return false
        if (kind == "text" && text.isBlank()) return false
        return true
    }
    companion object {
        internal fun validImage(value: String): Boolean {
            if (value.length !in 8..(3 * 1024 * 1024)) return false
            val b = try { Base64.getDecoder().decode(value) } catch (_: IllegalArgumentException) { return false }
            if (b.size !in 24..(2*1024*1024)) return false
            fun at(i:Int) = b[i].toInt() and 255
            fun int32(i:Int) = (at(i).toLong() shl 24) or (at(i+1).toLong() shl 16) or (at(i+2).toLong() shl 8) or at(i+3).toLong()
            if ((0..7).map(::at) == listOf(137,80,78,71,13,10,26,10)) {
                if ((12..15).map(::at) != listOf(73,72,68,82)) return false
                if(int32(16) !in 1..4096 || int32(20) !in 1..4096 || int32(8)!=13L)return false
                var pos=8;var data=false;var ended=false
                while(pos+12<=b.size){
                    val len=int32(pos);if(len>Int.MAX_VALUE || pos.toLong()+12+len>b.size)return false
                    val n=len.toInt();val type=String(b,pos+4,4,Charsets.US_ASCII)
                    val crc=java.util.zip.CRC32().apply{update(b,pos+4,n+4)}
                    if(crc.value!=int32(pos+n+8))return false
                    if(type=="IDAT"&&n>0)data=true
                    if(type=="IEND"){ended=n==0 && pos+12==b.size;break};pos+=12+n
                }
                return data&&ended
            }
            if (at(0)!=255 || at(1)!=216 || at(b.lastIndex-1)!=255 || at(b.lastIndex)!=217) return false
            // JPEG SOF dimensions are checked before native bitmap decoding.
            var p=2
            while (p+4 < b.size) {
                if (at(p++) != 255) return false
                while (p < b.size && at(p)==255) p++
                if (p>=b.size) return false
                val marker=at(p++)
                if (marker==0xD9 || marker==0xDA) return false
                if (marker in 0xD0..0xD7 || marker==0x01) continue
                if (p+2>b.size) return false
                val len=at(p)*256+at(p+1)
                if (len<2 || p+len>b.size) return false
                if (marker in setOf(0xC0,0xC1,0xC2,0xC3,0xC5,0xC6,0xC7,0xC9,0xCA,0xCB,0xCD,0xCE,0xCF) && len>=8) {
                    val h=at(p+3)*256+at(p+4); val w=at(p+5)*256+at(p+6)
                    return w in 1..4096 && h in 1..4096
                }
                p+=len
            }
            return false
        }
    }
}
data class DrawingLayer(
    val id: String = drawingId(), val name: String = "Layer 1", val visible: Boolean = true,
    val locked: Boolean = false, val opacity: Double = 1.0, val blendMode: String = "normal",
    val objects: List<DrawingObject> = emptyList(), val group:String="", val mask:List<DrawingPoint> = emptyList(),
    val rasterMaskBase64:String?=null, val effect:String?=null,val effectAmount:Double?=null,
    val folderId:String?=null,val clippingMask:Boolean?=null,val alphaLock:Boolean?=null,
    val advancedDiagramGraph:GeometryDiagramGraph?=null,val advancedDiagramStyle:AdvancedDiagramStyle?=null,val advancedMaterial:AdvancedMaterialOverlay?=null,val advancedImageEffects:AdvancedEffectStack?=null,val psdMaskExtent:DrawingPsdMaskExtent?=null
) {
    private val rasterMaskValid by lazy { rasterMaskBase64?.let(::validRasterMask) ?: true }
    fun isValid() = validDrawingId(id) && name.length in 1..120 && validNumber(opacity,0.0,1.0) &&
        rasterMaskValid && psdMaskExtent?.valid()!=false && advancedDiagramGraph?.isValid(true)!=false&&advancedDiagramStyle?.isValid()!=false&&advancedMaterial?.isValid()!=false&&advancedImageEffects?.isValid()!=false&& (effect==null||effect in drawingLayerEffects) && (effectAmount==null||validNumber(effectAmount,0.0,1.0)) &&
        blendMode in setOf("normal","multiply","screen","overlay","darken","lighten") &&
        group.length <= 120 && (mask.isEmpty() || (mask.size in 3..20000 && mask.all{it.isValid()})) &&
        objects.size <= 4000 && objects.map { it.id }.toSet().size == objects.size && objects.all { it.isValid() }
}
data class DrawingFrame(
    val id: String = drawingId(), val name: String = "Frame 1", val durationMs: Int = 125,
    val layers: List<DrawingLayer> = listOf(DrawingLayer()),val layerFolders:List<AdvancedLayerFolder>?=null
) {
    fun isValid() = validDrawingId(id) && name.length in 1..120 && durationMs in 40..10000 &&
        layers.size in 1..24 && layers.map { it.id }.toSet().size == layers.size && layers.all { it.isValid() } && AdvancedLayerTree.valid(layerFolders.orEmpty(),layers)
}
data class DrawingWorkspacePreset(
    val id:String=drawingId(),val name:String,val brush:DrawingBrushPreset,
    val secondaryColor:String,val guide:DrawingGuide,val fingerDrawing:Boolean?,val twoFingerUndo:Boolean?
) {
    fun isValid()=validDrawingId(id)&&name.length in 1..120&&brush.isValid()&&validDrawingColor(secondaryColor)&&guide.isValid()
}
data class DrawingDocument(
    val schemaVersion: Int = 1, val id: String = drawingId(), val title: String = "Untitled Drawing",
    val width: Int = 1080, val height: Int = 1536, val background: String = "#181B19",
    val frames: List<DrawingFrame> = listOf(DrawingFrame()),
    val activeFrameId: String = frames.first().id,
    val activeLayerId: String = frames.first().layers.first().id,
    val onionSkin: Boolean = false, val guide: DrawingGuide = DrawingGuide(), val paperTexture: Boolean = true,
    val presets: List<DrawingBrushPreset> = emptyList(),
    // Curated initial pins are real removable favorites. Decoders always
    // supply the saved favorites array (including empty), never migrate it.
    val favorites: List<String> = listOf("pencil.sketch","paint.oil","texture.grain","stamp.flower"),
    val recent: List<String> = emptyList(), val brush: DrawingBrushPreset = DrawingBrushPreset(),
    val secondaryColor: String = "#FFFFFF",
    val resolutionDpi:Int?=null, val swatches:List<String>?=null,
    val workspacePresets:List<DrawingWorkspacePreset>?=null,
    val fingerDrawing:Boolean?=null,val twoFingerUndo:Boolean?=null,val transparentPaper:Boolean?=null,
    val advancedBrushState:AdvancedBrushState?=null,val advancedColourState:AdvancedColourState?=null,
    val advancedPaperSurface:String?=null,val advancedGuideState:AdvancedGuideState?=null,val advancedMaterialFavorites:List<String>?=null,
    val advancedAnimationState:AdvancedAnimationState?=null,val advancedToolPresetState:AdvancedToolPresetState?=null,val advancedInputSettings:AdvancedInputSettings?=null,
    val advancedSelectionAntiAlias:Boolean?=null,val paperFeatures:List<String>?=null
) {
    fun requiredPaperFeatures():List<String>{
        val actual=ArrayList<String>()
        val brushMetadata=brush.advancedBrush?.hasPaperGeometry==true||
            presets.any{it.advancedBrush?.hasPaperGeometry==true}||workspacePresets.orEmpty().any{it.brush.advancedBrush?.hasPaperGeometry==true}||
            advancedBrushState?.hasPaperGeometry==true||advancedToolPresetState?.hasPaperProfileReferences==true||
            frames.any{f->f.layers.any{l->l.objects.any{it.advancedBrush?.hasPaperGeometry==true}}}
        if(brushMetadata)actual.add("brush-geometry")
        if(advancedColourState?.savedPalettes?.any{it.colors.size>12}==true)actual.add("palette-18")
        if(advancedSelectionAntiAlias==true)actual.add("selection-antialias")
        if(advancedBrushState?.hasPaperPresetMetadata==true)actual.add("brush-preset-metadata")
        if(advancedInputSettings?.hasPaperInput==true)actual.add("stylus-input")
        if(advancedAnimationState?.hasPaperAnimation==true)actual.add("animation-playback")
        return actual.sorted()
    }
    fun normalizedPaperSchema():DrawingDocument{
        val features=requiredPaperFeatures()
        val version=if(features.isEmpty())1 else 2
        val marker=features.takeIf{it.isNotEmpty()};val aa=advancedSelectionAntiAlias?.takeIf{it}
        // Do not substitute an equal-but-distinct document owner. Native
        // inspector/gesture stale-target guards compare immutable identity.
        if(schemaVersion==version&&paperFeatures==marker&&advancedSelectionAntiAlias==aa)return this
        return copy(schemaVersion=version,paperFeatures=marker,advancedSelectionAntiAlias=aa)
    }
    val activeFrame get() = frames.first { it.id == activeFrameId }
    val activeLayer get() = activeFrame.layers.first { it.id == activeLayerId }
    fun isValid(): Boolean {
        val features=requiredPaperFeatures()
        if (schemaVersion != (if(features.isEmpty())1 else 2)||paperFeatures!=features.takeIf{it.isNotEmpty()}||
            advancedSelectionAntiAlias==false || !validDrawingId(id) || title.length !in 1..240 || width !in 64..4096 ||
            height !in 64..4096 || width.toLong()*height > 16777216 || !validDrawingColor(background) ||
            !validDrawingColor(secondaryColor) || !guide.isValid() || !brush.isValid() ||
            frames.size !in 1..60 || frames.map { it.id }.toSet().size != frames.size || frames.any { !it.isValid() } ||
            presets.size > 64 || presets.map { it.id }.toSet().size != presets.size || presets.any { !it.isValid() } ||
            favorites.size > 128 || recent.size > 24 || favorites.distinct().size != favorites.size ||
            recent.distinct().size != recent.size || (favorites+recent).any { DrawingCatalog.find(it)==null }) return false
        if(advancedBrushState?.isValid()==false||advancedColourState?.isValid()==false||
            (advancedPaperSurface!=null&&AdvancedPaperSurface.fromId(advancedPaperSurface)==null)||advancedGuideState?.isValid()==false||advancedMaterialFavorites?.let{it.size>64||it.distinct().size!=it.size||it.any{AdvancedMaterialCatalog.profile(it)==null}}==true||advancedToolPresetState?.isValid()==false)return false
        if(frames.any{f->f.layers.any{!AdvancedEffectLimits.layer(width,height,it)}})return false
        if(resolutionDpi!=null&&resolutionDpi !in 36..1200)return false
        if(swatches.orEmpty().size>64||swatches.orEmpty().distinct().size!=swatches.orEmpty().size||swatches.orEmpty().any{!validDrawingColor(it)})return false
        if(workspacePresets.orEmpty().size>32||workspacePresets.orEmpty().map{it.id}.distinct().size!=workspacePresets.orEmpty().size||workspacePresets.orEmpty().any{!it.isValid()})return false
        val frame=frames.find { it.id==activeFrameId } ?: return false
        if (frame.layers.none { it.id==activeLayerId }) return false
        val allLayers=frames.flatMap{it.layers}
        val objects=allLayers.flatMap{it.objects}
        if(advancedInputSettings?.isValid()==false)return false
        if(advancedAnimationState?.let{state->allLayers.map{it.id}.distinct().size!=allLayers.size||objects.map{it.id}.distinct().size!=objects.size||!state.referencesExist(frames.map{it.id}.toSet(),objects.map{it.id}.toSet(),allLayers.map{it.id}.toSet())}==true)return false
        if(advancedToolPresetState?.let{state->val ids=(state.vectorPresets.map{it.id}+state.effectPresets.map{it.id}+state.toolSets.map{it.id}+state.layoutPresets.map{it.id}+(advancedBrushState?:AdvancedBrushState()).allProfiles.map{it.id}).toSet();state.shortcuts?.values?.any{it !in ids}==true||state.tags?.keys?.any{it !in ids}==true}==true)return false
        if(objects.sumOf{(it.vectorRegion?.contours?.sumOf{p->p.nodes.size}?:0).toLong()+(it.advancedTextPath?.contours?.sumOf{p->p.nodes.size}?:0)} >180000L)return false
        if(allLayers.sumOf{(it.advancedMaterial?.customImage?.pngBase64?.length?:0).toLong()}+objects.sumOf{(it.imageBase64?.length?:0).toLong()}+allLayers.sumOf{(it.rasterMaskBase64?.length?:0).toLong()}>6L*1024*1024)return false
        return objects.size <= 12000 && objects.sumOf { it.points.size.toLong() } <= 180000 &&
            objects.sumOf { (it.imageBase64?.length ?: 0).toLong() } + frames.sumOf{f->f.layers.sumOf{(it.rasterMaskBase64?.length?:0).toLong()}} <= 6L*1024*1024 &&
            objects.sumOf { 512L+(if(it.advancedBrush!=null)768L else 0L)+it.points.size*120L+it.text.toByteArray(Charsets.UTF_8).size*6L+(it.imageBase64?.length ?: 0) } +
                frames.sumOf{f->f.layers.sumOf{l->l.mask.size*120L+512L+(l.rasterMaskBase64?.length?:0)}} + (advancedBrushState?.editableCount?:0)*1024L+(advancedColourState?.savedPalettes?.size?:0)*1024L <= 7L*1024*1024
    }
}
data class DrawingCategory(val id: String, val name: String, val description: String)
data class DrawingTool(val id: String, val name: String, val categoryId: String, val kind: String,
    val description: String, val family: String = "Essential")
object DrawingCatalog {
    val families=listOf("Essential","Sketch","Inking","Painting","Textures","Artistic")
    val categories=listOf(
        DrawingCategory("pencils","Pens & Pencils","Graphite, mechanical, sketch, charcoal"),
        DrawingCategory("ink","Ink & Calligraphy","Ink pens, dip pens, brush lettering"),
        DrawingCategory("painting","Painting & Natural Media","Watercolour, oil, gouache, acrylic"),
        DrawingCategory("textured","Textured Brushes","Grain, canvas, chalk, paper, fabric"),
        DrawingCategory("erasing","Erasing & Blending","Erasers, smudge, blur, mix, soften"),
        DrawingCategory("colour","Colour Studio","Palette, swatches, harmony, gradients"),
        DrawingCategory("shapes","Shapes & Geometry","Lines, shapes, polygons, guides"),
        DrawingCategory("vector","Vector Paths","Pen tool, paths, anchors, editing"),
        DrawingCategory("selection","Selection & Masking","Select, lasso, magic, mask, refine"),
        DrawingCategory("layers","Layers & Compositing","Layers, groups, blend modes, effects"),
        DrawingCategory("transform","Transform & Alignment","Move, scale, rotate, warp, align"),
        DrawingCategory("guides","Rulers & Perspective","Ruler, grid, guide, perspective, isometric"),
        DrawingCategory("canvas","Canvas & Paper","Size, resolution, background, paper"),
        DrawingCategory("text","Text & Typography","Text, fonts, styles, curves, type design"),
        DrawingCategory("diagrams","Diagrams & Mind Maps","Flowchart, mind map, connectors, notes"),
        DrawingCategory("effects","Image Effects","Adjust, filters, tone, FX, AI enhance"),
        DrawingCategory("materials","Materials & Stamps","Stamps, stickers, patterns, materials"),
        DrawingCategory("stylus","Stylus & Gestures","Pressure, tilt, shortcuts, hand gestures"),
        DrawingCategory("animation","Animation","Frame animation, timeline, onion skin"),
        DrawingCategory("import-export","Import & Export","Import images, PSD, SVG, export & share"),
        DrawingCategory("presets","Custom Presets","Save tools, brushes, workspaces and studio presets")
    )
    private fun t(id:String,name:String,category:String,kind:String="action",desc:String=name,family:String="Essential") =
        DrawingTool(id,name,category,kind,desc,family)
    val tools=listOf(
        t("pencil.graphite","Graphite Pencil","pencils","stroke","Soft textured graphite","Sketch"),
        t("pencil.mechanical","Mechanical Pencil","pencils","stroke","Clean fine line","Sketch"),
        t("pencil.sketch","Sketch Pencil","pencils","stroke","Pressure-sensitive sketch","Sketch"),
        t("pencil.charcoal","Charcoal","pencils","stroke","Broad charcoal grain","Sketch"),
        t("ink.fine","Fine Liner","ink","stroke","Crisp ink line","Inking"),
        t("ink.dip","Dip Pen","ink","stroke","Pressure-sensitive ink","Inking"),
        t("ink.calligraphy","Calligraphy","ink","stroke","Angled lettering nib","Inking"),
        t("ink.brush","Ink Brush","ink","stroke","Tapered inking brush","Inking"),
        t("paint.watercolour","Watercolour","painting","stroke","Translucent soft paint","Painting"),
        t("paint.oil","Oil Brush","painting","stroke","Dense paint brush","Painting"),
        t("paint.gouache","Gouache","painting","stroke","Opaque matte paint","Painting"),
        t("paint.acrylic","Acrylic","painting","stroke","Firm opaque line","Painting"),
        t("texture.grain","Grain","textured","stroke","Fine speckled grain","Textures"),
        t("texture.canvas","Canvas Brush","textured","stroke","Crosshatched canvas","Textures"),
        t("texture.chalk","Chalk","textured","stroke","Dry chalk granules","Textures"),
        t("texture.paper","Paper Brush","textured","stroke","Paper-grained stroke","Textures"),
        t("texture.fabric","Fabric Brush","textured","stroke","Textile-grained stroke","Textures"),
        t("erase.hard","Hard Eraser","erasing","erase","Clear pixels on active layer"),
        t("erase.soft","Soft Eraser","erasing","erase","Gradually clear layer pixels"),
        t("blend.smudge","Smudge","erasing","blend","Drag and mix actual active-layer pixels"),
        t("blend.soften","Soften","erasing","blend","Blur nearby active-layer pixels"),
        t("color.pick","Colour Pick","colour","pick","Sample canvas colour"),
        t("color.palette","Palette","colour"),t("color.gradient","Gradient","colour","gradient","Two-colour gradient"),
        t("fill.solid","Fill","colour","fill","Fill a connected colour region"),
        t("shape.line","Line","shapes","shape"),t("shape.rectangle","Rectangle","shapes","shape"),
        t("shape.ellipse","Ellipse","shapes","shape"),t("shape.triangle","Triangle","shapes","shape"),
        t("shape.polygon","Polygon","shapes","shape"),t("shape.arrow","Arrow","shapes","shape"),
        t("path.pen","Pen Path","vector","path","Editable polyline"),
        t("path.polyline","Polyline","vector","path","Straight point joins"),
        t("path.curve","Curve","vector","path","Smoothed editable path"),
        t("select.rect","Rectangle Select","selection","select"),t("select.lasso","Lasso","selection","select"),
        t("select.magic","Magic Wand","selection","select","Select a connected pixel region"),
        t("select.clear","Deselect","selection"),t("select.delete","Delete Selection","selection"),
        t("layer.manage","Layers","layers"),t("layer.add","New Layer","layers"),
        t("layer.duplicate","Duplicate Layer","layers"),t("layer.delete","Remove Layer","layers"),
        t("transform.move","Move","transform","transform"),t("transform.scale","Scale","transform"),
        t("transform.rotate","Rotate","transform"),t("transform.flip","Flip","transform"),
        t("transform.align","Align to centre","transform"),
        t("guide.grid","Grid","guides"),t("guide.ruler","Ruler","guides"),t("guide.perspective","Perspective","guides"),
        t("guide.isometric","Isometric","guides"),t("guide.none","No Guide","guides"),
        t("paper.size","Canvas Size","canvas"),t("paper.background","Paper Colour","canvas"),t("paper.texture","Paper Texture","canvas"),
        t("text.insert","Text","text"),t("text.serif","Serif Text","text"),t("text.sans","Sans Text","text"),
        t("text.bold","Bold Text","text"),t("text.italic","Italic Text","text"),
        t("diagram.connector","Connector","diagrams","shape"),t("diagram.box","Flowchart Box","diagrams","shape"),
        t("diagram.ellipse","Mind Map Node","diagrams","shape"),t("diagram.note","Diagram Note","diagrams","action","Editable text annotation"),
        t("effect.grayscale","Grayscale","effects"),t("effect.sepia","Sepia","effects"),
        t("effect.brightness","Brightness","effects"),t("effect.reset","Reset Effects","effects"),
        t("stamp.leaf","Leaf Stamp","materials","stamp","Leaf motif","Artistic"),
        t("stamp.flower","Flower Stamp","materials","stamp","Five-petal flower","Artistic"),
        t("stamp.star","Star Stamp","materials","stamp","Five-point star","Artistic"),
        t("stamp.dots","Dot Pattern","materials","stamp","Dot cluster","Artistic"),
        t("stylus.pressure","Pressure Response","stylus"),t("stylus.tilt","Tilt Response","stylus"),
        t("frame.manage","Frames","animation"),t("frame.add","Add Frame","animation"),
        t("frame.duplicate","Duplicate Frame","animation"),t("frame.onion","Onion Skin","animation"),
        t("frame.play","Play Preview","animation"),
        t("import.image","Import Image","import-export"),
        t("export.png","Export PNG","import-export"),t("export.svg","Export SVG","import-export"),
        t("preset.save","Save Brush Preset","presets"),t("preset.manage","Custom Presets","presets"),
        t("select.mask","Mask Selection","selection","action","Clip active layer to selection","Essential"),
        t("select.unmask","Remove Layer Mask","selection","action","Restore hidden layer pixels","Essential"),
        t("layer.group","Layer Groups","layers","action","Group and show/hide layers","Essential"),
        t("transform.warp","Warp / Skew","transform","action","Shear selected geometry","Essential"),
        t("path.anchor","Edit Anchors","vector","action","Move points along an editable path","Essential"),
        t("text.curve","Curved Text","text","action","Text on an arc","Essential"),
        t("import.psd","Import PSD","import-export","action","Open compatible RGB PSD layers","Essential"),
        t("export.psd","Export PSD","import-export","action","Export compatible raster layers","Essential"),
        t("import.project","Import Drawing Project","import-export","action","Open editable .gdraw project","Essential"),
        t("export.project","Export Drawing Project","import-export","action","Save editable .gdraw project","Essential"),
        t("export.gif","Export Animated GIF","import-export","action","Export actual animation frames","Essential"),
        t("import.svg","Import SVG (supported shapes)","import-export"),t("share.png","Share PNG","import-export"),t("color.harmony","Colour Harmony","colour"),t("select.all","Select All","selection"),
        t("blend.mix","Wet Mix","erasing","blend","Mix neighboring actual pixels"),
        t("blend.blur","Gaussian-like Blur","erasing","blend","Diffuse nearby ink with a wider soft kernel"),
        t("select.refine","Refine Selection","selection","action","Grow or shrink a connected pixel selection"),
        t("layer.effect","Layer Effects","layers","action","Reversible whole-layer tone filter"),
        t("effect.contrast","Contrast","effects","action","Adjust pixel contrast"),
        t("effect.autoTone","Smart Auto Tone","effects","action","Local histogram-based enhancement, not AI"),
        t("effect.learned-denoise","Learned Denoise (On-device)","effects","action","Local trained illustration-noise model"),
        t("paper.resolution","Print Resolution","canvas","action","Set print density in DPI"),
        t("color.swatches","Saved Swatches","colour","action","Save and recall personal colors"),
        t("preset.workspace","Workspace Presets","presets","action","Save and restore studio tool settings"),
        t("text.mono","Monospace Text","text","action","Editable fixed-width text"),
        t("material.sticker","Heart Sticker","materials","stamp","Outlined heart motif","Artistic"),
        t("stamp.pattern","Diamond Pattern","materials","stamp","Repeated diamond pattern","Artistic"),
        t("stylus.shortcuts","Stylus & Gestures","stylus","action","Finger drawing and optional two-finger tap undo")
    )
    private val byId=tools.associateBy { it.id }
    fun find(id:String):DrawingTool?=byId[id]
    private val essentialBrushIds=listOf("pencil.graphite","pencil.mechanical","ink.fine","ink.brush","erase.hard","erase.soft","paint.watercolour","paint.oil")
    fun brushTools(family:String):List<DrawingTool> = if(family=="Essential")essentialBrushIds.mapNotNull(::find)
        else tools.filter{it.family==family&&it.kind in setOf("stroke","stamp","erase","blend")}
}
/** A gesture owns one immutable frame/layer or group identity and the
 * actual committed document it began on, never whichever row is selected
 * after a delayed callback. The candidate is preview-only until finish. */
internal data class LayerOpacityTarget(val frameId:String,val id:String,val folder:Boolean)
internal class LayerOpacityEdit internal constructor(
    val target:LayerOpacityTarget,internal val baseline:DrawingDocument,internal val originalOpacity:Double
){
    internal var value:Double=originalOpacity
    internal var candidate:DrawingDocument=baseline
}

/** The real Blend menu owns one captured document/frame/item until a single
 * choice is made. A late choice cannot operate on a newer selection. */
internal class LayerBlendEdit internal constructor(
    val target:LayerOpacityTarget,internal val baseline:DrawingDocument,internal val owner:DrawingEngine
){internal var consumed=false}

class DrawingEngine(initial: DrawingDocument = DrawingDocument()) {
    init { require((initial.schemaVersion==1&&initial.paperFeatures==null||initial.isValid())&&initial.normalizedPaperSchema().isValid()) }
    var document: DrawingDocument = initial.normalizedPaperSchema()
        private set
    var toolId: String = activeBrushTool(initial.brush.toolId)
        private set
    val brush: DrawingBrushPreset get() = document.brush
    var preview: DrawingObject? = null
        private set
    var selection: Set<String> = emptySet()
        private set
    private var gesture = ArrayList<DrawingPoint>()
    private var blendSample:String?=null
    private var gestureBrush:DrawingBrushPreset?=null
    private val advancedPast=ArrayDeque<AdvancedBrushSettings>()
    private val advancedFuture=ArrayDeque<AdvancedBrushSettings>()
    var selectionOutline:List<DrawingPoint> = emptyList()
        private set
    val selectionGesture:List<DrawingPoint> get() = if(DrawingCatalog.find(toolId)?.kind=="select")advancedPolygonVertices+gesture else emptyList()
    private var layerOpacityEdit:LayerOpacityEdit?=null
    private val past=ArrayDeque<DrawingDocument>()
    private val future=ArrayDeque<DrawingDocument>()
    val canUndo get()=past.isNotEmpty()
    val canRedo get()=future.isNotEmpty()
    var lastError:String?=null
        private set
    val advancedBrushState:AdvancedBrushState get()=document.advancedBrushState?:AdvancedBrushState()
    val canUndoAdvancedBrushEdit get()=advancedPast.isNotEmpty()
    val canRedoAdvancedBrushEdit get()=advancedFuture.isNotEmpty()
    private fun applyAdvancedState(state:AdvancedBrushState,activate:Boolean=true,includeColor:Boolean=false):Boolean{
        if(!state.isValid()){reportError("The advanced brush library limit was reached or a setting is invalid.");return false}
        val profile=state.selectedProfile;val s=profile.settings
        val color=profile.presetColor.takeIf{activate&&includeColor}
        val next=if(activate)brush.copy(name=profile.name,toolId=profile.baseToolId,size=s.size,opacity=s.opacity,smoothing=s.smoothing,
            pressure=true,tilt=true,advancedBrush=s,color=color?:brush.color)else brush
        if(!next.isValid())return false
        if(activate){clearAdvancedMeasurement();toolId=profile.baseToolId;advancedSelectionActive=false;advancedPolygonVertices=emptyList()}
        preferences(document.copy(advancedBrushState=state,brush=next,advancedColourState=color?.let{advancedColourState.recording(it)}?:document.advancedColourState));return true
    }
    fun selectAdvancedBrush(id:String):Boolean=selectAdvancedBrush(id,includeColor=true)
    fun selectAdvancedBrush(id:String,includeColor:Boolean):Boolean{
        val state=advancedBrushState.selecting(id)?:return false
        if(state.selectedId!=advancedBrushState.selectedId){advancedPast.clear();advancedFuture.clear()}
        return applyAdvancedState(state,includeColor=includeColor)
    }
    /** Apply an explicit candidate without altering the saved profile. */
    fun applyPaperBrushPreset(id:String,sourceBrushId:String?=null,settings:AdvancedBrushSettings,includeColor:Boolean):Boolean{
        val old=advancedBrushState
        if(!settings.isValid()||sourceBrushId!=null&&old.allProfiles.none{it.id==sourceBrushId})return false
        val selected=old.selecting(id)?:return false
        val state=selected.copy(draftSettings=settings.copy(pressureCurve=settings.pressureCurve.toList()),draftSourceBrushId=sourceBrushId?.takeUnless{it==id})
        if(!applyAdvancedState(state,includeColor=includeColor))return false
        if(old.selectedId!=id||old.draftSourceBrushId!=state.draftSourceBrushId){advancedPast.clear();advancedFuture.clear()}
        else if(old.selectedProfile.settings!=settings){advancedPast.addLast(old.selectedProfile.settings);while(advancedPast.size>32)advancedPast.removeFirst();advancedFuture.clear()}
        return true
    }
    fun updateAdvancedBrushSettings(settings:AdvancedBrushSettings):Boolean{
        if(!settings.isValid()){reportError("Choose valid advanced brush settings.");return false}
        val state=advancedBrushState;val old=state.selectedProfile.settings
        if(old==settings)return applyAdvancedState(state)
        val snapshot=settings.copy(pressureCurve=settings.pressureCurve.toList())
        if(!applyAdvancedState(state.copy(draftSettings=snapshot)))return false
        advancedPast.addLast(old);while(advancedPast.size>32)advancedPast.removeFirst();advancedFuture.clear();return true
    }
    fun resetAdvancedBrush():Boolean{
        val state=advancedBrushState
        if(state.draftSourceBrushId==null)return updateAdvancedBrushSettings(state.savedSelectedProfile.settings)
        if(!applyAdvancedState(state.copy(draftSettings=null,draftSourceBrushId=null)))return false
        advancedPast.clear();advancedFuture.clear();return true
    }
    fun undoAdvancedBrushEdit():Boolean{
        if(advancedPast.isEmpty())return false
        val old=advancedBrushState.selectedProfile.settings;val next=advancedPast.removeLast()
        if(!applyAdvancedState(advancedBrushState.copy(draftSettings=next))){advancedPast.addLast(next);return false}
        advancedFuture.addLast(old);return true
    }
    fun redoAdvancedBrushEdit():Boolean{
        if(advancedFuture.isEmpty())return false
        val old=advancedBrushState.selectedProfile.settings;val next=advancedFuture.removeLast()
        if(!applyAdvancedState(advancedBrushState.copy(draftSettings=next))){advancedFuture.addLast(next);return false}
        advancedPast.addLast(old);return true
    }
    fun saveAdvancedBrush(name:String,asNew:Boolean=true):Boolean=saveAdvancedBrush(name,asNew,includeColor=null)
    fun saveAdvancedBrush(name:String,asNew:Boolean=true,includeColor:Boolean?):Boolean{
        val saved=advancedBrushState.saved(name,asNew,includeColor,brush.color)?:run{reportError("Name the brush or free a custom brush slot.");return false}
        if(!applyAdvancedState(saved))return false
        advancedPast.clear();advancedFuture.clear();return true
    }
    fun deleteAdvancedBrush(id:String):Boolean{
        val state=advancedBrushState;val next=state.removing(id)?:return false
        val selected=state.selectedId==id
        if(selected){advancedPast.clear();advancedFuture.clear()}
        return applyAdvancedState(next,activate=selected&&brush.advancedBrush!=null)
    }
    fun toggleAdvancedBrushFavorite(id:String):Boolean{
        val s=advancedBrushState;if(s.allProfiles.none{it.id==id})return false
        return applyAdvancedState(s.copy(favorites=if(id in s.favorites)s.favorites-id else s.favorites+id),false)
    }
    fun createAdvancedBrushCollection(name:String,brushIds:List<String>):Boolean{
        val next=advancedBrushState.addingCollection(name,brushIds)?:return false;return applyAdvancedState(next,false)
    }
    fun removeAdvancedBrushCollection(id:String):Boolean{
        val s=advancedBrushState;return applyAdvancedState(s.copy(collections=s.collections.filterNot{it.id==id}),false)
    }
    fun exportAdvancedBrushes(ids:List<String>):String{
        val s=advancedBrushState;val chosen=ids.toSet()
        require(ids.isNotEmpty()&&chosen.size<=128)
        val p=s.allProfiles.filter{it.id in chosen}.map{if(it.id==s.selectedId)s.selectedProfile else it}
        require(p.size==chosen.size)
        val sets=s.collections.filter{it.brushIds.all{b->b in chosen}}
        return AdvancedBrushCodec.encodePack(AdvancedBrushPack(profiles=p,collections=sets))
    }
    fun importAdvancedBrushes(json:String):Boolean{
        val pack=runCatching{AdvancedBrushCodec.decodePack(json)}.getOrElse{reportError("This is not a supported Grapsee brush pack.");return false}
        val state=advancedBrushState.importing(pack)?:run{reportError("The brush pack exceeds the editable library limit.");return false}
        return applyAdvancedState(state,false)
    }
    val advancedColourState:AdvancedColourState get()=document.advancedColourState?:AdvancedColourState()
    fun setAdvancedForeground(color:String,opacity:Double=brush.opacity):Boolean{
        val c=AdvancedColourMath.canonical(color)?:return false
        if(!validNumber(opacity,0.0,1.0))return false
        setBrush(color=c,opacity=opacity)
        preferences(document.copy(advancedColourState=advancedColourState.recording(c)));return true
    }
    fun setAdvancedBackgroundColor(color:String):Boolean{
        val c=AdvancedColourMath.canonical(color)?:return false
        preferences(document.copy(secondaryColor=c,advancedColourState=advancedColourState.recording(c)));return true
    }
    fun swapAdvancedColours():Boolean{
        val fg=AdvancedColourMath.canonical(brush.color)?:return false
        val bg=AdvancedColourMath.canonical(document.secondaryColor)?:return false
        setBrush(color=bg)
        preferences(document.copy(secondaryColor=fg,advancedColourState=advancedColourState.recording(bg)));return true
    }
    fun saveAdvancedPalette(name:String,colors:List<String>):Boolean{
        val next=advancedColourState.adding(name,colors)?:run{reportError("Choose 2–18 unique valid colours and a palette name.");return false}
        preferences(document.copy(advancedColourState=next));return true
    }
    fun removeAdvancedPalette(id:String):Boolean{
        val next=advancedColourState.removing(id)?:return false;preferences(document.copy(advancedColourState=next));return true
    }
    fun applyAdvancedPalette(id:String):Boolean{
        val state=advancedColourState
        val palette=(state.savedPalettes+AdvancedColourMath.libraryPalettes).find{it.id==id}?:return false
        val next=state.selecting(id)?:state.copy(activePaletteId=null)
        setBrush(color=palette.colors.first())
        preferences(document.copy(secondaryColor=palette.colors[1],advancedColourState=next.recording(palette.colors[1]).recording(palette.colors.first())))
        return true
    }
    fun clearAdvancedRecentColours():Boolean{
        preferences(document.copy(advancedColourState=advancedColourState.copy(recentColors=emptyList())));return true
    }
    fun setAdvancedPaperSurface(id:String?,useDefaultColor:Boolean=false):Boolean{
        val surface=AdvancedPaperSurface.fromId(id)
        if(id!=null&&surface==null){reportError("Unknown paper material.");return false}
        return commit(document.copy(advancedPaperSurface=id,paperTexture=surface?.let{it!=AdvancedPaperSurface.Smooth}?:document.paperTexture,
            background=if(useDefaultColor&&surface!=null)surface.defaultHex else document.background))
    }
    fun setAdvancedPaperDimensions(width:Int,height:Int,dpi:Int):Boolean{
        if(document.advancedGuideState?.let{runCatching{it.paths(width,height)}.isFailure}==true){reportError("Increase guide spacing before resizing this paper.");return false}
        if(!AdvancedPaperPresets.valid(width,height)||dpi !in 36..1200){reportError("Paper must be 64–4096 px per side with 36–1200 DPI.");return false}
        if(document.frames.any{f->f.layers.any{!AdvancedEffectLimits.layer(width,height,it)}}){
            reportError("Remove effects or materials that exceed the new paper’s processing limits before resizing.");return false
        }
        return commit(document.copy(width=width,height=height,resolutionDpi=dpi))
    }
    fun setAdvancedPaperPreset(id:String,dpi:Int):Boolean{
        val dimensions=AdvancedPaperPresets.fromId(id,dpi)?:run{reportError("The chosen size and print density exceed the supported paper bounds.");return false}
        return setAdvancedPaperDimensions(dimensions.width,dimensions.height,dpi)
    }
    val advancedGuideState:AdvancedGuideState get()=document.advancedGuideState?:AdvancedGuideState()
    var advancedMeasurementActive=false
        private set
    var advancedMeasurement:GeometryMeasurement?=null
        private set
    private var measuredGuidePoints:List<DrawingPoint> = emptyList()
    val advancedMeasurementPoints:List<DrawingPoint> get()=if(advancedMeasurementActive&&gesture.isNotEmpty())listOf(gesture.first(),gesture.last())else measuredGuidePoints
    fun setAdvancedGuideState(state:AdvancedGuideState):Boolean{
        if(!state.isValid())return false
        if(runCatching{state.paths(document.width,document.height)}.isFailure){reportError("Guide spacing is too dense for this paper.");return false}
        return commit(document.copy(advancedGuideState=state))
    }
    fun clearAdvancedGuideState():Boolean=commit(document.copy(advancedGuideState=null))
    fun measureAdvancedGuide(from:GeometryPoint,to:GeometryPoint):GeometryMeasurement?=runCatching{advancedGuideState.measurement(from,to,(document.resolutionDpi?:300).toDouble())}.getOrNull()
    fun beginAdvancedMeasurement():Boolean{
        cancel();clearSelection();advancedSelectionActive=false;advancedMeasurementActive=true;advancedMeasurement=null;measuredGuidePoints=emptyList();toolId="select.lasso";return true
    }
    fun clearAdvancedMeasurement(){advancedMeasurementActive=false;advancedMeasurement=null;measuredGuidePoints=emptyList();cancel()}
    private var objectSnapAnchors:List<GeometryPoint> = emptyList()
    private var perspectiveAnchor:GeometryPoint?=null
    private fun prepareObjectSnap(){
        if(document.advancedGuideState?.snapObjects!=true){objectSnapAnchors=emptyList();return}
        val w=document.width.toDouble();val h=document.height.toDouble()
        objectSnapAnchors=document.activeFrame.layers.filter{AdvancedLayerTree.visible(it,document.activeFrame)}.flatMap{it.objects}.filter{it.objectVisible!=false&&it.kind !in setOf("erase","blend")&&it.shape !in setOf("canvas","region-cut")}.takeLast(192).flatMap{o->
            val rect=if(o.vectorRegion!=null)runCatching{AdvancedVector.bounds(AdvancedVector.physical(o.vectorRegion,document.width,document.height))}.getOrNull()else{val pts=geometry(o).first;if(pts.isEmpty())null else{val x=pts.minOf{it.x}*w;val y=pts.minOf{it.y}*h;GeometryRect(x,y,pts.maxOf{it.x}*w-x,pts.maxOf{it.y}*h-y)}}
            rect?.let{listOf(GeometryPoint(it.x,it.y),GeometryPoint(it.x+it.width,it.y),GeometryPoint(it.x+it.width,it.y+it.height),GeometryPoint(it.x,it.y+it.height),it.center)}.orEmpty()
        }
    }
    private fun advancedSnap(point:DrawingPoint,state:AdvancedGuideState):GeometryPoint{
        val w=document.width.toDouble();val h=document.height.toDouble();val p=GeometryPoint(point.x*w,point.y*h);val tolerance=max(4.0,min(w,h)*.012)
        if(state.dynamicPerspective==true&&state.mode=="perspective"&&state.perspectiveKind!="curved"&&gesture.isNotEmpty()){
            val start=GeometryPoint(gesture.first().x*w,gesture.first().y*h)
            fun project(v:GeometryPoint):GeometryPoint{val dx=start.x-v.x;val dy=start.y-v.y;val denom=dx*dx+dy*dy;if(denom<1e-9)return p;val t=((p.x-v.x)*dx+(p.y-v.y)*dy)/denom;return GeometryPoint(v.x+t*dx,v.y+t*dy)}
            if(hypot(p.x-start.x,p.y-start.y)>2&&perspectiveAnchor==null){perspectiveAnchor=state.vanishingPoints.map{GeometryPoint(it.x*w,it.y*h)}.filter{hypot(it.x-start.x,it.y-start.y)>1e-6}.minByOrNull{val q=project(it);hypot(q.x-p.x,q.y-p.y)}}
            perspectiveAnchor?.let{return project(it)}
        }
        val guide=if(state.dynamicPerspective==true&&state.mode=="perspective")state.copy(guideSnap=true)else state
        val q=runCatching{guide.snap(p,document.width,document.height,tolerance)}.getOrDefault(p)
        if(state.snapObjects==true){val anchor=objectSnapAnchors.minByOrNull{hypot(it.x-p.x,it.y-p.y)};if(anchor!=null){val distance=hypot(anchor.x-p.x,anchor.y-p.y);if(distance<=tolerance&&(q==p||distance<hypot(q.x-p.x,q.y-p.y)))return anchor}}
        return q
    }
    private var mirrorIds:List<String> = emptyList()
    private fun mirroredMarks(mark:DrawingObject):List<DrawingObject>{
        val symmetry=document.advancedGuideState?.symmetry?:"none"
        if(symmetry=="none"||mark.kind !in setOf("stroke","erase","blend","path","shape","stamp"))return listOf(mark)
        val flips=ArrayList<Pair<Boolean,Boolean>>();if(symmetry=="horizontal"||symmetry=="both")flips.add(false to true);if(symmetry=="vertical"||symmetry=="both")flips.add(true to false);if(symmetry=="both")flips.add(true to true)
        return listOf(mark)+flips.mapIndexedNotNull{i,(x,y)->
            val pts=mark.points.map{it.copy(x=if(x)1-it.x else it.x,y=if(y)1-it.y else it.y)}
            if(pts==mark.points)return@mapIndexedNotNull null
            val brush=mark.advancedBrush?.let{it.copy(flipX=it.flipX!=x,flipY=it.flipY!=y)}
            mark.copy(id=mirrorIds.getOrNull(i)?:drawingId(),points=pts,advancedBrush=brush)
        }
    }
    val advancedInputSettings:AdvancedInputSettings get()=document.advancedInputSettings?:AdvancedInputSettings(fingerDrawing=document.fingerDrawing!=false,twoFingerTap=if(document.twoFingerUndo==true)"undo" else "none",threeFingerTap="none")
    fun setAdvancedInputSettings(settings:AdvancedInputSettings):Boolean{
        if(!settings.isValid()){reportError("Invalid stylus calibration or gesture settings.");return false}
        cancel();preferences(document.copy(advancedInputSettings=settings,fingerDrawing=settings.fingerDrawing,twoFingerUndo=settings.twoFingerTap=="undo"));return true
    }
    fun switchAdvancedTool():Boolean{
        val previous=document.recent.firstOrNull{it!=toolId&&DrawingCatalog.find(it)?.kind in setOf("stroke","erase","blend","shape","path")}
            ?:if(toolId=="pencil.graphite")"erase.hard" else "pencil.graphite"
        return selectTool(previous)
    }
    private var diagramDrag:Triple<String,DrawingPoint,GeometryDiagramGraph>?=null
    private var diagramDraft:GeometryDiagramGraph?=null
    fun beginAdvancedDiagramGesture(point:DrawingPoint):String?=beginAdvancedDiagramGesture(point,null)
    /** A prepared native hit map supplies the topmost actually visible outline, not its bounding box. */
    fun beginAdvancedDiagramGesture(point:DrawingPoint,validatedNodeId:String?):String?{
        cancel();if(!layerEditable())return null
        val graph=advancedDiagramGraph?:return null
        val x=point.x*document.width;val y=point.y*document.height
        val node=if(validatedNodeId!=null)graph.nodes.firstOrNull{it.id==validatedNodeId} else graph.nodes.lastOrNull{n->x in n.rect.x..(n.rect.x+n.rect.width)&&y in n.rect.y..(n.rect.y+n.rect.height)}
        if(node==null)return null
        diagramDrag=Triple(node.id,point,graph);diagramDraft=graph;return node.id
    }
    fun appendAdvancedDiagramGesture(point:DrawingPoint){
        val (id,start,graph)=diagramDrag?:return;val node=graph.nodes.firstOrNull{it.id==id}?:return
        val r=node.rect;val x=(r.x+(point.x-start.x)*document.width).coerceIn(0.0,max(0.0,document.width-r.width));val y=(r.y+(point.y-start.y)*document.height).coerceIn(0.0,max(0.0,document.height-r.height))
        diagramDraft=runCatching{DrawingDiagramLayout.moveNode(graph,id,GeometryRect(x,y,r.width,r.height))}.getOrNull()
    }
    fun endAdvancedDiagramGesture():Boolean{
        val graph=diagramDraft?:return false;val unchanged=diagramDrag?.third==graph;diagramDrag=null;diagramDraft=null
        return !unchanged&&setAdvancedDiagramGraph(graph)
    }
    fun cancelAdvancedDiagramGesture(){diagramDrag=null;diagramDraft=null}
    val advancedDiagramGraph:GeometryDiagramGraph? get()=document.activeLayer.advancedDiagramGraph?.let{runCatching{AdvancedDiagramState.physical(it,document.width,document.height)}.getOrNull()}
    fun setAdvancedDiagramGraph(graph:GeometryDiagramGraph?,style:AdvancedDiagramStyle?=null):Boolean{
        val layer=document.activeLayer;if(!layerEditable()){reportError(layerEditError());return false};val selected=style?:layer.advancedDiagramStyle?:AdvancedDiagramStyle()
        if(!selected.isValid())return false;val normalized=if(graph==null)null else runCatching{AdvancedDiagramState.normalized(graph,document.width,document.height)}.getOrElse{reportError(it.message?:"Invalid diagram geometry.");return false}
        return commit(onLayer(layer.copy(advancedDiagramGraph=normalized,advancedDiagramStyle=selected.takeIf{normalized!=null})))
    }
    /** Paper Add branch creates one real node and optional real edge while
     * keeping the exact stored normalized prior graph. Explicit Auto Layout
     * remains a separate operation. Failure is atomic, with no history entry. */
    internal fun appendPaperDiagramNode(node:GeometryDiagramNode,edge:GeometryDiagramEdge?,
        kind:String,style:AdvancedDiagramStyle,gap:Double=16.0):Boolean {
        val layer=document.activeLayer
        if(!layerEditable()){reportError(layerEditError());return false}
        if(!style.isValid()){reportError("Invalid diagram style.");return false}
        val stored=layer.advancedDiagramGraph
        val prior=advancedDiagramGraph
        if(stored!=null&&prior==null){reportError("The current diagram geometry is unavailable.");return false}
        val previous=prior?.nodes.orEmpty()
        if(previous.any{it.id==node.id}||edge?.let{e->e.toId!=node.id||previous.none{it.id==e.fromId}}==true){
            reportError("The diagram branch source changed.");return false
        }
        val paper=GeometryRect(document.width*.05,document.height*.05,document.width*.9,document.height*.9)
        val anchor=previous.firstOrNull{it.id==edge?.fromId}?.rect?.center?:paper.center
        val rect=DrawingDiagramLayout.paperFreeBranchRect(previous,node.rect,paper,anchor,gap)
        if(rect==null){reportError("No free room for this branch. Move existing nodes, resize the canvas, or use explicit layout controls.");return false}
        val physical=if(prior==null)GeometryDiagramGraph(listOf(node.copy(rect=rect)),emptyList(),kind,node.id)
            else prior.copy(nodes=prior.nodes+node.copy(rect=rect),edges=prior.edges+listOfNotNull(edge))
        val normalized=runCatching{AdvancedDiagramState.normalized(physical,document.width,document.height)}
            .getOrElse{reportError(it.message?:"Invalid diagram branch.");return false}
        // Avoid normalization roundoff altering any pre-existing stored node.
        val exact=if(stored==null)normalized else stored.copy(nodes=stored.nodes+normalized.nodes.last(),edges=physical.edges)
        if(!exact.isValid(true)){reportError("Invalid diagram branch.");return false}
        return commit(onLayer(layer.copy(advancedDiagramGraph=exact,advancedDiagramStyle=style)))
    }
    fun setAdvancedDiagramStyle(style:AdvancedDiagramStyle):Boolean{val layer=document.activeLayer;if(layer.advancedDiagramGraph==null||!style.isValid()||!layerEditable())return false;return commit(onLayer(layer.copy(advancedDiagramStyle=style)))}
    fun setDiagramNodePaint(id:String,paint:AdvancedDiagramNodePaint?):Boolean{
        val layer=document.activeLayer
        if(!layerEditable()){reportError(layerEditError());return false}
        val graph=layer.advancedDiagramGraph?:return false
        if(paint?.isValid()==false)return false
        val i=graph.nodes.indexOfFirst{it.id==id};if(i<0)return false
        val next=paint?.takeUnless{it.isEmpty};if(next==graph.nodes[i].paint)return false
        val items=graph.nodes.toMutableList();items[i]=items[i].copy(paint=next)
        return commit(onLayer(layer.copy(advancedDiagramGraph=graph.copy(nodes=items))))
    }
    fun setDiagramEdgePaint(id:String,paint:AdvancedDiagramEdgePaint?):Boolean{
        val layer=document.activeLayer
        if(!layerEditable()){reportError(layerEditError());return false}
        val graph=layer.advancedDiagramGraph?:return false
        if(paint?.isValid()==false)return false
        val i=graph.edges.indexOfFirst{it.id==id};if(i<0)return false
        val next=paint?.takeUnless{it.isEmpty};if(next==graph.edges[i].paint)return false
        val items=graph.edges.toMutableList();items[i]=items[i].copy(paint=next)
        return commit(onLayer(layer.copy(advancedDiagramGraph=graph.copy(edges=items))))
    }
    fun setAdvancedMaterial(overlay:AdvancedMaterialOverlay?):Boolean{
        if(overlay!=null&&(!overlay.isValid()||!AdvancedEffectLimits.raster(document.width,document.height))){reportError("Materials support up to 4,194,304 paper pixels and 4096 per side.");return false}
        if(!layerEditable()){reportError(layerEditError());return false};return commit(onLayer(document.activeLayer.copy(advancedMaterial=overlay)))
    }
    fun setAdvancedImageEffects(stack:AdvancedEffectStack?):Boolean{
        if(stack!=null&&(!stack.isValid()||!AdvancedEffectLimits.allows(document.width,document.height,stack))){reportError("Effects support up to 4,194,304 paper pixels; learned restore supports 2048 per side.");return false}
        if(!layerEditable()){reportError(layerEditError());return false};return commit(onLayer(document.activeLayer.copy(advancedImageEffects=stack)))
    }
    fun toggleAdvancedMaterialFavorite(id:String):Boolean{
        if(AdvancedMaterialCatalog.profile(id)==null)return false;val previous=document.advancedMaterialFavorites.orEmpty();val next=if(id in previous)previous-id else previous+id
        if(next.size>64)return false;preferences(document.copy(advancedMaterialFavorites=next));return true
    }
    fun commitAdvancedImageOperation(result:AdvancedImageOperationResult):Boolean{
        val layer=document.activeLayer;val original=layer.objects.find{it.id==result.objectId}?:return false
        if(result.documentId!=document.id||result.frameId!=document.activeFrameId||original!=result.original||original.kind!="image"||original.shape=="region-cut"||!layerEditable()||layer.alphaLock==true){reportError("Artwork changed or the layer is locked. Try again.");return false}
        if(!validRasterMask(result.pngBase64)){reportError("The resulting image exceeds the editable PNG limit.");return false}
        val points=if(result.topLeft!=null&&result.bottomRight!=null)listOf(result.topLeft,result.bottomRight)else original.points
        val updated=if(result.resetLegacyTransform)original.copy(imageBase64=result.pngBase64,points=points,advancedAffine=result.cropAffine,rotation=0.0,scaleX=1.0,scaleY=1.0,skewX=0.0,skewY=0.0,liftOrigin=null)else original.copy(imageBase64=result.pngBase64,points=points,liftOrigin=null)
        if(!updated.isValid())return false;return objects(layer.objects.map{if(it.id==original.id)updated else it})
    }
    val advancedAnimationState:AdvancedAnimationState? get()=document.advancedAnimationState
    fun setAdvancedAnimationState(state:AdvancedAnimationState?):Boolean{
        if(state!=null&&!animationReferences(state,document)){reportError("Animation references artwork that no longer exists.");return false}
        return commit(document.copy(advancedAnimationState=state))
    }
    fun seekAdvancedAnimation(timeMs:Int):Boolean{val state=document.advancedAnimationState?.seeking(timeMs)?:return false;preferences(document.copy(advancedAnimationState=state));return true}
    private fun animationReferences(state:AdvancedAnimationState,d:DrawingDocument):Boolean{
        val layers=d.frames.flatMap{it.layers};return state.referencesExist(d.frames.map{it.id}.toSet(),layers.flatMap{it.objects}.map{it.id}.toSet(),layers.map{it.id}.toSet())
    }
    private fun pruneAnimation(d:DrawingDocument):DrawingDocument{
        val state=d.advancedAnimationState?:return d;if(animationReferences(state,d))return d
        val frames=d.frames.map{it.id}.toSet();val layers=d.frames.flatMap{it.layers};val layerIds=layers.map{it.id}.toSet();val objectIds=layers.flatMap{it.objects}.map{it.id}.toSet()
        fun target(id:String,kind:String)=if(kind=="object")id in objectIds else id in layerIds
        val scenes=state.scenes.mapNotNull{s->val clips=s.clips.filter{it.frameId in frames};if(clips.isEmpty())null else{
            val first=clips.first();val fixed=listOf(first.copy(startMs=0,durationMs=first.durationMs+first.startMs))+clips.drop(1)
            s.copy(clips=fixed,tracks=s.tracks.filter{target(it.targetId,it.targetKind)},motionPaths=s.motionPaths.filter{target(it.targetId,it.targetKind)})}}
        val active=scenes.find{it.id==state.activeSceneId}?:scenes.firstOrNull()
        return d.copy(advancedAnimationState=active?.let{state.copy(scenes=scenes,activeSceneId=it.id,playheadMs=if(it.id==state.activeSceneId)state.playheadMs.coerceAtMost(it.durationMs)else 0)})
    }
    val advancedToolPresetState:AdvancedToolPresetState get()=document.advancedToolPresetState?:AdvancedToolPresetState()
    private fun toolPresetTargets(state:AdvancedToolPresetState,brushes:AdvancedBrushState=advancedBrushState):Set<String> = (state.vectorPresets.map{it.id}+state.effectPresets.map{it.id}+state.toolSets.map{it.id}+state.layoutPresets.map{it.id}+brushes.allProfiles.map{it.id}).toSet()
    private fun installToolPresets(state:AdvancedToolPresetState):Boolean{
        val targets=toolPresetTargets(state)
        if(!state.isValid()||state.shortcuts?.values?.any{it !in targets}==true||state.tags?.keys?.any{it !in targets}==true||runCatching{AdvancedToolPresetCodec.export(state)}.isFailure){reportError("Preset pack exceeds the bounded library or refers to missing tools.");return false}
        preferences(document.copy(advancedToolPresetState=state));return true
    }
    fun saveAdvancedVectorPreset(name:String,objectId:String):Boolean{
        val region=advancedVectorRegion(objectId)?:return false;val o=document.activeLayer.objects.first{it.id==objectId};val style=o.advancedVectorStyle?:AdvancedVectorStyle(fillColor=o.color.takeIf{o.shape=="svg-fill"},strokeColor=o.color.takeUnless{o.shape=="svg-fill"},strokeWidth=o.size,opacity=o.opacity)
        val n=runCatching{AdvancedVector.normalized(region,document.width,document.height)}.getOrNull()?:return false;val state=advancedToolPresetState
        return installToolPresets(state.copy(vectorPresets=state.vectorPresets+AdvancedVectorPreset(name=name.trim(),region=n,style=style)))
    }
    fun applyAdvancedVectorPreset(id:String,at:GeometryPoint?=null):Boolean{
        val preset=advancedToolPresetState.vectorPresets.find{it.id==id}?:return false
        val region=runCatching{val p=AdvancedVector.physical(preset.region,document.width,document.height);if(at==null)p else{val c=AdvancedVector.bounds(p).center;GeometryRegion(p.contours.map{DrawingGeometry.transform(it,translation=at-c)})}}.getOrNull()?:return false
        return insertAdvancedVector(region,preset.style)
    }
    fun saveAdvancedEffectPreset(name:String):Boolean{val stack=document.activeLayer.advancedImageEffects?:run{reportError("Choose actual image adjustments or effects first.");return false};val state=advancedToolPresetState;return installToolPresets(state.copy(effectPresets=state.effectPresets+AdvancedEffectPreset(name=name.trim(),stack=stack)))}
    fun applyAdvancedEffectPreset(id:String):Boolean=advancedToolPresetState.effectPresets.find{it.id==id}?.let{setAdvancedImageEffects(it.stack)}?:false
    fun saveAdvancedToolSet(name:String,toolIds:List<String>):Boolean{val state=advancedToolPresetState;return installToolPresets(state.copy(toolSets=state.toolSets+AdvancedToolSet(name=name.trim(),toolIds=toolIds.distinct())))}
    fun applyAdvancedToolSet(id:String):Boolean{val state=advancedToolPresetState;if(state.toolSets.none{it.id==id})return false;return installToolPresets(state.copy(activeToolSetId=id))}
    fun saveAdvancedLayoutPreset(name:String,layout:AdvancedWorkspaceLayout):Boolean{val s=advancedToolPresetState;return installToolPresets(s.copy(layoutPresets=s.layoutPresets+AdvancedLayoutPreset(name=name.trim(),layout=layout)))}
    fun applyAdvancedLayoutPreset(id:String):Boolean{val s=advancedToolPresetState;if(s.layoutPresets.none{it.id==id})return false;return installToolPresets(s.copy(activeLayoutId=id))}
    fun clearAdvancedLayoutPreset():Boolean=installToolPresets(advancedToolPresetState.copy(activeLayoutId=null))
    fun clearAdvancedToolSet():Boolean=installToolPresets(advancedToolPresetState.copy(activeToolSetId=null))
    fun advancedToolPresetTags(id:String):List<String> = advancedToolPresetState.tags?.get(id).orEmpty()
    fun advancedToolPresetIdsMatchingTag(query:String):Set<String>{val state=advancedToolPresetState;return if(query.isBlank())toolPresetTargets(state)else AdvancedPresetTags.matching(state.tags.orEmpty(),query)}
    fun setAdvancedToolPresetTags(id:String,tags:List<String>):Boolean{
        val s=advancedToolPresetState;if(id !in toolPresetTargets(s))return false
        val labels=AdvancedPresetTags.canonical(tags)?:run{reportError("Use up to 12 distinct nonblank tags, each 48 UTF-8 bytes or fewer.");return false}
        val map=s.tags.orEmpty().toMutableMap();if(labels.isEmpty())map.remove(id)else map[id]=labels
        return installToolPresets(s.copy(tags=map.takeIf{it.isNotEmpty()}))
    }
    fun isAdvancedToolPresetFavorite(id:String):Boolean = id in advancedBrushState.favorites||id in advancedToolPresetState.favorites.orEmpty()
    fun toggleAdvancedToolPresetFavorite(id:String):Boolean{
        if(advancedBrushState.allProfiles.any{it.id==id})return toggleAdvancedBrushFavorite(id)
        val s=advancedToolPresetState;if(id !in toolPresetTargets(s))return false
        val old=s.favorites.orEmpty();val next=if(id in old)old-id else old+id
        return installToolPresets(s.copy(favorites=next.takeIf{it.isNotEmpty()}))
    }
    fun duplicateAdvancedToolPreset(id:String,name:String):Boolean{
        val s=advancedToolPresetState;val n=name.trim()
        fun tagged(next:AdvancedToolPresetState,newId:String):AdvancedToolPresetState{
            val values=s.tags?.get(id)?:return next;return next.copy(tags=s.tags.orEmpty()+(newId to values))
        }
        s.vectorPresets.find{it.id==id}?.let{val item=AdvancedVectorPreset(name=n,region=it.region,style=it.style);return installToolPresets(tagged(s.copy(vectorPresets=s.vectorPresets+item),item.id))}
        s.effectPresets.find{it.id==id}?.let{val item=AdvancedEffectPreset(name=n,stack=it.stack);return installToolPresets(tagged(s.copy(effectPresets=s.effectPresets+item),item.id))}
        s.toolSets.find{it.id==id}?.let{val item=AdvancedToolSet(name=n,toolIds=it.toolIds);return installToolPresets(tagged(s.copy(toolSets=s.toolSets+item),item.id))}
        s.layoutPresets.find{it.id==id}?.let{val item=AdvancedLayoutPreset(name=n,layout=it.layout);return installToolPresets(tagged(s.copy(layoutPresets=s.layoutPresets+item),item.id))}
        return false
    }
    fun deleteAdvancedToolPreset(id:String):Boolean{val s=advancedToolPresetState;return installToolPresets(s.copy(vectorPresets=s.vectorPresets.filterNot{it.id==id},effectPresets=s.effectPresets.filterNot{it.id==id},toolSets=s.toolSets.filterNot{it.id==id},layoutPresets=s.layoutPresets.filterNot{it.id==id},activeLayoutId=s.activeLayoutId?.takeUnless{it==id},activeToolSetId=s.activeToolSetId?.takeUnless{it==id},shortcuts=s.shortcuts?.filterValues{it!=id},tags=s.tags?.filterKeys{it!=id}?.takeIf{it.isNotEmpty()},favorites=s.favorites?.filterNot{it==id}?.takeIf{it.isNotEmpty()}))}
    fun setAdvancedToolPresetShortcut(id:String,key:String?):Boolean{val s=advancedToolPresetState;if(id !in toolPresetTargets(s))return false;val map=s.shortcuts.orEmpty().filterValues{it!=id}.toMutableMap();if(key!=null){val k=key.trim().lowercase(java.util.Locale.ROOT);if(!k.matches(Regex("[a-z0-9]")))return false;map[k]=id};return installToolPresets(s.copy(shortcuts=map.takeIf{it.isNotEmpty()}))}
    fun applyAdvancedShortcut(key:String):Boolean{val s=advancedToolPresetState;val id=s.shortcuts?.get(key.lowercase(java.util.Locale.ROOT))?:return false;return when{advancedBrushState.allProfiles.any{it.id==id}->selectAdvancedBrush(id);s.vectorPresets.any{it.id==id}->applyAdvancedVectorPreset(id);s.effectPresets.any{it.id==id}->applyAdvancedEffectPreset(id);s.toolSets.any{it.id==id}->applyAdvancedToolSet(id);else->applyAdvancedLayoutPreset(id)}}
    fun exportAdvancedToolPresets():ByteArray=AdvancedToolPresetCodec.export(advancedToolPresetState)
    fun importAdvancedToolPresets(bytes:ByteArray):Boolean{
        val incoming=runCatching{AdvancedToolPresetCodec.importPack(bytes)}.getOrElse{reportError(it.message?:"Invalid tool pack.");return false};val old=advancedToolPresetState
        fun <T> merge(a:List<T>,b:List<T>,id:(T)->String):List<T>{val existing=a.associateBy(id);for(value in b){val prior=existing[id(value)];require(prior==null||prior==value){"Imported preset conflicts with an existing record."}};return (a+b).distinctBy(id)}
        val next=runCatching{
            val shortcuts=old.shortcuts.orEmpty()+incoming.shortcuts.orEmpty().filterKeys{it !in old.shortcuts.orEmpty()}
            val tagMap=old.tags.orEmpty().toMutableMap();incoming.tags.orEmpty().forEach{(id,labels)->tagMap[id]=(tagMap[id].orEmpty()+labels).distinctBy{it.lowercase(java.util.Locale.ROOT)}}
            val favorites=(old.favorites.orEmpty()+incoming.favorites.orEmpty()).distinct()
            AdvancedToolPresetState(merge(old.vectorPresets,incoming.vectorPresets){it.id},merge(old.effectPresets,incoming.effectPresets){it.id},merge(old.toolSets,incoming.toolSets){it.id},merge(old.layoutPresets,incoming.layoutPresets){it.id},old.activeLayoutId?:incoming.activeLayoutId,old.activeToolSetId?:incoming.activeToolSetId,shortcuts.takeIf{it.isNotEmpty()},tagMap.takeIf{it.isNotEmpty()},favorites.takeIf{it.isNotEmpty()})}.getOrElse{reportError(it.message?:"Preset import conflict.");return false}
        return installToolPresets(next)
    }
    fun captureAdvancedStudioPresetLibrary():AdvancedStudioPresetLibrary=AdvancedStudioPresetLibrary.capture(advancedBrushState,advancedToolPresetState)
    /** Commit only the fully validated off-main result. The current artwork and history are untouched. */
    fun applyAdvancedStudioPresetInstall(prepared:AdvancedStudioPresetInstall):Boolean{
        if(document!=prepared.source){reportError("The drawing changed while preparing the device library; try again.");return false}
        document=prepared.candidate;return true
    }
    fun installAdvancedStudioPresetLibrary(library:AdvancedStudioPresetLibrary):Boolean{
        val prepared=runCatching{AdvancedStudioPresetInstall.prepare(document,library)}.getOrElse{reportError(it.message?:"Invalid local preset library.");return false}
        return applyAdvancedStudioPresetInstall(prepared)
    }
    fun joinAdvancedVectors(ids:List<String>):Boolean{
        if(ids.size!=2||ids.distinct().size!=2)return false;val a=advancedVectorRegion(ids[0])?:return false;val b=advancedVectorRegion(ids[1])?:return false
        if(a.contours.size!=1||b.contours.size!=1||a.contours[0].closed||b.contours[0].closed){reportError("Select two open paths to join.");return false}
        val old=document.activeLayer.objects;val template=old.last{it.id in ids};val style=template.advancedVectorStyle?:AdvancedVectorStyle(strokeColor=template.color,strokeWidth=template.size)
        val mark=runCatching{AdvancedVector.mark(AdvancedVector.normalized(GeometryRegion(listOf(DrawingGeometry.joinPaths(a.contours[0],b.contours[0]))),document.width,document.height),style.copy(shapeLabel="Joined path"))}.getOrElse{reportError(it.message?:"Paths cannot be joined.");return false}
        val rest=old.filterNot{it.id in ids}.toMutableList();rest.add(old.indexOfFirst{it.id in ids}.coerceAtMost(rest.size),mark);if(!objects(rest))return false;clearSelection();selection=setOf(mark.id);return true
    }
    private fun layerEditable(layer:DrawingLayer=document.activeLayer)=
        !AdvancedLayerTree.locked(layer,document.activeFrame)&&AdvancedLayerTree.visible(layer,document.activeFrame)
    private fun layerEditError(layer:DrawingLayer=document.activeLayer)=
        if(AdvancedLayerTree.locked(layer,document.activeFrame))"Unlock the active layer or its group before editing" else "Show the active layer and its group before editing"
    fun createLayerFolder(name:String,parentId:String?=null,moveActiveLayer:Boolean=true):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty()
        if(parentId!=null&&folders.none{it.id==parentId})return false
        if(AdvancedLayerTree.ancestors(parentId,folders).any{it.locked}){reportError("Unlock the parent group first.");return false}
        val active=frame.layers.indexOfFirst{it.id==document.activeLayerId}
        val folder=AdvancedLayerFolder(name=name.trim(),parentId=parentId,order=active.coerceAtLeast(0))
        if(!folder.isValid())return false
        val next=folders+folder
        if(moveActiveLayer&&AdvancedLayerTree.locked(document.activeLayer,frame)){reportError("Unlock the active layer first.");return false}
        val layers=if(moveActiveLayer)frame.layers.map{if(it.id==document.activeLayerId)it.copy(folderId=folder.id,group=AdvancedLayerTree.path(folder.id,next))else it}else frame.layers
        return commit(onFrame(frame.copy(layerFolders=next,layers=layers)))
    }
    fun setLayerFolder(id:String,name:String?=null,visible:Boolean?=null,locked:Boolean?=null,opacity:Double?=null,blendMode:String?=null):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty();val target=folders.find{it.id==id}?:return false
        val changed=target.copy(name=name?.trim()?:target.name,visible=visible?:target.visible,locked=locked?:target.locked,
            opacity=opacity?:target.opacity,blendMode=blendMode?:target.blendMode)
        if(!changed.isValid())return false
        val next=folders.map{if(it.id==id)changed else it}
        cancel();return commit(onFrame(frame.copy(layerFolders=next,layers=AdvancedLayerTree.rewritePaths(frame.layers,next))))
    }
    // Match the existing Paper blend menu's availability: an explicitly
    // locked group or a locked active layer cannot be changed from that menu.
    private fun layerBlendTargetAvailable(target:LayerOpacityTarget):Boolean{
        val frame=document.activeFrame
        if(frame.id!=target.frameId)return false
        return if(target.folder)frame.layerFolders.orEmpty().any{it.id==target.id&&!it.locked}
            else frame.layers.any{it.id==target.id&&it.id==document.activeLayerId&&!AdvancedLayerTree.locked(it,frame)}
    }
    internal fun captureLayerBlendEdit(target:LayerOpacityTarget):LayerBlendEdit?{
        if(!layerBlendTargetAvailable(target)){reportError("Select and unlock the layer or group before changing blend mode.");return null}
        return LayerBlendEdit(target,document,this)
    }
    internal fun applyLayerBlendEdit(edit:LayerBlendEdit,currentTarget:LayerOpacityTarget,mode:String):Boolean{
        if(edit.owner!==this||edit.consumed){reportError("Open Blend mode again.");return false}
        // The original popup is single-use even if a stale choice was rejected.
        edit.consumed=true
        if(document!==edit.baseline||currentTarget!=edit.target||!layerBlendTargetAvailable(edit.target)){
            reportError("The drawing or layer selection changed. Open Blend mode again.");return false
        }
        return if(edit.target.folder)setLayerFolder(edit.target.id,blendMode=mode)else setLayer(edit.target.id,blendMode=mode)
    }
    /** Preview a Paper layer/group opacity gesture without adding history or
     * changing the persistable document. The same native canvas renders the
     * candidate through displayDocument. Release performs one real commit. */
    internal fun beginLayerOpacityEdit(target:LayerOpacityTarget):LayerOpacityEdit?{
        val frame=document.activeFrame
        if(target.frameId!=frame.id){reportError("The active frame changed. Select the layer again.");return null}
        val opacity=if(target.folder){
            val folders=frame.layerFolders.orEmpty()
            val group=folders.firstOrNull{it.id==target.id}?:return null
            if(AdvancedLayerTree.ancestors(group.id,folders).any{it.locked}){reportError("Unlock the group before changing opacity.");return null}
            group.opacity
        }else{
            val layer=frame.layers.firstOrNull{it.id==target.id}?:return null
            if(layer.id!=document.activeLayerId||AdvancedLayerTree.locked(layer,frame)){reportError("Select and unlock the layer before changing opacity.");return null}
            layer.opacity
        }
        cancel()
        return LayerOpacityEdit(target,document,opacity).also{layerOpacityEdit=it}
    }
    internal fun previewLayerOpacity(edit:LayerOpacityEdit,opacity:Double):Boolean{
        if(layerOpacityEdit!==edit||document!==edit.baseline){
            cancelLayerOpacityEdit(edit);reportError("The drawing changed. Adjust opacity again.");return false
        }
        if(!opacity.isFinite()||opacity !in 0.0..1.0){reportError("Opacity must be between 0 and 100 percent.");return false}
        // Material exposes Float progress. Returning to the exact original
        // Float position must restore the original stored Double, not leave
        // a sub-pixel numerical edit which consumes Undo and clears Redo.
        val normalized=if(opacity.toFloat()==edit.originalOpacity.toFloat())edit.originalOpacity else opacity
        if(normalized==edit.originalOpacity){edit.candidate=edit.baseline;edit.value=normalized;return true}
        val frame=edit.baseline.activeFrame
        val target=edit.target
        // Only the selected opacity field is changed. The committed immutable
        // baseline is already valid; commit validates the resulting document.
        edit.candidate=if(target.folder){
            val folders=frame.layerFolders.orEmpty().map{if(it.id==target.id)it.copy(opacity=normalized)else it}
            onFrame(frame.copy(layerFolders=folders,layers=AdvancedLayerTree.rewritePaths(frame.layers,folders)))
        }else{
            val layer=frame.layers.first{it.id==target.id}
            onLayer(layer.copy(opacity=normalized))
        }
        edit.value=normalized
        return true
    }
    internal fun layerOpacityPreviewValue(target:LayerOpacityTarget):Double?=
        layerOpacityEdit?.takeIf{it.target==target&&document===it.baseline}?.value
    internal fun finishLayerOpacityEdit(edit:LayerOpacityEdit):Boolean{
        if(layerOpacityEdit!==edit||document!==edit.baseline){
            cancelLayerOpacityEdit(edit);reportError("The drawing changed. Adjust opacity again.");return false
        }
        layerOpacityEdit=null
        if(edit.candidate==edit.baseline)return true
        return commit(edit.candidate)
    }
    internal fun cancelLayerOpacityEdit(edit:LayerOpacityEdit){
        if(layerOpacityEdit===edit)layerOpacityEdit=null
    }
    /** Folder disclosure is project metadata, not visibility. Preserve it through GDRAW/PSD. */
    fun setLayerFolderExpanded(id:String,expanded:Boolean):Boolean{
        val f=document.activeFrame;val folders=f.layerFolders.orEmpty();val at=folders.indexOfFirst{it.id==id};if(at<0)return false
        if((folders[at].collapsed!=true)==expanded)return false
        return commit(onFrame(f.copy(layerFolders=folders.toMutableList().apply{set(at,get(at).copy(collapsed=if(expanded)null else true))})))
    }
    fun moveLayerToFolder(layerId:String,folderId:String?):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty()
        val target=frame.layers.find{it.id==layerId}?:return false
        if(folderId!=null&&folders.none{it.id==folderId})return false
        if(AdvancedLayerTree.locked(target,frame)||AdvancedLayerTree.ancestors(folderId,folders).any{it.locked}){reportError("Unlock the layer and destination group first.");return false}
        val remaining=frame.layers.filterNot{it.id==layerId}.toMutableList()
        val position=if(folderId==null)remaining.size else{
            val descendants=AdvancedLayerTree.descendants(folderId,folders)
            val last=remaining.indexOfLast{it.folderId!=null&&it.folderId in descendants}
            if(last>=0)last+1 else folders.first{it.id==folderId}.order.coerceIn(0,remaining.size)
        }
        remaining.add(position,target.copy(folderId=folderId,group=AdvancedLayerTree.path(folderId,folders)))
        cancel();return commit(onFrame(frame.copy(layers=remaining)))
    }
    fun removeLayerFolder(id:String):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty();val f=folders.find{it.id==id}?:return false
        if(f.locked||AdvancedLayerTree.ancestors(f.parentId,folders).any{it.locked}){reportError("Unlock this group before removing it.");return false}
        val next=folders.filterNot{it.id==id}.map{if(it.parentId==id)it.copy(parentId=f.parentId)else it}
        val layers=frame.layers.map{if(it.folderId==id)it.copy(folderId=f.parentId,group=AdvancedLayerTree.path(f.parentId,next))else it}
        return commit(onFrame(frame.copy(layerFolders=next.takeIf{it.isNotEmpty()},layers=AdvancedLayerTree.rewritePaths(layers,next))))
    }
    fun reorderLayerFolder(id:String,index:Int):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty();val f=folders.find{it.id==id}?:return false
        if(index !in 0..frame.layers.size||f.locked||AdvancedLayerTree.ancestors(f.parentId,folders).any{it.locked})return false
        val memberIds=AdvancedLayerTree.descendants(id,folders)
        val moving=frame.layers.filter{it.folderId!=null&&it.folderId in memberIds}
        val remain=frame.layers.filterNot{it.folderId!=null&&it.folderId in memberIds}.toMutableList()
        val position=index.coerceIn(0,remain.size);remain.addAll(position,moving)
        val next=folders.map{if(it.id==id)it.copy(order=position)else it}
        return commit(onFrame(frame.copy(layers=remain,layerFolders=next)))
    }
    fun setLayerClipping(id:String,enabled:Boolean):Boolean{
        val frame=document.activeFrame;val layer=frame.layers.find{it.id==id}?:return false
        if(AdvancedLayerTree.locked(layer,frame)){reportError("Unlock the layer first.");return false}
        if(enabled){
            val index=frame.layers.indexOfFirst{it.id==id}
            val siblings=frame.layers.take(index).filter{it.folderId==layer.folderId}
            if(siblings.none{it.clippingMask!=true}){reportError("A clipping mask needs a lower base layer in the same group.");return false}
        }
        return commit(onLayer(layer.copy(clippingMask=enabled.takeIf{it})))
    }
    fun setLayerAlphaLock(id:String,enabled:Boolean):Boolean{
        val layer=document.activeFrame.layers.find{it.id==id}?:return false
        if(AdvancedLayerTree.locked(layer,document.activeFrame)){reportError("Unlock the layer first.");return false}
        return commit(onLayer(layer.copy(alphaLock=enabled.takeIf{it})))
    }
    /** Native renderer supplies the actual merged PNG for the very same
     * immutable layer plan. One history entry preserves every original. */
    fun mergeLayers(operation:String,layerIds:List<String>,pngBase64:String):Boolean{
        val plan=runCatching{AdvancedLayerTree.mergePlan(document,operation)}.getOrElse{reportError(it.message?:"Cannot merge layers.");return false}
        if(plan.layerIds!=layerIds||DrawingEditRaster.dimensions(pngBase64)!=(document.width to document.height)){reportError("The layer selection changed or the merged PNG does not match the full paper resolution.");return false}
        val frame=document.activeFrame
        val image=DrawingObject(kind="image",toolId="import.image",shape="merged-layer",points=listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)),imageBase64=pngBase64)
        val merged=DrawingLayer(name=plan.name.takeCompleteGraphemes(120),objects=listOf(image),folderId=plan.retainedFolderId,group=AdvancedLayerTree.path(plan.retainedFolderId,frame.layerFolders.orEmpty()))
        val rest=frame.layers.filterNot{it.id in layerIds}.toMutableList()
        val position=if(operation=="down")frame.layers.indexOfFirst{it.id==layerIds.first()}.coerceIn(0,rest.size)else rest.size
        rest.add(position,merged)
        val next=frame.copy(layers=rest,layerFolders=if(operation=="flatten")null else frame.layerFolders)
        val proposed=onFrame(next,merged.id)
        return commit(proposed)
    }
    private fun activeBrushTool(id:String)=if(id=="diagram.note")"shape.rectangle" else id
    fun reportError(message:String){lastError=message.take(240)}
    fun clearReportedError(){lastError=null}
    private var advancedPolygonVertices:List<DrawingPoint> = emptyList()
    var advancedSelectionSettings=AdvancedSelectionSettings(antiAlias=initial.advancedSelectionAntiAlias==true)
        private set
    var advancedSelectionActive=false
        private set
    fun setAdvancedSelection(mode:String?=null,combine:String?=null,tolerance:Int?=null,feather:Double?=null,antiAlias:Boolean?=null):Boolean{
        val before=advancedSelectionSettings
        val next=before.copy(mode=mode?:before.mode,combine=combine?:before.combine,tolerance=tolerance?:before.tolerance,feather=feather?:before.feather,antiAlias=antiAlias?:before.antiAlias)
        if(!next.isValid()){reportError("Invalid advanced selection settings.");return false}
        if(next.antiAlias!=before.antiAlias)preferences(document.copy(advancedSelectionAntiAlias=next.antiAlias.takeIf{it}))
        clearAdvancedMeasurement();if(next.mode!=before.mode)advancedPolygonVertices=emptyList();advancedSelectionSettings=next;advancedSelectionActive=true;toolId="select.lasso";return true
    }
    fun finishAdvancedSelectionGesture():List<DrawingPoint>{
        if(!advancedSelectionActive)return emptyList();val points=gesture.toList();cancel()
        if(advancedSelectionSettings.mode!="polygon"||points.isEmpty())return points
        if(points.size>2){val polygon=advancedPolygonVertices+points;advancedPolygonVertices=emptyList();return polygon}
        val point=points.last();val first=advancedPolygonVertices.firstOrNull()
        if(advancedPolygonVertices.size>=3&&first!=null&&hypot(point.x-first.x,point.y-first.y)<.035){val polygon=advancedPolygonVertices;advancedPolygonVertices=emptyList();return polygon}
        if(advancedPolygonVertices.size<512)advancedPolygonVertices=advancedPolygonVertices+point
        return emptyList()
    }
    fun applyAdvancedSelection(candidate:DrawingRasterSelection):Boolean{
        if(!candidate.isValid())return false
        val options=advancedSelectionSettings
        if(rasterSelection==null&&options.combine in setOf("subtract","intersect")){reportError("Make an initial selection first.");return false}
        val next=runCatching{AdvancedSelection.prepare(rasterSelection,candidate,options)}.getOrElse{reportError(it.message?:"Could not refine selection.");return false}
        return installAdvancedSelection(rasterSelection,options,next)
    }
    fun installAdvancedSelection(expected:DrawingRasterSelection?,options:AdvancedSelectionSettings,result:DrawingRasterSelection?):Boolean{
        if(!advancedSelectionActive||rasterSelection!==expected||advancedSelectionSettings!=options||result?.isValid()==false)return false
        clearSelection();rasterSelection=result;lastError=null;return true
    }
    fun invertAdvancedSelection():Boolean{
        val current=rasterSelection?:run{reportError("Select a region first.");return false};rasterSelection=AdvancedSelection.invert(current);lastError=null;return true
    }
    fun refineAdvancedSelection(feather:Double=0.0,expand:Int=0):Boolean{
        val current=rasterSelection?:run{reportError("Select a region first.");return false}
        if(!feather.isFinite()||feather !in 0.0..64.0||expand !in -64..64)return false
        val expanded=AdvancedSelection.expand(current,expand)
        if(expanded==null){rasterSelection=null;return true}
        rasterSelection=AdvancedSelection.feather(expanded,feather.roundToInt());lastError=null;return true
    }
    fun setLayerMaskFromAdvancedSelection(base64:String,replacePolygon:Boolean=false):Boolean{
        val layer=document.activeLayer
        if(rasterSelection==null){reportError("Select a region before editing the layer mask.");return false}
        if(!layerEditable(layer)){reportError(layerEditError(layer));return false}
        if(!validRasterMask(base64)||rasterSelection?.let{it.width==document.width&&it.height==document.height}==true&&DrawingEditRaster.dimensions(base64)!=(document.width to document.height)){reportError("Invalid selection alpha mask or paper resolution.");return false}
        return commit(onLayer(layer.copy(rasterMaskBase64=base64,mask=if(replacePolygon)emptyList()else layer.mask)))
    }
    var rasterSelection:DrawingRasterSelection?=null
        private set
    fun setRasterSelection(value:DrawingRasterSelection):Boolean {
        if(!value.isValid())return false
        clearSelection();rasterSelection=value;return true
    }
    fun refineRasterSelection(radius:Int):Boolean {
        val current=rasterSelection ?:run{reportError("Select a pixel region with Magic Wand first");return false}
        val next=if(current.isBinary)DrawingPixelTools.refineSelection(current,radius)else AdvancedSelection.expand(current,radius) ?:run{reportError("The selected area would be empty or exceed the refine limit");return false}
        rasterSelection=next;return true
    }
    fun deleteRasterSelection(base64:String):Boolean{
        if(rasterSelection==null){reportError("Select a pixel region first");return false}
        val layer=document.activeLayer
        if(!layerEditable(layer)){reportError(layerEditError(layer));return false}
        if(!validRasterMask(base64)){reportError("Invalid raster selection mask");return false}
        val result=commit(onLayer(layer.copy(rasterMaskBase64=base64)))
        if(result)clearSelection();return result
    }
    /** Atomic non-destructive pixel lift. Cut remains an alpha-only erasing
     * mark beneath the editable image; original vector content is retained. */
    fun liftRasterSelection(cutBase64:String,imageBase64:String,topLeft:DrawingPoint,bottomRight:DrawingPoint):Boolean{
        if(rasterSelection==null){reportError("Select a pixel region first");return false}
        val layer=document.activeLayer
        if(!DrawingEditRaster.fits(document.width,document.height)||!AdvancedLayerTree.canLiftPixels(layer,document.activeFrame)){reportError("Lift requires a bounded visible unlocked layer with no clipping-mask or Alpha Lock dependencies.");return false}
        val cutSize=DrawingEditRaster.dimensions(cutBase64);val imageSize=DrawingEditRaster.dimensions(imageBase64)
        if(cutSize==null||cutSize!=imageSize||!DrawingEditRaster.fits(cutSize.first,cutSize.second)){reportError("The selected artwork exceeds the editable PNG limit or mismatches its cut.");return false}
        if(rasterSelection?.width==document.width&&rasterSelection?.height==document.height &&
            (!topLeft.isValid()||!bottomRight.isValid()||kotlin.math.abs((bottomRight.x-topLeft.x)*document.width-cutSize.first)>1e-6||kotlin.math.abs((bottomRight.y-topLeft.y)*document.height-cutSize.second)>1e-6)){
            reportError("The lift PNG must match original paper pixels.");return false
        }
        val bounds=listOf(topLeft,bottomRight)
        val cut=DrawingObject(kind="image",toolId="select.magic",shape="region-cut",points=bounds,imageBase64=cutBase64)
        val lifted=DrawingObject(kind="image",toolId="select.magic",shape="region-lift",points=bounds,imageBase64=imageBase64,liftOrigin=bounds.takeIf{rasterSelection?.isBinary==false})
        if(!cut.isValid()||!lifted.isValid()){reportError("The selected artwork has invalid bounds");return false}
        if(!objects(layer.objects+listOf(cut,lifted)))return false
        clearSelection();selection=setOf(lifted.id);cancel();toolId="transform.move";advancedSelectionActive=false;return true
    }
    fun setLayerEffect(effect:String,amount:Double=1.0):Boolean{
        if(effect=="learned-denoise"&&max(document.width,document.height)>2048){reportError("Learned Denoise supports paper up to 2048 pixels. Resize the paper first.");return false}
        val layer=document.activeLayer
        if(!layerEditable(layer)){reportError(layerEditError(layer));return false}
        return effect in drawingLayerEffects&&validNumber(amount,0.0,1.0)&&commit(onLayer(layer.copy(effect=effect.takeUnless{it=="none"},effectAmount=amount.takeUnless{effect=="none"})))
    }
    fun setResolution(dpi:Int):Boolean = commit(document.copy(resolutionDpi=dpi))
    fun setTransparentPaper(value:Boolean):Boolean = commit(document.copy(transparentPaper=value))
    fun addSwatch(color:String):Boolean {
        if(!validDrawingColor(color))return false
        val c=color.uppercase(java.util.Locale.ROOT);val next=(document.swatches.orEmpty()+c).distinct()
        if(next.size>64)return false
        preferences(document.copy(swatches=next));return true
    }
    fun removeSwatch(color:String):Boolean{
        preferences(document.copy(swatches=document.swatches.orEmpty().filterNot{it.equals(color,true)}));return true
    }
    fun setGestureSettings(fingerDrawing:Boolean?=null,twoFingerUndo:Boolean?=null):Boolean{
        val configured=document.advancedInputSettings?.let{old->old.copy(fingerDrawing=fingerDrawing?:old.fingerDrawing,twoFingerTap=when(twoFingerUndo){true->"undo";false->if(old.twoFingerTap=="undo")"none" else old.twoFingerTap;null->old.twoFingerTap})}
        preferences(document.copy(fingerDrawing=fingerDrawing?:document.fingerDrawing,twoFingerUndo=twoFingerUndo?:document.twoFingerUndo,advancedInputSettings=configured));return true
    }
    fun saveWorkspacePreset(name:String):Boolean{
        val p=DrawingWorkspacePreset(name=name.trim(),brush=brush,secondaryColor=document.secondaryColor,guide=document.guide,
            fingerDrawing=document.fingerDrawing,twoFingerUndo=document.twoFingerUndo)
        val list=document.workspacePresets.orEmpty()
        if(!p.isValid()||list.size>=32)return false
        preferences(document.copy(workspacePresets=list+p));return true
    }
    fun applyWorkspacePreset(id:String):Boolean{
        val p=document.workspacePresets.orEmpty().find{it.id==id}?:return false
        // Restore studio settings, not artwork, layer visibility, or canvas dimensions.
        cancel();toolId=activeBrushTool(p.brush.toolId)
        preferences(document.copy(brush=p.brush,secondaryColor=p.secondaryColor,guide=p.guide,
            fingerDrawing=p.fingerDrawing,twoFingerUndo=p.twoFingerUndo,advancedInputSettings=document.advancedInputSettings?.let{old->old.copy(fingerDrawing=p.fingerDrawing!=false,twoFingerTap=if(p.twoFingerUndo==true)"undo" else if(old.twoFingerTap=="undo")"none" else old.twoFingerTap)}));return true
    }
    fun deleteWorkspacePreset(id:String):Boolean{
        preferences(document.copy(workspacePresets=document.workspacePresets.orEmpty().filterNot{it.id==id}));return true
    }
    /** The transient move is drawn without altering persistence or history.
     * On release the same clamped translation becomes one Undo operation. */
    val displayDocument:DrawingDocument get() {
        layerOpacityEdit?.takeIf{document===it.baseline}?.let{return it.candidate}
        diagramDraft?.let{g->runCatching{AdvancedDiagramState.normalized(g,document.width,document.height)}.getOrNull()?.let{return onLayer(document.activeLayer.copy(advancedDiagramGraph=it))}}
        preview?.let{mark->val copies=mirroredMarks(mark).drop(1);if(copies.isNotEmpty())return onLayer(document.activeLayer.copy(objects=document.activeLayer.objects+copies))}
        if(DrawingCatalog.find(toolId)?.kind!="transform" || gesture.size<2 || selection.isEmpty())return document
        val first=gesture.first();val last=gesture.last()
        return translatePreview(last.x-first.x,last.y-first.y) ?: document
    }
    private fun commit(proposed:DrawingDocument):Boolean {
        val value=pruneAnimation(proposed).normalizedPaperSchema();lastError=null
        if(value==document) return true
        if(!value.isValid()){lastError="Drawing limit reached or this operation is outside the canvas";return false}
        val changedLayer=value.activeLayerId!=document.activeLayerId || value.activeFrameId!=document.activeFrameId || value.width!=document.width || value.height!=document.height
        past.addLast(document)
        while(past.size>32) past.removeFirst()
        future.clear(); document=value
        if(changedLayer)clearSelection() else selection=selection.intersect(document.activeLayer.objects.map { it.id }.toSet())
        return true
    }
    private fun preferences(value:DrawingDocument) {
        if(value.brush.isValid()&&validDrawingColor(value.secondaryColor)&&value.presets.size<=64&&value.presets.all{it.isValid()}&&
            value.favorites.size<=128&&value.recent.size<=24&&value.advancedBrushState?.isValid()!=false&&value.advancedColourState?.isValid()!=false&&value.frames.any{it.id==value.activeFrameId&&it.layers.any{l->l.id==value.activeLayerId}})document=value.copy(advancedToolPresetState=value.advancedToolPresetState?.let{state->val ids=toolPresetTargets(state,value.advancedBrushState?:AdvancedBrushState());state.copy(shortcuts=state.shortcuts?.filterValues{it in ids},tags=state.tags?.filterKeys{it in ids}?.takeIf{it.isNotEmpty()})}).normalizedPaperSchema()
    }
    private fun preservePreferences(value:DrawingDocument)=value.copy(brush=document.brush,presets=document.presets,
        favorites=document.favorites,recent=document.recent,secondaryColor=document.secondaryColor,swatches=document.swatches,
        workspacePresets=document.workspacePresets,fingerDrawing=document.fingerDrawing,twoFingerUndo=document.twoFingerUndo,advancedBrushState=document.advancedBrushState,advancedColourState=document.advancedColourState,advancedMaterialFavorites=document.advancedMaterialFavorites,advancedToolPresetState=document.advancedToolPresetState,advancedInputSettings=document.advancedInputSettings,advancedSelectionAntiAlias=document.advancedSelectionAntiAlias).normalizedPaperSchema()
    fun replaceDocument(value:DrawingDocument) {
        require(value.isValid()); document=value; toolId=activeBrushTool(value.brush.toolId);advancedSelectionSettings=AdvancedSelectionSettings(antiAlias=value.advancedSelectionAntiAlias==true); advancedSelectionActive=false;clearAdvancedMeasurement();past.clear();future.clear();advancedPast.clear();advancedFuture.clear();clearSelection();cancel()
    }
    fun undo():Boolean {
        cancel(); if(past.isEmpty()) return false
        future.addLast(document);document=preservePreferences(past.removeLast());clearSelection();return true
    }
    fun redo():Boolean {
        cancel();if(future.isEmpty()) return false
        past.addLast(document);document=preservePreferences(future.removeLast());clearSelection();return true
    }
    fun selectTool(id:String):Boolean {
        val tool=DrawingCatalog.find(id) ?: return false
        cancel()
        if(tool.kind!="action"){toolId=id;advancedSelectionActive=false;advancedPolygonVertices=emptyList();clearAdvancedMeasurement()}
        val nextBrush=if(tool.kind in setOf("stroke","erase","blend","shape","path","stamp","fill","gradient"))
            brush.copy(toolId=id,advancedBrush=null) else brush
        preferences(document.copy(brush=nextBrush,recent=(listOf(id)+document.recent.filter { it!=id }).take(24)))
        return true
    }
    fun recordToolUse(id:String):Boolean {
        if(DrawingCatalog.find(id)==null)return false
        preferences(document.copy(recent=(listOf(id)+document.recent.filter { it!=id }).take(24)))
        return true
    }
    fun setBrush(size:Double?=null,opacity:Double?=null,smoothing:Double?=null,color:String?=null,pressure:Boolean?=null,tilt:Boolean?=null) {
        val old=brush.advancedBrush
        val advanced=old?.copy(size=size?:old.size,opacity=opacity?:old.opacity,smoothing=smoothing?:old.smoothing)
        val state=document.advancedBrushState
        val linked=if(old!=null&&state!=null&&state.selectedProfile.settings==old&&advanced!=old)state.copy(draftSettings=advanced)else state
        val colourState=document.advancedColourState
        val canonical=if(colourState!=null&&color!=null)AdvancedColourMath.canonical(color)?:color else color
        val recorded=if(colourState!=null&&canonical!=null&&!canonical.equals(brush.color,true))colourState.recording(canonical)else colourState
        preferences(document.copy(brush=brush.copy(size=size ?: brush.size,opacity=opacity ?: brush.opacity,
            smoothing=smoothing ?: brush.smoothing,color=canonical ?: brush.color,pressure=pressure ?: brush.pressure,tilt=tilt ?: brush.tilt,advancedBrush=advanced),
            advancedBrushState=linked,advancedColourState=recorded))
    }
    fun setSecondaryColor(color:String)=preferences(document.copy(secondaryColor=color))
    fun toggleFavorite(id:String) {
        if(DrawingCatalog.find(id)==null)return
        preferences(document.copy(favorites=if(id in document.favorites) document.favorites-id else document.favorites+id))
    }
    fun savePreset(name:String):Boolean {
        val value=brush.copy(id=drawingId(),name=name.trim())
        if(!value.isValid() || document.presets.size==64)return false
        preferences(document.copy(presets=document.presets+value));return true
    }
    fun applyPreset(id:String):Boolean {
        val p=document.presets.find { it.id==id } ?: return false
        toolId=activeBrushTool(p.toolId);preferences(document.copy(brush=p));return true
    }
    fun deletePreset(id:String)=preferences(document.copy(presets=document.presets.filterNot { it.id==id }))
    fun setTitle(title:String)=commit(document.copy(title=title.trim().ifEmpty { "Untitled Drawing" }.takeCompleteGraphemes(240)))
    fun setBackground(color:String)=commit(document.copy(background=color))
    fun setCanvasSize(width:Int,height:Int):Boolean{
        if(document.advancedGuideState?.let{runCatching{it.paths(width,height)}.isFailure}==true){reportError("Increase guide spacing before resizing this paper.");return false}
        if(document.frames.any{f->f.layers.any{!AdvancedEffectLimits.layer(width,height,it)}}){
            reportError("Remove effects or materials that exceed the new paper’s processing limits before resizing.");return false
        }
        return commit(document.copy(width=width,height=height))
    }
    fun setPaperTexture(enabled:Boolean)=commit(document.copy(paperTexture=enabled))
    fun setGuide(guide:DrawingGuide)=commit(document.copy(guide=guide,advancedGuideState=null))
    fun setOnionSkin(enabled:Boolean)=commit(document.copy(onionSkin=enabled))
    private fun onFrame(frame:DrawingFrame,newLayerId:String=document.activeLayerId)=document.copy(
        frames=document.frames.map { if(it.id==frame.id)frame else it },activeLayerId=newLayerId)
    private fun onLayer(layer:DrawingLayer) = onFrame(document.activeFrame.copy(layers=document.activeFrame.layers.map {
        if(it.id==layer.id)layer else it }))
    private fun objects(values:List<DrawingObject>):Boolean {
        val layer=document.activeLayer
        if(!layerEditable(layer)){lastError=layerEditError(layer);return false}
        val existing=layer.objects.map{it.id}.toSet()
        if(layer.alphaLock==true&&values.any{it.id !in existing&&(it.kind=="erase"||it.shape=="region-cut")}){
            reportError("Turn off Alpha Lock before erasing or cutting pixels.");return false
        }
        val next=if(layer.alphaLock==true)values.map{if(it.id !in existing)it.copy(alphaLocked=true)else it}else values
        val paths=next.filter{it.kind=="path"}.associateBy{it.id}
        val linked=next.map{o->val id=o.advancedTextPathObjectId?:return@map o;val source=paths[id]?:return@map o.copy(advancedTextPathObjectId=null)
            val region=source.vectorRegion?:if(source.points.size>=2&&source.toolId!="path.curve")GeometryRegion(listOf(GeometryPath(source.points.map{GeometryNode(GeometryPoint(it.x,it.y))},source.shape=="svg-fill")))else null
            if(region!=null)o.copy(advancedTextPath=GeometryRegion(listOf(region.contours.first())))else o}
        return commit(onLayer(layer.copy(objects=linked)))
    }
    fun addAdvancedLayer(name:String="Layer",folderId:String?=null):Boolean{
        val frame=document.activeFrame;val folders=frame.layerFolders.orEmpty()
        if(folderId!=null&&folders.none{it.id==folderId})return false
        if(AdvancedLayerTree.ancestors(folderId,folders).any{it.locked}){reportError("Unlock the destination group first.");return false}
        val layer=DrawingLayer(name=if(name=="Layer")"Layer ${frame.layers.size+1}" else name.trim().takeCompleteGraphemes(120),folderId=folderId,group=AdvancedLayerTree.path(folderId,folders))
        val layers=frame.layers.toMutableList();val members=folderId?.let{AdvancedLayerTree.descendants(it,folders)}.orEmpty()
        val last=layers.indexOfLast{it.folderId in members};val position=if(folderId==null)layers.size else if(last>=0)last+1 else folders.first{it.id==folderId}.order.coerceIn(0,layers.size)
        layers.add(position,layer);return commit(onFrame(frame.copy(layers=layers),layer.id))
    }
    fun addLayer(name:String="Layer"):Boolean {
        val parent=document.activeLayer.folderId
        if(AdvancedLayerTree.ancestors(parent,document.activeFrame.layerFolders.orEmpty()).any{it.locked}){reportError("Unlock the group before adding a layer.");return false}
        val l=DrawingLayer(name=if(name=="Layer") "Layer ${document.activeFrame.layers.size+1}" else name.trim().takeCompleteGraphemes(120),folderId=parent,group=AdvancedLayerTree.path(parent,document.activeFrame.layerFolders.orEmpty()))
        return commit(onFrame(document.activeFrame.copy(layers=document.activeFrame.layers+l),l.id))
    }
    fun selectLayer(id:String):Boolean {
        if(document.activeFrame.layers.none { it.id==id })return false
        cancel();clearSelection();preferences(document.copy(activeLayerId=id));return true
    }
    fun removeLayer(id:String):Boolean {
        val ls=document.activeFrame.layers
        if(ls.size<=1){lastError="Keep at least one layer";return false}
        if(ls.none { it.id==id })return false
        if(AdvancedLayerTree.locked(ls.first { it.id==id },document.activeFrame)){lastError="Unlock the layer or its group before deleting";return false}
        val rest=ls.filterNot { it.id==id }
        return commit(onFrame(document.activeFrame.copy(layers=rest),if(document.activeLayerId==id)rest.last().id else document.activeLayerId))
    }
    fun duplicateLayer():Boolean {
        val current=document.activeLayer
        val copy=current.copy(id=drawingId(),name=(current.name+" copy").takeCompleteGraphemes(120),locked=false,
            objects=current.objects.map { it.copy(id=drawingId()) })
        return commit(onFrame(document.activeFrame.copy(layers=document.activeFrame.layers+copy),copy.id))
    }
    fun setLayer(id:String,name:String?=null,visible:Boolean?=null,locked:Boolean?=null,opacity:Double?=null,blendMode:String?=null):Boolean {
        val old=document.activeFrame.layers.find { it.id==id } ?:return false
        cancel()
        return commit(onLayer(old.copy(name=name?.trim()?.takeCompleteGraphemes(120) ?: old.name,visible=visible ?: old.visible,
            locked=locked ?:old.locked,opacity=opacity ?:old.opacity,blendMode=blendMode ?:old.blendMode)))
    }
    fun reorderLayer(id:String,index:Int):Boolean {
        val ls=document.activeFrame.layers.toMutableList()
        val old=ls.indexOfFirst { it.id==id }
        if(old<0 || index !in ls.indices)return false
        ls.add(index,ls.removeAt(old));return commit(onFrame(document.activeFrame.copy(layers=ls)))
    }
    fun addFrame(name:String="Frame"):Boolean {
        val f=DrawingFrame(name=if(name=="Frame")"Frame ${document.frames.size+1}" else name.trim().takeCompleteGraphemes(120))
        return commit(document.copy(frames=document.frames+f,activeFrameId=f.id,activeLayerId=f.layers.first().id))
    }
    private fun copiedFrame(source:DrawingFrame):Pair<DrawingFrame,Map<String,String>>?{
        // Legacy frame IDs are layer-scoped; timeline IDs are global. Preserve
        // valid legacy layer-local references, and never guess across layers.
        val occurrences=source.layers.flatMap{it.objects}.groupingBy{it.id}.eachCount()
        val localIds=source.layers.associate{layer->layer.id to layer.objects.associate{it.id to drawingId()}}
        val uniqueIds=localIds.values.flatMap{it.entries}.filter{occurrences[it.key]==1}.associate{it.key to it.value}
        val layerIds=source.layers.associate{it.id to drawingId()}
        val folderIds=source.layerFolders.orEmpty().associate{it.id to drawingId()}
        // A stroke may reference a source stroke that is no longer present (historical
        // relation). Keep that genuine provenance, remapping every internal reference.
        val layers=source.layers.map{layer->
            val ids=localIds.getValue(layer.id)
            fun mapped(id:String)=ids[id]?:uniqueIds[id]
            val refs=layer.objects.flatMap{listOfNotNull(it.advancedTextPathObjectId,it.sourceStrokeId)}
            if(refs.any{mapped(it)==null&&(occurrences[it]?:0)>1})return null
            val graph=layer.advancedDiagramGraph?.let{g->
                val nodeIds=g.nodes.associate{it.id to drawingId()}
                g.copy(nodes=g.nodes.map{it.copy(id=nodeIds.getValue(it.id))},
                    edges=g.edges.map{it.copy(id=drawingId(),fromId=nodeIds.getValue(it.fromId),toId=nodeIds.getValue(it.toId))},
                    rootId=g.rootId?.let{nodeIds.getValue(it)})
            }
            layer.copy(id=layerIds.getValue(layer.id),folderId=layer.folderId?.let{folderIds.getValue(it)},
                objects=layer.objects.map{it.copy(id=ids.getValue(it.id),
                    advancedTextPathObjectId=it.advancedTextPathObjectId?.let(::mapped),
                    sourceStrokeId=it.sourceStrokeId?.let{old->mapped(old)?:old})},advancedDiagramGraph=graph)
        }
        val folders=source.layerFolders?.map{it.copy(id=folderIds.getValue(it.id),parentId=it.parentId?.let{old->folderIds.getValue(old)})}
        return source.copy(id=drawingId(),name=(source.name+" copy").takeCompleteGraphemes(120),layers=layers,layerFolders=folders) to layerIds
    }
    fun duplicateFrame():Boolean{
        val f=copiedFrame(document.activeFrame)?.first?:run{reportError("Frame has ambiguous artwork identifiers.");return false}
        return commit(document.copy(frames=document.frames+f,activeFrameId=f.id,activeLayerId=f.layers.last().id))
    }
    /** Append actual artwork and a real clip to the active scene in one undoable transaction. */
    fun appendAdvancedAnimationFrame(duplicate:Boolean,sourceFrameId:String?=null,initialState:AdvancedAnimationState?=null):Boolean{
        if(document.frames.size>=60){reportError("The drawing already has 60 frames.");return false}
        val source=document.frames.firstOrNull{it.id==(sourceFrameId?:document.activeFrameId)}?:return false
        val state=document.advancedAnimationState?:initialState?:run{
            var elapsed=0
            val clips=document.frames.map{frame->AdvancedFrameClip(frame.id,elapsed,frame.durationMs).also{elapsed+=frame.durationMs}}
            val scene=AdvancedAnimationScene(name="Scene 1",durationMs=elapsed,clips=clips)
            AdvancedAnimationState(listOf(scene),scene.id,fps=12,onionPrevious=1,onionNext=0,onionOpacity=.32)
        }
        if(!animationReferences(state,document)){reportError("Animation references artwork that no longer exists.");return false}
        if(document.advancedAnimationState==null&&(state.scenes.flatMap{it.clips}.map{it.frameId}.toSet()!=document.frames.map{it.id}.toSet()||
            state.scenes.any{it.tracks.isNotEmpty()||it.motionPaths.isNotEmpty()})){reportError("The new timeline must represent the existing frames.");return false}
        val copied=if(duplicate)copiedFrame(source)?:run{reportError("Frame has ambiguous artwork identifiers.");return false}else null
        val frame=copied?.first?:DrawingFrame(name="Frame ${document.frames.size+1}",durationMs=(1000.0/state.fps).roundToInt().coerceAtLeast(40))
        val scene=state.activeScene
        if(scene.durationMs+frame.durationMs>120000||scene.clips.size>=120){reportError("The scene has reached its frame or duration limit.");return false}
        val nextScene=scene.copy(durationMs=scene.durationMs+frame.durationMs,clips=scene.clips+AdvancedFrameClip(frame.id,scene.durationMs,frame.durationMs))
        val nextState=state.copy(scenes=state.scenes.map{if(it.id==scene.id)nextScene else it},playheadMs=scene.durationMs)
        val nextLayer=if(source.id==document.activeFrameId)copied?.second?.get(document.activeLayerId)?:frame.layers.last().id else frame.layers.last().id
        val next=document.copy(frames=document.frames+frame,activeFrameId=frame.id,activeLayerId=nextLayer,advancedAnimationState=nextState).normalizedPaperSchema()
        if(!next.isValid()){reportError("The animation has reached a limit or contains invalid references.");return false}
        return commit(next)
    }
    fun selectFrame(id:String):Boolean {
        val f=document.frames.find { it.id==id } ?:return false
        cancel();clearSelection();preferences(document.copy(activeFrameId=f.id,activeLayerId=f.layers.last().id));return true
    }
    fun removeFrame(id:String):Boolean {
        if(document.frames.size<=1){lastError="Keep at least one frame";return false}
        if(document.frames.none { it.id==id })return false
        val rest=document.frames.filterNot{it.id==id}
        val selected=if(document.activeFrameId==id)rest.last() else document.activeFrame
        return commit(document.copy(frames=rest,activeFrameId=selected.id,
            activeLayerId=if(selected.id==document.activeFrameId)document.activeLayerId else selected.layers.last().id))
    }
    fun setFrameDuration(ms:Int)=commit(onFrame(document.activeFrame.copy(durationMs=ms)))
    fun setFrameName(name:String)=commit(onFrame(document.activeFrame.copy(name=name.trim().takeCompleteGraphemes(120))))
    fun reorderFrame(id:String,index:Int):Boolean {
        val fs=document.frames.toMutableList(); val old=fs.indexOfFirst { it.id==id }
        if(old<0 || index !in fs.indices)return false
        fs.add(index,fs.removeAt(old));return commit(document.copy(frames=fs))
    }
    fun clearSelection(){selection=emptySet();selectionOutline=emptyList();rasterSelection=null;advancedPolygonVertices=emptyList()}
    fun selectAll(){clearSelection();selection=document.activeLayer.objects.filter { it.objectVisible!=false&&it.kind!="erase" && it.shape !in setOf("canvas","region-cut") }.map{it.id}.toSet()}
    fun deleteSelection():Boolean{
        if(rasterSelection!=null){reportError("Use the raster selection mask operation");return false}
        if(selection.isEmpty()){lastError="Select objects first";return false}
        return objects(document.activeLayer.objects.filterNot{it.id in selection})
    }
    fun applyEffect(effect:String):Boolean {
        if(effect !in setOf("none","grayscale","sepia","brightness"))return false
        return objects(document.activeLayer.objects.map { if(it.id in selection || selection.isEmpty())it.copy(effect=effect) else it })
    }
    private fun snapPoint(x:Double,y:Double):Pair<Double,Double>{
        val step=document.guide.spacing;val w=document.width.toDouble();val h=document.height.toDouble()
        return when(document.guide.kind){
            "grid"->round(x/step)*step to round(y/step)*step
            "ruler"->if(abs(x-.5)*w<abs(y-.5)*h).5 to y else x to .5
            "perspective"->{
                val px=x*w;val py=y*h;val cx=w/2;val cy=h/2
                var bestX=px;var bestY=cy;var best=abs(py-cy)
                for(i in 0..12)for(edge in listOf(0.0,h)){
                    val dx=w*i/12-cx;val dy=edge-cy
                    val t=(((px-cx)*dx+(py-cy)*dy)/(dx*dx+dy*dy)).coerceIn(0.0,1.0)
                    val qx=cx+t*dx;val qy=cy+t*dy;val distance=hypot(px-qx,py-qy)
                    if(distance<best){best=distance;bestX=qx;bestY=qy}
                }
                bestX/w to bestY/h
            }
            "isometric"->{
                val px=x*w;val py=y*h;val d=step*h;val shift=.577*px
                val up=round((py-shift+w)/d)*d-w+shift
                val down=round((py+shift+w)/d)*d-w-shift
                x to (if(abs(py-up)<abs(py-down))up else down)/h
            }
            else->x to y
        }
    }
    private fun normalized(p:DrawingPoint):DrawingPoint? {
        if(!p.x.isFinite() || !p.y.isFinite() || !p.pressure.isFinite() || !p.tilt.isFinite())return null
        val guide=document.advancedGuideState
        val useAdvanced=guide!=null&&!advancedMeasurementActive&&DrawingCatalog.find(toolId)?.kind in setOf("stroke","shape","path","stamp","gradient","erase","blend")
        val snapped=if(useAdvanced)runCatching{advancedSnap(p,guide!!)}.getOrNull()else null
        val (x,y)=if(snapped!=null)snapped.x/document.width to snapped.y/document.height else if(guide==null&&document.guide.snap && DrawingCatalog.find(toolId)?.kind in setOf("stroke","shape","path","stamp","gradient","erase","blend"))
            snapPoint(p.x,p.y) else p.x to p.y
        val active=gestureBrush?:brush
        val time=if(active.advancedBrush!=null)p.elapsedMs?.takeIf{validNumber(it,0.0,3600000.0)}else null
        return DrawingPoint(x.coerceIn(0.0,1.0),y.coerceIn(0.0,1.0),if(active.pressure&&document.advancedInputSettings?.pressureEnabled!=false)p.pressure.coerceIn(0.0,1.0) else 1.0,
            if(active.tilt)p.tilt.coerceIn(0.0,1.0) else 0.0,time)
    }
    fun begin(point:DrawingPoint,sampledColor:String?=null):Boolean {
        cancel();lastError=null
        val kind=DrawingCatalog.find(toolId)?.kind ?: return false
        if(advancedMeasurementActive||advancedSelectionActive){val p=normalized(point)?:return false;gesture.add(p);return true}
        prepareObjectSnap();if(document.advancedGuideState?.symmetry?.let{it!="none"}==true)mirrorIds=List(3){drawingId()}
        if(kind=="stroke"&&brush.advancedBrush!=null)gestureBrush=if(document.advancedInputSettings?.pressureEnabled==false)brush.copy(advancedBrush=brush.advancedBrush?.copy(pressureEnabled=false))else brush
        val p=normalized(point) ?: return false
        if(kind !in setOf("pick","select") && !layerEditable()){lastError=layerEditError();return false}
        if(kind=="erase"&&document.activeLayer.alphaLock==true){reportError("Turn off Alpha Lock before erasing.");return false}
        if(kind=="pick"){sampleColor(p)?.let{setBrush(color=it)}; return true}
        if(kind=="fill")return fillAt(p)
        if(kind=="select" && toolId=="select.magic"){reportError("Magic Wand needs rendered pixels");return false}
        if(kind=="select")clearSelection()
        if(kind=="transform"&&rasterSelection!=null){reportError("Select editable objects to transform; use Magic Wand selection for layer masks.");return false}
        if(kind=="transform" && selection.isEmpty()){
            selection=topObject(p,activeOnly=true)?.takeIf{it.shape!="canvas"}?.let{setOf(it.id)} ?:emptySet()
            if(selection.isEmpty()){lastError="Select artwork to move";return false}
        }
        if(kind !in setOf("select","transform"))clearSelection()
        blendSample=sampledColor?.takeIf(::validDrawingColor);gesture.add(p);updatePreview();return true
    }
    fun append(point:DrawingPoint) {
        if(gesture.isEmpty() || gesture.size>=20000)return
        val p=normalized(point) ?: return
        val last=gesture.last()
        val kind=DrawingCatalog.find(toolId)?.kind
        val next=if(kind in setOf("stroke","erase","blend") && gesture.size>1) {
            val retain=(gestureBrush?:brush).smoothing*.48
            p.copy(x=p.x*(1-retain)+last.x*retain,y=p.y*(1-retain)+last.y*retain)
        } else p
        if(hypot(next.x-last.x,next.y-last.y)<.00013 && abs(next.pressure-last.pressure)<.03)return
        gesture.add(next);updatePreview()
    }
    private fun shapeFor():String=when(toolId) {
        "diagram.connector"->"arrow";"diagram.box"->"rectangle";"diagram.ellipse"->"ellipse";"material.sticker"->"sticker";"stamp.pattern"->"pattern"
        else->toolId.substringAfter('.')
    }
    private fun updatePreview() {
        if(gesture.isEmpty())return
        val kind=DrawingCatalog.find(toolId)?.kind ?:return
        if(kind in setOf("select","transform"))return
        val pts=if(kind in setOf("shape","gradient"))listOf(gesture.first(),gesture.last()) else gesture
        val active=gestureBrush?:brush
        val color=if(kind=="blend") blendSample ?: sampleColor(gesture.first()) ?: document.background else active.color
        preview=DrawingObject(id=preview?.id ?: drawingId(),kind=kind,toolId=toolId,points=pts,color=color,size=active.size,
            opacity=active.opacity,smoothing=active.smoothing,shape=when(kind){"stroke"->if(active.advancedBrush!=null)"advanced-brush-v1" else "brush-v2";"blend"->when(toolId){"blend.soften","blend.blur"->"pixel-blur";"blend.mix"->"pixel-mix";else->"pixel-smudge"}
                "shape","stamp"->shapeFor();else->""},
            secondaryColor=document.secondaryColor,advancedBrush=if(kind=="stroke")active.advancedBrush else null,alphaLocked=document.activeLayer.alphaLock?.takeIf{it})
    }
    fun end():Boolean {
        if(advancedMeasurementActive){val first=gesture.firstOrNull()?:return false;val last=gesture.last();measuredGuidePoints=listOf(first,last);advancedMeasurement=measureAdvancedGuide(GeometryPoint(first.x*document.width,first.y*document.height),GeometryPoint(last.x*document.width,last.y*document.height));cancel();return advancedMeasurement!=null}
        if(advancedSelectionActive){reportError("The advanced selection needs the rendered canvas.");cancel();return false}
        if(gesture.isEmpty()){preview=null;return false}
        val p=gesture.toList();val obj=preview?.copy(points=preview!!.points.toList());val marks=obj?.let(::mirroredMarks).orEmpty();val kind=DrawingCatalog.find(toolId)?.kind
        cancel()
        if(kind=="select") {
            val start=p.first();val finish=p.last()
            if(p.size==1){selectionOutline=emptyList();selection=topObject(start,true)?.takeIf{it.shape!="canvas"}?.let { setOf(it.id) } ?:emptySet();return true}
            val loX=min(start.x,finish.x);val hiX=max(start.x,finish.x);val loY=min(start.y,finish.y);val hiY=max(start.y,finish.y)
            selectionOutline=if(toolId=="select.lasso" && p.size>=3)p else listOf(DrawingPoint(loX,loY),DrawingPoint(hiX,loY),DrawingPoint(hiX,hiY),DrawingPoint(loX,hiY))
            selection=document.activeLayer.objects.filter { o -> o.kind!="erase" && o.shape !in setOf("canvas","region-cut") &&
                intersects(o,selectionOutline) }.map { it.id }.toSet();return true
        }
        if(kind=="transform"){
            val proposed=translatePreview(p.last().x-p.first().x,p.last().y-p.first().y) ?:return false
            return commit(proposed)
        }
        if(obj==null)return false
        return objects(document.activeLayer.objects+marks)
    }
    fun cancel(){layerOpacityEdit=null;cancelAdvancedDiagramGesture();gesture=ArrayList();preview=null;blendSample=null;gestureBrush=null;mirrorIds=emptyList();objectSnapAnchors=emptyList();perspectiveAnchor=null}
    private fun transformedPoint(p:DrawingPoint,cx:Double,cy:Double,o:DrawingObject):DrawingPoint {
        val w=document.width.toDouble();val h=document.height.toDouble()
        val dx=(p.x-cx)*w;val dy=(p.y-cy)*h
        val x=(dx+o.skewX*dy)*o.scaleX;val y=(dy+o.skewY*dx)*o.scaleY
        val angle=o.rotation*PI/180
        return p.copy(x=cx+(x*cos(angle)-y*sin(angle))/w,y=cy+(x*sin(angle)+y*cos(angle))/h)
    }
    /** Actual selectable contour: closed vector geometry, raster/text bounds,
     * or the real open path. Include transforms in rendering paper pixels. */
    private fun geometry(o:DrawingObject):Pair<List<DrawingPoint>,Boolean> {
        o.advancedAffine?.let{affine->val raw=geometry(o.copy(advancedAffine=null));return raw.first.map(affine::map) to raw.second}
        o.vectorRegion?.let{region->val paths=runCatching{AdvancedVector.contours(region,document.width,document.height)}.getOrNull()?:return o.points to false;return paths.flatMap{it.first} to (paths.size==1&&paths.first().second)}
        if(o.shape=="canvas")return listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,0.0),DrawingPoint(1.0,1.0),DrawingPoint(0.0,1.0)) to true
        if(o.kind in setOf("shape","fill","image","text") && o.points.isNotEmpty()) {
            val a=o.points.first();val b=o.points.last()
            val cx=(a.x+b.x)/2;val cy=(a.y+b.y)/2;val rx=abs(a.x-b.x)/2;val ry=abs(a.y-b.y)/2
            if(o.kind=="text"){
                val line=o.text.lines().maxOfOrNull{it.codePointCount(0,it.length)} ?:1
                val tw=o.size*max(1,line)*.56/document.width
                val th=o.size*(.95+1.2*(o.text.lines().size-1))/document.height
                val top=a.y-if(o.fontStyle=="curve")th+o.size/document.height else th
                // Advanced text is anchored at its actual baseline alignment.
                // Shift the existing deterministic selection estimate before
                // the same physical rotation/scale/affine. Legacy left
                // geometry and width/height estimation remain unchanged.
                val left=when(o.advancedText?.alignment){"center"->a.x-tw/2;"right"->a.x-tw;else->a.x}
                return listOf(DrawingPoint(left,top),DrawingPoint(left+tw,top),DrawingPoint(left+tw,a.y+th*.25),DrawingPoint(left,a.y+th*.25))
                    .map{transformedPoint(it,a.x,a.y,o)} to true
            }
            if(o.shape in setOf("line","arrow"))return o.points.map{transformedPoint(it,cx,cy,o)} to false
            val shape=when(o.shape){
                "ellipse","triangle","polygon"->{
                    val n=when(o.shape){"triangle"->3;"polygon"->6;else->32}
                    (0 until n).map{i->val t=i*2*PI/n-PI/2;DrawingPoint(cx+cos(t)*rx,cy+sin(t)*ry)}
                }
                else->listOf(DrawingPoint(cx-rx,cy-ry),DrawingPoint(cx+rx,cy-ry),DrawingPoint(cx+rx,cy+ry),DrawingPoint(cx-rx,cy+ry))
            }
            return shape.map{transformedPoint(it,cx,cy,o)} to true
        }
        return o.points to (o.kind=="path"&&o.shape=="svg-fill")
    }
    private fun bounds(o:DrawingObject):DoubleArray {
        val pts=geometry(o).first
        val px=o.size/document.width/2;val py=o.size/document.height/2
        return doubleArrayOf(pts.minOf{it.x}-px,pts.minOf{it.y}-py,pts.maxOf{it.x}+px,pts.maxOf{it.y}+py)
    }
    private fun intersects(o:DrawingObject,region:List<DrawingPoint>):Boolean {
        if(region.size<3||o.objectVisible==false)return false
        o.vectorRegion?.let{vector->
            val paths=runCatching{AdvancedVector.contours(vector,document.width,document.height)}.getOrNull()?:return false
            val boundary=(region+region.first()).zipWithNext()
            if(region.any{hit(it,o)})return true
            return paths.any{(pts,closed)->pts.any{insidePolygon(it,region)}||(if(closed)pts+pts.first()else pts).zipWithNext().any{(a,b)->boundary.any{(c,d)->segmentsCross(a,b,c,d)}}}
        }
        val (geom,closed)=geometry(o);if(geom.isEmpty())return false
        if(geom.any{insidePolygon(it,region)})return true
        if(region.any{hit(it,o)})return true
        if(closed&&region.any{insidePolygon(it,geom)})return true
        fun edges(points:List<DrawingPoint>,loop:Boolean)=if(loop&&points.size>1)(points+points.first()).zipWithNext()else points.zipWithNext()
        val boundary=edges(region,true)
        return edges(geom,closed).any{(a,b)->boundary.any{(c,d)->segmentsCross(a,b,c,d)}}
    }
    private fun segmentsCross(a:DrawingPoint,b:DrawingPoint,c:DrawingPoint,d:DrawingPoint):Boolean {
        val eps=1e-9
        fun side(p:DrawingPoint,q:DrawingPoint,r:DrawingPoint)=(q.x-p.x)*(r.y-p.y)-(q.y-p.y)*(r.x-p.x)
        fun on(p:DrawingPoint,q:DrawingPoint,r:DrawingPoint)=r.x>=min(p.x,q.x)-eps&&r.x<=max(p.x,q.x)+eps&&
            r.y>=min(p.y,q.y)-eps&&r.y<=max(p.y,q.y)+eps
        val u=side(a,b,c);val v=side(a,b,d);val w=side(c,d,a);val z=side(c,d,b)
        if(abs(u)<=eps&&on(a,b,c)||abs(v)<=eps&&on(a,b,d)||abs(w)<=eps&&on(c,d,a)||abs(z)<=eps&&on(c,d,b))return true
        return (u>eps&&v< -eps||u< -eps&&v>eps)&&(w>eps&&z< -eps||w< -eps&&z>eps)
    }
    private fun insidePolygon(p:DrawingPoint,vertices:List<DrawingPoint>):Boolean {
        if(vertices.size<3)return false
        var inside=false;var j=vertices.lastIndex
        for(i in vertices.indices){val a=vertices[i];val b=vertices[j]
            if((a.y>p.y)!=(b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x)inside=!inside
            j=i
        }
        return inside
    }
    private fun hit(p:DrawingPoint,o:DrawingObject):Boolean {
        if(o.objectVisible==false)return false
        o.advancedAffine?.let{return hit(it.inverse().map(p),o.copy(advancedAffine=null))}
        if(o.vectorRegion!=null&&o.advancedVectorStyle!=null)return AdvancedVector.hit(o.vectorRegion,o.advancedVectorStyle,p,document.width,document.height)
        val b=bounds(o)
        if(o.kind=="path"&&o.shape=="svg-fill")return insidePolygon(p,o.points)
        if(o.kind in setOf("fill","shape") && o.points.size==2 && o.shape in setOf("rectangle","ellipse","triangle","polygon")){
            val aa=o.points[0];val bb=o.points[1];val cx=(aa.x+bb.x)/2;val cy=(aa.y+bb.y)/2
            val rx=abs(bb.x-aa.x)/2;val ry=abs(bb.y-aa.y)/2
            if(rx<=0 || ry<=0)return false
            // Invert the exact centered Android/iOS render transform R * S * Sh
            // in paper pixels, preserving the non-square canvas aspect ratio.
            val angle=-o.rotation*PI/180
            val px=(p.x-cx)*document.width;val py=(p.y-cy)*document.height
            val x=(px*cos(angle)-py*sin(angle))/o.scaleX
            val y=(px*sin(angle)+py*cos(angle))/o.scaleY
            val det=1-o.skewX*o.skewY
            if(abs(det)<.02)return false
            val u=((x-o.skewX*y)/det)/(rx*document.width)
            val v=((y-o.skewY*x)/det)/(ry*document.height)
            if(o.shape=="ellipse")return u*u+v*v<=1.0
            if(o.shape=="rectangle")return abs(u)<=1&&abs(v)<=1
            val sides=if(o.shape=="triangle")3 else 6
            return insidePolygon(DrawingPoint(u,v),(0 until sides).map{i->val t=i*2*PI/sides-PI/2;DrawingPoint(cos(t),sin(t))})
        }
        if(o.kind in setOf("fill","shape","image","text","stamp","gradient") && o.shape !in setOf("line","arrow")){
            val (points,closed)=geometry(o)
            return if(closed)insidePolygon(p,points) else p.x in b[0]..b[2] && p.y in b[1]..b[3]
        }
        if(p.x !in b[0]..b[2] || p.y !in b[1]..b[3])return false
        val px=p.x*document.width;val py=p.y*document.height
        val geom=geometry(o).first
        if(geom.size==1)return hypot(px-geom[0].x*document.width,py-geom[0].y*document.height)<=max(5.0,o.size/2)
        return geom.zipWithNext().any{(a,c)->
            val x=a.x*document.width;val y=a.y*document.height;val dx=(c.x-a.x)*document.width;val dy=(c.y-a.y)*document.height
            val length=dx*dx+dy*dy;val t=if(length==0.0)0.0 else ((px-x)*dx+(py-y)*dy).div(length).coerceIn(0.0,1.0)
            hypot(px-x-t*dx,py-y-t*dy)<=max(5.0,o.size/2)
        }
    }
    private fun topObject(p:DrawingPoint,activeOnly:Boolean=false):DrawingObject? {
        val ls=if(activeOnly)listOf(document.activeLayer) else document.activeFrame.layers.asReversed()
        for(l in ls) {
            if(!l.visible || l.opacity==0.0 || (l.mask.isNotEmpty() && !insidePolygon(p,l.mask)))continue
            for(o in l.objects.asReversed()) {
                if(o.shape=="region-cut"||!hit(p,o))continue
                if(o.kind=="erase")break
                return o
            }
        }
        return null
    }
    fun sampleColor(p:DrawingPoint):String? = topObject(p)?.color ?: document.background
    fun fillAt(point:DrawingPoint):Boolean {
        val target=topObject(point,true)?.takeIf { it.kind=="shape" && it.shape in setOf("rectangle","ellipse","triangle","polygon") }
        val fill=DrawingObject(kind="fill",toolId="fill.solid",points=target?.points ?: listOf(DrawingPoint(0.0,0.0),DrawingPoint(1.0,1.0)),
            color=brush.color,opacity=brush.opacity,size=brush.size,shape=target?.shape ?: "canvas",rotation=target?.rotation ?:0.0,
            scaleX=target?.scaleX ?:1.0,scaleY=target?.scaleY ?:1.0,skewX=target?.skewX ?:0.0,skewY=target?.skewY ?:0.0)
        if(document.activeLayer.alphaLock==true)return objects(document.activeLayer.objects+fill)
        val list=document.activeLayer.objects.filterNot{target==null&&it.kind=="fill"&&it.shape=="canvas"}.toMutableList()
        val index=if(target==null)0 else list.indexOfFirst{it.id==target.id}.coerceAtLeast(0)
        list.add(index,fill)
        return objects(list)
    }
    /** The live renderer supplies the connected-colour region as an actual
     * alpha PNG crop. It stays an independently editable raster object on
     * the active layer; no flattening or rewriting unrelated artwork. */
    fun insertFillRegion(base64:String,topLeft:DrawingPoint,bottomRight:DrawingPoint):Boolean {
        val value=DrawingObject(kind="image",toolId="fill.solid",shape="region",points=listOf(topLeft,bottomRight),
            color=brush.color,size=brush.size,opacity=brush.opacity,imageBase64=base64)
        if(!value.isValid()){lastError="The fill region exceeds the editable image limit or is invalid";return false}
        return objects(document.activeLayer.objects+value)
    }
    private fun translatePreview(dx:Double,dy:Double):DrawingDocument?{
        if(!dx.isFinite()||!dy.isFinite()||!layerEditable())return null
        val selected=document.activeLayer.objects.filter{it.id in selection};if(selected.isEmpty())return null
        if(selected.any{it.vectorRegion!=null||it.advancedAffine!=null}){
            val move=GeometryPoint(dx*document.width,dy*document.height)
            val changed=runCatching{document.activeLayer.objects.map{if(it.id in selection)advancedTransform(it,move,1.0,1.0,0.0,0.0,0.0,GeometryPoint(0.0,0.0))else it}}.getOrNull()?:return null
            return onLayer(document.activeLayer.copy(objects=changed))
        }
        val all=selected.flatMap{it.points}
        val x=dx.coerceIn(-all.minOf{it.x},1-all.maxOf{it.x})
        val y=dy.coerceIn(-all.minOf{it.y},1-all.maxOf{it.y})
        val values=document.activeLayer.objects.map{o->if(o.id in selection)o.copy(points=o.points.map{p->
            p.copy(x=(p.x+x).coerceIn(0.0,1.0),y=(p.y+y).coerceIn(0.0,1.0))})else o}
        return onLayer(document.activeLayer.copy(objects=values))
    }
    /** Actual object selection, independent of the current UI inspector. */
    fun selectAdvancedObject(objectId:String,additive:Boolean=false):Boolean{
        val target=document.activeLayer.objects.find{it.id==objectId&&it.objectVisible!=false&&it.kind !in setOf("erase","blend")&&it.shape !in setOf("canvas","region-cut")}?:return false
        val before=selection;clearSelection();selection=if(additive)before+target.id else setOf(target.id);cancel();return true
    }
    fun setAdvancedObjectVisibility(objectId:String,visible:Boolean):Boolean{
        if(document.activeLayer.objects.none{it.id==objectId})return false
        val result=objects(document.activeLayer.objects.map{if(it.id==objectId)it.copy(objectVisible=if(visible)null else false)else it})
        if(result&&!visible)selection=selection-objectId;return result
    }
    fun selectAdvancedVector(objectId:String,additive:Boolean=false):Boolean=advancedVectorRegion(objectId)!=null&&selectAdvancedObject(objectId,additive)
    fun advancedVectorRegion(objectId:String):GeometryRegion?{
        val o=document.activeLayer.objects.find{it.id==objectId&&it.kind=="path"}?:return null
        return runCatching{
            val normalized=o.vectorRegion?:run{
                require(o.points.size>=2&&o.toolId!="path.curve"){"Convert this legacy curved path using editable vector tools first."}
                GeometryRegion(listOf(GeometryPath(o.points.map{GeometryNode(GeometryPoint(it.x,it.y))},o.shape=="svg-fill")))
            }
            AdvancedVector.physical(normalized,document.width,document.height)
        }.getOrNull()
    }
    fun commitAdvancedRasterWarp(result:AdvancedRasterWarpResult):Boolean{
        val layer=document.activeLayer;val original=layer.objects.find{it.id==result.objectId}?:return false
        if(original!=result.original||original.kind!="image"||original.shape=="region-cut"||!layerEditable()||layer.alphaLock==true){reportError("Artwork or selection changed; unlock the active layer and try again.");return false}
        if(!validRasterMask(result.pngBase64)||result.pngBase64==original.imageBase64){reportError("Invalid or unchanged raster warp.");return false}
        return objects(layer.objects.map{if(it.id==original.id)it.copy(imageBase64=result.pngBase64,liftOrigin=null)else it})
    }
    fun insertAdvancedVector(region:GeometryRegion,style:AdvancedVectorStyle):Boolean{
        if(!region.isValid()||!style.isValid())return false
        val value=runCatching{AdvancedVector.mark(AdvancedVector.normalized(region,document.width,document.height),style)}.getOrElse{reportError(it.message?:"Invalid vector path.");return false}
        if(!objects(document.activeLayer.objects+value))return false
        clearSelection();selection=setOf(value.id);return true
    }
    fun updateAdvancedVector(objectId:String,region:GeometryRegion,style:AdvancedVectorStyle?=null):Boolean{
        val target=document.activeLayer.objects.find{it.id==objectId&&it.kind=="path"}?:return false
        val chosen=style?:target.advancedVectorStyle?:AdvancedVectorStyle(fillColor=target.color.takeIf{target.shape=="svg-fill"},strokeColor=target.color.takeUnless{target.shape=="svg-fill"},strokeWidth=target.size,opacity=target.opacity)
        if(!region.isValid()||!chosen.isValid())return false
        val changed=runCatching{val normalized=AdvancedVector.normalized(region,document.width,document.height);AdvancedVector.change(target.copy(shape="advanced-vector",advancedAffine=null,rotation=0.0,scaleX=1.0,scaleY=1.0,skewX=0.0,skewY=0.0,opacity=1.0),normalized,chosen)}.getOrElse{reportError(it.message?:"Invalid vector path.");return false}
        return objects(document.activeLayer.objects.map{if(it.id==objectId)changed else it})
    }
    fun combineAdvancedVectors(ids:List<String>,operation:String):Boolean{
        if(ids.size!=2||ids.distinct().size!=2){reportError("Select exactly two closed vector paths.");return false}
        val first=advancedVectorRegion(ids[0]);val second=advancedVectorRegion(ids[1]);if(first==null||second==null)return false
        val old=document.activeLayer.objects;val template=old.lastOrNull{it.id in ids}?:return false
        val style=template.advancedVectorStyle?:AdvancedVectorStyle(fillColor=template.color,strokeColor=null,shapeLabel="Combined path")
        val marks=runCatching{DrawingGeometry.combine(first,second,operation).map{AdvancedVector.mark(AdvancedVector.normalized(it,document.width,document.height),style.copy(shapeLabel="Combined path"))}}.getOrElse{reportError(it.message?:"Cannot combine these paths.");return false}
        val position=old.indexOfFirst{it.id in ids};val remaining=old.filterNot{it.id in ids}.toMutableList();remaining.addAll(position.coerceIn(0,remaining.size),marks)
        if(!objects(remaining))return false;clearSelection();selection=marks.map{it.id}.toSet();return true
    }
    fun offsetAdvancedVector(objectId:String,distance:Double):Boolean{
        val region=advancedVectorRegion(objectId)?:return false
        if(region.contours.size!=1){reportError("Offset one simple contour at a time.");return false}
        val result=runCatching{GeometryRegion(listOf(DrawingGeometry.offset(region.contours.single(),distance)))}.getOrElse{reportError(it.message?:"Offset exceeds path bounds.");return false}
        return updateAdvancedVector(objectId,result)
    }
    fun advancedObjectBounds(objectId:String):GeometryRect?{
        val o=document.activeLayer.objects.find{it.id==objectId}?:return null
        val region=o.vectorRegion
        if(region!=null)return runCatching{AdvancedVector.bounds(AdvancedVector.physical(region,document.width,document.height))}.getOrNull()
        val pts=geometry(o).first;if(pts.isEmpty())return null
        val x=pts.minOf{it.x}*document.width;val y=pts.minOf{it.y}*document.height
        return GeometryRect(x,y,pts.maxOf{it.x}*document.width-x,pts.maxOf{it.y}*document.height-y)
    }
    val advancedSelectionBounds:GeometryRect? get(){
        val rects=selection.mapNotNull(::advancedObjectBounds);if(rects.isEmpty())return null
        val x=rects.minOf{it.x};val y=rects.minOf{it.y};return GeometryRect(x,y,rects.maxOf{it.x+it.width}-x,rects.maxOf{it.y+it.height}-y)
    }
    private fun advancedTransform(o:DrawingObject,translation:GeometryPoint,scaleX:Double,scaleY:Double,rotation:Double,skewX:Double,skewY:Double,pivot:GeometryPoint):DrawingObject{
        if(o.kind in setOf("erase","blend")||o.shape in setOf("canvas","region-cut"))error("Select editable artwork or lift actual pixels before transforming a raster operation.")
        if(o.vectorRegion!=null){
            val physical=AdvancedVector.physical(o.vectorRegion,document.width,document.height)
            val changed=GeometryRegion(physical.contours.map{DrawingGeometry.transform(it,translation,scaleX,scaleY,rotation,pivot,skewX,skewY)})
            return AdvancedVector.change(o,AdvancedVector.normalized(changed,document.width,document.height))
        }
        val next=AdvancedAffine.physical(document.width,document.height,translation,scaleX,scaleY,rotation,skewX,skewY,pivot).after(o.advancedAffine?:AdvancedAffine())
        require(next.isValid()&&o.points.map(next::map).all{it.x in -2.0..3.0&&it.y in -2.0..3.0}){"Transform exceeds editable paper bounds."}
        return o.copy(advancedAffine=next,liftOrigin=null)
    }
    fun transformAdvancedSelection(translation:GeometryPoint=GeometryPoint(0.0,0.0),scaleX:Double=1.0,scaleY:Double=1.0,rotation:Double=0.0,skewX:Double=0.0,skewY:Double=0.0,pivot:GeometryPoint?=null):Boolean{
        val bounds=advancedSelectionBounds?:run{reportError("Select artwork first.");return false};val origin=pivot?:bounds.center
        if(!translation.valid()||!origin.valid()||listOf(scaleX,scaleY,rotation,skewX,skewY).any{!it.isFinite()}||abs(scaleX)<.01||abs(scaleY)<.01||abs(scaleX)>16||abs(scaleY)>16||abs(skewX)>4||abs(skewY)>4||abs(1-skewX*skewY)<1e-6)return false
        val values=runCatching{document.activeLayer.objects.map{if(it.id in selection)advancedTransform(it,translation,scaleX,scaleY,rotation,skewX,skewY,origin)else it}}.getOrElse{reportError(it.message?:"Cannot transform selection.");return false}
        return objects(values)
    }
    private fun arrangeAdvanced(mode:String,distribute:Boolean,equalGaps:Boolean=true):Boolean{
        val selected=document.activeLayer.objects.filter{it.id in selection};if(selected.size<2){reportError("Select at least two objects.");return false}
        val rects=selected.map{advancedObjectBounds(it.id)?:return false}
        val offsets=runCatching{if(distribute)DrawingGeometry.distribute(rects,mode,equalGaps)else DrawingGeometry.align(rects,mode)}.getOrElse{reportError(it.message?:"Cannot arrange objects.");return false}
        val moves=selected.mapIndexed{i,o->o.id to offsets[i]}.toMap()
        val values=runCatching{document.activeLayer.objects.map{o->moves[o.id]?.let{advancedTransform(o,it,1.0,1.0,0.0,0.0,0.0,GeometryPoint(0.0,0.0))}?:o}}.getOrElse{reportError(it.message?:"Cannot arrange objects.");return false}
        return objects(values)
    }
    fun alignAdvancedSelection(mode:String)=arrangeAdvanced(mode,false)
    fun distributeAdvancedSelection(axis:String,equalGaps:Boolean=true)=arrangeAdvanced(axis,true,equalGaps)
    fun insertAdvancedText(text:String,at:GeometryPoint,style:AdvancedTextStyle):Boolean{
        if(!style.isValid()||text.isBlank()||text.length>2000||!at.valid()||at.x !in 0.0..document.width.toDouble()||at.y !in 0.0..document.height.toDouble()){reportError("Choose valid text, font settings and paper position.");return false}
        val mark=DrawingObject(kind="text",toolId="text.insert",points=listOf(DrawingPoint(at.x/document.width,at.y/document.height)),color=style.fillColor,size=style.fontSize,text=text,advancedText=style)
        if(!objects(document.activeLayer.objects+mark))return false;clearSelection();selection=setOf(mark.id);return true
    }
    fun updateAdvancedText(objectId:String,text:String,at:GeometryPoint,style:AdvancedTextStyle):Boolean{
        val o=document.activeLayer.objects.find{it.id==objectId&&it.kind=="text"}?:return false
        if(!style.isValid()||text.isBlank()||text.length>2000||!at.valid()||at.x !in 0.0..document.width.toDouble()||at.y !in 0.0..document.height.toDouble())return false
        val point=DrawingPoint(at.x/document.width,at.y/document.height);val old=o.points.first()
        val path=o.advancedTextPath?.let{r->runCatching{GeometryRegion(r.contours.map{DrawingGeometry.transform(it,translation=GeometryPoint(point.x-old.x,point.y-old.y))})}.getOrNull()?:return false}
        val updated=o.copy(points=listOf(point),text=text,size=style.fontSize,color=style.fillColor,advancedText=style,advancedTextPath=path,opacity=1.0)
        return objects(document.activeLayer.objects.map{if(it.id==objectId)updated else it})
    }
    fun setAdvancedTextPath(objectId:String,pathObjectId:String?):Boolean{
        val text=document.activeLayer.objects.find{it.id==objectId&&it.advancedText!=null}?:return false
        val path=if(pathObjectId==null)null else{val region=advancedVectorRegion(pathObjectId)?:return false;runCatching{AdvancedVector.normalized(GeometryRegion(listOf(region.contours.first())),document.width,document.height)}.getOrNull()?:return false}
        return objects(document.activeLayer.objects.map{if(it.id==text.id)it.copy(advancedTextPath=path,advancedTextPathObjectId=pathObjectId)else it})
    }
    fun insertAdvancedImage(base64:String,name:String,sourceKind:String,topLeft:DrawingPoint=DrawingPoint(.15,.2),bottomRight:DrawingPoint=DrawingPoint(.85,.8)):Boolean{
        val mark=DrawingObject(kind="image",toolId="import.image",points=listOf(topLeft,bottomRight),imageBase64=base64,advancedAssetName=name.trim().takeCompleteGraphemes(180),advancedAssetKind=sourceKind)
        if(!mark.isValid())return false;if(!objects(document.activeLayer.objects+mark))return false;clearSelection();selection=setOf(mark.id);return true
    }
    fun insertText(text:String,at:DrawingPoint=DrawingPoint(.28,.4),fontStyle:String="serif",fontSize:Double?=null,color:String?=null):Boolean {
        val p=normalized(at) ?:return false
        return objects(document.activeLayer.objects+DrawingObject(kind="text",toolId="text.insert",points=listOf(p),
            text=text.trim(),fontStyle=fontStyle,color=color?:brush.color,size=fontSize?:(brush.size*2).coerceIn(24.0,512.0),opacity=brush.opacity))
    }
    fun insertDiagramNote(text:String,at:DrawingPoint=DrawingPoint(.28,.4),fontSize:Double?=null,color:String?=null):Boolean {
        val p=normalized(at)?:return false
        return objects(document.activeLayer.objects+DrawingObject(kind="text",toolId="diagram.note",shape="diagram-note",points=listOf(p),
            text=text.trim(),fontStyle="sans",color=color?:brush.color,secondaryColor=document.secondaryColor,
            size=fontSize?:(brush.size*2).coerceIn(24.0,512.0),opacity=brush.opacity))
    }
    fun updateText(objectId:String,text:String,fontStyle:String,fontSize:Double,at:DrawingPoint,color:String?=null):Boolean {
        val target=document.activeLayer.objects.find{it.id==objectId&&it.kind=="text"}?:return false
        val start=target.points.first()
        val points=target.points.map{point->point.copy(x=at.x+(point.x-start.x),y=at.y+(point.y-start.y))}
        return objects(document.activeLayer.objects.map{if(it.id==objectId)target.copy(text=text.trim(),fontStyle=fontStyle,size=fontSize,points=points,color=color?:target.color)else it})
    }
    fun insertObjects(values:List<DrawingObject>):Boolean {
        if(values.isEmpty() || values.size>4000 || values.any{!it.isValid()})return false
        return objects(document.activeLayer.objects+values)
    }
    fun insertImage(base64:String,topLeft:DrawingPoint=DrawingPoint(.15,.2),bottomRight:DrawingPoint=DrawingPoint(.85,.8)):Boolean =
        objects(document.activeLayer.objects+DrawingObject(kind="image",toolId="import.image",points=listOf(topLeft,bottomRight),imageBase64=base64))
    fun transformSelection(dx:Double=0.0,dy:Double=0.0,scale:Double=1.0,rotation:Double=0.0,flipX:Boolean=false,flipY:Boolean=false):Boolean {
        val selected=document.activeLayer.objects.filter{it.id in selection}
        if(selected.isEmpty()){lastError="Select objects first";return false}
        if(!validNumber(scale,.1,8.0) || !validNumber(rotation,-360.0,360.0) || !dx.isFinite() || !dy.isFinite())return false
        if(selected.any{it.vectorRegion!=null||it.advancedAffine!=null})return transformAdvancedSelection(GeometryPoint(dx*document.width,dy*document.height),scale*(if(flipX)-1 else 1),scale*(if(flipY)-1 else 1),rotation)
        if(scale==1.0&&rotation==0.0&&!flipX&&!flipY){
            val proposed=translatePreview(dx,dy) ?:return false
            return commit(proposed)
        }
        val all=selected.flatMap{it.points}
        val cx=(all.minOf{it.x}+all.maxOf{it.x})/2;val cy=(all.minOf{it.y}+all.maxOf{it.y})/2
        val w=document.width.toDouble();val h=document.height.toDouble();val angle=rotation*PI/180
        fun transform(p:DrawingPoint):DrawingPoint {
            val x=(p.x-cx)*w*scale*(if(flipX)-1 else 1);val y=(p.y-cy)*h*scale*(if(flipY)-1 else 1)
            return p.copy(x=cx+dx+(x*cos(angle)-y*sin(angle))/w,y=cy+dy+(x*sin(angle)+y*cos(angle))/h)
        }
        val changed=document.activeLayer.objects.map { o ->
            if(o.id !in selection)o else {
                val oriented=o.kind in setOf("image","shape","text","fill","stamp")
                val localX=(o.points.minOf{it.x}+o.points.maxOf{it.x})/2;val localY=(o.points.minOf{it.y}+o.points.maxOf{it.y})/2
                val center=transform(DrawingPoint(localX,localY))
                val pts=if(oriented&&o.kind!="stamp")o.points.map{it.copy(x=center.x+(it.x-localX)*scale,y=center.y+(it.y-localY)*scale)}
                    else o.points.map(::transform)
                val mirror=if(flipX!=flipY)-1 else 1
                o.copy(points=pts,size=(o.size*scale).coerceIn(.5,512.0),rotation=if(oriented)(o.rotation*mirror+rotation)%360 else o.rotation,
                    scaleX=if(oriented&&flipX)-o.scaleX else o.scaleX,scaleY=if(oriented&&flipY)-o.scaleY else o.scaleY)
            }
        }
        return objects(changed)
    }
    fun setLayerGroup(id:String,group:String):Boolean {
        val layer=document.activeFrame.layers.find{it.id==id} ?:return false
        return commit(onLayer(layer.copy(group=group.trim().takeCompleteGraphemes(120))))
    }
    fun setGroupVisibility(group:String,visible:Boolean):Boolean {
        if(group.isBlank() || document.activeFrame.layers.none{it.group==group})return false
        return commit(onFrame(document.activeFrame.copy(layers=document.activeFrame.layers.map{if(it.group==group)it.copy(visible=visible)else it})))
    }
    fun maskSelection(rasterMaskBase64:String?=null):Boolean {
        val layer=document.activeLayer;if(!layerEditable(layer))return false
        if(rasterSelection!=null){
            if(rasterMaskBase64==null||!validRasterMask(rasterMaskBase64)){reportError("The raster selection must be encoded as a valid alpha mask");return false}
            val result=commit(onLayer(layer.copy(rasterMaskBase64=rasterMaskBase64)))
            if(result)clearSelection();return result
        }
        val pts=layer.objects.filter{it.id in selection}.flatMap{it.points}
        val mask=if(selectionOutline.size>=3)selectionOutline else {
            if(pts.isEmpty())return false
            val a=pts.minOf{it.x};val b=pts.minOf{it.y};val c=pts.maxOf{it.x};val d=pts.maxOf{it.y}
            listOf(DrawingPoint(a,b),DrawingPoint(c,b),DrawingPoint(c,d),DrawingPoint(a,d))
        }
        if(mask.map{it.x}.distinct().size<2 || mask.map{it.y}.distinct().size<2)return false
        return commit(onLayer(layer.copy(mask=mask)))
    }
    fun clearLayerMask():Boolean {
        val layer=document.activeLayer;if(AdvancedLayerTree.locked(layer,document.activeFrame))return false
        return commit(onLayer(layer.copy(mask=emptyList(),rasterMaskBase64=null,psdMaskExtent=null)))
    }
    fun moveAnchor(objectId:String,index:Int,to:DrawingPoint):Boolean {
        if(!to.isValid())return false
        val target=document.activeLayer.objects.find{it.id==objectId && it.kind=="path"} ?: return false
        if(target.vectorRegion!=null){val region=advancedVectorRegion(objectId)?:return false;val contour=region.contours.first();if(index !in contour.nodes.indices)return false
            val moved=runCatching{DrawingGeometry.moveNode(contour,index,GeometryPoint(to.x*document.width,to.y*document.height))}.getOrNull()?:return false
            return updateAdvancedVector(objectId,GeometryRegion(listOf(moved)+region.contours.drop(1)))}
        if(index !in target.points.indices)return false
        val pts=target.points.toMutableList();pts[index]=to
        return objects(document.activeLayer.objects.map{if(it.id==objectId)it.copy(points=pts) else it})
    }
    fun warpSelection(horizontal:Double=.2,vertical:Double=0.0):Boolean {
        if(!validNumber(horizontal,-.6,.6)||!validNumber(vertical,-.6,.6)||selection.isEmpty())return false
        if(document.activeLayer.objects.any{it.id in selection&&(it.vectorRegion!=null||it.advancedAffine!=null)})return transformAdvancedSelection(skewX=horizontal,skewY=vertical)
        val selected=document.activeLayer.objects.filter{it.id in selection}.flatMap{it.points};if(selected.isEmpty())return false
        val cx=selected.map{it.x}.average();val cy=selected.map{it.y}.average()
        return objects(document.activeLayer.objects.map{o->
            if(o.id !in selection)o else if(o.kind in setOf("shape","text","image","stamp","fill"))
                o.copy(skewX=(o.skewX+horizontal).coerceIn(-1.0,1.0),skewY=(o.skewY+vertical).coerceIn(-1.0,1.0))
            else o.copy(points=o.points.map{it.copy(x=it.x+(it.y-cy)*horizontal,y=it.y+(it.x-cx)*vertical)})
        })
    }
    /** Non-affine bow on editable freehand/path geometry. Long segments are
     * subdivided before deformation; endpoints remain unchanged and pressure
     * samples interpolate. Shape/raster media are not falsely warped. */
    fun bendSelection(amount:Double,axis:String):Boolean{
        if(!validNumber(amount,-.3,.3)||axis !in setOf("horizontal","vertical")){reportError("Choose a bend between -30% and 30%.");return false}
        val selected=document.activeLayer.objects.filter{it.id in selection}
        if(selected.isEmpty()||selected.any{it.kind !in setOf("stroke","path")}){
            reportError("Vector Bend requires selected editable strokes or paths.");return false
        }
        val vertical=axis=="vertical";fun driver(p:DrawingPoint)=if(vertical)p.x else p.y
        val all=selected.flatMap{it.points};val lo=all.minOf(::driver);val hi=all.maxOf(::driver)
        val span=hi-lo;if(span<1e-6){reportError("Choose the other bend direction for this geometry.");return false}
        fun warp(p:DrawingPoint):DrawingPoint{
            val t=(driver(p)-lo)/span;val displacement=amount*4*t*(1-t)
            return if(vertical)p.copy(y=p.y+displacement)else p.copy(x=p.x+displacement)
        }
        val changed=ArrayList<DrawingObject>()
        for(o in document.activeLayer.objects){
            if(o.id !in selection){changed.add(o);continue}
            val source=if(o.shape=="svg-fill"&&o.points.first()!=o.points.last())o.points+o.points.first()else o.points
            val points=ArrayList<DrawingPoint>();points.add(warp(source.first()))
            for(i in 1 until source.size){
                val a=source[i-1];val b=source[i];val steps=ceil(abs(driver(b)-driver(a))/span*24).toInt().coerceAtLeast(1)
                if(points.size+steps>20000){reportError("The bent path exceeds the editable point limit.");return false}
                for(n in 1..steps){val t=n.toDouble()/steps;points.add(warp(DrawingPoint(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,
                    a.pressure+(b.pressure-a.pressure)*t,a.tilt+(b.tilt-a.tilt)*t,if(a.elapsedMs!=null&&b.elapsedMs!=null)a.elapsedMs+(b.elapsedMs-a.elapsedMs)*t else null)))}
            }
            if(points.any{!it.isValid()}){reportError("This bend would move artwork beyond the paper.");return false}
            changed.add(o.copy(points=points))
        }
        return objects(changed)
    }
    fun alignSelection():Boolean {
        val pts=document.activeLayer.objects.filter{it.id in selection}.flatMap{it.points}
        if(pts.isEmpty())return false
        return transformSelection(dx=.5-(pts.minOf{it.x}+pts.maxOf{it.x})/2,dy=.5-(pts.minOf{it.y}+pts.maxOf{it.y})/2)
    }
}
object DrawingDocumentCodec {
    const val maximumBytes=8*1024*1024
    private fun obj(vararg p:Pair<String,Any?>)=JSONObject().apply{p.forEach{(k,v)->put(k,v ?: JSONObject.NULL)}}
    private fun arr(v:Iterable<Any?>)=JSONArray().apply{v.forEach{put(it)}}
    private fun <T> parse(a:JSONArray,cap:Int,read:(JSONObject)->T):List<T> {
        require(a.length()<=cap)
        return (0 until a.length()).map{read(a.getJSONObject(it))}
    }
    private fun strings(a:JSONArray,cap:Int):List<String> {require(a.length()<=cap);return (0 until a.length()).map{a.getString(it)}}
    private fun point(p:DrawingPoint)=obj("x" to p.x,"y" to p.y,"pressure" to p.pressure,"tilt" to p.tilt).apply{p.elapsedMs?.let{put("elapsedMs",it)}}
    private fun point(o:JSONObject)=DrawingPoint(o.getDouble("x"),o.getDouble("y"),o.getDouble("pressure"),o.getDouble("tilt"),if(o.isNull("elapsedMs"))null else o.getDouble("elapsedMs"))
    private fun brush(p:DrawingBrushPreset)=obj("id" to p.id,"name" to p.name,"toolId" to p.toolId,"color" to p.color,
        "size" to p.size,"opacity" to p.opacity,"smoothing" to p.smoothing,"pressure" to p.pressure,"tilt" to p.tilt).apply{p.advancedBrush?.let{put("advancedBrush",AdvancedBrushCodec.settings(it))}}
    private fun brush(o:JSONObject)=DrawingBrushPreset(o.getString("id"),o.getString("name"),o.getString("toolId"),o.getString("color"),
        o.getDouble("size"),o.getDouble("opacity"),o.getDouble("smoothing"),o.getBoolean("pressure"),o.getBoolean("tilt"),if(o.isNull("advancedBrush"))null else AdvancedBrushCodec.settings(o.getJSONObject("advancedBrush")))
    internal fun drawing(o:DrawingObject)=obj("id" to o.id,"kind" to o.kind,"toolId" to o.toolId,"points" to arr(o.points.map(::point)),
        "color" to o.color,"size" to o.size,"opacity" to o.opacity,"smoothing" to o.smoothing,"shape" to o.shape,"text" to o.text,
        "fontStyle" to o.fontStyle,"imageBase64" to o.imageBase64,"rotation" to o.rotation,"scaleX" to o.scaleX,"scaleY" to o.scaleY,
        "secondaryColor" to o.secondaryColor,"effect" to o.effect,"skewX" to o.skewX,"skewY" to o.skewY).apply{o.advancedBrush?.let{put("advancedBrush",AdvancedBrushCodec.settings(it))};o.alphaLocked?.let{put("alphaLocked",it)};o.liftOrigin?.let{put("liftOrigin",arr(it.map(::point)))};o.vectorRegion?.let{put("vectorRegion",DrawingGeometryCodec.region(it))};o.advancedVectorStyle?.let{put("advancedVectorStyle",AdvancedVectorCodec.encode(it))};o.objectVisible?.let{put("objectVisible",it)};o.advancedAffine?.let{put("advancedAffine",AdvancedAffine.encode(it))};o.advancedText?.let{put("advancedText",AdvancedTextCodec.encode(it))};o.advancedTextPath?.let{put("advancedTextPath",DrawingGeometryCodec.region(it))};o.advancedAssetName?.let{put("advancedAssetName",it)};o.advancedAssetKind?.let{put("advancedAssetKind",it)};o.advancedTextPathObjectId?.let{put("advancedTextPathObjectId",it)};o.sourceStrokeId?.let{put("sourceStrokeId",it)}}
    internal fun drawing(o:JSONObject)=DrawingObject(o.getString("id"),o.getString("kind"),o.getString("toolId"),parse(o.getJSONArray("points"),20000,::point),
        o.getString("color"),o.getDouble("size"),o.getDouble("opacity"),o.getDouble("smoothing"),o.getString("shape"),o.getString("text"),
        o.getString("fontStyle"),if(o.isNull("imageBase64"))null else o.getString("imageBase64"),o.getDouble("rotation"),o.getDouble("scaleX"),
        o.getDouble("scaleY"),o.getString("secondaryColor"),o.getString("effect"),o.optDouble("skewX",0.0),o.optDouble("skewY",0.0),if(o.isNull("advancedBrush"))null else AdvancedBrushCodec.settings(o.getJSONObject("advancedBrush")),if(o.isNull("alphaLocked"))null else o.getBoolean("alphaLocked"),if(o.isNull("liftOrigin"))null else parse(o.getJSONArray("liftOrigin"),2,::point),if(o.isNull("vectorRegion"))null else DrawingGeometryCodec.region(o.getJSONObject("vectorRegion")),if(o.isNull("advancedVectorStyle"))null else AdvancedVectorCodec.decode(o.getJSONObject("advancedVectorStyle")),if(o.isNull("objectVisible"))null else o.getBoolean("objectVisible"),if(o.isNull("advancedAffine"))null else AdvancedAffine.decode(o.getJSONObject("advancedAffine")),if(o.isNull("advancedText"))null else AdvancedTextCodec.decode(o.getJSONObject("advancedText")),if(o.isNull("advancedTextPath"))null else DrawingGeometryCodec.region(o.getJSONObject("advancedTextPath")),if(o.isNull("advancedAssetName"))null else o.getString("advancedAssetName"),if(o.isNull("advancedAssetKind"))null else o.getString("advancedAssetKind"),if(o.isNull("advancedTextPathObjectId"))null else o.getString("advancedTextPathObjectId"),if(o.isNull("sourceStrokeId"))null else o.getString("sourceStrokeId"))
    private fun layer(l:DrawingLayer)=obj("id" to l.id,"name" to l.name,"visible" to l.visible,"locked" to l.locked,
        "opacity" to l.opacity,"blendMode" to l.blendMode,"objects" to arr(l.objects.map(::drawing)),"group" to l.group,"mask" to arr(l.mask.map(::point)),"rasterMaskBase64" to l.rasterMaskBase64,"effect" to l.effect,"effectAmount" to l.effectAmount).apply{l.psdMaskExtent?.let{put("psdMaskExtent",it.json())};l.folderId?.let{put("folderId",it)};l.clippingMask?.let{put("clippingMask",it)};l.alphaLock?.let{put("alphaLock",it)};l.advancedDiagramGraph?.let{put("advancedDiagramGraph",DrawingDiagramCodec.graph(it))};l.advancedDiagramStyle?.let{put("advancedDiagramStyle",AdvancedDiagramCodec.encode(it))};l.advancedMaterial?.let{put("advancedMaterial",AdvancedMaterialEffectCodec.encodeMaterial(it))};l.advancedImageEffects?.let{put("advancedImageEffects",AdvancedMaterialEffectCodec.encodeEffects(it))}}
    private fun layer(o:JSONObject)=DrawingLayer(o.getString("id"),o.getString("name"),o.getBoolean("visible"),o.getBoolean("locked"),
        o.getDouble("opacity"),o.getString("blendMode"),parse(o.getJSONArray("objects"),4000,::drawing),o.optString("group"),parse(o.optJSONArray("mask") ?: JSONArray(),20000,::point),if(o.isNull("rasterMaskBase64"))null else o.getString("rasterMaskBase64"),if(o.isNull("effect"))null else o.getString("effect"),if(o.isNull("effectAmount"))null else o.getDouble("effectAmount"),if(o.isNull("folderId"))null else o.getString("folderId"),if(o.isNull("clippingMask"))null else o.getBoolean("clippingMask"),if(o.isNull("alphaLock"))null else o.getBoolean("alphaLock"),if(o.isNull("advancedDiagramGraph"))null else DrawingDiagramCodec.graph(o.getJSONObject("advancedDiagramGraph")),if(o.isNull("advancedDiagramStyle"))null else AdvancedDiagramCodec.decode(o.getJSONObject("advancedDiagramStyle")),if(o.isNull("advancedMaterial"))null else AdvancedMaterialEffectCodec.decodeMaterial(o.getJSONObject("advancedMaterial")),if(o.isNull("advancedImageEffects"))null else AdvancedMaterialEffectCodec.decodeEffects(o.getJSONObject("advancedImageEffects")),if(o.isNull("psdMaskExtent"))null else DrawingPsdMaskExtent.read(o.getJSONObject("psdMaskExtent")))
    private fun frame(f:DrawingFrame)=obj("id" to f.id,"name" to f.name,"durationMs" to f.durationMs,"layers" to arr(f.layers.map(::layer))).apply{f.layerFolders?.let{put("layerFolders",arr(it.map(AdvancedLayerFolderCodec::encode)))}}
    private fun frame(o:JSONObject)=DrawingFrame(o.getString("id"),o.getString("name"),o.getInt("durationMs"),parse(o.getJSONArray("layers"),24,::layer),if(o.isNull("layerFolders"))null else AdvancedLayerFolderCodec.decodeList(o.getJSONArray("layerFolders")))
    private fun workspace(p:DrawingWorkspacePreset)=obj("id" to p.id,"name" to p.name,"brush" to brush(p.brush),"secondaryColor" to p.secondaryColor,
        "guide" to obj("kind" to p.guide.kind,"spacing" to p.guide.spacing,"snap" to p.guide.snap),"fingerDrawing" to p.fingerDrawing,"twoFingerUndo" to p.twoFingerUndo)
    private fun workspace(o:JSONObject):DrawingWorkspacePreset{
        val g=o.getJSONObject("guide");return DrawingWorkspacePreset(o.getString("id"),o.getString("name"),brush(o.getJSONObject("brush")),o.getString("secondaryColor"),
            DrawingGuide(g.getString("kind"),g.getDouble("spacing"),g.getBoolean("snap")),
            if(o.isNull("fingerDrawing"))null else o.getBoolean("fingerDrawing"),if(o.isNull("twoFingerUndo"))null else o.getBoolean("twoFingerUndo"))
    }
    fun encode(input:DrawingDocument):String {
        require(input.schemaVersion==1&&input.paperFeatures==null||input.isValid())
        val document=input.normalizedPaperSchema()
        require(document.isValid())
        val s=obj("schemaVersion" to document.schemaVersion,"id" to document.id,"title" to document.title,"width" to document.width,
            "height" to document.height,"background" to document.background,"frames" to arr(document.frames.map(::frame)),
            "activeFrameId" to document.activeFrameId,"activeLayerId" to document.activeLayerId,"onionSkin" to document.onionSkin,
            "guide" to obj("kind" to document.guide.kind,"spacing" to document.guide.spacing,"snap" to document.guide.snap),
            "paperTexture" to document.paperTexture,"presets" to arr(document.presets.map(::brush)),"favorites" to arr(document.favorites),
            "recent" to arr(document.recent),"brush" to brush(document.brush),"secondaryColor" to document.secondaryColor,
            "resolutionDpi" to document.resolutionDpi,"swatches" to document.swatches?.let(::arr),
            "workspacePresets" to document.workspacePresets?.let{arr(it.map(::workspace))},
            "fingerDrawing" to document.fingerDrawing,"twoFingerUndo" to document.twoFingerUndo,"transparentPaper" to document.transparentPaper).apply{document.advancedBrushState?.let{put("advancedBrushState",AdvancedBrushCodec.state(it))};document.advancedColourState?.let{put("advancedColourState",AdvancedColourCodec.encode(it))};document.advancedPaperSurface?.let{put("advancedPaperSurface",it)};document.advancedGuideState?.let{put("advancedGuideState",AdvancedGuideCodec.encode(it))};document.advancedMaterialFavorites?.let{put("advancedMaterialFavorites",JSONArray(it))};document.advancedAnimationState?.let{put("advancedAnimationState",AdvancedAnimationCodec.encode(it))};document.advancedToolPresetState?.let{put("advancedToolPresetState",AdvancedToolPresetCodec.encode(it))};document.advancedInputSettings?.let{put("advancedInputSettings",AdvancedInputCodec.encode(it))};document.advancedSelectionAntiAlias?.let{put("advancedSelectionAntiAlias",it)};document.paperFeatures?.let{put("paperFeatures",JSONArray(it))}}
        // Reject malformed UTF-16 instead of allowing a writer to replace it
        // silently when a drawing is exported or saved as an attachment.
        val bytes=try{strictLocalJsonBytes(s)}catch(e:Exception){
            throw IllegalArgumentException("Drawing contains invalid JSON text.",e)
        }
        require(bytes.size<=maximumBytes){"Drawing exceeds the editable document size limit"}
        return bytes.toString(Charsets.UTF_8)
    }
    fun decode(json:String):DrawingDocument {
        // The existing String entry point is also strict; encoding with REPORT
        // prevents malformed surrogate pairs from becoming replacement bytes.
        require(json.length<=maximumBytes)
        val encoded=try{StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(json))}catch(e:Exception){
            throw IllegalArgumentException("Drawing contains invalid Unicode text.",e)
        }
        require(encoded.remaining()<=maximumBytes)
        return decode(ByteArray(encoded.remaining()).also{encoded.get(it)})
    }
    fun decode(bytes:ByteArray):DrawingDocument {
        require(bytes.size<=maximumBytes)
        // Validate actual original UTF-8 and unique decoded JSON keys before
        // JSONObject can recover or coerce malformed input. Do not migrate it.
        val o=try{strictLocalJsonObject(bytes)}catch(e:Exception){
            throw IllegalArgumentException("Drawing file is not valid UTF-8 JSON.",e)
        };val g=o.getJSONObject("guide")
        val document=DrawingDocument(o.getInt("schemaVersion"),o.getString("id"),o.getString("title"),o.getInt("width"),o.getInt("height"),
            o.getString("background"),parse(o.getJSONArray("frames"),60,::frame),o.getString("activeFrameId"),o.getString("activeLayerId"),
            o.getBoolean("onionSkin"),DrawingGuide(g.getString("kind"),g.getDouble("spacing"),g.getBoolean("snap")),o.getBoolean("paperTexture"),
            parse(o.getJSONArray("presets"),64,::brush),strings(o.getJSONArray("favorites"),128),strings(o.getJSONArray("recent"),24),
            brush(o.getJSONObject("brush")),o.getString("secondaryColor"),
            if(o.isNull("resolutionDpi"))null else o.getInt("resolutionDpi"),
            o.optJSONArray("swatches")?.let{strings(it,64)},o.optJSONArray("workspacePresets")?.let{parse(it,32,::workspace)},
            if(o.isNull("fingerDrawing"))null else o.getBoolean("fingerDrawing"),if(o.isNull("twoFingerUndo"))null else o.getBoolean("twoFingerUndo"),if(o.isNull("transparentPaper"))null else o.getBoolean("transparentPaper"),if(o.isNull("advancedBrushState"))null else AdvancedBrushCodec.state(o.getJSONObject("advancedBrushState")),
            if(o.isNull("advancedColourState"))null else AdvancedColourCodec.decode(o.getJSONObject("advancedColourState")),if(o.isNull("advancedPaperSurface"))null else o.getString("advancedPaperSurface"),if(o.isNull("advancedGuideState"))null else AdvancedGuideCodec.decode(o.getJSONObject("advancedGuideState")),if(o.isNull("advancedMaterialFavorites"))null else o.getJSONArray("advancedMaterialFavorites").let{a->require(a.length()<=64);(0 until a.length()).map{a.getString(it)}},if(o.isNull("advancedAnimationState"))null else AdvancedAnimationCodec.decode(o.getJSONObject("advancedAnimationState")),if(o.isNull("advancedToolPresetState"))null else AdvancedToolPresetCodec.decode(o.getJSONObject("advancedToolPresetState")),if(o.isNull("advancedInputSettings"))null else AdvancedInputCodec.decode(o.getJSONObject("advancedInputSettings")),
            if(o.isNull("advancedSelectionAntiAlias"))null else (o.get("advancedSelectionAntiAlias") as? Boolean?:error("Invalid anti-alias setting")),
            if(o.isNull("paperFeatures"))null else o.getJSONArray("paperFeatures").let{a->require(a.length()<=16);(0 until a.length()).map{a.get(it) as? String?:error("Invalid paper feature")}})
        require(document.isValid()){"Invalid drawing document"}
        return document
    }
}
