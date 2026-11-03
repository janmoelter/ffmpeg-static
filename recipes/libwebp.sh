# libwebp — WebP image codec. FFmpeg uses libwebp, libwebpmux (animated WebP) and
# libsharpyuv (pulled in by libwebp). The command-line tools would need
# libpng/libjpeg/libtiff/giflib and are not built.
build() {
    cmake_build \
        -DWEBP_LINK_STATIC=ON \
        -DWEBP_BUILD_ANIM_UTILS=OFF \
        -DWEBP_BUILD_CWEBP=OFF \
        -DWEBP_BUILD_DWEBP=OFF \
        -DWEBP_BUILD_GIF2WEBP=OFF \
        -DWEBP_BUILD_IMG2WEBP=OFF \
        -DWEBP_BUILD_VWEBP=OFF \
        -DWEBP_BUILD_WEBPINFO=OFF \
        -DWEBP_BUILD_WEBPMUX=OFF \
        -DWEBP_BUILD_EXTRAS=OFF \
        -DWEBP_BUILD_LIBWEBPMUX=ON
}
