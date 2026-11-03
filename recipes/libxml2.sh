# libxml2 — required by FFmpeg (--enable-libxml2, DASH demuxer/IMF) and used by
# libbluray for disc metadata. Everything that would pull in further libraries
# (zlib, ICU, readline, Python) or dlopen() at run time is disabled; iconv is
# provided by glibc.
build() {
    meson_build \
        -Diconv=enabled \
        -Dicu=disabled \
        -Dzlib=disabled \
        -Dpython=disabled \
        -Dreadline=disabled \
        -Dhistory=disabled \
        -Dmodules=disabled \
        -Dhttp=disabled \
        -Ddocs=disabled
}
