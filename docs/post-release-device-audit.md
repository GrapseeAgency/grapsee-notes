# Post-release corrections after the owner's real-device audit

The owner rejected the actual optimized review release built from tree
`027ef552ff01bd9ae6e6d91b6d9931d82688933d` (public 19bff1ec). The published
APK SHA-256 was `82543be2737b43ea798d4841c263da10967ec305c355baca568b7e1aad24bb9d`.
The user specifically found Save still unresponsive/visually cramped, the
Recent Notes section effectively limited to three visible rows, add/choice
overlays lacking recognizable icons, and the ability to set a cover/theme
manually insufficient. The actual two cropped device screenshots 30343 and
30344 show the Note and Checklist header Save face roughly 104 × 78 pixels
on a 720-pixel-wide device, with cramped text. These are genuine device
findings, not dismissed on the basis of prior compilation.

## Implemented corrections, one by one

1. **Save and responsiveness.** Keep the literal Save label and tick; shorten
   the visual face to approximately 165 × 57 reference-device pixels (both
   Android Note and Checklist; similarly proportional iPhone), with an
   independently accessible 48dp/44pt native target. The previous Android
   one-frame IME finalization could drop an approved Save if unrelated IO
   toggled busy; the real pending request now survives that transition and
   configuration changes, revalidates the exact draft and prevents duplicate
   transactions. Actual visible pressed/progress/validation states; blank
   Save has an explanatory actionable title focus rather than a silent
   disabled green-looking pill. Valid and unchanged Save return to the
   real owning route only after the actual persistence result. No fabricated
   empty note. The Create Folder, Tag, Collection and Note Tags forms use
   actual compact wider icon-backed Save controls, visible invalid/duplicate
   feedback, and progress, not text-only disabled buttons. iPhone folder,
   tag, collection and note-tag saves now use the existing asynchronous
   atomic compare-and-swap notebook transaction, not synchronous whole-book
   JSON/attachment work on the UI actor. Conflict retains the user's staged
   contents. Existing editor draft/media ownership semantics remain.
2. **Home Recent Notes.** Keep the exact established first three cards,
   illustration and four Quick Access arches when there are only three or
   fewer active notes. For more, the actual bounded newest eight records
   form a continuous native horizontal strip, not a hidden snapped pager.
   The next real card peeks at the edge and the visible range
   (1–3 of 8, 4–6 of 8, 7–8 of 8) and real previous/next arrow controls
   make swiping discoverable. Native touch tests create nine local notes,
   browse the first/fifth/sixth/eighth and back using both gesture and actual
   buttons, then Find the genuine ninth through View All. No fabricated
   slots or omission of older notes from the library. Search explicitly
   presents the first actual matching result when its header would otherwise
   hide it after Submit; typing still preserves the approved header.
3. **Recognizable interactive overlays.** Direct visible Cover, Theme & pen
   and Templates controls in the writing entry, and distinctly labeled
   native icons in the actual plus/add/More contextual menu. Rich style
   previews remain real selectable formatting, with actual link/unlink,
   code, heading, alignment and color glyphs. Native chooser overlays use
   theme-appropriate paper, edge, tactile shape, meaningful icon/header,
   selected tile and actual preview. Template tiles have individual
   meaningful glyphs; all twenty can open their real starter preview and
   Use, not just decorative pictures. Expanded contextual menus, manage
   sheets and confirmations use meaningful tag/folder/collection,
   edit/delete/save/cancel icons; Home menu actions now have real glyphs.
   Preserve user-created notes and real native accessibility identifiers.
4. **Manual cover and theme.** In addition to twenty named supplied cover
   illustrations, choose a real custom image through the system Documents
   image picker. User-initiated only; no broad media permission, background
   gallery read, raw filename or external path in the saved note. The actual
   file is decoded, dimensions checked and normalized into a bounded private
   PNG off the writing thread, no original metadata. The current note and
   previously chosen cover remain unchanged until deliberate Apply. Cancel
   or failed import keeps prior choice, temporary draft handoff protects
   unsaved writing, and a preset/Automatic choice clears the custom image.
   One undoable appearance mutation, exact draft/save/reopen/copy/conflict
   checks and strict versioned storage migration; older data remains readable
   and older unsupported schemas fail closed. Actual selected private image
   appears in the editor, Home, Search, Collection, Favorites and Detail; the
   asset's source identity remains tied to the note. Decode at target size,
   asynchronously and bounded pixel-cache. Twenty real per-note theme
   palettes, arbitrary manual background/paper and default pen colors are
   discoverable before the preset list, with visible sample and low-contrast
   guidance. Selected independent rich text colors and optional first
   enlarged Unicode word preserve the existing actual formatting contract.
