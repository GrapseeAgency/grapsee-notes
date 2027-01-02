# Grapsee Paper • Engineering handover

Use the private `Grapsee-Paper-20277-Designs.zip` archive. Run the commands from its extracted root. The package matches GrapseeAgency/grapsee-notes at commit `323ac8b911b3a0d8c720adf09e58f6c93f97e8a9`. This one archive contains all 20,277 scalable drawings in losslessly packed form, individual WebP picker images, offline tools, source, instructions and verification records. The app’s existing release pipeline also pins 2.99 GB of separate native binaries in the owner’s private Library. Those exact binaries are external to this ZIP. Their identifiers and a tested staging utility are included. Keep the extracted package outside the repository. Never commit assets, paths from a private machine or user data to a public branch. Use a clean checkout or worktree. Keep all existing user selections and the current default theme.

## Start here

Open **Browse.html** locally to search by title, category or ID. Select a thumbnail to inspect the picker image or open that tool. For full-size work use the SVG export below. No connection or account is required to use this design archive.

Use a macOS or Linux build machine with Python 3.11 or later. Set REPO to the absolute path to your existing Notes checkout. Run from the extracted handover directory. Node 20 or newer runs the activity tests.

```sh
export REPO="/absolute/path/to/grapsee-notes"
export PAPER_ROOT="$PWD"
python3 Agent/check.py --offline
python3 Tests/run.py
python3 Agent/export.py svg ../Sample --key covers:cv-0001
```

If the repository has moved on, keep the newer code and compare the two pinned plans before continuing. An unexpected digest, missing file, failed source audit or conflicting ID means stop that build and restore the exact artefact. Never relax the app’s verification, regenerate trust lists from untrusted files or erase user data. To verify all 20,277 SVG reconstructions in memory without writing 9.63 GB, run `python3 Agent/drawings.py --jobs 4`.

## Before a full native build

1. If the exact four-group input already exists, set PAPER_ROOT to the extracted handover root and copy the four group directories into Native, preserving filenames. The trusted plan is included. Skip directly to the repository check in step 3.
2. Otherwise an agent with access to the owner's private Library should materialise the 118 records in **Agent/private-sources.json** into a private input folder separate from this ZIP. Use the exact library_file_id values, in batches of up to 20 through the authorised Library connector. Preserve the returned names. No public hosting or guest credentials are required. This is 117 direct files and one ZIP with 15 named members. The staging script also accepts all 132 actual pack files together in a folder. Supply the folder using the first command below.
3. Run the checks against the checkout before making a release. The staging script checks every wire and artwork digest. Keep any failed input for diagnosis, never substitute a thumbnail into a trusted pack. If the agent has no Library access, the SVGs, WebPs and interactive tools remain independently usable, but a release matching the current native manifest requires an authorised copy of these pack files.

```sh
python3 Agent/stage.py /absolute/path/to/private-inputs
python3 Agent/check.py --repo "$REPO"
```

The ZIP includes the verification of those 132 source packs performed at handover time. The scripts do not attempt to authenticate on the agent’s behalf.

## What belongs in the app

| Resource | Count | Placement |
|---|---:|---|
| Original notebook and landscape covers | 2,044 | Create and edit note, cover picker, notebook and recent-note previews |
| Folders | 2,704 | Folder creation, editing, library and details |
| Stickers | 9,167 | Sticker picker and placed note artwork |
| Kittens | 2,254 | Mascot and sticker choices |
| Illustrations | 250 | Inline illustration choices |
| Bookmarks | 99 | Bookmark decorations |
| Stamps | 125 | Stamp decorations |
| Writing papers | 50 | Editor surfaces |
| Data-bound or user-configured widget styles | 3,565 | In-app Draft Desk |
| Interactive tools | 19 | Separate local tools, outlined below |

The total is **20,277** records from 13,000 earlier designs and 7,277 later records. Of these, 20,258 have direct native pack IDs. Nineteen tools have working local web source and a visual reference. They require app routes. The native plan also retains 593 earlier sheet crops, making 20,851 native IDs. Some have both folder and sticker roles. Never add role counts together. Do not count crops, previews, SVGs or colour variants as extra designs. Earlier compositions share motifs.

## Android

From the extracted root, check and stage the four install-time asset modules. This step uses the app's own verifier and keeps existing stages intact.

```sh
python3 Agent/check.py --repo "$REPO" --stage-android
cd "$REPO/android"
python3 tools/integrated-artwork-delivery.py --verify-stage
./gradlew :app:testDebugUnitTest :app:bundleRelease
```

If a partial old stage exists, inspect it and use a fresh worktree. Do not copy the ZIP into res/drawable. Keep the four group directories and filenames unchanged. Use the project's release signing setup, test the complete AAB with its install-time splits and verify they are installed before opening a picker. A base APK cannot demonstrate the complete distribution.

## iPhone

Use the existing GrapseeNotes project in the checkout and the app target’s complete artwork phase. It expects its matching descriptive metadata under PaperAssets. Use the following paths, expanding PAPER_ROOT on the build machine.

```sh
cd "$REPO"
python3 tools/stage-paper-complete-artwork.py --source "$PAPER_ROOT/Native"
xcodebuild -list -project ios/GrapseeNotes.xcodeproj
```

