# libass — ASS/SSA subtitle renderer (FFmpeg "ass"/"subtitles" filters).
depends=(freetype fribidi harfbuzz fontconfig)
build() {
    meson_build \
        -Dfontconfig=enabled \
        -Dlibunibreak=disabled \
        -Dasm=enabled \
        -Dtest=disabled \
        -Dcompare=disabled \
        -Dprofile=disabled \
        -Dfuzz=disabled \
        -Dcheckasm=disabled
}
