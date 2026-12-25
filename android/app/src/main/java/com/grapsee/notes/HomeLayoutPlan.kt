package com.grapsee.notes

import kotlin.math.roundToInt

/**
 * Native section sizes derive from reference width. Tall-device surplus goes
 * into spacing rather than stretching buttons, notes, or icons vertically.
 * Measured intrinsic height always wins for accessible/compact configurations.
 */
internal data class HomeSectionPlan(val positions: IntArray, val height: Int)

private val SURPLUS_SHARES = doubleArrayOf(0.0, 0.10, 0.18, 0.24, 0.53, 0.61)

internal fun homeSectionAnchor(width: Int, target: Int, anchor: Int, section: Int): Int {
    require(width > 0 && target >= 0 && anchor in 0..1455 && section in SURPLUS_SHARES.indices)
    val scale = width / 934.0
    val surplus = (target - 1455 * scale).coerceAtLeast(0.0)
    return (anchor * scale + surplus * SURPLUS_SHARES[section]).roundToInt()
}

internal fun homeSectionPlan(width: Int, target: Int, anchors: IntArray, childHeights: IntArray): HomeSectionPlan {
    require(target >= 0 && anchors.size == childHeights.size && anchors.size == SURPLUS_SHARES.size && childHeights.all { it >= 0 })
    require(anchors.all { it in 0..1455 } && anchors.indices.drop(1).all { anchors[it-1] <= anchors[it] })
    val positions = IntArray(anchors.size)
    var bottom = 0
    anchors.forEachIndexed { i, anchor ->
        val desired = homeSectionAnchor(width, target, anchor, i)
        // Final decorative section includes the floating add button. It always
        // reaches the viewport boundary unless preceding intrinsic heights make
        // the naturally scrollable canvas longer.
        positions[i] = maxOf(bottom, desired, if(i == anchors.lastIndex) target - childHeights[i] else 0)
        bottom = Math.addExact(positions[i], childHeights[i])
    }
    return HomeSectionPlan(positions, maxOf(target, bottom))
}

/** Continuous source artwork, with un-stretched top and desk regions and a
 * flexible middle. All adjacent bands share the same source boundary pixel. */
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
