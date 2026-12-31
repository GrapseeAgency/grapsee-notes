package com.grapsee.notes

import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.roundToInt

private fun brushCategoryGlyph(name:String)=when(name){
    "All Brushes"->StudioGlyph.Grid
    "Favourites"->StudioGlyph.Star
    "Recent"->StudioGlyph.Clock
    "Pencils & Graphite","Charcoal & Chalk","Pastel"->StudioGlyph.Pencil
    "Pens & Ink","Calligraphy"->StudioGlyph.Ink
    "Painting","Oils & Acrylic"->StudioGlyph.Brush
    "Watercolour"->StudioGlyph.Blend
    "Textured"->StudioGlyph.Texture
    "Effects","Spray & Particles"->StudioGlyph.Effects
    "Nature"->StudioGlyph.Leaf
    "Pattern & Stamp"->StudioGlyph.Stamp
    else->StudioGlyph.Settings
}
private fun brushTag(name:String)=name.lowercase().replace(Regex("[^a-z0-9]+"),"-").trim('-')
private data class BrushUiPending(var export:String?=null)
private val brushUiPendings=java.util.WeakHashMap<DrawingEngine,BrushUiPending>()
private fun brushPending(engine:DrawingEngine)=synchronized(brushUiPendings){brushUiPendings.getOrPut(engine){BrushUiPending()}}
private fun readBrushFile(context:android.content.Context,uri:Uri):String {
    return context.contentResolver.openInputStream(uri)?.use{input->
        val out=java.io.ByteArrayOutputStream();val bytes=ByteArray(8192);var total=0
        while(true){val read=input.read(bytes);if(read<0)break;total+=read;require(total<=512*1024){"Brush file exceeds 512 KiB"};out.write(bytes,0,read)}
        out.toString(Charsets.UTF_8.name())
    }?:error("The selected brush file could not be opened")
}

