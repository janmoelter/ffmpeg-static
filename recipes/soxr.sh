# SoX Resampler. OpenMP is disabled so that no libgomp dependency is introduced
# (FFmpeg probes soxr with a plain -lsoxr and would not add -lgomp).
build() {
    cmake_build \
        -DBUILD_TESTS=OFF \
        -DBUILD_EXAMPLES=OFF \
        -DWITH_OPENMP=OFF \
        -DWITH_LSR_BINDINGS=OFF
}
