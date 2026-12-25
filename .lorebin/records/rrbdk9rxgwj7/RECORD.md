# Package Lorebin and automate GitHub releases

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T04:19:01.637Z
- FILES: .github/workflows/release.yml, .github/workflows/ci.yml, build.zig, install.sh, tests/release.sh, README.md
- ACTION: {"id":"rrbdk9rxgwj7","action":"create","statement":"6ce9972763463df70420d8c5478a7041eb78e4995941b11beae0abeb346a45f1","created":{"at":"2026-12-12T04:19:01.637Z"},"data":{}}
- ACTION: {"id":"import-rrbdk9rxgwj7","action":"close","statement":"6ce9972763463df70420d8c5478a7041eb78e4995941b11beae0abeb346a45f1","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

Hay uses a tag push to publish four archives and a checksum file. Lorebin's local tag `v0.1.0` points to `c73b2bd`, which predates the workflow. The tag was absent from GitHub when checked.

## Resolution

The release build shares the CLI's SQLite and version settings. It produces stripped ReleaseSafe binaries for Linux and macOS on x86_64 and aarch64. The installer checks the archive's SHA-256 digest and runs the new binary before replacing an existing copy. CI runs the unit and CLI tests on Linux and macOS.

## Verification

On Apple Silicon with Zig 0.17.1, `zig build`, `zig build test` and `zig build test -Doptimize=ReleaseSafe` passed. The CLI suite also passed against the packaged macOS aarch64 binary. I checked the other three binaries with `file` and confirmed static linkage on both Linux targets. I did not run those three binaries.

Run these commands from the repository root to check the packages and installer without publishing anything.

```sh
zig build release
(cd zig-out/releases && shasum -a 256 *.tar.gz > SHA256SUMS)
sh tests/release.sh v0.1.0
```

All four archives passed checksum verification. The installer test passed with both `sha256sum` and `shasum`. A corrupt download left the previous copy intact. Both workflows parsed as YAML. The release guard accepted `v0.1.0` and rejected `v0.1.1` and `v0.1.0-rc.1`. I did not run GitHub Actions or publish a release.
