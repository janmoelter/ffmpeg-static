# OpenJPEG — JPEG 2000 codec. The command-line codecs (which would pull in
# libpng/libtiff/lcms2) are not built.
build() {
    cmake_build \
        -DBUILD_STATIC_LIBS=ON \
        -DBUILD_CODEC=OFF \
        -DBUILD_TESTING=OFF \
        -DBUILD_DOC=OFF
}
