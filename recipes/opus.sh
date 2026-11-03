# Opus — audio codec.
build() {
    meson_build \
        -Dtests=disabled \
        -Ddocs=disabled \
        -Dextra-programs=disabled
}
