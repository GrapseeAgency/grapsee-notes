package com.grapsee.notes

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.util.Log
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Real private preferences and actual native Notes launch on a disposable AVD only. */
@RunWith(AndroidJUnit4::class)
class PaperStoredPreferencesNativeTest {
    @get:Rule val screen=createEmptyComposeRule()
    private fun restore(prefs:SharedPreferences,keys:Set<String>,before:Map<String,*>){
        val e=prefs.edit()
        for(key in keys){
            if(!before.containsKey(key)){e.remove(key);continue}
            when(val value=before[key]){
                is String->e.putString(key,value)
                is Boolean->e.putBoolean(key,value)
                is Int->e.putInt(key,value)
                is Long->e.putLong(key,value)
                is Float->e.putFloat(key,value)
                is Set<*>->{require(value.all{it is String});e.putStringSet(key,value.filterIsInstance<String>().toSet())}
                else->error("Unsupported private preference type")
            }
        }
        assertTrue(e.commit())
    }
    @Test fun testActualWrongTypePrivatePreferencesDoNotPreventNotesOpening(){
        check(InstrumentationRegistry.getArguments().getString("paperSettingsDisposable")=="true")
        check(Build.HARDWARE in setOf("ranchu","goldfish"))
        val app=InstrumentationRegistry.getInstrumentation().targetContext
        val appearance=app.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE)
        val profile=app.getSharedPreferences("paper-profile",Context.MODE_PRIVATE)
        val oldAppearance=appearance.all.toMap();val oldProfile=profile.all.toMap()
        val keys=setOf("style","mode","paper-text-size","paper-grid","paper-covers","paper-illustrations","paper-direct-formatting","paper-ocr-language")
        val profileKeys=setOf("display-name")
        val notebook=File(app.filesDir,"notes-v1.json");val oldBytes=if(notebook.exists())notebook.readBytes()else null
        try{
            assertTrue(appearance.edit().putString("style","paper").putString("mode","light")
                .putString("paper-text-size","malformed").putInt("paper-grid",42).putBoolean("paper-covers",false)
                .putString("paper-illustrations","malformed").putLong("paper-direct-formatting",5L).putString("paper-ocr-language","unknown").commit())
            assertTrue(profile.edit().putInt("display-name",44).commit())
            val malformedAppearance=appearance.all.toMap();val malformedProfile=profile.all.toMap()
            ActivityScenario.launch(NotesActivity::class.java).use{scenario->
                val home=screen.onNodeWithTag("home-new-note",useUnmergedTree=true)
                screen.waitUntil(30000){runCatching{home.isDisplayed()}.getOrDefault(false)}
                home.assertIsDisplayed();home.assertIsEnabled()
                scenario.onActivity{activity->
                    val model=ViewModelProvider(activity)[NotesModel::class.java];assertTrue(model.readable)
                    assertEquals("",model.paperDisplayName);assertEquals(1,model.paperTextSize);assertFalse(model.paperDefaultGrid)
                    assertFalse(model.paperShowCovers);assertTrue(model.paperShowIllustrations);assertTrue(model.paperEditorFormatting)
                    assertEquals("eng+ben",model.paperOcrLanguage)
                }
            }
            assertEquals(malformedAppearance,appearance.all);assertEquals(malformedProfile,profile.all)
            if(oldBytes==null)assertFalse(notebook.exists())else assertArrayEquals(oldBytes,notebook.readBytes())
        }finally{try{restore(appearance,keys,oldAppearance)}finally{restore(profile,profileKeys,oldProfile)}}
        assertEquals(oldAppearance,appearance.all);assertEquals(oldProfile,profile.all)
        Log.i("PaperSettingsIntegrity","actual-sdk=${Build.VERSION.SDK_INT} native-home+defaults+valid-preserved+raw-prefs+notebook-unchanged=PASS")
    }
}
