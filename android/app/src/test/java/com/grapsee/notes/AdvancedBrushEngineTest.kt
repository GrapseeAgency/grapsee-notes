package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class AdvancedBrushEngineTest{
    private val points=listOf(DrawingPoint(.1,.4,.25,.1,0.0),DrawingPoint(.4,.5,.65,.5,170.0),DrawingPoint(.85,.3,1.0,.8,420.0))
    private val base=AdvancedBrushSettings(size=36.0,flow=.7,spacing=.12,pressureSize=.8,pressureOpacity=.6,grainStrength=.4,textureEnabled=true)
    private fun dabs(s:AdvancedBrushSettings,pts:List<DrawingPoint> = points)=AdvancedBrushRaster.dabs(pts,256.0,192.0,36.0,s,"actual-synthetic-stroke")
    @Test fun actualCatalogUniqueMaterialAndNames(){
        val all=AdvancedBrushCatalog.builtIns
        assertEquals(49,all.size);assertEquals(all.size,all.map{it.id}.toSet().size);assertTrue(all.all{it.isValid()})
        assertEquals(all.size,all.map{it.settings}.toSet().size)
        assertTrue(AdvancedBrushCatalog.categories.filter{it!="Custom"}.all{cat->all.any{it.category==cat}})
        for(name in listOf("Studio Pencil","Soft Sketch","Mechanical Pencil","Textured Pencil","Charcoal Stick","Compressed Charcoal","Conte Pencil","Graphite Wash","Soft Round","Inking Pen","Watercolour Wash","Oil Paint","Charcoal Grain","Soft Airbrush","Cloud Texture"))
            assertTrue(name,all.any{it.name==name})
        assertTrue(AdvancedBrushState().favorites.isEmpty());assertTrue(AdvancedBrushState().recent.isEmpty())
    }
    @Test fun actualDabDynamicsAreDeterministicAndResponsive(){
        val normal=dabs(base);assertTrue(normal.size>10);assertEquals(normal,dabs(base))
        assertTrue(dabs(base.copy(spacing=.5)).size<normal.size)
        assertTrue(dabs(base.copy(flow=.25)).zip(normal).all{(a,b)->a.alpha<b.alpha})
        assertNotEquals(normal,dabs(base.copy(scatter=.7)))
        assertNotEquals(normal,dabs(base.copy(jitter=.8)))
        assertNotEquals(normal,dabs(base.copy(roundness=.4,angle=35.0,rotateWithStroke=true)))
        val harder=base.copy(pressureCurve=listOf(0.0,.05,.35,1.0))
        assertTrue(dabs(harder).first().diameter<normal.first().diameter)
        val velocity=base.copy(speedSize=1.0,speedOpacity=1.0,tiltSize=.7,tiltOpacity=.7,tiltAngle=60.0)
        val fast=dabs(velocity,points.mapIndexed{i,p->p.copy(elapsedMs=i*15.0)})
        val slow=dabs(velocity,points.mapIndexed{i,p->p.copy(elapsedMs=i*500.0)})
        assertTrue(fast.first().diameter<slow.first().diameter);assertTrue(fast.first().alpha<slow.first().alpha)
        assertTrue(normal.any{it.x!=normal.first().x})
        assertTrue(dabs(base.copy(tiltSize=1.0,tiltAngle=80.0)).last().diameter>normal.last().diameter)
    }
    @Test fun everyShapeAndMaterialProducesDistinctActualTipAlpha(){
        val plain=base.copy(grainStrength=0.0,textureEnabled=false,hardness=.55)
        val masks=AdvancedBrushCatalog.shapes.map{AdvancedBrushRaster.tipMask(plain.copy(shape=it),0)}
        assertTrue(masks.all{it.size==96*96&&it.any{v->v>0}&&it.any{v->v==0}})
        assertEquals(masks.size,masks.map{it.contentHashCode()}.toSet().size)
        val soft=AdvancedBrushRaster.tipMask(plain.copy(hardness=.12))
        val hard=AdvancedBrushRaster.tipMask(plain.copy(hardness=.94))
        assertTrue(hard.sum()>soft.sum())
        val texture=AdvancedBrushCatalog.textures.map{AdvancedBrushRaster.tipMask(base.copy(textureKind=it),2).contentHashCode()}
        assertEquals(texture.size,texture.toSet().size)
        val blends=AdvancedBrushCatalog.textureBlends.map{AdvancedBrushRaster.tipMask(base.copy(textureBlend=it),3).contentHashCode()}
        assertEquals(blends.size,blends.toSet().size)
        assertFalse(AdvancedBrushRaster.tipMask(base,2).contentEquals(AdvancedBrushRaster.tipMask(base.copy(textureScale=2.3),2)))
        assertFalse(AdvancedBrushRaster.tipMask(base,1).contentEquals(AdvancedBrushRaster.tipMask(base.copy(flipX=true),1)))
        assertFalse(AdvancedBrushRaster.tipMask(base,1).contentEquals(AdvancedBrushRaster.tipMask(base.copy(flipY=true),1)))
    }
    @Test fun actualBrushEditHistorySnapshotAndPortablePacks(){
        val engine=DrawingEngine();val old=engine.document
        assertNull(old.advancedBrushState);assertNull(old.brush.advancedBrush)
        assertTrue(engine.selectAdvancedBrush("advanced.studio-pencil"));val first=engine.advancedBrushState.selectedProfile.settings
        assertTrue(engine.begin(points.first()));engine.append(points[1]);engine.append(points.last());assertTrue(engine.end())
        val mark=engine.document.activeLayer.objects.single();assertEquals(first,mark.advancedBrush)
        assertEquals("advanced-brush-v1",mark.shape);assertEquals(420.0,mark.points.last().elapsedMs!!,0.0)
        assertTrue(engine.updateAdvancedBrushSettings(first.copy(size=72.0,flow=.41,spacing=.33,shape="diamond")))
        assertTrue(engine.canUndoAdvancedBrushEdit);assertTrue(engine.undoAdvancedBrushEdit());assertEquals(first,engine.advancedBrushState.selectedProfile.settings)
        assertTrue(engine.redoAdvancedBrushEdit());val edited=engine.advancedBrushState.selectedProfile.settings
        assertNotEquals(first,edited);assertEquals(mark,engine.document.activeLayer.objects.single())
        assertTrue(engine.saveAdvancedBrush("Story pencil"));val id=engine.advancedBrushState.selectedId
        assertTrue(engine.toggleAdvancedBrushFavorite(id));assertTrue(engine.createAdvancedBrushCollection("Manga set",listOf(id)))
        val pack=engine.exportAdvancedBrushes(listOf(id));val decoded=AdvancedBrushCodec.decodePack(pack)
        assertEquals(edited,decoded.profiles.single().settings);assertEquals("Manga set",decoded.collections.single().name)
        assertTrue(engine.importAdvancedBrushes(pack));val imported=engine.advancedBrushState.imported.single()
        assertNotEquals(id,imported.id);assertEquals(edited,imported.settings);assertEquals(2,engine.advancedBrushState.collections.size)
        assertFalse(engine.importAdvancedBrushes("{\"kind\":\"fake\"}"))
        val project=DrawingDocumentCodec.encode(engine.document);assertEquals(engine.document,DrawingDocumentCodec.decode(project))
        assertTrue(engine.selectTool("pencil.mechanical"));assertNull(engine.brush.advancedBrush)
        assertTrue(engine.begin(points.first()));engine.append(points.last());assertTrue(engine.end())
        assertNull(engine.document.activeLayer.objects.last().advancedBrush);assertNull(engine.document.activeLayer.objects.last().points.last().elapsedMs)
        val legacy=DrawingDocumentCodec.encode(old);assertFalse(legacy.contains("advancedBrush"));assertEquals(old,DrawingDocumentCodec.decode(legacy))
    }
    @Test fun invalidSettingsAndOversizedBrushPacksNeverMutateDrawing(){
        val e=DrawingEngine();assertTrue(e.selectAdvancedBrush("advanced.soft-round"));val before=e.document
        assertFalse(e.updateAdvancedBrushSettings(base.copy(spacing=0.0)))
        assertFalse(e.updateAdvancedBrushSettings(base.copy(pressureCurve=listOf(.1,.8,.4,1.0))))
        assertFalse(e.updateAdvancedBrushSettings(base.copy(grainStrength=Double.NaN)))
        assertFalse(e.importAdvancedBrushes(" ".repeat(AdvancedBrushCodec.maximumPackBytes+1)))
        assertEquals(before,e.document)
    }
}
