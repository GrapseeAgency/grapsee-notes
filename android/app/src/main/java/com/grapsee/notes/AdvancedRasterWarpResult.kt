package com.grapsee.notes
/** Immutable compare-and-swap receipt for exactly the selected image object. */
data class AdvancedRasterWarpResult(val objectId:String,val original:DrawingObject,val pngBase64:String)
