# Grapsee Paper binary transfer audit

Repository: `GrapseeAgency/grapsee-notes` (public; `main`)

**Binary upload status: 0/21 transferred to GitHub.** The 21 archive parts exist in ChatGPT's temporary working environment but this GitHub connector only supports source-text writes and Git object operations, not local file-to-GitHub-Release uploads. The presence of this document does **not** mean that the image files are downloadable from GitHub.

## Verified source set

- 21 files: `Grapsee-Paper.part-00` through `Grapsee-Paper.part-20`
- Parts 00 through 19: 83,886,080 bytes each; part 20: 63,446,238 bytes
- Combined bytes: **1,741,167,838**
- Combined SHA-256: `9854e83bc29fefce68fa6fed127b69cc3d09d7e79c96a29ed9df31965601aacb`
- Combined checksum matches `Grapsee-Paper-SHA256.txt`.
- After reconstruction, outer ZIP contains 36 entries, including 26 nested `Collections/` archives, 7 `Progress/` entries, `START-HERE.md`, `RECOVERY-ADDENDUM.md`, and `MASTER-INVENTORY.json`.

## Archive organisation

`Collections/` contains:
- Grapsee-Folders.zip
- Grapsee-Kittens.zip
- Grapsee-Landscape-Covers.zip
- Grapsee-Notebook-Covers.zip
- Grapsee-Stickers.zip
- Grapsee-Widgets.zip
- Grapsee-Paper-Engineering.zip
- Grapsee-Paper-Handover.zip
- Grapsee-Paper-02.zip through Grapsee-Paper-19.zip, including 08.

**QA exceptions:** Collection 08 is physically present in the ZIP but marked *rejected* in `START-HERE.md` and `RECOVERY-ADDENDUM.md`. Quarantine it until explicitly approved. The `MASTER-INVENTORY.json` marks Collections 11–16 as missing, but those six archives are present in the outer ZIP; its statuses are stale. Do not infer unique asset totals from image file counts or variant files. Native integration is not certified by this archive.

## Required publish path

Use a GitHub Release (not repository Git history) for the 21 large binary attachments. Include `Grapsee-Paper-Reassemble.py` and `Grapsee-Paper-SHA256.txt`. Verify every release asset, reconstruct with the Python script, verify SHA-256 and ZIP structure, then publish the release. See [README](README.md).

**Do not tell anyone the asset delivery is complete until the GitHub Release contains all 21 files and download verification succeeds.**
