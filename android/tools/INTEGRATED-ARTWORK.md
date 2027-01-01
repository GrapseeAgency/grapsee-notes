# Complete Grapsee Paper artwork delivery

The base app remains usable offline with the signed starter resources. The
complete distribution is four install-time Android asset-pack modules. All
legitimate first-party artwork is available directly inside its normal picker,
without managing downloads or importing files. Only metadata backed by an actual
installed, pinned package header enters the picker, and each selected image is
checked again before it is embedded in a note.

The full distribution is **not one universal APK** and is not to be published
from a source-only build. Prepare from a private directory containing the four
pinned group folders (not a public URL):

```sh
python3 tools/integrated-artwork-delivery.py --audit-source /path/to/staged-art
python3 tools/integrated-artwork-delivery.py --prepare-stage /path/to/staged-art
python3 tools/integrated-artwork-delivery.py --verify-stage
./gradlew :app:bundleRelease
```

The ordinary release bundle automatically adds the four install-time modules and re-verifies the complete payload
before bundling. Standard release APK/partial release targets fail closed; the explicitly disposable native-evidence build remains separately scoped. Their exact group sizes are below 800 MB apiece, totalling
2,987,576,036 payload bytes (before signing/packaging). The plan substitutes all
2,044 preserved full-resolution cover originals for the superseded 2,010
lower-resolution cover entries; no ID is discarded. Existing manually imported
collections and embedded user note artwork remain intact for migration.

A real signed store/split release and device verification are separate. Do not
claim full availability for a basic source build or for an incomplete install.
The app exposes only available and verified artwork, with an honest unavailable
status if a required built-in source is missing. No package host is assumed.
