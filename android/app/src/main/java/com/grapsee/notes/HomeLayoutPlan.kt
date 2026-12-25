package com.grapsee.notes

/**
 * Reference proportions are vertical anchors, not scaled text or flattened UI.
 * Native measured child height wins whenever it exceeds an anchor (e.g. large
 * type or compact screen). The expanded canvas is then naturally scrollable.
 */
internal data class HomeSectionPlan(val positions: IntArray, val height: Int)

internal fun homeSectionPlan(target: Int, anchors: IntArray, childHeights: IntArray): HomeSectionPlan {
    require(target >= 0 && anchors.size == childHeights.size && childHeights.all { it >= 0 })
    require(anchors.all { it in 0..1455 } && anchors.indices.drop(1).all { anchors[it-1] <= anchors[it] })
    val positions = IntArray(anchors.size)
    var bottom = 0
    anchors.forEachIndexed { i, anchor ->
        val desired = (target.toLong() * anchor / 1455L).toInt()
        positions[i] = maxOf(bottom, desired)
        bottom = Math.addExact(positions[i], childHeights[i])
    }
    return HomeSectionPlan(positions, maxOf(target, bottom))
}
