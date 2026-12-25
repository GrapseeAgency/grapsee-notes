package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class HomeLayoutPlanTest {
    private val dark = intArrayOf(0,325,520,584,978,1044)
    private val light = intArrayOf(0,341,550,621,995,1053)

    @Test fun tallActualUserViewportAnchorsDeskToRailInsteadOfDeadGap() {
        // From the rejected 720x1604 capture: real rail begins at pixel 1406.
        val target=1406
        val heights=intArrayOf(314,165,86,352,43,397)
        val result=homeSectionPlan(target,dark,heights)
        assertEquals(1008,result.positions.last())
        assertTrue(kotlin.math.abs(result.positions.last()+heights.last()-target)<=1)
        assertEquals(target,result.height)
        for(i in 1 until heights.size) assertTrue(result.positions[i]>=result.positions[i-1]+heights[i-1])
    }

    @Test fun lightReferenceCanvasAnchorsDeskAtItsEnd() {
        val target=1455
        val heights=intArrayOf(341,178,70,348,45,402)
        val result=homeSectionPlan(target,light,heights)
        assertEquals(1053,result.positions.last())
        assertEquals(target,result.height)
        assertEquals(target,result.positions.last()+heights.last())
    }

    @Test fun compactAndLargeTypeGrowScrollCanvasWithoutOverlapOrClipping() {
        val target=820
        val heights=intArrayOf(250,155,80,285,70,260)
        val result=homeSectionPlan(target,dark,heights)
        assertTrue(result.height>target)
        for(i in 1 until heights.size) assertTrue(result.positions[i]>=result.positions[i-1]+heights[i-1])
        assertEquals(result.height,result.positions.last()+heights.last())
    }
}
