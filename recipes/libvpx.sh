# libvpx — VP8/VP9 codec. Uses its own (non-autotools) configure script.
#
# On macOS the target is given explicitly: configure derives it from the Darwin
# version and knows only up to darwin25 (macOS 26), so newer hosts would not be
# recognised. On darwin20+ the number only selects the -arch flag; the minimum
# macOS version comes from MACOSX_DEPLOYMENT_TARGET.
build() {
    local target=()
    if [[ $HOST_OS == macos ]]; then target=(--target="$HOST_ARCH-darwin25-gcc"); fi
    (
        cd "$BUILD"
        "$SRC/configure" \
            "${target[@]}" \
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
