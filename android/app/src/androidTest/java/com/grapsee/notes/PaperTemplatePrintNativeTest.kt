package com.grapsee.notes

import android.graphics.BitmapFactory
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.time.YearMonth
import java.util.UUID
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PaperTemplatePrintNativeTest{
    @Test fun installedFirstLaunchOriginalsAreNotLowResolutionCompatibilityThumbnails(){
        val c=InstrumentationRegistry.getInstrumentation().targetContext
        val store=PaperOriginalCoverLibrary(c)
        val bundled=c.assets.open("paper_original_covers/index.json").use{org.json.JSONArray(it.reader().readText())}
        assertEquals(8,bundled.length());val rows=store.rows().associateBy{it.id}
        for(i in 0 until bundled.length()){val j=bundled.getJSONObject(i);val row=rows.getValue(j.getString("id"))
            val original=requireNotNull(store.original(row));assertEquals(row.sha,paperAssetSha256(original))
            val v=paperCreateVisual(original,row.type,row.title,row.id)
            assertEquals(1800,v.sourceWidth);assertEquals(2000,v.sourceHeight);assertEquals(1600,v.displayHeight);assertEquals(row.sha,v.source.sha)}
    }
    @Test fun habitMonthChangesActualPngAndSinglePdfCanBeOpenedBySystem(){
        val c=InstrumentationRegistry.getInstrumentation().targetContext
        val catalog=parseNotePersonalizationCatalog(c.assets.open("note-personalization.json").use{it.reader().readText()})
        val recipes=c.assets.open("template-definitions-v1.json").use{loadPaperTemplateRecipes(it.readBytes(),catalog.templates+paperAdditionalTemplates)}
        val store=Notebook(File(c.cacheDir,"paper-share-native-"+UUID.randomUUID()+".json").toPath())
        val d=recipes.getValue("paper-habit-tracker").prepare(YearMonth.of(2028,2))!!.apply(Draft(null,"",""),false)!!
        val orig=store.commitDraft(store.snapshot(),d).notes.single()
        val changed=orig.copy(templatePresentation=orig.templatePresentation!!.copy(completedDates=listOf("2028-02-29")))
        val a=exportPaperNote(c,orig,PaperShareFormat.Image,false,false)
        val b=exportPaperNote(c,changed,PaperShareFormat.Image,false,false)
        val p=exportPaperNote(c,changed,PaperShareFormat.PDF,false,false)
        try{val first=requireNotNull(BitmapFactory.decodeFile(a.path));val second=requireNotNull(BitmapFactory.decodeFile(b.path))
            try{assertFalse(first.sameAs(second))}finally{first.recycle();second.recycle()}
            ParcelFileDescriptor.open(p,ParcelFileDescriptor.MODE_READ_ONLY).use{fd->PdfRenderer(fd).use{assertTrue(it.pageCount>=1)}}
        }finally{a.delete();b.delete();p.delete()}
    }
}
