# FFmpeg — linked statically against everything in $PREFIX (fully static on
# Linux; on macOS only system libraries and frameworks are linked dynamically).
#
# Source and build trees live in $FFMPEG_SRC_DIR / $FFMPEG_BUILD_DIR; the result
# (ffmpeg, ffprobe, licence and build information) is installed into $DIST_DIR.
depends=(
    # text rendering / subtitles
    fontconfig freetype harfbuzz libass
    # containers, protocols, misc
    libbluray libxml2 snappy zlib
    # video
    dav1d libaom libvpx libwebp openh264 openjpeg libtheora x264 x265 zimg
    # audio
    lame opus libvorbis speex soxr rubberband
)

build() {
    if [[ $HOST_OS == macos ]]; then
        # configure hard-codes the GNU C++ runtime (-lstdc++) for C++ libraries
        # (snappy, rubberband, ...). macOS only has libc++.
        sed_inplace "$SRC/configure" -e 's/-lstdc++/-lc++/g'
        grep -q -- '-lsnappy -lc++' "$SRC/configure" ||
            die "ffmpeg: could not replace -lstdc++ in configure (check the snappy probe)"
    fi

    cd "$BUILD"
    "$SRC/configure" \
        "${FFMPEG_FLAGS[@]}" \
        "${FFMPEG_REQUIRED_EXTRA_FLAGS[@]}" \
        "${FFMPEG_USER_FLAGS[@]}"
    # Fail before the long compile if configure picked up any host library.
    source "$ROOT_DIR/lib/audit.sh"
    audit_link_libs ffbuild/config.mak || { audit_failure_hint; die "host library leak"; }
    echo "link audit: prefix=[${LINK_FROM_PREFIX[*]}] toolchain=[${LINK_FROM_TOOLCHAIN[*]}]"

    make -j"$JOBS"

    local dest
    dest=$(staged_prefix)
    install_file 755 ffmpeg "$dest/bin/ffmpeg"
    install_file 755 ffprobe "$dest/bin/ffprobe"
    # --enable-gpl + --enable-version3 => the binaries are distributed under GPLv3.
    install_file 644 "$SRC/COPYING.GPLv3" "$dest/LICENSE"
    # Kept for scripts/verify.sh, which audits the libraries on the link line.
    install_file 644 ffbuild/config.mak "$dest/share/ffmpeg/config.mak"
    if [[ $HOST_OS == macos ]]; then
        # For FONTCONFIG_FILE (see recipes/fontconfig.sh and README, Limitations).
        install_file 644 "$PREFIX/share/fontconfig/fonts.conf" "$dest/etc/fonts/fonts.conf"
    fi
    write_buildinfo >"$dest/BUILDINFO"
    (cd "$dest" && sha256_files bin/ffmpeg bin/ffprobe >SHA256SUMS)
}

# Human-readable record of what went into this build.
write_buildinfo() {
    local name
    if [[ $HOST_OS == macos ]]; then
        echo "FFmpeg $VERSION (macOS, statically linked libraries)"
        echo "Built:        $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(uname -sm)"
        echo "Requires:     macOS $MACOSX_DEPLOYMENT_TARGET or later, $HOST_ARCH"
    else
        echo "FFmpeg $VERSION (static build)"
        echo "Built:        $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(uname -sm)"
    fi
    echo
    echo "Configure flags:"
    printf '  %s\n' "${FFMPEG_FLAGS[@]}" "${FFMPEG_REQUIRED_EXTRA_FLAGS[@]}" "${FFMPEG_USER_FLAGS[@]}"
    echo
    echo "Components:"
    for name in "${PKG_NAMES[@]}"; do
        if [[ ${PKG_KIND[$name]} == lib ]]; then printf '  %-12s %s\n' "$name" "${PKG_VERSION[$name]}"; fi
    done
    echo
    echo "Build tools (built from source):"
    for name in "${PKG_NAMES[@]}"; do
        if pkg_used "$name" && [[ ${PKG_KIND[$name]} != lib ]]; then
            printf '  %-12s %s\n' "$name" "${PKG_VERSION[$name]}"
        fi
    done
    echo
    echo "Host toolchain:"
    sed 's/^/  /' <<<"$HOST_TOOLS_VERSIONS"
}
