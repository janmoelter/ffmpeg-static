# libaom — AV1 reference encoder/decoder.
build() {
    cmake_build \
        -DENABLE_APPS=OFF \
        -DENABLE_DOCS=OFF \
        -DENABLE_EXAMPLES=OFF \
        -DENABLE_TESTS=OFF \
        -DENABLE_TESTDATA=OFF \
        -DENABLE_TOOLS=OFF \
        -DCONFIG_TUNE_VMAF=0 \
        -DCONFIG_TUNE_BUTTERAUGLI=0
}
