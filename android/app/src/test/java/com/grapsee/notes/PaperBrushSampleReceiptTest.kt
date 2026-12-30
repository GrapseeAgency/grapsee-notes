package com.grapsee.notes

import org.junit.Assert.*
import org.junit.Test

class PaperBrushSampleReceiptTest{
    private val profile=AdvancedBrushCatalog.builtIns.first{it.id=="advanced.paper-studio-pen"}
    private val request=PaperBrushSampleRequest(profile,"#6923DA",600,120,0)
    private fun loading(key:PaperBrushSampleRequest)=PaperBrushSampleReceipt<String>(key,PaperBrushSampleOutcome.Rendering)
    private fun ready(key:PaperBrushSampleRequest,pixel:String)=PaperBrushSampleReceipt(key,PaperBrushSampleOutcome.Ready(pixel))

    @Test fun acceptsOnlyExactCurrentImmutableInputs(){
        val variants=listOf(request.copy(ink="#1A8976"),request.copy(width=500),request.copy(height=180),
            request.copy(profile=profile.copy(settings=profile.settings.copy(taper=.73))),request.copy(attempt=1))
        variants.forEach{next->
            val pending=loading(next)
            assertSame(pending,paperCompleteBrushSample(pending,ready(request,"old render")))
            val current=ready(next,"actual current render")
            assertSame(current,paperCompleteBrushSample(pending,current))
        }
    }

    @Test fun timeoutAndRetryNeverRecastLatePixelsAsCurrent(){
        val pending=loading(request)
        val timeout=PaperBrushSampleReceipt<String>(request,PaperBrushSampleOutcome.Failed("Render timed out"))
        assertSame(timeout,paperCompleteBrushSample(pending,timeout))
        assertSame(timeout,paperCompleteBrushSample(timeout,ready(request,"late render")))
        val retry=request.copy(attempt=1)
        val fresh=loading(retry)
        assertSame(fresh,paperCompleteBrushSample(fresh,timeout))
        val success=ready(retry,"current render")
        assertSame(success,paperCompleteBrushSample(fresh,success))
        assertSame(success,paperCompleteBrushSample(success,PaperBrushSampleReceipt(retry,PaperBrushSampleOutcome.Failed("late error"))))
    }
}
