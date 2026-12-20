#!/usr/bin/env bash
# Verify the final FFmpeg build:
#   1. Linux: ffmpeg/ffprobe are static executables without any dynamic
#      dependency. macOS: they depend only on libraries and frameworks that are
#      part of macOS, and target the configured macOS version and architecture;
#   2. every requested configure flag is present in the binary's configuration;
#   3. every requested external library is actually usable (encoder, decoder,
#      filter or protocol is registered);
#   4. every library on FFmpeg's link line was resolved from $PREFIX or from the
#      C/C++ toolchain, never from other host libraries;
#   5. a short encode/decode smoke test works.
#
# Usage: scripts/verify.sh [DIST_DIR]      (exit status 0 = all checks passed)
set -Eeuo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$ROOT_DIR/lib/bash-guard.sh" # may re-execute this script under the pinned bash
shopt -s globstar
source "$ROOT_DIR/lib/common.sh"
source "$ROOT_DIR/lib/platform.sh"
source "$ROOT_DIR/lib/audit.sh"
source "$ROOT_DIR/config/build.conf"
DIST_DIR=${1:-$DIST_DIR}

FFMPEG=$DIST_DIR/bin/ffmpeg
FFPROBE=$DIST_DIR/bin/ffprobe
CONFIG_MAK=$DIST_DIR/share/ffmpeg/config.mak
failures=0
fail() { printf '  %s✗%s %s\n' "$_C_ERR" "$_C_OFF" "$*" >&2; failures=$((failures + 1)); }

[[ -x $FFMPEG && -x $FFPROBE ]] || die "ffmpeg/ffprobe not found in $DIST_DIR/bin (build first)"