Use the actual app scheme and signing configuration. Set `GRAPSEE_COMPLETE_CATALOG_SOURCE` to the absolute extracted Native directory and `GRAPSEE_REQUIRE_COMPLETE_ARTWORK=YES` in the archive build. Copy the packs once through the existing phase before signing. Check its 3.95 GB pre-signing size guard, signed and thinned sizes and device installation. Never add Vector, Engineering, the ZIP, or the sample tool screenshots to Copy Bundle Resources. Reference contains the exact scripts and guides used for these checks. The active repository is authoritative.

## Catalogue and presentation

- Once staged, Native contains 55 .gpaperpack files, 60 .gpaperhq originals and 17 .gpaperstyles files. Their combined payload is 2,987,576,036 bytes. Preserve all 132. Raster payloads are PNG or WebP. A cover’s original supersedes its lower-resolution compatibility copy.
- Catalogue.json maps each record to its persistent key, source identifier, category and SVG. The native field contains the pack path, byte offset, length, content type, dimensions, roles and digests. Earlier-crops.json is a separate compatibility ledger. Lookup.csv is for people. Use the native store’s verified headers at runtime. The ledger is for import, QA and reconciliation.
- Keep the key through search, selection, undo, save, relaunch, sync and export. Never persist a table position. Group by the fine categories above, and respect each native record’s supported roles. Reuse existing stores and pickers. Do not duplicate the 82 starter items. Keep current notes, drafts, imported packs, custom files and already embedded copies intact.
- Decode thumbnails lazily for each view size. Load the full asset when selected or exported. Keep alpha for cut-outs, preserve intended cream borders and complete paper designs. Use aspect fit for die-cuts and widgets. For full-bleed covers preserve the original aspect and store a reversible crop. Keep text, ribbons and controls separate. Never tint the art in dark mode. Account changes must invalidate caches containing user content.
- Use vector sources for scalable edits and exports after review. They are generated paths, including traced illustrations. Tracing cannot recover lost detail. Some fine gradients or textures can differ. Use the verified native masters for faithful display and compare selected artwork at export resolution. There is no blanket 4K claim. Unique file hashes do not prove every illustration is visually different.

## Tools and widgets

Open Tools/Review.html locally. Tools/Offline already contains the self-contained versions and their registry. Each entry runs its own HTML/JS implementation. These are additional in-app tools, distinct from the 3,565 native visual styles. A picture of a tool must never act as its interactive component.

```sh
cd "$PAPER_ROOT"
python3 Agent/export.py tools ../GrapseeTools
```

This writes 19 self-contained pages and index.json in a fresh directory. For an in-app web implementation add those files as Android assets and iOS folder resources. Register an entry per key under the in-app tools list. Keep these outside the four signed artwork groups. Resolve an allowlisted filename only after checking its digest. Use an isolated local WebView or WKWebView for bundled content. Restrict navigation and network access to the local bundle. Disable arbitrary file access and remote scripts. Do not expose credential, token or unrestricted native bridges. Support file selection for Attachment Budget and save/share actions only through user-initiated native pickers. Verify locale, keyboard, focus, back, safe areas and exports. For a native implementation, port each tool's state transitions and use the local page as the behavioural reference.

Bind state to the active account, tool key and instance. The standalone pages may use browser storage or in-memory state. Before production, isolate that storage by account and instance or replace it with an account-scoped adapter. Destroy the previous session on account changes. Persist user edits securely and support cancellation. Re-test with two accounts. Opening a local demo is not a test of the app route.

For the native style picker use the purpose and frame fields in the verified pack. Supply actual note, folder, calendar, task, timer, reading, habit, journal and user-entered values as appropriate. Update on relevant local events, midnight, time-zone changes and foregrounding. Keep empty states honest. Respect note locks and deletion. Use Engineering/widget-data.mjs for the 14 legacy model examples and the edition-specific contracts and tests for the authored styles. Never insert demonstration content into actual notes. The in-app Desk does not install Android launcher widgets or iOS WidgetKit extensions.

## Individual files and verification

SVG export uses the Python standard library. The images command extracts the higher-resolution native PNG and WebP files only after staging. Picker contains ready-to-use lightweight thumbnails. Use a fresh output directory for every export. The full set of vectors needs about 9.63 GB of free space and is unnecessary for native staging.

```sh
cd "$PAPER_ROOT"
python3 Agent/export.py images ../OneCover --key covers:cv-0001
python3 Agent/export.py images ../AllNativeDesignImages
python3 Agent/export.py svg ../FolderVectors --category Folders
python3 Agent/export.py svg ../AllDesignVectors
```

Drawings contains 22 XZ blocks of vector data. The exporter expands delta-encoded SVG paths and shared symbols into independent SVGs. It performs no tracing, sampling or artwork generation during export. Use the exporter instead of displaying an internal path fragment. The exporter checks every requested digest. Engineering contains source and historical notes for individual editions. Some historical paths refer to the original authoring folders. Use the unified catalogue and this guide for deployment. Tests contains the specific checks performed on this handover. No signed native build or device installation is certified here.

Before release, test both platforms offline after a fresh full install and after an upgrade. Check the first and last key of each pack, rendering on ivory and midnight, edge transparency, handwriting legibility, search, scrolling, selection, save and restore, deletion, export, activity updates and account isolation. Exercise all 19 tools. Confirm a damaged asset is refused without losing saved work. Record build revision, device, counts, failures, screenshots and install size separately.