@Composable internal fun AdvancedBrushWorkspace(
    engine:DrawingEngine,dark:Boolean,editor:Boolean,revision:Int,onMutation:()->Unit,
    onLibrary:()->Unit,onEditor:()->Unit,onClose:()->Unit,onSaveDrawing:()->Unit,modifier:Modifier=Modifier
){
    @Suppress("UNUSED_VARIABLE") val watched=revision
    val state=engine.advancedBrushState
    val all=state.allProfiles
    val selected=state.selectedProfile
    val context=LocalContext.current
    remember(context.applicationContext){DrawingRaster.initialize(context.applicationContext);true}
    val scope=rememberCoroutineScope()
    var category by rememberSaveable{mutableStateOf("All Brushes")}
    var filter by rememberSaveable{mutableStateOf("all")}
    var query by rememberSaveable{mutableStateOf("")}
    var sort by rememberSaveable{mutableStateOf("catalog")}
    var grid by rememberSaveable{mutableStateOf(false)}
    var inspectorTab by rememberSaveable{mutableStateOf("settings")}
    var editorTab by rememberSaveable{mutableStateOf("shape")}
    var previewMode by rememberSaveable{mutableStateOf("stroke")}
    var dialog by rememberSaveable{mutableStateOf<String?>(null)}
    var name by rememberSaveable{mutableStateOf("")}
    var message by remember{mutableStateOf<String?>(null)}
    var busy by remember{mutableStateOf(false)}
    var collectionSelection by remember{mutableStateOf(setOf<String>())}
    val pending=remember(engine){brushPending(engine)}
    fun action(block:()->Boolean):Boolean{
        return try{
            engine.clearReportedError()
            val ok=block()
            onMutation()
            if(!ok)message=engine.lastError?:"This brush change could not be applied."
            ok
        }catch(e:Exception){message=e.message?.take(150)?:"Brush operation failed";false}
    }
    fun update(transform:(AdvancedBrushSettings)->AdvancedBrushSettings)=action{
        engine.updateAdvancedBrushSettings(transform(engine.advancedBrushState.selectedProfile.settings))
    }
    fun choose(id:String){action{engine.selectAdvancedBrush(id)}}
    val pickBrushImport=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null&&!busy){busy=true;scope.launch{
            try{
                val json=withContext(Dispatchers.IO){readBrushFile(context,uri)}
                if(action{engine.importAdvancedBrushes(json)}){filter="imported";category="All Brushes";message="Brushes imported into this drawing"}
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(150)?:"Brush file not supported"}
            finally{busy=false}
        }}
    }
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")){uri->
        val snapshot=pending.export;pending.export=null
        if(uri!=null&&snapshot!=null){busy=true;scope.launch{
            try{
                withContext(Dispatchers.IO){context.contentResolver.openOutputStream(uri,"wt")?.use{it.write(snapshot.toByteArray(Charsets.UTF_8));it.flush()}
                    ?:error("Couldn't open the chosen file")}
                message="Brush presets exported"
            }catch(e:kotlinx.coroutines.CancellationException){throw e}
            catch(e:Exception){message=e.message?.take(150)?:"Brush export failed"}
            finally{busy=false}
        }}else if(uri!=null)message="Brush export was interrupted. Choose a destination again."
    }
    fun exportIds(ids:Set<String>){
        if(ids.isEmpty()||busy)return
        try{pending.export=engine.exportAdvancedBrushes(ids.toList());export.launch("Grapsee-brushes.json")}
        catch(e:Exception){pending.export=null;message=e.message?.take(150)?:"Could not export brushes"}
    }
    fun startNew(){name=selected?.name?.plus(" Copy").orEmpty();dialog="new"}
    fun startSave(){
        if(selected.origin=="custom"){name=selected.name;dialog="save"}else startNew()
    }
    fun categoryCount(cat:String)=when(cat){
        "All Brushes"->all.size
        "Favourites"->all.count{it.id in state.favorites}
        "Recent"->all.count{it.id in state.recent}
        "Custom"->all.count{it.origin=="custom"}
        else->all.count{it.category==cat}
    }
    val listed=all.filter{profile->
        val categoryMatch=when(category){
            "All Brushes"->true
            "Favourites"->profile.id in state.favorites
            "Recent"->profile.id in state.recent
            "Custom"->profile.origin=="custom"
            else->profile.category==category
        }
        val originMatch=filter=="all"||filter==profile.origin
        categoryMatch&&originMatch&&(query.isBlank()||listOf(profile.name,profile.subtitle,profile.category).any{it.contains(query.trim(),true)})
    }.let{list->when(sort){
        "name"->list.sortedBy{it.name.lowercase()}
        "recent"->list.sortedBy{state.recent.indexOf(it.id).let{index->if(index<0)Int.MAX_VALUE else index}}
        "favourites"->list.sortedWith(compareByDescending<AdvancedBrushProfile>{it.id in state.favorites}.thenBy{it.name.lowercase()})
        else->list
    }}
    val categories=listOf("All Brushes","Favourites","Recent")+AdvancedBrushCatalog.categories
    val id=if(editor)"brush-editor"else"brush-library"
    AdvancedStudioFrame(if(editor)"Advanced Brush Editor"else"Brush & Pencil Library",id,dark,onClose,modifier,
        actions={p,m->
            if(editor){
                AdvIcon(p,m,StudioGlyph.Undo,"Undo brush edit","advanced-brush-undo",{action{engine.undoAdvancedBrushEdit()}},enabled=engine.canUndoAdvancedBrushEdit)
                AdvIcon(p,m,StudioGlyph.Redo,"Redo brush edit","advanced-brush-redo",{action{engine.redoAdvancedBrushEdit()}},enabled=engine.canRedoAdvancedBrushEdit)
                AdvIcon(p,m,StudioGlyph.More,"Brush options","advanced-brush-more",{dialog="more"})
                AdvButton(p,m,"Save Preset","advanced-brush-save",::startSave,glyph=StudioGlyph.Check,chosen=true,enabled=selected!=null&&!busy)
            }else{
                Row(Modifier.width(m.d(380,140f)).advPanel(p,99.dp).padding(horizontal=m.d(12,5f)),verticalAlignment=Alignment.CenterVertically){
                    StudioGlyphView(StudioGlyph.Search,p.gold,Modifier.size(m.d(22,16f)))
                    AdvField(p,m,query,{query=it},"advanced-brush-search",Modifier.weight(1f),"Search brushes, pencils, styles…")
                }
                AdvIcon(p,m,StudioGlyph.Sliders,"Filter brushes","advanced-brush-filter",{dialog="filters"})
                AdvFavouriteIcon(p,m,"Favourite brushes","advanced-brush-show-favourites",category=="Favourites",{category=if(category=="Favourites")"All Brushes"else"Favourites"},outlinedButton=true,px=49)
                AdvIcon(p,m,StudioGlyph.Import,"Import offline brush presets","advanced-brush-import",{pickBrushImport.launch(arrayOf("application/json","application/octet-stream"))},enabled=!busy)
                AdvIcon(p,m,StudioGlyph.More,"Brush library options","advanced-brush-more",{dialog="more"})
            }
        },
        footer={p,m->
            Row(Modifier.fillMaxWidth().advPanel(p,m.d(35,16f)).padding(m.d(9,5f)),
                horizontalArrangement=Arrangement.spacedBy(m.d(10,4f)),verticalAlignment=Alignment.CenterVertically){
                if(editor){
                    AdvButton(p,m,"Brush Settings","advanced-brush-settings-footer",{editorTab="shape"},glyph=StudioGlyph.Sliders,chosen=true)
                    AdvButton(p,m,"About Brush","advanced-brush-about",{dialog="about"},glyph=StudioGlyph.More)
                    Spacer(Modifier.weight(1f))
                    message?.let{AdvText(it,p,m,15,Modifier.weight(1f),muted=true,maxLines=2)}
                    AdvButton(p,m,"Reset to Default","advanced-brush-reset",{action{engine.resetAdvancedBrush()}},glyph=StudioGlyph.Rotate,enabled=selected!=null)
                    AdvButton(p,m,"Save as New Preset","advanced-brush-save-new",::startNew,glyph=StudioGlyph.Plus,chosen=true,enabled=selected!=null&&!busy)
                }else{
                    AdvButton(p,m,"Back to Drawing Studio","advanced-brush-return",onClose,glyph=StudioGlyph.Back)
                    Spacer(Modifier.weight(1f))
                    if(!message.isNullOrBlank())AdvText(message.orEmpty(),p,m,15,Modifier.weight(.7f),muted=true,maxLines=2)
                    AdvButton(p,m,"Brush Library","advanced-brush-library-tab",onLibrary,glyph=StudioGlyph.Brush,chosen=true)
                    AdvButton(p,m,"Brush Editor","advanced-brush-editor-tab",onEditor,glyph=StudioGlyph.Sliders,enabled=selected!=null)
                    AdvButton(p,m,"Brush Sets","advanced-brush-sets-tab",{dialog="sets"},glyph=StudioGlyph.Layers)
                    AdvButton(p,m,"Import / Export","advanced-brush-transfer-tab",{dialog="transfer"},glyph=StudioGlyph.Export)
                }
            }
        }
    ){p,m->
        if(selected==null){
            Box(Modifier.fillMaxSize(),contentAlignment=Alignment.Center){AdvText("No usable brush is available",p,m,22)}
        }else if(editor){
            Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvPane(p,m,Modifier.weight(.265f),scroll=false,tag="advanced-brush-editor-library"){
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        StudioGlyphView(StudioGlyph.Layers,p.gold,Modifier.size(m.d(26,18f)))
                        Spacer(Modifier.width(m.gap));AdvText("Brush Library",p,m,22,Modifier.weight(1f),true)
                        AdvIcon(p,m,StudioGlyph.Plus,"Create brush","advanced-brush-create",::startNew)
                    }
                    Row(Modifier.weight(1f).fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                        Column(Modifier.weight(.40f).fillMaxHeight().verticalScroll(rememberScrollState())){
                            categories.forEach{cat->AdvCategoryRow(p,m,cat,"advanced-brush-category-${brushTag(cat)}",{category=cat},brushCategoryGlyph(cat),category==cat)}
                        }
                        LazyColumn(Modifier.weight(.60f).fillMaxHeight().testTag("advanced-brush-editor-list"),verticalArrangement=Arrangement.spacedBy(m.d(6,4f))){
                            items(listed,key={it.id}){profile->BrushProfileCard(p,m,profile,profile.id==selected.id,profile.id in state.favorites,
                                {choose(profile.id)},{action{engine.toggleAdvancedBrushFavorite(profile.id)}},editor=true)}
                            if(listed.isEmpty())item{AdvText("No brushes in this view",p,m,16,maxLines=2)}
                        }
                    }
                }
                AdvPane(p,m,Modifier.weight(.43f),scroll=false,tag="advanced-brush-editor-main"){
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        Column(Modifier.weight(1f)){
                            AdvText("Edit Brush",p,m,20,muted=true)
                            Row(verticalAlignment=Alignment.CenterVertically){
                                AdvText(selected.name,p,m,29,Modifier.weight(1f),strong=true)
                                AdvIcon(p,m,StudioGlyph.Edit,"Edit brush name","advanced-brush-rename",::startSave,px=39)
                            }
                        }
                        AdvButton(p,m,if(selected.origin=="built-in")"Built-in"else selected.origin.replaceFirstChar(Char::uppercase),"advanced-brush-origin",{dialog="about"},compact=true)
                        AdvButton(p,m,"Raster","advanced-brush-raster-type",{dialog="about"},compact=true)
                    }
                    BrushArtworkPreview(p,m,selected,Modifier.fillMaxWidth().weight(.39f),"advanced-brush-editor-main-preview",600,210)
                    AdvTabs(p,m,editorTabs,editorTab,"advanced-brush-editor-section",{editorTab=it},Modifier.fillMaxWidth(),scrollable=true)
                    Column(Modifier.weight(.53f).fillMaxWidth().advPanel(p,m.d(16,9f)).padding(m.gap).verticalScroll(rememberScrollState()),
                        verticalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                        BrushEditorSection(p,m,selected.settings,editorTab,selected.id,::update)
                    }
                }
                AdvPane(p,m,Modifier.weight(.28f),tag="advanced-brush-editor-properties"){
                    AdvSectionTitle(p,m,"Brush Preview",glyph=StudioGlyph.Eye)
                    AdvTabs(p,m,listOf(AdvTab("stroke","Stroke"),AdvTab("pressure","Pressure"),AdvTab("tilt","Tilt"),AdvTab("speed","Speed")),
                        previewMode,"advanced-brush-preview-mode",{previewMode=it},Modifier.fillMaxWidth())
                    BrushArtworkPreview(p,m,selected,Modifier.fillMaxWidth().height(m.d(95,50f)),"advanced-brush-dynamics-preview",420,100,previewMode)
                    AdvSectionTitle(p,m,"Properties",glyph=StudioGlyph.Settings)
                    BrushPropertySliders(p,m,selected.settings,::update,listOf("spacing","smoothing","opacity","flow","scatter","jitter"))
                    AdvSectionTitle(p,m,"Advanced",glyph=StudioGlyph.Effects)
                    BrushTextureSettings(p,m,selected.settings,selected.id,::update)
                }
            }
        }else{
            Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvPane(p,m,Modifier.weight(.16f),scroll=false,tag="advanced-brush-categories"){
                    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(m.d(2,1f))){
                        categories.forEach{cat->
                            if(cat=="Pencils & Graphite")Box(Modifier.fillMaxWidth().height(.65.dp).background(p.edge))
                            AdvCategoryRow(p,m,cat,"advanced-brush-category-${brushTag(cat)}",{category=cat},brushCategoryGlyph(cat),category==cat,categoryCount(cat))
                        }
                    }
                    AdvButton(p,m,"Create Brush","advanced-brush-create",::startNew,Modifier.fillMaxWidth(),StudioGlyph.Plus)
                }
                AdvPane(p,m,Modifier.weight(.222f),scroll=false,tag="advanced-brush-list-pane"){
                    AdvTabs(p,m,listOf(AdvTab("all","All"),AdvTab("built-in","Built-in"),AdvTab("imported","Downloaded"),AdvTab("custom","Custom")),
                        filter,"advanced-brush-source",{filter=it},Modifier.fillMaxWidth(),scrollable=true)
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                        AdvButton(p,m,"Sort: "+when(sort){"name"->"Name";"recent"->"Recent";"favourites"->"Favourites";else->"Catalog"},
                            "advanced-brush-sort",{dialog="sort"},Modifier.weight(1f),glyph=StudioGlyph.Down,compact=true)
                        AdvIcon(p,m,StudioGlyph.Grid,"Grid view","advanced-brush-grid",{grid=true},grid,px=42)
                        AdvIcon(p,m,StudioGlyph.More,"List view","advanced-brush-list",{grid=false},!grid,px=42)
                    }
                    LazyColumn(Modifier.weight(1f).fillMaxWidth().testTag("advanced-brush-list"),verticalArrangement=Arrangement.spacedBy(m.d(3,2f))){
                        if(grid)items(listed.chunked(2)){pair->
                            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
                                pair.forEach{profile->Box(Modifier.weight(1f)){BrushProfileCard(p,m,profile,profile.id==selected.id,
                                    profile.id in state.favorites,{choose(profile.id)},{action{engine.toggleAdvancedBrushFavorite(profile.id)}},editor=true)}}
                                if(pair.size==1)Spacer(Modifier.weight(1f))
                            }
                        }else items(listed,key={it.id}){profile->BrushProfileCard(p,m,profile,profile.id==selected.id,profile.id in state.favorites,
                            {choose(profile.id)},{action{engine.toggleAdvancedBrushFavorite(profile.id)}})}
                        if(listed.isEmpty())item{AdvText("No brushes match this view",p,m,17,maxLines=3)}
                    }
                }
                Column(Modifier.weight(.36f).fillMaxHeight(),verticalArrangement=Arrangement.spacedBy(m.gap)){
                    Column(Modifier.weight(1f).fillMaxWidth().advPanel(p,m.radius).padding(m.d(13,7f))){
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                            Column(Modifier.weight(1f)){AdvText(selected.name,p,m,26,strong=true);AdvText(selected.subtitle,p,m,18,muted=true);if(engine.brush.advancedBrush==null)AdvText("Preview · tap a brush to use it",p,m,15,muted=true)}
                            AdvFavouriteIcon(p,m,"Favourite ${selected.name}","advanced-brush-preview-favourite",selected.id in state.favorites,
                                {action{engine.toggleAdvancedBrushFavorite(selected.id)}},outlinedButton=true,px=49)
                            AdvIcon(p,m,StudioGlyph.More,"Selected brush options","advanced-brush-preview-more",{dialog="more"})
                        }
                        BrushArtworkPreview(p,m,selected,Modifier.fillMaxWidth().weight(1f),"advanced-brush-main-preview",640,520,"library")
                    }
                    Column(Modifier.fillMaxWidth().heightIn(min=m.d(119,65f)).advPanel(p,m.radius).padding(m.gap)){
                        AdvText("Quick Variations",p,m,17,strong=true)
                        val variations=remember(selected.settings){
                            val s=selected.settings
                            listOf(s,s.copy(size=(s.size*.65).coerceAtLeast(.5),hardness=.92),s.copy(flow=.60,grainStrength=.75),
                                s.copy(shape="bristle",angle=35.0,roundness=.38),s.copy(size=(s.size*1.5).coerceAtMost(512.0),smoothing=.9))
                        }
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.d(7,4f))){
                            variations.forEachIndexed{index,settings->
                                Box(Modifier.width(m.d(82,46f)).height(m.d(65,39f)).advPanel(p,m.d(12,6f),selected.settings==settings)
                                    .testTag("advanced-brush-variation-$index").semantics{contentDescription="Brush variation ${index+1}"}
                                    .clickable(role=Role.Button){update{settings}}.padding(m.d(3,2f))){
                                    BrushArtworkPreview(p,m,selected.copy(settings=settings),Modifier.fillMaxSize(),"advanced-brush-variation-preview-$index",110,54)
                                }
                            }
                        }
                    }
                }
                AdvPane(p,m,Modifier.weight(.223f),tag="advanced-brush-inspector"){
                    AdvTabs(p,m,listOf(AdvTab("settings","Settings",StudioGlyph.Sliders),AdvTab("dynamics","Dynamics",StudioGlyph.Edit),AdvTab("texture","Texture",StudioGlyph.Texture)),
                        inspectorTab,"advanced-brush-inspector-tab",{inspectorTab=it},Modifier.fillMaxWidth())
                    when(inspectorTab){
                        "settings"->{AdvSectionTitle(p,m,"Brush Settings")
                            BrushPropertySliders(p,m,selected.settings,::update,listOf("size","opacity","flow","smoothing"))
                            AdvSectionTitle(p,m,"Shape");BrushShapePicker(p,m,selected.settings,selected.id,::update)
                            BrushPropertySliders(p,m,selected.settings,::update,listOf("spacing","hardness","angle"))}
                        "dynamics"->BrushDynamicsSettings(p,m,selected.settings,::update)
                        "texture"->BrushTextureSettings(p,m,selected.settings,selected.id,::update)
                    }
                }
            }
        }
        val modal=dialog
        if(modal!=null)AdvDialog(p,m,when(modal){"new"->"Create brush preset";"save"->"Save brush preset";"sort"->"Sort brushes";"filters"->"Filter brushes";"sets"->"Brush Sets";"new-set"->"Create brush set";"transfer"->"Import / Export Brushes";"about"->"About Brush";"delete"->"Delete custom brush";else->"Brush options"},
            "advanced-brush-dialog-$modal",{dialog=null}){
            when(modal){
                "new","save"->{
                    AdvField(p,m,name,{name=it.takeCompleteGraphemes(120)},"advanced-brush-preset-name",Modifier.fillMaxWidth(),"Preset name")
                    AdvText("Save these real brush settings in this drawing so they reopen with the editable project.",p,m,17,maxLines=3)
                    AdvButton(p,m,if(modal=="new")"Create New Preset"else"Save Preset","advanced-brush-confirm-save",{
                        if(name.trim().isNotEmpty()&&action{engine.saveAdvancedBrush(name.trim(),modal=="new")}){
                            dialog=null;message="Brush preset saved to drawing";onSaveDrawing()
                        }
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=name.trim().isNotEmpty()&&selected!=null&&!busy)
                }
                "sort"->listOf("catalog" to "Catalog order","name" to "Name","recent" to "Recently used","favourites" to "Favourites first").forEach{(key,label)->
                    AdvButton(p,m,label,"advanced-brush-sort-$key",{sort=key;dialog=null},Modifier.fillMaxWidth(),chosen=sort==key)
                }
                "filters"->{
                    listOf("all" to "All origins","built-in" to "Built-in","imported" to "Downloaded / imported","custom" to "Custom").forEach{(key,label)->
                        AdvButton(p,m,label,"advanced-brush-filter-$key",{filter=key;dialog=null},Modifier.fillMaxWidth(),chosen=filter==key)
                    }
                }
                "sets"->{
                    AdvButton(p,m,"Create Brush Set","advanced-brush-new-set",{collectionSelection=setOf();name="";dialog="new-set"},Modifier.fillMaxWidth(),StudioGlyph.Plus,true)
                    if(state.collections.isEmpty())AdvText("No personal brush sets yet.",p,m,17,muted=true)
                    state.collections.forEach{set->
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.gap)){
                            AdvText("${set.name} · ${set.brushIds.size}",p,m,18,Modifier.weight(1f),true)
                            AdvIcon(p,m,StudioGlyph.Export,"Export ${set.name}","advanced-brush-set-export-${set.id}",{exportIds(set.brushIds.toSet())})
                            AdvIcon(p,m,StudioGlyph.Trash,"Remove set ${set.name}","advanced-brush-set-remove-${set.id}",{action{engine.removeAdvancedBrushCollection(set.id)}})
                        }
                        all.filter{it.id in set.brushIds}.forEach{profile->AdvButton(p,m,profile.name,"advanced-brush-set-pick-${set.id}-${profile.id}",{choose(profile.id);dialog=null},Modifier.fillMaxWidth())}
                    }
                }
                "new-set"->{
                    AdvField(p,m,name,{name=it.takeCompleteGraphemes(120)},"advanced-brush-set-name",Modifier.fillMaxWidth(),"Set name")
                    all.forEach{profile->AdvButton(p,m,profile.name,"advanced-brush-set-member-${profile.id}",{
                        collectionSelection=if(profile.id in collectionSelection)collectionSelection-profile.id else collectionSelection+profile.id
                    },Modifier.fillMaxWidth(),StudioGlyph.Brush,profile.id in collectionSelection)}
                    AdvButton(p,m,"Save set (${collectionSelection.size})","advanced-brush-set-save",{
                        if(action{engine.createAdvancedBrushCollection(name.trim(),collectionSelection.toList())}){dialog="sets";message="Brush set saved"}
                    },Modifier.fillMaxWidth(),StudioGlyph.Check,true,enabled=name.isNotBlank()&&collectionSelection.isNotEmpty())
                }
                "transfer"->{
                    AdvText("Brush transfer works entirely on-device using Grapsee brush preset files.",p,m,17,maxLines=3)
                    AdvButton(p,m,"Import brush preset file","advanced-brush-transfer-import",{dialog=null;pickBrushImport.launch(arrayOf("application/json","application/octet-stream"))},Modifier.fillMaxWidth(),StudioGlyph.Import,true,enabled=!busy)
                    AdvButton(p,m,"Export selected brush","advanced-brush-transfer-export-selected",{selected?.let{dialog=null;exportIds(setOf(it.id))}},Modifier.fillMaxWidth(),StudioGlyph.Export,enabled=selected!=null&&!busy)
                    if(all.size<=128)AdvButton(p,m,"Export every brush","advanced-brush-transfer-export-all",{dialog=null;exportIds(all.map{it.id}.toSet())},Modifier.fillMaxWidth(),StudioGlyph.Export,enabled=all.isNotEmpty()&&!busy)
                    else{
                        AdvText("A brush pack contains up to 128 presets. Export the two groups separately or export a whole named set.",p,m,16,muted=true,maxLines=3)
                        AdvButton(p,m,"Export stored presets","advanced-brush-transfer-export-stored",{dialog=null;exportIds(all.filter{it.origin!="built-in"}.map{it.id}.toSet())},Modifier.fillMaxWidth(),StudioGlyph.Export,enabled=!busy)
                        AdvButton(p,m,"Export built-in presets","advanced-brush-transfer-export-built-in",{dialog=null;exportIds(all.filter{it.origin=="built-in"}.map{it.id}.toSet())},Modifier.fillMaxWidth(),StudioGlyph.Export,enabled=!busy)
                    }
                }
                "about"->{
                    if(selected!=null){AdvText(selected.name,p,m,24,strong=true);AdvText(selected.subtitle,p,m,19)
                        AdvText("${selected.category} · ${selected.origin} · ${selected.baseToolId}",p,m,17,muted=true,maxLines=3)
                        AdvText("Preview marks are rendered from this brush's actual shape, flow, pressure, tilt and texture settings. The brush is editable; no demo marks are added to the canvas.",p,m,17,maxLines=5)
                    }
                }
                "delete"->{
                    AdvText("Remove this stored custom brush? Existing artwork keeps its captured brush settings.",p,m,18,maxLines=4)
                    AdvButton(p,m,"Delete","advanced-brush-delete-confirm",{if(selected!=null&&action{engine.deleteAdvancedBrush(selected.id)})dialog=null},Modifier.fillMaxWidth(),StudioGlyph.Trash,danger=true,enabled=selected?.origin!="built-in")
                }
                else->{
                    AdvButton(p,m,"Edit brush","advanced-brush-menu-edit",{dialog=null;onEditor()},Modifier.fillMaxWidth(),StudioGlyph.Edit,enabled=selected!=null)
                    AdvButton(p,m,"Create new preset","advanced-brush-menu-create",::startNew,Modifier.fillMaxWidth(),StudioGlyph.Plus,enabled=selected!=null)
                    AdvButton(p,m,"Brush sets","advanced-brush-menu-sets",{dialog="sets"},Modifier.fillMaxWidth(),StudioGlyph.Layers)
                    AdvButton(p,m,"Import / Export","advanced-brush-menu-transfer",{dialog="transfer"},Modifier.fillMaxWidth(),StudioGlyph.Export)
                    if(selected?.origin!="built-in")AdvButton(p,m,"Delete brush","advanced-brush-menu-delete",{dialog="delete"},Modifier.fillMaxWidth(),StudioGlyph.Trash,danger=true)
                    AdvButton(p,m,"Save drawing","advanced-brush-menu-save-drawing",{dialog=null;onSaveDrawing()},Modifier.fillMaxWidth(),StudioGlyph.Save)
                }
            }
            message?.let{AdvText(it,p,m,15,muted=true,maxLines=3)}
        }
    }
}
private val editorTabs=listOf(
    AdvTab("shape","Shape",StudioGlyph.Brush),AdvTab("grain","Grain",StudioGlyph.Texture),
    AdvTab("dynamics","Dynamics",StudioGlyph.Vector),AdvTab("pressure","Pressure",StudioGlyph.Sliders),
    AdvTab("tilt","Tilt",StudioGlyph.Guides),AdvTab("spacing","Spacing",StudioGlyph.More),
    AdvTab("smoothing","Smoothing",StudioGlyph.Vector),AdvTab("opacity","Opacity",StudioGlyph.Blend),AdvTab("texture","Texture",StudioGlyph.Texture))
