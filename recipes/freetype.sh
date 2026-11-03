# FreeType — font rasteriser (FFmpeg drawtext, libass, fontconfig, harfbuzz).
#
# FreeType and HarfBuzz can depend on each other. FreeType only uses HarfBuzz for
# the auto-hinter's OpenType coverage; neither FFmpeg nor libass need that, so
# FreeType is built without HarfBuzz and the cycle is avoided. PNG (colour
# bitmap fonts), bzip2 and brotli (WOFF2) are disabled to keep the dependency
# graph minimal.
depends=(zlib)
build() {
    meson_build \
        -Dzlib=system \
        -Dharfbuzz=disabled \
        -Dpng=disabled \
        -Dbzip2=disabled \
        -Dbrotli=disabled \
        -Dtests=disabled
}
