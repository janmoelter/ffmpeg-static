# x264 — H.264 encoder. Built from a pinned git commit (x264 has no release
# tarballs); being a git checkout lets x264's version.sh embed the revision.
# The CLI and its optional inputs (lavf/ffms/gpac/lsmash) are disabled, which also
# avoids a circular dependency on FFmpeg.
build() {
    (
        cd "$BUILD"
        "$SRC/configure" \
            --prefix="$INSTALL_PREFIX" \
            --libdir="$INSTALL_PREFIX/lib" \
            --enable-static \
            --enable-pic \
            --bit-depth=all \
            --chroma-format=all \
            --disable-cli \
            --disable-lavf \
            --disable-swscale \
            --disable-ffms \
            --disable-gpac \
            --disable-lsmash
        make -j"$JOBS"
        make DESTDIR="$STAGE" install
    )
}
