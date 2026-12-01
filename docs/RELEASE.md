# Release inputs

Fleet release procedure governs promotion. This page maps the Quake II inputs.

## Package and verify
`scripts/make-dmg.sh` packages on a Tiger G4. Packaging constraints and the one-byte G3 corruption story are in `docs/adr/0005-cross-compile-on-lion-package-the-dmg-on-tiger.md`.
Build verification is in `docs/adr/0006-never-trust-exit-zero-verify-the-bytes-that-ship.md`; smoke coverage in `docs/BENCH.md`.

## Evidence and state
`docs/STATUS.md` points to release state; `benchmarks/releases/` holds release evidence. Older releases: `docs/archive/RELEASE-HISTORY.md`. `docs/JOBS.md` describes release fan-out, which requires a DMG already in `dist/`.

## Notarisation and release gates
The Developer ID flow is in old-mac-build-host `docs/notarization.md`. In short: PlayBook signs on Matt's Mac (Developer ID, hardened runtime, timestamp); no certificates live on build hosts or VMs. A ppc-only Mach-O inside a bundle fails notarisation (fuse a stub Intel slice or ship it outside the bundle). i386/x86_64 slices must link against a 10.9 or later SDK with an honest SDK record (never vtool-edit the sdk field); arm64 needs an 11.0 or later SDK and a signature; dylib compatibility versions must not exceed what the slice's minimum OS ships. Ad-hoc builds are not notarisable and ship as Classic-Mac DMGs (they keep `Fix Launch Problems.command`).

`scripts/make-dmg.sh` gates every image it builds: `hdiutil create -format UDZO -fs HFS+ -layout SPUD` (Apple Partition Map, never APFS or GPT), then `scripts/check-controls.sh` against `controls.tsv` (a failure removes the DMG), then `scripts/notary-precheck.sh`, whose full output is saved as `dist/<dmg-basename>.notary-precheck.txt`. Attach that file to the draft release (`gh release upload`). On a FAIL the ad-hoc draft is still fine, but its body must say "not notarisable as is: notary-precheck FAIL, see attached", and it must never be handed to PlayBook. The precheck needs 7z: `make-dmg.sh` runs it in `oldmac-tools:local` when 7z is absent.
