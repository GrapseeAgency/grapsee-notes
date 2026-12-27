# Drawing Studio — exact two-reference acceptance inventory

Scope: two supplied portrait references, both 934 × 1684 pixels. No additional advanced-screen mockups are assumed implemented. The initial canvas is a real empty document. Paper grain is a material, never a flattened screenshot or painted example artwork.

## Reference geometry

Measurements are approximate pixel edges from the supplied artwork, measured on its original design grid. At native device sizes, preserve hierarchy, proportions, legible labels, and reachable native interactions; do not force the artboard's status bar or home indicator as painted UI. Narrower or larger-text displays may scroll while the canvas remains central and all controls remain discoverable.

| Canvas element | Reference bounds (x, y, right, bottom) | Acceptance |
|---|---|---|
| Back, brand, undo, redo, zoom, save, more | 33, 69, 910, 134 | Natively hittable, no fabricated system bars |
| Title, rename, Draft, focus, grid, layers | 49, 166, 910, 216 | Rename/status reflect actual document; zoom/grid/layers change real state |
| Tool rail | 13, 241, 125, 1360 | Fourteen visible named actions, overflow reaches Tools Library |
| Blank drawing region | 137, 237, 916, 1348 | ~83.4% of artboard width, ~66.0% height; empty dark paper only |
| Brush preview, size, opacity, smoothing, color, add, eyedropper | 14, 1377, 919, 1524 | Each drives the current tool or real color picker |
| Pack rail | 14, 1534, 919, 1614 | Essential, Sketch, Inking, Painting, Textures, Artistic, tools grid |

| Complete Tools Library element | Reference bounds (x, y, right, bottom) | Acceptance |
|---|---|---|
| Back, brand/title/subtitle, favorites, focus, settings | 28, 60, 910, 127 | Actual route and actions |
| Search, filter control | 30, 151, 906, 207 | Search matches genuine tools and actions |
| All Tools, Recent, Favourites, Custom, Packs | 27, 226, 908, 281 | Filters operate on true stored user choices |
| Recent Tools shelf | 11, 303, 538, 471 | Actual recent history, truthful empty state; no seeded display |
| Favourites shelf | 556, 303, 925, 471 | Actual user-favorited tools, truthful empty state |
| Categories heading | 25, 490, 909, 519 | Clear hierarchy |
| Ten paired category rows | 25, 535, 909, 1349 | Approx. 75px rows with 8px separation; two columns retained where fit |
| Custom Presets wide row | 25, 1358, 909, 1433 | Actual preset creation/application |
| Canvas/Tools/Brushes/Layers/Colour/Settings navigation | 0, 1510, 934, 1628 | Real panel/route, no redirect to Home |

Dark reference: charcoal/forest-black surfaces, champagne-gold fine borders and recognizable icon strokes, olive selected highlights, warm serif titles, muted but readable secondary labels. Discrete library ornaments must be separated from the app interface; no decorative screenshot behind controls. Preserve active theme, title spacing, and paper blankness. Actual system insets, typography scaling, and minimum touch targets must take priority over packing 21 rows into an unscrollable viewport. A display at 390pt scales a 74px artboard card to about 31pt; provide larger native interaction targets and scrolling, not invisible or overlapping controls.

## Canvas action inventory

Top: Back, Undo, Redo, Zoom, Save, More. Document: Rename, Draft/Save status, Focus/fit, Grid, Layers. Rail: Pencil, Brush, Ink, Eraser, Blend, Shapes, Select, Layers, Colour, Guides, Text, Transform, Import, Fill, More. Brush panel: Preview/expand, size, opacity, smoothing, color, add/select color, eyedropper. Bottom: Essential, Sketch, Inking, Painting, Textures, Artistic, Tools grid.

## Twenty-one library categories (independent reference inventory)

1. Pens & Pencils — graphite, mechanical, sketch, charcoal.
2. Ink & Calligraphy — ink pens, dip pens, brush lettering.
3. Painting & Natural Media — watercolour, oil, gouache, acrylic.
4. Textured Brushes — grain, canvas, chalk, paper, fabric.
5. Erasing & Blending — genuine layer pixel erase and blend.
6. Colour Studio — palette, swatches, gradients, real rendered color sample.
7. Shapes & Geometry — lines and shapes.
8. Vector Paths — editable point paths.
9. Selection & Masking — selection and genuine supported subset; do not imply unsupported masking workflows.
10. Layers & Compositing — actual layer stack, visibility, locking, alpha, blend modes.
11. Transform & Alignment — actual supported geometry transform.
12. Rulers & Perspective — visible guide modes.
13. Canvas & Paper — real dimensions, background and paper texture.
14. Text & Typography — real drawable text and supported styles.
15. Diagrams & Mind Maps — connectors and supported shapes.
16. Image Effects — actual supported filters; no claim of remote/generative AI enhancement.
17. Materials & Stamps — genuine stamps and texture.
18. Stylus & Gestures — actual device pressure/tilt when supported, pinch and pan.
19. Animation — real frame storage, playback and supported actual export.
20. Import & Export — actual file decoding, encoding and destination transfer; accurately label flattened PSD and mixed raster/vector SVG limitations.
21. Custom Presets — persistent brush settings and genuine recall.

The labels in the original design describe a direction, not a guarantee that every separately planned advanced tool is already supported. Unsupported features must be accurately scoped, not rendered as no-op controls or advertised as full Adobe compatibility.

## Native verification

`DrawingStudioJourneyTest.kt` and `DrawingStudioUITests.swift` enter via actual Notes Home Draw, then check genuine canvas and Tools Library controls. The canvas journey physically draws a synthetic mark, compares native canvas pixels, undoes and redoes, erases, adds an actual layer, saves the real document, then reopens the saved attachment. The category journey covers all 21 category entries and a real action within each, search, favorites, recently used brush and actual canvas marks. The export journey must use the actual renderer's output, native destination picker, and a truthful completion signal; Android also decodes the synthetic exported PNG.

No screenshot or runtime result is claimed merely because these tests compile. Native emulator/simulator evidence must be captured after the exact application and tests build. Physical Pencil response, low-end performance, exact visual parity, device-specific picker behavior, and rendering across all imported file variants require appropriate native-device evidence. The original blank canvas reference must not be filled with sample art to simulate success.
