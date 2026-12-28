package com.grapsee.notes

import java.io.File
import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test

class AdvancedPresetDeviceFileTest{
    @Test fun twoDrawingsPortableFilePreservesSourceAndStaleWriterCannotOverwrite(){
        val root=Files.createTempDirectory("advanced-preset-device-test").toFile()
        try{
            val file=File(root,"private/device.gslibrary");val a=AdvancedPresetDeviceFile(file);val b=AdvancedPresetDeviceFile(file)
            val first=a.read();assertEquals(AdvancedPresetDeviceFile.ABSENT,first.revision)
            val old=DrawingEngine();assertTrue(old.saveAdvancedToolSet("Watercolour kit",listOf("ink.fine","pencil.graphite")))
            val expected=old.advancedToolPresetState.toolSets.single()
            assertTrue(old.applyAdvancedToolSet(expected.id))
            val stored=a.change(first.revision){it!!.merging(old.captureAdvancedStudioPresetLibrary())}
            val actual=AdvancedStudioPresetLibrary.decode(file.readBytes());assertEquals(stored.library,actual)
            assertNull(actual.tools.activeToolSetId);assertEquals(listOf(expected),actual.tools.toolSets)
            val fresh=DrawingEngine();val clip=fresh.document.activeFrame;val active=fresh.advancedBrushState.selectedId
            assertTrue(fresh.installAdvancedStudioPresetLibrary(b.read().library!!));assertEquals(expected,fresh.advancedToolPresetState.toolSets.single())
            assertEquals(clip,fresh.document.activeFrame);assertEquals(active,fresh.advancedBrushState.selectedId)
            assertThrows(IllegalArgumentException::class.java){b.change(first.revision){AdvancedStudioPresetLibrary.empty}}
            assertThrows(IllegalArgumentException::class.java){a.clear(first.revision)}
            assertEquals(stored.revision,a.read().revision);assertEquals(stored.revision,a.change(stored.revision){it!!}.revision)
            assertEquals(AdvancedPresetDeviceFile.ABSENT,a.clear(stored.revision).revision);assertFalse(file.exists())
            assertEquals(expected,fresh.advancedToolPresetState.toolSets.single())
        }finally{root.deleteRecursively()}
    }
    @Test fun unreadableFileIsNotSilentlyOverwrittenAndCanBeExplicitlyReplaced(){
        val root=Files.createTempDirectory("advanced-preset-corrupt-test").toFile()
        try{val file=File(root,"device.gslibrary");val broken="not an editable library".toByteArray();file.writeBytes(broken)
            val store=AdvancedPresetDeviceFile(file);val first=store.read();assertNull(first.library);assertNotNull(first.problem)
            assertThrows(IllegalArgumentException::class.java){store.change(first.revision){requireNotNull(it)}}
            assertArrayEquals(broken,file.readBytes())
            val fixed=store.change(first.revision){AdvancedStudioPresetLibrary.empty};assertNotNull(fixed.library);assertNotEquals(first.revision,fixed.revision)
            assertEquals(listOf(file.name),root.listFiles()!!.map{it.name})
        }finally{root.deleteRecursively()}
    }
}