@Composable private fun BrushArtworkPreview(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,profile:AdvancedBrushProfile,
    modifier:Modifier,tag:String,width:Int,height:Int,mode:String="stroke"){
    val bitmap by produceState<Bitmap?>(null,profile,mode,p.dark,width,height){
        value=try{withContext(Dispatchers.Default){DrawingRaster.advancedBrushPreview(profile,width,height,mode,if(p.dark)"#EEE2C3"else"#4B5134")}}
        catch(e:kotlinx.coroutines.CancellationException){throw e}catch(_:Exception){null}catch(_:OutOfMemoryError){null}
    }
    Box(modifier.advPanel(p,m.d(9,4f),muted=true).testTag(tag).semantics{contentDescription="Rendered ${profile.name} $mode preview"},
        contentAlignment=Alignment.Center){
        bitmap?.let{Image(it.asImageBitmap(),null,Modifier.fillMaxSize().padding(m.d(4,2f)),contentScale=ContentScale.Fit)}
    }
}
@Composable private fun BrushProfileCard(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,profile:AdvancedBrushProfile,
    selected:Boolean,favourite:Boolean,onChoose:()->Unit,onFavourite:()->Unit,editor:Boolean=false){
    val mod=Modifier.fillMaxWidth().heightIn(min=m.d(if(editor)78 else 68,48f)).advPanel(p,m.d(16,8f),selected)
        .testTag("advanced-brush-profile-${profile.id}").semantics{this.selected=selected}.clickable(role=Role.Button,onClick=onChoose)
        .padding(m.d(8,4f))
    if(editor)Column(mod){
        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            AdvText(profile.name,p,m,17,Modifier.weight(1f),chosen=selected,maxLines=2)
            AdvFavouriteIcon(p,m,"Favourite ${profile.name}","advanced-brush-favourite-${profile.id}",favourite,onFavourite,px=32)
        }
        BrushArtworkPreview(p,m,profile,Modifier.fillMaxWidth().height(m.d(42,25f)),"advanced-brush-card-preview-${profile.id}",160,48)
    }else Row(mod,verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(m.d(9,4f))){
        BrushArtworkPreview(p,m,profile,Modifier.weight(.42f).height(m.d(50,30f)),"advanced-brush-card-preview-${profile.id}",150,50)
        Column(Modifier.weight(.58f)){AdvText(profile.name,p,m,18,strong=true,chosen=selected,maxLines=2);AdvText(profile.subtitle,p,m,14,muted=true,chosen=selected,maxLines=2)}
        AdvFavouriteIcon(p,m,"Favourite ${profile.name}","advanced-brush-favourite-${profile.id}",favourite,onFavourite,px=36)
    }
}

