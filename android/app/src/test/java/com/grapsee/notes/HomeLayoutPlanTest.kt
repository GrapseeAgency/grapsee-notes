package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.roundToInt

class HomeLayoutPlanTest {
    private val dark = intArrayOf(0,325,520,584,978,1044)
    private val light = intArrayOf(0,341,550,621,995,1053)

    @Test fun actualTallUserViewportKeepsReferencePrimaryAspectAndDeskAnchor() {
        // 720 × 1604 actual user display; app content prior to the rail is 1406 px.
        val width=720; val target=1406
        fun d(px:Int)=(px*width/934.0).roundToInt()
        val finalHeight=target-homeSectionAnchor(width,target,dark.last(),5)
        val heights=intArrayOf(250,d(171),86,3*d(110)+2*d(9),d(45),finalHeight)
        val result=homeSectionPlan(width,target,dark,heights)
        assertEquals(132,heights[1]) // not the rejected 165px square
        assertTrue(kotlin.math.abs(d(216).toDouble()/heights[1] - 216.0/171.0)<0.015)
        assertEquals(target,result.height)
        assertEquals(target,result.positions.last()+heights.last())
        for(i in 1 until heights.size) assertTrue(result.positions[i]>=result.positions[i-1]+heights[i-1])
    }

    @Test fun lightReferenceCanvasDoesNotStretchIntrinsicWidthsOrHeight() {
        val width=934; val target=1455
        val heights=intArrayOf(341,178,70,348,45,402)
        val result=homeSectionPlan(width,target,light,heights)
        assertEquals(1053,result.positions.last())
        assertEquals(target,result.height)
        assertEquals(target,result.positions.last()+heights.last())
    }

    @Test fun compactAndLargeTypeGrowScrollCanvasWithoutOverlapOrClipping() {
        val width=520; val target=820
        val heights=intArrayOf(250,155,80,285,70,260)
        val result=homeSectionPlan(width,target,dark,heights)
        assertTrue(result.height>target)
        for(i in 1 until heights.size) assertTrue(result.positions[i]>=result.positions[i-1]+heights[i-1])
        assertEquals(result.height,result.positions.last()+heights.last())
    }

    @Test fun continuousSceneKeepsTopAndDeskAspectAndSharesExactBoundaries() {
        val full=homeSceneBands(934,1455)
        assertArrayEquals(intArrayOf(520,1210),full)
        val tall=homeSceneBands(720,1406)
        assertArrayEquals(intArrayOf(401,1217),tall)
        assertTrue(tall[0]<tall[1])
        val compact=homeSceneBands(720,400)
        assertTrue(compact[0] in 1 until compact[1] && compact[1]<400)
    }
}
