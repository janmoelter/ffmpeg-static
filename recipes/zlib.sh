# zlib — compression. Used by freetype (gzip-compressed fonts) and FFmpeg itself
# (PNG/TIFF/EXR codecs, zmbv, ...; FFmpeg auto-detects zlib, so it must come from
# the prefix rather than from the host).
build() {
    # zlib's own configure script is not autoconf; it does not support out-of-tree
    # builds or --disable-shared.
    CONFIGURE_IN_TREE=1 configure_make --static --libdir="$INSTALL_PREFIX/lib"
}
