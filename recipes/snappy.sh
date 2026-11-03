# Snappy — compression used by FFmpeg's HAP codec (C++, no pkg-config file;
# FFmpeg links it with -lsnappy -lstdc++).
build() {
    cmake_build \
        -DSNAPPY_BUILD_TESTS=OFF \
        -DSNAPPY_BUILD_BENCHMARKS=OFF \
        -DSNAPPY_INSTALL=ON
}
