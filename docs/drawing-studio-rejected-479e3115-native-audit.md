# Native reference audit: rejected Drawing Studio 479e3115

This is a baseline audit, **not** a claim of completed device accuracy. The user rejected this revision. Android Actions run 52063316201 artifact 17957094750 contained genuine 934 × 1684 dark captures for both drawing pages, exactly the same pixel dimensions as the supplied references. iPhone application compilation failed, so this run contains no iPhone native UI pass. Light Android's named blank-canvas capture was actually Home; it is not accepted as canvas visual evidence.

Measured approximate pixel bounds in the actual dark captures, not inferred from source alone:

| Feature | Supplied reference | Rejected native frame | Concrete discrepancy |
|---|---:|---:|---|
| Canvas header vertical content | 61–124 | 118–220 | Brand wraps; subtitle visibly truncates |
| Canvas title top | 175 | 276 | +101px |
| Canvas surface top | 237 | 346 | +109px; lost drawing surface |
| Canvas surface bottom | 1347 | 1351 | Only +4px, demonstrating loss of 105px canvas height |
| Canvas left-rail actions | all 14 + More | first 10 only | Text, Transform, Import, Fill and More absent from initial frame |
| Canvas lower family toolbar | six names + grid | Artistic hidden | horizontally clipped |
| Canvas brush sample | neutral cream textured graphite swipe | green dotted squiggle | mismatched actual brush depiction |
| Brush preview tile width | about 161px | about 124px | Size starts at x170, reference x233 |
| Library header | one title line; 61–124 | two wrapped lines; 118–220 | vertical hierarchy shifted |
| Library search | 151–207 | 251–343 | +100px top, +136px bottom |
| Library filters | 226–281 | 362–438 | +136px top; Packs label clipped |
| Recent/Favourites shelves | 303–471 | 457–635 | +154px top, empty initial shelves |
| Library category heading | y494 | y663 | +169px |
| First category cards | 535–611 | 724–833 | +189px top, +33px height |
| Category typography | ~24px headings; ~16px subtitles | ~30px headings; ~25px subtitles | wrapping causes 109–145px rows |
| Category whole visible cards | 21 | 10, and part of next two | user reference first page is not represented |
| Library footer top | 1511 | 1499 | approximately anchored but reference vertical dividers missing |

Pixel samples from corresponding blank dark canvas central patches: supplied median RGB #1F2221, luminance-patch standard deviation 2.92; rejected native median #191C1A, standard deviation 2.09. Exact blank paper crop is isolated from the supplied artwork only; the user-selected document background remains functional and no complete reference screen is painted under controls.

The actual native tool-library navigation, PNG system export and three independent drawing-media tests passed in both themes. The actual canvas test failed in both themes at the original pixel assertion “Undo restores original paper,” after real stroke pixels were observed. The collected failure window was the system launcher after cleanup, so it provides no image of the failed Undo. Do not mistake the launcher image or incidental Home screenshot for in-app navigation evidence.

Corrective acceptance: standard portrait native rendering must show all named rail actions, brush-family actions, filter tabs and categories at fitting dimensions; only genuine compact/large-type reflow may scroll, with usable hit regions. Actual starter suggestions are visibly labeled as suggestions, not misrepresented as recent use; default favourites are genuine stored tool choices. Preserve true document zoom, not a painted 128% number.

The updated journeys assert committed object/layer counts in addition to unchanged native pixel restoration tests. They retain separately presented, route-verified screenshots and actual foreground accessibility hierarchies, including intermediate ink/undo/redo and real saved/reopened layers. A drawn closed freehand ink boundary and a real Fill tap must change the enclosed region while leaving unrelated outside pixels unchanged. Missing or stale presentation is recorded only as an unverified diagnostic. New brush previews use the genuine stroke renderer on a disposable sample surface, distinct from the user's selected colour and document. Native runtime or visual accuracy of the corrected candidate remains unverified until its actual run completes.
