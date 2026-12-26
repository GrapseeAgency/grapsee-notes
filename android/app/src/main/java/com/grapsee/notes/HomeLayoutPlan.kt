package com.grapsee.notes

import kotlin.math.roundToInt

/** Live notes keep intrinsic height. The lower decorative deck is registered
 * to the unwarped skyline and desk, not to an invented number of note rows. */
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
    positions[1]=maxOf(childHeights[0],d(if(dark)325 else 341)+flex(.16))
    val gaps=intArrayOf(d(16)+flex(.16),d(8)+flex(.07),d(14)+flex(.32),d(10)+flex(.07))
    for(i in 2..5) positions[i]=Math.addExact(Math.addExact(positions[i-1],childHeights[i-1]),gaps[i-2])
    // The illustrated desk and skyline are bottom-anchored in homeSceneBands.
    // Register the native Quick Access heading and arch deck to the same anchor,
    // even with zero, one or two notes. Empty space is the uninterrupted wall,
    // not fake rows, and the measured notes region itself is never enlarged.
    // When enlarged text or real content consumes the viewport, retain natural
    // flow and extend the scrolling canvas rather than overlap or clip content.
    val deckHeight=d(392).coerceAtLeast(1)
    val deckTop=maxOf(positions[5],target-deckHeight)
    val shift=deckTop-positions[5]
    positions[4]=Math.addExact(positions[4],shift)
    positions[5]=deckTop
    return HomeSectionPlan(positions,Math.addExact(deckTop,deckHeight),deckHeight)
}

/** The quick-access card is a width-derived control, not a viewport filler.
 * Excess viewport belongs to the unframed decorative scene outside the cards. */
internal fun homeQuickArchHeight(width:Int,dark:Boolean):Int {
    require(width>0)
    return ((if(dark)325 else 315)*width/934.0).roundToInt()
}

/** A single uninterrupted illustration, sampled in adjoining horizontal
 * bands without any replacement color, masks, or panels. The window and desk
 * remain width-proportional. Taller displays put extra height into the continuous wall while retaining
 * a natural width-derived skyline and desk height. */
internal fun homeSceneBands(width: Int, height: Int): IntArray {
    require(width > 0 && height > 0)
    val scale=width/934.0
    val original=(1455*scale).roundToInt()
    if (height<=original) return intArrayOf(
        (520.0*height/1455).roundToInt(),
        (1190.0*height/1455).roundToInt(),
        (1300.0*height/1455).roundToInt()
    )
    return intArrayOf(
        (520*scale).roundToInt(),
        height-(265*scale).roundToInt(),
        height-(155*scale).roundToInt()
    )
}
