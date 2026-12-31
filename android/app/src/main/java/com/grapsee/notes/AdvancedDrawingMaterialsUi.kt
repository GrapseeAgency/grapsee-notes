package com.grapsee.notes

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Base64
import kotlin.math.max
import kotlin.math.roundToInt

@Composable private fun MaterialPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,id:String,modifier:Modifier,settings:AdvancedMaterialOverlay?=null){
    val bitmap by produceState<Bitmap?>(null,id,settings){
        value=withContext(Dispatchers.Default){
            try{
                if(id=="custom")settings?.customImage?.pngBase64?.let{encoded->Base64.getDecoder().decode(encoded).let{BitmapFactory.decodeByteArray(it,0,it.size)}}
                else AdvancedMaterialEffects.materialPreview(id,96,settings)?.let{Bitmap.createBitmap(it.pixels,it.width,it.height,Bitmap.Config.ARGB_8888)}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        }
    }
    Box(modifier.advPanel(p,m.d(11,6f)).padding(m.d(3,2f)).testTag("advanced-material-preview-$id"),contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),"Actual material preview",Modifier.fillMaxSize().clip(RoundedCornerShape(m.d(9,4f))),contentScale=ContentScale.Crop)}
            ?:StudioGlyphView(StudioGlyph.Texture,p.gold,Modifier.size(m.d(31,19f)))
    }
}
private val stampCatalog=listOf("stamp.leaf" to "Leaf","stamp.flower" to "Flower","stamp.star" to "Star","stamp.dots" to "Dots",
    "material.sticker" to "Sticker","stamp.pattern" to "Pattern")
