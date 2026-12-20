# shellcheck shell=bash
# Link-line provenance audit, shared by recipes/ffmpeg.sh (fail fast right after
# configure) and scripts/verify.sh (final check).
#
# FFmpeg's ffbuild/config.mak lists every library configure decided to link,
# whether found through pkg-config --static or through its own header/-l probes
# (FFmpeg auto-detects e.g. bzlib, lzma and zlib that way). Each -l must resolve to
# a static archive in $PREFIX or be a toolchain library (TOOLCHAIN_LIBS) or, on
# macOS, a library of the SDK (part of every macOS installation, e.g. libiconv);
# anything else was picked up from the host.
#
# Sets: LINK_FROM_PREFIX LINK_FROM_TOOLCHAIN LINK_FOREIGN LINK_FOREIGN_DIRS
# Returns non-zero if LINK_FOREIGN or LINK_FOREIGN_DIRS is non-empty.
audit_link_libs() {
    local config_mak=$1 lib dir
    LINK_FROM_PREFIX=() LINK_FROM_TOOLCHAIN=() LINK_FOREIGN=() LINK_FOREIGN_DIRS=()
    [[ -f $config_mak ]] || die "audit_link_libs: $config_mak not found"

    while read -r lib; do
        if [[ -f $PREFIX/lib/lib$lib.a ]]; then LINK_FROM_PREFIX+=("$lib")
        elif in_list "$lib" "${TOOLCHAIN_LIBS[@]}" || _is_sdk_lib "$lib"; then LINK_FROM_TOOLCHAIN+=("$lib")
        else LINK_FOREIGN+=("$lib")
        fi
    done < <(_link_flags "$config_mak" l)

    while read -r dir; do
        [[ $dir == "$PREFIX" || $dir == "$PREFIX"/* ]] || LINK_FOREIGN_DIRS+=("$dir")
    done < <(_link_flags "$config_mak" L)

    ((${#LINK_FOREIGN[@]} == 0 && ${#LINK_FOREIGN_DIRS[@]} == 0))
}

_is_sdk_lib() { [[ $HOST_OS == macos && -e $SDKROOT/usr/lib/lib$1.tbd ]]; }

# Unique values of -<letter> flags on the link-related lines of config.mak.
_link_flags() {
    grep -E '^(EXTRALIBS[-A-Za-z_]*|LDFLAGS|LDEXEFLAGS)[[:space:]]*=' "$1" |
        cut -d= -f2- | grep -oE "(^|[[:space:]])-$2[^[:space:]]+" | sed -E "s/^[[:space:]]*-$2//" | sort -u
}

audit_failure_hint() {
    cat >&2 <<HINT
Libraries not built by this environment were picked up from the host:
    ${LINK_FOREIGN[*]/#/-l} ${LINK_FOREIGN_DIRS[*]/#/-L}
FFmpeg auto-detects some libraries (e.g. bzlib, lzma) by probing the system
headers. Either remove the corresponding packages from the build host (Linux:
-dev packages), or disable the auto-detection explicitly, e.g.:
    FFMPEG_USER_FLAGS="--disable-bzlib --disable-lzma" ./build.sh
HINT
}