private typealias BrushUpdate=( (AdvancedBrushSettings)->AdvancedBrushSettings )->Boolean
private val brushShapeOptions=AdvancedBrushCatalog.shapes.map{id->id to id.split("-").joinToString(" "){it.replaceFirstChar(Char::uppercase)}}
@Composable private fun BrushShapePicker(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,profileId:String,update:BrushUpdate){
    BrushSourcePicker(p,m,true,profileId,s.tipSource){v->update{it.copy(tipSource=v)}}
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(m.d(5,3f))){
        brushShapeOptions.forEach{(id,name)->
            Box(Modifier.size(m.d(47,33f)).advPanel(p,m.d(11,6f),s.shape==id).testTag("advanced-brush-shape-$id")
                .semantics{contentDescription=name;selected=s.tipSource==null&&s.shape==id}.clickable(role=Role.Button){update{it.copy(shape=id,tipSource=null)}},contentAlignment=Alignment.Center){
                Canvas(Modifier.size(m.d(25,16f))){
                    val color=if(p.dark)Color(0xfff8ecd4)else Color(0xff494f34)
                    val r=size.minDimension*.43f
                    when(id){
                        "round-soft","grain"->drawCircle(Brush.radialGradient(listOf(color,color.copy(alpha=.4f),Color.Transparent)),r)
                        "square"->drawRect(color,Offset(center.x-r,center.y-r),androidx.compose.ui.geometry.Size(r*2,r*2))
                        "diamond","star"->{val n=if(id=="diamond")4 else 10;val path=Path()
                            repeat(n){i->val a=-PI/2+i*2*PI/n;val radius=if(id=="star"&&i%2==1)r*.45f else r
                                val x=center.x+cos(a).toFloat()*radius;val y=center.y+sin(a).toFloat()*radius;if(i==0)path.moveTo(x,y)else path.lineTo(x,y)}
                            path.close();drawPath(path,color)}
                        "bristle"->{repeat(6){i->val x=center.x-r+2*r*i/5;drawLine(color,Offset(x,center.y-r),Offset(x,center.y+r),size.width*.07f)}}
                        "ring"->drawCircle(color,r,style=Stroke(r*.24f))
                        "cloud"->{listOf(-.55f to .1f,0f to -.35f,.48f to .12f,0f to .38f).forEach{(x,y)->drawCircle(color,r*.52f,Offset(center.x+x*r,center.y+y*r))}}
                        "speckle"->{repeat(12){i->val a=i*2.399963;val d=r*kotlin.math.sqrt((i+.5f)/12);drawCircle(color,r*.12f,Offset(center.x+cos(a).toFloat()*d,center.y+sin(a).toFloat()*d))}}
                        "leaf"->{val path=Path().apply{moveTo(center.x-r,center.y+r);quadraticTo(center.x-r,center.y-r,center.x+r,center.y-r);quadraticTo(center.x+r,center.y+r,center.x-r,center.y+r);close()};drawPath(path,color)}
                        "flower"->{repeat(5){i->val a=i*2*PI/5;drawCircle(color,r*.48f,Offset(center.x+cos(a).toFloat()*r*.49f,center.y+sin(a).toFloat()*r*.49f))}}
                        "cross"->{drawLine(color,Offset(center.x-r,center.y),Offset(center.x+r,center.y),r*.65f);drawLine(color,Offset(center.x,center.y-r),Offset(center.x,center.y+r),r*.65f)}
                        else->drawCircle(color,r)
                    }
                }
            }
        }
    }
}
@Composable private fun BrushPropertySliders(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,update:BrushUpdate,keys:List<String>){
    keys.forEach{key->
        val label:String;val value:Double;val range:ClosedFloatingPointRange<Double>;val change:(AdvancedBrushSettings,Double)->AdvancedBrushSettings
        when(key){
            "size"->{label="Size";value=s.size;range=.5..512.0;change={a,v->a.copy(size=v)}}
            "opacity"->{label="Opacity";value=s.opacity;range=0.0..1.0;change={a,v->a.copy(opacity=v)}}
            "flow"->{label="Flow";value=s.flow;range=0.0..1.0;change={a,v->a.copy(flow=v)}}
            "smoothing"->{label="Smoothing";value=s.smoothing;range=0.0..1.0;change={a,v->a.copy(smoothing=v)}}
            "spacing"->{label="Spacing";value=s.spacing;range=.04..1.0;change={a,v->a.copy(spacing=v)}}
            "hardness"->{label="Hardness";value=s.hardness;range=0.0..1.0;change={a,v->a.copy(hardness=v)}}
            "roundness"->{label="Roundness";value=s.roundness;range=.05..1.0;change={a,v->a.copy(roundness=v)}}
            "angle"->{label="Angle";value=s.angle;range=-180.0..180.0;change={a,v->a.copy(angle=v)}}
            "scatter"->{label="Scatter";value=s.scatter;range=0.0..1.0;change={a,v->a.copy(scatter=v)}}
            "jitter"->{label="Jitter";value=s.jitter;range=0.0..1.0;change={a,v->a.copy(jitter=v)}}
            "pressure-size"->{label="Pressure Size";value=s.pressureSize;range=0.0..1.0;change={a,v->a.copy(pressureSize=v)}}
            "pressure-opacity"->{label="Pressure Opacity";value=s.pressureOpacity;range=0.0..1.0;change={a,v->a.copy(pressureOpacity=v)}}
            "tilt-size"->{label="Tilt Size";value=s.tiltSize;range=0.0..1.0;change={a,v->a.copy(tiltSize=v)}}
            "tilt-opacity"->{label="Tilt Opacity";value=s.tiltOpacity;range=0.0..1.0;change={a,v->a.copy(tiltOpacity=v)}}
            "tilt-angle"->{label="Tilt Angle";value=s.tiltAngle;range=0.0..180.0;change={a,v->a.copy(tiltAngle=v)}}
            "speed-size"->{label="Speed Size";value=s.speedSize;range=0.0..1.0;change={a,v->a.copy(speedSize=v)}}
            "speed-opacity"->{label="Speed Opacity";value=s.speedOpacity;range=0.0..1.0;change={a,v->a.copy(speedOpacity=v)}}
            "speed-curve"->{label="Speed Curve";value=s.speedCurve;range=.25..4.0;change={a,v->a.copy(speedCurve=v)}}
            "texture-scale"->{label="Texture Scale";value=s.textureScale;range=.2..4.0;change={a,v->a.copy(textureScale=v)}}
            else->{label="Grain Strength";value=s.grainStrength;range=0.0..1.0;change={a,v->a.copy(grainStrength=v)}}
        }
        AdvSlider(p,m,label,"advanced-brush-$key",value,range,{v->update{change(it,v)}},format={v->
            when(key){"size"->"${v.roundToInt()} px";"angle","tilt-angle"->"${v.roundToInt()}°";"speed-curve"->"%.2f".format(java.util.Locale.ROOT,v);else->"${(v*100).roundToInt()}%"}
        })
    }
}
@Composable private fun BrushTextureSettings(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,profileId:String,update:BrushUpdate){
    AdvToggle(p,m,"Texture Overlay","advanced-brush-texture-enabled",s.textureEnabled){v->update{it.copy(textureEnabled=v)}}
    if(s.textureEnabled){
        AdvText("Texture source",p,m,17)
        BrushSourcePicker(p,m,false,profileId,s.textureSource){v->update{it.copy(textureSource=v)}}
        AdvTabs(p,m,AdvancedBrushCatalog.textures.map{AdvTab(it,it.replaceFirstChar(Char::uppercase))},
            s.textureKind,"advanced-brush-texture-kind",{id->update{it.copy(textureKind=id,textureSource=null)}},Modifier.fillMaxWidth(),scrollable=true)
        AdvText("Texture Blend",p,m,17)
        AdvTabs(p,m,AdvancedBrushCatalog.textureBlends.map{AdvTab(it,it.replaceFirstChar(Char::uppercase))},
            s.textureBlend,"advanced-brush-texture-blend",{id->update{it.copy(textureBlend=id)}},Modifier.fillMaxWidth(),scrollable=true)
    }
    BrushPropertySliders(p,m,s,update,listOf("texture-scale","grain-strength"))
}
@Composable private fun BrushDynamicsSettings(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,update:BrushUpdate){
    AdvSectionTitle(p,m,"Dynamics")
    BrushPropertySliders(p,m,s,update,listOf("scatter","jitter","speed-size","speed-opacity","speed-curve"))
    AdvSectionTitle(p,m,"Pressure")
    PressureCurveControls(p,m,s,update)
    AdvSectionTitle(p,m,"Tilt")
    BrushPropertySliders(p,m,s,update,listOf("tilt-size","tilt-opacity","tilt-angle"))
}
@Composable private fun PressureCurveControls(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,update:BrushUpdate){
    BrushPropertySliders(p,m,s,update,listOf("pressure-size","pressure-opacity"))
    AdvText("Pressure response curve",p,m,17,strong=true)
    Canvas(Modifier.fillMaxWidth().height(m.d(83,44f)).advPanel(p,m.d(8,4f)).padding(m.d(6,3f))){
        val pts=s.pressureCurve.mapIndexed{i,v->Offset(i*size.width/(s.pressureCurve.size-1).coerceAtLeast(1),(1-v.toFloat())*size.height)}
        repeat(4){i->val x=size.width*i/3;val y=size.height*i/3;drawLine(p.edge,Offset(x,0f),Offset(x,size.height),.6f);drawLine(p.edge,Offset(0f,y),Offset(size.width,y),.6f)}
        pts.zipWithNext().forEach{(a,b)->drawLine(p.olive,a,b,2.5f)}
        pts.forEach{drawCircle(p.gold,m.d(5,3f).toPx(),it)}
    }
    s.pressureCurve.forEachIndexed{i,v->AdvSlider(p,m,"Input ${(100.0*i/(s.pressureCurve.size-1).coerceAtLeast(1)).roundToInt()}%",
        "advanced-brush-pressure-curve-$i",v,0.0..1.0,{value->
            update{a->val next=a.pressureCurve.toMutableList();next[i]=value.coerceIn(next.getOrElse(i-1){0.0},next.getOrElse(i+1){1.0});a.copy(pressureCurve=next)}
        })}
}
@Composable private fun BrushEditorSection(p:AdvancedStudioPalette,m:AdvancedStudioMeasure,s:AdvancedBrushSettings,tab:String,profileId:String,update:BrushUpdate){
    AdvSectionTitle(p,m,tab.replaceFirstChar(Char::uppercase))
    when(tab){
        "shape"->{
            AdvText("Shape Source",p,m,17);BrushShapePicker(p,m,s,profileId,update)
            AdvToggle(p,m,"Rotate with Stroke","advanced-brush-rotate-with-stroke",s.rotateWithStroke){v->update{it.copy(rotateWithStroke=v)}}
            Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(m.gap)){
                AdvButton(p,m,"Flip Horizontal","advanced-brush-flip-x",{update{it.copy(flipX=!it.flipX)}},Modifier.weight(1f),StudioGlyph.Flip,s.flipX)
                AdvButton(p,m,"Flip Vertical","advanced-brush-flip-y",{update{it.copy(flipY=!it.flipY)}},Modifier.weight(1f),StudioGlyph.Flip,s.flipY)
            }
            BrushPropertySliders(p,m,s,update,listOf("size","roundness","hardness","angle"))
        }
        "grain","texture"->BrushTextureSettings(p,m,s,profileId,update)
        "dynamics"->BrushDynamicsSettings(p,m,s,update)
        "pressure"->PressureCurveControls(p,m,s,update)
        "tilt"->BrushPropertySliders(p,m,s,update,listOf("tilt-size","tilt-opacity","tilt-angle"))
        "spacing"->BrushPropertySliders(p,m,s,update,listOf("spacing","scatter","jitter"))
        "smoothing"->BrushPropertySliders(p,m,s,update,listOf("smoothing"))
        "opacity"->BrushPropertySliders(p,m,s,update,listOf("opacity","flow","pressure-opacity","speed-opacity"))
    }
}
