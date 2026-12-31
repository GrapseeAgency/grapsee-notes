# Grapsee Paper asset transfer and engineering handover

**Status: Transfer preparation only.** The 21 large binary archive parts are **not yet present in this GitHub repository**. The connected GitHub connector can write UTF-8 source files, but it does not support uploading local binary release attachments. Do not advertise this directory as a completed 1.65 GB asset delivery.

## Files expected

`Grapsee-Paper.part-00` through `Grapsee-Paper.part-20`, plus `Grapsee-Paper-Reassemble.py` and `Grapsee-Paper-SHA256.txt`. All parts are contiguous segments of one original `Grapsee-Paper-Master-Asset-Pack.zip` and **must not** be individually extracted. Each part 00–19 is 80 MiB; part 20 is smaller. Put every part and the two support files in the same directory; run `python3 Grapsee-Paper-Reassemble.py`. The script recreates the master ZIP, checks SHA-256, and tests the archive. Expected master SHA-256:

`9854e83bc29fefce68fa6fed127b69cc3d09d7e79c96a29ed9df31965601aacb`

**Preferred distribution:** Create a single GitHub Release and attach all 21 binary parts plus support files there rather than committing 1.65 GB to `main`. Each part is below GitHub's 2 GiB per-release-asset limit. Avoid putting large archives into the Git history.

## Asset import instructions for Android and iOS

1. After verifying and extracting the master ZIP, inspect `START-HERE.md`, `RECOVERY-ADDENDUM.md`, `MASTER-INVENTORY.json` and the per-collection source catalogues before integrating. Preserve nested `Collections/*.zip` archives and extract each to a separate stable folder. The source pack contains categorical archives for folders, kittens, landscape covers, notebook covers, stickers and widgets, alongside numbered collections and engineering material.
2. Important discrepancy: `RECOVERY-ADDENDUM.md` says collection 08 was excluded as rejected, yet the current outer ZIP lists `Collections/Grapsee-Paper-08.zip`. Treat this as an unresolved QA exception; do not import collection 08 before verifying its approval and contents.
3. Index only accepted and decoded assets. Record source archive, stable ID with archive namespace, category, title, tags, file path, size, pixel dimensions, MIME, SHA-256, transparency, rights and review status. Keep a separate audit count for exact duplicates and near-duplicates. The historical 13,000 figure and later batch counts are not a verified number of unique designs.
4. Stickers and kittens: transparent previews, aspect-preserving placement, editor scaling/rotation, layer ordering, undo, save and offline reopening. Folder art: maintain legible labels and tap targets. Covers and banners: full-resolution storage with selectable crop and light/dark legibility. Do not place interactive controls as raster artwork.
5. HTML widgets are prototypes, not Android or iOS integrations. For Android, port functional logic into Compose and, for home widgets, Glance/AppWidget; for iOS, use SwiftUI and WidgetKit. Wire actual note, task, diary and reader data; persist state; implement deletion, empty states, locale/date rollovers, accessible controls and offline operation. Respect OS refresh limits.
6. Ship optional asset packs instead of inflating the application install size. Add resumable downloads, checksum validation, atomic installs, local caching and safe eviction. Keep the existing Grapsee Paper themes and notes intact.
7. Test real Android and iOS builds, artwork transparency and cropping, memory usage, accessibility, imports/exports, offline use, catalogue references and widget refresh before claiming release readiness.

## Upload the binary files to a GitHub Release

On a computer where the 21 parts are already saved and GitHub CLI is signed in, run:

```bash
gh release create grapsee-paper-assets-2027 --repo GrapseeAgency/grapsee-notes --title "Grapsee Paper source asset archives" --notes "Raw source packs; requires native integration and QA." --draft
gh release upload grapsee-paper-assets-2027 --repo GrapseeAgency/grapsee-notes Grapsee-Paper.part-* Grapsee-Paper-Reassemble.py Grapsee-Paper-SHA256.txt
gh release edit grapsee-paper-assets-2027 --repo GrapseeAgency/grapsee-notes --draft=false
```

Verify the release shows **all 23 attachments** and check the download SHA-256 before using it. The Release should not be marked published until all assets are uploaded.
