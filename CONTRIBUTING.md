# Contributing to `lorebin`

This guide explains how to build `lorebin` from source, run the tests and publish a release. To try Lorebin in your own project, start with the [README quick start](README.md#quick-start) or the [documentation](https://lorebin.io/docs/).

## Build `lorebin` from source

Use the Zig toolchain listed under `.minimum_zig_version` in [the build manifest](build.zig.zon). On the first build, Zig downloads the SQLite source pinned in that file and compiles it into `lorebin` with FTS5 full-text search enabled. You can build and run `lorebin` without installing SQLite.

On Linux and macOS, run these commands from the `lorebin` repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin --version
```

On Windows x64, run these commands in PowerShell with Git and Zig on your `PATH`.

```powershell
git clone https://github.com/anoopkcn/lorebin.git
Set-Location lorebin
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
$env:Path = "$PWD\zig-out\bin;$env:Path"
lorebin --version
```

For future sessions, copy `lorebin` or `lorebin.exe` from `zig-out/bin/` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

The [CI workflow](https://github.com/anoopkcn/lorebin/actions/workflows/ci.yml) runs only on tag pushes. To try a tagged Windows build without Zig, sign in to GitHub, open the successful run for that tag and download `lorebin-x86_64-windows` under **Artifacts**. Extract the ZIP and run `lorebin.exe --version`. The release checksums apply only to the files on the corresponding release page.

## Use the Zig library

The package exports the `lorebin` module from [src/lorebin.zig](src/lorebin.zig). Once the package is in your `build.zig.zon`, add the module to the target that uses it.

```zig
const dep = b.dependency("lorebin", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("lorebin", dep.module("lorebin"));
```

For a standalone checkout, call `Project.open` with an arena allocator, then call `Queue.open` with the project, an optional registry and a trusted principal. Set the principal's role explicitly when acting for another user. It defaults to the local owner. A joined checkout needs its host to authorize access and handle commands.

Use `queue.query` to read and `queue.submit` to make a change. Reuse the same request ID when retrying the same command as the same actor. Close the queue promptly because it holds the project state lock. Close the project before freeing the arena, which owns the reply data. [The library tests](tests/library.zig) show how to retry a claim across sessions.

## Find the code for a change

- [The model](src/model) parses and renders Markdown records. A record revision covers the entire file. A content revision lets a check stay valid across a timeline-only change.
- [The decision functions](src/engine) take facts as inputs. Change task eligibility here so that lists, overviews and claims agree. Keep rule resolution independent of [search ranking](src/search) so a display limit cannot hide a conflict.
- [The queue](src/Queue.zig) handles typed queries and commands from the [CLI](src/interfaces/cli) and the [host](src/interfaces/http). Keep compatibility with existing JSON requests and retry receipts in [the protocol adapter](src/protocol).
- [The writer](src/storage/Writer.zig) checks claims, records pending writes and completes them on disk. Keep leases, receipts and pending writes in `.lorebin/state`. Only rebuildable indexes belong in `.lorebin/cache`.

## Run the tests

On Linux and macOS, run the full suite from the `lorebin` repository. It uses Git, a POSIX shell, `realpath` and `jq`.

```sh
zig build test
```

To run one shell test from `tests/`, build Lorebin and pass its path to the script. For example, run `sh tests/rules.sh zig-out/bin/lorebin`.

The [benchmark](benchmark/README.md) compares Lorebin with other ways to search project notes. Run its tests with `node --test benchmark/offline/*.test.cjs`, using Node.js 24 or later.

On Windows x64, run the CI smoke test from Git Bash. It checks record updates, search, concurrent writes, file paths and project skill installation in a temporary directory.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
bash tests/smoke.sh zig-out/bin/lorebin.exe
```

## Package a release

Set the candidate version in `build.zig.zon`. On Linux or macOS, run these checks from the repository root with `tar`, `zip`, `unzip` and `shasum` on your `PATH`.

```sh
zig build test
zig build release
(cd zig-out/releases && shasum -a 256 *.tar.gz *.zip > SHA256SUMS)
version=$(sed -n 's/^ *\.version = "\([^"]*\)",$/\1/p' build.zig.zon)
sh tests/release.sh "v$version"
```

The [package test](tests/release.sh) checks five archives in `zig-out/releases/`. Linux and macOS each get `x86_64` and `aarch64` tarballs. Windows x64 gets `lorebin-x86_64-windows.zip`. Each archive must contain only the executable and the license. The Linux binaries link statically against musl.

The test serves the local archives to the installer through a temporary replacement for `curl`. It checks the installed version, runs the smoke test, compares the embedded guides with their sources, upgrades the guide from the previous release tag and verifies that a corrupt download leaves the previous binary intact. Only the package for the host platform runs.

When you change `skills/lorebin/SKILL.md`, add the SHA-256 checksum of the last released guide to `previous_sha256` in `src/interfaces/cli/skill.zig` if it is missing. Setup replaces an installed guide only when it recognizes the old copy. The package test needs the earlier release tags in your clone and prints the missing checksum if the upgrade fails.

To check a candidate without publishing, run the [Release workflow](.github/workflows/release.yml) manually on its branch. The build job tests the Linux x86-64 package. The other [hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) test Linux ARM64, both macOS packages and Windows x64. Review the results for each platform before tagging.

Publishing requires a separate tag push. The tag must match the committed version prefixed with `v`. After the package checks pass, the tag workflow verifies the checksums again and publishes the five archives and `SHA256SUMS` on GitHub Releases.

## Edit the website

The website and documentation at [lorebin.io](https://lorebin.io) are the static files in `website/`. The [Pages workflow](.github/workflows/static.yml) publishes them on every push to `main`. The documentation in `website/docs/index.html` is written by hand for people who use Lorebin. It follows one example from start to finish. Detailed syntax belongs in `lorebin --help`, and guidance for coding agents belongs in `skills/lorebin/SKILL.md`.

The site has a light and a dark theme. Colors in `website/style.css` are `light-dark()` pairs.

Before you edit, run `lorebin recall --type rule --file PATH` to see the project rules for a file.
