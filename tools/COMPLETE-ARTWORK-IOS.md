# Complete built-in artwork (iPhone)

The signed app consumes the 132 original first-party artwork wire files
from its own read-only `PaperAssets/CompleteCatalog` resource directory.
No user import, downloading or background unpacking is required.

The build input comes from the verified company source staging area, not
from the network or from app users. Place the exact manifest (SHA-256
`942813f45e77a7038e222426464179927782588cee59ab22367af9bafdfc30e5`)
alongside its four source group directories and their original filenames,
as specified by `integrated-default-artwork-manifest-v1.json`.

The developer-side preflight is:

```sh
python3 tools/stage-paper-complete-artwork.py --source /path/to/staged-art
```

For the normal application build, set Xcode build variable
`GRAPSEE_COMPLETE_CATALOG_SOURCE=/path/to/staged-art`. A Release, Archive,
or deliberately full Debug build (`GRAPSEE_REQUIRE_COMPLETE_ARTWORK=YES`)
fails if the path is missing or any expected source identity, manifest,
wire SHA, leaf SHA, source role ledger or byte budget is invalid.
A source-only Debug smoke build is explicitly partial and cannot be used
as the complete artwork delivery.

The build phase embeds the exact 2,987,576,036 artwork wire bytes and
manifest before signing; no user data directory is involved. It checks
actual pre-signing app-bundle file bytes against a conservative 3.95 GB
budget. The actual signed universal/thinned distribution size and Apple
delivery eligibility must be measured before distribution.

The offline app registers actual pinned wire headers once per owning store,
and only reads selected image bytes at exact offsets with an actual leaf
digest. Original covers are preserved, writing paper and selected sticker
content follow the existing note-owned portable storage path, and the live
Desk uses the genuine existing purpose/data bindings. Old manually installed
collections remain secondary Settings management; the built-in library
doesn't require or expose an import step in normal pickers.
