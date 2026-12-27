# Optional offline VP8 WebM encoder
- Source: official WebM Project libvpx v1.17.0, commit 6df3ec34557879fff673706f4a1d9fbd0f3a6f0e, tree f83d33a1ba18b3a203e43596b5223042b62417a3.
- Release https://chromium.googlesource.com/webm/libvpx/+/refs/tags/v1.17.0
- Upstream BSD-style license and additional patent grant are preserved verbatim in LICENSE.libvpx and PATENTS.libvpx. LICENSE SHA-256 8267348d5af1262c11d1a08de2f5afc77457755f1ac658627dd9acf71011d615; PATENTS SHA-256 cc3273e0694ea5896145e0677699b53471b03ea43021ddc50e7923fbb9f5023c.
- Container specification https://www.webmproject.org/code/specs/container/
- Actual VP8 video from caller-provided ARGB pixels, bounded up to 2048 even dimensions, 7200 contiguous samples, explicit millisecond timestamps and durations, 128 MiB output; real EBML block groups and seek cues. No audio, no network, opaque matte for alpha.
- Linux C-only encoder library (also includes VP8 decoder) built at 846,288 bytes; iPhone size not measured. Independent FFmpeg decode: actual 64×48 red/green/blue animation, PTS 0/40/110 ms, frame durations 40/70/50 ms, 160 ms total; codec and pixels verified. Apple SDK performance is not verified.
- Apple developer setup: obtain the clean pinned official libvpx checkout, run build-xcframework.sh with the local source, link the generated static GrapseeWebM.xcframework to the iOS app. Without an actual linked module the app does not offer WebM. Neither source nor model are downloaded or executed at runtime. Apple SDK build/link/run remains a separate verification.

- Additional actual independent FFmpeg read-back at 1024×640: two asymmetric opaque red/green objects over matte; VP8 packets start at 0/100ms and last 100/180ms, container duration 280ms, decoded interior RGB (223,30,32) and (33,221,35). SHA-256 1675c80e9321972124186c422b2593ac8e31be5ad2e11599232014180b79be9a. The 2560×1600 request is rejected before creating a file. Reproducible host test `test_host_asymmetric.c`.
