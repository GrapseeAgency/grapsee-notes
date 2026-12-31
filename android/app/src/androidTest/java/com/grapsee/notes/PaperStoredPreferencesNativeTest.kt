package com.grapsee.notes

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.security.MessageDigest
import org.json.JSONArray
import org.json.JSONObject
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
    private fun projected(values:Map<String,*>,keys:Set<String>):JSONObject{
        val result=JSONObject()
        for(key in keys.sorted()){
            val row=JSONObject().put("present",values.containsKey(key))
            if(values.containsKey(key)){
                val value=values[key];val type=when(value){is String->"string";is Boolean->"boolean";is Int->"int";is Long->"long";is Float->"float";is Set<*>->"string-set";else->error("Unexpected private preference type")}
                row.put("type",type).put("value",if(value is Set<*>){require(value.all{it is String});JSONArray(value.filterIsInstance<String>().sorted())}else value)
            }
            result.put(key,row)
        }
        return result
    }
    private fun hash(bytes:ByteArray)=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it.toInt() and 255)}
    @Test fun testActualWrongTypePrivatePreferencesDoNotPreventNotesOpening(){
        check(InstrumentationRegistry.getArguments().getString("paperSettingsDisposable")=="true")
        check(Build.HARDWARE in setOf("ranchu","goldfish"))
        val app=InstrumentationRegistry.getInstrumentation().targetContext
        val appearance=app.getSharedPreferences("grapsee.appearance",Context.MODE_PRIVATE)
        val profile=app.getSharedPreferences("paper-profile",Context.MODE_PRIVATE)
        val oldAppearance=appearance.all.toMap();val oldProfile=profile.all.toMap()
        val keys=setOf("style","mode","paper-text-size","paper-grid","paper-covers","paper-illustrations","paper-direct-formatting","paper-ocr-language")
        val profileKeys=setOf("display-name")
        val notebook=File(app.filesDir,"notes-v1.json");val initialNotebookExists=notebook.exists()
        // Record only this fresh guest's known synthetic preference projection,
        // never an existing user's note or display name.
        check(!initialNotebookExists&&profileKeys.none{it in oldProfile}&&(keys-setOf("style","mode")).none{it in oldAppearance})
        val priorStyle=oldAppearance["style"];val priorMode=oldAppearance["mode"]
        check(priorStyle==null||priorStyle is String&&priorStyle in setOf("paper","legacy"))
        check(priorMode==null||priorMode is String&&priorMode in setOf("system","light","dark"))
        val evidenceDir=File(requireNotNull(app.getExternalFilesDir(null)),"paper-data-safety-native/settings")
        check(!evidenceDir.exists()&&evidenceDir.mkdirs())
        val evidence=JSONObject().put("schemaVersion",1).put("sdk",Build.VERSION.SDK_INT).put("hardware",Build.HARDWARE).put("pid",Process.myPid())
            .put("initialNotebookExists",initialNotebookExists).put("appearanceBefore",projected(oldAppearance,keys)).put("profileBefore",projected(oldProfile,profileKeys))
        try{
            assertTrue(appearance.edit().putString("style","paper").putString("mode","light")
                .putString("paper-text-size","malformed").putInt("paper-grid",42).putBoolean("paper-covers",false)
                .putString("paper-illustrations","malformed").putLong("paper-direct-formatting",5L).putString("paper-ocr-language","unknown").commit())
            assertTrue(profile.edit().putInt("display-name",44).commit())
            val malformedAppearance=appearance.all.toMap();val malformedProfile=profile.all.toMap()
            evidence.put("appearanceInjected",projected(malformedAppearance,keys)).put("profileInjected",projected(malformedProfile,profileKeys))
            ActivityScenario.launch(NotesActivity::class.java).use{scenario->
                val home=screen.onNodeWithTag("home-new-note",useUnmergedTree=true)
                screen.waitUntil(30000){runCatching{home.isDisplayed()}.getOrDefault(false)}
                home.assertIsDisplayed();home.assertIsEnabled()
                evidence.put("homeDisplayed",home.isDisplayed()).put("homeEnabled",true)
                fun inspectModel(model:NotesModel):JSONObject{
                    assertTrue(model.readable);assertEquals("",model.paperDisplayName);assertEquals(1,model.paperTextSize);assertFalse(model.paperDefaultGrid)
                    assertFalse(model.paperShowCovers);assertTrue(model.paperShowIllustrations);assertTrue(model.paperEditorFormatting)
                    assertEquals("eng+ben",model.paperOcrLanguage)
                    return JSONObject().put("readable",model.readable).put("displayName",model.paperDisplayName)
                        .put("textSize",model.paperTextSize).put("defaultGrid",model.paperDefaultGrid).put("showCovers",model.paperShowCovers)
                        .put("showIllustrations",model.paperShowIllustrations).put("editorFormatting",model.paperEditorFormatting).put("ocrLanguage",model.paperOcrLanguage)
                }
                screen.waitUntil(15000){var focused=false;scenario.onActivity{focused=it.hasWindowFocus()};focused}
                scenario.onActivity{activity->assertTrue(activity.hasWindowFocus());evidence.put("model",inspectModel(ViewModelProvider(activity)[NotesModel::class.java]))}
                // Keep actual Home, model and injected preference values repeatedly
                // observed long enough for the independent host's live raw-XML read.
                val start=SystemClock.uptimeMillis();var observations=0
                Log.i("PaperSettingsIntegrity","actual-observing pid=${Process.myPid()} uptime=$start")
                do{
                    assertTrue(home.isDisplayed());home.assertIsEnabled()
                    assertEquals(malformedAppearance,appearance.all);assertEquals(malformedProfile,profile.all);assertFalse(notebook.exists())
                    scenario.onActivity{activity->assertTrue(activity.hasWindowFocus());inspectModel(ViewModelProvider(activity)[NotesModel::class.java])}
                    observations++
                    if(SystemClock.uptimeMillis()-start<6000L)SystemClock.sleep(150L)
                }while(SystemClock.uptimeMillis()-start<6000L||observations<2)
                val duration=SystemClock.uptimeMillis()-start;assertTrue(duration>=6000L&&observations>=2)
                evidence.put("observationStartUptimeMillis",start).put("observedDurationMillis",duration).put("observationCount",observations)
            }
            val afterAppearance=appearance.all.toMap();val afterProfile=profile.all.toMap()
            assertEquals(malformedAppearance,afterAppearance);assertEquals(malformedProfile,afterProfile)
            evidence.put("appearanceObserved",projected(afterAppearance,keys)).put("profileObserved",projected(afterProfile,profileKeys))
                .put("notebookAfterLaunchExists",notebook.exists())
            assertFalse(notebook.exists())
        }finally{try{restore(appearance,keys,oldAppearance)}finally{restore(profile,profileKeys,oldProfile)}}
        val restoredAppearance=appearance.all.toMap();val restoredProfile=profile.all.toMap()
        assertEquals(oldAppearance,restoredAppearance);assertEquals(oldProfile,restoredProfile);assertFalse(notebook.exists())
        evidence.put("appearanceRestored",projected(restoredAppearance,keys)).put("profileRestored",projected(restoredProfile,profileKeys))
            .put("notebookAfterCleanupExists",notebook.exists()).put("fullMapsRestored",true)
        val receipt=File(evidenceDir,"receipt.json");receipt.writeText(evidence.toString());val exact=receipt.readBytes()
        Log.i("PaperSettingsIntegrity","actual-sdk=${Build.VERSION.SDK_INT} native-home+defaults+valid-preserved+raw-prefs+notebook-unchanged=PASS receiptSHA256=${hash(exact)}")
    }
}