5. **Templates and official identity.** Twenty genuine distinct editable
   templates, explicit replacement confirmation, meaningful icon and live
   preview, real local editable document and no automatic sample save.
   Independent native all-twenty cover/theme/template journeys exercise
   all sixty actual controls, Cancel unchanged, selected preview and actual
   template insertion. The exact original supplied golden feather SVG and
   all original 20×2 cover assets remain unchanged. Existing optimized
   non-debuggable release configuration and same review-signing identity
   remain. Version code 4 / 0.2.1-customization distinguishes the next
   approved review binary from the rejected version 3; no new release/APK
   packaged for this correction yet.

   The separately explicit native-release evidence mode retains R8 and
   non-debuggable code, using only a matching disposable runner certificate
   for instrumentation. It proves the actual tested APK variant and digest
   when run, not the user’s distribution key or physical responsiveness.
   No new hosted native test has been started during local development.

## Exact previous native evidence, limitations and why specific fixes matter

Published 19bff1ec, Actions 51971786926. Android artifact 17921818711
(61,336,398 bytes, sha256
`bd0f2e52e15a11da52f81f345ade45ea1d882b29355b02b6a795c2bae56fe3b2`)
was actually downloaded and ZIP/hash verified. 17/18 independent route
tests and 19/24 editor audits passed. Both prior native Save, preset
personalization/pen, template, grouped palette, link and caret tests
passed; they did not establish physical-device acceptance. Both prior
Home audit runs could swipe all eight actual records but failed the
ninth-note Search after View All. Several purported screenshots were
one transition behind the actual Compose hierarchy (first Home screenshot
was still editor; some next-page screenshot lagged). The new evidence
method checks actual foreground package/visible accessibility content and
two stable real rendered frames; failure diagnostic is captured before
launcher teardown. Both previous long-document tests were unable to
establish a genuinely deep Search scroll anchor (new fixture creates 12
actual records, exact count/query and real scroll). Light checklist after
a single native Return demonstrably persisted three lines, two blank tasks
instead of one: new per-native-field acceptance guard rejects the duplicate
stale structural callback, keeping the explicit normal-prose exit.

Old native Android measured 25 actual eligible software-emulator frames
per theme: light p50 66.797ms/p95 102.443ms/p99 132.824ms (24/25 over
16.667ms), dark p50 67.17ms/p95 118.962ms/p99 141.57ms (25/25 over).
Neither these values nor source-only tests equate to physical-device FPS.
Old actual approved caret was 7–36px centered vertical height, constant
2px width/same RGB, 50 samples per theme, selection hides stem. Do not
redesign the approved caret. The local cloud has no /dev/kvm, connected
Android device or installed emulator/system image; official Android CLI
documentation calls pure CPU TCG unsupported and very slow. New UI and
native performance are not proven by this local source development.

Old iPhone job 160688158500: actual 61/61 Swift core, unsigned simulator
application and UI-test build succeeded. All six isolated light/dark
personalization, templates and recent tests failed at unreachable
`editor-more` (not merely wrapper timing), then the 38-minute wrapper
timed out before the rest. The new direct controls and independent native
button address that actual reachable-control path, but require a fresh
native run. The original large iOS artifact 17922368819 is 812,910,421
bytes with GitHub digest
`1cb90227f89c8d7c074fbd6547d534200d499659b829c504eee7e6313afb9bdf`;
local transfer failed, so no raw ZIP hash or visual frame claim. Actual
job log was independently inspected.

The new version-four Android receipt includes actual blank Note/Checklist
Save geometry/feedback, visible More/add icon frames, all twenty interactive
choices per catalog, real system picker selection of a generated test-only
MediaStore PNG (delete the synthetic external original before saved private
image assertions), actual staged preview/Home/detail and ninth-note detail.
On iPhone an actual native Files fixture import success is a separate hard
gate requiring a real supplied synthetic image in Files; open/cancel and
all-sixty catalog native tests do not imply successful file selection.
No native correction runtime, fresh screenshots, physical-device performance,
public publication or new APK is claimed until actually verified separately.

