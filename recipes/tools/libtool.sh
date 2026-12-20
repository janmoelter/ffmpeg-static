# GNU Libtool — only libtoolize (and its macros/ltmain.sh) are used, by autoreconf.
#
# The `libtool` program itself is not installed: configure scripts generate
# their own copy, and on macOS a GNU `libtool` on PATH would shadow Apple's
# /usr/bin/libtool, which zlib's configure uses to create its static archive.
# libltdl (a run-time module loader) is not needed either.
depends=(m4)
build() {
    configure_make --disable-ltdl-install --disable-dependency-tracking
    rm -f -- "$(staged_prefix)/bin/libtool"
}
