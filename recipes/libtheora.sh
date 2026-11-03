# libtheora — Theora video codec. Examples/tools (SDL, libpng, libvorbis) are
# disabled.
depends=(libogg)
build() {
    autotools_build \
        --disable-examples \
        --disable-oggtest \
        --disable-vorbistest \
        --disable-sdltest \
        --disable-spec \
        --disable-doc
}