## Final-warning development and independent acceptance gate

After the source-only publication of tree
`a4e58768d98d0b62ec055f7436fb5244dc8c5beb`, the five specialist
workstreams reviewed the entire requested interaction set again. This
pass is real implementation work, not a new package or a pixel-perfect
claim.

* **Save and primary actions.** The actual native Save target keeps a
  short, wider visual plate and an independent native hit area. The
  editor measures the label and gives it breathing room; at extreme
  accessible type sizes an icon-only fallback retains the accessible
  Save label. The blank validation explicitly offers title focus,
  a genuine custom photograph, or Save Draft. Only an actual imported
  valid image is itself note content; an automatic or preset cover
  alone cannot create a fabricated blank note. Undo/Redo clears obsolete
  validation, and a rejected title edit cannot become phantom local
  text. Folder/Tag/Collection submissions now freeze their exact
  displayed payload and editor controls until confirmed local storage,
  retain the form on failure, and do not report success for a mismatched
  or stale result. Primary and destructive dialog controls use
  recognizable icons, compact faces and accessible targets.
* **Visible real recent notes.** When more than three actual recent
  notes exist, Home offers an explicit Show all eight notes mode in
  addition to its continuous horizontal strip, next-card hint, count
  and arrow. Expand to an ordinary vertically scrollable list of the
  exact latest up-to-eight real notes, then collapse to the existing
  approved Home shape. Back from a selected note restores the mode
  and scroll anchor. Native tests create nine notes, genuinely swipe,
  expand and touch actual fifth, sixth and eighth note rows, then
  collapse. Neither fixture labels nor duplicate records are injected
  into production data.
* **Manual personalization and all twenty choices.** The existing exact
  twenty cover artwork pairs, twenty note theme palettes and twenty
  separate editable templates remain. Actual manual color mixing has
  independent RGB sliders and live hex/swatch previews, with deliberate
  Apply/Cancel and low-contrast guidance. Staged cover mode and tiny
  monotonic successful-import revision survive recreation without
  saving raw image bytes in platform saved-state. Preset selection
  cannot be overwritten by a stale imported image. A truly chosen
  photograph can become an Untitled Note; the copied private image
  survives removing the external fixture. Folder rows, alongside Home,
  Search, Collection, Favorites, editor and Detail, now display actual
  saved preset/custom covers. Default folder presentation is preserved.
  Folder search uses displayed note writing rather than storage syntax,
  with truthful empty results and normalized literal matching.
* **Recognizable interactive overlays and writing.** More/add,
  cover/theme/template and manual color actions, existing management
  and confirmation dialogs have meaningful actual native glyphs and
  selected state; compact adaptive buttons retain accessible hit areas.
  Text selection reports actual applied/mixed/unapplied inline spans.
  Checklist move/remove gestures capture the displayed body and row,
  rejecting stale targets instead of modifying another task. Metadata
  controls are actual selected folder and tag controls. iPhone commits
  marked text before deliberate Save/More; full template preview shows
  actual editable starter content adjacent to Apply. The 268 shared
  formatting entries, actual custom text colors, optional enlarged
  Unicode opening word, contextual URL/media actions and approved
  caret remain.
* **Responsiveness and data integrity.** iPhone startup, reload,
  mark-viewed, delete, attachment/checkpoint and expanded metadata
  transactions now use the existing serialized off-main store,
  preventing synchronous notebook JSON writes in button actions.
  Expanded actions freeze the exact displayed Note, task body, tag,
  collection or attachment, merge only unrelated metadata, expose
  busy/failure, and navigate after a successful transaction. The
  cached immutable validated PNG avoids decoding base64 and scanning
  actual bytes repeatedly on every edit/render. A host-only comparison
  of thirty Apply validations of the same real 784,661-byte PNG
  measured 1445.95 ms before and 0.002936 ms after caching (initial
  validation about 15.96 ms). This is not a physical-device latency or
  frame-rate measurement.

The exact final Android subtree is independently being source-compiled
in both Debug and Release, with JVM regressions and all 28 native test
methods compiled. The preceding identical-scope source gate passed
149/149 Debug and 149/149 Release tests. Swift core on the final core
and test trees passed 67/67; all Swift application/UI test source parsed
locally. Catalog and command parity checks reject tampered values and
confirm original assets/official SVG preserved. The receipt validator
was upgraded to require the actual expanded recent view, selected/mixed
format panel, manual RGB mixer and iPhone reachable Save/More/full
template preview evidence when a new native run is authorized.

