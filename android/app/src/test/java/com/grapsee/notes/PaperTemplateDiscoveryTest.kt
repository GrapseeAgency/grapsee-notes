package com.grapsee.notes
import org.junit.Assert.*
import org.junit.Test

class PaperTemplateDiscoveryTest {
    private fun sample(id:String)=NoteTemplate(id,id,"Seed description","Title","Body",false)
    @Test fun primaryIsExactly25AndClassicAndCustomStayReachable(){
        val all=paperPrimaryTemplateCategories.keys.map(::sample)+listOf(sample("meeting-notes"),sample("paper-custom-1"))
        assertEquals(25,paperDiscoverTemplates(all,"All","",true).size)
        assertEquals(listOf("meeting-notes"),paperDiscoverTemplates(all,"Classic","",true).map{it.id})
        assertEquals(27,paperDiscoverTemplates(all,"All","",false).size)
        assertEquals(4,paperDiscoverTemplates(all,"Personal","",true).size)
        assertEquals(listOf("meeting-notes"),paperDiscoverTemplates(all,"All","classic meeting",true).map{it.id})
        assertEquals(listOf("paper-custom-1"),paperDiscoverTemplates(all,"All","custom",true).map{it.id})
    }
}
