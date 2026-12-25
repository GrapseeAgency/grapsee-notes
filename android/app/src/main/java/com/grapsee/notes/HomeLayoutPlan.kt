package com.grapsee.notes

import kotlin.math.roundToInt

/** Reference gaps, not reserved sample rows. The five native sections are
 * measured from actual content; only the decorative final deck fills surplus. */
internal data class HomeSectionPlan(val positions: IntArray, val height: Int, val deckHeight: Int)

internal fun homeSectionPlan(width: Int, target: Int, dark: Boolean, childHeights: IntArray): HomeSectionPlan {
    require(width > 0 && target >= 0 && childHeights.size == 5 && childHeights.all { it >= 0 })
    val scale=width/934.0
    fun d(v:Int)=(v*scale).roundToInt()
    val positions=IntArray(6)
    // Keep the action row aligned to the original window/branch artwork.
    // Only an actual safe-area or large-text header may move it downward;
    // a taller viewport must not reveal the removed reference control area.
    positions[1]=maxOf(childHeights[0],d(if(dark)325 else 341))
    val gaps=intArrayOf(35,13,35,18)
    for(i in 2..5) positions[i]=Math.addExact(Math.addExact(positions[i-1],childHeights[i-1]),d(gaps[i-2]))
    val deckHeight=maxOf(d(392),target-positions[5])
    return HomeSectionPlan(positions,Math.addExact(positions[5],deckHeight),deckHeight)
}

/** The quick-access card is a width-derived control, not a viewport filler.
 * Excess viewport belongs to the unframed decorative scene outside the cards. */
internal fun homeQuickArchHeight(width:Int,dark:Boolean):Int {
    require(width>0)
    return ((if(dark)325 else 315)*width/934.0).roundToInt()
}

/** Continuous ornament-only source shares exact adjacent source rows. Top
 * window/branch and the complete lower landscape/flowers/desk keep uniform
 * width-derived proportions. Only the quiet central field may flex. */
internal fun homeSceneBands(width: Int, height: Int): IntArray {
    require(width > 0 && height > 0)
    val top = (520.0 * width / 934).roundToInt()
    val bottom = (455.0 * width / 934).roundToInt()
    if (top + bottom >= height) return intArrayOf(
        (520.0 * height / 1455).roundToInt(),
        (1000.0 * height / 1455).roundToInt()
    )
    return intArrayOf(top, height-bottom)
}
