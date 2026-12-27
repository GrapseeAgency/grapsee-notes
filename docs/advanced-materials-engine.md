# Editable artist materials

These tools operate on local artwork. A photo used as a brush mask, a saved sticker and a full drawing are different assets with different limits.

## Reusable stickers

Capture takes 1–256 **selected objects on one layer**, not a screenshot of the canvas. The version-1 `.gsticker` file contains only the selection, its source paper dimensions, a name and IDs; the source note title, unselected objects, other layers, timelines and editor settings are not included. Its size limit is 4 MiB. Pasted objects retain their original order, pressure, times, Bezier controls, styles, image data and text. The insertion allocates fresh IDs, remaps internal text/path references, preserves brush pattern seeds, selects the pasted group and records one Undo. The source stays editable. Missing linked paths, layer compositing dependencies and post-selection erases are rejected rather than silently baked or dropped.

The default placement centers the selection on the destination. It keeps the **same paper-pixel scale** unless it must shrink to fit within 90% of either destination dimension. The source rectangle is never stretched to fit a different canvas aspect ratio. For an editable transform, the normalized coordinate map is diagonal-scale plus translation; an existing affine is conjugated by that map. Invalid placement or a locked/hidden/alpha-locked destination does not edit the drawing. This format is not an interchange format for whole pages, arbitrary multi-layer clips or animations.

## Sampled brush shape and texture

A brush source is a bounded one-channel coverage image. Both the brush preset and the stroke carry the source; modifying the active preset must not change previous marks. The native brush cache includes the source, and the same tip generator is used for preview, drawing and export. No file permission, source photograph or URI is retained by the brush settings. Paper color and foreground paint color are not part of the mask.

* **Alpha** uses the decoded source alpha. **Ink** uses alpha times inverse intensity, with intensity weights 54/256 red, 183/256 green and 19/256 blue. Black on white gives opaque marks on transparent paper. White or transparent-only images in Ink mode are rejected.
* Capture accepts at most 4096 pixels per side and 4,194,304 pixels total. It area-averages partial source pixels to a maximum of 96 pixels on the longest side, retaining the aspect ratio. Coverage bytes are stored row-major as canonical Base64 in a `{width,height,alpha}` object. A preset references it as `tipSource` or `textureSource`; absent fields preserve legacy behavior.
* Shape sampling uses transparent border conditions and centered aspect fit. Texture sampling uses periodic bilinear filtering across the tile seam. Flips, size, hardness, spacing, tilt, pressure and the existing stroke dynamics still affect the output. Textures are dab-local, not a paper-space displacement map. A brush capture does not create a full-resolution texture or a simulated wet-fluid solver.

## Non-destructive manga screening

The `manga-screentone` effect is an entry in the existing ordered layer effect stack. Parameters are dot/line/cross pattern, period in source-paper pixels (2–96), angle (−180–180 degrees), ink and paper colors, amount and preservation of original dark ink. It does not replace underlying paths, photographs or strokes.

Pattern thresholds are ranked by area rather than a raw dot radius: dot ranks use a disk CDF corrected when the disk touches a unit cell edge, line ranks use distance from the band center and cross ranks use the union of orthogonal bands. Four samples per pixel soften boundaries. A sub-pixel screen fades toward its area-average density instead of aliasing in a reduced preview. Transparent samples are unchanged. Ink preservation leaves dark lines intact and ramps the effect in for midtones.

Material and standard effect work allows a 2560×1600 paper while holding the pre-existing 4,194,304 working-pixel budget and 4096 side cap. Learned denoise continues to require at most 2048 on each side. This does not lift unrelated limits for PSD, animation encoders, raster masks or external imports.
