# libvpx — VP8/VP9 codec. Uses its own (non-autotools) configure script.
build() {
    (
        cd "$BUILD"
        "$SRC/configure" \
            --prefix="$INSTALL_PREFIX" \
            --libdir="$INSTALL_PREFIX/lib" \
            --enable-static \
            --disable-shared \
            --enable-pic \
            --enable-vp9-highbitdepth \
            --disable-examples \
            --disable-tools \
            --disable-docs \
            --disable-unit-tests \
            --disable-install-bins
        make -j"$JOBS"
        make DESTDIR="$STAGE" install
    )
}
