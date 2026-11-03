# x265 — HEVC encoder (C++). The CMake project lives in source/.
#
# Built as a single 8-bit library (x265's default). libnuma is disabled: it is not
# in the prefix and would otherwise be picked up from the host if installed.
build() {
    CMAKE_SOURCE_DIR=$SRC/source cmake_build \
        -DENABLE_SHARED=OFF \
        -DENABLE_CLI=OFF \
        -DENABLE_LIBNUMA=OFF \
        -DENABLE_PIC=ON
    # x265 copies CMake's implicit link libraries into Libs.private, including
    # -lgcc_s, which only exists as a shared library and breaks `gcc -static`.
    # libgcc (-lgcc/-lgcc_eh) already provides everything needed.
    pc_edit x265 's/ -lgcc_s//g'
}
