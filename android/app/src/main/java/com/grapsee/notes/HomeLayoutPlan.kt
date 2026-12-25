package com.grapsee.notes

import kotlin.math.roundToInt

/** Reference gaps, not reserved sample rows. The five native sections are
 * measured from actual content; only the decorative final deck fills surplus. */
internal data class HomeSectionPlan(val positions: IntArray, val height: Int, val deckHeight: Int)

internal fun homeSectionPlan(width: Int, target: Int, dark: Boolean, childHeights: IntArray): HomeSectionPlan {
    require(width > 0 && target >= 0 && childHeights.size == 5 && childHeights.all { it >= 0 })
    val scale=width/934.0
    fun d(v:Int)=(v*scale).roundToInt()
    val natural=1455*scale
    val surplus=(target-natural).coerceAtLeast(0.0)
    val positions=IntArray(6)
    // Real status-bar/header intrinsic height always wins.
    positions[1]=maxOf(childHeights[0], ((if(dark)325 else 341)*scale + surplus*.10).roundToInt())
    val gaps=intArrayOf(35,13,35,18)
    for(i in 2..5) positions[i]=Math.addExact(Math.addExact(positions[i-1],childHeights[i-1]),d(gaps[i-2]))
    val deckHeight=maxOf(d(392),target-positions[5])
    return HomeSectionPlan(positions,Math.addExact(positions[5],deckHeight),deckHeight)
}

/** Continuous ornament-only source shares exact adjacent source rows. Window
 * and desk keep width-derived proportions; only the blank central field flexes. */
internal fun homeSceneBands(width: Int, height: Int): IntArray {
    require(width > 0 && height > 0)
    val top = (520.0 * width / 934).roundToInt()
    val bottom = (245.0 * width / 934).roundToInt()
    if (top + bottom >= height) return intArrayOf(
        (520.0 * height / 1455).roundToInt(),
        (1210.0 * height / 1455).roundToInt()
    )
    return intArrayOf(top, height-bottom)
}
