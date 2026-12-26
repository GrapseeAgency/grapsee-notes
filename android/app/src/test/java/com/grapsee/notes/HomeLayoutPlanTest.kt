package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.roundToInt

class HomeLayoutPlanTest {
    @Test fun oneOrTwoRealNotesNeverReserveThreeRows() {
        val width=720;val target=1406
        fun d(px:Int)=(px*width/934.0).roundToInt()
        val card=d(171); val row=d(110);val gap=d(9)
        val one=homeSectionPlan(width,target,true,intArrayOf(250,card,56,row,48))
        val two=homeSectionPlan(width,target,true,intArrayOf(250,card,56,2*row+gap,48))
        val three=homeSectionPlan(width,target,true,intArrayOf(250,card,56,3*row+2*gap,48))
        // Only actual note rows are measured; the lower ornamental deck is
        // independently registered with the same natural-height skyline.
        assertEquals(one.positions[3],two.positions[3])
        assertEquals(two.positions[3],three.positions[3])
        assertTrue(one.positions[3]+row<=one.positions[4])
        assertTrue(two.positions[3]+2*row+gap<=two.positions[4])
        assertTrue(three.positions[3]+3*row+2*gap<=three.positions[4])
        assertEquals(target,one.height)
        assertEquals(target,two.height)
        assertEquals(target,three.height)
        assertEquals(one.positions[5],three.positions[5])
        assertEquals(one.deckHeight,three.deckHeight)
        assertEquals(132,card)
        assertTrue(kotlin.math.abs(d(216).toDouble()/card-216.0/171.0)<.015)
    }

    @Test fun emptyUsesOnlyRealCompactCreateRowThenQuickAccess() {
        val width=934;val target=1455
        val empty=homeSectionPlan(width,target,false,intArrayOf(341,178,48,110,45))
        val populated=homeSectionPlan(width,target,false,intArrayOf(341,178,48,350,45))
        assertEquals(empty.positions[3],populated.positions[3])
        assertTrue(empty.positions[3]+110<=empty.positions[4])
        assertTrue(populated.positions[3]+350<=populated.positions[4])
        assertEquals(empty.positions[5],populated.positions[5])
        assertEquals(target,empty.height)
        assertEquals(target,populated.height)
    }

    @Test fun intrinsicLargeTextOrCompactScreenScrollsWithoutClipping() {
        val width=520;val target=820
        val heights=intArrayOf(250,155,80,285,70)
        val result=homeSectionPlan(width,target,true,heights)
        assertTrue(result.height>target)
        for(i in 1..5) assertTrue(result.positions[i]>=result.positions[i-1]+heights[i-1])
        assertEquals(result.height,result.positions[5]+result.deckHeight)
    }

    @Test fun tallViewportDistributesExcessWithoutStretchingCards() {
        val heights=intArrayOf(230,132,56,269,48)
        val standard=homeSectionPlan(720,1122,false,heights)
        val tall=homeSectionPlan(720,1406,false,heights)
        assertEquals(263,standard.positions[1])
        assertTrue(tall.positions[1]>standard.positions[1])
        assertTrue(tall.positions[5]>standard.positions[5])
        assertEquals(284,tall.positions[5]-standard.positions[5])
        assertEquals(tall.deckHeight,standard.deckHeight)
    }

    @Test fun archRemainsReferenceSizedWhenTheLastDeckFillsViewport() {
        val width=720
        assertEquals(251,homeQuickArchHeight(width,true))
        assertEquals(243,homeQuickArchHeight(width,false))
        val sparse=homeSectionPlan(width,1406,true,intArrayOf(250,132,56,85,48))
        val full=homeSectionPlan(width,1406,true,intArrayOf(250,132,56,269,48))
        assertEquals(sparse.deckHeight,full.deckHeight)
        assertEquals(sparse.positions[5],full.positions[5])
        val sparseSkyline=homeSceneBands(width,sparse.height)[1]
        val fullSkyline=homeSceneBands(width,full.height)[1]
        assertEquals(sparseSkyline-sparse.positions[5],fullSkyline-full.positions[5])
        // Skyline is inside the arch rather than below it, and the desk
        // remains anchored to the footer across both real-note states.
        assertTrue(sparseSkyline-sparse.positions[5] in 1 until homeQuickArchHeight(width,true))
        assertEquals(sparse.height-homeSceneBands(width,sparse.height)[2],
            full.height-homeSceneBands(width,full.height)[2])
        assertTrue(homeQuickArchHeight(width,true)<full.deckHeight)
        assertEquals(325,homeQuickArchHeight(934,true))
        assertEquals(315,homeQuickArchHeight(934,false))
    }

    @Test fun artIsContinuousAtReferenceSizeAndAtTallViewport() {
        assertArrayEquals(intArrayOf(520,1190,1300),homeSceneBands(934,1455))
        val w=720; val h=1406
        val bands=homeSceneBands(w,h)
        assertEquals((520.0*w/934).roundToInt(),bands[0])
        assertEquals(h-(155.0*w/934).roundToInt(),bands[2])
        assertEquals(h-(265.0*w/934).roundToInt(),bands[1])
        assertTrue(bands[0]<bands[1] && bands[1]<bands[2] && bands[2]<h)
        // No uncovered pixel or overlay of any other ground between art bands.
        val all=intArrayOf(0,bands[0],bands[1],bands[2],h)
        assertEquals(h,(0..3).sumOf { all[it+1]-all[it] })
        val compact=homeSceneBands(720,400)
        assertTrue(compact[0] in 1 until compact[1] && compact[1]<compact[2] && compact[2]<400)
    }
}
