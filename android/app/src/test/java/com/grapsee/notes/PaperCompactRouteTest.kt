package com.grapsee.notes

import org.junit.Test
import org.junit.Assert.*

class PaperCompactRouteTest {
    @Test fun measuredNativeTitleStaysCenteredWhenPossibleAndNeverOverlaps(){
        assertEquals(175,paperAdaptiveHeaderTitleStart(396,54,57,46))
        assertEquals(77,paperAdaptiveHeaderTitleStart(320,54,153,90))
        assertEquals(54,paperAdaptiveHeaderTitleStart(260,54,150,56))
        for(total in listOf(280,320,396,570))for(start in listOf(48,54))for(end in listOf(48,96,153)){
            val available=total-start-end
            if(available<0)continue
            for(title in listOf(0,available/2,available)){
                val actual=paperAdaptiveHeaderTitleStart(total,start,end,title)
                assertTrue(actual>=start);assertTrue(actual+title<=total-end)
            }
        }
    }
    @Test fun originalExistingRoutesRemainAndNewOnlyStoredRoutesResolve(){
        val old=listOf(ExpandedDestination.CreateFolder,ExpandedDestination.Search,ExpandedDestination.Tags,ExpandedDestination.Collection("archived"),ExpandedDestination.Favorites,ExpandedDestination.More,ExpandedDestination.Detail("note"),ExpandedDestination.FolderLibrary,ExpandedDestination.Folder("work"))
        val new=listOf(ExpandedDestination.CreateTag(),ExpandedDestination.CreateCollection(),ExpandedDestination.CollectionsLibrary,ExpandedDestination.MoveNote("note"),ExpandedDestination.Attachments,ExpandedDestination.AttachmentPreview("note","file",2),ExpandedDestination.Templates,ExpandedDestination.ShareNote("note"),ExpandedDestination.Notifications)
        old.forEach{assertFalse(useNativePaperExpandedRoute(false,it));assertTrue(useNativePaperExpandedRoute(true,it))}
        new.forEach{assertTrue(useNativePaperExpandedRoute(false,it));assertEquals(it,ExpandedDestination.restoreValue(it.saveValue()))}
    }
}
