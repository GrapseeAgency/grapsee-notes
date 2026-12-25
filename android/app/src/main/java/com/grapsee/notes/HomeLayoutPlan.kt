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
    // A 20:9 handset must not place all its extra height after Quick Access.
    // Distribute a bounded proportion into real section gaps, retaining width-
    // derived cards and the same intrinsic spacing for every real note count.
    val surplus=(target-d(1455)).coerceAtLeast(0)
    fun flex(f:Double)=(surplus*f).roundToInt()
    positions[1]=maxOf(childHeights[0],d(if(dark)325 else 341)+flex(.12))
    val gaps=intArrayOf(d(35)+flex(.10),d(13)+flex(.025),d(35)+flex(.18),d(18)+flex(.035))
    for(i in 2..5) positions[i]=Math.addExact(Math.addExact(positions[i-1],childHeights[i-1]),gaps[i-2])
    val deckHeight=maxOf(d(392),target-positions[5])
    return HomeSectionPlan(positions,Math.addExact(positions[5],deckHeight),deckHeight)
}

/** The quick-access card is a width-derived control, not a viewport filler.
 * Excess viewport belongs to the unframed decorative scene outside the cards. */
internal fun homeQuickArchHeight(width:Int,dark:Boolean):Int {
    require(width>0)
    return ((if(dark)325 else 315)*width/934.0).roundToInt()
}

/** Two isolated width-proportional decorative plates. Their middle region is
 * never drawn from a bitmap: it is the clean, native theme ground. */
internal fun homeSceneBands(width: Int, height: Int): IntArray {
    require(width > 0 && height > 0)
    val top = (550.0 * width / 934).roundToInt()
    val bottom = (305.0 * width / 934).roundToInt()
    if (top + bottom >= height) {
        val split=(550.0 * height / 855).roundToInt()
        return intArrayOf(split, split)
    }
    return intArrayOf(top, height-bottom)
}
