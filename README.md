# Static FFmpeg build environment

A reproducible, self-contained environment that builds **FFmpeg** (`ffmpeg`,
`ffprobe`) plus every third-party library it uses, all from source, into an
isolated prefix, and links them statically:

- **Linux:** a **fully statically linked** executable.
- **macOS (Apple silicon):** all third-party libraries are linked statically;
  the only dynamic dependencies are libraries and frameworks that are part of
  macOS (macOS has no static C library). See [macOS](#macos).

```bash
./build.sh            # download, build everything, verify  →  dist/bin/ffmpeg
```

- Every library linked into FFmpeg is built from a pinned, checksum-verified
  source. No `-dev` packages and no Homebrew packages are used.
- The build tools that affect the result (meson, ninja, pkgconf, autotools,
  gperf, and nasm on x86) are also built from pinned sources. The build needs no
  root privileges and doesn't depend on the host's tool versions.
- `scripts/verify.sh` proves the result:
  - the binaries have no dynamic dependencies (macOS: none outside macOS itself),
  - every requested configure flag is present,
  - every requested library is registered and works,
  - no host library ended up on the link line.
- A GitHub Actions workflow builds the macOS version and publishes it (see
  [GitHub Actions](#github-actions)).

Tested on Debian 13 (trixie), aarch64, GCC 14.2, CMake 3.31: a clean build takes
about 6–7 minutes with 10 jobs. The x86-specific path (building nasm and
assembling the x86 SIMD code) is implemented but wasn't run in that environment.
The macOS path targets the GitHub `macos-26` runner (macOS 26, Apple silicon,
Xcode 26.6).

---

## Contents

1. [Prerequisites](#prerequisites)
2. [Usage](#usage)
3. [Directory layout](#directory-layout)
4. [Configuration](#configuration)
5. [Updating versions and adding packages](#updating-versions-and-adding-packages)
6. [Dependency graph](#dependency-graph)
7. [FFmpeg flags](#ffmpeg-flags)
8. [How isolation and static linking are enforced](#how-isolation-and-static-linking-are-enforced)
9. [Per-library build decisions](#per-library-build-decisions)
10. [macOS](#macos)
11. [GitHub Actions](#github-actions)
12. [Limitations](#limitations)
13. [Verification](#verification)
14. [Troubleshooting](#troubleshooting)
15. [Porting to other distributions and architectures](#porting-to-other-distributions-and-architectures)

---

## Prerequisites

### Linux

Debian with `build-essential`, CMake and Git, plus a handful of standard
utilities that are present on almost every Debian installation:

```bash
sudo apt-get install build-essential cmake git \
    curl ca-certificates python3 perl xz-utils bzip2 file
```

| Tool | Used for |
|---|---|
| `gcc`, `g++`, `make`, binutils (`build-essential`) | compiling; `readelf` for verification |
| `cmake` (tested with 3.31) | CMake-based libraries |
| `git` | the x264 checkout |
| `curl`, `ca-certificates` | downloads |
| `python3` (>= 3.10) | meson, ninja bootstrap, fontconfig/harfbuzz build scripts |
| `perl` | autotools, libaom, FFmpeg documentation |
| `xz-utils`, `bzip2` | unpacking archives |
| `file` | verification |

`build.sh` checks for these at startup and stops with a clear message if any are
missing.

The following tools are **not** required on the host, because they are built
from pinned sources into `work/tools`: meson, ninja, pkg-config (pkgconf),
autoconf, automake, libtool, m4, gperf, and nasm (x86 only). The output then
doesn't depend on whichever versions a distribution ships. Using the distribution's
packages instead would also work. Pinned copies were chosen for reproducibility.

### macOS

macOS 26 on Apple silicon with the Xcode Command Line Tools (or Xcode), CMake
and Python >= 3.10:

| Tool | Used for |
|---|---|
| Xcode / Command Line Tools | `clang`, `clang++`, `make`, `git`, the macOS SDK; `otool`, `lipo`, `codesign` for verification |
| `cmake` | CMake-based libraries (any installation; on the GitHub runner, the image's) |
| `python3` (>= 3.10) | meson, ninja bootstrap. The `/usr/bin/python3` of the Command Line Tools (3.9) is too old; use e.g. the python.org installer. |
| `curl`, `perl`, `tar`, `shasum`, `file` | part of macOS |

Nothing from Homebrew (or MacPorts) is used, even if it is installed: the build
runs with a `PATH` of only the system directories and `work/tools`, and only
`cmake` and `python3` are taken from wherever they are installed
(`HOST_PATH_TOOLS`). macOS ships bash 3.2, which is too old for the build
scripts, so `build.sh` first builds the pinned bash from `config/packages.conf`
into `work/bootstrap` (about a minute) and re-runs itself with it.

Disk space: about 2.1 GB for `work/` (downloads included) and about 100 MB for `dist/`.

## Usage

```text
./build.sh [options] [command] [package...]

Commands:
  all                 build tools, libraries and FFmpeg, then verify (default)
  build <pkg>...      build the given packages (and their dependencies)
  fetch [pkg]...      download and verify sources (all packages used on this
                      platform if none given)
  verify              check the binaries in dist/
  list                show packages, versions and build status
  clean               remove src/, build/, stage/ and logs/ (keeps downloads,
                      prefixes and dist/)
  distclean           remove everything generated except downloads/

Options:
  -j, --jobs N        parallel jobs (default: $JOBS or nproc)
  -f, --force         rebuild the named packages even if they are up to date
  -v, --verbose       stream build output to the terminal (always logged)
```

Examples:

```bash
./build.sh -j8                  # full build with 8 jobs
./build.sh fetch                # download everything first (e.g. for offline builds)
./build.sh build harfbuzz       # build harfbuzz (and freetype, zlib, tools)
./build.sh -f build ffmpeg      # force a rebuild of FFmpeg only
./build.sh list                 # which packages are up to date / outdated
./build.sh verify               # re-run the checks on dist/
```

### Rerunning and incremental builds

You can safely rerun `build.sh` at any time. Each package records a **build
key** in `work/state/<pkg>.stamp`. The key is a hash over:

- the package's registry entry (version, URL, checksum),
- its recipe file,
- the shared build helpers and `config/build.conf`,
- the host toolchain (compiler, CMake and Python versions; on macOS also the SDK
  version and the deployment target), the OS and the architecture,
- the keys of all its dependencies and of the build tools.

A package is rebuilt only when its key changes. Because the key includes the keys
of its dependencies, bumping a library automatically rebuilds everything that
links against it, including FFmpeg. Nothing else is rebuilt.

Each build of a package starts from a clean source extraction and an empty build
directory. A failed or interrupted build leaves no stamp, so the next run
retries it. Before a package is reinstalled, the files it installed last time are
removed (see the manifests in `work/state/`), so upgrades never leave stale
headers or libraries in the prefix. A package whose installed files have gone
missing (for example a deleted `dist/`, or a prefix restored only partly from a
CI cache) counts as not built.

## Directory layout

```text
.
├── build.sh                 entry point: CLI, dependency resolution, package runner
├── config/
│   ├── build.conf           paths, jobs, compiler flags, build tools, FFmpeg flags
│   └── packages.conf        central registry: versions, URLs, SHA-256 checksums
├── lib/
│   ├── bash-guard.sh        re-runs the scripts under a suitable bash (macOS: the pinned one)
│   ├── common.sh            logging, error handling, small helpers
│   ├── platform.sh          Linux/macOS detection and portable command wrappers
│   ├── packages.sh          registry, download + verification, extraction, build keys
│   ├── env.sh               hermetic build environment (PATH, pkg-config, CMake, flags)
│   ├── buildsys.sh          reusable helpers: configure_make, autotools_build,
│   │                        cmake_build, meson_build, pc_edit, pc_add_libs_private,
│   │                        install_file
│   └── audit.sh             link-line provenance audit (host library leak detection)
├── recipes/
│   ├── tools/<tool>.sh      build tools (installed into work/tools)
│   ├── <library>.sh         one recipe per library (installed into work/prefix)
│   └── ffmpeg.sh            FFmpeg itself (installed into dist/)
├── scripts/
│   ├── bootstrap-bash.sh    builds the pinned bash (macOS), plain sh
│   └── verify.sh            final verification of dist/
├── .github/workflows/
│   └── build-macos.yml      macOS build, artifact upload and releases
├── work/                    (generated) everything produced during the build
│   ├── downloads/           source archives and the x264 git mirror (cache)
│   ├── bootstrap/           macOS: the pinned bash that runs the build scripts
│   ├── host-bin/            macOS: links to the allowed host tools (cmake, python3)
│   ├── src/<pkg>/           extracted dependency sources (fresh for every build)
│   ├── build/<pkg>/         out-of-tree build directories
│   ├── stage/<pkg>/         DESTDIR staging area (removed after merging)
│   ├── tools/               build-tool prefix (meson, ninja, pkgconf, ...)
│   ├── prefix/              isolated prefix: static libraries, headers, .pc files
│   ├── ffmpeg/src/          FFmpeg source tree
│   ├── ffmpeg/build/        FFmpeg out-of-tree build
│   ├── logs/<pkg>.log       full log of each package build
│   └── state/               build stamps (<pkg>.stamp) and install manifests
└── dist/                    (generated) final artifacts
    ├── bin/ffmpeg
    ├── bin/ffprobe
    ├── BUILDINFO            versions of all components and configure flags
    ├── SHA256SUMS           checksums of the binaries
    ├── LICENSE              GPLv3 (the binaries are GPLv3 because of --enable-gpl --enable-version3)
    ├── etc/fonts/fonts.conf macOS: fontconfig configuration for FONTCONFIG_FILE (see Limitations)
    └── share/ffmpeg/config.mak   FFmpeg's link configuration (used by verify.sh)
```

`WORK_DIR` and `DIST_DIR` can be moved elsewhere, for example
`WORK_DIR=/scratch/ffmpeg-work ./build.sh`.

## Configuration

All settings live in two files.

**`config/build.conf`** holds global settings. Any value marked `: "${VAR:=...}"`
can be overridden from the environment.

| Variable | Default | Meaning |
|---|---|---|
| `WORK_DIR` | `./work` | root of all generated files |
| `DIST_DIR` | `./dist` | final artifacts |
| `JOBS` | number of CPUs | parallel jobs (also `-j`) |
| `VERBOSE` | `0` | `1` streams build output (also `-v`) |
| `OPT_CFLAGS` | `-O2 -pipe` | optimisation flags for all libraries |
| `SOURCE_DATE_EPOCH` | 2025-01-01 | fixed timestamp for tools that embed dates |
| `FFMPEG_USER_FLAGS` | *(empty)* | extra FFmpeg configure flags for local experiments |
| `CC`, `CXX` | `gcc`/`g++` (Linux), `clang`/`clang++` (macOS) | compilers |
| `MACOSX_DEPLOYMENT_TARGET` | `26.0` | macOS only: oldest macOS version the binaries run on |
| `BUILD_TOOLS` | — | build tools built before any library (nasm added on x86) |
| `HOST_TOOLS` | — | commands required on the host, per OS |
| `HOST_PATH_TOOLS` | `cmake python3` | macOS only: host tools taken from outside the system directories |
| `FOREIGN_PREFIXES` | `/opt/homebrew /usr/local /opt/local` | macOS only: package-manager prefixes that CMake ignores and `verify.sh` rejects |
| `FFMPEG_FLAGS` | — | the requested FFmpeg configuration (verified flag by flag) |
| `FFMPEG_REQUIRED_EXTRA_FLAGS` | — | technically required additions, see [FFmpeg flags](#ffmpeg-flags) |
| `TOOLCHAIN_LIBS` | — | libraries that may come from the compiler or libc rather than the prefix |

**`config/packages.conf`** is the only place where versions, URLs and checksums
appear:

```bash
pkg <name> <version> '<url-template>' \
    <sha256>
```

The URL template is expanded with `V=<version>`, so normal bash parameter
expansion is available. Examples: `${V}`, `${V%.*}` (major.minor, as in the libxml2
URL) and `${V//./_}` (as in the expat release tag). Git sources use a `git+` URL,
a full commit id as the version and `git` as the checksum (the commit id is the
integrity check).

The entry type says what the package is: `pkg` for libraries and FFmpeg
(recipe `recipes/<name>.sh`), `tool` for build tools (recipe
`recipes/tools/<name>.sh`, installed into `work/tools`; `BUILD_TOOLS` selects
which ones a platform builds) and `bootstrap` for the bash that
`scripts/bootstrap-bash.sh` builds on macOS.

Build options for a package live in its recipe.

## Updating versions and adding packages

### Updating a dependency (or FFmpeg)

1. Edit the version in `config/packages.conf`.
2. Run `./build.sh fetch <name>`. The download fails verification and prints the
   new SHA-256.
3. Check the checksum against upstream where it publishes one (for example the
   `.sha256` files of VideoLAN, freedesktop, GNOME and libaom), then paste it into
   `packages.conf`.
4. Run `./build.sh`. The package and everything depending on it are rebuilt and
   verified.

If a new upstream version adds an optional dependency or renames a build option,
the recipe is the only file to touch. Build systems are told explicitly what to
disable, so new automatic features normally show up as a configure error rather
than as a silently added library. The link audit catches the rest.

To update **x264**, put the new commit id (for example the head of the `stable`
branch) into the version column. The mirror in `work/downloads/x264.git` is
fetched automatically when the commit is missing.

### Adding a library

1. Add a `pkg` line to `config/packages.conf`.
2. Create `recipes/<name>.sh`:

   ```bash
   # libfoo — what it is and why it is needed.
   depends=(zlib)                   # libraries it links against (optional)
   build() {
       meson_build -Dtests=disabled -Dsomething_optional=disabled
   }
   ```

   Inside `build()` these variables are available: `$SRC`, `$BUILD`, `$STAGE`,
   `$INSTALL_PREFIX`, `$NAME`, `$VERSION` and `$JOBS`, plus `$HOST_OS` (`linux`
   or `macos`), `$HOST_ARCH` and `$CXX_RUNTIME` (`stdc++` or `c++`). The helpers
   are `meson_build`, `cmake_build`, `autotools_build`, `configure_make` (custom
   configure scripts), `pc_edit` and `pc_add_libs_private` (fix a `.pc` file for
   static linking), `install_file` and `sed_inplace` (portable `sed -i`).
3. Add it to `depends` in `recipes/ffmpeg.sh` (or in the recipe of the library
   that needs it), and the FFmpeg flag to `FFMPEG_FLAGS`.
4. Optionally add a feature check to `FEATURE_CHECKS` in `scripts/verify.sh`.

Build order is resolved automatically from the `depends` declarations
(depth-first, with cycle detection), so there is no ordering list to maintain.

## Dependency graph

Each library is shown with what it needs. `(tools)` means only build tools are
needed. Libraries marked ★ aren't named in the FFmpeg flags; they are required
transitive dependencies.

```text
ffmpeg
├── fontconfig ─────────┬── freetype ── zlib★
│                       └── expat★
├── freetype ── zlib★
├── harfbuzz ── freetype
├── libass ─────────────┬── freetype, harfbuzz, fontconfig
│                       └── fribidi★
├── libbluray ──────────┬── libudfread★
│                       └── libxml2
├── libxml2                   (iconv from glibc / macOS)
├── libtheora ── libogg★
├── libvorbis ── libogg★
├── libaom, dav1d, libvpx, x264, x265, openh264, openjpeg, libwebp (incl. libsharpyuv, libwebpmux)
├── lame, opus, speex, soxr, rubberband (built-in FFT and resampler)
├── snappy, zimg
└── zlib★                     (auto-detected by FFmpeg: PNG, TIFF, EXR, ... codecs)

build tools: m4 → autoconf → automake; m4 → libtool; gperf; pkgconf; ninja; meson; nasm (x86 only)
bootstrap:   bash (macOS only; runs the build scripts, not linked into anything)
```

### Additional dependencies and why they are needed

| Package | Required by | Reason |
|---|---|---|
| zlib | freetype, FFmpeg | compressed fonts; FFmpeg auto-detects zlib for PNG/TIFF/EXR/… and would otherwise link the host's copy |
| expat | fontconfig | XML parser for fontconfig's configuration files (fontconfig's default backend) |
| fribidi | libass | mandatory dependency (bidirectional text) |
| libudfread | libbluray | mandatory since libbluray 1.4 (no longer bundled) |
| libogg | libvorbis, libtheora | mandatory container library |
| m4, autoconf, automake, libtool | zimg | the zimg release archive has no generated `configure` |
| gperf | fontconfig | generates fontconfig's object hash table at build time |
| pkgconf, meson, ninja | most libraries | build system; pinned for reproducibility |
| nasm (x86 only) | x264, x265, dav1d, libaom, libvpx, openh264, libass, FFmpeg | x86 SIMD assembly |

No other libraries are linked. Optional features that would pull in more
libraries are disabled explicitly. Examples: PNG, bzip2 and brotli in freetype;
ICU, GLib and Cairo in harfbuzz; zlib, ICU and readline in libxml2; BD-J in
libbluray; libunibreak in libass; OpenMP in soxr; libnuma in x265; FFTW and
libsamplerate in rubberband.

### The freetype ↔ harfbuzz cycle

FreeType can use HarfBuzz, which itself needs FreeType. FreeType only uses
HarfBuzz to improve its auto-hinter's glyph coverage, and neither FFmpeg nor
libass rely on that. So FreeType is built **without** HarfBuzz, then HarfBuzz is
built against FreeType. A two-pass build would add complexity with no benefit
here.

## FFmpeg flags

The 28 requested flags in `FFMPEG_FLAGS` are passed unchanged. `scripts/verify.sh`
checks each one against `ffmpeg -buildconf`, and checks the `-tessus` version
suffix.

A few additional flags (`FFMPEG_REQUIRED_EXTRA_FLAGS`) are **technically
required**:

| Flag | Why |
|---|---|
| `--cc=<CC>`, `--cxx=<CXX>` | FFmpeg's configure ignores `$CC`/`$CXX`; this keeps it on the same compiler as the libraries. |
| `--extra-cflags=-I<prefix>/include` | libmp3lame, libsnappy and libsoxr are probed by FFmpeg **without** pkg-config, so the compiler must be pointed at the prefix (and the prefix must take precedence over `/usr/include`). |
| `--extra-ldflags=-L<prefix>/lib` | Same reason, for the linker. |
| `--extra-libs=-lm` | FFmpeg probes libsoxr with a bare `-lsoxr`. A shared libsoxr records its libm dependency itself; a static archive can't, so the probe (and the final link) fails without libm. |
| `--extra-ldexeflags=-static` (Linux only) | `--pkg-config-flags=--static` only selects the static dependency lists. Without `-static` the executables still link glibc, libm and libstdc++ dynamically. macOS doesn't support static executables. |

On macOS, FFmpeg's `configure` is also patched in the fresh source copy: it
hard-codes `-lstdc++` for C++ libraries (snappy, rubberband), and macOS only has
libc++ (`-lc++`).

No other flags are added. In particular FFmpeg's auto-detection is left enabled,
so FFmpeg keeps its zlib-based codecs and iconv, and on macOS the Apple
frameworks (VideoToolbox, AudioToolbox, AVFoundation, Core Image, ...). Leaks are prevented and detected
instead (see the next section). Nothing is ever silently dropped. Use
`FFMPEG_USER_FLAGS` to add local flags; they are recorded in `dist/BUILDINFO`.

`pkg-config` is found through `PATH` (it's the pinned pkgconf in `work/tools`),
so `--pkg-config=` isn't needed.

## How isolation and static linking are enforced

Several layers each close a different path by which a host library could get in.

1. **Sanitised environment** (`lib/env.sh`). Variables that would add search
   paths are cleared: `CPATH`, `LIBRARY_PATH`, `LD_LIBRARY_PATH`, `DYLD_*`,
   `PKG_CONFIG_PATH`, `ACLOCAL_PATH`, `CMAKE_*_PATH` and others. The build also
   uses fixed `LC_ALL=C`, `TZ=UTC` and `SOURCE_DATE_EPOCH`. `work/tools` comes
   first on `PATH`. On macOS, `PATH` is reduced to `work/tools`, the system
   directories and `work/host-bin` (links to `cmake` and `python3` only), so no
   Homebrew/MacPorts/`/usr/local` program or library is ever found.
2. **pkg-config** is the pinned pkgconf. `PKG_CONFIG_LIBDIR` *replaces* its default
   search path with `work/prefix/{lib,share}/pkgconfig`, so the host's
   `/usr/lib/*/pkgconfig` is never consulted, and every lookup that goes through
   pkg-config resolves in the prefix or fails.
3. **CMake** gets `CMAKE_PREFIX_PATH=<prefix>`, has the user and system package
   registries disabled, and gets `BUILD_SHARED_LIBS=OFF`. On macOS it also
   ignores the package-manager prefixes (`CMAKE_IGNORE_PREFIX_PATH`), which it
   would otherwise search by default.
4. **Meson** uses `--default-library=static`, `-Dprefer_static=true` and
   `--wrap-mode=nofallback`, so meson can't quietly build or download a bundled
   subproject instead of using the prefix.
5. **Autotools and custom configure scripts** get `--enable-static
   --disable-shared --with-pic`, plus `CPPFLAGS=-I<prefix>/include` and
   `LDFLAGS=-L<prefix>/lib`, so the prefix wins over `/usr`.
6. **Explicit feature switches** in each recipe disable every optional dependency
   that isn't wanted, rather than relying on auto-detection.
7. **Staged installs.** Every package installs into `work/stage/<pkg>` (DESTDIR)
   first. Only files below the prefix are merged. Libtool `.la` files are dropped,
   and the build **fails if any shared library (`.so`, `.dylib`) shows up** in the prefix.
8. **`.pc` fixes for static linking** (`pc_edit`, `pc_add_libs_private`) where
   upstream files are incomplete:
   - openh264 and rubberband lack the C++ runtime (`-lstdc++`, macOS `-lc++`) and `-lm`;
   - x265 lists `-lgcc_s`, which exists only as a shared library.
9. **Link audit** (`lib/audit.sh`). Right after FFmpeg's `configure`, before the
   long compile, every `-l` and `-L` in `ffbuild/config.mak` is checked. Each
   library must exist as `lib<name>.a` in the prefix or be part of the C/C++
   toolchain (`TOOLCHAIN_LIBS`: libc, libm, libpthread, libdl, librt, libstdc++,
   libgcc, libatomic, …; on macOS libSystem and libc++). On macOS, libraries
   that the SDK provides (libiconv, libbz2, …) are accepted too, since they are
   part of every macOS installation. Otherwise the build stops. On Linux this
   catches FFmpeg's own header probes, such as `bzlib`/`lzma` on a host with
   `libbz2-dev`/`liblzma-dev` installed. The same audit runs again in `verify.sh`.
10. **Final verification** of the binaries themselves (see
    [Verification](#verification)).

Not built from source: the C/C++ toolchain runtime, meaning glibc (static
`libc.a`, `libm.a`, …), libstdc++ and libgcc. They come with `build-essential`,
are part of the compiler, and are linked statically. On macOS: libSystem, libc++
and the frameworks, which are part of the OS and linked dynamically.

## Per-library build decisions

| Library | Build system | Notes |
|---|---|---|
| zlib | own configure | `--static`; in-tree build (zlib's configure doesn't support out-of-tree builds) |
| expat | CMake | tools, examples, tests and docs off |
| libxml2 | meson | iconv from glibc (macOS: system libiconv, found with `prefer_static` off for this package); zlib/ICU/readline/Python/modules/HTTP off |
| freetype | meson | zlib from the prefix; harfbuzz/png/bzip2/brotli off (see the cycle above) |
| fribidi | meson | library only |
| harfbuzz | meson | core + FreeType; GLib/ICU/Cairo/subset/raster/vector/gpu off |
| fontconfig | autotools | expat backend; `sysconfdir=/etc`, `localstatedir=/var` (see Limitations); NLS, docs, iconv and cache build off; macOS: `fonts.conf` shipped in `dist/etc/fonts` |
| libass | meson | fontconfig on; libunibreak off; asm on |
| libudfread | meson | — |
| libbluray | meson | libudfread external, libxml2 on; BD-J, freetype and fontconfig off |
| dav1d | meson | tools, tests and xxhash muxer off |
| libaom | CMake | apps, examples, tests and docs off |
| lame | autotools | frontend off; **decoder off** (LAME 4.0 moved it to an external libmpg123, and FFmpeg only uses the encoder) |
| openh264 | meson | `.pc` patched with the C++ runtime |
| openjpeg | CMake | codec executables off (they would need png/tiff/lcms2) |
| opus | meson | tests, docs and extra programs off |
| rubberband | meson | built-in FFT + resampler; JNI/LADSPA/LV2/Vamp/CLI off; `.pc` patched with the C++ runtime and `-lm`; missing `<stddef.h>` added to `mathmisc.h` (needed with libc++) |
| snappy | CMake | tests and benchmarks off (no `.pc`; FFmpeg uses `-lsnappy -lstdc++`, `-lc++` on macOS) |
| soxr | CMake | OpenMP off (it would add libgomp), libsamplerate bindings off |
| speex | autotools | library only (`--disable-binaries`) |
| libogg / libvorbis / libtheora | autotools | examples, docs and SDL/png test programs off |
| libvpx | own configure | `--enable-vp9-highbitdepth`; tools, examples, tests and docs off; macOS: explicit `--target=arm64-darwin25-gcc` |
| libwebp | CMake | libwebp + libwebpmux + libsharpyuv; all CLI tools off |
| x264 | own configure | git checkout of the `stable` branch; all bit depths and chroma formats; CLI and lavf/ffms/gpac/lsmash off |
| x265 | CMake (`source/`) | 8-bit; CLI and libnuma off; `-lgcc_s` removed from `.pc` |
| zimg | autotools | `autoreconf -fi` (no generated configure in the archive) |

## macOS

`./build.sh` works the same way on macOS (Apple silicon). What differs:

- **Linking.** Apple doesn't ship a static C library, and static executables
  aren't supported. All third-party libraries are still built as static archives
  and linked into the binaries. The only dynamic dependencies are
  `/usr/lib/libSystem.B.dylib`, `/usr/lib/libc++.1.dylib`, possibly other
  libraries of `/usr/lib` (such as libiconv, libbz2) and Apple frameworks under
  `/System/Library/Frameworks`. All of them are part of every macOS installation.
  `verify.sh` checks this with `otool -L`.
- **Apple frameworks** that FFmpeg detects automatically stay enabled:
  VideoToolbox (`h264_videotoolbox`, `hevc_videotoolbox`, hardware decoding),
  AudioToolbox (`aac_at`, ...), AVFoundation (camera/screen capture), Core Image
  and others.
- **Deployment target.** `MACOSX_DEPLOYMENT_TARGET` (default `26.0`) is the
  oldest macOS version the binaries run on. It is exported to every build and
  checked in the binaries.
- **Toolchain.** Apple clang and the SDK of the selected Xcode (`xcrun`), the
  pinned bash for the scripts, the pinned build tools, and `cmake`/`python3`
  from the host. Homebrew isn't used, even when installed.
- **Platform fixes in the recipes:** libc++ instead of libstdc++ (openh264 and
  rubberband `.pc` files, FFmpeg's snappy/rubberband probes); an explicit libvpx
  target; fontconfig's `fonts.conf` shipped in `dist/etc/fonts`. GNU `libtool`
  isn't installed into `work/tools` (only `libtoolize`), because it would shadow
  Apple's `libtool`, which zlib uses.
- Only arm64 is set up. An Intel build would mainly need nasm, which is already
  wired up for x86.

## GitHub Actions

`.github/workflows/build-macos.yml` builds the macOS version on the
`macos-26` runner (Apple silicon), with Xcode 26.6 selected explicitly
(`XCODE_VERSION`). It runs on pushes to `main`, on pull requests, on tags
`v*` and manually (*Run workflow*).

1. `./build.sh` builds and verifies everything. Nothing is installed with
   Homebrew; `cmake` and `python3` come from the runner image.
2. `dist/` is packed as `ffmpeg-<version>-macos-arm64.tar.gz`, with a `.sha256`
   file, and uploaded as a workflow artifact.
3. For a tag `v*`, a second job publishes the tarball as a GitHub release
   (`gh release create`, with generated notes).

If the build fails, `work/logs/` and FFmpeg's `config.log` are uploaded as an
artifact.

**Caching.** Two caches make later runs fast:

- `work/downloads`, keyed on `config/packages.conf`;
- `work/bootstrap`, `work/tools`, `work/prefix`, `work/state` and `dist` from
  the most recent run. This cache is saved even when the build fails, so a rerun
  resumes. It can't serve stale results: `build.sh` rebuilds every package whose
  build key changed (and everything depending on it), and `verify.sh` always
  checks the binaries.

A clean build takes considerably longer on the runner than on a 10-core machine;
the job timeout is 3 hours. To force a clean build, delete the
`build-macos26-...` caches (*Actions → Caches*), or change `CACHE_PREFIX`.

**Using the binaries.** They are ad-hoc signed by the linker, not signed with a
Developer ID or notarised (that needs an Apple Developer account). macOS
therefore quarantines the downloaded tarball, so remove the quarantine
attribute once:

```bash
tar -xzf ffmpeg-<version>-macos-arm64.tar.gz
xattr -dr com.apple.quarantine ffmpeg-<version>-macos-arm64
ffmpeg-<version>-macos-arm64/bin/ffmpeg -version
```

## Limitations

These limitations come from static linking or from the platform. Each one is
stated explicitly here rather than worked around silently.

- **glibc and static linking (Linux).** glibc supports static executables, but name
  resolution (`getaddrinfo`, used by FFmpeg's network protocols) and `dlopen`
  still load glibc's NSS modules or shared objects **at run time**. The linker
  warns about this. Network protocols work on systems with a compatible glibc. On
  systems with a very different glibc, hostname lookup might fail; IP addresses
  always work. A musl toolchain would remove this caveat, but would mean
  building a cross toolchain, which this environment deliberately doesn't do.
- **libbluray decryption.** libbluray loads `libaacs`/`libbdplus` with `dlopen()`
  at run time. A static binary can't do that, so only unencrypted Blu-ray discs and
  folders are supported. BD-J (Java menus) is disabled because it needs a JDK at
  build time and a JVM at run time.
- **Fonts.** Fontconfig is configured to read the host's `/etc/fonts/fonts.conf`
  and cache in `/var/cache/fontconfig`, so `drawtext`/`subtitles` use the fonts of
  the machine the binary runs on. If the target has no fontconfig configuration,
  set `FONTCONFIG_FILE` to a `fonts.conf`, or pass `fontfile=` to `drawtext`.
  **macOS** has no `/etc/fonts/fonts.conf`. Fontconfig then prints
  `Fontconfig error: Cannot load default config file` when `drawtext` or
  `subtitles` first use it, and falls back to the macOS font folders
  (`/System/Library/Fonts`, `/Library/Fonts`, `~/Library/Fonts`), so text still
  renders. To avoid the message, use the shipped configuration:
  `export FONTCONFIG_FILE=<dist>/etc/fonts/fonts.conf`. The first use scans the
  system fonts and takes a few seconds; the cache goes to `~/.cache/fontconfig`.
- **macOS: not fully static, not notarised.** See [macOS](#macos) and
  [GitHub Actions](#github-actions).
- **x265** is built as a single 8-bit library (x265's default). A multilib
  8/10/12-bit build would need three CMake builds merged into one archive; it
  can be added in `recipes/x265.sh` if higher bit depths are needed.
- **LAME 4.0 decoder.** It's disabled because it now needs the external
  libmpg123. FFmpeg decodes MP3 with its own decoder anyway.
- **Licence.** `--enable-gpl --enable-version3` (together with GPL libraries such as
  x264, x265 and rubberband) make the resulting binaries **GPLv3**. The licence is
  copied to `dist/LICENSE`.

## Verification

`./build.sh` runs `scripts/verify.sh` automatically. You can run it on its own
with `./build.sh verify` or `scripts/verify.sh [DIST_DIR]`. It exits non-zero if
any check fails. The checks are:

1. **Linkage.**
   - Linux: `file` reports "statically linked"; there's no `INTERP` program
     header and no `NEEDED` entry (`readelf`); `ldd` finds nothing.
   - macOS: the binaries are arm64 Mach-O executables (`lipo`) for
     `MACOSX_DEPLOYMENT_TARGET` (`otool -l`, `LC_BUILD_VERSION`); every
     dependency in `otool -L` is under `/usr/lib` or `/System/Library/Frameworks`,
     and none is a system copy of a library built in the prefix (such as the
     SDK's libz or libxml2); the code signature is valid.
2. **Flags.** Every entry of `FFMPEG_FLAGS` is present in `ffmpeg -buildconf`,
   and the version carries `-tessus`.
3. **Features.** Each library's encoder, decoder, filter, demuxer or protocol is
   registered. Examples: `libx264`, `libaom-av1`, `libdav1d`, `ass`, `drawtext`,
   `rubberband`, `zscale`, `hap` (snappy), `dash` (libxml2) and `bluray`.
   `aresample=resampler=soxr` is run to check soxr. On macOS also
   `h264_videotoolbox`, `hevc_videotoolbox`, `aac_at` and `avfoundation`.
4. **Provenance.** The link audit described above. No shared libraries in the
   prefix. On macOS, no reference to `/opt/homebrew`, `/usr/local` or
   `/opt/local` in FFmpeg's link configuration or in the prefix's `.pc`/CMake
   files.
5. **Smoke test.**
   - Encodes H.264+MP3, HEVC, VP9+Opus and AV1, and scales with zimg.
   - Decodes the AV1 file with ffprobe.
   - Renders text with drawtext when the host has fonts.

Manual inspection commands:

```bash
file dist/bin/ffmpeg                       # "... statically linked ..."
readelf -d dist/bin/ffmpeg                 # "There is no dynamic section in this file."
readelf -l dist/bin/ffmpeg | grep INTERP   # no output
ldd dist/bin/ffmpeg                        # "not a dynamic executable"
dist/bin/ffmpeg -hide_banner -buildconf    # configuration flags
dist/bin/ffmpeg -hide_banner -version      # "ffmpeg version 9.0.2-tessus ..."
dist/bin/ffmpeg -hide_banner -encoders | grep -E 'lib(x26[45]|aom|vpx|openh264|mp3lame|opus|vorbis|theora|speex|webp|openjpeg)'
grep -E '^EXTRALIBS' dist/share/ffmpeg/config.mak   # every library on the link line
cat dist/BUILDINFO                         # component versions
(cd dist && sha256sum -c SHA256SUMS)
```

On macOS:

```bash
otool -L dist/bin/ffmpeg                   # /usr/lib/... and /System/Library/Frameworks/... only
otool -l dist/bin/ffmpeg | grep -A4 LC_BUILD_VERSION   # minos 26.0
lipo -archs dist/bin/ffmpeg                # arm64
codesign -dv dist/bin/ffmpeg               # Signature=adhoc
(cd dist && shasum -a 256 -c SHA256SUMS)
```

To check a single library in the prefix:

```bash
PKG_CONFIG_LIBDIR=work/prefix/lib/pkgconfig work/tools/bin/pkg-config --static --libs libass
ls work/prefix/lib/*.so* work/prefix/lib/*.dylib 2>/dev/null   # must print nothing
```

## Troubleshooting

- **A package fails.** The last 40 lines of its log are printed, and the full log
  is `work/logs/<pkg>.log`. Rerun with `-v` to stream the output. Fix the recipe
  and run `./build.sh` again; packages that already finished are not rebuilt.
- **"host library leak".** FFmpeg's configure picked up a library from the host,
  typically `bzlib` or `lzma` because `libbz2-dev`/`liblzma-dev` are installed.
  Remove those packages, or explicitly disable the feature, for example
  `FFMPEG_USER_FLAGS="--disable-bzlib --disable-lzma" ./build.sh`.
- **macOS: bash bootstrap fails.** The log is `work/logs/bootstrap-bash.log`.
  Check that the Command Line Tools are installed (`xcode-select -p`).
- **macOS: meson fails with a Python error.** `python3` on `PATH` is older than
  3.10, typically the Command Line Tools' `/usr/bin/python3`. Install a newer
  Python and put it first on `PATH`; `build.sh` links whichever `python3` it
  finds into `work/host-bin`.
- **macOS: "cannot be opened because the developer cannot be verified".** The
  binary is quarantined; see [GitHub Actions](#github-actions).
- **Checksum mismatch.** The bad file is moved to `*.bad`. A mismatch on a
  GitHub-generated archive (`/archive/refs/tags/...`) usually means GitHub
  regenerated it. Verify the content before accepting a new checksum.
- **`install: setting permissions ... Operation not permitted`** happens on some
  virtualised filesystems, such as Docker Desktop bind mounts. The recipes use
  `install_file` (cp + chmod) to avoid it. If a third-party `make install` hits
  it, rerun, or put `WORK_DIR` on a native filesystem.

## Porting to other distributions and architectures

- **Host requirements** are limited to a C/C++ toolchain with a static libc
  (`libc.a`), CMake, Git, curl, Python 3 and Perl. All other tools are built
  from source, so any glibc-based distribution should work. On Fedora/RHEL,
  install `glibc-static` and `libstdc++-static`.
- **Platform-specific logic** is in `lib/platform.sh`, the `case $HOST_OS`
  blocks of `config/build.conf`, and a few recipes (`grep -l HOST_OS recipes`).
- **Architecture-specific logic** is limited to the `BUILD_TOOLS` case statement
  in `config/build.conf` (nasm on x86) and the libvpx target on macOS. The
  libraries choose their own SIMD backends. Tested on aarch64 (Linux).
- **Cross-compiling** would need a CMake toolchain file, a meson cross file and
  `--host`/`--cross-prefix` in the helpers in `lib/buildsys.sh`. These are all
  central, so the recipes would barely change.
- **musl** (for example Alpine) would remove the glibc static-linking caveats.
  The recipes are toolchain-agnostic. `TOOLCHAIN_LIBS` might need adjusting.
