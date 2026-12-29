package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperDRoutePolicyTest{
    @Test fun actualNewOnlyManagementRoutesRestoreInOriginalTheme(){
        val routes=listOf(ExpandedDestination.AllNotes,ExpandedDestination.Archive,ExpandedDestination.Bin,
            ExpandedDestination.History("note"),ExpandedDestination.Notifications,ExpandedDestination.Settings,
            ExpandedDestination.Appearance,ExpandedDestination.Reminder("note"),ExpandedDestination.Create)
        routes.forEach{route->assertEquals(route,ExpandedDestination.restoreValue(route.saveValue()));assertTrue(useNativePaperExpandedRoute(false,route))}
        assertFalse(useNativePaperExpandedRoute(false,ExpandedDestination.Detail("note")))
        assertFalse(useNativePaperExpandedRoute(false,ExpandedDestination.CreateFolder))
        assertFalse(useNativePaperExpandedRoute(false,ExpandedDestination.Collection("archived")))
    }
}
