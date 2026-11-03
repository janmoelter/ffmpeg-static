# libvorbis — Vorbis audio codec.
depends=(libogg)
build() {
    autotools_build --disable-docs --disable-examples --disable-oggtest
}
