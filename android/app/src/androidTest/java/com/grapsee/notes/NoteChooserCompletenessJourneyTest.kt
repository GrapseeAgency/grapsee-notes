package com.grapsee.notes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Actual touch/scroll of all 60 choices in the real app, not a fixture UI.
 * This is deliberately a separate native acceptance journey because the
 * twenty-image chooser takes longer than the small model-only regressions. */
@RunWith(AndroidJUnit4::class)
class NoteChooserCompletenessJourneyTest {
    @get:Rule val screen=createAndroidComposeRule<NotesActivity>()
    private fun waitTag(tag:String){
        screen.waitUntil(20_000){screen.onAllNodesWithTag(tag).fetchSemanticsNodes().size==1}
    }
    private fun tap(tag:String){
        waitTag(tag)
        screen.onNodeWithTag(tag).assertIsDisplayed().performTouchInput{click()}
    }
    private fun reveal(tag:String){
        waitTag("note-choice-list")
        screen.onNodeWithTag("note-choice-list").performScrollToNode(hasTestTag(tag))
        screen.onNodeWithTag(tag).assertIsDisplayed()
    }
    private fun choose(tag:String){reveal(tag);tap(tag)}
    private fun draftMatches(check:(Draft)->Boolean){
        screen.waitUntil(15_000){
            var ok=false
            screen.activityRule.scenario.onActivity{activity->
                val model=ViewModelProvider(activity)[NotesModel::class.java]
                ok=model.draft?.let(check)==true
            }
            ok
        }
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeAllTwentyCoversThemesAndTemplateIconsAreReachable(){
        val context=InstrumentationRegistry.getInstrumentation().targetContext
        val catalog=context.assets.open("note-personalization.json").bufferedReader().use{parseNotePersonalizationCatalog(it.readText())}
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        tap("editor-more");tap("editor-art");waitTag("note-cover-chooser")
        reveal("editor-custom-cover-import") // genuine import action, no external file chosen in this fixture
        for(cover in catalog.covers){
            val tag="editor-art-"+cover.index
            choose(tag);screen.onNodeWithTag(tag).assertIsSelected()
        }
        reveal("editor-cover-preview")
        screen.waitUntil(20_000){screen.onAllNodesWithTag("editor-selected-cover",useUnmergedTree=true).fetchSemanticsNodes().size==1}
        screen.onNodeWithTag("editor-selected-cover",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-art-cancel")
        draftMatches{it.artIndex==null}

        tap("editor-more");tap("editor-theme");waitTag("note-theme-chooser")
        reveal("editor-paper-hex")
        reveal("editor-pen-hex")
        for(theme in catalog.themes){
            val tag="editor-theme-choice-"+theme.index
            choose(tag);screen.onNodeWithTag(tag).assertIsSelected()
        }
        reveal("editor-theme-preview")
        screen.onNodeWithTag("editor-theme-preview").assertIsDisplayed()
        tap("editor-theme-cancel")
        draftMatches{it.themeIndex==null&&it.paperColor==null&&it.penColor==null}

        tap("editor-more");tap("editor-templates");waitTag("note-template-chooser")
        for(template in catalog.templates){
            val tag="editor-template-"+template.id
            reveal(tag)
            screen.onNodeWithTag("editor-template-icon-"+template.id,useUnmergedTree=true).assertIsDisplayed()
            tap(tag)
            screen.onNodeWithTag("editor-template-use").assertIsDisplayed().assertIsEnabled()
            screen.onNode(hasText(template.noteTitle) and hasAnyAncestor(hasTestTag("editor-template-preview")),useUnmergedTree=true).assertIsDisplayed()
            tap("editor-template-back")
        }
        val selected=catalog.templates.last()
        choose("editor-template-"+selected.id)
        tap("editor-template-use")
        draftMatches{it.title==selected.noteTitle&&it.body==selected.body&&it.checklist==selected.checklist&&it.runs==selected.runs}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeManualRgbColorMixerChangesActualDraftAndSecondaryIconsWork(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        tap("editor-more");tap("editor-theme");waitTag("note-theme-chooser")
        screen.onNodeWithTag("chooser-action-icon-editor-theme-cancel",useUnmergedTree=true).assertIsDisplayed()
        choose("editor-paper-adjust-color")
        fun channel(tag:String,value:Float){
            reveal(tag)
            screen.onNodeWithTag(tag).performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress){set->
                check(set(value)){"Native slider rejected accessible progress"}
            }
        }
        channel("editor-paper-rgb-red",42f)
        channel("editor-paper-rgb-green",128f)
        channel("editor-paper-rgb-blue",200f)
        reveal("editor-paper-hex")
        screen.onNodeWithTag("editor-paper-hex").assertTextContains("#2A80C8")
        choose("editor-pen-adjust-color")
        channel("editor-pen-rgb-red",15f)
        channel("editor-pen-rgb-green",30f)
        channel("editor-pen-rgb-blue",45f)
        reveal("editor-pen-hex")
        screen.onNodeWithTag("editor-pen-hex").assertTextContains("#0F1E2D")
        tap("editor-theme-apply")
        draftMatches{it.paperColor=="#2A80C8"&&it.penColor=="#0F1E2D"}
        tap("editor-more");tap("editor-theme");waitTag("note-theme-chooser")
        reveal("editor-paper-hex")
        screen.onNodeWithTag("editor-paper-hex").assertTextContains("#2A80C8")
        tap("editor-theme-cancel")
        draftMatches{it.paperColor=="#2A80C8"&&it.penColor=="#0F1E2D"}
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun nativeFirstViewportShowsArtworkGalleryAndDirectManualColorEditors(){
        screen.onNodeWithContentDescription("New Note").performTouchInput{click()}
        waitTag("note-editor")
        tap("editor-more");tap("editor-art");waitTag("note-cover-chooser")
        // Real standard handset viewport: discover actual gallery and private
        // picture import without a preliminary scroll or hidden tab.
        screen.onNodeWithTag("editor-custom-cover-import").assertIsDisplayed()
        screen.onNodeWithTag("editor-art-auto").assertIsDisplayed()
        screen.onNodeWithTag("editor-art-0").assertIsDisplayed()
        screen.onNodeWithTag("chooser-mode-icon-editor-custom-cover-import",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-art-0")
        screen.onNodeWithTag("editor-art-0").assertIsSelected()
        reveal("editor-cover-preview")
        screen.onNodeWithTag("editor-selected-cover",useUnmergedTree=true).assertIsDisplayed()
        tap("editor-art-cancel")
        draftMatches{it.artIndex==null}

        tap("editor-more");tap("editor-theme");waitTag("note-theme-chooser")
        screen.onNodeWithTag("editor-theme-paper-direct").assertIsDisplayed()
        screen.onNodeWithTag("editor-theme-pen-direct").assertIsDisplayed()
        screen.onNodeWithTag("editor-theme-choice-0").assertIsDisplayed()
        screen.onNodeWithTag("chooser-mode-icon-editor-theme-paper-direct",useUnmergedTree=true).assertIsDisplayed()
        screen.onNodeWithTag("chooser-mode-icon-editor-theme-pen-direct",useUnmergedTree=true).assertIsDisplayed()
        // No performScrollToNode before assertions: these direct controls
        // must jump to the actual existing lazy-list editor panel.
        tap("editor-theme-paper-direct")
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("editor-theme-paper-panel").isDisplayed()}.getOrDefault(false)}
        screen.onNodeWithTag("editor-theme-paper-panel").assertIsDisplayed()
        reveal("editor-paper-hex")
        screen.onNodeWithTag("editor-paper-hex").assertIsDisplayed()
        reveal("editor-paper-gallery-return");tap("editor-paper-gallery-return")
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("editor-theme-pen-direct").isDisplayed()}.getOrDefault(false)}
        screen.onNodeWithTag("editor-theme-pen-direct").assertIsDisplayed()
        tap("editor-theme-pen-direct")
        screen.waitUntil(20_000){runCatching{screen.onNodeWithTag("editor-theme-pen-panel").isDisplayed()}.getOrDefault(false)}
        screen.onNodeWithTag("editor-theme-pen-panel").assertIsDisplayed()
        reveal("editor-pen-hex")
        screen.onNodeWithTag("editor-pen-hex").assertIsDisplayed()
        tap("editor-theme-cancel")
        draftMatches{it.themeIndex==null&&it.paperColor==null&&it.penColor==null}
    }
}