Actual fresh native interactions, full Apple SDK type-check, and
physical-device performance are still unverified. Native release
instrumentation requires expressly authorized execution of the
previously prepared optimized non-debuggable runner-only test mode.
No new release or debug APK was packaged, signed, published or hosted
during this source-only pass. The final warning remains an acceptance
gate, not a claim that visual or logical accuracy is 100%.

## User hardware rejection of exact source b74d7f5: changed ordinary entry behavior

The owner confirmed building and reviewing the exact b74d7f5 source,
not merely the earlier version-three review APK. The earlier source-only
checks did not satisfy physical acceptance. This local follow-up changes
the everyday visible entry path rather than requiring owners to discover
a hidden alternate interaction.

* **Home by default:** when four to eight real active notes are present,
  the normal Home vertically displays every actual recent row. A new
  preference key makes all rows the default even if an earlier build
  remembered the compact mode. There is no prerequisite Show all tap.
  The real count is visible; horizontal Swipe view is only a deliberate
  alternative. Native journeys now create nine real notes through the
  ordinary editor and Save, swipe the normal vertical Home, tap fifth,
  sixth and eighth records before ever switching modes, and separately
  test the compact strip, true ninth-note Search and return. Home art,
  normal three-or-fewer appearance and Quick Access identity remain.
* **Save must feel responsive:** replace stretched/cropped raster Save
  faces with actual native wider/shorter material and real icon/label/
  pressed appearance, independent 48dp/44pt touch bounds. Android
  accepted Save belongs to the model, settles actual native input
  without a composition-frame dependency, waits for in-flight notebook/
  media IO, guards duplicate requests and preserves the exact draft.
  Empty Save shows direct ways to write, choose one's own photograph,
  attach a real file, or preserve an explicit recovery draft. Actual
  committed, unchanged and explicit draft saves produce visible receipts
  only after verified persistence. A preset alone never invents notes.
  iPhone Save remains reachable in normal media-pending states, with
  explicit feedback and guarded native IME flush. A concrete busy
  Android row Edit that previously dropped silently outside Detail
  now captures its exact route and opens the latest matching note.
* **Ordinary personalization:** both Note and Checklist present Cover,
  Theme/pen, Templates as direct recognizable icon-and-label controls
  in the normal editor, not hidden behind More or plus/search. Compact
  keyboard behavior preserves writing room and selection. The chooser
  first viewport now shows actual selectable cover art with photo/
  automatic choices, paper/pen preview controls and immediately
  visible theme options. Direct paper/pen actions reveal the genuine
  RGB, hex and swatch editors. All twenty templates have live preview,
  meaningful categories/icons, and explicit use/replacement. Custom
  photo selection is real, private, cancelable and durable; actual
  custom-photo-only note saves as Untitled, preset-only does not.
* **Actual icons and other primary actions:** expanded pages no longer
  rely on a crop of a screenshot for the only Back/Search/More or
  Favorites-plus glyph. They use one real vector/native glyph in a
  branded face with accessible independent hit area and pressed
  feedback. Create Folder has a compact wide native Save face with
  check and real blank feedback; management overlays have visible
  action icons and tactile primary faces.
* **Remaining genuine logic:** existing Home Scan was misleadingly
  marked unavailable although the contextual editor scanner works.
  The explicit Home Scan tap now creates a new note and starts the
  existing native scanner exactly once; recovery cannot start scanning
  an unrelated draft. Native unavailable-camera feedback is truthful,
  and cancel creates no note/attachment. No new permission or art;
  unavailable drawing remains unavailable. iPhone confirmed deletion
  accepts harmless last-view timestamp changes but refuses genuine
  competing content edits, and attachment preview/recorded-file reads
  no longer execute large IO synchronously on the UI actor. A real
  incoming cover during a pending-media decision is preserved.

The source-only pass includes stronger direct control, actual blank
Draft Save, visible receipt, initial real gallery/control and Home Scan
native methods. Future native evidence contract v6 requires the
initial all-real-notes Home and actual direct controls/Save frames in
both themes. The Apple core added two actual deletion-race regressions;
69/69 passed. Source/core validation cannot settle physical interaction
or exact artwork acceptance. This local pass does not authorize a new
package, signing, hosted run or public push.
