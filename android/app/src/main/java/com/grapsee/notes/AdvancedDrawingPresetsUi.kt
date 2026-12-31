package com.grapsee.notes

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

private data class PresetRecord(val id:String,val name:String,val type:String,val description:String,val icon:StudioGlyph)

@Composable private fun PresetVectorPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,preset:AdvancedVectorPreset,modifier:Modifier){
    val contours=remember(preset){preset.region.contours.map{DrawingGeometry.flatten(it,.001)}}
    Canvas(modifier.advPanel(p,m.d(9,5f)).padding(m.d(10,5f)).testTag("advanced-preset-vector-preview")){
        val pts=contours.flatten();if(pts.isEmpty())return@Canvas
        val a=pts.minOf{it.x};val b=pts.minOf{it.y};val w=(pts.maxOf{it.x}-a).coerceAtLeast(.01);val h=(pts.maxOf{it.y}-b).coerceAtLeast(.01)
        val scale=minOf(size.width/w,size.height/h)*.9
        fun x(v:Double)=((v-a)*scale+(size.width-w*scale)/2).toFloat()
        fun y(v:Double)=((v-b)*scale+(size.height-h*scale)/2).toFloat()
        val fill=Path().apply{fillType=PathFillType.EvenOdd}
        val stroke=Path()
        contours.forEachIndexed{i,points->if(points.isNotEmpty()){
            stroke.moveTo(x(points[0].x),y(points[0].y))
            points.drop(1).forEach{stroke.lineTo(x(it.x),y(it.y))}
            if(preset.region.contours[i].closed){stroke.close();fill.moveTo(x(points[0].x),y(points[0].y));points.drop(1).forEach{fill.lineTo(x(it.x),y(it.y))};fill.close()}
        }}
        preset.style.fillColor?.let{runCatching{android.graphics.Color.parseColor(it)}.getOrNull()?.let{c->drawPath(fill,androidx.compose.ui.graphics.Color(c).copy(alpha=(preset.style.opacity*preset.style.fillOpacity).toFloat()))}}
        preset.style.strokeColor?.let{runCatching{android.graphics.Color.parseColor(it)}.getOrNull()?.let{c->drawPath(stroke,androidx.compose.ui.graphics.Color(c).copy(alpha=(preset.style.opacity*preset.style.strokeOpacity).toFloat()),style=Stroke((preset.style.strokeWidth/2).toFloat().coerceIn(1f,8f)))}}
    }
}
@Composable private fun PresetBrushPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,profile:AdvancedBrushProfile,modifier:Modifier,mode:String="library"){
    val bitmap by produceState<Bitmap?>(null,profile,mode){value=withContext(Dispatchers.Default){DrawingRaster.advancedBrushPreview(profile,320,140,mode,"#DCD2EC")}}
    Box(modifier.advPanel(p,m.d(8,4f)),contentAlignment=Alignment.Center){bitmap?.let{Image(it.asImageBitmap(),"Actual brush marks",Modifier.fillMaxSize(),contentScale=ContentScale.Fit)}}
}
@Composable internal fun AdvancedPresetsWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier){
    val state=engine.advancedToolPresetState;val brushState=engine.advancedBrushState
    val context=LocalContext.current;val scope=rememberCoroutineScope()
    val ornament=remember(context){runCatching{context.assets.open("advanced_ornaments/presets-desk.png").use{BitmapFactory.decodeStream(it)}}.getOrNull()}
    val records=brushState.allProfiles.map{PresetRecord(it.id,it.name,"brush",it.category,StudioGlyph.Brush)}+
        state.vectorPresets.map{PresetRecord(it.id,it.name,"vector",it.style.shapeLabel,StudioGlyph.Vector)}+
        state.effectPresets.map{PresetRecord(it.id,it.name,"effect", "${it.stack.effects.size} actual effects",StudioGlyph.Blend)}+
        state.toolSets.map{PresetRecord(it.id,it.name,"sets","${it.toolIds.size} tools",StudioGlyph.Grid)}+
        state.layoutPresets.map{PresetRecord(it.id,it.name,"layouts",AdvancedDrawingPage.fromId(it.layout.routeId)?.title?:it.layout.routeId,StudioGlyph.Layers)}
    var tab by rememberSaveable{mutableStateOf("all")}
    var query by rememberSaveable{mutableStateOf("")}
    var collection by rememberSaveable{mutableStateOf("all")}
    var selectedId by rememberSaveable{mutableStateOf<String?>(null)}
    var grid by rememberSaveable{mutableStateOf(true)}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var shortcut by rememberSaveable{mutableStateOf("")}
    var tagInput by rememberSaveable{mutableStateOf("")}
    var toolSearch by rememberSaveable{mutableStateOf("")}
    var toolIds by rememberSaveable{mutableStateOf(arrayListOf<String>())}
    var routeId by rememberSaveable{mutableStateOf(AdvancedDrawingPage.Shapes.id)}
    var left by rememberSaveable{mutableStateOf(true)};var right by rememberSaveable{mutableStateOf(true)}
    var bottom by rememberSaveable{mutableStateOf(true)};var guides by rememberSaveable{mutableStateOf(true)}
    var info by remember{mutableStateOf<String?>(null)}
    var pending by remember{mutableStateOf<ByteArray?>(null)}
    var previewMode by rememberSaveable{mutableStateOf("library")}
    var sharePack by rememberSaveable{mutableStateOf(false)}
    var busy by remember{mutableStateOf(false)}
    val selected=records.find{it.id==selectedId}
    val selectedBrush=brushState.allProfiles.find{it.id==selectedId}
    val savedCount=records.count{r->r.type!="brush"||brushState.allProfiles.find{it.id==r.id}?.origin!="built-in"}
    val tagged=if(query.isBlank())emptySet()else engine.advancedToolPresetIdsMatchingTag(query)
    val collectionIds=brushState.collections.find{it.id==collection}?.brushIds.orEmpty()
    val rows=records.filter{(tab=="all"||it.type==tab)&&(tab!="all"||collection!="all"||it.type!="brush"||brushState.allProfiles.find{b->b.id==it.id}?.origin!="built-in")&&(collection=="all"||it.description==collection||it.type==collection||it.id in collectionIds||collection=="favorites"&&engine.isAdvancedToolPresetFavorite(it.id))&&
        (query.isBlank()||it.name.contains(query,true)||it.description.contains(query,true)||it.id in tagged)}
    fun perform(action:()->Boolean):Boolean{engine.clearReportedError();return try{val ok=action();if(ok){onMutation();info=null}else info=engine.lastError?:"That preset action needs an active compatible drawing element.";ok}catch(e:Exception){info=e.message;false}}
    fun apply(r:PresetRecord){perform{when(r.type){"brush"->engine.selectAdvancedBrush(r.id);"vector"->engine.applyAdvancedVectorPreset(r.id);"effect"->engine.applyAdvancedEffectPreset(r.id);"sets"->engine.applyAdvancedToolSet(r.id);else->{
        val target=state.layoutPresets.find{it.id==r.id}?.layout?.routeId?.let{AdvancedDrawingPage.fromId(it)}
        require(target!=null&&target in advancedLayoutPages){"This layout targets a workspace without editable side panels. Choose a supported drawing inspector."}
        engine.applyAdvancedLayoutPreset(r.id)
    }}}.also{ok->
        if(ok){info="Applied ${r.name}";if(r.type=="layouts")state.layoutPresets.find{it.id==r.id}?.layout?.routeId?.let{AdvancedDrawingPage.fromId(it)}?.let(onPageChange)}
    }}
    val importer=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null){busy=true;scope.launch{
        try{val bytes=withContext(Dispatchers.IO){context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(AdvancedToolPresetCodec.MAX_BYTES)}?:error("Could not read preset pack")}
            val isBrush=runCatching{org.json.JSONObject(bytes.toString(Charsets.UTF_8)).optString("kind")=="grapsee-brush-pack"}.getOrDefault(false)
            val applied=perform{if(isBrush)engine.importAdvancedBrushes(bytes.toString(Charsets.UTF_8))else engine.importAdvancedToolPresets(bytes)}
            if(applied)info="Imported actual local preset pack"
        }catch(e:Exception){info=e.message}finally{busy=false}
    }}}
    val exporter=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")){uri->
        val bytes=pending;pending=null;if(uri!=null&&bytes!=null)scope.launch{try{withContext(Dispatchers.IO){context.contentResolver.openOutputStream(uri,"w")?.use{it.write(bytes)}?:error("Could not write preset pack")};info="Preset pack exported"}catch(e:Exception){info=e.message}}
    }
    fun export(share:Boolean,brushPack:Boolean){scope.launch{try{
        val chosenCollection=brushState.collections.find{it.id==collection}
        val brushIds=when{
            chosenCollection!=null->chosenCollection.brushIds
            selected?.type=="brush"->listOf(selected.id)
            else->(brushState.custom.map{it.id}+brushState.imported.map{it.id}+brushState.collections.flatMap{it.brushIds}).distinct().ifEmpty{listOf(brushState.selectedId)}
        }
        val bytes=if(brushPack)engine.exportAdvancedBrushes(brushIds).toByteArray()else engine.exportAdvancedToolPresets()
        require(bytes.isNotEmpty()){"Preset encoder produced no output."}
        val filename=if(brushPack)"Grapsee-brush.gbrush"else"Grapsee-tools.gtools"
        if(!share){pending=bytes;exporter.launch(filename)}else{
            val file=withContext(Dispatchers.IO){File(context.filesDir,"editor-media/preset-${UUID.randomUUID()}/$filename").apply{parentFile?.mkdirs();writeBytes(bytes)}}
            val uri=FileProvider.getUriForFile(context,context.packageName+".editorfiles",file)
            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply{type="application/octet-stream";putExtra(Intent.EXTRA_STREAM,uri);addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)},"Share local preset pack"))
        }
    }catch(e:Exception){info=e.message}}}
    AdvancedStudioFrame("11.20  Custom Tool Presets","presets",dark,onClose,modifier,modern=true,
        actions={p,m->AdvButton(p,m,"This device","advanced-preset-device-library",{dialog="device-library"},glyph=StudioGlyph.Layers,compact=true);AdvIcon(p,m,StudioGlyph.More,"Preset workspaces","advanced-presets-more",{dialog="pages"});
            AdvButton(p,m,"Save All","advanced-drawing-save",onSave,glyph=StudioGlyph.Check,chosen=true)},
        footer={p,m->Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),horizontalArrangement=Arrangement.spacedBy(m.gap),verticalAlignment=Alignment.CenterVertically){
            AdvButton(p,m,"Create New Preset","advanced-preset-create",{name="";toolIds=arrayListOf();dialog="create"},glyph=StudioGlyph.Plus,chosen=true)
            AdvButton(p,m,"Duplicate","advanced-preset-duplicate",{name=selected?.name.orEmpty()+" Copy";dialog="duplicate"},glyph=StudioGlyph.Duplicate,enabled=selected!=null)
            AdvButton(p,m,"Import…","advanced-preset-import",{importer.launch(arrayOf("*/*"))},glyph=StudioGlyph.Import,enabled=!busy)
            AdvButton(p,m,"Export…","advanced-preset-export",{sharePack=false;dialog="export-pack"},glyph=StudioGlyph.Export,enabled=records.isNotEmpty())
            AdvButton(p,m,"Share","advanced-preset-share",{sharePack=true;dialog="export-pack"},glyph=StudioGlyph.Export,enabled=records.isNotEmpty())
            Spacer(Modifier.weight(1f));AdvText("Offline · saved with drawing",p,m,15,muted=true)
        }}
    ){p,m->
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,listOf(AdvTab("canvas","Canvas",StudioGlyph.Shapes),AdvTab("brush-library","Tools",StudioGlyph.Brush),AdvTab("layers","Layers",StudioGlyph.Layers),
                AdvTab("import-export","Assets",StudioGlyph.Import),AdvTab("effects","Effects",StudioGlyph.Blend),AdvTab("vector-paths","Vector",StudioGlyph.Vector),
                AdvTab("transform","Transform",StudioGlyph.Transform),AdvTab("presets","Presets",StudioGlyph.Colour),AdvTab("stylus","Settings",StudioGlyph.More)),
                "presets",{if(it=="canvas")onClose()else AdvancedDrawingPage.fromId(it)?.let(onPageChange)},Modifier.weight(.063f),tag="advanced-presets-rail")
            Column(Modifier.weight(.937f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                Box(Modifier.fillMaxWidth().advPanel(p,m.radius)){
                    if(dark)ornament?.let{Image(it.asImageBitmap(),null,Modifier.align(Alignment.CenterEnd).fillMaxWidth(.51f).height(m.d(88,40f)),contentScale=ContentScale.Crop)}
                    Row(Modifier.fillMaxWidth().padding(m.gap),verticalAlignment=Alignment.CenterVertically){
                        StudioGlyphView(StudioGlyph.Colour,p.olive,Modifier.size(m.d(58,30f)))
                        Column(Modifier.weight(1f).padding(start=m.gap)){AdvText("Custom Tool Presets",p,m,36,strong=true);AdvText("Create, customize and organize actual drawing, brush, vector and effect presets.",p,m,17,muted=true)}
                    }
                }
                AdvTabs(p,m,listOf(AdvTab("all","My Presets",StudioGlyph.Colour),AdvTab("brush","Brush Presets",StudioGlyph.Brush),AdvTab("vector","Vector Presets",StudioGlyph.Vector),AdvTab("sets","Tool Sets",StudioGlyph.Grid),AdvTab("effect","Effect Presets",StudioGlyph.Blend),AdvTab("layouts","Workspace Layouts",StudioGlyph.Layers)),tab,"advanced-presets-tab",{tab=it;collection="all";selectedId=null})
                Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                    AdvPane(p,m,Modifier.weight(.355f),scroll=false,tag="advanced-preset-library"){
                        Row(verticalAlignment=Alignment.CenterVertically){AdvText("Preset Library (${if(tab=="all"&&collection=="all")savedCount else rows.size})",p,m,25,Modifier.weight(1f),strong=true)
                            AdvIcon(p,m,StudioGlyph.More,"List view","advanced-preset-list",{grid=false},!grid);AdvIcon(p,m,StudioGlyph.Grid,"Grid view","advanced-preset-grid",{grid=true},grid)}
                        AdvField(p,m,query,{query=it.take(100)},"advanced-preset-search",Modifier.fillMaxWidth(),"Search presets…")
                        Row(Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            Column(Modifier.weight(.39f).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                val choices=listOf("all" to "All Presets","favorites" to "Favorites","brush" to "Drawing","vector" to "Vector","effect" to "Effects","sets" to "My Sets","layouts" to "Layouts")
                                choices.forEach{(id,title)->AdvCategoryRow(p,m,title,"advanced-preset-group-$id",{collection=id},StudioGlyph.Grid,collection==id,count=records.count{id=="all"||it.type==id||id=="favorites"&&engine.isAdvancedToolPresetFavorite(it.id)})}
                                brushState.collections.forEach{c->
                                    AdvCategoryRow(p,m,c.name,"advanced-preset-collection-${c.id}",{collection=c.id;tab="all"},StudioGlyph.Grid,collection==c.id,count=c.brushIds.count{b->records.any{it.id==b}})
                                    if(collection==c.id)AdvButton(p,m,"Remove collection","advanced-preset-collection-remove-${c.id}",{
                                        if(perform{engine.removeAdvancedBrushCollection(c.id)})collection="all"
                                    },glyph=StudioGlyph.Trash,danger=true,compact=true)
                                }
                                AdvButton(p,m,"New Collection","advanced-preset-new-collection",{name="";toolIds=arrayListOf();dialog="collection"},glyph=StudioGlyph.Plus)
                            }
                            LazyColumn(Modifier.weight(.61f),verticalArrangement=Arrangement.spacedBy(m.gap)){
                                if(rows.isEmpty())item{AdvText("No saved presets here. Create from actual selected artwork or current brush.",p,m,17,muted=true,maxLines=5)}
                                items(if(grid)rows.chunked(2)else rows.chunked(1)){group->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){group.forEach{r->
                                    Column(Modifier.weight(1f).advPanel(p,m.d(10,5f),r.id==selectedId).padding(m.gap)){
                                        val vector=state.vectorPresets.find{it.id==r.id};val brush=brushState.allProfiles.find{it.id==r.id}
                                        if(vector!=null)PresetVectorPreview(p,m,vector,Modifier.fillMaxWidth().height(m.d(75,43f)))
                                        else if(brush!=null)PresetBrushPreview(p,m,brush,Modifier.fillMaxWidth().height(m.d(75,43f)))
                                        else StudioGlyphView(r.icon,p.olive,Modifier.fillMaxWidth().height(m.d(75,43f)))
                                        AdvButton(p,m,r.name,"advanced-preset-card-${r.id}",{selectedId=r.id},Modifier.fillMaxWidth(),chosen=r.id==selectedId,compact=true)
                                        Row(verticalAlignment=Alignment.CenterVertically){
                                            AdvText(r.description,p,m,14,Modifier.weight(1f),muted=true,maxLines=2)
                                            AdvFavouriteIcon(p,m,"Favorite ${r.name}","advanced-preset-favorite-${r.id}",engine.isAdvancedToolPresetFavorite(r.id),{perform{engine.toggleAdvancedToolPresetFavorite(r.id)}},px=36)
                                        }
                                    }
                                };if(group.size==1&&grid)Spacer(Modifier.weight(1f))}}
                            }
                        }
                    }
                    AdvPane(p,m,Modifier.weight(.421f),tag="advanced-preset-editor"){
                        if(selected==null){AdvText("Your preset details",p,m,28,strong=true);AdvText("Select a saved preset, or create one from the current real drawing.",p,m,18,muted=true,maxLines=5)}
                        else{
                            Row(verticalAlignment=Alignment.CenterVertically){StudioGlyphView(selected.icon,p.olive,Modifier.size(m.d(55,28f)));AdvText(selected.name,p,m,29,Modifier.weight(1f),strong=true,maxLines=2)
                                AdvFavouriteIcon(p,m,"Favorite ${selected.name}","advanced-preset-favorite-selected",engine.isAdvancedToolPresetFavorite(selected.id),{perform{engine.toggleAdvancedToolPresetFavorite(selected.id)}})
                                AdvIcon(p,m,StudioGlyph.More,"Preset actions","advanced-preset-actions",{dialog="actions"})}
                            AdvText(selected.description,p,m,18,muted=true)
                            val brush=brushState.allProfiles.find{it.id==selected.id};val vector=state.vectorPresets.find{it.id==selected.id}
                            val effect=state.effectPresets.find{it.id==selected.id};val set=state.toolSets.find{it.id==selected.id};val layout=state.layoutPresets.find{it.id==selected.id}
                            when{
                                brush!=null->{
                                    PresetBrushPreview(p,m,brush,Modifier.fillMaxWidth().height(m.d(130,70f)),"stroke")
                                    val active=brushState.selectedId==brush.id;val settings=if(active)brushState.selectedProfile.settings else brush.settings
                                    AdvButton(p,m,"Edit full brush settings","advanced-preset-edit-brush",{if(perform{engine.selectAdvancedBrush(brush.id)})onPageChange(AdvancedDrawingPage.BrushEditor)},glyph=StudioGlyph.Brush)
                                    AdvSlider(p,m,"Size","advanced-preset-brush-size",settings.size,.5..512.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(size=v))}})
                                    AdvSlider(p,m,"Opacity","advanced-preset-brush-opacity",settings.opacity,0.0..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(opacity=v))}})
                                    AdvSlider(p,m,"Flow","advanced-preset-brush-flow",settings.flow,0.0..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(flow=v))}})
                                    AdvSlider(p,m,"Hardness","advanced-preset-brush-hardness",settings.hardness,0.0..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(hardness=v))}})
                                    AdvSlider(p,m,"Spacing","advanced-preset-brush-spacing",settings.spacing,.01..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(spacing=v))}})
                                    AdvSlider(p,m,"Smoothing","advanced-preset-brush-smoothing",settings.smoothing,0.0..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(smoothing=v))}})
                                    AdvSlider(p,m,"Stabilisation","advanced-preset-brush-stabilization",settings.stabilization?:0.0,0.0..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(stabilization=v))}})
                                    AdvSlider(p,m,"Angle","advanced-preset-brush-angle",settings.angle,-180.0..180.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(angle=v))}},format={"${it.toInt()}°"})
                                    AdvSlider(p,m,"Roundness","advanced-preset-brush-roundness",settings.roundness,.05..1.0,{v->perform{engine.selectAdvancedBrush(brush.id)&&engine.updateAdvancedBrushSettings(settings.copy(roundness=v))}})
                                    AdvButton(p,m,if(brush.origin=="custom")"Save brush changes"else"Save custom copy","advanced-preset-save-brush",{perform{engine.selectAdvancedBrush(brush.id)&&engine.saveAdvancedBrush(brush.name,false)}},glyph=StudioGlyph.Check)
                                }
                                vector!=null->{PresetVectorPreview(p,m,vector,Modifier.fillMaxWidth().height(m.d(260,118f)))
                                    AdvText("${vector.region.contours.size} editable contours · ${vector.region.contours.sumOf{it.nodes.size}} nodes",p,m,18)
                                    AdvText("Apply inserts actual editable geometry and its saved fill/stroke settings.",p,m,17,muted=true,maxLines=4)}
                                effect!=null->{AdvText("Saved adjustment and effect stack",p,m,20,strong=true);effect.stack.effects.forEach{e->AdvText("${e.effectId} · ${(e.amount*100).toInt()}%",p,m,17)}
                                    AdvText("Applies to the real active layer; opens Effects to refine it.",p,m,16,muted=true,maxLines=4)}
                                set!=null->set.toolIds.forEach{id->AdvText(DrawingCatalog.find(id)?.name?:id,p,m,17)}
                                layout!=null->{AdvText("Workspace: ${AdvancedDrawingPage.fromId(layout.layout.routeId)?.title}",p,m,20,strong=true)
                                    listOf("Left panel" to layout.layout.showLeftPanel,"Right panel" to layout.layout.showRightPanel,"Bottom bar" to layout.layout.showBottomBar,"Guides" to layout.layout.showGuides).forEach{(label,visible)->AdvText("$label: ${if(visible)"Shown"else"Hidden"}",p,m,17)}
                                }
                            }
                            Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){
                                AdvButton(p,m,"Apply","advanced-preset-apply",{apply(selected)},Modifier.weight(1f),StudioGlyph.Check,chosen=true)
                                AdvButton(p,m,"Shortcut","advanced-preset-shortcut",{shortcut=state.shortcuts?.entries?.firstOrNull{it.value==selected.id}?.key.orEmpty();dialog="shortcut"},glyph=StudioGlyph.More)
                            }
                            if(selectedBrush?.origin=="built-in")AdvText("Built-in brush can be duplicated, not deleted.",p,m,16,muted=true,maxLines=3)
                            else AdvButton(p,m,"Delete preset","advanced-preset-delete",{dialog="delete"},glyph=StudioGlyph.Eraser,danger=true)
                        }
                        info?.let{AdvText(it,p,m,17,muted=true,maxLines=7)}
                    }
                    AdvPane(p,m,Modifier.weight(.224f),tag="advanced-preset-preview"){
                        AdvSectionTitle(p,m,"Preset Preview")
                        val vector=state.vectorPresets.find{it.id==selectedId};val brush=brushState.allProfiles.find{it.id==selectedId}
                        if(vector!=null)PresetVectorPreview(p,m,vector,Modifier.fillMaxWidth().height(m.d(265,135f)))
                        else if(brush!=null){PresetBrushPreview(p,m,brush,Modifier.fillMaxWidth().height(m.d(265,135f)),previewMode);AdvTabs(p,m,listOf(AdvTab("library","Marks"),AdvTab("stroke","Stroke"),AdvTab("tip","Tip")),previewMode,"advanced-preset-preview-mode",{previewMode=it})}
                        else{
                            val effect=state.effectPresets.find{it.id==selectedId}
                            val candidate=remember(engine.document,effect){
                                val d=engine.document;if(effect==null)d else d.copy(frames=d.frames.map{f->if(f.id==d.activeFrameId)f.copy(layers=f.layers.map{l->if(l.id==d.activeLayerId)l.copy(advancedImageEffects=effect.stack)else l})else f})
                            }
                            AdvancedArtworkThumb(p,m,candidate,Modifier.fillMaxWidth().height(m.d(265,135f)),"advanced-preset-drawing-preview",maxDimension=256)
                            if(effect!=null)AdvText("Actual preview with saved effect applied to active layer",p,m,15,muted=true,maxLines=3)
                        }
                        AdvSectionTitle(p,m,"Preset Details")
                        AdvText("Stored locally in your drawing",p,m,16,muted=true,maxLines=3)
                        selected?.let{AdvText("Type: ${it.type}",p,m,17);AdvText("ID: ${it.id.take(8)}",p,m,16,muted=true)
                            AdvText("Shortcut: ${state.shortcuts?.entries?.firstOrNull{e->e.value==it.id}?.key?:"Not assigned"}",p,m,16)
                            AdvSectionTitle(p,m,"Tags")
                            val tags=engine.advancedToolPresetTags(it.id)
                            tags.forEach{tag->Row(verticalAlignment=Alignment.CenterVertically){AdvText(tag,p,m,16,Modifier.weight(1f),maxLines=2)
                                AdvIcon(p,m,StudioGlyph.Close,"Remove tag $tag","advanced-preset-tag-remove-$tag",{perform{engine.setAdvancedToolPresetTags(it.id,tags-tag)}},px=34)}}
                            AdvField(p,m,tagInput,{tagInput=it.takeCompleteGraphemes(48)},"advanced-preset-tag-input",Modifier.fillMaxWidth(),"Add label")
                            AdvButton(p,m,"Add tag","advanced-preset-tag-add",{if(perform{engine.setAdvancedToolPresetTags(it.id,tags+tagInput)})tagInput=""},Modifier.fillMaxWidth(),StudioGlyph.Plus,enabled=tagInput.isNotBlank()&&tags.size<12)
                        }
                    }
                }
            }
        }
        when(dialog){
            "device-library"->AdvancedPresetDeviceDialog(p,m,engine,onMutation,{dialog=null})
            "pages"->AdvDialog(p,m,"Drawing workspaces","advanced-preset-pages",{dialog=null}){readyAdvancedDrawingPages.forEach{page->AdvButton(p,m,page.title,"advanced-preset-open-${page.id}",{dialog=null;onPageChange(page)},Modifier.fillMaxWidth(),advancedPageGlyph(page))}}
            "create","duplicate","collection"->AdvDialog(p,m,when(dialog){"duplicate"->"Duplicate preset";"collection"->"New brush collection";else->"Create New Preset"},"advanced-preset-create-dialog",{dialog=null}){
                AdvField(p,m,name,{name=it.takeCompleteGraphemes(120)},"advanced-preset-name",Modifier.fillMaxWidth(),"Preset name")
                var kind by remember(tab,dialog){mutableStateOf(if(tab=="all")"brush"else tab)}
                if(dialog=="create")AdvTabs(p,m,listOf(AdvTab("brush","Brush"),AdvTab("vector","Vector"),AdvTab("effect","Effects"),AdvTab("sets","Tools"),AdvTab("layouts","Layout")),kind,"advanced-preset-create-kind",{kind=it})
                if(dialog=="collection"||kind=="sets"&&dialog=="create"){
                    AdvField(p,m,toolSearch,{toolSearch=it},"advanced-preset-tool-search",Modifier.fillMaxWidth(),"Find tools")
                    val available=if(dialog=="collection")brushState.allProfiles.map{it.id to it.name}else DrawingCatalog.tools.map{it.id to it.name}
                    available.filter{it.second.contains(toolSearch,true)}.take(64).forEach{(id,label)->AdvToggle(p,m,label,"advanced-preset-choice-$id",id in toolIds){v->toolIds=ArrayList(if(v)toolIds+id else toolIds-id)}}
                }
                if(dialog=="create"&&kind=="vector")AdvText("Source: ${engine.selection.singleOrNull()?.let{engine.advancedVectorRegion(it)}?.let{"Selected editable vector"}?:"Select one editable vector in the Vector workspace first"}",p,m,18,muted=true,maxLines=5)
                if(dialog=="create"&&kind=="layouts"){
                    advancedLayoutPages.forEach{page->AdvButton(p,m,page.title,"advanced-preset-layout-${page.id}",{routeId=page.id},Modifier.fillMaxWidth(),chosen=routeId==page.id)}
                    AdvToggle(p,m,"Left panel","advanced-preset-layout-left",left){left=it};AdvToggle(p,m,"Right panel","advanced-preset-layout-right",right){right=it}
                    AdvToggle(p,m,"Bottom bar","advanced-preset-layout-bottom",bottom){bottom=it};AdvToggle(p,m,"Guides","advanced-preset-layout-guides",guides){guides=it}
                }
                AdvButton(p,m,"Create","advanced-preset-confirm",{
                    val ok=perform{when(dialog){
                        "collection"->engine.createAdvancedBrushCollection(name,toolIds)
                        "duplicate"->selected?.let{r->if(r.type=="brush")engine.selectAdvancedBrush(r.id)&&engine.saveAdvancedBrush(name,true)else engine.duplicateAdvancedToolPreset(r.id,name)}?:false
                        else->when(kind){"brush"->engine.saveAdvancedBrush(name,true);"vector"->engine.selection.singleOrNull()?.let{engine.saveAdvancedVectorPreset(name,it)}?:false
                            "effect"->engine.saveAdvancedEffectPreset(name);"sets"->engine.saveAdvancedToolSet(name,toolIds)
                            else->engine.saveAdvancedLayoutPreset(name,AdvancedWorkspaceLayout(routeId,left,right,bottom,guides))}
                    }}
                    if(ok){if(dialog=="create")tab=kind;dialog=null;info="Preset saved locally"}
                },Modifier.fillMaxWidth(),StudioGlyph.Check,chosen=true,enabled=name.isNotBlank())
            }
            "delete"->AdvDialog(p,m,"Delete saved preset?","advanced-preset-delete-dialog",{dialog=null}){
                AdvText("Artwork already made with it stays intact.",p,m,18,muted=true)
                AdvButton(p,m,"Delete","advanced-preset-delete-confirm",{selected?.let{r->if(perform{if(r.type=="brush")engine.deleteAdvancedBrush(r.id)else engine.deleteAdvancedToolPreset(r.id)}){selectedId=null;dialog=null}}},Modifier.fillMaxWidth(),danger=true)
            }
            "shortcut"->AdvDialog(p,m,"Keyboard shortcut","advanced-preset-shortcut-dialog",{dialog=null}){
                AdvField(p,m,shortcut,{shortcut=it.lowercase().filter(Char::isLetterOrDigit).take(1)},"advanced-preset-shortcut-key",Modifier.fillMaxWidth(),"One letter or number")
                AdvText("Press the assigned key with the drawing canvas focused. Empty clears this shortcut.",p,m,17,muted=true,maxLines=5)
                AdvButton(p,m,"Assign","advanced-preset-shortcut-confirm",{selected?.let{r->if(perform{engine.setAdvancedToolPresetShortcut(r.id,shortcut.takeIf{it.isNotEmpty()})})dialog=null}},Modifier.fillMaxWidth(),chosen=true)
            }
            "export-pack"->AdvDialog(p,m,if(sharePack)"Share preset pack"else"Export preset pack","advanced-preset-export-pack-dialog",{dialog=null}){
                AdvText("These are two real portable local files. Brush packs preserve selected brush definitions and complete included collections. Tool metadata preserves vector/effect/tool/layout presets and associated tags, stars and shortcuts. Transfer referenced custom brush definitions first, then the metadata pack. GDRAW preserves the full editable drawing and both kinds of state.",p,m,17,muted=true,maxLines=9)
                AdvButton(p,m,"Brush definitions / collections (.gbrush)","advanced-preset-export-brush-pack",{dialog=null;export(sharePack,true)},Modifier.fillMaxWidth(),StudioGlyph.Brush)
                AdvButton(p,m,"Portable tool metadata (.gtools)","advanced-preset-export-tool-pack",{dialog=null;export(sharePack,false)},Modifier.fillMaxWidth(),StudioGlyph.Export,chosen=true)
            }
            "actions"->AdvDialog(p,m,"Preset actions","advanced-preset-actions-dialog",{dialog=null}){
                AdvButton(p,m,"Apply","advanced-preset-menu-apply",{selected?.let(::apply);dialog=null},Modifier.fillMaxWidth())
                AdvButton(p,m,"Duplicate","advanced-preset-menu-duplicate",{name=selected?.name.orEmpty()+" Copy";dialog="duplicate"},Modifier.fillMaxWidth())
                AdvButton(p,m,"Export","advanced-preset-menu-export",{sharePack=false;dialog="export-pack"},Modifier.fillMaxWidth())
            }
        }
    }
}
