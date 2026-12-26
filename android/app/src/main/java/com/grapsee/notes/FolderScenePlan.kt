package com.grapsee.notes

import kotlin.math.roundToInt

/** Folders' accepted reference is unchanged at 934×1684. On taller displays,
 * lift the books and flowers by at most 42 reference units, as one undistorted
 * band. Only the bare lower wall/footer shares the extra height; the window,
 * row geometry, shelf and rail sizes remain independent of this lift. */
internal fun folderSceneBands(width:Int,height:Int):IntArray {
    require(width>0 && height>0)
    val widthScale=width/934.0
    val fit=minOf(widthScale,height/1684.0)
    val lift=minOf(42*fit,(height-1684*widthScale).coerceAtLeast(0.0)*0.24)
    return intArrayOf(
        0,
        (330*fit).roundToInt(),
        (height-504*fit-lift).roundToInt(),
        (height-204*fit-lift).roundToInt(),
        height
    )
}