@Composable private fun StampCatalogPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,id:String,modifier:Modifier){
    val raster by produceState<Bitmap?>(null,id){
        value=withContext(Dispatchers.Default){
            try{
                val shape=if(id=="material.sticker")"sticker"else id.substringAfter('.')
                val doc=DrawingDocument(width=128,height=128,transparentPaper=true,paperTexture=false)
                val value=DrawingObject(kind="stamp",toolId=id,shape=shape,points=listOf(DrawingPoint(.5,.5)),color="#D8BE84",size=89.0)
                val frame=doc.activeFrame.copy(layers=listOf(doc.activeLayer.copy(objects=listOf(value))))
                DrawingRaster.render(doc.copy(frames=listOf(frame)),maxDimension=128)
            }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
        }
    }
    Box(modifier.advPanel(p,m.radius).padding(m.d(4,3f)),contentAlignment=Alignment.Center){
        raster?.let{Image(it.asImageBitmap(),"Actual stamp sample",Modifier.fillMaxSize(),contentScale=ContentScale.Fit)}
            ?:StudioGlyphView(StudioGlyph.Stamp,p.gold,Modifier.size(m.d(30,18f)))
    }
}
@Composable internal fun AdvancedMaterialsWorkspace(engine:DrawingEngine,dark:Boolean,revision:Int,onMutation:()->Unit,
    onPageChange:(AdvancedDrawingPage)->Unit,onClose:()->Unit,onPortraitTool:(String)->Unit,onSave:()->Unit,modifier:Modifier=Modifier,
    paperNative:Boolean=false,onFullControls:()->Unit={}){
    val hint=remember{AdvancedDrawingNavigationHint.consume(engine,AdvancedDrawingPage.Materials)}
    var category by rememberSaveable{mutableStateOf("all")}
    var kind by rememberSaveable{mutableStateOf(if(hint=="stamps"||hint=="patterns"||paperNative&&hint==null)"stamps"else if(hint=="textures")"textures"else"materials")}
    var tab by rememberSaveable{mutableStateOf("properties")}
    var library by rememberSaveable{mutableStateOf(false)}
    var favoritesOnly by rememberSaveable{mutableStateOf(false)}
    var busy by remember{mutableStateOf(false)}
    // Explicit current operation ownership cannot be bypassed by a stale
    // segment/route callback changing the visible mode during real placement.
    var stampPlacing by remember{mutableStateOf(false)}
    var pickerMode by rememberSaveable{mutableStateOf("texture")}
    var feedback by remember{mutableStateOf<String?>(null)}
    val scope=rememberCoroutineScope();val context=LocalContext.current
    val doc=engine.document;val layer=doc.activeLayer
    val paper=paperNative&&LocalGrapseePaper.current
    var catDraft by remember(engine){mutableStateOf(PaperStampChoiceMemory.current(engine))}
    fun updateCatDraft(next:PaperStampChoices){
        if(!busy){PaperStampChoiceMemory.remember(engine,next);catDraft=next}
    }
    fun guardStampRoute(action:()->Unit){
        withPaperStampNavigation(paper,stampPlacing,{feedback="Please wait while the sticker is being placed."},action)
    }
    fun guardedFullControls(){guardStampRoute(onFullControls)}
    androidx.activity.compose.BackHandler(enabled=paperStampNavigationBlocked(paper,stampPlacing)){
        feedback="Please wait while the sticker is being placed."
    }
    val material=layer.advancedMaterial
    val value=material?:AdvancedMaterialOverlay()
    val favorites=doc.advancedMaterialFavorites.orEmpty()
    val profiles=AdvancedMaterialCatalog.profiles
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!busy){
            val snapshot=engine.document;busy=true
            scope.launch{
                try{
                    if(pickerMode=="sticker"){
                        val sticker=withContext(Dispatchers.IO){
                            val bytes=context.contentResolver.openInputStream(uri)?.use{it.readBytesBounded(20*1024*1024)}?:error("Could not open selected sticker.")
                            val name=context.contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use{c->if(c.moveToFirst())c.getString(0)else null}?:"Custom sticker"
                            val kind=when(name.substringAfterLast('.',"").lowercase()){"jpg","jpeg"->"jpeg";"webp"->"webp";"heic","heif"->"heic";else->"png"}
                            AdvancedImportExportMedia.raster(bytes,name,kind)
                        }
                        require(engine.document==snapshot){"The drawing changed. Choose the sticker again."}
                        val fit=fitDrawingImage(sticker.width,sticker.height,snapshot.width,snapshot.height)
                        if(engine.insertAdvancedImage(sticker.pngBase64,sticker.name,sticker.kind,fit.first,fit.second)){onMutation();feedback="Custom sticker inserted as actual editable image."}
                        else feedback=engine.lastError?:"Could not insert sticker."
                        return@launch
                    }
                    val custom=withContext(Dispatchers.IO){
                        val resolver=context.contentResolver
                        val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
                        resolver.openInputStream(uri)?.use{BitmapFactory.decodeStream(it,null,bounds)}?:Unit
                        require(bounds.outWidth in 1..16384&&bounds.outHeight in 1..16384){"Unsupported image or dimensions."}
                        var sample=1;while(max(bounds.outWidth,bounds.outHeight)/sample>1536)sample*=2
                        var image=resolver.openInputStream(uri)?.use{BitmapFactory.decodeStream(it,null,BitmapFactory.Options().apply{inSampleSize=sample;inPreferredConfig=Bitmap.Config.ARGB_8888})}
                            ?:error("Could not decode selected texture.")
                        try{
                            val factor=minOf(1.0,768.0/max(image.width,image.height))
                            if(factor<1){val scaled=Bitmap.createScaledBitmap(image,(image.width*factor).roundToInt().coerceAtLeast(1),(image.height*factor).roundToInt().coerceAtLeast(1),true);if(scaled!==image){image.recycle();image=scaled}}
                            var bytes=StudioMedia.png(image)
                            while(bytes.size>2*1024*1024&&max(image.width,image.height)>64){
                                val scaled=Bitmap.createScaledBitmap(image,(image.width*.8).roundToInt().coerceAtLeast(1),(image.height*.8).roundToInt().coerceAtLeast(1),true)
                                image.recycle();image=scaled;bytes=StudioMedia.png(image)
                            }
                            require(bytes.size<=2*1024*1024){"Custom texture exceeds editable budget."}
                            val name=runCatching{resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use{c->if(c.moveToFirst())c.getString(0)else null}}.getOrNull()
                            AdvancedMaterialImage((name?: "Custom texture").takeCompleteGraphemes(60),image.width,image.height,Base64.getEncoder().encodeToString(bytes))
                        }finally{image.recycle()}
                    }
                    require(engine.document==snapshot){"The drawing changed. Choose the texture again."}
                    if(engine.setAdvancedMaterial(AdvancedMaterialOverlay(materialId="custom",customImage=custom))){onMutation();feedback="Custom texture applied to the actual selected layer."}
                    else feedback=engine.lastError?:"Could not apply custom texture."
                }catch(e:kotlinx.coroutines.CancellationException){throw e}catch(e:Exception){feedback=e.message?.take(160)?:"Could not import texture."}
                catch(_:OutOfMemoryError){feedback="Not enough memory for this image. Your drawing is unchanged."}finally{busy=false}
            }
        }
    }
    AdvancedCanvasFrame(engine,dark,AdvancedDrawingPage.Materials,revision,onMutation,
        {page->guardStampRoute{onPageChange(page)}},{guardStampRoute(onClose)},{id->guardStampRoute{onPortraitTool(id)}},
        {guardStampRoute(onSave)},modifier,
        paperNative=paperNative,onFullControls=::guardedFullControls,
        onPendingPreviewAction=if(paper)::guardStampRoute else null,
        // Always consult the current guard for Paper Materials dialogs,
        // including actions captured in the composition before Place.
        paperGuardChromeDialogs=paper,footer={p,m,s->
            Row(Modifier.fillMaxWidth().advPanel(p,m.d(36,18f)).padding(m.gap).horizontalScroll(rememberScrollState()),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvButton(p,m,"Preset Packs","advanced-material-pack-menu",{library=true},glyph=StudioGlyph.Layers,chosen=true)
                AdvFavouriteIcon(p,m,"Show favourite materials","advanced-material-show-favorites",favoritesOnly,{favoritesOnly=!favoritesOnly},outlinedButton=true)
                if(kind=="stamps")stampCatalog.forEach{(id,label)->Column(Modifier.width(m.d(95,54f)).clickable{s.chooseTool(id)},horizontalAlignment=Alignment.CenterHorizontally){
                    StampCatalogPreview(p,m,id,Modifier.fillMaxWidth().height(m.d(62,39f)));AdvText(label,p,m,14,center=true)
                }}
                else{
                    val items=if(favoritesOnly)profiles.filter{it.id in favorites}else AdvancedMaterialCatalog.featuredIds.mapNotNull(AdvancedMaterialCatalog::profile)
                    items.forEach{profile->Column(Modifier.width(m.d(90,53f)).advPanel(p,m.d(11,6f),material?.materialId==profile.id).padding(m.d(3,2f))
                        .testTag("advanced-material-featured-${profile.id}").clickable{s.perform{engine.setAdvancedMaterial(value.copy(materialId=profile.id,customImage=null))}},
                        horizontalAlignment=Alignment.CenterHorizontally){
                        MaterialPreview(p,m,profile.id,Modifier.fillMaxWidth().height(m.d(60,37f)));AdvText(profile.name,p,m,14,center=true,maxLines=2)
                    }}
                }
            }
        }
    ){p,m,s->
        fun update(next:AdvancedMaterialOverlay){s.perform{engine.setAdvancedMaterial(next)}}
        fun choose(id:String){update(value.copy(materialId=id,customImage=null))}
        if(paper){
            val pp=GrapseePaperPalette(dark);val regular=paperGeometryRegular(m)
            val cat=paperCatStamps.firstOrNull{it.key==catDraft.key}?:paperCatStamps.first()
            val resource=remember(context,cat){paperCatResource(context,cat)}
            fun placeCat(){
                if(busy||kind!="stamps"||engine.document.activeLayer.locked)return
                // Resolve one exact current choice at the action boundary.
                // A rapid native card tap and Place can occur before the
                // next composition, so never use its older cat/resource.
                val selected=catDraft
                val requestedCat=paperCatStamps.firstOrNull{it.key==selected.key}?:run{s.report("Choose an available sticker.");return}
                val requestedResource=paperCatResource(context,requestedCat)
                if(requestedResource==0){s.report("This sticker is unavailable.");return}
                val original=engine.document
                stampPlacing=true;busy=true
                scope.launch{
                    try{
                        val bytes=withContext(Dispatchers.IO){context.resources.openRawResource(requestedResource).use{it.readBytesBounded(2*1024*1024)}}
                        require(engine.document===original){"The drawing changed. Choose the sticker again."}
                        val obj=paperCatStampMark(original,requestedCat,bytes,selected.size,selected.opacity,selected.rotateToStroke)
                        if(s.perform{engine.insertObjects(listOf(obj))}){
                            s.perform{engine.selectAdvancedObject(obj.id)}
                            stampPlacing=false;busy=false // Only the completed insertion may leave the sheet.
                            s.onClose()
                        }
                    }catch(e:kotlinx.coroutines.CancellationException){throw e}
                    catch(e:Exception){s.report(e.message?.take(150)?:"Could not place the sticker.")}
                    catch(_:OutOfMemoryError){s.report("Not enough memory to place this sticker.")}
                    finally{stampPlacing=false;busy=false}
                }
            }
            val main:@Composable BoxScope.()->Unit={
                if(kind=="stamps")PaperCatStampSheet(pp,regular,catDraft.key,s.zoom,enabled=!busy){updateCatDraft(catDraft.copy(key=it.key))}
                else PaperAdvancedLiveDrawing(pp,regular,s)
            }
            val inspector:@Composable ColumnScope.()->Unit={
                PaperAdvancedSegment(pp,listOf("materials" to "Materials","stamps" to "Stamps"),if(kind=="stamps")"stamps"else"materials",
                    "advanced-material-kind",enabled=!paperStampNavigationBlocked(paper,stampPlacing)){choice->guardStampRoute{kind=choice}}
                Spacer(Modifier.height(8.dp))
                if(kind=="stamps"){
                    PaperAdvancedChoice(pp,"Set","grapsee-cats",listOf("grapsee-cats" to "Grapsee cats","custom" to "Custom sticker library"),"paper-sticker-set",enabled=!busy){
                        if(it=="custom")guardedFullControls()
                    }
                    PaperAdvancedRange(pp,"Size",catDraft.size,.5..512.0,"advanced-material-stamp-size",display={"${it.roundToInt()} px"},enabled=!busy,logarithmic=true){updateCatDraft(catDraft.copy(size=it))}
                    PaperAdvancedRange(pp,"Opacity",catDraft.opacity,0.0..1.0,"advanced-material-stamp-opacity",enabled=!busy){updateCatDraft(catDraft.copy(opacity=it))}
                    PaperAdvancedToggle(pp,"Rotate to stroke",catDraft.rotateToStroke,"paper-sticker-rotate",enabled=!busy){updateCatDraft(catDraft.copy(rotateToStroke=it))}
                    PaperAdvancedPrimary(pp,if(busy)"Placing…"else"Place stamp","paper-place-stamp",resource!=0&&!busy&&!layer.locked,::placeCat)
                }else{
                    PaperAdvancedChoice(pp,"Surface",value.materialId,profiles.map{it.id to it.name},"paper-material-surface",onPick=::choose)
                    PaperAdvancedRange(pp,"Texture strength",value.strength,0.0..1.0,"paper-material-strength"){update(value.copy(strength=it))}
                    PaperAdvancedPrimary(pp,"Apply material","paper-material-apply",!layer.locked){update(value)}
                    PaperAdvancedPrimary(pp,"Import texture","paper-material-import",!busy){pickerMode="texture";picker.launch(arrayOf("image/*"))}
                }
                feedback?.let{PaperText(it,pp,11.5f,color=pp.secondary,maxLines=3)}
            }
            if(kind=="stamps")PaperAdvancedStaticSplit(pp,regular,"brush",{id->guardStampRoute{
                when(id){
                    "pan"->s.onClose()
                    "brush"->s.onPageChange(AdvancedDrawingPage.BrushLibrary)
                    "eraser"->s.onPortraitTool("erase.hard")
                    "workspaces"->guardedFullControls()
                    else->s.navigate(id)
                }
            }},main=main,inspector=inspector)
            else PaperAdvancedSplit(pp,regular,"brush",{id->if(id=="workspaces")guardedFullControls()else s.navigate(id)},main=main,inspector=inspector)
            return@AdvancedCanvasFrame
        }
        val rail=listOf(AdvTab("selection","Select",StudioGlyph.Select),AdvTab("brush","Brush",StudioGlyph.Brush),AdvTab("eraser","Eraser",StudioGlyph.Eraser),
            AdvTab("blend","Blend",StudioGlyph.Blend),AdvTab("fill","Fill",StudioGlyph.Fill),AdvTab("shapes","Shape",StudioGlyph.Shapes),AdvTab("typography","Text",StudioGlyph.Text),
            AdvTab("materials","Material",StudioGlyph.Layers),AdvTab("import-export","Import",StudioGlyph.Import))
        Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
            AdvRail(p,m,rail,"materials",{if(it=="materials")kind="materials"else s.navigate(it)},Modifier.weight(.055f),tag="advanced-material-rail")
            AdvPane(p,m,Modifier.weight(.185f),tag="advanced-material-categories"){
                AdvTabs(p,m,listOf(AdvTab("materials","Materials"),AdvTab("textures","Textures"),AdvTab("stamps","Stamps")),kind,"advanced-material-kind",{kind=it},Modifier.fillMaxWidth())
                if(kind=="stamps"){
                    EditableStickerShelf(p,m,s)
                    stampCatalog.chunked(2).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){row.forEach{(id,label)->
                        Column(Modifier.weight(1f).advPanel(p,m.radius,engine.toolId==id).padding(m.gap).testTag("advanced-material-stamp-$id").clickable{s.chooseTool(id)},horizontalAlignment=Alignment.CenterHorizontally){
                            StampCatalogPreview(p,m,id,Modifier.fillMaxWidth().aspectRatio(1.2f));AdvText(label,p,m,15,center=true)
                        }
                    }}}
                    AdvText("Choose a stamp, then tap or draw on the actual artwork.",p,m,15,muted=true,maxLines=3)
                    AdvButton(p,m,"Import custom sticker","advanced-material-import-sticker",{pickerMode="sticker";picker.launch(arrayOf("image/*"))},Modifier.fillMaxWidth(),StudioGlyph.Import,enabled=!busy)
                    AdvText("Custom PNG or image sticker is inserted as actual editable artwork; transparency is preserved.",p,m,15,muted=true,maxLines=4)
                }else{
                    val categories=listOf("all")+AdvancedMaterialCatalog.categories
                    categories.forEach{id->
                        val count=if(id=="all")profiles.size else profiles.count{it.category==id}
                        AdvCategoryRow(p,m,if(id=="all")"All Materials"else geometryLabel(id),"advanced-material-category-$id",{category=id;library=true},
                            StudioGlyph.Texture,id==category,count)
                    }
                    AdvSectionTitle(p,m,"Featured Collection")
                    Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap).clickable{category="featured";library=true},verticalAlignment=Alignment.CenterVertically){
                        MaterialPreview(p,m,"watercolour-paper",Modifier.width(m.d(91,55f)).height(m.d(83,48f)))
                        Column(Modifier.weight(1f).padding(start=m.gap)){AdvText("Countryside Texture Pack",p,m,18,strong=true,maxLines=2)
                            AdvText("${AdvancedMaterialCatalog.featuredIds.size} materials",p,m,15,muted=true)}
                    }
                    AdvButton(p,m,"Browse all materials","advanced-material-browse",{library=true},Modifier.fillMaxWidth(),StudioGlyph.Search)
                }
            }
            AdvancedLiveCanvas(p,m,s,Modifier.weight(.46f).fillMaxHeight())
            AdvPane(p,m,Modifier.weight(.29f),tag="advanced-material-inspector"){
                AdvTabs(p,m,listOf(AdvTab("properties","Properties",StudioGlyph.Sliders),AdvTab("layers","Layers",StudioGlyph.Layers),AdvTab("effects","Effects",StudioGlyph.Effects)),
                    tab,"advanced-material-tab",{tab=it},Modifier.fillMaxWidth())
                if(tab=="properties"){
                    if(kind=="stamps"){
                        AdvSectionTitle(p,m,"Stamp settings")
                        AdvText(stampCatalog.find{it.first==engine.toolId}?.second?:"Choose a stamp",p,m,20,strong=true)
                        AdvSlider(p,m,"Size","advanced-material-stamp-size",engine.brush.size,.5..512.0,{s.perform{engine.setBrush(size=it)}},format={"${it.roundToInt()} px"})
                        AdvSlider(p,m,"Opacity","advanced-material-stamp-opacity",engine.brush.opacity,0.0..1.0,{s.perform{engine.setBrush(opacity=it)}})
                        VectorColourField(p,m,"Stamp colour","advanced-material-stamp-color",engine.brush.color){s.perform{engine.setBrush(color=it)}}
                    }else{
                        AdvSectionTitle(p,m,"Material Settings")
                        Row(Modifier.fillMaxWidth().advPanel(p,m.radius).padding(m.gap),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            MaterialPreview(p,m,value.materialId,Modifier.width(m.d(101,59f)).height(m.d(65,41f)),value)
                            Column(Modifier.weight(1f)){
                                AdvText(if(value.materialId=="custom")value.customImage?.name.orEmpty()else AdvancedMaterialCatalog.profile(value.materialId)?.name.orEmpty(),p,m,21,strong=true,maxLines=2)
                                AdvText(if(material==null)"Not applied yet"else "Active layer · Actual texture",p,m,15,muted=true,maxLines=2)
                            }
                            if(value.materialId!="custom")AdvFavouriteIcon(p,m,"Favourite material","advanced-material-favorite",value.materialId in favorites,{
                                s.perform{engine.toggleAdvancedMaterialFavorite(value.materialId)}
                            })
                            AdvIcon(p,m,StudioGlyph.Chevron,"Choose material","advanced-material-pick",{library=true})
                        }
                        AdvSlider(p,m,"Texture Strength","advanced-material-strength",value.strength,0.0..1.0,{update(value.copy(strength=it))})
                        AdvSlider(p,m,"Scale","advanced-material-scale",value.scale,.25..4.0,{update(value.copy(scale=it))})
                        AdvTabs(p,m,AdvancedMaterialCatalog.blendModes.map{AdvTab(it,geometryLabel(it))},value.blendMode,"advanced-material-blend",
                            {update(value.copy(blendMode=it))},Modifier.fillMaxWidth(),scrollable=true)
                        AdvSectionTitle(p,m,"Surface Adjustment")
                        AdvSlider(p,m,"Grain","advanced-material-grain",value.grain,0.0..1.0,{update(value.copy(grain=it))})
                        AdvSlider(p,m,"Roughness","advanced-material-roughness",value.roughness,0.0..1.0,{update(value.copy(roughness=it))})
                        AdvSlider(p,m,"Height","advanced-material-height",value.height,0.0..1.0,{update(value.copy(height=it))})
                        AdvSlider(p,m,"Detail","advanced-material-detail",value.detail,0.0..1.0,{update(value.copy(detail=it))})
                        AdvSectionTitle(p,m,"Material Overlay")
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.d(6,3f))){
                            listOf("watercolour-paper","leaves","linen","stone","wood","moss").forEach{id->Box(Modifier.width(m.d(65,42f)).height(m.d(65,42f))
                                .advPanel(p,m.radius,material?.materialId==id).testTag("advanced-material-overlay-$id").clickable{choose(id)}){
                                MaterialPreview(p,m,id,Modifier.fillMaxSize())
                            }}
                            AdvIcon(p,m,StudioGlyph.Plus,"Import custom texture","advanced-material-import",{pickerMode="texture";picker.launch(arrayOf("image/*"))},enabled=!busy,px=60)
                        }
                        AdvButton(p,m,"Remove Material","advanced-material-remove",{s.perform{engine.setAdvancedMaterial(null)}},Modifier.fillMaxWidth(),StudioGlyph.Trash,enabled=material!=null)
                    }
                }
                if(tab=="layers"){
                    AdvSectionTitle(p,m,"Layers (${doc.activeFrame.layers.size})")
                    // Actual group selection and full compositor live on the dedicated Layers workspace.
                    AdvButton(p,m,"Manage layers","advanced-material-manage-layers",{s.onPageChange(AdvancedDrawingPage.Layers)},Modifier.fillMaxWidth(),StudioGlyph.Layers)
                    doc.activeFrame.layers.reversed().forEach{candidate->AdvButton(p,m,candidate.name,"advanced-material-layer-${candidate.id}",{s.perform{engine.selectLayer(candidate.id)}},Modifier.fillMaxWidth(),StudioGlyph.Layers,chosen=candidate.id==doc.activeLayerId)}
                }
                if(tab=="effects")AdvButton(p,m,"Edit image adjustments and effects","advanced-material-effects",{s.onPageChange(AdvancedDrawingPage.Effects)},Modifier.fillMaxWidth(),StudioGlyph.Effects)
                feedback?.let{AdvText(it,p,m,17,muted=true,maxLines=4)}
            }
        }
        if(library)AdvDialog(p,m,"Material Library","advanced-material-library",{library=false}){
            val listed=when{favoritesOnly->profiles.filter{it.id in favorites};category=="all"->profiles;category=="featured"->AdvancedMaterialCatalog.featuredIds.mapNotNull(AdvancedMaterialCatalog::profile);else->profiles.filter{it.category==category}}
            if(listed.isEmpty())AdvText("Your favourite materials will appear here.",p,m,17,muted=true)
            listed.chunked(3).forEach{row->Row(horizontalArrangement=Arrangement.spacedBy(m.gap)){row.forEach{profile->
                Column(Modifier.weight(1f).advPanel(p,m.radius,material?.materialId==profile.id).padding(m.gap).testTag("advanced-material-profile-${profile.id}")
                    .clickable{choose(profile.id);library=false},horizontalAlignment=Alignment.CenterHorizontally){
                    MaterialPreview(p,m,profile.id,Modifier.fillMaxWidth().aspectRatio(1.5f))
                    AdvText(profile.name,p,m,18,center=true,maxLines=2)
                }
            }}}
        }
    }
}
