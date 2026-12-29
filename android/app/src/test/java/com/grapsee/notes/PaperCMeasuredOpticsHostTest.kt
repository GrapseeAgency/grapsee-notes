package com.grapsee.notes

import org.junit.Assert.assertEquals
import org.junit.Test

/** Private evidence only: tests real production colour classification.
 * This file is not added to the application's source-only optical patch. */
class PaperCMeasuredOpticsHostTest {
    private fun attachment(name:String,mime:String,source:NoteAttachmentKind?=null)=
        NoteAttachment("00000000-0000-4000-8000-000000000021",name,mime,120,"content://com.grapsee.notes.test/actual-source",17,source)

    @Test fun pdfScanAudioPigmentsFollowActualMetadataInBothThemes(){
        for(dark in listOf(false,true)){
            val p=GrapseePaperPalette(dark)
            val pdf=attachment("Anything","application/pdf")
            val scan=attachment("Anything","application/pdf",NoteAttachmentKind.SCAN)
            val audio=attachment("Anything","audio/mp4")
            val image=attachment("Anything","image/png")
            assertEquals(p.destructive,paperAttachmentPigment(p,pdf))
            assertEquals(p.blue,paperAttachmentPigment(p,scan))
            assertEquals(p.action,paperAttachmentPigment(p,audio))
            assertEquals(p.action,paperAttachmentPigment(p,image))
        }
    }

    @Test fun filenameNeverPretendsAnOrdinaryFileIsAPdfOrScan(){
        for(dark in listOf(false,true)){
            val p=GrapseePaperPalette(dark)
            assertEquals(p.action,paperAttachmentPigment(p,attachment("Scanned.pdf","text/plain")))
            assertEquals(p.destructive,paperAttachmentPigment(p,attachment("plain.txt","application/pdf")))
            assertEquals(p.blue,paperAttachmentPigment(p,attachment("plain.txt","image/jpeg",NoteAttachmentKind.SCAN)))
        }
    }
}
