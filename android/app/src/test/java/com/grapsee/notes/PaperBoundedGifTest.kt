package com.grapsee.notes
import java.util.Base64
import java.security.MessageDigest
import org.junit.Assert.*
import org.junit.Test
class PaperBoundedGifTest {
 private val bytes=Base64.getDecoder().decode("R0lGODlhDAAIAIEAAP////8AAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQEBAAAACwAAAAADAAIAAAIGQADCAwAoKDBggMJHjSYcKHDhxAjSpxIMSAAIfkEDQwAAgAsAAAAAAYAAwCB/////wAAAAAAAAAACBAAAQAQICBAAIEEDSIsGCAgACH5BAkaAAIALAIAAAAGAAMAgf////8AAAAAAAAAAAgQAAEAECAgQACBBA0iLBggIAA7")
 @Test fun framesMatchIndependentCompositedRgbaIncludingDisposalAndVariableTime(){
  val gif=PaperBoundedGif.decode(bytes)
  assertEquals(12,gif.width);assertEquals(8,gif.height);assertEquals(0,gif.iterations)
  assertEquals(listOf(40,120,260),gif.frames.map{it.durationMs})
  assertEquals(listOf("ae8a434785720ea1834e22eaf581f8e063d49f72e06e1f5df9a3caa320e43c7b","d815d6b3f0948746862bb8d2874a2010606466c46ff03fb0a505b9f25cdb5f9a","7da80e2cbf9204c6547e5efcc1edd9afeaab877fec5f096451b4c6f28d2d390f"),gif.frames.map{f->
   val md=MessageDigest.getInstance("SHA-256");f.pixels.forEach{v->for(n in listOf(24,16,8,0))md.update((v ushr n).toByte())}
   md.digest().joinToString(""){"%02x".format(it)}
  })
 }
 @Test fun headerOnlyTruncationAndOversizeRejectWithoutRendering(){
  for(n in listOf(6,14,bytes.size-1))assertTrue(runCatching{PaperBoundedGif.decode(bytes.copyOf(n))}.isFailure)
  val bad=bytes.copyOf();bad[6]=1;bad[7]=5;assertTrue(runCatching{PaperBoundedGif.decode(bad)}.isFailure)
 }
}