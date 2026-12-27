package com.grapsee.notes

/** Explicit dispatch contract for every catalog entry. A new action cannot
 * silently fall through to a general settings sheet. Pointer tools always
 * use the native drawing canvas; commands have a named real destination. */
internal enum class DrawingUiRoute {
    Canvas,Colour,Selection,Layers,Transform,Guides,Paper,Text,Effects,Stylus,Frames,Playback,Import,Export,Presets,Anchors
}
internal object DrawingUiRouting {
    private val pointerKinds=setOf("stroke","erase","blend","pick","gradient","shape","path","select","transform","stamp","fill")
    private val commands=buildMap<String,DrawingUiRoute> {
        fun add(route:DrawingUiRoute,vararg ids:String){ids.forEach{check(put(it,route)==null)}}
        add(DrawingUiRoute.Colour,"color.palette","color.gradient","color.harmony","color.swatches")
        add(DrawingUiRoute.Selection,"select.all","select.clear","select.delete","select.mask","select.unmask","select.refine")
        add(DrawingUiRoute.Layers,"layer.manage","layer.group","layer.add","layer.duplicate","layer.delete")
        add(DrawingUiRoute.Transform,"transform.scale","transform.rotate","transform.flip","transform.warp","transform.align")
        add(DrawingUiRoute.Anchors,"path.anchor")
        add(DrawingUiRoute.Guides,"guide.grid","guide.ruler","guide.perspective","guide.isometric","guide.none")
        add(DrawingUiRoute.Paper,"paper.size","paper.background","paper.texture","paper.resolution")
        add(DrawingUiRoute.Text,"text.insert","text.serif","text.sans","text.bold","text.italic","text.curve","text.mono","diagram.note")
        add(DrawingUiRoute.Effects,"effect.grayscale","effect.sepia","effect.brightness","effect.reset","effect.contrast","effect.autoTone","effect.learned-denoise","layer.effect")
        add(DrawingUiRoute.Stylus,"stylus.pressure","stylus.tilt","stylus.shortcuts")
        add(DrawingUiRoute.Frames,"frame.manage","frame.add","frame.duplicate","frame.onion")
        add(DrawingUiRoute.Playback,"frame.play")
        add(DrawingUiRoute.Import,"import.image","import.psd","import.svg","import.project")
        add(DrawingUiRoute.Export,"export.png","export.svg","export.psd","export.project","export.gif","share.png")
        add(DrawingUiRoute.Presets,"preset.save","preset.manage","preset.workspace")
    }
    fun route(tool:DrawingTool):DrawingUiRoute?=commands[tool.id] ?: if(tool.kind in pointerKinds)DrawingUiRoute.Canvas else null
    fun declaredCommands():Set<String> = commands.keys
}

/** Fit an actual imported raster without distorting its aspect ratio. */
internal fun fitDrawingImage(width:Int,height:Int,canvasWidth:Int,canvasHeight:Int):Pair<DrawingPoint,DrawingPoint> {
    require(width>0&&height>0&&canvasWidth>0&&canvasHeight>0)
    val scale=minOf(canvasWidth*.8/width,canvasHeight*.8/height)
    val w=width*scale/canvasWidth;val h=height*scale/canvasHeight
    return DrawingPoint((1-w)/2,(1-h)/2) to DrawingPoint((1+w)/2,(1+h)/2)
}
