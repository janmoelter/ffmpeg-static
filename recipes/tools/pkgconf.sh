# pkgconf — pkg-config implementation, also installed as `pkg-config`. Its default
# search path doesn't matter: lib/env.sh replaces it with PKG_CONFIG_LIBDIR.
build() {
    configure_make --disable-shared --enable-static --disable-dependency-tracking
    ln -s pkgconf "$(staged_prefix)/bin/pkg-config"
}
