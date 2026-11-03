# dav1d — AV1 decoder.
build() {
    meson_build \
        -Denable_tools=false \
        -Denable_tests=false \
        -Denable_examples=false \
        -Denable_docs=false \
        -Dxxhash_muxer=disabled
}
