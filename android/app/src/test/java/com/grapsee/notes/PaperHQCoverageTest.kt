package com.grapsee.notes

import java.io.File
import org.junit.Test
import org.junit.Assert.*

class PaperHQCoverageTest{
    @Test fun originalCoverFacetsOnlyComeFromTheirOwnAuthoredVocabulary(){
        val data=File("src/main/assets/paper_asset_catalog/paper-asset-search-metadata-v1.json").readBytes()
        val hints=PaperSearchHints.decode(data).rows.filterValues{"cover" in it.roles}
        val facets=hints.mapValues{(id,row)->paperHQFacet(id,row)}
        assertEquals(2044,facets.size)
        assertEquals(750,facets.values.count{it=="Landscapes"})
        assertEquals(44,facets.values.count{it=="notebook-covers"})
        assertEquals(10,facets.values.groupingBy{it}.eachCount().values.count{it==125})
        val early=hints.keys.filterNot{it.startsWith("covers:cv-")}
        assertTrue(early.all{facets[it]=="notebook-covers"})
    }
}
