#!/usr/bin/env bash
# Verify the final FFmpeg build:
#   1. ffmpeg/ffprobe are static executables without any dynamic dependency;
#   2. every requested configure flag is present in the binary's configuration;
#   3. every requested external library is actually usable (encoder, decoder,
#      filter or protocol is registered);
#   4. every library on FFmpeg's link line was resolved from $PREFIX or from the
#      C/C++ toolchain, never from other host libraries;
#   5. a short encode/decode smoke test works.
#
# Usage: scripts/verify.sh [DIST_DIR]      (exit status 0 = all checks passed)
set -Eeuo pipefail
shopt -s globstar

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$ROOT_DIR/lib/common.sh"
source "$ROOT_DIR/lib/audit.sh"
source "$ROOT_DIR/config/build.conf"
DIST_DIR=${1:-$DIST_DIR}

FFMPEG=$DIST_DIR/bin/ffmpeg
FFPROBE=$DIST_DIR/bin/ffprobe
CONFIG_MAK=$DIST_DIR/share/ffmpeg/config.mak
failures=0
fail() { printf '  %s✗%s %s\n' "$_C_ERR" "$_C_OFF" "$*" >&2; failures=$((failures + 1)); }

[[ -x $FFMPEG && -x $FFPROBE ]] || die "ffmpeg/ffprobe not found in $DIST_DIR/bin (build first)"

# --- 1. static linkage -----------------------------------------------------------
log "Checking linkage"
for bin in "$FFMPEG" "$FFPROBE"; do
    b=${bin##*/}
    desc=$(file -b "$bin")
    if [[ $desc == *"statically linked"* || $desc == *"static-pie linked"* ]]; then
        ok "$b: $(cut -d, -f1-2 <<<"$desc"), statically linked"
    else
        fail "$b: not statically linked ($desc)"
    fi
    if readelf -l "$bin" | grep -q 'INTERP'; then fail "$b: has a program interpreter (dynamic loader)"; fi
    needed=$(readelf -d "$bin" 2>/dev/null | grep '(NEEDED)' || true)
    if [[ -z $needed ]]; then ok "$b: no NEEDED entries"; else fail "$b: dynamic dependencies:"$'\n'"$needed"; fi
    if ldd "$bin" >/dev/null 2>&1; then fail "$b: ldd reports dynamic dependencies"; fi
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
for so in "$PREFIX"/lib/*.so*; do
    [[ -e $so ]] && fail "shared library in prefix: $so"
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
if [[ -f /etc/fonts/fonts.conf ]] && compgen -G '/usr/share/fonts/**/*.[ot]tf' >/dev/null; then
    smoke text.png -f lavfi -i color=c=black:s=320x240:d=0.04 -frames:v 1 \
        -vf "drawtext=font=Sans:text=static:fontcolor=white:fontsize=20"
else
    warn "no system fonts/fontconfig configuration found; skipping drawtext smoke test"
fi
if "$FFPROBE" -v error -show_entries stream=codec_name -of csv=p=0 "$tmp/av1.mkv" | grep -q av1; then
    ok "ffprobe reads AV1 (dav1d)"
else
    fail "ffprobe failed on AV1 sample"
fi

echo
if ((failures)); then
    die "verification failed with $failures problem(s)"
fi
ok "verification passed: $FFMPEG"
