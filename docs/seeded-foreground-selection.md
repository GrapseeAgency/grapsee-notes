# Local seeded foreground selection

The Subject tool now starts at the user's tap on a visible foreground interior. It does not recognize people, animals or other semantic categories and does not use an online service or a learned model. It works on the same original-paper 4,194,304-pixel/4096-side editing budget as the rest of the raster selection tool, including 2560×1600 landscape paper. New selection alpha and coordinate positions are never rescaled to a preview.

## Transparent artwork

A tap with source alpha below 16 is rejected as a background/unclear tap. Starting from an alpha ≥16 pixel, the algorithm visits only its four-connected visible component. The selected coverage is the actual original source alpha. A directly adjacent fringe of original alpha 1–15 is included once; weak alpha pixels are never used as a growing bridge to another component. Isolated marks in any other alpha island are not selected. An insignificant transparent hole in an almost-full opaque sheet does not make the whole page a foreground: when a connected component reaches the border and contains more than 98% of all pixels, use the opaque edge method instead.

### A placed opaque photograph on transparent paper

A completely opaque rectangular component at least 8 × 8 pixels with no translucent fringe can be a placed photo. In this case use the component’s own perimeter as the background seeds, operate strided on its original pixels without copying or scaling the image, and put the result back at its actual offset. A coherent interior region can now be selected without accidentally selecting the entire photo. If no reliable region exists, a clearly varied plate gives the same ambiguity/error feedback as a full-paper photograph; a nearly uniform swatch (less than eight channel levels of variation from the tap) still selects its rectangle. Irregular and softly edged components keep their original alpha-island semantics. An opaque photo with a rotated or feathered border is not currently treated as an axis-aligned plate.

## Opaque or nearly opaque imagery

Each perimeter pixel, regardless of colour, is a background seed. For each original pixel, compute a local feature (four times the pixel plus its four axis neighbours, divided by eight). Adjacent edge cost is three quarters of that filtered maximum channel difference and one quarter of the raw maximum channel difference, with integer rounding. The difference is sensitive to RGB and alpha. The local feature reduces isolated texture noise while retaining chromatic and low-contrast edges.

A 256-bucket, decrease-key minimax priority flood finds the minimum edge barrier along any path from the perimeter to the tap. The foreground is the tap's connected basin strictly below that barrier. By construction it cannot reach a perimeter seed at that threshold. Constrain the basin to a user-adjustable local colour drift around the tapped feature: `max(8 + 2×Tolerance, min(56, 2×Barrier+8))`. Either the original or smoothed colour can satisfy the tone guard, so the filter cannot round a sharp, perfectly colour-matched corner. The edge barrier still cannot be crossed. This lets the artist adjust variation within the detected boundaries, not force a bridge into background. Transparent components use actual alpha rather than the colour tolerance. An enclosed same-colour area that is not connected to the tap is not automatically selected.

The tool returns a concrete error on invalid/budget-exceeding input, an invisible tap, a border tap, an edge barrier <3, or an isolated unsupported speck. A photograph with an open edge, touching paper boundary, confusing or disconnected tones may need Quick Select, another tap or a manual outline; this is not claimed to produce a semantic segmentation for every image.

## Resource limits and editing semantics

The algorithm performs linear-area smoothing and bounded neighbour traversals. The background priority queue has one intrusive slot per original pixel, 256 bucket heads, 16-bit cost values and two 32-bit links. Reuse the forward links for the tap-side queue. These buffers, the feature and the output require at most eighteen bytes per paper pixel, independently of the strength/complexity of the foreground. Input and renderer memory are additional. The connected-alpha branch only needs the selection and one 32-bit queue. Native selection is already asynchronous/off the UI thread; failures do not publish a partial mask or mutate saved artwork.

The result is a normal raster selection used by the existing replace/add/subtract/intersect, feather, invert, mask and lift flows. No artwork is altered until the artist commits an editing operation; a mask remains separate and its commit has one Undo. Physical-device latency and visual acceptance are separate gates.
