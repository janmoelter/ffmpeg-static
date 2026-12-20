# GNU Autoconf — used by autoreconf for packages without a generated configure
# script (zimg).
depends=(m4)
build() {
    configure_make
}