# --- 1. linkage ----------------------------------------------------------------------
check_linkage_linux() {
    local bin=$1 b=${1##*/} desc needed
    desc=$(file -b "$bin")
    if [[ $desc == *"statically linked"* || $desc == *"static-pie linked"* ]]; then
        ok "$b: $(cut -d, -f1-2 <<<"$desc"), statically linked"
    else
        fail "$b: not statically linked ($desc)"
    fi
    if grep -q 'INTERP' <<<"$(readelf -l "$bin")"; then fail "$b: has a program interpreter (dynamic loader)"; fi
    needed=$(readelf -d "$bin" 2>/dev/null | grep '(NEEDED)' || true)
    if [[ -z $needed ]]; then ok "$b: no NEEDED entries"; else fail "$b: dynamic dependencies:"$'\n'"$needed"; fi
    if ldd "$bin" >/dev/null 2>&1; then fail "$b: ldd reports dynamic dependencies"; fi
}

# macOS has no static libc, so "static" means: every third-party library is
# linked in, and the only dynamic dependencies are part of macOS itself.
check_linkage_macos() {
    local bin=$1 b=${1##*/} desc archs minos dep name system=()
    desc=$(file -b "$bin")
    [[ $desc == *"Mach-O 64-bit executable"* ]] || fail "$b: not a Mach-O executable ($desc)"
    archs=$(lipo -archs "$bin")
    [[ $archs == "$HOST_ARCH" ]] || fail "$b: architectures '$archs', expected '$HOST_ARCH'"
    minos=$(otool -l "$bin" | awk '$1 == "cmd" { bv = ($2 == "LC_BUILD_VERSION") } bv && $1 == "minos" { print $2; exit }')
    [[ $minos == "$MACOSX_DEPLOYMENT_TARGET" ]] ||
        fail "$b: minimum macOS version is '$minos', expected '$MACOSX_DEPLOYMENT_TARGET'"
    while read -r dep; do
        case $dep in
            /usr/lib/* | /System/Library/Frameworks/*) ;;
            *) fail "$b: depends on a library that is not part of macOS: $dep"; continue ;;
        esac
        # A system copy of a library that was built in the prefix (e.g. the SDK's
        # libz or libxml2) means the prefix was bypassed.
        name=${dep##*/}
        name=${name%%.*}
        if [[ $dep == /usr/lib/* && -e $PREFIX/lib/$name.a ]]; then
            fail "$b: links the system $dep instead of $PREFIX/lib/$name.a"
        fi
        system+=("$name")
    done < <(otool -L "$bin" | tail -n +2 | awk '{ print $1 }')
    codesign --verify "$bin" 2>/dev/null || fail "$b: invalid code signature"
    ok "$b: $archs, macOS >= $minos, system dependencies only: ${system[*]}"
}

log "Checking linkage"
for bin in "$FFMPEG" "$FFPROBE"; do
    "check_linkage_$HOST_OS" "$bin"
done

# --- 2. configuration flags --------------------------------------------------------
log "Checking configure flags"
configuration=$("$FFMPEG" -hide_banner -buildconf | tr -s ' \n' '\n' | sed '/^$/d')
version_line=$("$FFMPEG" -hide_banner -version | head -n1)
for flag in "${FFMPEG_FLAGS[@]}"; do
    grep -qxF -- "$flag" <<<"$configuration" || fail "missing configure flag: $flag"
done
[[ $version_line == *-tessus* ]] || fail "version string lacks '-tessus': $version_line"
((failures == 0)) && ok "all ${#FFMPEG_FLAGS[@]} requested flags present ($version_line)"

# --- 3. features -------------------------------------------------------------------
# <configure flag> <ffmpeg listing> <component name>
log "Checking that each external library is functional"
FEATURE_CHECKS=(
    "libaom        -encoders   libaom-av1"
    "libaom        -decoders   libaom-av1"
    "libass        -filters    ass"
    "libass        -filters    subtitles"
    "libbluray     -protocols  bluray"
    "libdav1d      -decoders   libdav1d"
    "libfreetype   -filters    drawtext"
    "libharfbuzz   -filters    drawtext"
    "fontconfig    -filters    drawtext"
    "libmp3lame    -encoders   libmp3lame"
    "libopenh264   -encoders   libopenh264"
    "libopenjpeg   -encoders   libopenjpeg"
    "libopus       -encoders   libopus"
    "libopus       -decoders   libopus"
    "librubberband -filters    rubberband"
    "libsnappy     -encoders   hap"
    "libsoxr       -buildconf  --enable-libsoxr"
    "libspeex      -encoders   libspeex"
    "libtheora     -encoders   libtheora"
    "libvorbis     -encoders   libvorbis"
    "libvpx        -encoders   libvpx-vp9"
    "libvpx        -decoders   libvpx-vp9"
    "libwebp       -encoders   libwebp"
    "libwebp       -encoders   libwebp_anim"
    "libx264       -encoders   libx264"
    "libx265       -encoders   libx265"
    "libxml2       -demuxers   dash"
    "libzimg       -filters    zscale"
)
# The Apple frameworks FFmpeg detects automatically (not part of FFMPEG_FLAGS).
if [[ $HOST_OS == macos ]]; then
    FEATURE_CHECKS+=(
        "videotoolbox  -encoders   h264_videotoolbox"
        "videotoolbox  -encoders   hevc_videotoolbox"
        "audiotoolbox  -encoders   aac_at"
        "avfoundation  -devices    avfoundation"
    )
fi
declare -A listings=()
for entry in "${FEATURE_CHECKS[@]}"; do
    read -r lib listing component <<<"$entry"
    [[ -n ${listings[$listing]:-} ]] || listings[$listing]=$("$FFMPEG" -hide_banner "${listing}" 2>/dev/null)
    if [[ $listing == -buildconf ]]; then
        grep -qF -- "$component" <<<"${listings[$listing]}" || fail "$lib: not enabled"
    elif [[ $listing == -protocols ]]; then
        grep -qxE "[[:space:]]*$component" <<<"${listings[$listing]}" || fail "$lib: protocol '$component' missing"
    else
        # Listing lines look like " V.S..D hap   Vidvox Hap" (flags, name, description).
        grep -qE "^[[:space:]]*[A-Z.]+[[:space:]]+${component}[[:space:]]" <<<"${listings[$listing]}" ||
            fail "$lib: ${listing#-} '$component' missing"
    fi
done
# soxr is an option of the aresample filter rather than a component; check that
# the resampler actually works.
"$FFMPEG" -hide_banner -v error -f lavfi -i "sine=d=0.1:r=44100" -af aresample=48000:resampler=soxr -f null - ||
    fail "libsoxr: aresample with resampler=soxr failed"
((failures == 0)) && ok "all requested libraries are registered"

# --- 4. link line provenance (see lib/audit.sh) ---------------------------------------
log "Checking that all linked libraries come from $PREFIX or the toolchain"
if [[ ! -f $CONFIG_MAK ]]; then
    fail "$CONFIG_MAK not found; cannot audit the link line"
elif audit_link_libs "$CONFIG_MAK"; then
    ok "from prefix:    ${LINK_FROM_PREFIX[*]}"
    ok "from toolchain: ${LINK_FROM_TOOLCHAIN[*]}"
else
    audit_failure_hint
    fail "host libraries on the link line: ${LINK_FOREIGN[*]} ${LINK_FOREIGN_DIRS[*]}"
fi
for so in "$PREFIX"/lib/*.so* "$PREFIX"/lib/*.dylib; do
    [[ -e $so ]] && fail "shared library in prefix: $so"
done
# Paths of third-party package managers (macOS: Homebrew, ...) must not appear in
# anything the build produced or links against.
for foreign in "${FOREIGN_PREFIXES[@]}"; do
    hits=$(grep -rlF -- "$foreign/" "$CONFIG_MAK" "$PREFIX/lib/pkgconfig" "$PREFIX/lib/cmake" 2>/dev/null || true)
    [[ -z $hits ]] || fail "references to $foreign in:"$'\n'"$hits"
done

# --- 5. smoke test ------------------------------------------------------------------------
log "Running a smoke test"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
smoke() {
    local out=$1
    shift
    if "$FFMPEG" -hide_banner -v error -y "$@" "$tmp/$out" && [[ -s $tmp/$out ]]; then
        ok "encode $out"
    else
        fail "encode $out failed"
    fi
}
smoke h264.mp4 -f lavfi -i testsrc2=d=1:s=320x240 -f lavfi -i sine=d=1 -c:v libx264 -c:a libmp3lame
smoke hevc.mkv -f lavfi -i testsrc2=d=1:s=320x240 -c:v libx265 -x265-params log-level=error
smoke vp9.webm -f lavfi -i testsrc2=d=1:s=320x240 -f lavfi -i sine=d=1 -c:v libvpx-vp9 -deadline realtime -c:a libopus
smoke av1.mkv -f lavfi -i testsrc2=d=0.2:s=160x120 -c:v libaom-av1 -cpu-used 8 -usage realtime
smoke scaled.png -f lavfi -i testsrc2=s=320x240:d=0.04 -frames:v 1 -vf zscale=w=160:h=120
# drawtext resolves the font through fontconfig, which needs fonts on the host.
# On macOS fontconfig finds the system fonts without a configuration file.
host_has_fonts() {
    if [[ $HOST_OS == macos ]]; then
        [[ -d /System/Library/Fonts ]]
    else
        [[ -f /etc/fonts/fonts.conf ]] && compgen -G '/usr/share/fonts/**/*.[ot]tf' >/dev/null
    fi
}
if host_has_fonts; then
    smoke text.png -f lavfi -i color=c=black:s=320x240:d=0.04 -frames:v 1 \
        -vf "drawtext=font=Sans:text=static:fontcolor=white:fontsize=20"
else
    warn "no system fonts/fontconfig configuration found; skipping drawtext smoke test"
fi
if grep -q av1 <<<"$("$FFPROBE" -v error -show_entries stream=codec_name -of csv=p=0 "$tmp/av1.mkv")"; then
    ok "ffprobe reads AV1 (dav1d)"
else
    fail "ffprobe failed on AV1 sample"
fi

echo
if ((failures)); then
    die "verification failed with $failures problem(s)"
fi
ok "verification passed: $FFMPEG"
