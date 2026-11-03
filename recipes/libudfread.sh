# libudfread — UDF filesystem reader. Required by libbluray >= 1.4 (no longer
# bundled with it).
build() {
    meson_build -Denable_examples=false
}
