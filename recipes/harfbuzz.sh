# HarfBuzz — text shaping (FFmpeg drawtext, libass). Only the core library with
# the FreeType integration is built; GLib/ICU/Cairo integrations and the newer
# raster/vector/gpu/subset libraries are not needed.
depends=(freetype)
build() {
    meson_build \
        -Dfreetype=enabled \
        -Dglib=disabled \
        -Dgobject=disabled \
        -Dcairo=disabled \
        -Dchafa=disabled \
        -Dpng=disabled \
        -Dzlib=disabled \
        -Dicu=disabled \
        -Draster=disabled \
        -Dvector=disabled \
        -Dgpu=disabled \
        -Dgpu_demo=disabled \
        -Dsubset=disabled \
        -Dintrospection=disabled \
        -Ddocs=disabled \
        -Dtests=disabled \
        -Dutilities=disabled \
        -Dbenchmark=disabled
}
